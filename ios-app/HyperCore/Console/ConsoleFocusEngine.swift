import GameController
import SwiftUI
import UIKit

// MARK: - S2Arm Palette & Tactile Styles (harmonized with iBuilder Theme)

enum ConsolePalette {
    static let background = Color(red: 0.055, green: 0.055, blue: 0.06)
    static let surface = Color(red: 0.10, green: 0.10, blue: 0.11)
    static let cream = Color(red: 1.0, green: 0.94, blue: 0.84)
    static let ready = Color(red: 0.25, green: 0.84, blue: 0.47)
    static let attention = Color(red: 1.0, green: 0.78, blue: 0.24)
    static let muted = Color(red: 0.57, green: 0.58, blue: 0.61)
    static let hairline = Color.white.opacity(0.08)
}

/// A small capsule chip floating over cover art (native iOS 26 Liquid Glass).
struct ConsoleChipButtonStyle: ButtonStyle {
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.body(13, .semibold))
            .padding(.horizontal, 13)
            .frame(minHeight: 40)
            .foregroundStyle(active ? Color.black : Color.white)
            .glassEffect(
                active
                    ? .regular.tint(ConsolePalette.cream).interactive()
                    : .regular.interactive(),
                in: Capsule()
            )
            .scaleEffect(configuration.isPressed ? 0.96 : 1.0)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
            .environment(\.colorScheme, .dark)
            .contentShape(Capsule())
    }
}

/// The one primary action of a screen: native iOS 26 tinted Liquid Glass capsule.
struct ConsolePrimaryPillStyle: ButtonStyle {
    var expands = false
    var tint: Color = ConsolePalette.cream
    var ink: Color = .black

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.display(16, .bold))
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .padding(.horizontal, 26)
            .frame(minHeight: 48)
            .frame(maxWidth: expands ? .infinity : nil)
            .foregroundStyle(ink)
            .glassEffect(.regular.tint(tint).interactive(), in: Capsule())
            .opacity(configuration.isPressed ? 0.86 : 1)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.78), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

