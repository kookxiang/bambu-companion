import AppKit
import Combine
import OSLog
import Sparkle
import SwiftUI

@main
struct BambuCompanionApp: App {
    @NSApplicationDelegateAdaptor(BambuCompanionAppDelegate.self)
    private var appDelegate

    var body: some Scene {
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    appDelegate.showSettingsWindow()
                }
                .keyboardShortcut(",", modifiers: .command)
            }
        }
    }
}

@MainActor
private final class BambuCompanionAppDelegate: NSObject, NSApplicationDelegate {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.kookxiang.bambuCompanion",
        category: "Windowing"
    )

    let appState = AppState()

    private let updaterController = SPUStandardUpdaterController(
        startingUpdater: true,
        updaterDelegate: nil,
        userDriverDelegate: nil
    )
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var appStateObserver: AnyCancellable?
    private var settingsWindowController: SettingsWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState.startNotifications()
        configurePopover()
        configureStatusItem()

        appStateObserver = appState.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async {
                self?.updateStatusItem()
            }
        }

        if UserDefaults.standard.bool(forKey: VideoDefaultsKey.pictureInPictureEnabled) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.showPopover()
            }
        }
    }

    private func configurePopover() {
        let panel = MenuPanelView(
            updater: updaterController.updater,
            onPreferredContentHeightChange: { [weak self] height in
                self?.setPopoverHeight(height)
            },
            onOpenSettings: { [weak self] in
                self?.showSettingsWindow()
            }
        )
        .environmentObject(appState)

        popover.behavior = .transient
        popover.animates = false
        popover.contentSize = NSSize(width: 372, height: 528)
        popover.contentViewController = TopAlignedHostingViewController(
            rootView: AnyView(panel)
        )
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else {
            return
        }
        button.target = self
        button.action = #selector(togglePopover(_:))
        button.imagePosition = .imageLeading
        updateStatusItem()
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else {
            return
        }
        let image = NSImage(
            systemSymbolName: appState.menuBarSymbolName,
            accessibilityDescription: nil
        )
        image?.isTemplate = true
        button.image = image
        button.title = appState.menuBarProgressTitle.map { " \($0)" } ?? ""
    }

    private func setPopoverHeight(_ height: CGFloat) {
        guard height > 0, abs(popover.contentSize.height - height) > 0.5 else {
            return
        }
        popover.contentSize = NSSize(width: 372, height: height)
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button, !popover.isShown else {
            return
        }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func showSettingsWindow() {
        let targetScreen = popover.contentViewController?.view.window?.screen
            ?? statusItem.button?.window?.screen
            ?? NSScreen.main

        Self.logger.info(
            "Settings requested; popoverVisible=\(self.popover.isShown, privacy: .public) policy=\(NSApp.activationPolicy().rawValue, privacy: .public)"
        )

        guard popover.isShown else {
            presentSettings(on: targetScreen)
            return
        }
        popover.performClose(nil)

        // A freshly launched LSUIElement app may still be processing the
        // transient popover's resignation. Give AppKit one event-loop turn to
        // finish that transition before activating a standalone window.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            self?.presentSettings(on: targetScreen)
        }
    }

    private func presentSettings(on screen: NSScreen?) {
        if settingsWindowController == nil {
            settingsWindowController = SettingsWindowController(appState: appState) { [weak self] in
                self?.settingsWindowController = nil
            }
        }
        settingsWindowController?.show(on: screen)
    }
}

