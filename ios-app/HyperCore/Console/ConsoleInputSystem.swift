import CoreGraphics
#if canImport(CoreHaptics)
import CoreHaptics
#endif
import Foundation
import GameController
import os
import SwiftUI
import UIKit

// MARK: - Controller Families & Input Devices (ported from S2Arm ShellInputs.swift)

/// Identifies which controller glyph family matches the physical controller's `productCategory`.
enum ControllerFamily: Equatable, Sendable {
    case xbox, playStation, nintendo, neutral

    init(productCategory: String?) {
        let c = (productCategory ?? "").lowercased().replacingOccurrences(of: "-", with: "")
        if c.contains("dual") || c.contains("playstation") {
            self = .playStation
        } else if c.contains("xbox") {
            self = .xbox
        } else if c.contains("nintendo") || c.contains("switch") || c.contains("joycon") {
            self = .nintendo
        } else {
            self = .neutral
        }
    }

    var displayName: String {
        switch self {
        case .xbox: return ConsoleStrings.familyXbox
        case .playStation: return ConsoleStrings.familyPlayStation
        case .nintendo: return ConsoleStrings.familyNintendo
        case .neutral: return ConsoleStrings.familyGeneric
        }
    }
}

/// The device that sent the most recent input event — drives automatic switching of focus rings and button glyphs.
enum ConsoleInputDevice: Equatable, Sendable {
    case controller(ControllerFamily)
    case keyboard
    case touch

    var showsFocusRing: Bool {
        switch self {
        case .controller, .keyboard: return true
        case .touch: return false
        }
    }
}

/// High-level shell navigation actions emitted by controllers and hardware keyboards.
enum ConsoleInputAction: Equatable, Sendable {
    case up, down, left, right
    case activate, back
    case settings, controllers
    case tabPrev, tabNext
    case groupPrev, groupNext
    case quickMenu
}

/// One ordered input event (press or release) for the input ring buffer.
struct ConsoleInputEvent: Equatable, Sendable {
    var sequence: Int
    var action: ConsoleInputAction
    var device: ConsoleInputDevice
    var released: Bool
}

struct ConnectedControllerInfo: Identifiable, Equatable, Sendable {
    var id: String
    var name: String
    var player: Int
    var family: ControllerFamily
    var batteryPercent: Int?
    var charging: Bool
}

/// Controller button elements for the live button tester (named by GameController's Xbox positions).
enum ConsolePadElement: String, CaseIterable, Sendable {
    case a, b, x, y
    case leftBumper, rightBumper, leftTrigger, rightTrigger
    case leftStick, rightStick
    case view, menu, home
    case up, down, left, right
}

struct ConsolePadSnapshot: Equatable, Sendable {
    var name: String
    var family: ControllerFamily
    var pressed: Set<ConsolePadElement>
    var leftStick: CGPoint
    var rightStick: CGPoint
    var leftTrigger: Double
    var rightTrigger: Double
}

// MARK: - Pad Mapping & Repeat Timing (ported from S2Arm ShellControllers/PadMapping.swift)

enum ConsolePadButton: Hashable, Sendable {
    case a, b, x, y, menu, options, leftShoulder, rightShoulder
    case leftTrigger, rightTrigger
}

/// Handles a single Joy-Con held sideways (GameController reports face buttons by place, not printed label).
enum SingleJoyCon {
    static func isSingle(productCategory c: String) -> Bool {
        c.hasPrefix("Nintendo Switch Joy-Con (L)") || c.hasPrefix("Nintendo Switch Joy-Con (R)")
    }

    static func byPlace(_ button: ConsolePadButton) -> ConsolePadButton {
        switch button {
        case .a: return .b
        case .b: return .y
        case .x: return .a
        case .y: return .x
        default: return button
        }
    }
}

struct ConsolePadState: Equatable, Sendable {
    var x: Float
    var y: Float
    var buttons: Set<ConsolePadButton>

    init(x: Float = 0, y: Float = 0, buttons: Set<ConsolePadButton> = []) {
        self.x = x
        self.y = y
        self.buttons = buttons
    }
}

