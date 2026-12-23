import AppKit
import SwiftUI

enum BatteryBoltPresentationConstants {
    static let opacity = BatteryChargingAnimationProfile.boltOpacity
    static let hiddenScale: CGFloat = 0
    static let entranceDuration = BatteryChargingAnimationProfile.boltEntranceDuration
    static let exitDuration = BatteryChargingAnimationProfile.exitDuration
}

enum DuoNativeVisualConstants {
    static let inactiveElementOpacity = 0.28
    static let unknownElementOpacity = 0.28
    static let chargingColorDelay = BatteryChargingAnimationProfile.colorDelay
    static let chargingColorTransitionDuration = BatteryChargingAnimationProfile.colorTransitionDuration
    static let chargingTrackOpacity = BatteryChargingAnimationProfile.inactiveTrackOpacity
}

struct DuoGlyphView: View {
    let status: SystemStatus
    var presentation: StatusPresentation = .normal
    var metrics: DuoGlyphMetrics = .standard
    var animationsEnabled = true
    var ringPresentation: DuoPersistentRingPresentation?
    var centerStateOverride: DuoCenterState?
    var ringTransitionAnimation: Animation?
    var usesCustomRingTransition = false
    var ringColorOverride: Color?
    var batteryColorCodingEnabled = false; var showBatteryPercentage = false
    /// What the bar under the ring shows; nil shows volume.
    var barValue: IndicatorBarValue?
    /// A pause symbol in place of the bolt while macOS holds off charging.
    /// Only the desktop widget uses it; the menu bar icon keeps the bolt.
    var showsPauseOnHold = false
    var chargingBoltProgressOverride: CGFloat?
    var chargingTrackProgressOverride: CGFloat?
    var chargingColorMixOverride: CGFloat?
    var chargingGapProgressOverride: CGFloat?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage(PreferenceKeys.iconThickness) private var iconThicknessRaw = IconThickness.regular.rawValue
    @State private var centerPulseScale: CGFloat = 1
    @State private var chargingBoltProgress: CGFloat
    @State private var chargingTrackProgress: CGFloat
    @State private var chargingColorMix: CGFloat
    @State private var chargingGapProgress: CGFloat
    @State private var chargingBoltDim: CGFloat

    init(
        status: SystemStatus,
        presentation: StatusPresentation = .normal,
        metrics: DuoGlyphMetrics = .standard,
        animationsEnabled: Bool = true,
        ringPresentation: DuoPersistentRingPresentation? = nil,
        centerStateOverride: DuoCenterState? = nil,
        ringTransitionAnimation: Animation? = nil,
        usesCustomRingTransition: Bool = false,
        ringColorOverride: Color? = nil,
        batteryColorCodingEnabled: Bool = false,
        chargingBoltProgressOverride: CGFloat? = nil,
        chargingTrackProgressOverride: CGFloat? = nil,
        chargingColorMixOverride: CGFloat? = nil,
        chargingGapProgressOverride: CGFloat? = nil,
        showBatteryPercentage: Bool = false,
        barValue: IndicatorBarValue? = nil,
        showsPauseOnHold: Bool = false
    ) {
        self.barValue = barValue
        self.showsPauseOnHold = showsPauseOnHold
        self.chargingGapProgressOverride = chargingGapProgressOverride
        self.status = status
        self.presentation = presentation
        self.metrics = metrics
        self.animationsEnabled = animationsEnabled
        self.ringPresentation = ringPresentation
        self.centerStateOverride = centerStateOverride
        self.ringTransitionAnimation = ringTransitionAnimation
        self.usesCustomRingTransition = usesCustomRingTransition
        self.ringColorOverride = ringColorOverride
        self.batteryColorCodingEnabled = batteryColorCodingEnabled
        self.showBatteryPercentage = showBatteryPercentage
        self.chargingBoltProgressOverride = chargingBoltProgressOverride
        self.chargingTrackProgressOverride = chargingTrackProgressOverride
        self.chargingColorMixOverride = chargingColorMixOverride

        let state = DuoGlyphState(
            status: status,
            presentation: presentation,
            ringPresentation: ringPresentation,
            centerStateOverride: centerStateOverride,
            batteryColorCodingEnabled: batteryColorCodingEnabled
        )
        let usesPowerPresentation = state.batteryPresentation.boltPlacement != .none
        _chargingBoltProgress = State(initialValue: usesPowerPresentation ? 1 : 0)
        // The track is part of the ring itself: it is visible whenever the arc is not full.
        _chargingTrackProgress = State(initialValue: 1)
        _chargingGapProgress = State(initialValue: usesPowerPresentation ? 1 : 0)
        _chargingBoltDim = State(initialValue: state.batteryPresentation.boltDimmed ? 1 : 0)
        _chargingColorMix = State(initialValue: state.batteryPresentation.colorRole == .charging ? 1 : 0)
    }

    private var glyphState: DuoGlyphState {
        DuoGlyphState(
            status: status,
            presentation: presentation,
            ringPresentation: ringPresentation,
            centerStateOverride: centerStateOverride,
            batteryColorCodingEnabled: batteryColorCodingEnabled
        )
    }

