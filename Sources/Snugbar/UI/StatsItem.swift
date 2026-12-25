import AppKit
import SnugbarCore
import SwiftUI

/// The numbers in the menu bar. Each has a fixed width, so nothing beside them moves.
@MainActor
final class StatsItem: NSObject, NSPopoverDelegate {
    private let stats: Stats
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private var popover: NSPopover?
    private var isRemoved = false

    init(stats: Stats) {
        self.stats = stats
        super.init()
        item.button?.target = self
        item.button?.action = #selector(clicked)
        follow()
    }

    private var shownTexts: [String] = []

    func remove() {
        isRemoved = true
        popover?.close()
        popover = nil
        NSStatusBar.system.removeStatusItem(item)
    }

    private func follow() {
        guard !isRemoved else { return }
        withObservationTracking {
            let options = stats.settings.settings.stats
            let parts = StatKind.allCases.filter(options.shown.contains).map { StatPart($0, stats: stats) }
            // Without graphs most updates change nothing that can be seen.
            let texts = [options.look.rawValue] + parts.flatMap { [$0.kind.rawValue] + $0.lines }
            guard options.look != .number || texts != shownTexts else { return }
            shownTexts = texts
            item.button?.image = StatPart.image(parts, look: options.look)
            item.button?.setAccessibilityLabel(
                parts.map { "\($0.kind.title) \($0.spoken)" }.joined(separator: ", "))
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    @objc private func clicked() {
        guard let button = item.button else { return }
        if let popover, popover.isShown { return popover.close() }
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        popover.contentViewController = NSHostingController(
            rootView: StatsCards(stats: stats).frame(width: Theme.Size.offer))
        self.popover = popover
        stats.setOpen(true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    func popoverDidClose(_ notification: Notification) {
        popover = nil
        if !isRemoved { stats.setOpen(false) }
    }
}

/// One number with its name and its last values.
struct StatPart {
    private static let height: CGFloat = 18
    private static let graphWidth: CGFloat = 26
    private static let gap: CGFloat = 8
    /// How many values the small graph shows.
    private static let bars = 13

    let kind: StatKind
    /// One line, or two for the network.
    let lines: [String]
    /// Shares from 0 to 1.
    let values: [Double]

    @MainActor init(_ kind: StatKind, stats: Stats) {
        self.kind = kind
        switch kind {
        case .processor:
            lines = [Self.percent(stats.processor.values.last)]
            values = stats.processor.values
        case .memory:
            lines = [Self.percent(stats.memory.values.last)]
            values = stats.memory.values
        case .network:
            lines = [
                "↑ " + ShortNumber.speed(stats.sent.values.last ?? 0),
                "↓ " + ShortNumber.speed(stats.received.values.last ?? 0),
            ]
            let last = stats.received.values.suffix(Self.bars)
            let top = max(last.max() ?? 0, 100_000)
            values = last.map { $0 / top }
        case .disk:
            lines = [stats.free.map { "\($0 / 1_000_000_000) GB" } ?? "–"]
            values = []
        case .battery:
            lines = [stats.battery.map { "\($0.percent)%" } ?? "–"]
            values = []
        }
    }

    var spoken: String { lines.joined(separator: ", ") }

    private static func percent(_ value: Double?) -> String {
        value.map { "\(Int(($0 * 100).rounded()))%" } ?? "–"
    }

    /// The widest text that can appear.
    private var widest: String {
        switch kind {
        case .processor, .memory, .battery: "100%"
        case .network: "↓ 888 M"
        case .disk: "8888 GB"
        }
    }

    private var number: NSFont {
        .monospacedDigitSystemFont(ofSize: lines.count > 1 ? 8.5 : 10.5, weight: .medium)
    }
    private static var caption: NSFont { .systemFont(ofSize: 6.5, weight: .semibold) }

    private func textWidth() -> CGFloat {
        let text = (widest as NSString).size(withAttributes: [.font: number]).width
        let name =
            lines.count > 1 ? 0 : (kind.short as NSString).size(withAttributes: [.font: Self.caption]).width
        return ceil(max(text, name))
    }

    static func image(_ parts: [StatPart], look: StatsSettings.Look) -> NSImage {
        func widths(_ part: StatPart) -> (text: CGFloat, graph: CGFloat) {
            // Space and battery change too slowly for a graph.
            let hasGraph = look != .number && ![.disk, .battery].contains(part.kind)
            return (look == .graph && hasGraph ? 0 : part.textWidth(), hasGraph ? graphWidth : 0)
        }
        let all = parts.map(widths)
        let inner: CGFloat = 3
        let total =
            all.reduce(0) { $0 + $1.text + $1.graph + ($1.text > 0 && $1.graph > 0 ? inner : 0) }
            + gap * CGFloat(max(parts.count - 1, 0))
        return bitmap(NSSize(width: max(ceil(total), 1), height: height)) {
            var x: CGFloat = 0
            for (part, width) in zip(parts, all) {
                if width.graph > 0 {
                    part.drawGraph(in: NSRect(x: x, y: 1.5, width: width.graph, height: height - 3))
                    x += width.graph + (width.text > 0 ? inner : 0)
                }
                if width.text > 0 {
                    part.drawText(in: NSRect(x: x, y: 0, width: width.text, height: height))
                    x += width.text
                }
                x += gap
            }
        }
    }

    /// Drawn once, for a sharp screen. macOS would run a drawing block again for each place it shows the image.
    private static func bitmap(_ size: NSSize, draw: () -> Void) -> NSImage {
        let image = NSImage(size: size)
        image.isTemplate = true
        guard
            let pixels = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        else { return image }
        pixels.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: pixels)
        draw()
        NSGraphicsContext.restoreGraphicsState()
        image.addRepresentation(pixels)
        return image
    }

    private func drawText(in area: NSRect) {
        func draw(_ text: String, _ font: NSFont, y: CGFloat) {
            let text = text as NSString
            let size = text.size(withAttributes: [.font: font])
            text.draw(
                at: NSPoint(x: area.maxX - size.width, y: y),
                withAttributes: [.font: font, .foregroundColor: NSColor.black])
        }
        if lines.count > 1 {
            draw(lines[0], number, y: 8)
            draw(lines[1], number, y: -1)
        } else {
            draw(kind.short, Self.caption, y: 10)
            draw(lines[0], number, y: -1)
        }
    }

    private func drawGraph(in area: NSRect) {
        NSColor.black.withAlphaComponent(0.2).setFill()
        NSBezierPath(roundedRect: area, xRadius: 2.5, yRadius: 2.5).fill()
        NSColor.black.setFill()
        let step = area.width / CGFloat(Self.bars)
        let shown = Array(values.suffix(Self.bars))
        for (index, value) in shown.enumerated() {
            let height = max(area.height * CGFloat(min(max(value, 0), 1)), 1)
            let x = area.maxX - step * CGFloat(shown.count - index)
            NSRect(x: x, y: area.minY, width: step - 0.6, height: height).fill()
        }
    }
}

extension StatKind {
    var title: String {
        switch self {
        case .processor: Strings.statProcessor
        case .memory: Strings.statMemory
        case .network: Strings.statNetwork
        case .disk: Strings.statDisk
        case .battery: Strings.statBattery
        }
    }

    /// In the menu bar.
    var short: String {
        switch self {
        case .processor: "CPU"
        case .memory: "RAM"
        case .network: "NET"
        case .disk: "FREE"
        case .battery: "BAT"
        }
    }

    var symbol: String {
        switch self {
        case .processor: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        case .battery: "battery.75percent"
        }
    }
}

/// What opens below the numbers.
struct StatsCards: View {
    let stats: Stats

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.medium) {
            card(.processor, Strings.share(stats.processor.values.last)) {
                Graph(values: stats.processor.values)
            }
            card(.memory, Strings.share(stats.memory.values.last)) { Graph(values: stats.memory.values) }
            card(
                .network,
                Strings.speeds(
                    received: stats.received.values.last ?? 0, sent: stats.sent.values.last ?? 0)
            ) {
                let top = max(stats.received.values.max() ?? 0, 100_000)
                Graph(values: stats.received.values.map { $0 / top })
            }
            HStack(spacing: Theme.Space.large) {
                if let free = stats.free { fact(.disk, Strings.freeSpace(free)) }
                if let battery = stats.battery { fact(.battery, Strings.percent(battery.percent)) }
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Text(Strings.statBusiest).font(Theme.Typeface.label).accessibilityAddTraits(.isHeader)
                if stats.busiest.isEmpty {
                    Text(Strings.statWait).foregroundStyle(Theme.Palette.onWindowMuted)
                }
                ForEach(stats.busiest) { app in
                    HStack {
                        Text(app.name).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(Strings.share(app.load)).monospacedDigit()
                        Button(Strings.quitProgram(app.name), systemImage: "xmark.circle.fill") {
                            ProgramEnd.ask(app)
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .help(Strings.quitProgram(app.name))
                        .opacity(ProgramEnd.isAllowed(app) ? 1 : 0)
                        .disabled(!ProgramEnd.isAllowed(app))
                    }
                }
            }
            .font(Theme.Typeface.row)
            // Room for five from the start, so the window doesn't jump.
            .frame(height: Theme.Size.statsList, alignment: .top)
        }
        .padding(Theme.Space.large)
    }

    private func card(_ kind: StatKind, _ value: String, @ViewBuilder graph: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Label(kind.title, systemImage: kind.symbol).font(Theme.Typeface.label)
                Spacer()
                Text(value).font(Theme.Typeface.row).monospacedDigit()
            }
            graph()
        }
        .accessibilityElement(children: .combine)
    }

    private func fact(_ kind: StatKind, _ value: String) -> some View {
        Label(value, systemImage: kind.symbol)
            .font(Theme.Typeface.row)
            .accessibilityLabel("\(kind.title) \(value)")
    }
}

/// The last minutes as a filled line.
private struct Graph: View {
    let values: [Double]

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let step = size.width / CGFloat(History.capacity - 1)
            var line = Path()
            for (index, value) in values.enumerated() {
                let point = CGPoint(
                    x: size.width - step * CGFloat(values.count - 1 - index),
                    y: size.height * (1 - CGFloat(min(max(value, 0), 1))))
                index == 0 ? line.move(to: point) : line.addLine(to: point)
            }
            var area = line
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.addLine(
                to: CGPoint(x: size.width - step * CGFloat(values.count - 1), y: size.height))
            context.fill(area, with: .color(Theme.Palette.switchOn.opacity(0.25)))
            context.stroke(line, with: .color(Theme.Palette.switchOn), lineWidth: 1.5)
        }
        .frame(height: Theme.Size.statsGraph)
        .background(Theme.Palette.control, in: RoundedRectangle(cornerRadius: 6))
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .accessibilityHidden(true)
    }
}
