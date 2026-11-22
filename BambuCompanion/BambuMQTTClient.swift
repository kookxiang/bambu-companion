import Foundation
import Network
import Security

@MainActor
protocol BambuMQTTClientDelegate: AnyObject {
    func mqttClient(_ client: BambuMQTTClient, didReceive event: BambuMQTTClient.Event)
}

final class BambuMQTTClient {
    enum Event {
        case waitingForNetwork(Error)
        case subscribed
        case report(PrinterStatus)
        case failed(Error)
        case disconnected
    }

    enum ClientError: LocalizedError {
        case invalidPacket
        case connectionRejected(UInt8)
        case subscriptionRejected
        case connectionTimeout
        case reportTimeout

        var isAuthenticationFailure: Bool {
            switch self {
            case .connectionRejected(4), .connectionRejected(5): true
            default: false
            }
        }

        var errorDescription: String? {
            switch self {
            case .invalidPacket:
                return "Invalid MQTT packet"
            case .connectionRejected(let code):
                return isAuthenticationFailure
                    ? L10n.string("Authentication failed")
                    : "MQTT connection rejected: \(code)"
            case .subscriptionRejected:
                return L10n.string("Printer report subscription was rejected. Check the serial number.")
            case .connectionTimeout:
                return L10n.string("MQTT connection timed out")
            case .reportTimeout:
                return L10n.string("No printer status received. Check the serial number and LAN settings.")
            }
        }
    }

    @MainActor weak var delegate: BambuMQTTClientDelegate?

    private let configuration: PrinterConfiguration
    private let reportTopic: String
    private let requestTopic: String
    private let queue = DispatchQueue(label: "BambuCompanion.MQTT")
    private var connection: NWConnection?
    private var readBuffer = Data()
    private var pingTimer: DispatchSourceTimer?
    private var timeout: DispatchWorkItem?
    private var subscription = MQTTReportSubscription()

    init(configuration: PrinterConfiguration) {
        self.configuration = configuration
        let serialNumber = configuration.serialNumber.trimmingCharacters(in: .whitespacesAndNewlines)
        reportTopic = "device/\(serialNumber)/report"
        requestTopic = "device/\(serialNumber)/request"
    }

    func connect() {
        queue.async {
            self.startConnection()
        }
    }

    func disconnect() {
        queue.async {
            self.stopConnection()
        }
    }

    private func startConnection() {
        stopConnection()

        let options = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(options.securityProtocolOptions, { _, _, complete in
            complete(true)
        }, queue)

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: options, tcp: tcp)
        parameters.allowLocalEndpointReuse = true
        let endpoint = NWEndpoint.Host(configuration.host.trimmingCharacters(in: .whitespacesAndNewlines))
        let connection = NWConnection(host: endpoint, port: 8883, using: parameters)
        self.connection = connection

        connection.stateUpdateHandler = { [weak self, weak connection] state in
            guard let self, let connection, self.connection === connection else { return }
            switch state {
            case .ready:
                self.sendConnect()
                self.receiveLoop(on: connection)
            case .waiting(let error):
                self.emit(.waitingForNetwork(error))
            case .failed(let error):
                self.finish(.failed(error))
            case .cancelled:
                self.finish(.disconnected)
            default:
                break
            }
        }
        connection.start(queue: queue)
        scheduleTimeout(.connectionTimeout)
    }

    private func stopConnection() {
        cancelTimeout()
        pingTimer?.cancel()
        pingTimer = nil
        let connection = connection
        self.connection = nil
        connection?.cancel()
        readBuffer.removeAll()
        subscription = MQTTReportSubscription()
    }

    private func sendConnect() {
        let clientID = "bambu-companion-\(UUID().uuidString.prefix(8))"
        var variableHeader = Data()
        variableHeader.appendMQTTString("MQTT")
        variableHeader.append(0x04)
        variableHeader.append(0xC2)
        variableHeader.appendUInt16(60)

        var payload = Data()
        payload.appendMQTTString(clientID)
        payload.appendMQTTString("bblp")
        payload.appendMQTTString(configuration.accessCode)

        sendPacket(type: 0x10, payload: variableHeader + payload)
    }

    private func subscribe() {
        var payload = Data()
        payload.appendUInt16(MQTTReportSubscription.packetIdentifier)
        payload.appendMQTTString(reportTopic)
        payload.append(0x00)
        sendPacket(type: 0x82, payload: payload)
    }

    private func requestStatus() {
        var payload = Data()
        payload.appendMQTTString(requestTopic)
        payload.append(Data(#"{"pushing":{"sequence_id":"0","command":"pushall"}}"#.utf8))
        sendPacket(type: 0x30, payload: payload)
    }

    private func sendPing() {
        sendPacket(type: 0xC0, payload: Data())
    }

    private func sendPacket(type: UInt8, payload: Data) {
        guard let connection else { return }
        var packet = Data([type])
        packet.appendEncodedRemainingLength(payload.count)
        packet.append(payload)
        connection.send(content: packet, completion: .contentProcessed { [weak self, weak connection] error in
            guard let self, let connection, self.connection === connection, let error else { return }
            self.finish(.failed(error))
        })
    }

    private func receiveLoop(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self, weak connection] data, _, isComplete, error in
            guard let self, let connection, self.connection === connection else { return }
            if let data, !data.isEmpty {
                self.readBuffer.append(data)
                do {
                    try self.processBuffer()
                } catch {
                    self.finish(.failed(error))
                    return
                }
            }
            if let error {
                self.finish(.failed(error))
                return
            }
            if isComplete {
                self.finish(.disconnected)
                return
            }
            self.receiveLoop(on: connection)
        }
    }

    private func processBuffer() throws {
        while let packet = try readBuffer.consumeMQTTPacket() {
            try handle(packet: packet)
        }
    }

    private func handle(packet: MQTTPacket) throws {
        for action in try subscription.receive(packet, reportTopic: reportTopic) {
            switch action {
            case .subscribe:
                subscribe()
                startPingTimer()
            case .requestStatus:
                emit(.subscribed)
                scheduleTimeout(.reportTimeout)
                requestStatus()
            case .deliverReport(let report):
                cancelTimeout()
                emit(.report(report))
            }
        }
    }

    private func startPingTimer() {
        pingTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { [weak self] in
            self?.sendPing()
        }
        timer.resume()
        pingTimer = timer
    }

    private func scheduleTimeout(_ error: ClientError) {
        cancelTimeout()
        let workItem = DispatchWorkItem { [weak self] in
            self?.finish(.failed(error))
        }
        timeout = workItem
        queue.asyncAfter(deadline: .now() + 15, execute: workItem)
    }

    private func cancelTimeout() {
        timeout?.cancel()
        timeout = nil
    }

    private func finish(_ event: Event) {
        stopConnection()
        emit(event)
    }

    private func emit(_ event: Event) {
        DispatchQueue.main.async {
            self.delegate?.mqttClient(self, didReceive: event)
        }
    }
}

