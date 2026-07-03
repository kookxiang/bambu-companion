import Foundation
import Network
import Security

protocol BambuMQTTClientDelegate: AnyObject {
    func mqttClientDidConnect(_ client: BambuMQTTClient)
    func mqttClient(_ client: BambuMQTTClient, didReceiveReport data: Data)
    func mqttClient(_ client: BambuMQTTClient, isWaitingForNetwork error: Error)
    func mqttClient(_ client: BambuMQTTClient, didFail error: Error)
    func mqttClientDidDisconnect(_ client: BambuMQTTClient)
}

final class BambuMQTTClient {
    enum ClientError: LocalizedError {
        case invalidPacket
        case connectionRejected(UInt8)
        case connectionTimeout
        case connectionCancelled

        var errorDescription: String? {
            switch self {
            case .invalidPacket:
                return "Invalid MQTT packet"
            case .connectionRejected(let code):
                return code == 4 || code == 5 ? "Authentication failed" : "MQTT connection rejected: \(code)"
            case .connectionTimeout:
                return L10n.string("MQTT connection timed out")
            case .connectionCancelled:
                return "Connection cancelled"
            }
        }
    }

    weak var delegate: BambuMQTTClientDelegate?

    private let configuration: PrinterConfiguration
    private let queue = DispatchQueue(label: "BambuCompanion.MQTT")
    private var connection: NWConnection?
    private var readBuffer = Data()
    private var pingTimer: DispatchSourceTimer?
    private var connectionTimeoutWorkItem: DispatchWorkItem?
    private var isConnected = false

    init(configuration: PrinterConfiguration) {
        self.configuration = configuration
    }

    func connect() {
        disconnect()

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

        connection.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            guard self.connection === connection else { return }
            switch state {
            case .ready:
                self.sendConnect()
                self.receiveLoop(on: connection)
            case .waiting(let error):
                self.delegate?.mqttClient(self, isWaitingForNetwork: error)
            case .failed(let error):
                self.reportFailure(error)
            case .cancelled:
                self.cancelConnectionTimeout()
                self.delegate?.mqttClientDidDisconnect(self)
            default:
                break
            }
        }
        connection.start(queue: queue)
        scheduleConnectionTimeout(for: connection)
    }

    func disconnect() {
        connectionTimeoutWorkItem?.cancel()
        connectionTimeoutWorkItem = nil
        pingTimer?.cancel()
        pingTimer = nil
        isConnected = false
        let connection = connection
        self.connection = nil
        connection?.cancel()
        readBuffer.removeAll()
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
        payload.appendUInt16(1)
        payload.appendMQTTString("device/\(configuration.serialNumber)/report")
        payload.append(0x00)
        sendPacket(type: 0x82, payload: payload)
    }

    private func sendPing() {
        sendPacket(type: 0xC0, payload: Data())
    }

    private func sendPacket(type: UInt8, payload: Data) {
        var packet = Data([type])
        packet.appendEncodedRemainingLength(payload.count)
        packet.append(payload)
        connection?.send(content: packet, completion: .contentProcessed { [weak self] error in
            guard let self, let error else { return }
            self.reportFailure(error)
        })
    }

    private func receiveLoop(on connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self, self.connection === connection else { return }
            if let data, !data.isEmpty {
                self.readBuffer.append(data)
                self.processBuffer()
            }
            if let error {
                self.reportFailure(error)
                return
            }
            if isComplete {
                self.delegate?.mqttClientDidDisconnect(self)
                return
            }
            self.receiveLoop(on: connection)
        }
    }

    private func processBuffer() {
        while let packet = readBuffer.consumeMQTTPacket() {
            handle(packet: packet)
        }
    }

    private func handle(packet: MQTTPacket) {
        switch packet.type {
        case 0x20:
            guard packet.payload.count >= 2 else {
                reportFailure(ClientError.invalidPacket)
                return
            }
            let returnCode = packet.payload[1]
            guard returnCode == 0 else {
                reportFailure(ClientError.connectionRejected(returnCode))
                return
            }
            cancelConnectionTimeout()
            isConnected = true
            delegate?.mqttClientDidConnect(self)
            subscribe()
            startPingTimer()
        case 0x30, 0x32, 0x34, 0x3A:
            if let publishPayload = packet.publishPayload {
                delegate?.mqttClient(self, didReceiveReport: publishPayload)
            }
        case 0xD0, 0x90:
            break
        default:
            break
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

    private func scheduleConnectionTimeout(for connection: NWConnection) {
        connectionTimeoutWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self, weak connection] in
            guard let self,
                  let connection,
                  self.connection === connection,
                  !self.isConnected else {
                return
            }
            self.reportFailure(ClientError.connectionTimeout)
        }
        connectionTimeoutWorkItem = workItem
        queue.asyncAfter(deadline: .now() + 15, execute: workItem)
    }

    private func cancelConnectionTimeout() {
        connectionTimeoutWorkItem?.cancel()
        connectionTimeoutWorkItem = nil
    }

    private func reportFailure(_ error: Error) {
        cancelConnectionTimeout()
        let connection = connection
        self.connection = nil
        connection?.cancel()
        delegate?.mqttClient(self, didFail: error)
    }
}

struct MQTTPacket {
    let type: UInt8
    let payload: Data

    var publishPayload: Data? {
        guard type & 0xF0 == 0x30, payload.count >= 2 else {
            return nil
        }
        let topicLengthIndex = payload.startIndex
        let topicLengthNextIndex = payload.index(after: topicLengthIndex)
        let topicLength = Int(payload[topicLengthIndex]) << 8 | Int(payload[topicLengthNextIndex])
        let payloadStart = 2 + topicLength + qosPacketIdentifierLength
        guard payloadStart <= payload.count else {
            return nil
        }
        let startIndex = payload.index(payload.startIndex, offsetBy: payloadStart)
        return Data(payload[startIndex...])
    }

    private var qosPacketIdentifierLength: Int {
        let qos = (type & 0x06) >> 1
        return qos == 0 ? 0 : 2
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

    mutating func consumeMQTTPacket() -> MQTTPacket? {
        guard count >= 2 else {
            return nil
        }

        var multiplier = 1
        var value = 0
        var index = self.index(after: startIndex)
        while index < endIndex {
            let encodedByte = self[index]
            value += Int(encodedByte & 127) * multiplier
            multiplier *= 128
            formIndex(after: &index)
            if encodedByte & 128 == 0 {
                break
            }
            if multiplier > 128 * 128 * 128 {
                removeAll()
                return nil
            }
        }

        let headerLength = distance(from: startIndex, to: index)
        let packetLength = headerLength + value
        guard count >= packetLength else {
            return nil
        }

        let payloadStart = self.index(startIndex, offsetBy: headerLength)
        let payloadEnd = self.index(startIndex, offsetBy: packetLength)
        let packet = MQTTPacket(type: self[startIndex], payload: Data(self[payloadStart..<payloadEnd]))
        removeSubrange(startIndex..<payloadEnd)
        return packet
    }
}
