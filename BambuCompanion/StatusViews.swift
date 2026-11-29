import SwiftUI

private enum TemperatureText {
    static func string(_ value: Double) -> String {
        formatter.string(from: Measurement<UnitTemperature>(value: value.rounded(), unit: .celsius))
    }

    private static let formatter: MeasurementFormatter = {
        let formatter = MeasurementFormatter()
        formatter.unitOptions = .providedUnit
        formatter.unitStyle = .short
        formatter.numberFormatter.maximumFractionDigits = 0
        formatter.numberFormatter.minimumFractionDigits = 0
        return formatter
    }()
}

private struct PanelNumericText: View {
    let text: String
    let value: Double?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(_ text: String, value: Double? = nil) {
        self.text = text
        self.value = value
    }

    var body: some View {
        Text(verbatim: text)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : numericTransition)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: text)
    }

    private var numericTransition: ContentTransition {
        if let value { return .numericText(value: value) }
        return .numericText()
    }
}

struct StatusSummaryView: View {
    let status: PrinterStatus
    let coverImageState: CoverImageState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 12) {
                if shouldShowCoverImage {
                    CoverImageView(state: coverImageState, size: CGSize(width: 84, height: 84))
                }

                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Text(status.primaryTitle)
                                    .font(.title3.bold())
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.75)

                                if let speedMode = status.printSpeedMode, !speedMode.isStandard {
                                    Label(speedMode.modeTitle, systemImage: speedMode.symbolName)
                                        .font(.caption2.weight(.semibold))
                                        .foregroundStyle(speedMode.color)
                                        .lineLimit(1)
                                        .padding(.horizontal, 5)
                                        .padding(.vertical, 2)
                                        .background(speedMode.color.opacity(0.12), in: Capsule())
                                        .fixedSize()
                                        .help(L10n.format("Print speed: %@", speedMode.displayTitle))
                                }
                            }
                            if let statusDetail {
                                Text(statusDetail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                        }

                        Spacer(minLength: 8)
                        progressBadge
                    }

                    if let progress = status.displayedProgress {
                        PrintProgressView(progress: progress, speedMode: status.printSpeedMode)
                    }
                }
            }

            if status.activity.hasActiveJob, let remainingMinutes = status.remainingMinutes {
                PanelNumericText(timingSummary(remainingMinutes: remainingMinutes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let alert = status.alert {
                AlertBannerView(alert: alert)
            }

            TemperaturePanel(status: status)
        }
    }

    private var shouldShowCoverImage: Bool {
        switch coverImageState {
        case .ready, .loading:
            true
        case .failed, .unavailable:
            false
        }
    }

    private var statusDetail: String? {
        if status.activity == .idle {
            return L10n.string("No active job")
        }
        guard let jobName = status.jobName, !jobName.isEmpty else { return nil }
        return jobName
    }

    private var layerText: String? {
        guard status.activity != .preparing else {
            return nil
        }
        guard let currentLayer = status.currentLayer, currentLayer > 0 else {
            return nil
        }
        if let totalLayers = status.totalLayers, totalLayers > 0 {
            return L10n.format("Layer %d/%d", currentLayer, totalLayers)
        }
        return L10n.format("Layer %d", currentLayer)
    }

    @ViewBuilder
    private var progressBadge: some View {
        let progress = status.displayedProgress
        let layer = layerText
        if progress != nil || layer != nil {
            VStack(alignment: .trailing, spacing: 2) {
                if let progress {
                    PanelNumericText("\(progress)%", value: Double(progress))
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                }

                if let layer {
                    PanelNumericText(layer)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .frame(minWidth: 58, alignment: .trailing)
        }
    }

    private func timingSummary(remainingMinutes: Int) -> String {
        let remaining = L10n.format("%@ remaining", DurationText.remainingMinutes(remainingMinutes))
        guard let completion = status.estimatedCompletionDate else { return remaining }

        let calendar = Calendar.current
        let time = completion.formatted(date: .omitted, time: .shortened)
        if calendar.isDateInToday(completion) {
            return L10n.format("%@ · Estimated completion at %@", remaining, time)
        }
        if calendar.isDateInTomorrow(completion) {
            return L10n.format("%@ · Estimated completion tomorrow at %@", remaining, time)
        }
        let dateAndTime = completion.formatted(date: .abbreviated, time: .shortened)
        return L10n.format("%@ · Estimated completion: %@", remaining, dateAndTime)
    }
}

private struct TemperaturePanel: View {
    let status: PrinterStatus

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 0) {
                nozzleReadings
                Spacer(minLength: 8)
                TemperatureReading(
                    title: L10n.string("Bed"),
                    current: status.bedTemperature,
                    target: status.targetBedTemperature
                )

                if let chamberTemperature = status.chamberTemperature {
                    Spacer(minLength: 8)
                    TemperatureReading(
                        title: L10n.string("Chamber temperature"),
                        current: chamberTemperature,
                        target: status.targetChamberTemperature
                    )
                }
            }

            let advisories = status.chamberTemperatureAdvisories
            let showsFans = status.fans.hasVisibleValue || status.airductMode != nil
            if showsFans || !advisories.isEmpty {
                Divider()
                if showsFans {
                    FanStatusLine(fans: status.fans, airductMode: status.airductMode)
                }
                if !advisories.isEmpty {
                    ChamberTemperatureAdvisoryRow(advisories: advisories)
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var nozzleReadings: some View {
        if status.hasDualNozzleTemperatures {
            TemperatureReading(
                title: L10n.string("Left nozzle"),
                current: status.leftNozzleTemperature,
                target: status.targetLeftNozzleTemperature,
                specification: status.leftNozzleSpecification
            )
            Spacer(minLength: 8)
            TemperatureReading(
                title: L10n.string("Right nozzle"),
                current: status.rightNozzleTemperature,
                target: status.targetRightNozzleTemperature,
                specification: status.rightNozzleSpecification
            )
        } else {
            TemperatureReading(
                title: L10n.string("Nozzle"),
                current: status.nozzleTemperature,
                target: status.targetNozzleTemperature,
                specification: status.nozzleSpecification
            )
        }
    }
}

private struct PrintProgressView: View {
    private static let emphasizedBarHeight: CGFloat = 8
    private static let indicatorSize: CGFloat = 16

    let progress: Int
    let speedMode: PrintSpeedMode?

    var body: some View {
        if let speedMode, !speedMode.isStandard {
            GeometryReader { geometry in
                let width = geometry.size.width
                let fraction = min(max(Double(progress) / 100, 0), 1)
                let fillWidth = width * fraction
                let indicatorRadius = Self.indicatorSize / 2
                let indicatorX = min(
                    max(fillWidth, indicatorRadius),
                    max(width - indicatorRadius, indicatorRadius)
                )

                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(.quaternary)
                        .frame(height: Self.emphasizedBarHeight)

                    Capsule()
                        .fill(speedMode.color.gradient)
                        .frame(width: fillWidth, height: Self.emphasizedBarHeight)
                        .overlay {
                            Capsule()
                                .stroke(.white.opacity(0.2), lineWidth: 0.5)
                        }

                    FastSpeedStripeTexture(pointsPerSecond: speedMode.stripeSpeed)
                        .frame(width: fillWidth, height: Self.emphasizedBarHeight)
                        .clipShape(Capsule())

                    Image(systemName: speedMode.symbolName)
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .frame(width: Self.indicatorSize, height: Self.indicatorSize)
                        .background(speedMode.color.gradient, in: Circle())
                        .shadow(color: speedMode.color.opacity(0.35), radius: 2, y: 1)
                        .position(x: indicatorX, y: indicatorRadius)
                }
                .frame(height: Self.indicatorSize)
            }
            .frame(height: Self.indicatorSize)
            .help(L10n.format("Print speed: %@", speedMode.displayTitle))
        } else {
            ProgressView(value: Double(progress), total: 100)
        }
    }
}

private struct FastSpeedStripeTexture: View {
    let pointsPerSecond: Double

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: reduceMotion)) { timeline in
            Canvas { context, size in
                let stripeWidth = 5.0
                let patternStride = 10.0
                let elapsed = timeline.date.timeIntervalSinceReferenceDate
                let phase = reduceMotion ? 0 : (elapsed * pointsPerSecond)
                    .truncatingRemainder(dividingBy: patternStride)
                var x = -patternStride + phase

                while x < size.width + patternStride + size.height {
                    var stripe = Path()
                    stripe.move(to: CGPoint(x: x, y: 0))
                    stripe.addLine(to: CGPoint(x: x + stripeWidth, y: 0))
                    stripe.addLine(to: CGPoint(x: x + stripeWidth - size.height, y: size.height))
                    stripe.addLine(to: CGPoint(x: x - size.height, y: size.height))
                    stripe.closeSubpath()
                    context.fill(stripe, with: .color(.white.opacity(0.3)))
                    x += patternStride
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private extension PrintSpeedMode {
    var stripeSpeed: Double {
        switch self {
        case .silent: return -10
        case .sport: return 14
        case .ludicrous: return 22
        case .standard: return 0
        }
    }

    var color: Color {
        switch self {
        case .silent: return .blue
        case .standard: return .accentColor
        case .sport: return .orange
        case .ludicrous: return .pink
        }
    }
}

struct AMSUnitsView: View {
    let units: [AMSUnitStatus]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(units) { unit in
                AMSUnitRowView(unit: unit, helpText: amsHelpText(for: unit))
            }
        }
    }

    private func amsHelpText(for unit: AMSUnitStatus) -> String {
        var lines: [String] = [unit.name]
        if let temperature = unit.temperature {
            lines.append(L10n.format("Temperature: %@", TemperatureText.string(temperature)))
        }
        if let humidityPercent = unit.humidityPercent {
            lines.append(L10n.format("Humidity: %d%%", humidityPercent))
        } else if let humidityIndex = unit.humidityIndex {
            lines.append(L10n.format("Humidity index: %d", humidityIndex))
        }
        if unit.isDrying {
            lines.append(L10n.format("Drying: %@ remaining", DurationText.remainingMinutes(unit.dryingRemainingMinutes)))
            if let dryingTemperature = unit.dryingTemperature {
                lines.append(L10n.format("Drying temperature: %@", TemperatureText.string(dryingTemperature)))
            }
            if let dryingFilament = unit.dryingFilament {
                lines.append(L10n.format("Drying filament: %@", dryingFilament))
            }
        }
        return lines.joined(separator: "\n")
    }
}

private struct AMSUnitRowView: View {
    let unit: AMSUnitStatus
    let helpText: String

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage private var isExpanded: Bool

    init(unit: AMSUnitStatus, helpText: String) {
        self.unit = unit
        self.helpText = helpText
        _isExpanded = AppStorage(
            wrappedValue: true,
            "amsUnit.\(unit.id).isExpanded"
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(action: toggleExpanded) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    AMSUnitLabelView(unit: unit, isExpanded: isExpanded)

                    Spacer(minLength: 8)

                    AMSUnitStatusLine(unit: unit)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(toggleHelpText)

            if isExpanded {
                HStack(spacing: 6) {
                    ForEach(unit.slots) { slot in
                        AMSSlotView(slot: slot)
                    }
                    ForEach(0..<placeholderSlotCount, id: \.self) { _ in
                        Color.clear
                            .frame(maxWidth: .infinity)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityElement(children: .contain)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .padding(.vertical, 3)
    }

    private var placeholderSlotCount: Int {
        max(0, 4 - unit.slots.count)
    }

    private var toggleHelpText: String {
        let key = isExpanded ? "Collapse %@" : "Expand %@"
        return "\(L10n.format(key, unit.name))\n\(helpText)"
    }

    private func toggleExpanded() {
        withAnimation(reduceMotion ? nil : .snappy(duration: 0.25, extraBounce: 0)) {
            isExpanded.toggle()
        }
    }
}

private struct AMSUnitLabelView: View {
    let unit: AMSUnitStatus
    let isExpanded: Bool

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: "chevron.right")
                .font(.system(size: 8, weight: .bold))
                .frame(width: 8)
                .rotationEffect(isExpanded ? .degrees(90) : .zero)
                .accessibilityHidden(true)

            Text(unit.name)
                .lineLimit(1)
        }
        .font(.system(size: 12, weight: .semibold))
        .foregroundStyle(unit.isDrying ? .orange : .secondary)
        .frame(width: 70, alignment: .leading)
    }
}

private struct AMSUnitStatusLine: View {
    let unit: AMSUnitStatus

    var body: some View {
        HStack(spacing: 10) {
            if unit.isDrying {
                HStack(spacing: 4) {
                    Image(systemName: "timer")
                    PanelNumericText(
                        DurationText.remainingMinutes(unit.dryingRemainingMinutes),
                        value: unit.dryingRemainingMinutes.map(Double.init)
                    )
                }
            }

            if let temperature = unit.temperature {
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                    PanelNumericText(TemperatureText.string(temperature), value: temperature.rounded())
                }
            }

            if let humidityText {
                HStack(spacing: 4) {
                    Image(systemName: "humidity")
                    PanelNumericText(
                        humidityText,
                        value: (unit.humidityPercent ?? unit.humidityIndex).map(Double.init)
                    )
                }
            }
        }
        .font(.system(size: 11, weight: .regular, design: .rounded))
        .imageScale(.medium)
        .foregroundStyle(unit.isDrying ? .orange : .secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private var humidityText: String? {
        if let humidityPercent = unit.humidityPercent {
            return "\(humidityPercent)%"
        }
        if let humidityIndex = unit.humidityIndex {
            return "\(humidityIndex)"
        }
        return nil
    }
}

private struct AMSSlotView: View {
    let slot: AMSSlotStatus

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: 5) {
            if let filamentColor {
                Circle()
                    .fill(filamentColor)
                    .overlay {
                        Circle()
                            .strokeBorder(isDarkFilament ? .white.opacity(0.45) : .secondary.opacity(0.45), lineWidth: 0.5)
                    }
                    .frame(width: 10, height: 10)
            }
            Text(hasFilament ? materialName : "--")
                .foregroundStyle(slot.isActive ? .primary : .secondary)
        }
        .font(.caption2.weight(.semibold))
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, minHeight: 34)
        .background { slotBackground }
        .overlay {
            if slot.isActive {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(Color.accentColor, lineWidth: 1.5)
            } else if isNearBlackFilament {
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(.secondary.opacity(0.45), lineWidth: 1)
            }
        }
        .help(helpText)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.format("Slot %d", slot.index + 1))
        .accessibilityValue(accessibilityValue.joined(separator: ", "))
    }

    private var slotBackground: some View {
        let shape = RoundedRectangle(cornerRadius: 7)
        let baseColor = slot.isActive ? Color.accentColor.opacity(0.16) : Color(NSColor.quaternaryLabelColor)
        return shape
            .fill(baseColor)
            .overlay(alignment: .leading) {
                if hasFilament, let percent = slot.remainingPercent {
                    GeometryReader { proxy in
                        Rectangle()
                            .fill(remainingFillColor)
                            .frame(width: proxy.size.width * CGFloat(percent) / 100)
                    }
                }
            }
            .clipShape(shape)
    }

    private var filamentColor: Color? {
        slot.colorHex.flatMap { Color(hexRGB: $0) }
    }

    private var isDarkFilament: Bool {
        slot.colorHex.map { Color.isDark(hexRGB: $0) } ?? false
    }

    private var isNearBlackFilament: Bool {
        guard let hex = slot.colorHex, hex.count == 6, let rgb = UInt32(hex, radix: 16) else {
            return false
        }
        return max(rgb >> 16, (rgb >> 8) & 0xFF, rgb & 0xFF) <= 0x30
    }

    private var remainingFillColor: Color {
        if colorScheme == .dark && isNearBlackFilament {
            return Color(.sRGB, white: 0.32, opacity: 1)
        }
        return (filamentColor ?? .accentColor).opacity(colorScheme == .dark && isDarkFilament ? 0.52 : 0.25)
    }

    private var hasFilament: Bool {
        slot.material != nil || slot.colorHex != nil || slot.name != nil
    }

    private var materialName: String {
        slot.material ?? slot.name ?? L10n.string(hasFilament ? "Unknown" : "Empty")
    }

    private var remainingText: String? {
        guard hasFilament else { return nil }
        return slot.remainingPercent.map { L10n.format("Remaining: %d%%", $0) } ?? L10n.string("Remaining unknown")
    }

    private var accessibilityValue: [String] {
        var parts = [materialName]
        if slot.isActive {
            parts.append(L10n.string("In use"))
        }
        if let remainingText {
            parts.append(remainingText)
        }
        return parts
    }

    private var helpText: String {
        var lines: [String] = [L10n.format("Slot %d", slot.index + 1)]
        lines.append(L10n.format("Material: %@", materialName))
        if slot.isActive {
            lines.append(L10n.string("In use"))
        }
        append(L10n.string("Series"), slot.subBrands, to: &lines)
        append(L10n.string("Color"), slot.colorHex.map { "#\($0)" }, to: &lines)
        if let remainingText {
            lines.append(remainingText)
        }
        if let remainingWeight = slot.remainingWeight {
            lines.append(L10n.format("Estimated remaining weight: %@ g", remainingWeight.formatted(.number.precision(.fractionLength(0)))))
        }
        if slot.nozzleTemperatureMin != nil || slot.nozzleTemperatureMax != nil {
            lines.append(L10n.format("Nozzle range: %@", temperatureRangeText))
        }
        return lines.joined(separator: "\n")
    }

    private var temperatureRangeText: String {
        switch (slot.nozzleTemperatureMin, slot.nozzleTemperatureMax) {
        case let (min?, max?):
            return "\(TemperatureText.string(min)) - \(TemperatureText.string(max))"
        case let (min?, nil):
            return ">= \(TemperatureText.string(min))"
        case let (nil, max?):
            return "<= \(TemperatureText.string(max))"
        default:
            return "--"
        }
    }

    private func append(_ title: String, _ value: String?, to lines: inout [String]) {
        guard let value, !value.isEmpty else {
            return
        }
        lines.append("\(title): \(value)")
    }
}

