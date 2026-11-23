import AppKit
import Sparkle
import SwiftUI

struct MenuPanelView: View {
    private static let panelSpacing: CGFloat = 16
    private static let panelPadding: CGFloat = 16
    private static let fallbackContentViewportHeight: CGFloat = 440
    private static let estimatedFixedSectionHeight: CGFloat = 40

    let updater: SPUUpdater
    let onPreferredContentHeightChange: (CGFloat) -> Void
    let onOpenSettings: () -> Void

    @EnvironmentObject private var appState: AppState
    @StateObject private var pictureInPictureState = PictureInPicturePresentationState.shared
    @State private var screenVisibleHeight: CGFloat = 0
    @State private var fixedSectionHeight: CGFloat = Self.estimatedFixedSectionHeight
    @State private var scrollableContentHeight: CGFloat?

    init(
        updater: SPUUpdater,
        onPreferredContentHeightChange: @escaping (CGFloat) -> Void = { _ in },
        onOpenSettings: @escaping () -> Void = {}
    ) {
        self.updater = updater
        self.onPreferredContentHeightChange = onPreferredContentHeightChange
        self.onOpenSettings = onOpenSettings
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.panelSpacing) {
            if appState.configuration.isComplete {
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: Self.panelSpacing) {
                        VStack(alignment: .leading, spacing: pictureInPictureState.isShowing ? 0 : Self.panelSpacing) {
                            if appState.status.updatedAt != nil {
                                StatusSummaryView(status: appState.status, coverImageState: appState.coverImageState)
                            } else {
                                connectionStatus
                            }
                            VideoPreviewView(url: appState.videoStreamURL)
                        }
                        if appState.status.updatedAt != nil, !appState.status.amsUnits.isEmpty {
                            AMSUnitsView(units: appState.status.amsUnits)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .background {
                        ViewHeightReader { height in
                            guard height > 0,
                                  abs((scrollableContentHeight ?? 0) - height) > 0.5 else {
                                return
                            }
                            scrollableContentHeight = height
                        }
                    }
                    .frame(
                        maxWidth: .infinity,
                        minHeight: contentViewportHeight,
                        alignment: .topLeading
                    )
                }
                .frame(height: contentViewportHeight, alignment: .top)
                .scrollBounceBehavior(.basedOnSize)
            } else {
                setupPrompt
            }

            fixedSection
        }
        .frame(width: 340)
        .fixedSize(horizontal: false, vertical: true)
        .padding(Self.panelPadding)
        .background {
            MenuPanelScreenReader { height in
                screenVisibleHeight = height
            }
            if appState.configuration.isComplete {
                MenuPanelHeightReporter(
                    contentHeight: panelContentHeight,
                    onChange: onPreferredContentHeightChange
                )
            }
        }
    }

    private var contentViewportHeight: CGFloat {
        guard let scrollableContentHeight else {
            return min(Self.fallbackContentViewportHeight, maximumContentHeight)
        }
        return min(scrollableContentHeight, maximumContentHeight)
    }

    private var panelContentHeight: CGFloat {
        contentViewportHeight
            + fixedSectionHeight
            + Self.panelSpacing
            + (Self.panelPadding * 2)
    }

    private var maximumContentHeight: CGFloat {
        guard screenVisibleHeight > 0 else {
            return Self.fallbackContentViewportHeight
        }

        // MenuBarExtra may retain the size from its first layout pass, so the
        // scroll view must never begin with an unbounded height.
        return max(
            0,
            screenVisibleHeight
                - (Self.panelPadding * 2)
                - Self.panelSpacing
                - fixedSectionHeight
        )
    }

    private var fixedSection: some View {
        VStack(alignment: .leading, spacing: Self.panelSpacing) {
            Divider()
            footer
        }
        .background {
            ViewHeightReader { height in
                guard height > 0, abs(fixedSectionHeight - height) > 0.5 else {
                    return
                }
                fixedSectionHeight = height
            }
        }
    }

    private var setupPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Set up your printer")
                .font(.subheadline.bold())
            Text("Enter the printer IP, serial number, and LAN access code to start monitoring.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                onOpenSettings()
            } label: {
                Label("Open Settings", systemImage: "gearshape")
            }
            .buttonStyle(.borderedProminent)
        }
        .padding(12)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }

    private var footer: some View {
        HStack {
            HStack(spacing: 6) {
                Circle()
                    .fill(connectionColor)
                    .frame(width: 7, height: 7)
                Text(connectionFooterTitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            if pictureInPictureState.isShowing {
                Button {
                    pictureInPictureState.dismiss()
                } label: {
                    Label("Return Picture in Picture to this window", systemImage: "pip.exit")
                        .labelStyle(.iconOnly)
                }
                .help(L10n.string("Return Picture in Picture to this window"))
            }

            Button {
                onOpenSettings()
            } label: {
                Label("Settings", systemImage: "gearshape")
                    .labelStyle(.iconOnly)
            }
            .keyboardShortcut(",", modifiers: .command)
            .help(L10n.string("Settings"))

            Menu {
                CheckForUpdatesButton(updater: updater)
                Divider()
                Button {
                    NSApp.terminate(nil)
                } label: {
                    Label("Quit", systemImage: "power")
                }
            } label: {
                Label("More options", systemImage: "ellipsis")
                    .labelStyle(.iconOnly)
            }
            .menuIndicator(.hidden)
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help(L10n.string("More options"))
        }
        .buttonStyle(.borderless)
    }

    private var connectionStatus: some View {
        HStack(spacing: 8) {
            if appState.connectionState.isConnecting {
                ProgressView()
                    .controlSize(.small)
            }
            Text(appState.connectionState.title)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if showsReconnectButton {
                Spacer(minLength: 0)
                Button("Reconnect Printer") {
                    appState.reconnectIfConfigured()
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .fixedSize()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var connectionFooterTitle: String {
        if case .failed = appState.connectionState {
            return L10n.string("Connection failed")
        }
        return appState.connectionState.title
    }

    private var connectionColor: Color {
        switch appState.connectionState {
        case .connected:
            return .green
        case .connecting, .waitingForReport:
            return .orange
        case .authenticationFailed, .failed:
            return .red
        default:
            return .secondary
        }
    }

    private var showsReconnectButton: Bool {
        guard appState.configuration.isComplete else {
            return false
        }
        return appState.connectionState != .connected && !appState.connectionState.isConnecting
    }

}

private struct ViewHeightReader: NSViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> HeightReportingView {
        let view = HeightReportingView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: HeightReportingView, context: Context) {
        view.onChange = onChange
        view.reportHeight()
    }

    final class HeightReportingView: NSView {
        var onChange: ((CGFloat) -> Void)?
        private var lastHeight: CGFloat = 0

        override func layout() {
            super.layout()
            reportHeight()
        }

        func reportHeight() {
            let height = bounds.height
            guard height > 0, abs(lastHeight - height) > 0.5 else {
                return
            }
            lastHeight = height
            DispatchQueue.main.async { [weak self] in
                self?.onChange?(height)
            }
        }
    }
}

private struct MenuPanelHeightReporter: NSViewRepresentable {
    let contentHeight: CGFloat
    let onChange: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSView(context: Context) -> NSView {
        NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {
        guard contentHeight > 0,
              abs(context.coordinator.lastHeight - contentHeight) > 0.5 else {
            return
        }
        context.coordinator.lastHeight = contentHeight
        DispatchQueue.main.async {
            onChange(contentHeight)
        }
    }

    final class Coordinator {
        var lastHeight: CGFloat = 0
    }
}

private struct MenuPanelScreenReader: NSViewRepresentable {
    let onChange: (CGFloat) -> Void

    func makeNSView(context: Context) -> ScreenReaderView {
        let view = ScreenReaderView()
        view.onChange = onChange
        return view
    }

    func updateNSView(_ view: ScreenReaderView, context: Context) {
        view.onChange = onChange
        view.reportVisibleHeight()
    }

    final class ScreenReaderView: NSView {
        var onChange: ((CGFloat) -> Void)?
        private var screenObserver: NSObjectProtocol?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observeScreenChanges()
            reportVisibleHeight()
        }

        func reportVisibleHeight() {
            guard let height = window?.screen?.visibleFrame.height else {
                return
            }
            DispatchQueue.main.async { [weak self] in
                self?.onChange?(height)
            }
        }

        private func observeScreenChanges() {
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
            }
            guard let window else {
                screenObserver = nil
                return
            }
            screenObserver = NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeScreenNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                self?.reportVisibleHeight()
            }
        }

        deinit {
            if let screenObserver {
                NotificationCenter.default.removeObserver(screenObserver)
            }
        }
    }
}
