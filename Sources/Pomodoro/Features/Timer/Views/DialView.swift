import SwiftUI

extension EnvironmentValues {
    @Entry var showsCompletionGlow = false
}

/// The 60-division tick ring has three tiers: quarter divisions (every 15th),
/// every fifth division (the remaining 8 medium marks), and single divisions
/// (the other 48 minor marks).
enum DialTickTier: Equatable {
    case quarterDivision
    case everyFifthDivision
    case singleDivision

    init(divisionIndex index: Int) {
        if index % 15 == 0 {
            self = .quarterDivision
        } else if index % 5 == 0 {
            self = .everyFifthDivision
        } else {
            self = .singleDivision
        }
    }

    func length(size: CGFloat) -> CGFloat {
        switch self {
        case .quarterDivision: max(4.2, size * 0.041)
        case .everyFifthDivision: max(3.2, size * 0.0315)
        case .singleDivision: max(2.2, size * 0.022)
        }
    }

    func lineWidth(increasedContrast: Bool) -> CGFloat {
        switch self {
        case .quarterDivision: increasedContrast ? 1.45 : 1.25
        case .everyFifthDivision: increasedContrast ? 1.20 : 1.00
        case .singleDivision: increasedContrast ? 0.95 : 0.75
        }
    }

    func inkOpacity(increasedContrast: Bool) -> Double {
        switch self {
        case .quarterDivision: increasedContrast ? 0.78 : 0.62
        case .everyFifthDivision: increasedContrast ? 0.62 : 0.46
        case .singleDivision: increasedContrast ? 0.46 : 0.30
        }
    }
}

struct DialView: View {
    let timeText: String
    /// Elapsed fraction of the active interval. The ring shows its complement
    /// while `showsCountdown` is true.
    let progress: Double
    let accent: Color
    let size: CGFloat
    /// Whether an interval is active. The ring is empty otherwise; the readout
    /// uses the countdown transition only while true.
    var showsCountdown = false
    @Environment(\.showsCompletionGlow) private var showsCompletionGlow
    /// Changes when the user selects another idle mode, so a mode change still
    /// runs the readout transition when both modes share the same duration.
    var readoutIdentity = 0
    let accessibilityLabel: String
    let accessibilityValue: String
    let ambient: AmbientPose

    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// The duration that is leaving, drawn beside the incoming one until it
    /// has cleared the plaque.
    @State private var leavingText: String?
    @State private var leavingOffset = 0.0
    @State private var enteringOffset = 0.0
    @State private var swapGeneration = 0
    /// Completion Start replaces its dial with this one, so begin empty and
    /// animate to full without delaying the already-running timer.
    @State private var isSweeping: Bool
    @State private var sweepProgress = 0.0

    private static let sweepDuration: TimeInterval = 0.3

    private struct ReadoutTransition: Equatable {
        let text: String
        let identity: Int
    }

    init(
        timeText: String,
        progress: Double,
        accent: Color,
        size: CGFloat,
        showsCountdown: Bool = false,
        readoutIdentity: Int = 0,
        accessibilityLabel: String,
        accessibilityValue: String,
        ambient: AmbientPose,
        sweepsOnAppear: Bool = false
    ) {
        self.timeText = timeText
        self.progress = progress
        self.accent = accent
        self.size = size
        self.showsCountdown = showsCountdown
        self.readoutIdentity = readoutIdentity
        self.accessibilityLabel = accessibilityLabel
        self.accessibilityValue = accessibilityValue
        self.ambient = ambient
        _isSweeping = State(initialValue: sweepsOnAppear)
    }

    private var palette: Palette { Palette.forScheme(scheme) }
    private var travelScale: CGFloat { scheme == .dark ? 1.3 : 1.0 }