/// Reusable iOS 26 Liquid Glass surface modifier for floating cards, toolbars, and panels.
extension View {
    func consoleGlassCard(cornerRadius: CGFloat = 24, tint: Color? = nil, interactive: Bool = false) -> some View {
        let base: Glass = {
            var g: Glass = .regular
            if let tint { g = g.tint(tint) }
            if interactive { g = g.interactive() }
            return g
        }()
        return self.glassEffect(base, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - Focus Layers, Targets & Spatial Navigation (ported from S2Arm ShellFocus.swift)

enum ConsoleFocusLayer: String, CaseIterable, Hashable {
    case library
    case build
    case settings
    case sidebar
    case gameSheet
    case controllers
    case buttonTest
    case quickMenu
    case controlsSheet
    case dlcSheet
    case modsSheet
    case exportSheet
    case choicePicker
    case utilitySheet

    /// Prefix used by targets owned by this layer so D-pad queries isolate cleanly.
    var prefix: String {
        switch self {
        case .library: return "lib."
        case .build: return "bld."
        case .settings: return "set."
        case .sidebar: return "sid."
        case .gameSheet: return "gsh."
        case .controllers: return "ctl."
        case .buttonTest: return "tst."
        case .quickMenu: return "qmn."
        case .controlsSheet: return "ctr."
        case .dlcSheet: return "dlc."
        case .modsSheet: return "mod."
        case .exportSheet: return "exp."
        case .choicePicker: return "pck."
        case .utilitySheet: return "util."
        }
    }

    var isOverlay: Bool {
        switch self {
        case .library, .build, .settings, .sidebar: return false
        default: return true
        }
    }
}

private final class ConsoleWeakViewBox {
    weak var view: UIView?
    init(_ view: UIView?) { self.view = view }
}

struct ConsoleFocusTarget: Equatable {
    let id: String
    let frame: CGRect
    let activate: () -> Void
    fileprivate let generation: UUID
    fileprivate let anchorBox: ConsoleWeakViewBox?

    init(id: String, frame: CGRect, generation: UUID = UUID(), anchor: UIView? = nil, activate: @escaping () -> Void) {
        self.id = id
        self.frame = frame
        self.generation = generation
        self.anchorBox = anchor.map(ConsoleWeakViewBox.init)
        self.activate = activate
    }

    @MainActor
    fileprivate var resolvedFrame: CGRect {
        guard let anchorBox else { return frame }
        guard let view = anchorBox.view, view.window != nil, !view.isHidden, view.bounds.width > 1, view.bounds.height > 1 else {
            return .zero
        }
        return view.convert(view.bounds, to: nil)
    }

    fileprivate func withFrame(_ rect: CGRect) -> Self {
        ConsoleFocusTarget(id: id, frame: rect, generation: generation, activate: activate)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.frame == rhs.frame && lhs.generation == rhs.generation
    }
}

/// Non-observed registry so geometry updates never feed back into SwiftUI view rendering (S2Arm pattern).
@MainActor
final class ConsoleFocusTargetBuffer {
    var byLayer: [ConsoleFocusLayer: [String: ConsoleFocusTarget]] = [:]

    func set(_ target: ConsoleFocusTarget, layer: ConsoleFocusLayer) {
        byLayer[layer, default: [:]][target.id] = target
    }

    // A new view can register the same ID before the previous one finishes
    // disappearing. Neither late geometry nor teardown may replace the new target.
    func update(_ target: ConsoleFocusTarget, layer: ConsoleFocusLayer) {
        guard byLayer[layer]?[target.id]?.generation == target.generation else { return }
        byLayer[layer]?[target.id] = target
    }

    func remove(id: String, layer: ConsoleFocusLayer, generation: UUID) {
        guard byLayer[layer]?[id]?.generation == generation else { return }
        byLayer[layer]?[id] = nil
    }

    func clear(layer: ConsoleFocusLayer) {
        byLayer[layer] = nil
    }

    func targets(for layer: ConsoleFocusLayer) -> [ConsoleFocusTarget] {
        guard let dict = byLayer[layer] else { return [] }
        return dict.values.compactMap { target -> ConsoleFocusTarget? in
            let rect = target.resolvedFrame
            guard rect.width > 1 && rect.height > 1 else { return nil }
            return target.withFrame(rect)
        }.sorted {
            if $0.frame.minY != $1.frame.minY { return $0.frame.minY < $1.frame.minY }
            if $0.frame.minX != $1.frame.minX { return $0.frame.minX < $1.frame.minX }
            return $0.id < $1.id
        }
    }

    func targets(for layers: [ConsoleFocusLayer]) -> [ConsoleFocusTarget] {
        layers.flatMap { targets(for: $0) }
    }
}

/// Exact S2Arm spatial scoring formula: `dx + dy * 3` for horizontal, `dy + dx * 3` for vertical, 8pt deadband.
enum ConsoleFocusNavigation {
    static func next(from id: String?, action: ConsoleInputAction, targets: [ConsoleFocusTarget]) -> String? {
        guard !targets.isEmpty else { return nil }
        guard let origin = targets.first(where: { $0.id == id }) else {
            return targets.sorted {
                if abs($0.frame.minY - $1.frame.minY) > 12 { return $0.frame.minY < $1.frame.minY }
                return $0.frame.minX < $1.frame.minX
            }.first?.id
        }
        let candidates = targets.filter { target in
            guard target.id != origin.id else { return false }
            let dx = target.frame.midX - origin.frame.midX
            let dy = target.frame.midY - origin.frame.midY
            switch action {
            case .left: return dx < -8
            case .right: return dx > 8
            case .up: return dy < -8
            case .down: return dy > 8
            default: return false
            }
        }
        // On forms a wide row must not be skipped just because its centre is far
        // from the edge of the selected tile. Keep horizontal moves in the row.
        if origin.id.hasPrefix("set.") || origin.id.hasPrefix("bld.") || origin.id.hasPrefix("gsh.") || origin.id.hasPrefix("ctr.") {
            if action == .left || action == .right {
                let row = candidates.filter { $0.frame.minY < origin.frame.maxY && $0.frame.maxY > origin.frame.minY }
                return row.min { abs($0.frame.midX - origin.frame.midX) < abs($1.frame.midX - origin.frame.midX) }?.id ?? id
            }
            let rows = candidates.filter {
                action == .up ? $0.frame.maxY <= origin.frame.minY + 4 : $0.frame.minY >= origin.frame.maxY - 4
            }
            func gap(_ t: ConsoleFocusTarget) -> CGFloat {
                let y = action == .up ? origin.frame.minY - t.frame.maxY : t.frame.minY - origin.frame.maxY
                return y + abs(t.frame.midX - origin.frame.midX) * 0.05
            }
            return rows.min { gap($0) < gap($1) }?.id ?? id
        }
        func score(_ target: ConsoleFocusTarget) -> CGFloat {
            let dx = abs(target.frame.midX - origin.frame.midX)
            let dy = abs(target.frame.midY - origin.frame.midY)
            switch action {
            case .left, .right: return dx + dy * 3
            default: return dy + dx * 3
            }
        }
        return candidates.min(by: { score($0) < score($1) })?.id ?? id
    }
}

// MARK: - Choice Request for Gamepad-Navigable Option Lists

struct ConsoleChoiceOption: Identifiable, Equatable {
    let id: String
    let label: String
}

struct ConsoleChoiceRequest: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let note: String?
    let selectedID: String
    let options: [ConsoleChoiceOption]
    let onPick: (String) -> Void

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.id == rhs.id && lhs.selectedID == rhs.selectedID
    }
}

// MARK: - App-Wide Focus & Gamepad Coordinator

/// Stick and trigger samples change much faster than navigation. Only the test panel observes them.
@MainActor
final class ConsoleButtonTestFeed: ObservableObject {
    @Published var snapshot: ConsolePadSnapshot?
}

@MainActor
final class ConsoleFocusCoordinator: ObservableObject {
    @Published var focusedID: String?
    @Published var focusVisible = false
    @Published var device: ConsoleInputDevice = .touch
    @Published var controllers: [ConnectedControllerInfo] = []
    let buttonTestFeed = ConsoleButtonTestFeed()