private struct AlertBannerView: View {
    let alert: PrinterAlert
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 18, height: 18)

            VStack(alignment: .leading, spacing: 3) {
                Text(alert.title)
                    .font(.caption.weight(.semibold))
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(minHeight: 18, alignment: .center)

                if let detail = alert.detail {
                    Text(detail)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if alert.wikiURL != nil {
                Image(systemName: "arrow.up.right.square")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 18, height: 18)
                    .accessibilityLabel("Open troubleshooting guide")
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 10)
        .background(.orange.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))
        .contentShape(RoundedRectangle(cornerRadius: 8))
        .onTapGesture {
            if let wikiURL = alert.wikiURL {
                openURL(wikiURL)
            }
        }
        .help(alert.wikiURL?.absoluteString ?? alert.title)
    }
}

private extension Color {
    init?(hexRGB: String) {
        guard hexRGB.count == 6,
              let value = UInt32(hexRGB, radix: 16) else {
            return nil
        }
        let red = Double((value >> 16) & 0xFF) / 255
        let green = Double((value >> 8) & 0xFF) / 255
        let blue = Double(value & 0xFF) / 255
        self.init(red: red, green: green, blue: blue)
    }

    static func isDark(hexRGB: String) -> Bool {
        guard hexRGB.count == 6,
              let value = UInt32(hexRGB, radix: 16) else {
            return false
        }
        let red = Double((value >> 16) & 0xFF)
        let green = Double((value >> 8) & 0xFF)
        let blue = Double(value & 0xFF)
        return (0.299 * red + 0.587 * green + 0.114 * blue) < 80
    }
}

