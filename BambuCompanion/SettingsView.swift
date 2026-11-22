import SwiftUI

struct SettingsView: View {
    private enum ProtectedField: Hashable {
        case serialNumber
        case accessCode

        var showLabelKey: String {
            switch self {
            case .serialNumber: "Show serial number"
            case .accessCode: "Show LAN access code"
            }
        }

        var hideLabelKey: String {
            switch self {
            case .serialNumber: "Hide serial number"
            case .accessCode: "Hide LAN access code"
            }
        }
    }

    @EnvironmentObject private var appState: AppState
    @ObservedObject var connectionTest: PrinterConnectionTest
    @State private var draft = PrinterConfiguration(displayName: "", host: "", serialNumber: "", accessCode: "")
    @State private var message: String?
    @State private var revealedFields: Set<ProtectedField> = []

    var body: some View {
        Form {
            Section {
                TextField("Printer name", text: $draft.displayName)
                TextField("Printer IP / Host", text: $draft.host)
                visibilityTogglingField(
                    "Serial number",
                    text: uppercaseSerialNumber,
                    field: .serialNumber
                )
                visibilityTogglingField(
                    "LAN access code",
                    text: $draft.accessCode,
                    field: .accessCode
                )
            } header: {
                Text("Printer")
            }

            Section {
                HStack {
                    Button {
                        saveAndReconnect()
                    } label: {
                        Label("Save", systemImage: "checkmark.circle")
                    }
                    .keyboardShortcut(.defaultAction)

                    Button {
                        message = nil
                        connectionTest.start(configuration: draft)
                    } label: {
                        Label("Test Connection", systemImage: "network")
                    }
                    .disabled(!draft.isComplete || connectionTest.state?.isConnecting == true)

                    Spacer()
                }

                if let feedback = connectionFeedback ?? message {
                    Text(feedback)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } footer: {
                Text("The access code is stored in Keychain. The app connects to MQTT over TLS on port 8883 and subscribes to device/{serial}/report.")
                    .font(.caption)
            }
        }
        .formStyle(.grouped)
        .padding(20)
        .frame(width: 440)
        .onAppear {
            revealedFields.removeAll()
            draft = appState.configuration
            draft.serialNumber = draft.serialNumber.uppercased()
        }
        .onChange(of: draft) {
            connectionTest.cancel()
            message = nil
        }
    }

    private var connectionFeedback: String? {
        if connectionTest.state == .connected {
            return L10n.string("Connection test succeeded")
        }
        return connectionTest.state?.title
    }

    private var uppercaseSerialNumber: Binding<String> {
        Binding(
            get: { draft.serialNumber },
            set: { draft.serialNumber = $0.uppercased() }
        )
    }

    @ViewBuilder
    private func visibilityTogglingField(
        _ title: LocalizedStringKey,
        text: Binding<String>,
        field: ProtectedField
    ) -> some View {
        let isRevealed = revealedFields.contains(field)
        let actionLabel = L10n.string(
            isRevealed ? field.hideLabelKey : field.showLabelKey
        )

        HStack(spacing: 6) {
            if isRevealed {
                TextField(title, text: text)
            } else {
                SecureField(title, text: text)
            }

            Button {
                if isRevealed {
                    revealedFields.remove(field)
                } else {
                    revealedFields.insert(field)
                }
            } label: {
                Image(systemName: isRevealed ? "eye.slash" : "eye")
                    .frame(width: 16)
            }
            .buttonStyle(.borderless)
            .help(actionLabel)
            .accessibilityLabel(actionLabel)
        }
    }

    private func saveAndReconnect() {
        connectionTest.cancel()
        do {
            try appState.save(configuration: draft)
            message = L10n.string(draft.isComplete ? "Saved. Reconnecting..." : "Saved.")
        } catch {
            message = error.localizedDescription
        }
    }
}

@MainActor
final class PrinterConnectionTest: ObservableObject, BambuMQTTClientDelegate {
    @Published private(set) var state: ConnectionState?
    private var client: BambuMQTTClient?

    func start(configuration: PrinterConfiguration) {
        stopClient()
        state = .connecting
        let client = BambuMQTTClient(configuration: configuration)
        client.delegate = self
        self.client = client
        client.connect()
    }

    func cancel() {
        stopClient()
        state = nil
    }

    func mqttClient(_ client: BambuMQTTClient, didReceive event: BambuMQTTClient.Event) {
        guard self.client === client else { return }
        switch event {
        case .waitingForNetwork:
            break
        case .subscribed:
            state = .waitingForReport
        case .report:
            stopClient()
            state = .connected
        case .failed(let error):
            stopClient()
            state = .failure(error)
        case .disconnected:
            stopClient()
            state = .disconnected
        }
    }

    private func stopClient() {
        client?.disconnect()
        client = nil
    }
}
