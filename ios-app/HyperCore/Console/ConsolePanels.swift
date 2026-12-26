import SwiftUI

// MARK: - Controllers Panel (ported from S2Arm ControllersView.swift)

struct ControllersPanelView: View {
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator
    @AppStorage(UIPrefs.consolePadHapticsKey) private var padHaptics = true
    let onClose: () -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    connectedSection
                    toolsSection
                    hintsSection
                }
                .padding(24)
                .frame(maxWidth: 640, alignment: .leading)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .scrollIndicators(.hidden)
            .scrollEdgeEffectStyle(.soft, for: .vertical)
            .onChange(of: coordinator.focusedID) { _, id in
                guard let id, id.hasPrefix("ctl.") else { return }
                withAnimation(.easeOut(duration: 0.16)) {
                    proxy.scrollTo(id, anchor: id == "ctl.close" ? .top : .center)
                }
            }
        }
        .foregroundStyle(.white)
        .preferredColorScheme(.dark)
    }

    private var header: some View {
        HStack(alignment: .center) {
            Text(verbatim: ConsoleStrings.controllers)
                .font(Theme.display(26, .heavy))
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 15, weight: .semibold))
                    .frame(width: 32, height: 32)
            }
            .buttonStyle(.glass)
            .buttonBorderShape(.circle)
            .accessibilityLabel(ConsoleStrings.close)
            .consoleTarget("ctl.close", layer: .controllers, radius: 22, action: onClose)
        }
    }

    @ViewBuilder
    private var connectedSection: some View {
        if coordinator.controllers.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Image(systemName: "gamecontroller")
                    .font(.system(size: 30, weight: .light))
                    .foregroundStyle(ConsolePalette.cream)
                    .padding(.bottom, 2)
                Text(verbatim: ConsoleStrings.noControllersTitle)
                    .font(Theme.display(18, .bold))
                Text(verbatim: ConsoleStrings.noControllersNote)
                    .font(Theme.body(14))
                    .foregroundStyle(Color.white.opacity(0.62))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ConsolePalette.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ConsolePalette.hairline))
        } else {
            VStack(spacing: 0) {
                ForEach(coordinator.controllers) { ctl in
                    controllerRow(ctl)
                    if ctl.id != coordinator.controllers.last?.id {
                        Rectangle().fill(ConsolePalette.hairline).frame(height: 1).padding(.leading, 64)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ConsolePalette.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ConsolePalette.hairline))
        }
    }

    private func controllerRow(_ ctl: ConnectedControllerInfo) -> some View {
        HStack(spacing: 16) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 20))
                .frame(width: 48, height: 48)
                .background(Circle().fill(Color.white.opacity(0.08)))
                .foregroundStyle(ConsolePalette.cream)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(verbatim: "\(ConsoleStrings.playerPrefix) \(ctl.player)".uppercased())
                        .font(.system(size: 10.5, weight: .bold))
                        .tracking(1.2)
                        .foregroundStyle(ConsolePalette.cream.opacity(0.82))
                    Text(verbatim: "· \(ctl.family.displayName)")
                        .font(Theme.body(11, .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                Text(verbatim: ctl.name)
                    .font(Theme.display(15.5, .semibold))
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            batteryChip(ctl)
        }
        .frame(minHeight: 74)
    }

    private func batteryChip(_ ctl: ConnectedControllerInfo) -> some View {
        let low = (ctl.batteryPercent ?? 100) < 20 && !ctl.charging
        let tint: Color = low ? ConsolePalette.attention : (ctl.charging ? ConsolePalette.ready : Color.white.opacity(0.75))
        return HStack(spacing: 6) {
            if let pct = ctl.batteryPercent {
                batteryShape(fraction: Double(pct) / 100.0).foregroundStyle(tint)
                Text(verbatim: "\(pct)%").monospacedDigit()
                if ctl.charging {
                    Image(systemName: "bolt.fill").font(.system(size: 10))
                }
            } else {
                Text(verbatim: ConsoleStrings.noBattery)
            }
        }
        .font(Theme.body(12, .semibold))
        .foregroundStyle(ctl.batteryPercent == nil ? Color.white.opacity(0.45) : tint)
        .padding(.horizontal, 10)
        .frame(minHeight: 28)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }

    private func batteryShape(fraction: Double) -> some View {
        HStack(spacing: 1) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 3).strokeBorder(lineWidth: 1.2).opacity(0.7)
                RoundedRectangle(cornerRadius: 1.5).padding(2.5)
                    .frame(width: max(6, 22 * min(1, max(0, fraction))))
            }
            .frame(width: 22, height: 11)
            RoundedRectangle(cornerRadius: 1).frame(width: 1.5, height: 4).opacity(0.7)
        }
    }

    private var toolsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: ConsoleStrings.buttonsSection.uppercased())
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(ConsolePalette.cream.opacity(0.72))

            Button {
                coordinator.openButtonTest()
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: ConsoleStrings.buttonTest)
                            .font(Theme.body(15, .semibold))
                        Text(verbatim: ConsoleStrings.buttonTestNote)
                            .font(Theme.body(12.5))
                            .foregroundStyle(Color.white.opacity(0.55))
                    }
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.4))
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(ConsolePalette.surface))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ConsolePalette.hairline))
            }
            .buttonStyle(.plain)
            .consoleTarget("ctl.test", layer: .controllers, radius: 14) {
                coordinator.openButtonTest()
            }

            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: ConsoleStrings.padHaptics)
                        .font(Theme.body(15, .semibold))
                    Text(verbatim: ConsoleStrings.padHapticsNote)
                        .font(Theme.body(12.5))
                        .foregroundStyle(Color.white.opacity(0.55))
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Toggle("", isOn: Binding(
                    get: { padHaptics },
                    set: { on in
                        padHaptics = on
                        if on { coordinator.playFeedback(.confirm, source: .controller(.xbox)) }
                    }
                ))
                .labelsHidden()
                .tint(Theme.accent)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(ConsolePalette.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(ConsolePalette.hairline))
            .consoleTarget("ctl.haptics", layer: .controllers, radius: 16) {
                padHaptics.toggle()
                if padHaptics { coordinator.playFeedback(.confirm) }
            }

            Text(verbatim: ConsoleStrings.remapHint)
                .font(Theme.body(12.5))
                .foregroundStyle(Color.white.opacity(0.5))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var hintsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: ConsoleStrings.onAController.uppercased())
                .font(.system(size: 11.5, weight: .semibold))
                .tracking(1.5)
                .foregroundStyle(ConsolePalette.cream.opacity(0.72))

            hintRow(.dpad, ConsoleStrings.move)
            hintRow(.activate, ConsoleStrings.select)
            hintRow(.back, ConsoleStrings.back)
            hintRow(.settings, ConsoleStrings.gameOptions)
            hintRow(.controllers, ConsoleStrings.controllers)
            hintRow(.tabs, ConsoleStrings.tabs)
            hintRow(.menu, ConsoleStrings.quickMenu)
        }
        .padding(.horizontal, 4)
    }

    private func hintRow(_ role: ConsoleGlyphRole, _ label: String) -> some View {
        HStack(spacing: 14) {
            ConsoleButtonGlyph(role: role)
                .frame(minWidth: 44, alignment: .leading)
            Text(verbatim: label)
                .font(Theme.body(14))
                .foregroundStyle(Color.white.opacity(0.74))
        }
    }
}