/// Turns controller snapshots into discrete press/release actions per controller ID.
/// Multiple controllers stay independent so a held button on P1 never hides P2.
struct ConsolePadMapper: Sendable {
    static let deadzone: Float = 0.5

    private var held: [String: [String: ConsoleInputAction]] = [:]

    static func action(for button: ConsolePadButton) -> ConsoleInputAction? {
        switch button {
        case .a: return .activate
        case .b: return .back
        case .x: return .settings
        case .y: return .controllers
        case .menu: return .quickMenu
        case .options: return .settings
        case .leftShoulder: return .tabPrev
        case .rightShoulder: return .tabNext
        case .leftTrigger: return .groupPrev
        case .rightTrigger: return .groupNext
        }
    }

    static func direction(x: Float, y: Float) -> ConsoleInputAction? {
        if abs(x) >= abs(y) {
            if x > deadzone { return .right }
            if x < -deadzone { return .left }
        } else {
            if y > deadzone { return .up }
            if y < -deadzone { return .down }
        }
        return nil
    }

    static func isDirection(_ action: ConsoleInputAction) -> Bool {
        switch action {
        case .left, .right, .up, .down: return true
        default: return false
        }
    }

    mutating func changes(controller: String, state: ConsolePadState) -> (pressed: [ConsoleInputAction], released: [ConsoleInputAction]) {
        var now: [String: ConsoleInputAction] = [:]
        if let dir = Self.direction(x: state.x, y: state.y) {
            now["dir.\(dir)"] = dir
        }
        for button in state.buttons {
            if let act = Self.action(for: button) {
                now["btn.\(button)"] = act
            }
        }
        let before = held[controller] ?? [:]
        let pressed = now.filter { before[$0.key] == nil }.sorted { $0.key < $1.key }.map(\.value)
        let released = before.filter { now[$0.key] == nil }.sorted { $0.key < $1.key }.map(\.value)
        held[controller] = now
        return (pressed, released)
    }

    mutating func reset(controller: String) {
        held[controller] = nil
    }

    mutating func resetAll() {
        held.removeAll()
    }
}

/// Exact S2Arm held-direction repeat timing: 0.4 s initial delay, then every 0.12 s.
enum ConsoleRepeatTiming {
    static let delay: TimeInterval = 0.4
    static let interval: TimeInterval = 0.12
}

// MARK: - System Echo Suppression Gate (ported from S2Arm InputGate.swift)

/// Suppresses iPadOS's synthetic UIKit button press echo (~25 ms after releasing controller `A`)
/// so a single press never fires both our focused target and an arbitrary background SwiftUI button.
struct SystemEchoWindow: Equatable {
    static let span: TimeInterval = 1.0
    static let heldLimit: TimeInterval = 30.0

    private(set) var controllerAt: TimeInterval?
    private(set) var held = 0
    private(set) var touchAt: TimeInterval?

    mutating func buttonDown(at time: TimeInterval) {
        controllerAt = time
        held += 1
    }

    mutating func buttonUp(at time: TimeInterval) {
        controllerAt = time
        held = max(0, held - 1)
    }

    mutating func touch(at time: TimeInterval) {
        touchAt = time
    }

    // A suspended input adapter cannot deliver the corresponding button-up.
    // Keep the normal release guard, not the 30-second held-button guard.
    mutating func releaseAll(at time: TimeInterval) {
        guard held > 0 else { return }
        held = 0
        controllerAt = time
    }

    func isEcho(at now: TimeInterval) -> Bool {
        guard let controllerAt else { return false }
        let elapsed = now - controllerAt
        guard elapsed >= 0 else { return false }
        if let touchAt, touchAt >= controllerAt { return false }
        return elapsed < (held > 0 ? Self.heldLimit : Self.span)
    }
}

@MainActor
final class ConsoleInputGate {
    var handling = false
    private var window = SystemEchoWindow()
    private let clock: () -> TimeInterval

    init(clock: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.clock = clock
    }

    func controller(_ action: ConsoleInputAction) {
        if !ConsolePadMapper.isDirection(action) {
            window.buttonDown(at: clock())
        }
    }

