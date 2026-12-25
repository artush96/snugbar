import SnugbarCore
import SwiftUI

/// Draws the Dock. The pointer is handled by `DockHost`, which uses the same layout.
struct DockView: View {
    /// From the edge of the screen to the glass.
    static let below: CGFloat = 6
    /// For the dot of a running app.
    static let dotRoom: CGFloat = 5
    static let rise: CGFloat = 9
    static func barHeight(_ icon: CGFloat) -> CGFloat { icon + 2 * DockLayout.padding + dotRoom }

    let dock: Dock
    let place: DockPlace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            let layout = place.layout
            let geometry = place.geometry
            let depth = Self.barHeight(layout.icon)
            let glass = Self.below + depth / 2
            ZStack {
                ForEach(layout.bars.indices, id: \.self) { index in
                    let shape = RoundedRectangle(cornerRadius: depth * 0.3, style: .continuous)
                    let size = geometry.size(along: layout.bars[index].slot.width, depth: depth)
                    Color.clear
                        .frame(width: size.width, height: size.height)
                        .modifier(Glass(shape: shape, hasShadow: false))
                        .overlay {
                            if layout.bars[index].tiles.isEmpty {
                                Image(systemName: "plus").font(Theme.Typeface.smallIcon)
                                    .foregroundStyle(.primary.opacity(0.5))
                                    .accessibilityLabel(Strings.dockEmptyBar)
                            }
                        }
                        .position(
                            geometry.point(along: layout.bars[index].slot.middle, away: glass, in: area.size))
                }
                ForEach(Array(zip(dock.tiles, layout.slots)), id: \.0.id) { tile, slot in
                    let isDragged = place.dragged?.id == tile.id
                    let side = tile.isWidget ? layout.icon : max(slot.width, layout.icon)
                    let isRisen =
                        dock.options.hover == .rise && place.hoveredTile?.id == tile.id && !tile.isWidget
                    let size = geometry.size(along: slot.width, depth: side)
                    let isTarget = place.landing?.target == .tile(tile.id)
                    DockTileView(dock: dock, place: place, tile: tile, side: layout.icon)
                        .frame(width: size.width, height: size.height)
                        // Darker while files are over it or while it is pressed, as in the Dock of the Mac.
                        .modifier(Darker(isOn: isTarget || place.pressed == tile.id && !tile.isWidget))
                        .modifier(Swallow(count: reduceMotion ? 0 : dock.swallowed[tile.id] ?? 0))
                        .modifier(
                            Bounce(
                                isOn: dock.starting.contains(tile.id) && !reduceMotion,
                                step: geometry.inward(Self.rise * 1.4))
                        )
                        .offset(isRisen ? geometry.inward(Self.rise) : .zero)
                        .overlay { dot(tile, geometry, side) }
                        .position(
                            geometry.point(
                                along: slot.middle + (isDragged ? place.dragged?.by ?? 0 : 0),
                                away: Self.below + DockLayout.padding + Self.dotRoom + side / 2
                                    + (isDragged ? 12 : 0), in: area.size)
                        )
                        .zIndex(isDragged ? 1 : 0)
                }
                if let mark = place.mark {
                    let size = geometry.size(along: 3, depth: layout.icon)
                    Capsule().fill(Theme.Palette.accent).frame(width: size.width, height: size.height)
                        .position(geometry.point(along: mark, away: glass, in: area.size))
                        .accessibilityHidden(true)
                }
            }
            .animation(
                reduceMotion || place.dragged != nil ? nil : .snappy(duration: 0.14), value: place.pointer
            )
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: dock.tiles)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Strings.dock)
    }

    /// Between the icon and the edge of the screen.
    private func dot(_ tile: DockTile, _ geometry: DockGeometry, _ side: CGFloat) -> some View {
        Circle().fill(.primary.opacity(0.75)).frame(width: 4, height: 4)
            .opacity(tile.isRunning ? 1 : 0)
            .offset(geometry.inward(-side / 2 - Self.dotRoom))
            .accessibilityHidden(true)
    }
}

