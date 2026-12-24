import CoreGraphics
import os
import SwiftUI
import UIKit

// MARK: - Device Profile (classification & diagnostics only — layout is window-driven)

/// Snapshot of the active device, OS, window geometry, pixel density, and safe area insets.
/// Hardware model is captured strictly for classification, compatibility, and diagnostics;
/// all Cover Flow geometry is derived dynamically from the live available window size.
struct ConsoleDeviceProfile: Equatable {
    enum Idiom: String, Equatable {
        case pad
        case phone
        case other
    }

    let idiom: Idiom
    let hardwareModel: String
    let osVersion: String
    let windowSize: CGSize
    let displayScale: CGFloat
    let safeAreaInsets: EdgeInsets

    var isPad: Bool { idiom == .pad }
    var isPhone: Bool { idiom == .phone }
    var isLandscape: Bool { windowSize.width > windowSize.height }
    var isCompactHeight: Bool { windowSize.height < 520 }
    /// Narrow windows (iPhone portrait, iPad Split View, Slide Over, small Stage Manager windows).
    var isCompactWidth: Bool { windowSize.width < 680 }

    /// Classification tag for logging and telemetry (never drives hardcoded model tables).
    var layoutClass: String {
        if isPad {
            if isCompactWidth { return "iPad-compact-window" }
            return isLandscape ? "iPad-landscape" : "iPad-portrait"
        }
        if isPhone {
            return isLandscape ? "iPhone-landscape" : "iPhone-portrait"
        }
        return isLandscape ? "other-landscape" : "other-portrait"
    }

    static func capture(
        windowSize: CGSize,
        displayScale: CGFloat,
        safeAreaInsets: EdgeInsets
    ) -> ConsoleDeviceProfile {
        let uiIdiom = UIDevice.current.userInterfaceIdiom
        let idiom: Idiom = switch uiIdiom {
        case .pad: .pad
        case .phone: .phone
        default: .other
        }
        return ConsoleDeviceProfile(
            idiom: idiom,
            hardwareModel: DeviceCompat.hardwareModel(),
            osVersion: UIDevice.current.systemVersion,
            windowSize: CGSize(width: max(1, windowSize.width), height: max(1, windowSize.height)),
            displayScale: max(1, displayScale),
            safeAreaInsets: safeAreaInsets
        )
    }
}

// MARK: - Responsive Cover Flow Layout Metrics

/// Single source of truth for Cover Flow sizing, 3D perspective, spacing, typography,
/// and exact vertical/horizontal centering across iPad, iPhone, Split View, and resizable windows.
struct ConsoleCoverFlowLayoutMetrics: Equatable {
    let profile: ConsoleDeviceProfile
    let coverSize: CGFloat
    let deckHeight: CGFloat
    let strideRatio: CGFloat
    let perspective: CGFloat
    let tiltDegrees: CGFloat
    let nearScaleDrop: CGFloat
    let cornerRadius: CGFloat

    let titleFontSize: CGFloat
    let statusFontSize: CGFloat
    let coverToTitleSpacing: CGFloat
    let titleToStatusSpacing: CGFloat
    let statusToButtonSpacing: CGFloat

    let buttonHeight: CGFloat
    let buttonMinWidth: CGFloat
    let buttonMaxWidth: CGFloat
    let buttonFontSize: CGFloat

    let topBarTopPadding: CGFloat
    let topBarHeight: CGFloat
    let topBarHorizontalPadding: CGFloat
    let bottomHintPadding: CGFloat
    let showsBottomHintBar: Bool

    let estimatedInfoHeight: CGFloat
    let estimatedGroupHeight: CGFloat
    /// Extra downward offset only applied on very short windows where exact centering would collide with `topBar`.
    let extraTopNudge: CGFloat
    /// Expected vertical center Y of the entire `(deck + title + status + CTA)` group inside the safe area.
    let groupCenterY: CGFloat

    var cardStride: CGFloat { coverSize * strideRatio }

    /// Snaps a point dimension to an integer physical pixel boundary for crisp Retina alignment.
    static func snap(_ value: CGFloat, scale: CGFloat) -> CGFloat {
        let s = max(1, scale)
        return (value * s).rounded() / s
    }

