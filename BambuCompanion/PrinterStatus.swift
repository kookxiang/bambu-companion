import Foundation

enum PrinterActivity: String, Equatable {
    case idle
    case preparing
    case printing
    case cancelled
    case paused
    case finished
    case failed
    case unknown

    var hasActiveJob: Bool {
        self == .preparing || self == .printing || self == .paused
    }

    var title: String {
        switch self {
        case .idle: return L10n.string("Idle")
        case .preparing: return L10n.string("Downloading model")
        case .printing: return L10n.string("Printing")
        case .cancelled: return L10n.string("Cancelled")
        case .paused: return L10n.string("Paused")
        case .finished: return L10n.string("Finished")
        case .failed: return L10n.string("Failed")
        case .unknown: return L10n.string("Unknown")
        }
    }
}

enum PrintSpeedMode: Int, Equatable {
    case silent = 1
    case standard = 2
    case sport = 3
    case ludicrous = 4

    var multiplier: Int {
        switch self {
        case .silent: return 50
        case .standard: return 100
        case .sport: return 124
        case .ludicrous: return 166
        }
    }

    var title: String {
        switch self {
        case .silent: return L10n.string("Silent")
        case .standard: return L10n.string("Standard")
        case .sport: return L10n.string("Sport")
        case .ludicrous: return L10n.string("Ludicrous")
        }
    }

    var displayTitle: String {
        "\(title) \(multiplier)%"
    }

    var modeTitle: String {
        L10n.format("%@ mode", title)
    }

    var isStandard: Bool {
        self == .standard
    }

    var symbolName: String {
        switch self {
        case .silent: return "moon.zzz.fill"
        case .standard: return "gauge.with.dots.needle.50percent"
        case .sport: return "bolt.fill"
        case .ludicrous: return "rocket.fill"
        }
    }
}

struct PrinterStage: Equatable {
    let id: Int

    var title: String {
        L10n.string(Self.titleKeys[id] ?? "Unknown stage")
    }

    private static let titleKeys: [Int: String] = [
        0: "Printing",
        1: "Auto bed leveling",
        2: "Heatbed preheating",
        3: "Vibration compensation",
        4: "Changing filament",
        5: "Paused by M400",
        6: "Paused: filament ran out",
        7: "Heating hotend",
        8: "Calibrating extrusion",
        9: "Scanning bed surface",
        10: "Inspecting first layer",
        11: "Identifying build plate",
        12: "Calibrating micro lidar",
        13: "Homing toolhead",
        14: "Cleaning nozzle tip",
        15: "Checking extruder temperature",
        16: "Paused by user",
        17: "Paused: front cover fell off",
        18: "Calibrating micro lidar",
        19: "Calibrating extrusion flow",
        20: "Paused: nozzle temperature issue",
        21: "Paused: heatbed temperature issue",
        22: "Unloading filament",
        23: "Paused: skipped step",
        24: "Loading filament",
        25: "Calibrating motor noise",
        26: "Paused: AMS disconnected",
        27: "Paused: low heatbreak fan speed",
        28: "Paused: chamber temperature issue",
        29: "Cooling chamber",
        30: "Paused by user G-code",
        31: "Motor noise calibration demo",
        32: "Paused: nozzle filament detected",
        33: "Paused: cutter issue",
        34: "Paused: first layer issue",
        35: "Paused: nozzle clog",
        36: "Checking absolute accuracy",
        37: "Calibrating absolute accuracy",
        38: "Verifying absolute accuracy",
        39: "Calibrating nozzle offset",
        40: "High-temperature bed leveling",
        41: "Checking quick release",
        42: "Checking door and cover",
        43: "Calibrating laser",
        44: "Checking platform",
        45: "Checking Birdseye camera position",
        46: "Calibrating Birdseye camera",
        47: "Bed leveling phase 1",
        48: "Bed leveling phase 2",
        49: "Heating chamber",
        50: "Cooling heatbed",
        51: "Printing calibration lines",
        52: "Checking material",
        53: "Calibrating live view camera",
        54: "Waiting for heatbed temperature",
        55: "Checking material position",
        56: "Calibrating cutter offset",
        57: "Measuring surface",
        58: "Thermal preconditioning",
        59: "Homing blade holder",
        60: "Calibrating camera offset",
        61: "Calibrating blade holder position",
        62: "Testing hotend pick and place",
        63: "Equalizing chamber temperature",
        64: "Preparing hotend",
        65: "Calibrating nozzle clumping detection",
        66: "Purifying chamber air",
        67: "Measuring rotary attachment",
        68: "Moving toolhead above purge chute",
        69: "Cooling nozzle",
        70: "Centering toolhead over heatbed",
        71: "Active arc fitting",
        72: "Detecting hotend type",
        73: "Detecting build plate alignment",
        74: "Checking heatbed surface",
        75: "Checking heatbed underside",
        76: "Pre-extrusion before printing",
        77: "Preparing AMS"
    ]
}

