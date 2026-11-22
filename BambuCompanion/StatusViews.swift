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
                Text(timingSummary(remainingMinutes: remainingMinutes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if let alert = status.alert {
                AlertBannerView(alert: alert)
            }

            LazyVGrid(columns: metricColumns, spacing: 10) {
                nozzleMetric
                BedChamberMetricView(
                    bedTemperature: temperature(status.bedTemperature),
                    bedTargetTemperature: temperature(status.targetBedTemperature),
                    chamberTemperature: status.chamberTemperature.map { temperature($0) },
                    chamberTargetTemperature: status.chamberTemperature.map { _ in
                        temperature(status.targetChamberTemperature)
                    }
                )
            }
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

    private var metricColumns: [GridItem] {
        [
            GridItem(.flexible(), spacing: 10),
            GridItem(.flexible(), spacing: 10)
        ]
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
                    Text("\(progress)%")
                        .font(.system(.title3, design: .rounded, weight: .semibold))
                }

                if let layer {
                    Text(layer)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                }
            }
            .monospacedDigit()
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

    @ViewBuilder
    private var nozzleMetric: some View {
        if status.hasDualNozzleTemperatures {
            DualNozzleMetricView(
                leftSpecification: status.leftNozzleSpecification,
                leftTemperature: nozzleTemperature(status.leftNozzleTemperature, target: status.targetLeftNozzleTemperature),
                rightSpecification: status.rightNozzleSpecification,
                rightTemperature: nozzleTemperature(status.rightNozzleTemperature, target: status.targetRightNozzleTemperature)
            )
        } else {
            let nozzleTemperature = nozzleTemperature(status.nozzleTemperature, target: status.targetNozzleTemperature)
            NozzleMetricView(specification: status.nozzleSpecification, temperature: nozzleTemperature)
                .help(nozzleTemperature.helpText)
        }
    }

    private func temperature(_ value: Double?) -> String {
        guard let value else {
            return "--"
        }
        return TemperatureText.string(value)
    }

    private func nozzleTemperature(_ value: Double?, target: Double?) -> NozzleTemperatureMetric {
        NozzleTemperatureMetric(current: value, target: target)
    }
}

struct PrinterDetailsView: View {
    let status: PrinterStatus

    var body: some View {
        if status.fans.hasVisibleValue || status.airductMode != nil || !status.amsUnits.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                if !status.amsUnits.isEmpty {
                    AMSUnitsView(units: status.amsUnits)
                }
                if status.fans.hasVisibleValue || status.airductMode != nil {
                    DisclosureGroup("Fan details") {
                        FanMetricView(fans: status.fans, airductMode: status.airductMode)
                            .padding(.top, 6)
                    }
                    .font(.caption)
                }
            }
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

private struct NozzleTemperatureMetric {
    let current: Double?
    let target: Double?

    var currentText: String {
        guard let current else {
            return "--"
        }
        return TemperatureText.string(current)
    }

    var helpText: String {
        var lines = [L10n.format("Current: %@", currentText)]
        if let target, target > 0 {
            lines.append(L10n.format("Target: %@", TemperatureText.string(target)))
        }
        return lines.joined(separator: "\n")
    }