    var body: some View {
        ZStack {
            Group {
                if glyphState.ringPresentation.mode == .adaptive {
                    DuoArcShape(
                        startDegrees: metrics.arcStartDegrees,
                        endDegrees: metrics.arcEndDegrees,
                        progress: CGFloat(glyphState.batteryProgress)
                    )
                    .stroke(ringColorOverride ?? .primary, style: ringStrokeStyle)
                    .frame(width: metrics.ringPathDiameter, height: metrics.ringPathDiameter)
                    .offset(y: metrics.ringYOffset)
                    .opacity(glyphState.batteryArcOpacity)
                    .animation(arcAnimation, value: glyphState.batteryProgress)
                    .animation(arcOpacityAnimation, value: glyphState.batteryArcOpacity)
                    .transition(.opacity)
                } else {
                    ZStack {
                        ZStack {
                            DuoArcShape(
                                startDegrees: metrics.arcStartDegrees,
                                endDegrees: metrics.arcEndDegrees,
                                progress: 1
                            )
                            .stroke(batteryArcColor, style: ringStrokeStyle)
                            .frame(width: metrics.ringPathDiameter, height: metrics.ringPathDiameter)
                            .offset(y: metrics.ringYOffset)
                            .opacity(
                                glyphState.batteryArcOpacity
                                    * DuoNativeVisualConstants.chargingTrackOpacity
                                    * Double(chargingTrackProgressOverride ?? chargingTrackProgress)
                            )
                            .animation(batteryColorFadeAnimation, value: nonChargingBatteryColorRole)

                            DuoArcShape(
                                startDegrees: metrics.arcStartDegrees,
                                endDegrees: metrics.arcEndDegrees,
                                progress: CGFloat(glyphState.batteryProgress)
                            )
                            .stroke(batteryArcColor, style: ringStrokeStyle)
                            .frame(width: metrics.ringPathDiameter, height: metrics.ringPathDiameter)
                            .offset(y: metrics.ringYOffset)
                            .opacity(glyphState.batteryArcOpacity)
                            .animation(arcAnimation, value: glyphState.batteryProgress)
                            .animation(arcOpacityAnimation, value: glyphState.batteryArcOpacity)
                            .animation(batteryColorFadeAnimation, value: nonChargingBatteryColorRole)
                        }
                        .mask {
                            DuoChargingGapMask(
                                progress: showBatteryPercentage ? 0 : (chargingGapProgressOverride ?? chargingGapProgress),
                                symbol: chargingSymbol,
                                size: chargingBoltSize,
                                offset: chargingBoltOffset,
                                dilation: metrics.ringDiameter * BatteryChargingAnimationProfile.boltGapDilationRatio,
                                numberGapVisible: showBatteryPercentage && glyphState.ringPresentation.mode != .adaptive && status.battery.percentage != nil,
                                designScale: filmDesignScale,
                                ringRadius: metrics.ringPathDiameter / 2,
                                ringWidth: ringStrokeStyle.lineWidth,
                                ringYOffset: metrics.ringYOffset
                            )
                            // The arc frame spans only the path diameter, but the centered
                            // stroke extends half a stroke width beyond it on every side.
                            // Expand the mask so the outer half of the stroke isn't clipped.
                            .padding(-metrics.arcLineWidth)
                        }

                        if !showBatteryPercentage {
                            DuoChargingBolt(
                                progress: chargingBoltProgressOverride ?? chargingBoltProgress,
                                symbol: chargingSymbol,
                                size: chargingBoltSize,
                                offset: chargingBoltOffset,
                                color: .primary,
                                opacity: chargingBoltOpacity
                            )
                        }
                    }
                    .frame(width: DuoGlyphMetrics.canvasSize, height: DuoGlyphMetrics.canvasSize)
                    .transition(.opacity)
                }
            }
            .animation(ringModeTransitionAnimation, value: glyphState.ringPresentation.mode)

            DuoCenterTransitionView(
                targetState: glyphState.centerState,
                size: metrics.wifiSymbolSize,
                ringDiameter: metrics.ringDiameter,
                ringYOffset: metrics.ringYOffset,
                centerYOffset: metrics.wifiYOffset,
                pulseScale: centerPulseScale,
                animationsEnabled: animationsEnabled,
                reduceMotion: reduceMotion
            )
            .offset(y: metrics.wifiYOffset)

            DuoDotRow(
                value: barValue ?? IndicatorBarValue(
                    level: status.audio.volume.level.map { status.audio.volume.isMuted ? 0 : $0 },
                    steps: glyphState.volumeActiveDotCount
                ),
                diameter: metrics.dotDiameter,
                ringDiameter: metrics.ringDiameter,
                rowCenterYOffset: metrics.ringYOffset,
                animationsEnabled: motionAllowed,
                isMicMuted: status.audio.inputVolume.isSilent
            )
            
            if showBatteryPercentage,
               glyphState.ringPresentation.mode != .adaptive,
               let pct = status.battery.percentage {
                Text(verbatim: "\(pct)")
                    .font(.system(size: 8 * filmDesignScale, weight: .bold))
                    .foregroundStyle(.primary)
                    .offset(y: -11 * filmDesignScale)
            }
        }
        .frame(width: DuoGlyphMetrics.canvasSize, height: DuoGlyphMetrics.canvasSize)
        .scaleEffect(metrics.overallSize / DuoGlyphMetrics.canvasSize)
        .frame(width: metrics.overallSize, height: metrics.overallSize)
        .accessibilityHidden(true)
        .task(id: glyphState.audioEventID) {
            $centerPulseScale.wrappedValue = 1
            guard glyphState.audioEventID != nil, motionAllowed else { return }
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.1)) {
                $centerPulseScale.wrappedValue = 1.055
            }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else {
                $centerPulseScale.wrappedValue = 1
                return
            }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.9)) {
                $centerPulseScale.wrappedValue = 1
            }
        }
        .onChange(of: chargingPresentationTarget) { _, target in
            let showing = target > 0
            if chargingBoltProgressOverride == nil {
                withAnimation(boltAnimation(showing: showing)) {
                    $chargingBoltProgress.wrappedValue = target
                }
            }
            if chargingGapProgressOverride == nil {
                withAnimation(gapAnimation(showing: showing)) {
                    $chargingGapProgress.wrappedValue = target
                }
            }
        }
        .onChange(of: glyphState.batteryPresentation.boltDimmed) { _, dimmed in
            let target: CGFloat = dimmed ? 1 : 0
            withAnimation(boltDimAnimation) {
                $chargingBoltDim.wrappedValue = target
            }
        }
        .task(id: chargingColorTarget) {
            guard chargingColorMixOverride == nil else { return }
            guard chargingColorMix != chargingColorTarget else { return }
            guard motionAllowed else {
                $chargingColorMix.wrappedValue = chargingColorTarget
                return
            }

            if chargingColorTarget > 0 {
                try? await Task.sleep(for: .seconds(DuoNativeVisualConstants.chargingColorDelay))
                guard !Task.isCancelled else { return }
            }
            withAnimation(chargingColorAnimation(showing: chargingColorTarget > 0)) {
                $chargingColorMix.wrappedValue = chargingColorTarget
            }
        }
        #if DEBUG
        .onChange(of: glyphState.centerState) { _, centerState in
            if centerState == .adaptiveEntry {
                NSLog("%@", "[CbarDuo Adaptive QA] sparkles displayed")
            }
        }
        #endif
    }

    private var motionAllowed: Bool {
        animationsEnabled && !reduceMotion
    }

    /// The ring is drawn 10% heavier than the reference stroke in every state
    /// (battery, charging, color-coded, adaptive).
    static let ringWeightScale: CGFloat = 1.10

    private var ringStrokeStyle: StrokeStyle {
        StrokeStyle(
            lineWidth: metrics.arcLineWidth * Self.ringWeightScale
                * IconThickness.resolve(iconThicknessRaw).ringWidthMultiplier,
            lineCap: .round,
            lineJoin: .round
        )
    }

    private var batteryArcColor: Color {
        if effectiveChargingColorMix > 0 {
            let base = nsColor(for: nonChargingBatteryColorRole)
            let mixed = base.blended(
                withFraction: effectiveChargingColorMix,
                of: .systemGreen
            ) ?? .systemGreen
            return Color(nsColor: mixed)
        }

        switch BatteryRingPresentation.resolve(battery: status.battery, colorCodingEnabled: batteryColorCodingEnabled).colorRole {
        case .charging: return Color(nsColor: nsColor(for: nonChargingBatteryColorRole))
        case .lowPowerMode: return Color(nsColor: .systemYellow)
        case .lowBattery: return Color(nsColor: .systemRed)
        case .monochrome: break
        }

        switch glyphState.feedback {
        case .charging, .lowBattery: return .primary
        case .none, .audioConnected: return ringColorOverride ?? .primary
        }
    }

    private var arcAnimation: Animation? {
        guard motionAllowed else { return nil }
        if usesCustomRingTransition { return ringTransitionAnimation }
        return layerAnimation
    }

    private var arcOpacityAnimation: Animation? {
        guard motionAllowed else { return nil }
        return usesCustomRingTransition ? ringTransitionAnimation : layerAnimation
    }

    private var layerAnimation: Animation? {
        motionAllowed ? AnimationConstants.content : nil
    }

    private var ringModeTransitionAnimation: Animation? {
        motionAllowed ? .easeInOut(duration: 0.32) : nil
    }

    private var chargingBoltOffset: CGSize {
        if chargingSymbol == .pause {
            // Level with the ring's two ends, which sit lower than its top.
            let radius = metrics.ringPathDiameter / 2
            let angle = DuoChargingSymbol.pauseGapAngle(size: chargingBoltSize, ringRadius: radius, ringWidth: ringStrokeStyle.lineWidth)
            return CGSize(width: 0, height: metrics.ringYOffset - cos(angle) * radius)
        }
        let point = DuoRingGeometry.chargingBoltPoint(metrics: metrics)
        return CGSize(
            width: point.x,
            height: point.y
        )
    }

    private var chargingBoltSize: CGFloat {
        metrics.ringDiameter * BatteryChargingAnimationProfile.boltFontSizeRatio
    }

    /// Ratio between the current glyph metrics and the standard menu-bar
    /// metrics. Every caller that enlarges the glyph scales the design
    /// fields (menu-bar icon size via scaled(by:), the film stage, the
    /// desktop widget), and the few hard-coded design-space values
    /// (percentage label, number-gap mask) must follow that scale or they
    /// render at standard size inside an enlarged glyph. At Extra Large
    /// icon size the un-scaled number gap no longer reaches the enlarged
    /// arc, leaving a stray arc segment above the percentage digits
    /// (Threads report by @lnobre, 2026-11-07).
    private var filmDesignScale: CGFloat {
        metrics.ringDiameter / DuoGlyphMetrics.standard.ringDiameter
    }

    private var chargingBoltOpacity: Double {
        let dimDepth = 1 - BatteryChargingAnimationProfile.fullChargeBoltOpacity
        return BatteryBoltPresentationConstants.opacity * (1 - dimDepth * Double(chargingBoltDim))
    }

    private var batteryColorFadeAnimation: Animation? {
        motionAllowed
            ? .easeOut(duration: BatteryChargingAnimationProfile.lowBatteryColorFadeDuration)
            : nil
    }

    private var boltDimAnimation: Animation? {
        guard motionAllowed else { return nil }
        return .timingCurve(
            0.2, 0.3, 0.2, 1,
            duration: BatteryChargingAnimationProfile.fullChargeDimDuration
        )
    }

    private func gapAnimation(showing: Bool) -> Animation? {
        guard motionAllowed else { return nil }
        if showing {
            return .timingCurve(
                0.33, 1, 0.68, 1,
                duration: BatteryChargingAnimationProfile.boltGapEntranceDuration
            )
            .delay(BatteryChargingAnimationProfile.boltGapDelay)
        }
        return .timingCurve(0.4, 0, 0.2, 1, duration: BatteryChargingAnimationProfile.boltGapExitDuration)
    }

    private var chargingSymbol: DuoChargingSymbol.Kind {
        showsPauseOnHold && status.battery.isChargingOnHold ? .pause : .bolt
    }

    private var chargingPresentationTarget: CGFloat {
        glyphState.batteryPresentation.boltPlacement == .none ? 0 : 1
    }

    private var chargingColorTarget: CGFloat {
        glyphState.batteryPresentation.colorRole == .charging ? 1 : 0
    }

    private var effectiveChargingColorMix: CGFloat {
        chargingColorMixOverride ?? chargingColorMix
    }

    private var nonChargingBatteryColorRole: BatteryRingColorRole {
        guard batteryColorCodingEnabled else { return .monochrome }
        let battery = status.battery
        if battery.isPluggedIn { return .monochrome }
        if battery.isLowPowerModeEnabled { return .lowPowerMode }
        if let percentage = battery.percentage, percentage < 20 { return .lowBattery }
        return .monochrome
    }

    private func nsColor(for role: BatteryRingColorRole) -> NSColor {
        switch role {
        case .charging: return .systemGreen
        case .lowPowerMode: return .systemYellow
        case .lowBattery: return .systemRed
        case .monochrome: return .labelColor
        }
    }

    private func boltAnimation(showing: Bool) -> Animation? {
        guard motionAllowed else { return nil }
        if showing {
            return .timingCurve(
                0.33, 1, 0.68, 1,
                duration: BatteryBoltPresentationConstants.entranceDuration
            )
        }
        return .timingCurve(0.4, 0, 0.2, 1, duration: BatteryBoltPresentationConstants.exitDuration)
    }

    private func trackAnimation(showing: Bool) -> Animation? {
        guard motionAllowed else { return nil }
        let duration = showing
            ? BatteryChargingAnimationProfile.trackEntranceDuration
            : BatteryChargingAnimationProfile.exitDuration
        return .timingCurve(0.4, 0, 0.2, 1, duration: duration)
    }

    private func chargingColorAnimation(showing: Bool) -> Animation? {
        guard motionAllowed else { return nil }
        let duration = showing
            ? DuoNativeVisualConstants.chargingColorTransitionDuration
            : BatteryChargingAnimationProfile.exitDuration
        if showing {
            return .timingCurve(0.33, 1, 0.68, 1, duration: duration)
        }
        return .timingCurve(0.4, 0, 0.2, 1, duration: duration)
    }
}