private struct Darker: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        // Only the picture and not the empty corners around it.
        content.overlay { if isOn { Color.black.opacity(0.4).mask { content }.allowsHitTesting(false) } }
    }
}

/// The icon gives way once when something falls into it.
private struct Swallow: ViewModifier {
    let count: Int

    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: 1.0, trigger: count) { view, scale in
            view.scaleEffect(scale)
        } keyframes: { _ in
            CubicKeyframe(0.84, duration: 0.1)
            SpringKeyframe(1, duration: 0.35, spring: .bouncy)
        }
    }
}

private struct Bounce: ViewModifier {
    let isOn: Bool
    let step: CGSize

    func body(content: Content) -> some View {
        if isOn {
            content.phaseAnimator([0, 1.0]) { view, phase in
                view.offset(x: phase * step.width, y: phase * step.height)
            } animation: {
                $0 == 0 ? .easeIn(duration: 0.28) : .easeOut(duration: 0.28)
            }
        } else {
            content
        }
    }
}

struct DockTileView: View {
    let dock: Dock
    let place: DockPlace
    let tile: DockTile
    let side: CGFloat

    var body: some View {
        switch tile.kind {
        case .app, .folder, .trash:
            picture
                .overlay(alignment: .topTrailing) { badge }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DockPictures.name(of: tile))
                .accessibilityValue(dock.badges[tile.path] ?? "")
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { dock.click(tile, from: .dock(place)) }
        case .window(let id):
            DockWindowPicture(tile: tile, picture: dock.windowPictures[id])
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DockPictures.name(of: tile))
                .accessibilityValue(Strings.dockMinimised)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { dock.click(tile, from: .dock(place)) }
        case .space, .split: Color.clear.accessibilityHidden(true)
        case .line:
            let size = place.geometry.size(along: 1, depth: side * 0.8)
            RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.25))
                .frame(width: size.width, height: size.height)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityHidden(true)
        case .widget(let widget):
            DockWidgetView(
                dock: dock, widget: widget, side: side, isNarrow: place.geometry.side.isUpright
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .accessibilityElement(children: .combine)
            .accessibilityLabel(Strings.title(of: widget))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { dock.click(tile, from: .dock(place)) }
        }
    }

    @ViewBuilder private var picture: some View {
        if let files = dock.stacks[tile.path], !files.isEmpty {
            GeometryReader { area in
                ZStack {
                    // The first one on top.
                    ForEach(Array(files.enumerated().reversed()), id: \.offset) { index, file in
                        Image(nsImage: file).resizable().scaledToFit()
                            .clipShape(RoundedRectangle(cornerRadius: area.size.width * 0.08))
                            .shadow(radius: 1)
                            .frame(width: area.size.width * 0.86, height: area.size.height * 0.86)
                            .rotationEffect(.degrees([0, -7, 6][index % 3]))
                    }
                }
                .frame(width: area.size.width, height: area.size.height)
            }
        } else {
            if let symbol = place.landing?.symbol, place.landing?.target == .tile(tile.id) {
                Image(systemName: symbol).resizable().scaledToFit().padding(side * 0.2)
            } else if tile.kind == .trash {
                // One fades into the other.
                ZStack {
                    ForEach([false, true], id: \.self) { isFull in
                        Image(nsImage: DockPictures.picture(of: tile, isTrashFull: isFull)).resizable()
                            .scaledToFit()
                            .opacity(isFull == dock.isTrashFull ? 1 : 0)
                    }
                }
                .animation(.easeInOut(duration: 0.25), value: dock.isTrashFull)
            } else {
                Image(nsImage: DockPictures.picture(of: tile)).resizable().scaledToFit()
            }
        }
    }

    @ViewBuilder private var badge: some View {
        if let text = dock.badges[tile.path], dock.options.showsBadges {
            Text(text)
                .font(.system(size: side * 0.24, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, side * 0.09)
                .frame(minWidth: side * 0.36, minHeight: side * 0.36)
                .background(Theme.Palette.badge, in: Capsule())
                .fixedSize()
        }
    }
}

