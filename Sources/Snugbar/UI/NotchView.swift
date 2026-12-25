import SnugbarCore
import SwiftUI

/// The dead space of the screen. Closed it has round corners, except where a sign goes on. Open it flows into the panel below.
struct NotchNeck: View {
    let isOpen: Bool
    let hasSigns: Bool

    var body: some View {
        if isOpen {
            NotchFlare(radius: Theme.Radius.notch).fill(Theme.Palette.notch)
        } else {
            UnevenRoundedRectangle(
                bottomLeadingRadius: hasSigns ? 0 : Theme.Radius.notch,
                bottomTrailingRadius: Theme.Radius.notch
            )
            .fill(Theme.Palette.notch)
        }
    }
}

/// Follows what the notch does.
struct LiveNotchNeck: View {
    let notch: Notch
    let place: NotchPlace

    var body: some View {
        NotchNeck(
            isOpen: place.hasNotch && notch.openPlace == place,
            hasSigns: place.hasNotch && !notch.signs.isEmpty)
    }
}

/// Gets wider at the bottom in a curve to each side. The curves lie outside of the notch.
struct NotchFlare: Shape {
    let radius: CGFloat

    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX + radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radius, y: rect.maxY - radius))
        path.addQuadCurve(
            to: CGPoint(x: rect.maxX, y: rect.maxY), control: CGPoint(x: rect.maxX - radius, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.addQuadCurve(
            to: CGPoint(x: rect.minX + radius, y: rect.maxY - radius),
            control: CGPoint(x: rect.minX + radius, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}

/// Beside the closed notch.
struct NotchSigns: View {
    let signs: [NotchSign]
    let end: Date?

    var body: some View {
        HStack(spacing: 6) {
            ForEach(signs, id: \.self) { sign in
                if sign == .timer, let end {
                    TimelineView(.periodic(from: end, by: 60)) { time in
                        Text(Strings.minutesLeft(max(end.timeIntervalSince(time.date), 0)))
                            .monospacedDigit().fixedSize()
                    }
                } else {
                    Image(systemName: sign.symbol)
                        .foregroundStyle(sign == .recording ? Theme.Palette.recording : Theme.Palette.onPad)
                        .accessibilityLabel(Strings.title(of: sign))
                }
            }
        }
        .font(Theme.Typeface.caption)
        .foregroundStyle(Theme.Palette.onPad)
        .padding(.horizontal, Theme.Space.medium)
        .frame(maxHeight: .infinity)
        .background(
            Theme.Palette.notch, in: UnevenRoundedRectangle(bottomLeadingRadius: Theme.Radius.notch))
    }
}

extension NotchSign {
    var symbol: String {
        switch self {
        case .timer: "timer"
        case .muted: "mic.slash.fill"
        case .awake: "cup.and.saucer.fill"
        case .recording: "record.circle"
        case .charging: "bolt.fill"
        }
    }
}

extension NotchCard {
    var symbol: String {
        switch self {
        case .shelf: "tray"
        case .copies: "list.clipboard"
        case .timer: "timer"
        case .controls: "switch.2"
        case .stats: "gauge.with.dots.needle.67percent"
        case .meeting: "calendar"
        }
    }
}

/// The open notch: one card at a time, below the menu bar.
struct NotchView: View {
    @Bindable var notch: Notch

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            HStack(spacing: Theme.Space.small) {
                ForEach(notch.settings.settings.notch.cards, id: \.self) { card in
                    Button {
                        notch.card = card
                    } label: {
                        Image(systemName: card.symbol)
                            .foregroundStyle(notch.card == card ? Theme.Palette.ink : Theme.Palette.onPad)
                            .frame(width: Theme.Size.notchTab, height: Theme.Size.pill)
                            .background(notch.card == card ? Theme.Palette.accent : .clear, in: Capsule())
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .help(Strings.title(of: card))
                    .accessibilityLabel(Strings.title(of: card))
                    .accessibilityAddTraits(notch.card == card ? .isSelected : [])
                }
            }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .font(Theme.Typeface.row)
        .foregroundStyle(Theme.Palette.onPad)
        .padding(.horizontal, Theme.Space.large)
        .padding(.vertical, Theme.Space.medium)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.Palette.notch, in: RoundedRectangle(cornerRadius: Theme.Radius.pad))
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private var content: some View {
        switch notch.card {
        case .shelf: NotchShelf(notch: notch)
        case .copies: NotchCopies(notch: notch)
        case .timer: NotchTimer(notch: notch)
        case .controls: NotchControls(notch: notch)
        case .stats: NotchStats(stats: notch.tools?.stats)
        case .meeting: NotchMeeting(notch: notch)
        }
    }
}

private struct NotchHint: View {
    let text: String

    var body: some View {
        Text(text).foregroundStyle(Theme.Palette.onPadMuted).multilineTextAlignment(.center)
    }
}

private struct NotchButton: View {
    let title: String
    var isOn = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(Theme.Typeface.rowChosen)
                .lineLimit(1)
                .padding(.horizontal, Theme.Space.medium)
                .frame(minWidth: Theme.Size.notchButton, minHeight: Theme.Size.pill)
                .foregroundStyle(isOn ? Theme.Palette.ink : Theme.Palette.onPad)
                .background(isOn ? Theme.Palette.accent : Theme.Palette.zone, in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

private struct NotchShelf: View {
    let notch: Notch

    var body: some View {
        if notch.shelf.items.isEmpty || notch.isTarget {
            NotchHint(text: notch.isTarget ? Strings.shelfDrop : Strings.shelfEmpty)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background {
                    RoundedRectangle(cornerRadius: Theme.Radius.control)
                        .strokeBorder(
                            notch.isTarget ? Theme.Palette.accent : Theme.Palette.edge,
                            style: StrokeStyle(lineWidth: 1.5, dash: [5]))
                }
        } else {
            HStack(spacing: Theme.Space.medium) {
                ScrollView(.horizontal) {
                    HStack(spacing: Theme.Space.small) {
                        ForEach(notch.shelf.items) { item in ShelfTile(notch: notch, path: item.path) }
                    }
                }
                .scrollIndicators(.hidden)
                VStack(spacing: Theme.Space.small) {
                    NotchButton(title: Strings.airDrop) {
                        let files = notch.shelf.items.map { URL(filePath: $0.path) }.filter(ClipFiles.exists)
                        guard let service = NSSharingService(named: .sendViaAirDrop),
                            service.canPerform(withItems: files)
                        else { return NSSound.beep() }
                        service.perform(withItems: files)
                    }
                    NotchButton(title: Strings.shelfClear) { notch.clearShelf() }
                }
            }
        }
    }
}

private struct ShelfTile: View {
    let notch: Notch
    let path: String
    @State private var isHovered = false

    var body: some View {
        let url = URL(filePath: path)
        let isThere = ClipFiles.exists(url)
        VStack(spacing: 4) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                .resizable().scaledToFit()
                .frame(width: Theme.Size.notchIcon, height: Theme.Size.notchIcon)
            Text(url.lastPathComponent).font(Theme.Typeface.caption).lineLimit(1).truncationMode(.middle)
        }
        .frame(width: Theme.Size.notchTile)
        .opacity(isThere ? 1 : 0.4)
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: url) ?? NSItemProvider() }
        .onTapGesture(count: 2) {
            if isThere { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        .overlay(alignment: .topTrailing) {
            Button(Strings.removeFromShelf(url.lastPathComponent), systemImage: "xmark.circle.fill") {
                notch.removeFromShelf(path)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.plain)
            .opacity(isHovered ? 1 : 0)
        }
        .onHover { isHovered = $0 }
        .help(isThere ? (path as NSString).abbreviatingWithTildeInPath : Strings.shelfGone)
    }
}

private struct NotchCopies: View {
    static let most = 8
    let notch: Notch

    var body: some View {
        if let copies = notch.copies {
            if copies.isEmpty { NotchHint(text: Strings.notchNoCopies) }
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(copies.prefix(Self.most)) { clip in
                        Button {
                            notch.use(clip)
                        } label: {
                            HStack(spacing: Theme.Space.small) {
                                ClipPicture(clip: clip)
                                Text(clip.label).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Theme.Space.small)
                            .frame(height: Theme.Size.notchRow)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(
                            HoverButtonStyle(shape: RoundedRectangle(cornerRadius: Theme.Radius.control)))
                    }
                }
            }
            .scrollIndicators(.hidden)
        } else if !notch.settings.settings.clipboard.isOn {
            NotchHint(text: Strings.notchHistoryOff)
        }
    }
}

private struct NotchTimer: View {
    let notch: Notch

    var body: some View {
        if notch.countdown.isRunning || notch.countdown.isPaused {
            HStack(spacing: Theme.Space.large) {
                TimelineView(.periodic(from: notch.countdown.end ?? .now, by: 1)) { time in
                    Text(Strings.clock(notch.countdown.left(at: time.date) ?? 0))
                        .font(Theme.Typeface.countdown)
                        .monospacedDigit()
                }
                VStack(spacing: Theme.Space.small) {
                    NotchButton(title: notch.countdown.isPaused ? Strings.timerResume : Strings.timerPause) {
                        notch.toggleCountdown()
                    }
                    NotchButton(title: Strings.stop) { notch.cancelCountdown() }
                }
            }
        } else {
            HStack(spacing: Theme.Space.small) {
                ForEach(Countdown.lengths, id: \.self) { minutes in
                    NotchButton(title: Strings.minutes(minutes)) { notch.startCountdown(minutes: minutes) }
                }
            }
        }
    }
}

private struct NotchControls: View {
    let notch: Notch

    var body: some View {
        let awake = notch.tools?.awake
        let mic = notch.tools?.micMute
        let mirror = notch.tools?.mirror
        if awake == nil, mic == nil, mirror == nil {
            NotchHint(text: Strings.notchNoControls)
        } else {
            HStack(spacing: Theme.Space.small) {
                if let awake {
                    NotchButton(title: Strings.keepAwake, isOn: awake.isAwake) {
                        awake.isAwake ? awake.turnOff() : awake.turnOn(for: .untilOff)
                    }
                }
                if let mic { NotchButton(title: Strings.micMute, isOn: mic.isMuted) { mic.toggle() } }
                if let mirror {
                    NotchButton(title: Strings.mirror, isOn: mirror.isOpen) {
                        notch.close()
                        mirror.toggle()
                    }
                }
            }
        }
    }
}

private struct NotchStats: View {
    let stats: Stats?

    var body: some View {
        if let stats {
            HStack(spacing: Theme.Space.extraLarge) {
                fact(Strings.statProcessor, Strings.share(stats.processor.values.last))
                fact(Strings.statMemory, Strings.share(stats.memory.values.last))
                fact(
                    Strings.statNetwork,
                    "↓ " + ShortNumber.speed(stats.received.values.last ?? 0) + "B/s")
            }
        } else {
            NotchHint(text: Strings.notchNoStats)
        }
    }

    private func fact(_ title: String, _ value: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(Theme.Typeface.pageTitle).monospacedDigit()
            Text(title).foregroundStyle(Theme.Palette.onPadMuted)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct NotchMeeting: View {
    let notch: Notch

    var body: some View {
        switch notch.meetingAccess {
        case .notAsked:
            VStack(spacing: Theme.Space.small) {
                NotchHint(text: Strings.calendarNote)
                NotchButton(title: Strings.calendarAllow) { Task { await notch.askForCalendar() } }
            }
        case .refused: NotchHint(text: Strings.calendarRefused)
        case .allowed:
            if let meeting = notch.meeting {
                HStack(spacing: Theme.Space.large) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(meeting.title).font(Theme.Typeface.heading).lineLimit(2)
                        Text(meeting.start...meeting.end).foregroundStyle(Theme.Palette.onPadMuted)
                    }
                    if let link = meeting.link {
                        NotchButton(title: Strings.meetingJoin, isOn: true) {
                            notch.close()
                            NSWorkspace.shared.open(link)
                        }
                    }
                }
            } else {
                NotchHint(text: Strings.meetingNone)
            }
        }
    }
}