enum DuoRingGeometry {
    static func endDegrees(startDegrees: Double, endDegrees: Double, progress: Double) -> Double {
        let clampedProgress = min(max(progress, 0), 1)
        return startDegrees + (endDegrees - startDegrees) * clampedProgress
    }

    static func endpoint(
        metrics: DuoGlyphMetrics,
        progress: Double,
        radialOffset: CGFloat = 0
    ) -> CGPoint {
        let degrees = endDegrees(
            startDegrees: metrics.arcStartDegrees,
            endDegrees: metrics.arcEndDegrees,
            progress: progress
        )
        let radians = degrees * .pi / 180
        let radius = metrics.ringPathDiameter / 2 + radialOffset
        return CGPoint(
            x: CGFloat(cos(radians)) * radius,
            y: CGFloat(sin(radians)) * radius + metrics.ringYOffset
        )
    }

    static func midpoint(metrics: DuoGlyphMetrics, radialOffset: CGFloat = 0) -> CGPoint {
        endpoint(metrics: metrics, progress: 0.5, radialOffset: radialOffset)
    }

    static func chargingBoltPoint(metrics: DuoGlyphMetrics) -> CGPoint {
        let point = midpoint(
            metrics: metrics,
            radialOffset: metrics.ringDiameter * BatteryChargingAnimationProfile.boltRadialOffsetRatio
        )
        return CGPoint(
            x: point.x + metrics.ringDiameter * BatteryChargingAnimationProfile.boltHorizontalOffsetRatio,
            y: point.y
        )
    }
}