struct DockWidgetView: View {
    let dock: Dock
    let widget: DockWidget
    let side: CGFloat
    /// Only as wide as an icon.
    var isNarrow = false

    private var large: Font {
        .system(size: side * (isNarrow ? 0.3 : 0.36), weight: .semibold).monospacedDigit()
    }
    private var small: Font { .system(size: max(side * 0.2, 9), weight: .medium).monospacedDigit() }

    var body: some View {
        switch widget {
        case .clock:
            TimelineView(.everyMinute) { time in
                pair(
                    time.date.formatted(date: .omitted, time: .shortened),
                    isNarrow
                        ? time.date.formatted(.dateTime.weekday(.abbreviated).day())
                        : time.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
            }
        case .battery:
            if let battery = dock.battery {
                VStack(spacing: 2) {
                    Image(systemName: battery.symbol).font(large)
                    Text(Strings.percent(battery.percent)).font(small)
                }
            } else {
                Image(systemName: "powerplug.fill").font(large)
            }
        case .activity:
            VStack(alignment: .leading, spacing: isNarrow ? 2 : side * 0.12) {
                meter("cpu", dock.tools?.stats?.processor.values.last)
                meter("memorychip", dock.tools?.stats?.memory.values.last)
            }
        case .timer:
            if dock.countdown.isRunning || dock.countdown.isPaused {
                TimelineView(.periodic(from: dock.countdown.end ?? .now, by: 1)) { time in
                    Text(Strings.clock(dock.countdown.left(at: time.date) ?? 0))
                        .font(large).opacity(dock.countdown.isPaused ? 0.5 : 1)
                        .minimumScaleFactor(0.6).lineLimit(1)
                }
            } else {
                Image(systemName: "timer").font(large)
            }
        case .awake: toggle("cup.and.saucer.fill", dock.tools?.awake?.isAwake == true)
        case .microphone:
            let isMuted = dock.tools?.micMute?.isMuted == true
            toggle(isMuted ? "mic.slash.fill" : "mic.fill", isMuted)
        case .mirror: toggle("person.crop.square", dock.tools?.mirror?.isOpen == true)
        case .meeting: TimelineView(.everyMinute) { time in meeting(at: time.date) }
        case .notes: note
        case .copies: Image(systemName: "list.clipboard").font(large)
        case .network:
            VStack(alignment: .leading, spacing: isNarrow ? 2 : side * 0.1) {
                speed("arrow.down", dock.tools?.stats?.received.values.last)
                speed("arrow.up", dock.tools?.stats?.sent.values.last)
            }
        case .storage:
            VStack(spacing: 2) {
                Image(systemName: "internaldrive").font(large)
                Text(Strings.storage(dock.tools?.stats?.free)).font(small)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
        }
    }

    @ViewBuilder private func meeting(at now: Date) -> some View {
        if let meeting = dock.meeting, meeting.end > now {
            let when = Strings.meetingWhen(meeting, at: now)
            if isNarrow {
                VStack(spacing: 2) {
                    Image(systemName: "calendar").font(large)
                    Text(when).font(small).lineLimit(1).minimumScaleFactor(0.6)
                }
            } else {
                VStack(alignment: .leading, spacing: 1) {
                    Text(meeting.title).font(.system(size: max(side * 0.25, 10), weight: .semibold))
                    Text(when).font(small).foregroundStyle(Theme.Palette.glassMuted)
                }
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
            }
        } else {
            VStack(spacing: 2) {
                Image(systemName: "calendar").font(large)
                if dock.meetingAccess == .allowed { Text(Strings.meetingFree).font(small) }
            }
        }
    }

    @ViewBuilder private var note: some View {
        let line = dock.note.firstLine
        if isNarrow || line.isEmpty {
            VStack(spacing: 2) {
                Image(systemName: "note.text").font(large)
                if !isNarrow { Text(Strings.dockNote).font(small) }
            }
        } else {
            Text(line)
                .font(.system(size: max(side * 0.22, 10), weight: .medium))
                .lineLimit(2).multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 4)
        }
    }

    private func speed(_ symbol: String, _ value: Double?) -> some View {
        HStack(spacing: isNarrow ? 1 : 4) {
            Image(systemName: symbol).font(small)
            Text(value.map(ShortNumber.speed) ?? "–").font(small).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(width: side * (isNarrow ? 0.9 : 1.2))
    }

    private func pair(_ top: String, _ bottom: String) -> some View {
        VStack(spacing: 1) {
            Text(top).font(large)
            Text(bottom).font(small).foregroundStyle(Theme.Palette.glassMuted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func meter(_ symbol: String, _ value: Double?) -> some View {
        HStack(spacing: isNarrow ? 1 : 5) {
            Image(systemName: symbol).font(small).frame(width: side * 0.28)
            if !isNarrow { bar(value) }
            Text(Strings.share(value)).font(small).fixedSize()
                .frame(width: side * (isNarrow ? 0.56 : 0.5), alignment: .trailing)
        }
    }

    private func bar(_ value: Double?) -> some View {
        Capsule().fill(.primary.opacity(0.15))
            .overlay(alignment: .leading) {
                GeometryReader { area in
                    Capsule().fill(.primary.opacity(0.8))
                        .frame(width: area.size.width * min(max(value ?? 0, 0), 1))
                }
            }
            .frame(height: 5)
    }

    private func toggle(_ symbol: String, _ isOn: Bool) -> some View {
        Image(systemName: symbol)
            .font(.system(size: side * 0.34, weight: .semibold))
            .foregroundStyle(isOn ? AnyShapeStyle(Theme.Palette.ink) : AnyShapeStyle(.primary))
            .frame(width: side * 0.8, height: side * 0.8)
            .background(
                isOn ? AnyShapeStyle(Theme.Palette.accent) : AnyShapeStyle(.primary.opacity(0.1)),
                in: Circle()
            )
            .accessibilityValue(isOn ? Strings.on : Strings.off)
    }
}

@MainActor
enum DockPictures {
    private static let cache = NSCache<NSString, NSImage>()

    static func picture(of tile: DockTile, isTrashFull: Bool = false) -> NSImage {
        if tile.kind == .trash {
            let name = isTrashFull ? NSImage.trashFullName : NSImage.trashEmptyName
            if let known = cache.object(forKey: name as NSString) { return known }
            return keep(NSImage(named: name) ?? NSImage(), as: name)
        }
        return icon(at: tile.path)
    }

    /// macOS gives icons in a small size, and SwiftUI would enlarge the small picture.
    private static func keep(_ picture: NSImage, as key: String) -> NSImage {
        let large = picture.copy() as? NSImage ?? picture
        large.size = NSSize(width: 256, height: 256)
        cache.setObject(large, forKey: key as NSString)
        return large
    }

    static func icon(at path: String) -> NSImage {
        if let known = cache.object(forKey: path as NSString) { return known }
        return keep(NSWorkspace.shared.icon(forFile: path), as: path)
    }

    static func name(of tile: DockTile) -> String {
        switch tile.kind {
        case .trash: return Strings.dockTrash
        case .widget(let widget): return Strings.title(of: widget)
        case .space, .line, .split: return ""
        case .window: return tile.title.isEmpty ? name(ofApp: tile.path) : tile.title
        case .app, .folder: return name(ofApp: tile.path)
        }
    }

    static func name(ofApp path: String) -> String {
        let name = FileManager.default.displayName(atPath: path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}

struct DockLabel: View {
    let text: String

    var body: some View {
        Text(text)
            .font(Theme.Typeface.row).lineLimit(1).fixedSize()
            .padding(.horizontal, Theme.Space.medium).padding(.vertical, 5)
            .modifier(Glass(shape: Capsule(), hasShadow: false))
            .padding(4)
    }
}