    // Root-level overlays driven cleanly by gamepad & touch
    @Published var controllersOpen = false
    @Published var buttonTestOpen = false
    @Published var quickMenuOpen = false
    @Published var choiceRequest: ConsoleChoiceRequest?
    /// Shared library filter state so the Quick Menu & Home stay in sync without cluttering the top bar.
    @Published var libraryFilterRaw = "Tous"

    /// Non-observed target buffer for 120Hz zero-churn geometry registration.
    let buffer = ConsoleFocusTargetBuffer()
    let gate = ConsoleInputGate()
    let adapter = ConsoleGamepadAdapter()
    let haptics = ConsolePadHaptics()

    /// Current base tab layer (`.library`, `.build`, `.settings`), plus whether classic iPad sidebar is visible.
    var activeTabLayer: ConsoleFocusLayer = .library {
        didSet {
            guard oldValue != activeTabLayer else { return }
            rememberCurrentFocus(in: oldValue)
            if topOverlayLayer == nil {
                focusedID = defaultTarget(for: activeTabLayer)
            }
        }
    }
    var sidebarVisible = false

    /// Stack of open sheets/modals (innermost last). Pushing/popping remembers and restores prior focus.
    @Published private(set) var overlayStack: [ConsoleFocusLayer] = []
    private var rememberedFocus: [ConsoleFocusLayer: String] = [:]

    /// Per-layer action hooks installed by views.
    var onGlobalTabDelta: ((Int) -> Void)?
    var onGlobalBack: (() -> Void)?
    var onGlobalSettings: (() -> Void)?
    var onBuildOptions: ((String?) -> Void)?
    /// The detail owns its tab strip, section shortcuts and content focus independently of the library.
    var onGameInput: ((ConsoleInputAction) -> Bool)?
    var settingsDetailActive = false
    var onGlobalQuickMenu: (() -> Void)?
    var onLibraryHorizontal: ((Int) -> Bool)? // returns true if Cover Flow consumed left/right
    var onDismissTopSheet: (() -> Void)?
    private var dismissHandlers: [ConsoleFocusLayer: () -> Void] = [:]
    var isGamePlaying = false {
        didSet {
            guard oldValue != isGamePlaying else { return }
            if isGamePlaying {
                stopAdapter()
            } else {
                startAdapter()
            }
        }
    }

    /// True while the user is actively holding B inside the Button Test to exit.
    private var buttonTestBackTask: Task<Void, Never>?
    private var buttonTestHeldStart: Date?

    /// Convenience read: true when hints should be shown (gamepad or hardware keyboard active).
    var showsHints: Bool {
        switch device {
        case .controller, .keyboard: return true
        case .touch: return false
        }
    }

    var isTouchMode: Bool { device == .touch }

    /// Mount passive UIKit focus anchors only when a controller or keyboard/focus navigation is active.
    /// Pure touch scrolling incurs zero per-control geometry or anchor overhead.
    var needsSpatialTargets: Bool {
        !controllers.isEmpty || device != .touch || focusVisible
    }

    var topOverlayLayer: ConsoleFocusLayer? {
        if buttonTestOpen { return .buttonTest }
        if choiceRequest != nil { return .choicePicker }
        if quickMenuOpen { return .quickMenu }
        if controllersOpen { return .controllers }
        return overlayStack.last
    }

    var activeLayers: [ConsoleFocusLayer] {
        if let top = topOverlayLayer {
            return [top]
        }
        return sidebarVisible ? [activeTabLayer, .sidebar] : [activeTabLayer]
    }

    // MARK: Adapter lifecycle

    func startAdapter() {
        guard !isGamePlaying, !adapter.isRunning else { return }
        adapter.onControllersChange = { [weak self] list in
            guard let self else { return }
            if self.controllers != list { self.controllers = list }
            self.haptics.prune(keeping: GCController.controllers())
        }
        adapter.onInput = { [weak self] action, source in
            self?.handle(action, from: source)
        }
        adapter.onRightStickScroll = { [weak self] dir, source in
            self?.handleRightStickScroll(dir, from: source)
        }
        adapter.onRelease = { [weak self] action, source in
            guard let self else { return }
            if case .controller = source {
                self.gate.controllerUp(action)
                if self.buttonTestOpen, action == .back {
                    self.cancelButtonTestHold()
                }
            }
        }
        adapter.start()
    }