struct DuoCenterTransitionView: View {
    let targetState: DuoCenterState
    let size: CGFloat
    let ringDiameter: CGFloat
    let ringYOffset: CGFloat
    let centerYOffset: CGFloat
    let pulseScale: CGFloat
    let animationsEnabled: Bool
    let reduceMotion: Bool

    @State private var displayedState: DuoCenterState
    @State private var outgoingState: DuoCenterState?
    @State private var transitionProgress: CGFloat = 1

    init(
        targetState: DuoCenterState,
        size: CGFloat,
        ringDiameter: CGFloat,
        ringYOffset: CGFloat,
        centerYOffset: CGFloat,
        pulseScale: CGFloat,
        animationsEnabled: Bool,
        reduceMotion: Bool
    ) {
        self.targetState = targetState
        self.size = size
        self.ringDiameter = ringDiameter
        self.ringYOffset = ringYOffset
        self.centerYOffset = centerYOffset
        self.pulseScale = pulseScale
        self.animationsEnabled = animationsEnabled
        self.reduceMotion = reduceMotion
        _displayedState = State(initialValue: targetState)
    }

    var body: some View {
        DuoCenterTransitionLayer(
            outgoingState: outgoingState,
            incomingState: displayedState,
            progress: transitionProgress,
            pulseScale: pulseScale,
            size: size,
            ringDiameter: ringDiameter,
            wifiVerticalAdjustment: DuoWiFiReferenceGeometry.verticalAdjustment(
                ringDiameter: ringDiameter,
                ringYOffset: ringYOffset,
                centerYOffset: centerYOffset
            ),
            usesSpatialMotion: !reduceMotion
        )
        .onChange(of: targetState) { _, newState in
            transition(to: newState)
        }
        .task(id: targetState) {
            try? await Task.sleep(for: .milliseconds(270))
            guard !Task.isCancelled else { return }
            $outgoingState.wrappedValue = nil
        }
    }

    private func transition(to newState: DuoCenterState) {
        guard newState != displayedState else { return }
        guard animationsEnabled else {
            $outgoingState.wrappedValue = nil
            $displayedState.wrappedValue = newState
            $transitionProgress.wrappedValue = 1
            return
        }

        $outgoingState.wrappedValue = displayedState
        $displayedState.wrappedValue = newState
        $transitionProgress.wrappedValue = 0
        withAnimation(.easeInOut(duration: 0.25)) {
            $transitionProgress.wrappedValue = 1
        }
    }
}

struct DuoCenterTransitionLayer: View {
    let outgoingState: DuoCenterState?
    let incomingState: DuoCenterState
    let progress: CGFloat
    let pulseScale: CGFloat
    let size: CGFloat
    let ringDiameter: CGFloat
    let wifiVerticalAdjustment: CGFloat
    let usesSpatialMotion: Bool

    init(
        outgoingState: DuoCenterState?,
        incomingState: DuoCenterState,
        progress: CGFloat,
        pulseScale: CGFloat,
        size: CGFloat,
        ringDiameter: CGFloat = DuoGlyphMetrics.standard.ringDiameter,
        wifiVerticalAdjustment: CGFloat = DuoWiFiReferenceGeometry.verticalAdjustment(
            ringDiameter: DuoGlyphMetrics.standard.ringDiameter,
            ringYOffset: DuoGlyphMetrics.standard.ringYOffset,
            centerYOffset: DuoGlyphMetrics.standard.wifiYOffset
        ),
        usesSpatialMotion: Bool
    ) {
        self.outgoingState = outgoingState
        self.incomingState = incomingState
        self.progress = progress
        self.pulseScale = pulseScale
        self.size = size
        self.ringDiameter = ringDiameter
        self.wifiVerticalAdjustment = wifiVerticalAdjustment
        self.usesSpatialMotion = usesSpatialMotion
    }