    func controllerUp(_ action: ConsoleInputAction) {
        if !ConsolePadMapper.isDirection(action) {
            window.buttonUp(at: clock())
        }
    }

    func touch() {
        window.touch(at: clock())
    }

    func releaseAll() {
        window.releaseAll(at: clock())
    }

    var isSystemEcho: Bool {
        !handling && window.isEcho(at: clock())
    }
}

// MARK: - Zero-Interference Window Touch Probe (ported from S2Arm TouchProbe.swift)

/// Passive only: record real contact immediately, but leave SwiftUI's hit-tested
/// hierarchy unchanged until UIKit has finished delivering the gesture.
struct ConsoleTouchProbe: UIViewRepresentable {
    let began: () -> Void
    let ended: () -> Void

    final class Anchor: UIView {
        let probe = Probe()
        weak var host: UIWindow?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            host?.removeGestureRecognizer(probe)
            host = window
            host?.addGestureRecognizer(probe)
        }

        func detach() {
            host?.removeGestureRecognizer(probe)
            host = nil
        }
    }

    final class Probe: UIGestureRecognizer {
        var began: () -> Void = {}
        var ended: () -> Void = {}

        override init(target: Any?, action: Selector?) {
            super.init(target: target, action: action)
            cancelsTouchesInView = false
            delaysTouchesBegan = false
            delaysTouchesEnded = false
            allowedTouchTypes = [UITouch.TouchType.direct, .pencil, .indirectPointer].map { NSNumber(value: $0.rawValue) }
        }

        convenience init() {
            self.init(target: nil, action: nil)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            began()
        }

        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
            guard numberOfTouches <= touches.count else { return }
            ended()
            state = .failed
        }

        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
            ended()
            state = .failed
        }

        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }

    func makeUIView(context: Context) -> Anchor {
        let view = Anchor()
        view.isUserInteractionEnabled = false
        view.probe.began = began
        view.probe.ended = ended
        return view
    }

    func updateUIView(_ view: Anchor, context: Context) {
        view.probe.began = began
        view.probe.ended = ended
    }

    static func dismantleUIView(_ view: Anchor, coordinator: ()) {
        view.detach()
    }
}