    func stopAdapter() {
        cancelButtonTestHold()
        adapter.onSnapshot = nil
        adapter.stop()
        haptics.stop()
        gate.releaseAll()
    }

    func playFeedback(_ kind: ConsoleHapticKind, source: ConsoleInputDevice? = nil) {
        haptics.play(kind, source: source ?? device)
    }

    /// Smooth vertical stepping driven by the right thumbstick across Settings, Build, Game Detail, and modal lists.
    private func handleRightStickScroll(_ direction: Int, from source: ConsoleInputDevice) {
        guard !buttonTestOpen else { return }
        if topOverlayLayer == nil && !AppActions.keysAreFree { return }
        // On Cover Flow home, right stick acts as quick carousel browsing.
        if topOverlayLayer == nil && activeTabLayer == .library {
            if device != source { device = source }
            if !focusVisible { focusVisible = true }
            if onLibraryHorizontal?(direction) == true {
                playFeedback(.move, source: source)
            }
            return
        }
        handle(direction > 0 ? .down : .up, from: source)
    }

    // MARK: Layer Stack & Focus Memory

    func pushOverlay(_ layer: ConsoleFocusLayer, initialFocus: String? = nil) {
        // Both the root presenter and the sheet can announce the same presentation.
        guard overlayStack.last != layer else { return }
        if let cur = focusedID {
            let owner = topOverlayLayer ?? activeTabLayer
            rememberedFocus[owner] = cur
        }
        overlayStack.removeAll { $0 == layer }
        overlayStack.append(layer)
        focusedID = initialFocus ?? rememberedFocus[layer] ?? defaultTarget(for: layer)
    }

    func popOverlay(_ layer: ConsoleFocusLayer) {
        guard overlayStack.contains(layer) else { return }
        if let cur = focusedID, cur.hasPrefix(layer.prefix) {
            rememberedFocus[layer] = cur
        }
        overlayStack.removeAll { $0 == layer }
        let nextLayer = topOverlayLayer ?? activeTabLayer
        focusedID = rememberedFocus[nextLayer] ?? defaultTarget(for: nextLayer)
    }

    func rememberFocus(_ id: String, in layer: ConsoleFocusLayer) {
        rememberedFocus[layer] = id
    }

    private func rememberCurrentFocus(in layer: ConsoleFocusLayer) {
        if let cur = focusedID, cur.hasPrefix(layer.prefix) {
            rememberedFocus[layer] = cur
        }
    }

    func openControllers() {
        guard !controllersOpen else { return }
        if let cur = focusedID {
            rememberedFocus[topOverlayLayer ?? activeTabLayer] = cur
        }
        controllersOpen = true
        focusedID = "ctl.close"
    }

    func closeControllers() {
        guard controllersOpen else { return }
        if buttonTestOpen { closeButtonTest() }
        controllersOpen = false
        let next = topOverlayLayer ?? activeTabLayer
        focusedID = rememberedFocus[next] ?? defaultTarget(for: next)
    }

    func openButtonTest() {
        guard !buttonTestOpen else { return }
        buttonTestOpen = true
        focusedID = "tst.close"
        adapter.onSnapshot = { [weak self] snap in
            guard let self, self.buttonTestFeed.snapshot != snap else { return }
            self.buttonTestFeed.snapshot = snap
        }
    }

    func closeButtonTest() {
        guard buttonTestOpen else { return }
        cancelButtonTestHold()
        buttonTestOpen = false
        adapter.onSnapshot = nil
        buttonTestFeed.snapshot = nil
        focusedID = controllersOpen ? "ctl.test" : (rememberedFocus[activeTabLayer] ?? defaultTarget(for: activeTabLayer))
    }

    func openQuickMenu() {
        guard !quickMenuOpen else { return }
        if let cur = focusedID {
            rememberedFocus[topOverlayLayer ?? activeTabLayer] = cur
        }
        quickMenuOpen = true
        focusedID = "qmn.close"
    }

    func closeQuickMenu() {
        guard quickMenuOpen else { return }
        quickMenuOpen = false
        let next = topOverlayLayer ?? activeTabLayer
        focusedID = rememberedFocus[next] ?? defaultTarget(for: next)
    }

    func openChoice(_ request: ConsoleChoiceRequest) {
        if let cur = focusedID {
            rememberedFocus[topOverlayLayer ?? activeTabLayer] = cur
        }
        choiceRequest = request
        focusedID = "pck.\(request.selectedID)"
    }

    func closeChoice() {
        guard choiceRequest != nil else { return }
        choiceRequest = nil
        let next = topOverlayLayer ?? activeTabLayer
        focusedID = rememberedFocus[next] ?? defaultTarget(for: next)
    }

    // MARK: Touch & Echo Gate

    private var touchModePending = false
    private var touchIsLatest = false

    func touchBegan() {
        touchIsLatest = true
        touchModePending = false
        gate.touch() // release the echo guard before the first real tap, without publishing a layout change
    }