    var body: some View {
        ZStack {
            if let outgoingState {
                DuoCenterGlyph(
                    state: outgoingState,
                    size: size,
                    ringDiameter: ringDiameter,
                    wifiVerticalAdjustment: wifiVerticalAdjustment
                )
                    .opacity(1 - progress)
                    .scaleEffect(usesSpatialMotion ? 1 - (0.1 * progress) : 1)
                    .offset(
                        x: usesSpatialMotion ? -travelDistance * progress : 0,
                        y: usesSpatialMotion ? -travelDistance * progress : 0
                    )
            }

            DuoCenterGlyph(
                state: incomingState,
                size: size,
                ringDiameter: ringDiameter,
                wifiVerticalAdjustment: wifiVerticalAdjustment
            )
                .opacity(progress)
                .scaleEffect((usesSpatialMotion ? 0.9 + (0.1 * progress) : 1) * incomingPulseScale)
                .offset(
                    x: usesSpatialMotion ? travelDistance * (1 - progress) : 0,
                    y: usesSpatialMotion ? travelDistance * (1 - progress) : 0
                )
        }
        .frame(width: size * 1.65, height: size * 1.4)
    }

    private var incomingPulseScale: CGFloat {
        incomingState.isTemporaryAudioState ? pulseScale : 1
    }

    // The standard glyph is scaled from a 32 pt design canvas to 24 pt in the menu bar.
    // This produces an effective two-point displacement at the installed size.
    private var travelDistance: CGFloat {
        size * 0.215
    }
}

struct DuoArcShape: Shape {
    let startDegrees: Double
    let endDegrees: Double
    var progress: CGFloat

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var visibleEndDegrees: Double {
        DuoRingGeometry.endDegrees(
            startDegrees: startDegrees,
            endDegrees: endDegrees,
            progress: Double(progress)
        )
    }