    var color: Color {
        guard let current, let target, target > 0 else {
            return .primary
        }
        if current < target - 1 {
            return .orange
        }
        if current > target + 1 {
            return .cyan
        }
        return .primary
    }
}

private struct AMSUnitsView: View {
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
                            .frame(maxWidth: .infinity, minHeight: 34)
                    }
                }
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
                    Text(DurationText.remainingMinutes(unit.dryingRemainingMinutes))
                }
            }

            if let temperature = unit.temperature {
                HStack(spacing: 4) {
                    Image(systemName: "thermometer.medium")
                    Text(TemperatureText.string(temperature))
                }
            }

            if let humidityText {
                HStack(spacing: 4) {
                    Image(systemName: "humidity")
                    Text(humidityText)
                }
            }
        }
        .font(.system(size: 11, weight: .regular, design: .rounded))
        .imageScale(.medium)
        .foregroundStyle(unit.isDrying ? .orange : .secondary)
        .lineLimit(1)
        .minimumScaleFactor(0.75)
        .monospacedDigit()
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
    @State private var activePulse = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(slotColor)
                .frame(width: 10, height: 10)
                .overlay {
                    Circle()
                        .stroke(slotColorIsDark ? .white.opacity(0.45) : .secondary.opacity(0.45), lineWidth: 0.5)
                }

            Text(slot.material ?? "--")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(
                    slot.material == nil ? .tertiary : (slot.isActive ? .primary : .secondary)
                )
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, minHeight: 34)
        .padding(.horizontal, 6)
        .background {
            AMSSlotProgressBackground(
                colorHex: slot.colorHex,
                percent: displayRemainingPercent,
                isActive: slot.isActive
            )
        }
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .stroke(
                    slot.isActive ? Color.accentColor.opacity(activePulse ? 1 : 0.62) : Color.clear,
                    lineWidth: slot.isActive ? (activePulse ? 2.2 : 1.5) : 0
                )
        }
        .shadow(
            color: slot.isActive ? Color.accentColor.opacity(activePulse ? 0.44 : 0.18) : .clear,
            radius: slot.isActive ? (activePulse ? 7 : 2) : 0
        )
        .animation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true), value: activePulse)
        .onAppear {
            activePulse = true
        }
        .help(helpText)
    }

    private var slotColor: Color {
        guard let colorHex = slot.colorHex,
              let color = Color(hexRGB: colorHex) else {
            return .clear
        }
        return color
    }

    private var slotColorIsDark: Bool {
        guard let colorHex = slot.colorHex else {
            return false
        }
        return Color.isDark(hexRGB: colorHex)
    }

    private var displayRemainingPercent: Int? {
        if let remainingPercent = slot.remainingPercent {
            return remainingPercent
        }
        if slot.material != nil || slot.colorHex != nil {
            return 100
        }
        return nil
    }

    private var helpText: String {
        var lines: [String] = [L10n.format("Slot %d", slot.index + 1)]
        lines.append(L10n.format("Material: %@", slot.material ?? L10n.string("Empty")))
        append(L10n.string("Series"), slot.subBrands, to: &lines)
        append(L10n.string("Color"), slot.colorHex.map { "#\($0)" }, to: &lines)
        if let remainingPercent = slot.remainingPercent {
            lines.append(L10n.format("Remaining: %d%%", remainingPercent))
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

private struct AMSSlotProgressBackground: View {
    let colorHex: String?
    let percent: Int?
    let isActive: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 7)
                .fill(isActive ? Color.accentColor.opacity(0.16) : Color(NSColor.quaternaryLabelColor))

            if let percent {
                GeometryReader { proxy in
                    let width = proxy.size.width * CGFloat(percent) / 100
                    RoundedRectangle(cornerRadius: 7)
                        .fill(progressColor.opacity(progressOpacity))
                    .frame(width: width)
                    .frame(maxHeight: .infinity, alignment: .leading)
                }
                .clipShape(RoundedRectangle(cornerRadius: 7))
            }
        }
    }

    private var progressColor: Color {
        guard let colorHex else {
            return .accentColor
        }
        if Color.isNeutralGray(hexRGB: colorHex) {
            return Color(white: 0.82)
        }
        guard let color = Color(hexRGB: colorHex) else {
            return .accentColor
        }
        return color
    }

    private var progressOpacity: Double {
        switch colorScheme {
        case .dark:
            if let colorHex, Color.isDark(hexRGB: colorHex) {
                return isActive ? 0.64 : 0.52
            }
            if let colorHex,
               Color.isLight(hexRGB: colorHex) || Color.isNeutralGray(hexRGB: colorHex) {
                return isActive ? 0.20 : 0.18
            }
            return isActive ? 0.22 : 0.26
        case .light:
            return isActive ? 0.30 : 0.24
        @unknown default:
            return isActive ? 0.24 : 0.22
        }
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

    static func isNeutralGray(hexRGB: String) -> Bool {
        guard hexRGB.count == 6,
              let value = UInt32(hexRGB, radix: 16) else {
            return false
        }
        let red = Double((value >> 16) & 0xFF)
        let green = Double((value >> 8) & 0xFF)
        let blue = Double(value & 0xFF)
        let maxChannel = max(red, green, blue)
        let minChannel = min(red, green, blue)
        let brightness = (0.299 * red + 0.587 * green + 0.114 * blue)
        return maxChannel - minChannel < 18 && brightness > 80 && brightness < 190
    }

    static func isLight(hexRGB: String) -> Bool {
        guard hexRGB.count == 6,
              let value = UInt32(hexRGB, radix: 16) else {
            return false
        }
        let red = Double((value >> 16) & 0xFF)
        let green = Double((value >> 8) & 0xFF)
        let blue = Double(value & 0xFF)
        return (0.299 * red + 0.587 * green + 0.114 * blue) > 210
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

private enum MetricCardLayout {
    static let minimumContentHeight: CGFloat = 36
}

private struct MetricView: View {
    let title: LocalizedStringKey
    let value: String
    var valueColor: Color = .primary

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit())
                .foregroundStyle(valueColor)
                .lineLimit(2)
                .minimumScaleFactor(0.8)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: MetricCardLayout.minimumContentHeight,
            alignment: .leading
        )
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DynamicMetricView: View {
    let title: String
    let value: String

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.callout.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .allowsTightening(true)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: MetricCardLayout.minimumContentHeight,
            alignment: .leading
        )
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct BedChamberMetricView: View {
    let bedTemperature: String
    let bedTargetTemperature: String
    let chamberTemperature: String?
    let chamberTargetTemperature: String?

    @ViewBuilder
    var body: some View {
        if let chamberTemperature {
            HStack(spacing: 6) {
                MetricView(title: "Bed", value: bedTemperature)
                    .help(L10n.format("Target: %@", bedTargetTemperature))

                MetricView(title: "Chamber temperature", value: chamberTemperature)
                    .help(L10n.format("Target: %@", chamberTargetTemperature ?? "--"))
            }
        } else {
            MetricView(title: "Bed", value: bedTemperature)
                .help(L10n.format("Target: %@", bedTargetTemperature))
        }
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

private struct FanMetricView: View {
    let fans: PrinterFanStatus
    let airductMode: String?

    var body: some View {
        DynamicMetricView(title: title, value: value)
            .help(helpText)
    }

    private var title: String {
        guard let airductMode else {
            return L10n.string("Fan")
        }
        return AirductModeText.value(for: airductMode)
    }

    private var value: String {
        let activeFans = fanLines(showingZeroValues: false)
        if activeFans.isEmpty {
            return L10n.string("Off")
        }
        return activeFans.joined(separator: " / ")
    }

    private var helpText: String {
        fanLines(showingZeroValues: true).joined(separator: "\n")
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

private struct NozzleMetricView: View {
    let specification: NozzleSpecification?
    let temperature: NozzleTemperatureMetric

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(nozzleTitle(specification?.title))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            Text(temperature.currentText)
                .foregroundStyle(temperature.color)
                .font(.callout.monospacedDigit())
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: MetricCardLayout.minimumContentHeight,
            alignment: .leading
        )
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
    }
}

private struct DualNozzleMetricView: View {
    let leftSpecification: NozzleSpecification?
    let leftTemperature: NozzleTemperatureMetric
    let rightSpecification: NozzleSpecification?
    let rightTemperature: NozzleTemperatureMetric

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(nozzleTitle(NozzleSpecification.combinedTitle(
                left: leftSpecification,
                right: rightSpecification
            )))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)

            HStack(spacing: 3) {
                Text(L10n.string("Left"))
                    .foregroundStyle(.secondary)
                Text(leftTemperature.currentText)
                    .foregroundStyle(leftTemperature.color)
                Text("/")
                    .foregroundStyle(.secondary)
                Text(L10n.string("Right"))
                    .foregroundStyle(.secondary)
                Text(rightTemperature.currentText)
                    .foregroundStyle(rightTemperature.color)
            }
            .font(.callout.monospacedDigit())
            .lineLimit(1)
            .minimumScaleFactor(0.65)
        }
        .frame(
            maxWidth: .infinity,
            minHeight: MetricCardLayout.minimumContentHeight,
            alignment: .leading
        )
        .padding(10)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
        .help(helpText)
    }

    private var helpText: String {
        [
            L10n.format("Left: %@", helpValue(specification: leftSpecification, temperature: leftTemperature)),
            targetLine("Left target: %@", leftTemperature.target),
            L10n.format("Right: %@", helpValue(specification: rightSpecification, temperature: rightTemperature)),
            targetLine("Right target: %@", rightTemperature.target)
        ]
        .compactMap(\.self)
        .joined(separator: "\n")
    }

    private func helpValue(
        specification: NozzleSpecification?,
        temperature: NozzleTemperatureMetric
    ) -> String {
        [specification?.title, temperature.currentText].compactMap { $0 }.joined(separator: " · ")
    }

    private func targetLine(_ key: String, _ target: Double?) -> String? {
        guard let target, target > 0 else {
            return nil
        }
        return L10n.format(key, TemperatureText.string(target))
    }
}

private func nozzleTitle(_ specificationTitle: String?) -> String {
    guard let specificationTitle else {
        return L10n.string("Nozzle")
    }
    return L10n.format("%@ nozzle", specificationTitle)
}

struct VideoPreviewView: View {
    let url: URL?

    var body: some View {
        NativeVideoPreviewView(url: url)
    }
}
