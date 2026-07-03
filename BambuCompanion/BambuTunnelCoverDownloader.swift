import Foundation
import Network
import Security

struct BambuTunnelModelEntry: Equatable {
    let name: String
    let path: String
    let size: Int64?
    let modifiedAt: Int64
}

enum BambuTunnelProtocol {
    static let loginMagic: UInt32 = 0x0101013F
    static let controlMagic: UInt32 = 0x0102013F
    static let controlSetupMessageType = 12291
    static let controlJSONMessageType = 12289

    struct Frame: Equatable {
        let magic: UInt32
        let sequence: UInt32
        let payload: Data
    }

    static func loginPayload(username: String = "bblp", accessCode: String) -> Data {
        fixedASCII(username, length: 8) + fixedASCII(accessCode, length: 8)
    }

    static func setupPayload(clientID: String, clientVersion: String = "02.08.01.55") throws -> Data {
        try jsonData([
            "sequence": 0,
            "mtype": controlSetupMessageType,
            "req": [
                "t_av": 1,
                "mtype": controlJSONMessageType,
                "peer_t": 3,
                "pid": clientID,
                "ver": clientVersion
            ]
        ])
    }

    static func controlPayload(commandType: Int, sequence: Int, request: [String: Any]) throws -> Data {
        try jsonData([
            "mtype": controlJSONMessageType,
            "cmdtype": commandType,
            "sequence": sequence,
            "req": request
        ])
    }

    static func encodeFrame(magic: UInt32, sequence: UInt32, payload: Data) -> Data {
        var data = Data()
        data.appendUInt32LE(UInt32(payload.count))
        data.appendUInt32LE(magic)
        data.appendUInt32LE(sequence)
        data.appendUInt32LE(0)
        data.append(payload)
        return data
    }

    static func consumeFrame(from buffer: inout Data) throws -> Frame? {
        guard buffer.count >= 16 else {
            return nil
        }
        let payloadLength = Int(buffer.uint32LE(at: 0))
        guard payloadLength <= 64 * 1024 * 1024 else {
            throw BambuTunnelCoverDownloader.DownloaderError.invalidFrame
        }
        let frameLength = 16 + payloadLength
        guard buffer.count >= frameLength else {
            return nil
        }
        let frameStart = buffer.startIndex
        let payloadStart = buffer.index(frameStart, offsetBy: 16)
        let frameEnd = buffer.index(frameStart, offsetBy: frameLength)
        let frame = Frame(
            magic: buffer.uint32LE(at: 4),
            sequence: buffer.uint32LE(at: 8),
            payload: Data(buffer[payloadStart..<frameEnd])
        )
        buffer.removeSubrange(frameStart..<frameEnd)
        return frame
    }

    static func splitJSONAndBinary(_ payload: Data) -> (json: [String: Any]?, binary: Data) {
        guard let jsonEnd = jsonPrefixEnd(in: payload) else {
            return (nil, payload)
        }
        let jsonData = Data(payload.prefix(jsonEnd))
        guard let object = try? JSONSerialization.jsonObject(with: jsonData),
              let json = object as? [String: Any] else {
            return (nil, payload)
        }

        var binaryStart = jsonEnd
        if payload.count >= binaryStart + 2,
           payload[binaryStart] == 0x0A,
           payload[binaryStart + 1] == 0x0A {
            binaryStart += 2
        } else if payload.count >= binaryStart + 4,
                  payload[binaryStart] == 0x0D,
                  payload[binaryStart + 1] == 0x0A,
                  payload[binaryStart + 2] == 0x0D,
                  payload[binaryStart + 3] == 0x0A {
            binaryStart += 4
        }
        return (json, Data(payload.dropFirst(binaryStart)))
    }

    static func modelEntries(from json: [String: Any]) -> [BambuTunnelModelEntry] {
        guard let reply = json["reply"] as? [String: Any],
              let files = reply["file_lists"] as? [[String: Any]] else {
            return []
        }
        return files.compactMap { file in
            let name = file["name"] as? String ?? ""
            let path = file["path"] as? String ?? ""
            guard !path.isEmpty else {
                return nil
            }
            return BambuTunnelModelEntry(
                name: name,
                path: path,
                size: int64Value(file["size"]),
                modifiedAt: int64Value(file["time"]) ?? 0
            )
        }
    }