struct NozzleSpecification: Equatable {
    var diameter: Double?
    var type: String?

    var title: String? {
        let parts = [diameterText, typeText].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    static func combinedTitle(left: NozzleSpecification?, right: NozzleSpecification?) -> String? {
        let leftTitle = left?.title
        let rightTitle = right?.title
        if leftTitle == rightTitle {
            return leftTitle
        }
        return [leftTitle, rightTitle].compactMap { $0 }.joined(separator: " / ").nilIfEmpty
    }

    private var diameterText: String? {
        guard let diameter, diameter > 0 else { return nil }
        return "\(diameter.formatted(.number.precision(.fractionLength(0...2))))mm"
    }

    private var typeText: String? {
        guard let type else { return nil }
        let key: String
        switch type {
        case "stainless_steel": key = "Stainless steel"
        case "hardened_steel": key = "Hardened steel"
        case "tungsten_carbide": key = "Tungsten carbide"
        case "high_flow_stainless_steel": key = "High-flow stainless steel"
        case "high_flow_hardened_steel": key = "High-flow hardened steel"
        case "high_flow_tungsten_carbide": key = "High-flow tungsten carbide"
        case "tpu_high_flow": key = "TPU high-flow"
        default: key = "Unknown"
        }
        return L10n.string(key)
    }
}

struct PrinterStatus: Equatable {
    var activity: PrinterActivity = .unknown
    var progress: Int?
    var printSpeedMode: PrintSpeedMode?
    var jobName: String?
    var rawFile: String?
    var gcodeFile: String?
    var gcodeFileDownloaded: String?
    var subtaskName: String?
    var gcodeFilePreparePercent: Int?
    var remainingMinutes: Int?
    var currentLayer: Int?
    var totalLayers: Int?
    var currentStage: PrinterStage?
    var subtaskID: String?
    var remainingTimeReportedAt: Date?
    var nozzleSpecification: NozzleSpecification?
    var nozzleTemperature: Double?
    var targetNozzleTemperature: Double?
    var leftNozzleSpecification: NozzleSpecification?
    var leftNozzleTemperature: Double?
    var targetLeftNozzleTemperature: Double?
    var rightNozzleSpecification: NozzleSpecification?
    var rightNozzleTemperature: Double?
    var targetRightNozzleTemperature: Double?
    var bedTemperature: Double?
    var targetBedTemperature: Double?
    var chamberTemperature: Double?
    var targetChamberTemperature: Double?
    var cameraStreamURL: String?
    var printError: PrinterAlert?
    // A missing HMS list is an incremental update. An empty list clears active HMS messages.
    var hmsAlerts: [PrinterAlert]?
    var airductMode: String?
    var fans = PrinterFanStatus()
    var amsUnits: [AMSUnitStatus] = []
    var updatedAt: Date?

    var hasDualNozzleTemperatures: Bool {
        leftNozzleTemperature != nil && rightNozzleTemperature != nil
    }
    var printErrorUpdate: PrinterAlertUpdate = .unchanged
    var currentStageUpdate: PrinterStageUpdate = .unchanged

    var alert: PrinterAlert? {
        printError ?? hmsAlerts?.first { !$0.isChamberTemperatureAdvisory }
    }

    var chamberTemperatureAdvisories: [PrinterAlert] {
        hmsAlerts?.filter(\.isChamberTemperatureAdvisory) ?? []
    }

    var primaryTitle: String {
        if activity == .printing, let currentStage {
            return currentStage.title
        }
        return activity.title
    }

    var displayedProgress: Int? {
        switch activity {
        case .idle: return nil
        case .preparing: return gcodeFilePreparePercent ?? progress
        default: return progress
        }
    }