    func touchEnded() {
        guard touchIsLatest, !touchModePending, device != .touch || focusVisible else { return }
        touchModePending = true
        DispatchQueue.main.async { [weak self] in
            guard let self, self.touchModePending else { return }
            self.touchModePending = false
            guard !self.gate.isSystemEcho else { return }
            if self.device != .touch { self.device = .touch }
            if self.focusVisible { self.focusVisible = false }
        }
    }

    /// Returns true if a view button action is allowed to proceed (blocks UIKit's synthetic echo of controller `A`).
    func allowsDirectPress() -> Bool {
        if gate.handling { return true }
        if gate.isSystemEcho { return false }
        touchEnded()
        return true
    }

    // MARK: Input Routing

    func handle(_ action: ConsoleInputAction, from source: ConsoleInputDevice) {
        // SwiftUI can deliver the same physical press as Return/Escape after GameController.
        // Check before `handling` is set, otherwise the echo gate always allows it.
        if source == .keyboard, gate.isSystemEcho { return }
        touchIsLatest = false
        touchModePending = false
        gate.handling = true
        defer { gate.handling = false }

        if case .controller = source {
            gate.controller(action)
        }

        // Inside the live button test, every controller button lights up the diagram; hold B for 0.6s (or Escape) to exit.
        if buttonTestOpen {
            if case .controller = source {
                if action == .back {
                    beginButtonTestHold()
                }
                return
            }
            if action == .back {
                closeButtonTest()
                return
            }
        }

        // Never run actions on the tab behind a system picker or alert.
        if topOverlayLayer == nil && !AppActions.keysAreFree { return }
        if device != source { device = source }
        if !focusVisible { focusVisible = true }

        // Handle Back first so it works cleanly even when a view has no registered focus targets yet.
        if action == .back {
            handleBack()
            return
        }

        // Repair stale focus before routing this same direction to the active view.
        // Never forward confirmation to an unseen replacement control.
        let navigates = ConsolePadMapper.isDirection(action) || action == .activate
        let live = navigates ? buffer.targets(for: activeLayers) : []
        if live.isEmpty, navigates {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.focusVisible else { return }
                let mounted = self.buffer.targets(for: self.activeLayers)
                guard !mounted.isEmpty, !mounted.contains(where: { $0.id == self.focusedID }) else { return }
                let preferred = self.defaultTarget(for: self.topOverlayLayer ?? self.activeTabLayer)
                self.focusedID = mounted.first { $0.id == preferred }?.id ?? mounted.first?.id
            }
        }
        if !live.isEmpty, !live.contains(where: { $0.id == focusedID }) {
            let preferred = defaultTarget(for: topOverlayLayer ?? activeTabLayer)
            focusedID = live.first { $0.id == preferred }?.id ?? live.first?.id
            if action == .activate { return }
        }
        if topOverlayLayer == .gameSheet, onGameInput?(action) == true { return }
        if action == .groupPrev || action == .groupNext {
            guard topOverlayLayer == nil else { return }
            jumpFormSection(forward: action == .groupNext)
            return
        }
        // Tab cycling via L1 / R1 when no modal overlay is active.
        if (action == .tabPrev || action == .tabNext), topOverlayLayer == nil {
            let delta = action == .tabPrev ? -1 : 1
            onGlobalTabDelta?(delta)
            playFeedback(.tab, source: source)
            return
        }

        // Shortcut buttons on the home/base screens
        if topOverlayLayer == nil, activeTabLayer == .settings, settingsDetailActive { return }
        if action == .controllers, topOverlayLayer == nil {
            openControllers()
            playFeedback(.confirm, source: source)
            return
        }
        if action == .quickMenu, topOverlayLayer == nil {
            if activeTabLayer == .build {
                onBuildOptions?(nil)
            } else if activeTabLayer == .settings {
                focusedID = "set.tile.keys"
            } else if let onGlobalQuickMenu {
                onGlobalQuickMenu()
            } else {
                openQuickMenu()
            }
            playFeedback(.confirm, source: source)
            return
        }
        if action == .settings, topOverlayLayer == nil {
            switch activeTabLayer {
            case .build: onBuildOptions?(focusedID)
            case .settings: focusedID = "set.pace.balanced"
            default: onGlobalSettings?()
            }
            playFeedback(.confirm, source: source)
            return
        }

        // Special Cover Flow horizontal rule (exact S2Arm behavior): while focused on the center cover,
        // left/right steps the 3D carousel directly instead of jumping off to a chrome button.
        if (action == .left || action == .right),
           topOverlayLayer == nil,
           activeTabLayer == .library,
           let id = focusedID, id == "lib.cover" || id.hasPrefix("lib.tile."),
           onLibraryHorizontal?(action == .left ? -1 : 1) == true {
            return
        }

        guard !live.isEmpty else { return }