// MARK: - Live Controller Button Test (inspired by S2Arm ButtonTestView)

struct ControllerButtonTestView: View {
    @ObservedObject var feed: ConsoleButtonTestFeed
    private var snapshot: ConsolePadSnapshot? { feed.snapshot }
    let onClose: () -> Void

    private func isOn(_ el: ConsolePadElement) -> Bool {
        snapshot?.pressed.contains(el) ?? false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: ConsoleStrings.buttonTest)
                        .font(Theme.display(22, .heavy))
                    Text(verbatim: snapshot?.name ?? ConsoleStrings.noControllersTitle)
                        .font(Theme.body(13))
                        .foregroundStyle(Color.white.opacity(0.6))
                }
                Spacer()
                Button(action: onClose) {
                    Text(verbatim: ConsoleStrings.close)
                }
                .buttonStyle(ConsoleChipButtonStyle())
                .consoleTarget("tst.close", layer: .buttonTest, radius: 22, action: onClose)
            }

            // Shoulders & triggers
            HStack(spacing: 12) {
                triggerMeter(label: ConsoleStrings.leftTrigger, value: snapshot?.leftTrigger ?? 0)
                pill("LB / L", on: isOn(.leftBumper))
                Spacer(minLength: 8)
                pill("RB / R", on: isOn(.rightBumper))
                triggerMeter(label: ConsoleStrings.rightTrigger, value: snapshot?.rightTrigger ?? 0)
            }

            // D-pad, Center, Face Buttons
            HStack(spacing: 24) {
                dpadCluster
                Spacer(minLength: 8)
                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        pill("− / View", on: isOn(.view))
                        pill("Home", on: isOn(.home))
                        pill("+ / Menu", on: isOn(.menu))
                    }
                    HStack(spacing: 28) {
                        stickGauge(title: ConsoleStrings.leftStick, point: snapshot?.leftStick ?? .zero, pressed: isOn(.leftStick))
                        stickGauge(title: ConsoleStrings.rightStick, point: snapshot?.rightStick ?? .zero, pressed: isOn(.rightStick))
                    }
                }
                Spacer(minLength: 8)
                faceCluster
            }
            .padding(.vertical, 8)

            Text(verbatim: ConsoleStrings.buttonTestHoldHint)
                .font(Theme.body(12))
                .foregroundStyle(Color.white.opacity(0.5))
        }
        .padding(24)
        .frame(maxWidth: 680)
        .consoleGlassCard(cornerRadius: 28)
        .foregroundStyle(.white)
    }

    private var dpadCluster: some View {
        VStack(spacing: 6) {
            cap("↑", on: isOn(.up))
            HStack(spacing: 6) {
                cap("←", on: isOn(.left))
                cap("●", on: false).opacity(0.25)
                cap("→", on: isOn(.right))
            }
            cap("↓", on: isOn(.down))
        }
    }

    private var faceCluster: some View {
        VStack(spacing: 6) {
            cap("Y", on: isOn(.y))
            HStack(spacing: 6) {
                cap("X", on: isOn(.x))
                Color.clear.frame(width: 38, height: 38)
                cap("B", on: isOn(.b))
            }
            cap("A", on: isOn(.a))
        }
    }

    private func cap(_ label: String, on: Bool) -> some View {
        Text(verbatim: label)
            .font(Theme.display(14, .bold))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.82))
            .frame(width: 38, height: 38)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? ConsolePalette.cream : Color.white.opacity(0.08)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.white.opacity(on ? 0 : 0.14)))
    }

    private func pill(_ label: String, on: Bool) -> some View {
        Text(verbatim: label)
            .font(Theme.body(11.5, .semibold))
            .foregroundStyle(on ? Color.black : Color.white.opacity(0.75))
            .padding(.horizontal, 12)
            .frame(minHeight: 30)
            .background(Capsule().fill(on ? ConsolePalette.cream : Color.white.opacity(0.08)))
    }

    private func triggerMeter(label: String, value: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(verbatim: "\(label) \(Int((value * 100).rounded()))%")
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(Color.white.opacity(0.62))
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.10)).frame(width: 82, height: 8)
                Capsule().fill(ConsolePalette.cream).frame(width: max(0, 82 * min(1, max(0, value))), height: 8)
            }
        }
    }

    private func stickGauge(title: String, point: CGPoint, pressed: Bool) -> some View {
        VStack(spacing: 5) {
            ZStack {
                Circle()
                    .fill(Color.white.opacity(pressed ? 0.20 : 0.06))
                    .overlay(Circle().strokeBorder(pressed ? ConsolePalette.cream : Color.white.opacity(0.18), lineWidth: pressed ? 2 : 1))
                Circle()
                    .fill(ConsolePalette.cream)
                    .frame(width: 18, height: 18)
                    .offset(x: point.x * 24, y: -point.y * 24)
            }
            .frame(width: 72, height: 72)
            Text(verbatim: title)
                .font(Theme.body(11, .medium))
                .foregroundStyle(Color.white.opacity(0.55))
        }
    }
}