    var estimatedCompletionDate: Date? {
        guard activity == .printing, let remainingMinutes, let remainingTimeReportedAt else { return nil }
        return remainingTimeReportedAt.addingTimeInterval(TimeInterval(remainingMinutes) * 60)
    }

    var menuBarTitle: String? {
        switch activity {
        case .preparing:
            return activity.title
        case .printing:
            if let currentStage, currentStage.id != 0 {
                return currentStage.title
            }
            return displayedProgress.map { "\($0)%" }
        default:
            return nil
        }
    }

    static let empty = PrinterStatus()

    func startsNewJob(with update: PrinterStatus) -> Bool {
        let nextActivity = update.activity == .unknown ? activity : update.activity
        guard nextActivity != .idle else { return false }
        if nextActivity.hasActiveJob && activity != .unknown && !activity.hasActiveJob {
            return true
        }
        if update.activity == .preparing && (activity == .printing || activity == .paused) {
            return true
        }
        if let subtaskID, let nextSubtaskID = update.subtaskID {
            return subtaskID != nextSubtaskID
        }
        if let subtaskName, !subtaskName.isEmpty, let nextName = update.subtaskName, !nextName.isEmpty {
            return subtaskName != nextName
        }
        if let rawFile, !rawFile.isEmpty, let nextFile = update.rawFile, !nextFile.isEmpty {
            return rawFile != nextFile
        }
        if activity == .preparing && nextActivity == .printing {
            return false
        }
        if let gcodeFile, !gcodeFile.isEmpty, let nextFile = update.gcodeFile, !nextFile.isEmpty {
            return gcodeFile != nextFile
        }
        return false
    }

    func mergingIncrementalUpdate(_ update: PrinterStatus) -> PrinterStatus {
        var merged = self
        if update.activity != .unknown {
            merged.activity = update.activity
        }
        if merged.activity == .idle || startsNewJob(with: update) {
            merged.clearJob()
        }
        if merged.activity != .idle {
            merged.progress = update.progress ?? merged.progress
            merged.printSpeedMode = update.printSpeedMode ?? merged.printSpeedMode
            merged.rawFile = update.rawFile ?? merged.rawFile
            merged.gcodeFile = update.gcodeFile ?? merged.gcodeFile
            merged.gcodeFileDownloaded = update.gcodeFileDownloaded ?? merged.gcodeFileDownloaded
            merged.subtaskName = update.subtaskName ?? merged.subtaskName
            merged.subtaskID = update.subtaskID ?? merged.subtaskID
            merged.gcodeFilePreparePercent = update.gcodeFilePreparePercent ?? merged.gcodeFilePreparePercent
            merged.jobName = update.jobName ?? merged.jobName
            if let remainingMinutes = update.remainingMinutes {
                merged.remainingMinutes = remainingMinutes
                merged.remainingTimeReportedAt = update.updatedAt
            }
            merged.currentLayer = update.currentLayer ?? merged.currentLayer
            merged.totalLayers = update.totalLayers ?? merged.totalLayers
            if case .set(let currentStage) = update.currentStageUpdate {
                merged.currentStage = currentStage
            }
        }
        merged.currentStageUpdate = .unchanged
        merged.nozzleSpecification = update.nozzleSpecification ?? nozzleSpecification
        merged.nozzleTemperature = update.nozzleTemperature ?? nozzleTemperature
        merged.targetNozzleTemperature = update.targetNozzleTemperature ?? targetNozzleTemperature
        merged.leftNozzleSpecification = update.leftNozzleSpecification ?? leftNozzleSpecification
        merged.leftNozzleTemperature = update.leftNozzleTemperature ?? leftNozzleTemperature
        merged.targetLeftNozzleTemperature = update.targetLeftNozzleTemperature ?? targetLeftNozzleTemperature
        merged.rightNozzleSpecification = update.rightNozzleSpecification ?? rightNozzleSpecification
        merged.rightNozzleTemperature = update.rightNozzleTemperature ?? rightNozzleTemperature
        merged.targetRightNozzleTemperature = update.targetRightNozzleTemperature ?? targetRightNozzleTemperature
        merged.bedTemperature = update.bedTemperature ?? bedTemperature
        merged.targetBedTemperature = update.targetBedTemperature ?? targetBedTemperature
        merged.chamberTemperature = update.chamberTemperature ?? chamberTemperature
        merged.targetChamberTemperature = update.targetChamberTemperature ?? targetChamberTemperature
        merged.cameraStreamURL = update.cameraStreamURL ?? cameraStreamURL
        if case .set(let printError) = update.printErrorUpdate {
            merged.printError = printError
        }
        merged.printErrorUpdate = .unchanged
        merged.hmsAlerts = update.hmsAlerts ?? hmsAlerts
        merged.airductMode = update.airductMode ?? airductMode
        if update.fans.hasAnyValue {
            merged.fans = update.fans
        }
        if !update.amsUnits.isEmpty {
            merged.amsUnits = update.amsUnits
        }
        merged.updatedAt = update.updatedAt ?? updatedAt
        return merged
    }