extension View {
    func onConsoleAnyTouch(began: @escaping () -> Void, ended: @escaping () -> Void) -> some View {
        background(
            ConsoleTouchProbe(began: began, ended: ended)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

// MARK: - Controller Menu Haptics (CoreHaptics for Xbox / DualSense / Switch)

enum ConsoleHapticKind: Sendable {
    case move
    case confirm
    case back
    case tab
}

/// Plays subtle tactile pulses on connected `GCController`s via CoreHaptics while navigating menus.
/// Tears down all engines via `stop()` before a game launches so the emulator owns controller haptics exclusively.
@MainActor
final class ConsolePadHaptics {
#if canImport(CoreHaptics)
    private var engines: [ObjectIdentifier: CHHapticEngine] = [:]
#endif
    private var lastPlayedAt: TimeInterval = 0

    func play(_ kind: ConsoleHapticKind, source: ConsoleInputDevice) {
        let now = ProcessInfo.processInfo.systemUptime
        if kind == .move, now - lastPlayedAt < 0.028 { return }
        lastPlayedAt = now

        if case .controller = source, UIPrefs.consolePadHaptics {
            if playOnControllers(kind) { return }
        }
        // Fallback to system UIKit haptics (active on iPhone; no-op on iPad).
        switch kind {
        case .move, .tab, .back:
            UISelectionFeedbackGenerator().selectionChanged()
        case .confirm:
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    func stop() {
#if canImport(CoreHaptics)
        for engine in engines.values {
            engine.stop(completionHandler: nil)
        }
        engines.removeAll()
#endif
    }

    func prune(keeping controllers: [GCController]) {
#if canImport(CoreHaptics)
        let live = Set(controllers.map(ObjectIdentifier.init))
        for (key, engine) in engines where !live.contains(key) {
            engine.stop(completionHandler: nil)
            engines.removeValue(forKey: key)
        }
#endif
    }

    private func playOnControllers(_ kind: ConsoleHapticKind) -> Bool {
#if canImport(CoreHaptics)
        let pads = GCController.controllers().filter { $0.haptics != nil }
        guard let pad = pads.first, let engine = engine(for: pad) else { return false }
        let (intensity, sharpness): (Float, Float) = {
            switch kind {
            case .move: return (0.28, 0.80)
            case .confirm: return (0.56, 0.65)
            case .back: return (0.38, 0.32)
            case .tab: return (0.42, 0.55)
            }
        }()
        let params = [
            CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
            CHHapticEventParameter(parameterID: .hapticSharpness, value: sharpness),
        ]
        let event = CHHapticEvent(eventType: .hapticTransient, parameters: params, relativeTime: 0)
        do {
            let pattern = try CHHapticPattern(events: [event], parameters: [])
            let player = try engine.makePlayer(with: pattern)
            try player.start(atTime: CHHapticTimeImmediate)
            return true
        } catch {
            try? engine.start()
            return false
        }
#else
        return false
#endif
    }

#if canImport(CoreHaptics)
    private func engine(for pad: GCController) -> CHHapticEngine? {
        let id = ObjectIdentifier(pad)
        if let existing = engines[id] { return existing }
        guard let haptics = pad.haptics,
              let created = haptics.createEngine(withLocality: .default) else { return nil }
        created.isAutoShutdownEnabled = true
        created.stoppedHandler = { [weak self] _ in
            Task { @MainActor in self?.engines.removeValue(forKey: id) }
        }
        created.resetHandler = { [weak self] in
            Task { @MainActor in
                try? self?.engines[id]?.start()
            }
        }
        do {
            try created.start()
            engines[id] = created
            return created
        } catch {
            return nil
        }
    }
#endif
}

// MARK: - Live GameController Adapter (ported from S2Arm ShellControllers/GamepadAdapter.swift)

/// Observes every connected `GCController`, supports hot-plugging, single Joy-Con sideways orientation,
/// held-direction repeat, 30 s battery polling, and live `ConsolePadSnapshot` reporting for the button test.
/// Releases all handlers immediately via `stop()` while a game is running so the engine gets exclusive access.
@MainActor
final class ConsoleGamepadAdapter {
    var onInput: (ConsoleInputAction, ConsoleInputDevice) -> Void = { _, _ in }
    var onRelease: (ConsoleInputAction, ConsoleInputDevice) -> Void = { _, _ in }
    var onRightStickScroll: (Int, ConsoleInputDevice) -> Void = { _, _ in }
    var onControllersChange: ([ConnectedControllerInfo]) -> Void = { _ in }
    // The engine can deliver input off the main queue. Share just this flag, not the UI callback.
    private let snapshotRequested = OSAllocatedUnfairLock(initialState: false)
    var onSnapshot: ((ConsolePadSnapshot?) -> Void)? {
        didSet {
            let wanted = onSnapshot != nil
            snapshotRequested.withLock { $0 = wanted }
            reportFirstSnapshot()
        }
    }

    private var mapper = ConsolePadMapper()
    private var observers: [NSObjectProtocol] = []
    private var attached: [GCController] = []
    private var repeatTask: Task<Void, Never>?
    private var repeating: (action: ConsoleInputAction, controller: String)?
    private var scrollTask: Task<Void, Never>?
    private var scrolling: (direction: Int, controller: String)?
    private var batteryTask: Task<Void, Never>?
    private(set) var isRunning = false

    func start() {
        stop()
        isRunning = true
        let center = NotificationCenter.default
        for name in [Notification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let disconnected = note.name == .GCControllerDidDisconnect
                let gone = disconnected ? (note.object as? GCController) : nil
                gone?.physicalInputProfile.valueDidChangeHandler = nil
                let id = gone.map(Self.id(of:))
                DispatchQueue.main.async {
                    guard let self, self.isRunning else { return }
                    if let id {
                        let released = self.mapper.changes(controller: id, state: ConsolePadState()).released
                        for action in released { self.onRelease(action, .controller(.neutral)) }
                        self.mapper.reset(controller: id)
                        if self.repeating?.controller == id { self.stopRepeat() }
                        if self.scrolling?.controller == id { self.stopScroll() }
                    }
                    self.attach()
                }
            })
        }
        attach()
        batteryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                guard !Task.isCancelled else { break }
                self?.publish()
            }
        }
    }

    func stop() {
        isRunning = false
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
        for pad in attached {
            pad.physicalInputProfile.valueDidChangeHandler = nil
        }
        for pad in GCController.controllers() {
            pad.physicalInputProfile.valueDidChangeHandler = nil
        }
        attached.removeAll()
        mapper.resetAll()
        stopRepeat()
        stopScroll()
        batteryTask?.cancel()
        batteryTask = nil
    }

    private func reportFirstSnapshot() {
        guard let onSnapshot else { return }
        onSnapshot(GCController.controllers().first.map {
            Self.snapshot(
                of: $0.physicalInputProfile,
                name: Self.name(of: $0),
                family: ControllerFamily(productCategory: $0.productCategory)
            )
        })
    }

    private nonisolated static func id(of controller: GCController) -> String {
        String(UInt(bitPattern: ObjectIdentifier(controller).hashValue), radix: 16)
    }

    private nonisolated static func name(of controller: GCController) -> String {
        controller.vendorName ?? controller.productCategory
    }

    private func attach() {
        for pad in attached {
            pad.physicalInputProfile.valueDidChangeHandler = nil
        }
        let pads = GCController.controllers()
        attached = pads
        let capture = snapshotRequested
        for pad in pads {
            let id = Self.id(of: pad)
            let family = ControllerFamily(productCategory: pad.productCategory)
            let name = Self.name(of: pad)
            let single = SingleJoyCon.isSingle(productCategory: pad.productCategory)
            // Read profile values on the delivery queue (may not be main if the engine changed handlerQueue),
            // then hop cleanly to main in order.
            pad.physicalInputProfile.valueDidChangeHandler = { [weak self] profile, _ in
                let state = Self.state(of: profile, singleJoyCon: single)
                let rightY = profile.dpads[GCInputRightThumbstick]?.yAxis.value ?? 0
                let snap = capture.withLock { $0 } ? Self.snapshot(of: profile, name: name, family: family) : nil
                let deliver: @MainActor () -> Void = {
                    guard let self, self.isRunning else { return }
                    if let snap { self.onSnapshot?(snap) }
                    self.read(state, controller: id, family: family)
                    self.readRightStick(y: rightY, controller: id, family: family)
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated { deliver() }
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated { deliver() }
                    }
                }
            }
        }
        publish()
        reportFirstSnapshot()
    }