    static func imageType(of data: Data) -> String? {
        if data.starts(with: [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) {
            return "png"
        }
        if data.starts(with: [0xFF, 0xD8]) {
            return "jpeg"
        }
        return nil
    }

    private static func fixedASCII(_ value: String, length: Int) -> Data {
        var data = Data(value.utf8.prefix(length))
        if data.count < length {
            data.append(Data(repeating: 0, count: length - data.count))
        }
        return data
    }

    private static func jsonData(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    private static func jsonPrefixEnd(in data: Data) -> Int? {
        guard data.first == 0x7B else {
            return nil
        }
        var depth = 0
        var isInsideString = false
        var isEscaped = false
        for (index, byte) in data.enumerated() {
            if isInsideString {
                if isEscaped {
                    isEscaped = false
                } else if byte == 0x5C {
                    isEscaped = true
                } else if byte == 0x22 {
                    isInsideString = false
                }
                continue
            }
            if byte == 0x22 {
                isInsideString = true
            } else if byte == 0x7B {
                depth += 1
            } else if byte == 0x7D {
                depth -= 1
                if depth == 0 {
                    return index + 1
                }
            }
        }
        return nil
    }

    private static func int64Value(_ value: Any?) -> Int64? {
        if let value = value as? NSNumber {
            return value.int64Value
        }
        if let value = value as? String {
            return Int64(value)
        }
        return nil
    }
}

final class BambuTunnelCoverDownloader {
    enum DownloaderError: LocalizedError {
        case invalidFrame
        case invalidResponse
        case requestFailed(Int)
        case timeout
        case connectionClosed

        var errorDescription: String? {
            switch self {
            case .invalidFrame:
                return "Invalid Bambu tunnel frame"
            case .invalidResponse:
                return "Invalid Bambu tunnel response"
            case .requestFailed(let result):
                return "Bambu tunnel request failed (\(result))"
            case .timeout:
                return "Bambu tunnel request timed out"
            case .connectionClosed:
                return "Bambu tunnel connection closed"
            }
        }
    }

    private static let port: UInt16 = 6000
    private static let fallbackEntryLimit = 8
    private let cache: CoverImageCache

    init(cache: CoverImageCache) {
        self.cache = cache
    }

    func loadCover(for job: CoverImageJob, candidates: [String]) async throws -> URL? {
        let connection = BambuTunnelConnection(
            host: job.host,
            port: Self.port
        )
        return try await withTaskCancellationHandler {
            defer {
                connection.cancel()
            }
            return try await withTimeout(
                seconds: 15,
                onTimeout: {
                    connection.cancel()
                }
            ) {
                try await connection.connect()
                let session = BambuTunnelSession(connection: connection)
                try await session.handshake(accessCode: job.accessCode)

                for storage in ["", "udisk", "internal", "emmc"] {
                    let entries: [BambuTunnelModelEntry]
                    do {
                        entries = try await session.listModels(storage: storage)
                    } catch {
                        continue
                    }
                    guard !entries.isEmpty else {
                        continue
                    }
                    let orderedEntries = Self.orderedEntries(entries, candidates: candidates)
                    for entry in orderedEntries.prefix(Self.fallbackEntryLimit) {
                        for wireStorage in Self.wireStorageCandidates(for: storage) {
                            for suffix in Self.thumbnailSuffixes(for: job) {
                                let remotePath = "tunnel:\(wireStorage):\(entry.path)\(suffix)"
                                if let cachedURL = self.cache.cachedCoverURL(
                                    for: remotePath,
                                    size: entry.size
                                ) {
                                    return cachedURL
                                }
                                let imageData: Data?
                                do {
                                    imageData = try await session.fetchSubfile(
                                        path: entry.path + suffix,
                                        storage: wireStorage
                                    )
                                } catch DownloaderError.requestFailed {
                                    continue
                                }
                                if let imageData {
                                    return try self.cache.storeCover(
                                        imageData,
                                        remotePath: remotePath,
                                        size: entry.size
                                    )
                                }
                            }
                        }
                    }
                }
                return nil
            }
        } onCancel: {
            connection.cancel()
        }
    }

    static func orderedEntries(
        _ entries: [BambuTunnelModelEntry],
        candidates: [String]
    ) -> [BambuTunnelModelEntry] {
        var candidateRanks: [String: Int] = [:]
        for (index, candidate) in candidates.enumerated() {
            let normalizedCandidate = candidate.lowercased()
            if candidateRanks[normalizedCandidate] == nil {
                candidateRanks[normalizedCandidate] = index
            }
        }
        let modelEntries = entries.filter {
            $0.path.localizedCaseInsensitiveContains(".3mf") &&
            !$0.path.contains("/Metadata/")
        }
        return modelEntries.sorted { lhs, rhs in
            let lhsName = (lhs.name.isEmpty ? URL(fileURLWithPath: lhs.path).lastPathComponent : lhs.name).lowercased()
            let rhsName = (rhs.name.isEmpty ? URL(fileURLWithPath: rhs.path).lastPathComponent : rhs.name).lowercased()
            let lhsRank = candidateRanks[lhsName] ?? Int.max
            let rhsRank = candidateRanks[rhsName] ?? Int.max
            if lhsRank != rhsRank {
                return lhsRank < rhsRank
            }
            return lhs.modifiedAt > rhs.modifiedAt
        }
    }

    static func thumbnailSuffixes(for job: CoverImageJob) -> [String] {
        let hintedPlate = [
            job.rawFile,
            job.gcodeFile,
            job.gcodeFileDownloaded
        ].compactMap(CoverImageMetadataParser.plateNumber(fromFileHint:)).first ?? 1
        var plates = [hintedPlate]
        if hintedPlate != 1 {
            plates.append(1)
        }
        var suffixes: [String] = []
        for plate in plates {
            suffixes.append("#Metadata/plate_\(plate).png")
            suffixes.append("#Metadata/plate_no_light_\(plate).png")
        }
        suffixes.append("#thumbnail")
        return suffixes
    }

    private static func wireStorageCandidates(for listStorage: String) -> [String] {
        switch listStorage {
        case "internal":
            return ["internal", "emmc"]
        case "emmc":
            return ["emmc", "internal"]
        default:
            return ["udisk", ""]
        }
    }

    private func withTimeout<T>(
        seconds: UInt64,
        onTimeout: @escaping () -> Void,
        operation: @escaping () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask {
                try await operation()
            }
            group.addTask {
                try await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                onTimeout()
                throw DownloaderError.timeout
            }
            guard let result = try await group.next() else {
                throw DownloaderError.timeout
            }
            group.cancelAll()
            return result
        }
    }
}

private final class BambuTunnelSession {
    private let connection: BambuTunnelConnection
    private var frameSequence = UInt32.random(in: 1...UInt32.max / 2)
    private var commandSequence = 1