    func path(in rect: CGRect) -> Path {
        let clampedProgress = min(max(progress, 0), 1)
        guard clampedProgress > 0 else { return Path() }

        let center = CGPoint(x: rect.midX, y: rect.midY)
        let radius = min(rect.width, rect.height) / 2
        let sampleCount = 72

        var path = Path()
        for index in 0...sampleCount {
            let sampleProgress = Double(index) / Double(sampleCount)
            let degrees = startDegrees + (visibleEndDegrees - startDegrees) * sampleProgress
            let radians = degrees * .pi / 180
            let point = CGPoint(
                x: center.x + CGFloat(cos(radians)) * radius,
                y: center.y + CGFloat(sin(radians)) * radius
            )

            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

struct DuoCenterGlyph: View {
    let state: DuoCenterState
    let size: CGFloat
    let ringDiameter: CGFloat
    let wifiVerticalAdjustment: CGFloat

    var body: some View {
        Group {
            if case let .wifi(level) = state {
                DuoWiFiGlyph(
                    level: level,
                    ringDiameter: ringDiameter,
                    verticalAdjustment: wifiVerticalAdjustment
                )
            } else if case .ethernet = state {
                DuoEthernetGlyph(size: size, color: glyphColor)
            } else if case .vpn = state {
                DuoVPNGlyph(size: size)
            } else {
                Image(systemName: Self.symbolName(for: state))
                    .font(.system(size: symbolSize, weight: .semibold))
                    .symbolRenderingMode(.monochrome)
            }
        }
        .foregroundStyle(glyphColor)
        .opacity(symbolOpacity)
        .frame(width: size * 1.65, height: size * 1.4)
    }

    static func symbolName(for state: DuoCenterState) -> String {
        switch state {
        case .wifi: "wifi"
        case .ethernet: "cable.connector.horizontal"
        case .vpn: DuoVPNGlyph.fallbackSymbol
        case .offline: "network.slash"
        case .other: "ellipsis.circle"
        case .unavailable: "network.slash"
        case .airPodsPro: "airpodspro"
        case .airPodsMax: "airpodsmax"
        case .airPods: "airpods"
        case .headphones: "headphones"
        case .audioDevice: "speaker.wave.2"
        case .adaptiveBrightness: "sun.max.fill"
        case .performanceCPU: "cpu"
        case .performanceMemory: "memorychip"
        case .performanceThermal: "thermometer.medium"
        case .adaptiveEntry: "sparkles"
        }
    }

    private var symbolSize: CGFloat {
        switch state {
        case .ethernet, .vpn, .other, .airPodsPro, .airPodsMax, .airPods, .headphones, .audioDevice,
             .adaptiveBrightness, .performanceCPU, .performanceMemory, .performanceThermal, .adaptiveEntry:
            size * 0.92
        case .wifi, .offline, .unavailable: size
        }
    }

    private var symbolOpacity: Double {
        state == .unavailable ? 0.34 : 1
    }

    private var glyphColor: Color {
        state.isTemporaryAudioState ? .accentColor.opacity(0.86) : .primary
    }
}

enum DuoWiFiVisualStyle {
    enum Band: Int, CaseIterable {
        case core
        case middle
        case outer
    }

    static func opacity(for band: Band, level: WiFiSignalLevel) -> Double {
        let activeBandCount: Int
        switch level {
        case .strong: activeBandCount = 3
        case .medium: activeBandCount = 2
        case .weak: activeBandCount = 1
        case .disconnected, .disabled, .unavailable: activeBandCount = 0
        }
        return band.rawValue < activeBandCount ? 1 : DuoNativeVisualConstants.inactiveElementOpacity
    }
}

enum DuoWiFiReferenceGeometry {
    // Measured from Apple's iPhone Duo product photography: a least-squares fit of the status glyph
    // (residual below 1 % of the ring diameter). Every value is normalised to the outer ring diameter
    // (D = 1) and measured from the centre of the ring, so the Wi-Fi mark always sits where Apple's does.
    static let apexYRatio: CGFloat = 0.128157
    static let outerArcRadiusRatio: CGFloat = 0.268964
    static let middleArcRadiusRatio: CGFloat = 0.155314
    static let strokeWidthRatio: CGFloat = 0.060540
    static let arcHalfSpanDegrees: Double = 43.673
    static let coreRadiusRatio: CGFloat = 0.059620
    static let coreHalfAngleDegrees: Double = 59.232
    static let coreCornerRadiusRatio: CGFloat = 0.011273

    /// The Wi-Fi mark is drawn around the ring centre, so the only correction needed is the distance
    /// between the ring centre and the centre the enclosing view is laid out around.
    static func verticalAdjustment(
        ringDiameter: CGFloat,
        ringYOffset: CGFloat,
        centerYOffset: CGFloat
    ) -> CGFloat {
        ringYOffset - centerYOffset
    }
}

struct DuoWiFiGlyph: View {
    let level: WiFiSignalLevel
    let ringDiameter: CGFloat
    let verticalAdjustment: CGFloat

    var body: some View {
        let lineWidth = ringDiameter * DuoWiFiReferenceGeometry.strokeWidthRatio
        let cornerWidth = ringDiameter * DuoWiFiReferenceGeometry.coreCornerRadiusRatio * 2
        ZStack {
            DuoWiFiArcShape(radiusRatio: DuoWiFiReferenceGeometry.outerArcRadiusRatio)
                .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .opacity(DuoWiFiVisualStyle.opacity(for: .outer, level: level))
            DuoWiFiArcShape(radiusRatio: DuoWiFiReferenceGeometry.middleArcRadiusRatio)
                .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                .opacity(DuoWiFiVisualStyle.opacity(for: .middle, level: level))
            ZStack {
                DuoWiFiCoreShape().fill()
                DuoWiFiCoreShape()
                    .stroke(style: StrokeStyle(lineWidth: cornerWidth, lineCap: .round, lineJoin: .round))
            }
            .compositingGroup()
            .opacity(DuoWiFiVisualStyle.opacity(for: .core, level: level))
        }
        .frame(width: ringDiameter, height: ringDiameter)
        .offset(y: verticalAdjustment)
    }
}

/// A circular arc centred on the Wi-Fi apex, symmetric about the vertical axis.
private struct DuoWiFiArcShape: Shape {
    let radiusRatio: CGFloat

    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let center = CGPoint(
            x: rect.midX,
            y: rect.midY + side * DuoWiFiReferenceGeometry.apexYRatio
        )
        let radius = side * radiusRatio
        let span = DuoWiFiReferenceGeometry.arcHalfSpanDegrees
        let sampleCount = 48

        var path = Path()
        for index in 0...sampleCount {
            let degrees = 270 - span + (2 * span) * Double(index) / Double(sampleCount)
            let radians = degrees * .pi / 180
            let point = CGPoint(
                x: center.x + CGFloat(cos(radians)) * radius,
                y: center.y + CGFloat(sin(radians)) * radius
            )
            if index == 0 {
                path.move(to: point)
            } else {
                path.addLine(to: point)
            }
        }
        return path
    }
}

/// The solid wedge at the bottom of the Wi-Fi mark: a circular sector whose tip is the apex.
/// Its rounded corners come from stroking the outline with a round join (see `DuoWiFiGlyph`).
private struct DuoWiFiCoreShape: Shape {
    func path(in rect: CGRect) -> Path {
        let side = min(rect.width, rect.height)
        let apex = CGPoint(
            x: rect.midX,
            y: rect.midY + side * DuoWiFiReferenceGeometry.apexYRatio
        )
        let radius = side * DuoWiFiReferenceGeometry.coreRadiusRatio
        let half = DuoWiFiReferenceGeometry.coreHalfAngleDegrees
        let sampleCount = 24

        var path = Path()
        path.move(to: apex)
        for index in 0...sampleCount {
            let degrees = 270 - half + (2 * half) * Double(index) / Double(sampleCount)
            let radians = degrees * .pi / 180
            path.addLine(
                to: CGPoint(
                    x: apex.x + CGFloat(cos(radians)) * radius,
                    y: apex.y + CGFloat(sin(radians)) * radius
                )
            )
        }
        path.closeSubpath()
        return path
    }
}

private extension DuoCenterState {
    var isTemporaryAudioState: Bool {
        switch self {
        case .airPodsPro, .airPodsMax, .airPods, .headphones, .audioDevice: true
        case .wifi, .ethernet, .vpn, .offline, .other, .unavailable,
             .adaptiveBrightness, .performanceCPU, .performanceMemory, .performanceThermal, .adaptiveEntry:
            false
        }
    }
}

/// The bar under the ring: volume by default, or network activity, memory or
/// disk (Settings → Indicator → Bar), drawn dotted, solid or segmented.
struct DuoDotRow: View {
    let value: IndicatorBarValue
    let diameter: CGFloat
    let ringDiameter: CGFloat
    let rowCenterYOffset: CGFloat
    let animationsEnabled: Bool
    /// Red while the microphone is muted, whatever the bar shows.
    var isMicMuted = false
    /// Fixed style/fill (previews, tests); nil follows the preferences.
    var styleOverride: IndicatorBarStyle?
    var fillOverride: IndicatorBarFill?

    @AppStorage(PreferenceKeys.barStyle) private var styleRaw = IndicatorBarStyle.dotted.rawValue
    @AppStorage(PreferenceKeys.barFill) private var fillRaw = IndicatorBarFill.classic.rawValue

    init(
        value: IndicatorBarValue,
        diameter: CGFloat,
        ringDiameter: CGFloat,
        rowCenterYOffset: CGFloat,
        animationsEnabled: Bool,
        isMicMuted: Bool = false,
        styleOverride: IndicatorBarStyle? = nil,
        fillOverride: IndicatorBarFill? = nil
    ) {
        self.value = value
        self.diameter = diameter
        self.ringDiameter = ringDiameter
        self.rowCenterYOffset = rowCenterYOffset
        self.animationsEnabled = animationsEnabled
        self.isMicMuted = isMicMuted
        self.styleOverride = styleOverride
        self.fillOverride = fillOverride
    }

    /// The original four volume dots for a step count.
    init(activeCount: Int?, diameter: CGFloat, ringDiameter: CGFloat, rowCenterYOffset: CGFloat, animationsEnabled: Bool) {
        self.init(
            value: IndicatorBarValue(level: activeCount.map { Double($0) / 4 }, steps: activeCount),
            diameter: diameter,
            ringDiameter: ringDiameter,
            rowCenterYOffset: rowCenterYOffset,
            animationsEnabled: animationsEnabled,
            styleOverride: .dotted,
            fillOverride: .classic
        )
    }

    private var style: IndicatorBarStyle {
        styleOverride ?? IndicatorBarStyle(rawValue: styleRaw) ?? .dotted
    }

    private var fill: IndicatorBarFill {
        fillOverride ?? IndicatorBarFill(rawValue: fillRaw) ?? .classic
    }

    var body: some View {
        ZStack {
            switch style {
            case .dotted:
                ForEach(0..<IndicatorBarValue.segmentCount, id: \.self) { dot($0) }
            case .segmented:
                ForEach(0..<IndicatorBarValue.segmentCount, id: \.self) { segment($0) }
            case .solid:
                solid
            }
        }
        .frame(width: ringDiameter, height: ringDiameter)
        .foregroundStyle(isMicMuted ? AnyShapeStyle(Color(nsColor: .systemRed)) : AnyShapeStyle(.primary))
        .animation(animationsEnabled ? fill.animation : nil, value: value)
        .animation(animationsEnabled ? fill.animation : nil, value: isMicMuted)
    }

    /// Empty parts are stronger in red, or a bar at zero would hardly show it.
    private var inactiveOpacity: Double {
        isMicMuted ? 0.65 : DuoVolumeIndicatorGeometry.inactiveOpacity
    }

    private var unknownOpacity: Double {
        isMicMuted ? 0.65 : DuoVolumeIndicatorGeometry.unknownOpacity
    }

    /// Opacity of segment `index`: full when filled, faint when empty, and in
    /// between for the partly filled one with the Fade style.
    func opacity(for index: Int) -> Double {
        guard let progress = value.progress(ofSegment: index, fill: fill) else {
            return unknownOpacity
        }
        let active = DuoVolumeIndicatorGeometry.activeOpacity
        let inactive = inactiveOpacity
        if fill == .grow { return inactive }
        return inactive + (active - inactive) * progress
    }

    private var unknown: Bool { value.level == nil && value.steps == nil }

    // MARK: Dotted

    private func dot(_ index: Int) -> some View {
        let center = CGSize(
            width: ringDiameter * DuoVolumeIndicatorGeometry.centerXOffsets[index],
            height: rowCenterYOffset + ringDiameter * DuoVolumeIndicatorGeometry.centerYOffsets[index]
        )
        let growth = fill == .grow ? (value.progress(ofSegment: index, fill: fill) ?? 0) : 0
        return ZStack {
            Circle()
                .frame(width: diameter, height: diameter)
                .opacity(opacity(for: index))
            if fill == .grow {
                Circle()
                    .frame(width: diameter, height: diameter)
                    .scaleEffect(growth)
                    .opacity(growth > 0 ? DuoVolumeIndicatorGeometry.activeOpacity : 0)
            }
        }
        .offset(center)
    }

    // MARK: Arc styles

    /// Segments span the same width the dots cover (centre line plus half a
    /// dot at each end), as square-ended dashes with small even gaps.
    private func segmentBounds(_ index: Int) -> (start: CGFloat, end: CGFloat) {
        let arcLength = max(DuoBarArc.length(ringDiameter: ringDiameter), 1)
        let overhang = (diameter * 0.5) / arcLength
        let gap = (diameter * 0.6) / arcLength
        let count = CGFloat(IndicatorBarValue.segmentCount)
        let span = 1 + 2 * overhang
        let start = -overhang + CGFloat(index) * span / count + gap / 2
        let end = -overhang + CGFloat(index + 1) * span / count - gap / 2
        return (start, max(end, start + 0.01))
    }

    private func segment(_ index: Int) -> some View {
        let (start, end) = segmentBounds(index)
        let progress = value.progress(ofSegment: index, fill: fill) ?? 0
        let filledEnd = fill == .grow ? start + (end - start) * progress : end
        return ZStack {
            arc(from: start, to: end, cap: .butt)
                .opacity(fill == .grow || unknown
                         ? (unknown ? unknownOpacity : inactiveOpacity)
                         : opacity(for: index))
            if fill == .grow, progress > 0 {
                arc(from: start, to: filledEnd, cap: .butt)
            }
        }
    }

    private var solid: some View {
        let fraction = CGFloat(value.fraction(fill: fill) ?? 0)
        return ZStack {
            arc(from: 0, to: 1)
                .opacity(unknown ? unknownOpacity : inactiveOpacity)
            if fraction > 0 {
                arc(from: 0, to: fraction)
            }
        }
    }

    private func arc(from start: CGFloat, to end: CGFloat, cap: CGLineCap = .round) -> some View {
        DuoBarArc(from: start, to: end, rowCenterYOffset: rowCenterYOffset)
            .stroke(style: StrokeStyle(lineWidth: cap == .butt ? diameter * 0.85 : diameter, lineCap: cap))
    }
}

/// The curve the four dots sit on, from the leftmost to the rightmost dot,
/// as a trimmable shape (0 = left end, 1 = right end).
struct DuoBarArc: Shape {
    var from: CGFloat
    var to: CGFloat
    var rowCenterYOffset: CGFloat

    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { AnimatablePair(from, to) }
        set { from = newValue.first; to = newValue.second }
    }

    static func length(ringDiameter: CGFloat) -> CGFloat {
        let radius = DuoVolumeIndicatorGeometry.centerRadiusRatio * ringDiameter
        return radius * CGFloat(2 * DuoVolumeIndicatorGeometry.outerAngleDegrees * .pi / 180)
    }

    func path(in rect: CGRect) -> Path {
        let ringDiameter = min(rect.width, rect.height)
        let radius = DuoVolumeIndicatorGeometry.centerRadiusRatio * ringDiameter
        let center = CGPoint(x: rect.midX, y: rect.midY + rowCenterYOffset)
        let span = DuoVolumeIndicatorGeometry.outerAngleDegrees * .pi / 180
        // Slightly beyond 0…1 so segments can reach the outer dots' edges.
        let lower = min(max(from, -0.3), 1.3), upper = min(max(to, -0.3), 1.3)
        guard upper > lower else { return Path() }
        func point(_ t: CGFloat) -> CGPoint {
            // Angle measured from straight down; negative is left of centre.
            let angle = -span + 2 * span * Double(t)
            return CGPoint(x: center.x + CGFloat(sin(angle)) * radius, y: center.y + CGFloat(cos(angle)) * radius)
        }
        var path = Path()
        let samples = 24
        path.move(to: point(lower))
        for step in 1...samples {
            path.addLine(to: point(lower + (upper - lower) * CGFloat(step) / CGFloat(samples)))
        }
        return path
    }
}

enum DuoVolumeIndicatorGeometry {
    // Measured from Apple's iPhone Duo product photography (same fit as `DuoWiFiReferenceGeometry`).
    // The four dots sit on the ring's own centre line, below the open end of the arc. All values are
    // normalised to the outer ring diameter (D = 1) and measured from the centre of the ring.
    static let indicatorDiameterRatio: CGFloat = 0.096502
    static let centerRadiusRatio: CGFloat = 0.455450
    static let innerAngleDegrees: Double = 10.813
    static let outerAngleDegrees: Double = 32.273