    var body: some View {
        let channelWidth = max(8, size * 0.044)
        let channelOuter = size / 2 - 1
        let channelInner = channelOuter - channelWidth
        let channelCenter = channelOuter - channelWidth / 2
        let channelPadding = size / 2 - channelCenter
        let faceInset = size / 2 - channelInner
        let tickOuter = channelInner - 1.4
        let plaqueDiameter = size * (size < 200 ? 0.55 : 0.51)
        let elapsedProgress = min(max(progress, 0), 1)
        let remainingProgress = showsCountdown ? 1 - elapsedProgress : 0
        let ringProgress = isSweeping ? sweepProgress : remainingProgress
        let isIncreasedContrast = contrast == .increased
        let channelFill = scheme == .dark ? palette.bone : palette.paper

        ZStack {
            Circle()
                .fill(palette.boneTop)
                .shadow(
                    color: .black.opacity(scheme == .dark ? 0.35 : 0.13),
                    radius: 6,
                    x: ambient.dialShadowX * travelScale,
                    y: 3
                )
                .animation(reduceMotion ? nil : AmbientMotion.curve, value: ambient)

            AmbientCircleFace(
                center: ambient.dialCenter,
                colors: [
                    palette.plaque,
                    palette.boneTop,
                    palette.paper.opacity(0.72)
                ],
                startRadius: 4,
                endRadius: size * 0.62
            )
                .padding(faceInset)
                .animation(reduceMotion ? nil : AmbientMotion.curve, value: ambient)

            // The brass fill track is gone: the rim is a recessed cream channel
            // between two thin brass edges. The panel sits in that channel; the
            // empty channel is the idle and completed state.
            Circle()
                .stroke(channelFill, style: StrokeStyle(lineWidth: channelWidth))
                .padding(channelPadding)

            Circle()
                .strokeBorder(
                    .black.opacity(
                        scheme == .dark
                            ? (isIncreasedContrast ? 0.34 : 0.24)
                            : (isIncreasedContrast ? 0.14 : 0.08)
                    ),
                    lineWidth: isIncreasedContrast ? 1.6 : 1.2
                )
                .padding(size / 2 - channelOuter + 0.6)

            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height / 2)
                for index in 0..<60 {
                    let tier = DialTickTier(divisionIndex: index)
                    let angle = Angle.degrees(Double(index) * 6 - 90)
                    let inner = tickOuter - tier.length(size: size)
                    var path = Path()
                    path.move(to: point(center: center, radius: inner, angle: angle))
                    path.addLine(to: point(center: center, radius: tickOuter, angle: angle))
                    let color = palette.ink.opacity(
                        tier.inkOpacity(increasedContrast: isIncreasedContrast)
                    )
                    context.stroke(
                        path,
                        with: .color(color),
                        style: StrokeStyle(
                            lineWidth: tier.lineWidth(increasedContrast: isIncreasedContrast),
                            lineCap: .round
                        )
                    )
                }
            }
            .frame(width: size, height: size)
            .accessibilityHidden(true)

            Circle()
                .trim(from: 0, to: ringProgress)
                .stroke(
                    accent,
                    style: StrokeStyle(
                        lineWidth: max(4.0, size * 0.028),
                        lineCap: .butt
                    )
                )
                .rotationEffect(.degrees(-90))
                .padding(channelPadding)
                // Ready and completed snap empty; only an active interval
                // animates its sweep or drain.
                .animation(
                    reduceMotion || !showsCountdown || isSweeping
                        ? nil
                        : .linear(duration: 0.3),
                    value: remainingProgress
                )
                .animation(reduceMotion ? nil : AmbientMotion.curve, value: accent)
                .accessibilityHidden(true)

            Circle()
                .strokeBorder(
                    palette.brass.opacity(isIncreasedContrast ? 1 : 0.95),
                    lineWidth: isIncreasedContrast ? 1.2 : 1.0
                )
                .padding(0.2)

            Circle()
                .strokeBorder(
                    palette.brass.opacity(isIncreasedContrast ? 1 : 0.95),
                    lineWidth: isIncreasedContrast ? 1.1 : 0.9
                )
                .padding(faceInset)