    private nonisolated static func state(of pad: GCPhysicalInputProfile, singleJoyCon: Bool) -> ConsolePadState {
        func pressed(_ name: String) -> Bool { pad.buttons[name]?.isPressed ?? false }
        let dpad = pad.dpads[GCInputDirectionPad]
        let stick = pad.dpads[GCInputLeftThumbstick]
        let dx = dpad?.xAxis.value ?? 0
        let dy = dpad?.yAxis.value ?? 0
        let x = dx != 0 ? dx : (stick?.xAxis.value ?? 0)
        let y = dy != 0 ? dy : (stick?.yAxis.value ?? 0)
        var buttons: Set<ConsolePadButton> = []
        let names: [(String, ConsolePadButton)] = [
            (GCInputButtonA, .a),
            (GCInputButtonB, .b),
            (GCInputButtonX, .x),
            (GCInputButtonY, .y),
            (GCInputButtonMenu, .menu),
            (GCInputButtonOptions, .options),
            (GCInputLeftShoulder, .leftShoulder),
            (GCInputRightShoulder, .rightShoulder),
            (GCInputLeftTrigger, .leftTrigger),
            (GCInputRightTrigger, .rightTrigger),
        ]
        for (name, button) in names where pressed(name) {
            buttons.insert(singleJoyCon ? SingleJoyCon.byPlace(button) : button)
        }
        return ConsolePadState(x: x, y: y, buttons: buttons)
    }