    private mutating func clearJob() {
        progress = nil
        printSpeedMode = nil
        jobName = nil
        rawFile = nil
        gcodeFile = nil
        gcodeFileDownloaded = nil
        subtaskName = nil
        subtaskID = nil
        gcodeFilePreparePercent = nil
        remainingMinutes = nil
        remainingTimeReportedAt = nil
        currentLayer = nil
        totalLayers = nil
        currentStage = nil
        printError = nil
    }
}

struct PrinterFanStatus: Equatable {
    var partCoolingPercent: Int?
    var auxiliaryPercent: Int?
    var chamberPercent: Int?
    var heatbreakPercent: Int?

    var hasAnyValue: Bool {
        partCoolingPercent != nil ||
            auxiliaryPercent != nil ||
            chamberPercent != nil ||
            heatbreakPercent != nil
    }
}

struct PrinterAlert: Equatable {
    var title: String
    var detail: String?
    var wikiURL: URL?
    var source: PrinterAlertSource = .printer
    var code: String?

    var isChamberTemperatureAdvisory: Bool {
        switch code {
        case "HMS_0300_A700_0003_0001", // Exhaust fan speed increased automatically.
             "HMS_0300_0100_0003_000F": // Heatbed cooling is slow in the warm chamber.
            return true
        default:
            return false
        }
    }
}

enum PrinterAlertSource: Equatable {
    case printer
    case hms
}

enum PrinterAlertUpdate: Equatable {
    case unchanged
    case set(PrinterAlert?)
}

enum PrinterStageUpdate: Equatable {
    case unchanged
    case set(PrinterStage?)
}

private extension String {
    var nilIfEmpty: String? {
        isEmpty ? nil : self
    }
}

struct AMSUnitStatus: Equatable, Identifiable {
    var id: String
    var name: String
    var slots: [AMSSlotStatus]
    var temperature: Double?
    var humidityIndex: Int?
    var humidityPercent: Int?
    var dryingRemainingMinutes: Int?
    var dryingTemperature: Double?
    var dryingFilament: String?

    var isDrying: Bool {
        guard let dryingRemainingMinutes else {
            return false
        }
        return dryingRemainingMinutes > 0
    }
}

struct AMSSlotStatus: Equatable, Identifiable {
    var id: String
    var index: Int
    var material: String?
    var colorHex: String?
    var remainingPercent: Int?
    var name: String?
    var subBrands: String?
    var tagUID: String?
    var trayInfoIndex: String?
    var diameter: Double?
    var weight: Double?
    var nozzleTemperatureMin: Double?
    var nozzleTemperatureMax: Double?
    var isActive: Bool = false

    var remainingWeight: Double? {
        guard let weight, let remainingPercent else {
            return nil
        }
        return weight * Double(remainingPercent) / 100
    }
}

enum ConnectionState: Equatable {
    case notConfigured
    case disconnected
    case connecting
    case waitingForReport
    case connected
    case authenticationFailed
    case failed(String)

    var isConnecting: Bool {
        self == .connecting || self == .waitingForReport
    }

    static func failure(_ error: Error) -> Self {
        if let clientError = error as? BambuMQTTClient.ClientError, clientError.isAuthenticationFailure {
            return .authenticationFailed
        }
        return .failed(error.localizedDescription)
    }

    var title: String {
        switch self {
        case .notConfigured: return L10n.string("Not configured")
        case .disconnected: return L10n.string("Disconnected")
        case .connecting: return L10n.string("Connecting")
        case .waitingForReport: return L10n.string("Waiting for printer status")
        case .connected: return L10n.string("Connected")
        case .authenticationFailed: return L10n.string("Authentication failed")
        case .failed(let message): return message
        }
    }
}