// MARK: - Gamepad-Friendly Quick Menu Overlay (Sort / Filter / Actions / Layout)

struct ConsoleQuickMenuView: View {
    let currentItem: ShelfItem?
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator
    @EnvironmentObject private var shelf: Shelf
    @EnvironmentObject private var chain: ChainRunner
    @EnvironmentObject private var queue: BuildQueue
    @AppStorage(UIPrefs.consoleHomeKey) private var consoleHome = true
    @Namespace private var sortGlassNS
    @Namespace private var filterGlassNS

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(verbatim: ConsoleStrings.quickMenu)
                    .font(Theme.display(22, .heavy))
                Spacer()
                Button {
                    coordinator.closeQuickMenu()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .consoleTarget("qmn.close", layer: .quickMenu, radius: 20) {
                    coordinator.closeQuickMenu()
                }
            }

            // Filter selector (moved cleanly out of the top toolbar)
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle(ConsoleStrings.filter)
                HStack(spacing: 6) {
                    ForEach(LibraryView.LibraryFilter.allCases) { f in
                        let active = coordinator.libraryFilterRaw == f.rawValue
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                coordinator.libraryFilterRaw = f.rawValue
                            }
                        } label: {
                            Text(verbatim: filterLabel(f))
                                .font(Theme.body(12.5, .semibold))
                                .foregroundStyle(active ? Color.black : Color.white.opacity(0.84))
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background {
                                    if active {
                                        Capsule().fill(ConsolePalette.cream)
                                            .matchedGeometryEffect(id: "quickFilterActive", in: filterGlassNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .consoleTarget("qmn.flt.\(f.rawValue)", layer: .quickMenu, radius: 17) {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                coordinator.libraryFilterRaw = f.rawValue
                            }
                        }
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }

            // Sort selector
            VStack(alignment: .leading, spacing: 8) {
                sectionTitle(ConsoleStrings.sort)
                HStack(spacing: 6) {
                    ForEach(LibrarySort.allCases) { mode in
                        let active = (LibrarySort(rawValue: UIPrefs.librarySort) ?? .recent) == mode
                        Button {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                UIPrefs.librarySort = mode.rawValue
                                shelf.prefsVersion &+= 1
                            }
                        } label: {
                            Text(verbatim: sortLabel(mode))
                                .font(Theme.body(12.5, .semibold))
                                .foregroundStyle(active ? Color.black : Color.white.opacity(0.84))
                                .frame(maxWidth: .infinity, minHeight: 34)
                                .background {
                                    if active {
                                        Capsule().fill(ConsolePalette.cream)
                                            .matchedGeometryEffect(id: "quickSortActive", in: sortGlassNS)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .consoleTarget("qmn.sort.\(mode.rawValue)", layer: .quickMenu, radius: 17) {
                            withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                                UIPrefs.librarySort = mode.rawValue
                                shelf.prefsVersion &+= 1
                            }
                        }
                    }
                }
                .padding(3)
                .background(Capsule().fill(Color.white.opacity(0.08)))
            }

            // Quick actions
            VStack(spacing: 8) {
                if let item = currentItem {
                    let isFav = UIPrefs.isFavorite(item.favoriteKey)
                    menuRow(
                        id: "qmn.fav",
                        icon: isFav ? "star.slash.fill" : "star.fill",
                        title: isFav ? ConsoleStrings.unfavorite : ConsoleStrings.favorite
                    ) {
                        shelf.toggleFavorite(item)
                        coordinator.closeQuickMenu()
                    }
                    menuRow(
                        id: "qmn.details",
                        icon: "slider.horizontal.3",
                        title: ConsoleStrings.gameOptions
                    ) {
                        coordinator.closeQuickMenu()
                        shelf.sheet = item
                    }
                }
                let buildBadge = chain.running ? "\(ConsoleStrings.building)" : (queue.queuedCount > 0 ? "\(queue.queuedCount)" : nil)
                menuRow(id: "qmn.build", icon: "hammer.fill", title: ConsoleStrings.build, trailing: buildBadge) {
                    coordinator.closeQuickMenu()
                    AppActions.events.send(.tab(.build))
                }
                menuRow(id: "qmn.refresh", icon: "arrow.clockwise", title: ConsoleStrings.refreshSources) {
                    coordinator.closeQuickMenu()
                    AppActions.events.send(.refreshSources)
                }
                menuRow(id: "qmn.add", icon: "plus.circle.fill", title: ConsoleStrings.addGame) {
                    coordinator.closeQuickMenu()
                    AppActions.events.send(.addFile)
                }
                if UIDevice.current.userInterfaceIdiom == .pad {
                    menuRow(
                        id: "qmn.layout",
                        icon: consoleHome ? "sidebar.left" : "square.stack.3d.forward.dottedline",
                        title: consoleHome ? ConsoleStrings.classicLayout : ConsoleStrings.consoleLayout
                    ) {
                        coordinator.closeQuickMenu()
                        withAnimation(.snappy(duration: 0.22)) {
                            consoleHome.toggle()
                        }
                    }
                }
            }
        }
        .padding(22)
        .frame(maxWidth: 460)
        .consoleGlassCard(cornerRadius: 28)
        .foregroundStyle(.white)
    }

    private func filterLabel(_ f: LibraryView.LibraryFilter) -> String {
        switch f {
        case .all: return ConsoleStrings.filterAll
        case .ready: return ConsoleStrings.filterReady
        case .switch2: return ConsoleStrings.filterSwitch2
        case .unbuilt: return ConsoleStrings.filterUnbuilt
        }
    }

    private func sortLabel(_ mode: LibrarySort) -> String {
        switch mode {
        case .recent: return ConsoleStrings.sortRecent
        case .name: return ConsoleStrings.sortName
        case .size: return ConsoleStrings.sortSize
        case .ready: return ConsoleStrings.sortReady
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(verbatim: text.uppercased())
            .font(.system(size: 11, weight: .semibold))
            .tracking(1.3)
            .foregroundStyle(ConsolePalette.cream.opacity(0.72))
    }

    private func menuRow(id: String, icon: String, title: String, trailing: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ConsolePalette.cream)
                    .frame(width: 24)
                Text(verbatim: title)
                    .font(Theme.body(14.5, .semibold))
                Spacer()
                if let trailing {
                    Text(verbatim: trailing)
                        .font(Theme.body(11.5, .semibold))
                        .foregroundStyle(ConsolePalette.attention)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(ConsolePalette.attention.opacity(0.16)))
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.35))
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.white.opacity(0.06)))
        }
        .buttonStyle(.plain)
        .consoleTarget(id, layer: .quickMenu, radius: 12, action: action)
    }
}