    init(connection: BambuTunnelConnection) {
        self.connection = connection
    }

    func handshake(accessCode: String) async throws {
        try await sendFrame(
            magic: BambuTunnelProtocol.loginMagic,
            payload: BambuTunnelProtocol.loginPayload(accessCode: accessCode)
        )
        _ = try await connection.receiveFrame()

        let clientID = String(format: "%08x", frameSequence)
        try await sendFrame(
            magic: BambuTunnelProtocol.controlMagic,
            payload: try BambuTunnelProtocol.setupPayload(clientID: clientID)
        )
        _ = try await connection.receiveFrame()
    }

    func listModels(storage: String) async throws -> [BambuTunnelModelEntry] {
        var request: [String: Any] = [
            "type": "model",
            "api_version": 2,
            "notify": "DETAIL"
        ]
        if !storage.isEmpty {
            request["storage"] = storage
        }
        let sequence = nextCommandSequence()
        try await sendControl(commandType: 1, sequence: sequence, request: request)
        let response = try await receiveResponse(commandType: 1, sequence: sequence)
        let result = (response.json["result"] as? NSNumber)?.intValue ?? -1
        guard result == 0 || result == 1 else {
            throw BambuTunnelCoverDownloader.DownloaderError.requestFailed(result)
        }
        return BambuTunnelProtocol.modelEntries(from: response.json)
    }

    func fetchSubfile(path: String, storage: String) async throws -> Data? {
        let sequence = nextCommandSequence()
        try await sendControl(
            commandType: 2,
            sequence: sequence,
            request: [
                "paths": [path],
                "storage": storage
            ]
        )
        for _ in 0..<16 {
            let response = try await receiveResponse(commandType: 2, sequence: sequence)
            if BambuTunnelProtocol.imageType(of: response.binary) != nil {
                return response.binary
            }
            let result = (response.json["result"] as? NSNumber)?.intValue ?? -1
            if result == 1 {
                continue
            }
            if result == 0 {
                return nil
            }
            throw BambuTunnelCoverDownloader.DownloaderError.requestFailed(result)
        }
        throw BambuTunnelCoverDownloader.DownloaderError.invalidResponse
    }