            plaque(diameter: plaqueDiameter)
        }
        .frame(width: size, height: size)
        .background {
            if showsCompletionGlow {
                Circle()
                    .stroke(accent.opacity(0.55), lineWidth: 9)
                    .blur(radius: 9)
                    .transition(.opacity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(accessibilityLabel))
        .accessibilityValue(Text(accessibilityValue))
        .task {
            guard isSweeping else { return }
            await Task.yield()
            withAnimation(.linear(duration: Self.sweepDuration)) {
                sweepProgress = 1
            }
            try? await Task.sleep(
                nanoseconds: UInt64(Self.sweepDuration * 1_000_000_000)
            )
            guard !Task.isCancelled else { return }
            withTransaction(Transaction(animation: nil)) {
                isSweeping = false
            }
        }
    }

    private func plaque(diameter: CGFloat) -> some View {
        ZStack {
            AmbientCircleFace(
                center: ambient.plaqueCenter,
                colors: [palette.plaque, palette.boneTop],
                startRadius: 2,
                endRadius: diameter * 0.62
            )
                .overlay {
                    AmbientCircleFace(
                        center: ambient.plaqueCenter,
                        colors: [
                            Color.white.opacity(scheme == .dark ? 0.14 : 0.42),
                            .clear
                        ],
                        startRadius: 0,
                        endRadius: diameter * 0.62
                    )
                }
                .overlay {
                    AmbientCircleFace(
                        center: ambient.plaqueShadeCenter,
                        colors: [
                            Color.black.opacity(scheme == .dark ? 0.14 : 0.05),
                            .clear
                        ],
                        startRadius: 0,
                        endRadius: diameter * 0.62
                    )
                }
                .overlay {
                    Circle()
                        .strokeBorder(palette.brass.opacity(0.55), lineWidth: 0.9)
                }
                .shadow(
                    color: .black.opacity(scheme == .dark ? 0.32 : 0.10),
                    radius: 4,
                    x: ambient.plaqueShadowX * travelScale,
                    y: 2
                )
                .animation(reduceMotion ? nil : AmbientMotion.curve, value: ambient)

            timeReadout(diameter: diameter)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: diameter * 0.94)
        }
        .frame(width: diameter, height: diameter)
    }

    /// The digits roll while a countdown ticks. A ready duration instead
    /// leaves through one side of the plaque while the next one arrives
    /// through the other, like a strip passing behind a window.
    @ViewBuilder
    private func timeReadout(diameter: CGFloat) -> some View {
        let font = Typo.digits(diameter * 0.295)

        if showsCountdown {
            Text(timeText)
                .font(font)
                .foregroundStyle(palette.ink)
                .contentTransition(reduceMotion ? .identity : .numericText(countsDown: true))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.25), value: timeText)
        } else {
            ZStack {
                if let leavingText {
                    Text(leavingText)
                        .font(font)
                        .foregroundStyle(palette.ink)
                        .offset(x: leavingOffset)
                }
                Text(timeText)
                    .font(font)
                    .foregroundStyle(palette.ink)
                    .offset(x: enteringOffset)
            }
            // The plaque is the window the strip passes behind, so a
            // half-slid number is cut at its edge rather than floating over
            // the face.
            .frame(width: diameter * 0.94)
            .clipped()
            .onChange(
                of: ReadoutTransition(text: timeText, identity: readoutIdentity)
            ) { old, new in
                guard old.identity != new.identity else { return }
                let direction: CGFloat = new.identity > old.identity ? -1 : 1
                swapReadout(from: old.text, window: diameter, direction: direction)
            }
        }
    }

    private static let readoutExit = Animation.easeIn(duration: 0.15)
    private static let readoutEntry = Animation.easeOut(duration: 0.20)
    private static let entryStart = 0.15
    private static let swapEnd = 0.38

    private func swapReadout(from old: String, window: CGFloat, direction: CGFloat) {
        guard !reduceMotion, !showsCountdown else { return }
        swapGeneration += 1
        let generation = swapGeneration
        // A little more than the readout's own width, so a value clears the
        // window instead of leaving a sliver behind.
        let travel = window * 0.86 * direction

        // Park the outgoing value at rest and the incoming one offstage
        // before the strip starts to move.
        var instant = Transaction()
        instant.disablesAnimations = true
        withTransaction(instant) {
            leavingText = old
            leavingOffset = 0
            enteringOffset = -travel
        }

        DispatchQueue.main.async {
            guard generation == swapGeneration else { return }
            withAnimation(Self.readoutExit) {
                leavingOffset = travel
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.entryStart) {
                guard generation == swapGeneration else { return }
                withAnimation(Self.readoutEntry) {
                    enteringOffset = 0
                }
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.swapEnd) {
                guard generation == swapGeneration else { return }
                leavingText = nil
            }
        }
    }

    private func point(center: CGPoint, radius: CGFloat, angle: Angle) -> CGPoint {
        CGPoint(
            x: center.x + cos(angle.radians) * radius,
            y: center.y + sin(angle.radians) * radius
        )
    }
}