    private nonisolated static func snapshot(of pad: GCPhysicalInputProfile, name: String, family: ControllerFamily) -> ConsolePadSnapshot {
        func pressed(_ name: String) -> Bool { pad.buttons[name]?.isPressed ?? false }
        let names: [(String, ConsolePadElement)] = [
            (GCInputButtonA, .a),
            (GCInputButtonB, .b),
            (GCInputButtonX, .x),
            (GCInputButtonY, .y),
            (GCInputLeftShoulder, .leftBumper),
            (GCInputRightShoulder, .rightBumper),
            (GCInputLeftTrigger, .leftTrigger),
            (GCInputRightTrigger, .rightTrigger),
            (GCInputLeftThumbstickButton, .leftStick),
            (GCInputRightThumbstickButton, .rightStick),
            (GCInputButtonOptions, .view),
            (GCInputButtonMenu, .menu),
            (GCInputButtonHome, .home),
        ]
        var held = Set(names.filter { pressed($0.0) }.map(\.1))
        if let dpad = pad.dpads[GCInputDirectionPad] {
            if dpad.up.isPressed { held.insert(.up) }
            if dpad.down.isPressed { held.insert(.down) }
            if dpad.left.isPressed { held.insert(.left) }
            if dpad.right.isPressed { held.insert(.right) }
        }
        func stick(_ name: String) -> CGPoint {
            guard let s = pad.dpads[name] else { return .zero }
            return CGPoint(x: Double(s.xAxis.value), y: Double(s.yAxis.value))
        }
        return ConsolePadSnapshot(
            name: name,
            family: family,
            pressed: held,
            leftStick: stick(GCInputLeftThumbstick),
            rightStick: stick(GCInputRightThumbstick),
            leftTrigger: Double(pad.buttons[GCInputLeftTrigger]?.value ?? 0),
            rightTrigger: Double(pad.buttons[GCInputRightTrigger]?.value ?? 0)
        )
    }

    private func read(_ state: ConsolePadState, controller: String, family: ControllerFamily) {
        let (pressed, released) = mapper.changes(controller: controller, state: state)
        for action in released {
            if repeating?.action == action && repeating?.controller == controller {
                stopRepeat()
            }
            onRelease(action, .controller(family))
        }
        for action in pressed {
            onInput(action, .controller(family))
            if ConsolePadMapper.isDirection(action) {
                startRepeat(action, controller: controller, family: family)
            }
        }
    }

    private func startRepeat(_ action: ConsoleInputAction, controller: String, family: ControllerFamily) {
        stopRepeat()
        repeating = (action, controller)
        repeatTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(ConsoleRepeatTiming.delay))
            while !Task.isCancelled {
                guard let self, self.isRunning else { break }
                self.onInput(action, .controller(family))
                try? await Task.sleep(for: .seconds(ConsoleRepeatTiming.interval))
            }
        }
    }

    private func stopRepeat() {
        repeatTask?.cancel()
        repeatTask = nil
        repeating = nil
    }

    private func readRightStick(y: Float, controller: String, family: ControllerFamily) {
        let dir: Int = y > 0.38 ? -1 : (y < -0.38 ? 1 : 0)
        if dir == 0 {
            if scrolling?.controller == controller { stopScroll() }
            return
        }
        if scrolling?.direction == dir && scrolling?.controller == controller { return }
        stopScroll()
        scrolling = (dir, controller)
        onRightStickScroll(dir, .controller(family))
        scrollTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            while !Task.isCancelled {
                guard let self, self.isRunning else { break }
                self.onRightStickScroll(dir, .controller(family))
                try? await Task.sleep(for: .milliseconds(120))
            }
        }
    }

    private func stopScroll() {
        scrollTask?.cancel()
        scrollTask = nil
        scrolling = nil
    }

    private func publish() {
        let pads = GCController.controllers()
        onControllersChange(pads.enumerated().map { index, pad in
            let battery = pad.battery
            let level = battery.map { Int(($0.batteryLevel * 100).rounded()) }
            return ConnectedControllerInfo(
                id: Self.id(of: pad),
                name: pad.vendorName ?? pad.productCategory,
                player: index + 1,
                family: ControllerFamily(productCategory: pad.productCategory),
                batteryPercent: battery?.batteryState == .unknown ? nil : level,
                charging: battery?.batteryState == .charging
            )
        })
    }
}