    static func compute(for profile: ConsoleDeviceProfile) -> ConsoleCoverFlowLayoutMetrics {
        let w = profile.windowSize.width
        let h = profile.windowSize.height
        let scale = profile.displayScale
        let short = profile.isCompactHeight
        let compactW = profile.isCompactWidth
        let pad = profile.isPad && !compactW

        // Top & bottom independent chrome clearances (never included inside the centered content group)
        let topBarTop: CGFloat = short ? 8 : (pad ? 16 : 12)
        let topBarH: CGFloat = short ? 38 : 42
        let topClearance = topBarTop + topBarH + (short ? 8 : 14)
        let topBarHPad: CGFloat = pad ? 30 : (short ? 18 : 20)
        let showsHints = !short
        let bottomHintPad: CGFloat = pad ? 14 : 10
        // Fixed safe bottom clearance so showing/hiding controller hints never shifts the centered content group.
        let bottomClearance: CGFloat = short ? 10 : 40

        // Proportional typography & rhythm scaled from the available viewport
        let unit = min(w, h)
        let titleSize: CGFloat = {
            if short { return max(17, min(20, unit * 0.048)) }
            if pad { return max(24, min(30, unit * 0.032)) }
            return max(20, min(24, unit * 0.056))
        }()
        let statusSize: CGFloat = short ? 11.5 : (pad ? 13.5 : 12.5)
        let coverToTitle: CGFloat = short ? 10 : (pad ? max(18, min(26, h * 0.028)) : 16)
        let titleToStatus: CGFloat = short ? 4 : 7
        let statusToButton: CGFloat = short ? 8 : (pad ? 14 : 12)
        let buttonH: CGFloat = short ? 40 : (pad ? 50 : 46)
        let buttonMinW: CGFloat = short ? 156 : (pad ? 196 : 176)
        let buttonMaxW: CGFloat = short ? 204 : (pad ? 244 : 224)
        let buttonFont: CGFloat = short ? 14 : (pad ? 16 : 15)

        // Estimated height of the info block (single-line title baseline + status + CTA)
        let estimatedTitleH = ceil(titleSize * 1.28)
        let estimatedStatusH = ceil(statusSize * 1.35)
        let estimatedInfoH = estimatedTitleH + titleToStatus + estimatedStatusH + statusToButton + buttonH

        // Derive cover size from BOTH usable height AND available width
        let usableH = max(180, h - topClearance - bottomClearance)
        let heightBudgetForDeck = max(116, usableH - coverToTitle - estimatedInfoH)
        let maxCoverByHeight = heightBudgetForDeck / 1.04

        let widthFraction: CGFloat = {
            if pad { return profile.isLandscape ? 0.32 : 0.44 }
            if compactW { return profile.isLandscape ? 0.34 : 0.56 }
            return 0.30
        }()
        let maxCoverByWidth = w * widthFraction
        let hardMax: CGFloat = pad ? (profile.isLandscape ? 420 : 380) : (compactW ? 300 : 232)
        let rawCover = max(116, min(maxCoverByHeight, maxCoverByWidth, hardMax))
        let cover = snap(rawCover, scale: scale)
        let deckH = snap(cover * 1.04, scale: scale)

        // Dynamic 3D Cover Flow spacing, perspective & tilt based on window aspect ratio
        let aspect = w / max(1, h)
        let strideRatio: CGFloat = {
            if compactW && !profile.isLandscape { return 0.96 }
            if aspect > 1.8 { return 1.10 }
            if aspect > 1.35 { return 1.06 }
            return 1.00
        }()
        let perspective: CGFloat = {
            if aspect > 1.8 { return 0.42 }
            if compactW { return 0.38 }
            return 0.46
        }()
        let tiltDegrees: CGFloat = {
            if compactW && !profile.isLandscape { return 22 }
            if short { return 24 }
            return 28
        }()
        let nearScaleDrop: CGFloat = short ? 0.18 : 0.20

        let groupH = deckH + coverToTitle + estimatedInfoH
        let naturalTop = (h - groupH) / 2
        // Center strictly in the safe area; only nudge downward if a tiny viewport would collide with `topBar`.
        let extraTopNudge = max(0, topClearance - naturalTop)
        let centerY = snap(naturalTop + extraTopNudge + groupH / 2, scale: scale)

        return ConsoleCoverFlowLayoutMetrics(
            profile: profile,
            coverSize: cover,
            deckHeight: deckH,
            strideRatio: strideRatio,
            perspective: perspective,
            tiltDegrees: tiltDegrees,
            nearScaleDrop: nearScaleDrop,
            cornerRadius: snap(cover * 0.13, scale: scale),
            titleFontSize: titleSize,
            statusFontSize: statusSize,
            coverToTitleSpacing: coverToTitle,
            titleToStatusSpacing: titleToStatus,
            statusToButtonSpacing: statusToButton,
            buttonHeight: buttonH,
            buttonMinWidth: buttonMinW,
            buttonMaxWidth: buttonMaxW,
            buttonFontSize: buttonFont,
            topBarTopPadding: topBarTop,
            topBarHeight: topBarH,
            topBarHorizontalPadding: topBarHPad,
            bottomHintPadding: bottomHintPad,
            showsBottomHintBar: showsHints,
            estimatedInfoHeight: estimatedInfoH,
            estimatedGroupHeight: groupH,
            extraTopNudge: extraTopNudge,
            groupCenterY: centerY
        )
    }
}

// MARK: - Throttled Layout Diagnostics (logs only when geometry or phase changes)

@MainActor
enum ConsoleLayoutLogger {
    private static let logger = Logger(subsystem: "dev.ibuilder.app", category: "ConsoleLayout")
    private static var lastSignature = ""

    static func record(phase: String, metrics: ConsoleCoverFlowLayoutMetrics, itemCount: Int) {
        let p = metrics.profile
        let signature = [
            p.layoutClass,
            p.hardwareModel,
            "\(Int(p.windowSize.width.rounded()))x\(Int(p.windowSize.height.rounded()))",
            "@\(Int(p.displayScale))x",
            "sa=\(Int(p.safeAreaInsets.top)),\(Int(p.safeAreaInsets.bottom)),\(Int(p.safeAreaInsets.leading)),\(Int(p.safeAreaInsets.trailing))",
            "cover=\(Int(metrics.coverSize.rounded()))",
            "groupH=\(Int(metrics.estimatedGroupHeight.rounded()))",
            "centerY=\(Int(metrics.groupCenterY.rounded()))",
            "nudge=\(Int(metrics.extraTopNudge.rounded()))",
            "n=\(itemCount)",
        ].joined(separator: " ")

        guard signature != lastSignature else { return }
        lastSignature = signature
        let line = "[ConsoleLayout:\(phase)] os=\(p.osVersion) \(signature) stride=\(String(format: "%.2f", metrics.strideRatio)) persp=\(String(format: "%.2f", metrics.perspective)) tilt=\(Int(metrics.tiltDegrees))"
        logger.debug("\(line, privacy: .public)")
    }
}