private struct CoverImageView: View {
    let state: CoverImageState
    var size = CGSize(width: 308, height: 150)

    var body: some View {
        switch state {
        case .ready(let url):
            AsyncImage(url: url) { image in
                image
                    .resizable()
                    .scaledToFill()
            } placeholder: {
                ProgressView()
            }
            .frame(width: size.width, height: size.height)
            .clipShape(RoundedRectangle(cornerRadius: 8))
        case .loading:
            placeholder(icon: "photo", text: L10n.string("Loading cover image"))
        case .failed, .unavailable:
            EmptyView()
        }
    }

    private func placeholder(icon: String, text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon)
            if !text.isEmpty {
                Text(text)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .frame(width: size.width, height: size.height)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct TemperatureReading: View {
    let title: String
    let current: Double?
    let target: Double?
    var specification: NozzleSpecification?

    var body: some View {
        VStack(spacing: 3) {
            PanelNumericText(currentText, value: current?.rounded())
                .font(.system(.title3, design: .rounded, weight: .semibold))
                .foregroundStyle(readingColor)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .help(details.joined(separator: "\n"))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(details.joined(separator: ", "))
    }

    private var currentText: String {
        current.map(TemperatureText.string) ?? "--"
    }

    private var details: [String] {
        [
            specification?.title,
            L10n.format("Current: %@", currentText),
            target.map { L10n.format("Target: %@", TemperatureText.string($0)) }
        ].compactMap(\.self)
    }

    private var readingColor: Color {
        guard let current else { return .secondary }
        guard let target, target > 0 else { return .primary }
        if current < target - 1 { return .orange }
        if current > target + 1 { return .cyan }
        return .primary
    }
}

private enum AirductModeText {
    static func value(for rawMode: String) -> String {
        switch normalizedMode(rawMode) {
        case "0", "cooling":
            return L10n.string("Cooling")
        case "1", "heating":
            return L10n.string("Chamber hold")
        case "2", "laser":
            return L10n.string("Laser")
        default:
            return rawMode
                .replacingOccurrences(of: "_", with: " ")
                .replacingOccurrences(of: "-", with: " ")
                .capitalized
        }
    }

    private static func normalizedMode(_ rawMode: String) -> String {
        rawMode.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    static func isHeating(_ rawMode: String?) -> Bool {
        guard let rawMode else {
            return false
        }
        switch normalizedMode(rawMode) {
        case "1", "heating":
            return true
        default:
            return false
        }
    }
}

private extension PrinterFanStatus {
    var hasVisibleValue: Bool {
        partCoolingPercent != nil ||
            auxiliaryPercent != nil ||
            chamberPercent != nil
    }
}

private struct FanRowLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) {
            configuration.icon.frame(width: 16)
            configuration.title
        }
    }
}

private struct ChamberTemperatureAdvisoryRow: View {
    let advisories: [PrinterAlert]
    @State private var showsDetails = false
    @Environment(\.colorScheme) private var colorScheme