@MainActor
private final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "com.kookxiang.bambuCompanion",
        category: "Windowing"
    )
    private var focusRequestID = 0
    private let connectionTest: PrinterConnectionTest
    private let onClose: () -> Void

    init(appState: AppState, onClose: @escaping () -> Void) {
        let connectionTest = PrinterConnectionTest()
        self.connectionTest = connectionTest
        self.onClose = onClose
        let hostingController = NSHostingController(
            rootView: SettingsView(connectionTest: connectionTest)
                .environmentObject(appState)
        )
        let window = NSWindow(contentViewController: hostingController)
        window.title = L10n.string("Settings")
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.isReleasedWhenClosed = false
        window.hidesOnDeactivate = false
        window.level = .floating
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.minSize = NSSize(width: 440, height: 300)
        window.setContentSize(NSSize(width: 440, height: 340))
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(on screen: NSScreen?) {
        guard let window else {
            return
        }

        focusRequestID += 1
        let requestID = focusRequestID
        if !window.isVisible && !window.isMiniaturized {
            center(window, on: screen)
        }
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        // LSUIElement apps do not normally participate in activation. Switch
        // to a regular policy while the settings window is open. The policy
        // transition and activation can complete on later event-loop turns,
        // so focus the window again after each transition settles.
        let policyChanged = NSApp.setActivationPolicy(.regular)
        showWindow(nil)
        window.orderFrontRegardless()
        focus(window, requestID: requestID, attempt: 1)

        DispatchQueue.main.async { [weak self, weak window] in
            guard let self, let window, self.focusRequestID == requestID else {
                return
            }
            self.focus(window, requestID: requestID, attempt: 2)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak window] in
            guard let self, let window, self.focusRequestID == requestID else {
                return
            }
            self.focus(window, requestID: requestID, attempt: 3)
            Self.logger.info(
                "Settings final state; policyChanged=\(policyChanged, privacy: .public) visible=\(window.isVisible, privacy: .public) key=\(window.isKeyWindow, privacy: .public) main=\(window.isMainWindow, privacy: .public) appActive=\(NSApp.isActive, privacy: .public)"
            )
        }
    }

    func windowWillClose(_ notification: Notification) {
        focusRequestID += 1
        connectionTest.cancel()
        NSApp.setActivationPolicy(.accessory)
        Self.logger.info("Settings closed; restored accessory activation policy")
        onClose()
    }

    private func focus(_ window: NSWindow, requestID: Int, attempt: Int) {
        guard focusRequestID == requestID else {
            return
        }

        let runningApplicationActivated = NSRunningApplication.current.activate(options: [.activateAllWindows])
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.makeMain()
        window.orderFrontRegardless()

        Self.logger.debug(
            "Settings focus attempt \(attempt, privacy: .public); runningAppActivated=\(runningApplicationActivated, privacy: .public) visible=\(window.isVisible, privacy: .public) key=\(window.isKeyWindow, privacy: .public) appActive=\(NSApp.isActive, privacy: .public)"
        )
    }

    private func center(_ window: NSWindow, on screen: NSScreen?) {
        guard let screen = screen ?? NSScreen.main ?? NSScreen.screens.first else {
            window.center()
            return
        }

        let visibleFrame = screen.visibleFrame
        let origin = NSPoint(
            x: visibleFrame.midX - window.frame.width / 2,
            y: visibleFrame.midY - window.frame.height / 2
        )
        window.setFrameOrigin(origin)
    }
}

@MainActor
private final class TopAlignedHostingViewController: NSViewController {
    private let hostingController: NSHostingController<AnyView>

    init(rootView: AnyView) {
        hostingController = NSHostingController(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadView() {
        let containerView = NSView()
        let hostedView = hostingController.view
        hostedView.translatesAutoresizingMaskIntoConstraints = false
        hostedView.setContentHuggingPriority(.required, for: .vertical)
        hostedView.setContentCompressionResistancePriority(.required, for: .vertical)

        addChild(hostingController)
        containerView.addSubview(hostedView)
        NSLayoutConstraint.activate([
            hostedView.topAnchor.constraint(equalTo: containerView.topAnchor),
            hostedView.leadingAnchor.constraint(equalTo: containerView.leadingAnchor),
            hostedView.trailingAnchor.constraint(equalTo: containerView.trailingAnchor),
        ])
        view = containerView
    }
}