// MARK: - S2Arm Choice Picker Card (for gamepad-navigable option lists)

struct ConsoleChoicePickerView: View {
    let request: ConsoleChoiceRequest
    let onClose: () -> Void
    @EnvironmentObject private var coordinator: ConsoleFocusCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: request.title)
                        .font(Theme.display(20, .bold))
                        .lineLimit(2)
                    if let note = request.note, !note.isEmpty {
                        Text(verbatim: note)
                            .font(Theme.body(12.5))
                            .foregroundStyle(Color.white.opacity(0.55))
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 8)
                Button(action: onClose) {
                    Image(systemName: "xmark")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.glass)
                .buttonBorderShape(.circle)
                .consoleTarget("pck.close", layer: .choicePicker, radius: 20, action: onClose)
            }
            .padding(.horizontal, 20)
            .padding(.top, 16)
            .padding(.bottom, 10)

            Rectangle().fill(ConsolePalette.hairline).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 4) {
                        ForEach(request.options) { opt in
                            let chosen = opt.id == request.selectedID
                            Button {
                                request.onPick(opt.id)
                                onClose()
                            } label: {
                                HStack(spacing: 12) {
                                    Text(verbatim: opt.label)
                                        .font(Theme.body(15, chosen ? .bold : .medium))
                                    Spacer(minLength: 8)
                                    if chosen {
                                        Image(systemName: "checkmark")
                                            .font(.system(size: 14, weight: .bold))
                                    }
                                }
                                .padding(.horizontal, 14)
                                .frame(minHeight: 44)
                                .foregroundStyle(chosen ? ConsolePalette.cream : Color.white.opacity(0.84))
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(Color.white.opacity(chosen ? 0.09 : 0.0))
                                )
                            }
                            .buttonStyle(.plain)
                            .consoleTarget("pck.\(opt.id)", layer: .choicePicker, radius: 10) {
                                request.onPick(opt.id)
                                onClose()
                            }
                        }
                    }
                    .padding(10)
                }
                .scrollIndicators(.hidden)
                .scrollEdgeEffectStyle(.soft, for: .vertical)
                .onAppear { proxy.scrollTo("pck.\(request.selectedID)", anchor: .center) }
                .onChange(of: coordinator.focusedID) { _, id in
                    guard let id, id.hasPrefix("pck.") else { return }
                    withAnimation(.easeOut(duration: 0.15)) {
                        proxy.scrollTo(id, anchor: id == "pck.close" ? .top : .center)
                    }
                }
            }
            .frame(maxHeight: 380)
        }
        .frame(maxWidth: 460)
        .consoleGlassCard(cornerRadius: 28)
        .foregroundStyle(.white)
    }
}