    /// Dot centres relative to the ring centre, left to right (y grows downward).
    static let centerXOffsets: [CGFloat] = [
        -offset(angleFromBottom: outerAngleDegrees).x,
        -offset(angleFromBottom: innerAngleDegrees).x,
        offset(angleFromBottom: innerAngleDegrees).x,
        offset(angleFromBottom: outerAngleDegrees).x
    ]
    static let centerYOffsets: [CGFloat] = [
        offset(angleFromBottom: outerAngleDegrees).y,
        offset(angleFromBottom: innerAngleDegrees).y,
        offset(angleFromBottom: innerAngleDegrees).y,
        offset(angleFromBottom: outerAngleDegrees).y
    ]
    static let activeOpacity = 1.0
    static let inactiveOpacity = 0.30
    static let unknownOpacity = 0.30

    private static func offset(angleFromBottom degrees: Double) -> CGPoint {
        let radians = degrees * .pi / 180
        return CGPoint(
            x: CGFloat(sin(radians)) * centerRadiusRatio,
            y: CGFloat(cos(radians)) * centerRadiusRatio
        )
    }
}

/// What sits in the gap at the top of the ring while connected to power.
private struct DuoChargingSymbol: View {
    enum Kind { case bolt, pause }

    let kind: Kind
    /// The bolt's font size; the pause is sized from it.
    let size: CGFloat