    private func sendControl(commandType: Int, sequence: Int, request: [String: Any]) async throws {
        try await sendFrame(
            magic: BambuTunnelProtocol.controlMagic,
            payload: try BambuTunnelProtocol.controlPayload(
                commandType: commandType,
                sequence: sequence,
                request: request
            )
        )
    }

    private func sendFrame(magic: UInt32, payload: Data) async throws {
        let sequence = frameSequence
        frameSequence &+= 1
        try await connection.send(
            BambuTunnelProtocol.encodeFrame(
                magic: magic,
                sequence: sequence,
                payload: payload
            )
        )
    }

    private func receiveResponse(
        commandType: Int,
        sequence: Int
    ) async throws -> (json: [String: Any], binary: Data) {
        for _ in 0..<32 {
            let frame = try await connection.receiveFrame()
            let response = BambuTunnelProtocol.splitJSONAndBinary(frame.payload)
            guard let json = response.json else {
                continue
            }
            let responseCommand = (json["cmdtype"] as? NSNumber)?.intValue
            let responseSequence = (json["sequence"] as? NSNumber)?.intValue
            if responseCommand == commandType, responseSequence == sequence {
                return (json, response.binary)
            }
        }
        throw BambuTunnelCoverDownloader.DownloaderError.invalidResponse
    }

    private func nextCommandSequence() -> Int {
        defer { commandSequence += 1 }
        return commandSequence
    }
}

private final class BambuTunnelConnection {
    private let host: String
    private let port: UInt16
    private let queue = DispatchQueue(label: "BambuCompanion.BambuTunnel")
    private var connection: NWConnection?
    private var receiveBuffer = Data()

    init(host: String, port: UInt16) {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port
    }

    func connect() async throws {
        let tls = NWProtocolTLS.Options()
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, _, complete in
            complete(true)
        }, queue)
        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 5
        let parameters = NWParameters(tls: tls, tcp: tcp)
        let connection = NWConnection(
            host: NWEndpoint.Host(host),
            port: NWEndpoint.Port(rawValue: port)!,
            using: parameters
        )
        self.connection = connection

        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            let gate = BambuTunnelContinuationGate()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    gate.runOnce {
                        continuation.resume()
                    }
                case .failed(let error):
                    gate.runOnce {
                        continuation.resume(throwing: error)
                    }
                case .cancelled:
                    gate.runOnce {
                        continuation.resume(
                            throwing: BambuTunnelCoverDownloader.DownloaderError.connectionClosed
                        )
                    }
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }
    }

    func send(_ data: Data) async throws {
        guard let connection else {
            throw BambuTunnelCoverDownloader.DownloaderError.connectionClosed
        }
        try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume()
                }
            })
        }
    }

    func receiveFrame() async throws -> BambuTunnelProtocol.Frame {
        while true {
            if let frame = try BambuTunnelProtocol.consumeFrame(from: &receiveBuffer) {
                return frame
            }
            receiveBuffer.append(try await receiveChunk())
        }
    }

    func cancel() {
        connection?.cancel()
        connection = nil
    }

    private func receiveChunk() async throws -> Data {
        guard let connection else {
            throw BambuTunnelCoverDownloader.DownloaderError.connectionClosed
        }
        return try await withCheckedThrowingContinuation {
            (continuation: CheckedContinuation<Data, Error>) in
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
                data,
                _,
                isComplete,
                error in
                if let error {
                    continuation.resume(throwing: error)
                } else if let data, !data.isEmpty {
                    continuation.resume(returning: data)
                } else if isComplete {
                    continuation.resume(throwing: BambuTunnelCoverDownloader.DownloaderError.connectionClosed)
                } else {
                    continuation.resume(returning: Data())
                }
            }
        }
    }
}

private final class BambuTunnelContinuationGate: @unchecked Sendable {
    private let lock = NSLock()
    private var hasRun = false

    func runOnce(_ operation: () -> Void) {
        lock.lock()
        guard !hasRun else {
            lock.unlock()
            return
        }
        hasRun = true
        lock.unlock()
        operation()
    }
}

private extension Data {
    mutating func appendUInt32LE(_ value: UInt32) {
        append(UInt8(value & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 24) & 0xFF))
    }
}