        switch action {
        case .activate:
            if let target = live.first(where: { $0.id == focusedID }) {
                playFeedback(.confirm, source: source)
                target.activate()
            }
        case .left, .right, .up, .down:
            if let next = ConsoleFocusNavigation.next(from: focusedID, action: action, targets: live), next != focusedID {
                focusedID = next
                let owner = topOverlayLayer ?? activeTabLayer
                rememberedFocus[owner] = next
                playFeedback(.move, source: source)
            }
        default:
            break
        }
    }

    /// Triggers select a build pane or skip whole settings sections without toggling anything.
    private func jumpFormSection(forward: Bool) {
        let rows = buffer.targets(for: activeTabLayer)
        if activeTabLayer == .build {
            let key = forward ? "bld.seg.transfers" : "bld.seg.builds"
            guard let pane = rows.first(where: { $0.id == key }) else { return }
            focusedID = key
            pane.activate()
        } else if activeTabLayer == .settings && !settingsDetailActive {
            let anchors: Set<String> = ["set.tile.keys", "set.storage", "set.console.controllers", "set.pace.balanced", "set.shaders.fold", "set.advanced", "set.experimental", "set.sources", "set.tools", "set.log"]
            let stops = rows.filter { anchors.contains($0.id) }
            guard !stops.isEmpty else { return }
            let y = rows.first(where: { $0.id == focusedID })?.frame.midY ?? stops[0].frame.midY
            if forward { focusedID = (stops.first { $0.frame.midY > y + 8 } ?? stops[0]).id }
            else { focusedID = (stops.last { $0.frame.midY < y - 8 } ?? stops[stops.count - 1]).id }
        } else { return }
        playFeedback(.tab)
    }

    func registerDismiss(layer: ConsoleFocusLayer, handler: @escaping () -> Void) {
        dismissHandlers[layer] = handler
    }

    func unregisterDismiss(layer: ConsoleFocusLayer) {
        dismissHandlers[layer] = nil
    }

    private func handleBack() {
        if buttonTestOpen {
            closeButtonTest()
        } else if choiceRequest != nil {
            closeChoice()
        } else if quickMenuOpen {
            closeQuickMenu()
        } else if controllersOpen {
            closeControllers()
        } else if let top = overlayStack.last, let handler = dismissHandlers[top] {
            handler()
        } else if !overlayStack.isEmpty {
            onDismissTopSheet?()
        } else {
            onGlobalBack?()
        }
        playFeedback(.back)
    }

    private func defaultTarget(for layer: ConsoleFocusLayer) -> String? {
        let rows = buffer.targets(for: layer)
        if let remembered = rememberedFocus[layer], rows.contains(where: { $0.id == remembered }) {
            return remembered
        }
        switch layer {
        case .library:
            return rows.first { $0.id == "lib.cover" }?.id ?? rows.first?.id
        case .build:
            return rows.first { $0.id == "bld.seg.builds" }?.id ?? rows.first?.id
        case .settings:
            return rows.first { $0.id == "set.tile.keys" }?.id ?? rows.first?.id
        case .controlsSheet: return "ctr.close"
        case .gameSheet: return "gsh.tab.Perf"
        case .controllers:
            return "ctl.close"
        case .buttonTest:
            return "tst.close"
        case .quickMenu:
            return "qmn.close"
        case .choicePicker:
            return choiceRequest.map { "pck.\($0.selectedID)" } ?? "pck.close"
        default:
            return rows.first?.id
        }
    }

    private func beginButtonTestHold() {
        guard buttonTestBackTask == nil else { return }
        buttonTestHeldStart = Date()
        buttonTestBackTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(600))
            guard !Task.isCancelled, let self, self.buttonTestOpen else { return }
            self.closeButtonTest()
        }
    }

    private func cancelButtonTestHold() {
        buttonTestBackTask?.cancel()
        buttonTestBackTask = nil
        buttonTestHeldStart = nil
    }
}

// MARK: - Focus Ring Modifier

/// Passive UIKit anchor that registers a focus target once and resolves its screen frame on demand
/// when D-pad/keyboard navigation queries `ConsoleFocusTargetBuffer`, eliminating per-frame
/// `GeometryReader` / `.onChange(of: frame)` churn during scrolling.
struct ConsoleTargetAnchor: UIViewRepresentable {
    let id: String
    let layer: ConsoleFocusLayer
    let generation: UUID
    let buffer: ConsoleFocusTargetBuffer
    let action: () -> Void

    final class AnchorView: UIView {
        var targetID = ""
        var layerKind: ConsoleFocusLayer = .library
        var generation = UUID()
        weak var buffer: ConsoleFocusTargetBuffer?
        var action: () -> Void = {}

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window != nil {
                register()
            } else {
                unregister()
            }
        }

        func register() {
            guard window != nil else { return }
            buffer?.set(ConsoleFocusTarget(id: targetID, frame: .zero, generation: generation, anchor: self, activate: action), layer: layerKind)
        }