    /// Nearly as wide as tall, with bars as thick as the lines of the network
    /// symbol below and round like the ring's ends. Relative to `size`.
    private static let pauseHeight: CGFloat = 0.92
    private static let pauseBarWidth: CGFloat = 0.30
    private static let pauseSpacing: CGFloat = 0.25
    /// Space between the pause symbol and the ring's ends.
    private static let pauseClearance: CGFloat = 0.22

    /// Half the angle the pause symbol opens in the ring, up to where the
    /// ring's rounded ends begin.
    static func pauseGapAngle(size: CGFloat, ringRadius: CGFloat, ringWidth: CGFloat) -> CGFloat {
        let reach = size * (pauseBarWidth + pauseSpacing / 2 + pauseClearance) + ringWidth / 2
        return asin(min(reach / max(ringRadius, 1), 1))
    }

    var body: some View {
        switch kind {
        case .bolt:
            Image(systemName: "bolt.fill")
                .font(.system(size: size, weight: .bold))
                .symbolRenderingMode(.monochrome)
        case .pause:
            HStack(spacing: size * Self.pauseSpacing) {
                ForEach(0..<2, id: \.self) { _ in
                    Capsule()
                        .frame(width: size * Self.pauseBarWidth, height: size * Self.pauseHeight)
                }
            }
        }
    }
}

private struct DuoChargingBolt: View {
    let progress: CGFloat
    let symbol: DuoChargingSymbol.Kind
    let size: CGFloat
    let offset: CGSize
    let color: Color
    let opacity: Double

    var body: some View {
        DuoChargingSymbol(kind: symbol, size: size)
            .foregroundStyle(color)
            .offset(offset)
            .opacity(opacity * Double(progress))
            .scaleEffect(
                BatteryBoltPresentationConstants.hiddenScale
                    + (1 - BatteryBoltPresentationConstants.hiddenScale) * progress
            )
    }
}


/// The slice of the glyph above the ring's center, `halfAngle` to each side.
private struct DuoRingWedge: Shape {
    let halfAngle: CGFloat
    let centerYOffset: CGFloat

    func path(in rect: CGRect) -> Path {
        let center = CGPoint(x: rect.midX, y: rect.midY + centerYOffset)
        let reach = rect.width + rect.height
        var path = Path()
        path.move(to: center)
        path.addLine(to: CGPoint(x: center.x - sin(halfAngle) * reach, y: center.y - cos(halfAngle) * reach))
        path.addLine(to: CGPoint(x: center.x + sin(halfAngle) * reach, y: center.y - cos(halfAngle) * reach))
        path.closeSubpath()
        return path
    }
}

/// Knocks the ring out around the charging symbol. For the bolt that is its silhouette
/// grown by `dilation`, built from copies of it shifted around a circle so it matches the
/// symbol exactly.
private struct DuoChargingGapMask: View {
    let progress: CGFloat
    let symbol: DuoChargingSymbol.Kind
    let size: CGFloat
    let offset: CGSize
    let dilation: CGFloat
    var numberGapVisible: Bool = false
    var designScale: CGFloat = 1
    var ringRadius: CGFloat = 0
    var ringWidth: CGFloat = 0
    var ringYOffset: CGFloat = 0

    private static let sampleCount = 16

    var body: some View {
        ZStack {
            Color.white
            switch symbol {
            case .bolt:
                ZStack {
                    ForEach(0..<Self.sampleCount, id: \.self) { index in
                        let angle = Double(index) / Double(Self.sampleCount) * 2 * Double.pi
                        bolt
                            .offset(
                                x: CGFloat(cos(angle)) * dilation,
                                y: CGFloat(sin(angle)) * dilation
                            )
                    }
                    bolt
                }
                .opacity(Double(progress))
                .blendMode(.destinationOut)
            case .pause:
                // Cut straight across the ring, with both ends as round as its own.
                DuoRingWedge(halfAngle: pauseGapAngle, centerYOffset: ringYOffset)
                    .opacity(Double(progress))
                    .blendMode(.destinationOut)
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Circle()
                        .fill(.white)
                        .frame(width: ringWidth, height: ringWidth)
                        .offset(
                            x: sin(pauseGapAngle) * ringRadius * side,
                            y: ringYOffset - cos(pauseGapAngle) * ringRadius
                        )
                }
            }

            if numberGapVisible {
                // Reaches well past the top of the ring. Ending at its edge, with
                // rounded corners, leaves a sliver of the ring above the number.
                RoundedRectangle(cornerRadius: 3 * designScale)
                    .frame(width: 16 * designScale, height: 11 * designScale)
                    .offset(y: -12.5 * designScale)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
    }

    private var pauseGapAngle: CGFloat {
        DuoChargingSymbol.pauseGapAngle(size: size, ringRadius: ringRadius, ringWidth: ringWidth)
    }

    private var bolt: some View {
        DuoChargingSymbol(kind: .bolt, size: size)
            .offset(offset)
    }
}