    private var detailsAction: LocalizedStringKey {
        showsDetails ? "Hide chamber temperature details" : "Show chamber temperature details"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label("High chamber temperature", systemImage: "thermometer.high")
                    .labelStyle(FanRowLabelStyle())
                Spacer(minLength: 4)
                Button {
                    showsDetails.toggle()
                } label: {
                    Image(systemName: showsDetails ? "info.circle.fill" : "info.circle")
                        .imageScale(.large)
                        .frame(width: 20, height: 20)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(detailsAction)
                .help(Text(detailsAction))
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(colorScheme == .light ? Color(red: 0.62, green: 0.28, blue: 0) : .orange)

            if showsDetails {
                Text(verbatim: advisories.map(\.title).joined(separator: "\n"))
                    .font(.caption)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct FanStatusLine: View {
    let fans: PrinterFanStatus
    let airductMode: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Label(title, systemImage: "fan")
                .labelStyle(FanRowLabelStyle())
                .fixedSize(horizontal: false, vertical: true)
            if fans.hasVisibleValue {
                Spacer(minLength: 0)
                PanelNumericText(speedText)
                    .multilineTextAlignment(.trailing)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .accessibilityElement(children: .combine)
        .help(helpText)
    }

    private var title: String {
        guard let airductMode else {
            return L10n.string("Fan")
        }
        return AirductModeText.value(for: airductMode)
    }

    private var speedText: String {
        let activeFans = fanLines(showingZeroValues: false)
        return activeFans.isEmpty ? L10n.string("Off") : activeFans.joined(separator: " / ")
    }

    private var helpText: String {
        ([title] + fanLines(showingZeroValues: true)).joined(separator: "\n")
    }

    private func fanLines(showingZeroValues: Bool) -> [String] {
        [
            fanLine("Part", fans.partCoolingPercent, showingZeroValues: showingZeroValues),
            fanLine("Aux", fans.auxiliaryPercent, showingZeroValues: showingZeroValues),
            fanLine(chamberFanName, fans.chamberPercent, showingZeroValues: showingZeroValues)
        ].compactMap(\.self)
    }

    private var chamberFanName: String {
        AirductModeText.isHeating(airductMode) ? "Heating" : "Exhaust"
    }

    private func fanLine(_ name: String, _ percent: Int?, showingZeroValues: Bool) -> String? {
        guard let percent, showingZeroValues || percent > 0 else {
            return nil
        }
        return "\(L10n.string(name)) \(percent)%"
    }
}

struct VideoPreviewView: View {
    let url: URL?

    var body: some View {
        NativeVideoPreviewView(url: url)
    }
}