struct MQTTReportSubscription {
    enum Action: Equatable {
        case subscribe
        case requestStatus
        case deliverReport(PrinterStatus)
    }

    static let packetIdentifier: UInt16 = 1
    private enum State {
        case awaitingConnection, awaitingSubscription, subscribed
    }

    private var state = State.awaitingConnection
    private var pendingReports: [PrinterStatus] = []

    mutating func receive(_ packet: MQTTPacket, reportTopic: String) throws -> [Action] {
        switch packet.type {
        case 0x20:
            guard state == .awaitingConnection, packet.payload.count == 2 else {
                throw BambuMQTTClient.ClientError.invalidPacket
            }
            let returnCode = packet.payload[packet.payload.startIndex + 1]
            guard returnCode == 0 else {
                throw BambuMQTTClient.ClientError.connectionRejected(returnCode)
            }
            state = .awaitingSubscription
            return [.subscribe]
        case 0x90:
            let packetID = UInt16(packet.payload.first ?? 0) << 8 | UInt16(packet.payload.dropFirst().first ?? 0)
            guard state == .awaitingSubscription, packet.payload.count == 3,
                  packetID == Self.packetIdentifier else {
                throw BambuMQTTClient.ClientError.invalidPacket
            }
            guard packet.payload.last == 0 else {
                throw BambuMQTTClient.ClientError.subscriptionRejected
            }
            state = .subscribed
            let actions = [.requestStatus] + pendingReports.map(Action.deliverReport)
            pendingReports.removeAll()
            return actions
        default:
            guard state != .awaitingConnection, let message = packet.publishMessage,
                  message.topic == reportTopic, let status = try? MQTTReportParser.parse(message.payload),
                  status.updatedAt != nil else {
                return []
            }
            if state == .subscribed {
                return [.deliverReport(status)]
            }
            // A broker can deliver a retained report before acknowledging SUBSCRIBE.
            pendingReports.append(status)
            return []
        }
    }
}

struct MQTTPacket {
    let type: UInt8
    let payload: Data

    var publishMessage: (topic: String, payload: Data)? {
        guard type & 0xF0 == 0x30, payload.count >= 2 else {
            return nil
        }
        let topicLengthIndex = payload.startIndex
        let topicLengthNextIndex = payload.index(after: topicLengthIndex)
        let topicLength = Int(payload[topicLengthIndex]) << 8 | Int(payload[topicLengthNextIndex])
        let qualityOfService = (type & 0x06) >> 1
        let payloadStart = 2 + topicLength + (qualityOfService == 0 ? 0 : 2)
        guard topicLength > 0, qualityOfService < 3, payloadStart <= payload.count else {
            return nil
        }
        let topicBytes = payload.dropFirst(2).prefix(topicLength)
        guard let topic = String(data: topicBytes, encoding: .utf8) else { return nil }
        return (topic, Data(payload.dropFirst(payloadStart)))
    }
}

extension Data {
    mutating func appendUInt16(_ value: UInt16) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendMQTTString(_ value: String) {
        let bytes = Data(value.utf8)
        appendUInt16(UInt16(bytes.count))
        append(bytes)
    }

    mutating func appendEncodedRemainingLength(_ length: Int) {
        var value = length
        repeat {
            var byte = UInt8(value % 128)
            value /= 128
            if value > 0 {
                byte |= 128
            }
            append(byte)
        } while value > 0
    }

    mutating func consumeMQTTPacket() throws -> MQTTPacket? {
        guard count >= 2 else {
            return nil
        }

        var multiplier = 1
        var value = 0
        var index = self.index(after: startIndex)
        for _ in 0..<4 {
            guard index < endIndex else { return nil }
            let encodedByte = self[index]
            value += Int(encodedByte & 127) * multiplier
            formIndex(after: &index)
            if encodedByte & 128 == 0 {
                guard distance(from: index, to: endIndex) >= value else { return nil }
                let payloadEnd = self.index(index, offsetBy: value)
                let packet = MQTTPacket(type: self[startIndex], payload: Data(self[index..<payloadEnd]))
                removeSubrange(startIndex..<payloadEnd)
                return packet
            }
            multiplier *= 128
        }
        throw BambuMQTTClient.ClientError.invalidPacket
    }
}
