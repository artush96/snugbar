import SnugbarCore
import SwiftUI

/// Draws the Dock. The pointer is handled by `DockHost`, which uses the same layout.
struct DockView: View {
    /// From the lower edge of the window to the glass.
    static let below: CGFloat = 6
    /// For the dot of a running app.
    static let dotRoom: CGFloat = 5
    static let rise: CGFloat = 9
    static func barHeight(_ icon: CGFloat) -> CGFloat { icon + 2 * DockLayout.padding + dotRoom }

    let dock: Dock
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { area in
            let layout = dock.layout
            let middle = area.size.width / 2
            let floor = area.size.height - Self.below
            let height = Self.barHeight(layout.icon)
            ZStack {
                ForEach(layout.bars.indices, id: \.self) { index in
                    let shape = RoundedRectangle(cornerRadius: height * 0.3, style: .continuous)
                    Color.clear
                        .frame(width: layout.bars[index].slot.width, height: height)
                        .modifier(Glass(shape: shape, hasShadow: false))
                        .overlay {
                            if layout.bars[index].tiles.isEmpty {
                                Image(systemName: "plus").font(Theme.Typeface.smallIcon)
                                    .foregroundStyle(.primary.opacity(0.5))
                                    .accessibilityLabel(Strings.dockEmptyBar)
                            }
                        }
                        .position(x: middle + layout.bars[index].slot.middle, y: floor - height / 2)
                }
                ForEach(Array(zip(dock.tiles, layout.slots)), id: \.0.id) { tile, slot in
                    let isDragged = dock.dragged?.id == tile.id
                    let side = tile.isWidget ? layout.icon : max(slot.width, layout.icon)
                    let isRisen = dock.options.hover == .rise && hoveredID == tile.id && !tile.isWidget
                    DockTileView(dock: dock, tile: tile, side: layout.icon)
                        .frame(width: slot.width, height: side)
                        .modifier(Bounce(isOn: dock.starting.contains(tile.id) && !reduceMotion))
                        .offset(y: isRisen ? -Self.rise : 0)
                        .overlay(alignment: .bottom) { dot(tile) }
                        .position(
                            x: middle + slot.middle + (isDragged ? dock.dragged?.by ?? 0 : 0),
                            y: floor - DockLayout.padding - Self.dotRoom - side / 2 - (isDragged ? 12 : 0)
                        )
                        .zIndex(isDragged ? 1 : 0)
                }
                if let mark = dock.mark {
                    Capsule().fill(Theme.Palette.accent).frame(width: 3, height: layout.icon)
                        .position(x: middle + mark, y: floor - height / 2)
                        .accessibilityHidden(true)
                }
            }
            .animation(
                reduceMotion || dock.dragged != nil ? nil : .snappy(duration: 0.14), value: dock.pointer
            )
            .animation(reduceMotion ? nil : .snappy(duration: 0.25), value: dock.tiles)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Strings.dock)
    }

    private var hoveredID: String? {
        dock.hovered.flatMap { dock.tiles.indices.contains($0) ? dock.tiles[$0].id : nil }
    }

    private func dot(_ tile: DockTile) -> some View {
        Circle().fill(.primary.opacity(0.75)).frame(width: 4, height: 4)
            .opacity(tile.isRunning ? 1 : 0)
            .offset(y: Self.dotRoom + 2)
            .accessibilityHidden(true)
    }
}

private struct Bounce: ViewModifier {
    let isOn: Bool

    func body(content: Content) -> some View {
        if isOn {
            content.phaseAnimator([0, -1.0]) { view, phase in
                view.offset(y: phase * DockView.rise * 1.4)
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
                .accessibilityAction { dock.click(tile) }
        case .window(let id):
            DockWindowPicture(tile: tile, picture: dock.windowPictures[id])
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(DockPictures.name(of: tile))
                .accessibilityValue(Strings.dockMinimised)
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { dock.click(tile) }
        case .space, .split: Color.clear.accessibilityHidden(true)
        case .line:
            RoundedRectangle(cornerRadius: 1).fill(.primary.opacity(0.25)).frame(width: 1, height: side * 0.8)
                .frame(maxWidth: .infinity)
                .accessibilityHidden(true)
        case .widget(let widget):
            DockWidgetView(dock: dock, widget: widget, side: side)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
                .accessibilityElement(children: .combine)
                .accessibilityLabel(Strings.title(of: widget))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { dock.click(tile) }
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
            Image(nsImage: DockPictures.picture(of: tile, isTrashFull: dock.isTrashFull)).resizable()
                .scaledToFit()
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

    private var large: Font { .system(size: side * 0.36, weight: .semibold).monospacedDigit() }
    private var small: Font { .system(size: max(side * 0.2, 9), weight: .medium).monospacedDigit() }

    var body: some View {
        switch widget {
        case .clock:
            TimelineView(.everyMinute) { time in
                pair(
                    time.date.formatted(date: .omitted, time: .shortened),
                    time.date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)))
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
            VStack(alignment: .leading, spacing: side * 0.12) {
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
        }
    }

    private func pair(_ top: String, _ bottom: String) -> some View {
        VStack(spacing: 1) {
            Text(top).font(large)
            Text(bottom).font(small).foregroundStyle(Theme.Palette.glassMuted)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
    }

    private func meter(_ symbol: String, _ value: Double?) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(small).frame(width: side * 0.28)
            Capsule().fill(.primary.opacity(0.15))
                .overlay(alignment: .leading) {
                    GeometryReader { area in
                        Capsule().fill(.primary.opacity(0.8))
                            .frame(width: area.size.width * min(max(value ?? 0, 0), 1))
                    }
                }
                .frame(height: 5)
            Text(Strings.share(value)).font(small).fixedSize().frame(width: side * 0.5, alignment: .trailing)
        }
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
            return NSImage(named: isTrashFull ? NSImage.trashFullName : NSImage.trashEmptyName) ?? NSImage()
        }
        return icon(at: tile.path)
    }

    static func icon(at path: String) -> NSImage {
        if let known = cache.object(forKey: path as NSString) { return known }
        let picture = NSWorkspace.shared.icon(forFile: path)
        cache.setObject(picture, forKey: path as NSString)
        return picture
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