        func unregister() {
            buffer?.remove(id: targetID, layer: layerKind, generation: generation)
        }
    }

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView(frame: .zero)
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        view.isOpaque = false
        view.targetID = id
        view.layerKind = layer
        view.generation = generation
        view.buffer = buffer
        view.action = action
        return view
    }

    func updateUIView(_ view: AnchorView, context: Context) {
        let identityChanged = view.targetID != id || view.layerKind != layer || view.generation != generation
        if identityChanged {
            view.unregister()
            view.targetID = id
            view.layerKind = layer
            view.generation = generation
        }
        view.buffer = buffer
        view.action = action
        if view.window != nil {
            if identityChanged {
                view.register()
            } else {
                buffer.update(ConsoleFocusTarget(id: id, frame: .zero, generation: generation, anchor: view, activate: action), layer: layer)
            }
        }
    }

    static func dismantleUIView(_ view: AnchorView, coordinator: ()) {
        view.unregister()
    }
}

private struct ConsoleTargetModifier: ViewModifier {
    let id: String
    let layer: ConsoleFocusLayer
    let enabled: Bool
    let radius: CGFloat
    let action: () -> Void
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var generation = UUID()

    func body(content: Content) -> some View {
        let isFocused = enabled && coordinator.focusVisible && coordinator.focusedID == id && coordinator.activeLayers.contains(layer)
        let owner = generation
        content
            .overlay {
                // Animate only the outline: scaling the control also moves its navigation anchor.
                ZStack {
                    if isFocused {
                        RoundedRectangle(cornerRadius: radius + 5, style: .continuous)
                            .strokeBorder(ConsolePalette.cream, lineWidth: 3)
                            .padding(radius <= 5 ? 1 : -5)
                            .transition(.asymmetric(insertion: .scale(scale: 0.985).combined(with: .opacity), removal: .opacity))
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
                .animation(reduceMotion ? nil : .easeOut(duration: isFocused ? 0.14 : 0.08), value: isFocused)
            }
            .background {
                if enabled && coordinator.needsSpatialTargets {
                    ConsoleTargetAnchor(id: id, layer: layer, generation: owner, buffer: coordinator.buffer, action: action)
                }
            }
            .id(id)
    }
}

extension View {
    /// Registers a control as a native gamepad/keyboard focus target with S2Arm's cream focus ring.
    /// Zero SwiftUI preference churn: writes directly into the non-observed `ConsoleFocusTargetBuffer`.
    func consoleTarget(
        _ id: String,
        layer: ConsoleFocusLayer,
        enabled: Bool = true,
        radius: CGFloat = 12,
        action: @escaping () -> Void
    ) -> some View {
        modifier(ConsoleTargetModifier(id: id, layer: layer, enabled: enabled, radius: radius, action: action))
    }

    /// Gives a SwiftUI `.sheet` its own `consoleShell` coordinate space, touch probe, hardware-key handling,
    /// and automatic overlay layer push/pop with focus memory.
    func consoleSheetHost(layer: ConsoleFocusLayer, onClose: @escaping () -> Void) -> some View {
        modifier(ConsoleSheetHostModifier(layer: layer, onClose: onClose))
    }
}

private struct ConsoleSheetHostModifier: ViewModifier {
    let layer: ConsoleFocusLayer
    let onClose: () -> Void
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator
    @FocusState private var sheetKeyFocus: Bool

    func body(content: Content) -> some View {
        content
            .coordinateSpace(name: "consoleShell")
            .onConsoleAnyTouch(began: coordinator.touchBegan, ended: coordinator.touchEnded)
            .focusable()
            .focused($sheetKeyFocus)
            .focusEffectDisabled()
            .onKeyPress(.leftArrow) { coordinator.handle(.left, from: .keyboard); return .handled }
            .onKeyPress(.rightArrow) { coordinator.handle(.right, from: .keyboard); return .handled }
            .onKeyPress(.upArrow) { coordinator.handle(.up, from: .keyboard); return .handled }
            .onKeyPress(.downArrow) { coordinator.handle(.down, from: .keyboard); return .handled }
            .onKeyPress(.return) { coordinator.handle(.activate, from: .keyboard); return .handled }
            .onKeyPress(.space) { coordinator.handle(.activate, from: .keyboard); return .handled }
            .onKeyPress(.escape) { coordinator.handle(.back, from: .keyboard); return .handled }
            .onKeyPress("q") { guard layer == .gameSheet else { return .ignored }; coordinator.handle(.tabPrev, from: .keyboard); return .handled }
            .onKeyPress("e") { guard layer == .gameSheet else { return .ignored }; coordinator.handle(.tabNext, from: .keyboard); return .handled }
            .onKeyPress("[") { guard layer == .gameSheet else { return .ignored }; coordinator.handle(.groupPrev, from: .keyboard); return .handled }
            .onKeyPress("]") { guard layer == .gameSheet else { return .ignored }; coordinator.handle(.groupNext, from: .keyboard); return .handled }
            .onAppear {
                sheetKeyFocus = true
                coordinator.pushOverlay(layer)
                coordinator.registerDismiss(layer: layer, handler: onClose)
            }
            .onDisappear {
                coordinator.unregisterDismiss(layer: layer)
                coordinator.popOverlay(layer)
            }
    }
}

// MARK: - Dynamic Brand-Aware Button Glyphs (ported from S2Arm ShellStyle.swift)

enum ConsoleGlyphRole {
    case activate, back, settings, controllers, tabs, groups, menu, dpad
}

struct ConsoleButtonGlyph: View {
    let role: ConsoleGlyphRole
    var overrideDevice: ConsoleInputDevice? = nil
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator

    var body: some View {
        let connected = coordinator.controllers.first.map { ConsoleInputDevice.controller($0.family) }
        let dev = overrideDevice ?? (coordinator.isTouchMode ? connected ?? .touch : coordinator.device)
        Group {
            switch dev {
            case .controller(.playStation):
                psGlyph
            case .keyboard:
                keyGlyph
            case .controller(.nintendo):
                chipText(nintendoLabel, minWidth: role == .tabs ? 34 : 20)
            case .controller(.xbox), .controller(.neutral), .touch:
                chipText(xboxLabel, minWidth: role == .tabs ? 38 : 20)
            }
        }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var psGlyph: some View {
        switch role {
        case .activate: symbolBox("xmark")
        case .back: symbolBox("circle")
        case .settings: symbolBox("square")
        case .controllers: symbolBox("triangle")
        case .tabs: chipText("L1/R1", minWidth: 42)
        case .groups: chipText("L2/R2", minWidth: 42)
        case .menu: chipText("Opt", minWidth: 32)
        case .dpad: symbolBox("dpad")
        }
    }

    @ViewBuilder
    private var keyGlyph: some View {
        switch role {
        case .activate: chipText("return", minWidth: 42)
        case .back: chipText("esc", minWidth: 30)
        case .settings: chipText("O", minWidth: 20)
        case .controllers: chipText("Y", minWidth: 20)
        case .tabs: chipText("Q/E", minWidth: 34)
        case .groups: chipText("[ / ]", minWidth: 34)
        case .menu: chipText("M", minWidth: 20)
        case .dpad: symbolBox("arrowkeys")
        }
    }

    private var xboxLabel: String {
        switch role {
        case .activate: return "A"
        case .back: return "B"
        case .settings: return "X"
        case .controllers: return "Y"
        case .tabs: return "LB/RB"
        case .groups: return "LT/RT"
        case .menu: return "☰"
        case .dpad: return "✚"
        }
    }

    private var nintendoLabel: String {
        switch role {
        case .activate: return "A"
        case .back: return "B"
        case .settings: return "X"
        case .controllers: return "Y"
        case .tabs: return "L/R"
        case .groups: return "ZL/ZR"
        case .menu: return "+"
        case .dpad: return "✚"
        }
    }

    private func symbolBox(_ name: String) -> some View {
        Image(systemName: name)
            .font(.system(size: 10, weight: .heavy))
            .frame(width: 22, height: 22)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.48), lineWidth: 1.2))
    }

    private func chipText(_ text: String, minWidth: CGFloat) -> some View {
        Text(verbatim: text)
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .padding(.horizontal, 5)
            .frame(minWidth: minWidth, minHeight: 22)
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.white.opacity(0.48), lineWidth: 1.2))
    }
}

struct ConsoleGlyphHint: View {
    let role: ConsoleGlyphRole
    let label: String

    var body: some View {
        HStack(spacing: 7) {
            ConsoleButtonGlyph(role: role)
            Text(verbatim: label)
                .font(Theme.body(12.5, .medium))
                .lineLimit(1)
        }
        .foregroundStyle(Color.white.opacity(0.68))
    }
}

struct ConsoleFormHints: View {
    let shortcut: Text
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator

    var body: some View {
        HStack(spacing: 14) {
            ConsoleGlyphHint(role: .activate, label: ConsoleStrings.select)
            ConsoleGlyphHint(role: .back, label: ConsoleStrings.back)
            HStack(spacing: 6) {
                ConsoleButtonGlyph(role: .settings)
                shortcut.font(Theme.body(12.5, .medium)).lineLimit(1)
            }
            if UIDevice.current.userInterfaceIdiom == .pad {
                ConsoleGlyphHint(role: .tabs, label: ConsoleStrings.tabs)
                if coordinator.device != .keyboard {
                    ConsoleGlyphHint(role: .groups, label: ConsoleStrings.groups)
                }
            }
        }.foregroundStyle(Theme.muted).minimumScaleFactor(0.75)
    }
}
