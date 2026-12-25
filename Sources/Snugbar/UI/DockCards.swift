import AppKit
import IOKit.ps
import SnugbarCore
import SwiftUI

/// The large view of a widget, above the Dock or below the menu bar.
struct DockCard: View {
    let dock: Dock
    let widget: DockWidget

    var body: some View {
        Group {
            switch widget {
            case .clock: ClockCard()
            case .battery: BatteryCard(battery: dock.battery)
            case .activity, .network, .storage:
                if let stats = dock.tools?.stats { ActivityCard(stats: stats) }
            case .timer: TimerCard(dock: dock)
            case .awake:
                if let awake = dock.tools?.awake {
                    AwakeWindow(awake: awake).padding(.top, Theme.Space.large)
                }
            case .microphone:
                if let mic = dock.tools?.micMute {
                    MicWindow(mic: mic, settings: dock.settings.settings.mic).padding(.top, Theme.Space.large)
                }
            case .mirror: EmptyView()
            case .meeting: MeetingCard(dock: dock)
            case .notes: NoteCard(note: dock.note)
            case .copies: CopiesCard(dock: dock)
            }
        }
        .frame(width: Theme.Size.dockCard)
        .fixedSize(horizontal: false, vertical: true)
        .modifier(DockCardGlass())
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Strings.title(of: widget))
    }
}

struct DockCardGlass: ViewModifier {
    func body(content: Content) -> some View {
        content
            .foregroundStyle(Theme.Palette.onWindow)
            .modifier(
                Glass(
                    shape: RoundedRectangle(cornerRadius: Theme.Radius.pad, style: .continuous),
                    hasShadow: false)
            )
            .padding(Theme.Space.small)
    }
}

private struct ClockCard: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { time in
            VStack(spacing: Theme.Space.medium) {
                VStack(spacing: 2) {
                    Text(time.date.formatted(date: .omitted, time: .standard))
                        .font(Theme.Typeface.countdown).monospacedDigit().minimumScaleFactor(0.6).lineLimit(1)
                    Text(time.date.formatted(date: .complete, time: .omitted)).font(Theme.Typeface.row)
                }
                MonthView(day: Calendar.current.startOfDay(for: time.date))
                PillButton(title: Strings.dockOpenCalendar) {
                    NSWorkspace.shared.open(URL(filePath: "/System/Applications/Calendar.app"))
                }
            }
            .padding(Theme.Space.large)
        }
    }
}

/// The month around a day, in the order of the user's week.
struct MonthView: View {
    let day: Date
    @State private var shift = 0

    /// Empty places before the first day are nil.
    static func days(of month: Date, calendar: Calendar) -> [Int?] {
        guard let range = calendar.range(of: .day, in: .month, for: month),
            let first = calendar.dateInterval(of: .month, for: month)?.start
        else { return [] }
        let before = (calendar.component(.weekday, from: first) - calendar.firstWeekday + 7) % 7
        return Array(repeating: nil, count: before) + range.map { $0 }
    }

    var body: some View {
        let calendar = Calendar.current
        let month = calendar.date(byAdding: .month, value: shift, to: day) ?? day
        let names = calendar.veryShortStandaloneWeekdaySymbols
        let start = calendar.firstWeekday - 1
        VStack(spacing: Theme.Space.small) {
            HStack {
                step(-1, "chevron.left", Strings.dockMonthBefore)
                Text(month.formatted(.dateTime.month(.wide).year())).font(Theme.Typeface.label)
                    .frame(maxWidth: .infinity)
                step(1, "chevron.right", Strings.dockMonthAfter)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                // Below zero, so no name has the number of a day.
                ForEach(-7..<0, id: \.self) { index in
                    Text(names[(start + index + 7) % 7]).foregroundStyle(Theme.Palette.onWindowMuted)
                }
                ForEach(Array(Self.days(of: month, calendar: calendar).enumerated()), id: \.offset) {
                    _, number in
                    let isToday = shift == 0 && number == calendar.component(.day, from: day)
                    Text(number.map(String.init) ?? "")
                        .monospacedDigit()
                        .foregroundStyle(isToday ? Theme.Palette.onEmphasis : Theme.Palette.onWindow)
                        .frame(width: 24, height: 24)
                        .background(isToday ? Theme.Palette.emphasis : .clear, in: Circle())
                }
            }
            .font(Theme.Typeface.row)
        }
    }

    private func step(_ by: Int, _ symbol: String, _ title: String) -> some View {
        Button(title, systemImage: symbol) { shift += by }
            .labelStyle(.iconOnly).buttonStyle(.borderless)
    }
}

private struct BatteryCard: View {
    let battery: Battery?

    /// Seconds, as macOS guesses. Nil while it doesn't know, or with the charger.
    private var left: TimeInterval? {
        let time = IOPSGetTimeRemainingEstimate()
        return time > 0 ? time : nil
    }

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            ZStack {
                Circle().stroke(Theme.Palette.control, lineWidth: 10)
                Circle().trim(from: 0, to: Double(battery?.percent ?? 0) / 100)
                    .stroke(
                        (battery?.percent ?? 100) <= 20 && battery?.isPluggedIn == false
                            ? Theme.Palette.recording : Theme.Palette.switchOn,
                        style: StrokeStyle(lineWidth: 10, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                Text(battery.map { Strings.percent($0.percent) } ?? "–").font(Theme.Typeface.pageTitle)
                    .monospacedDigit()
            }
            .frame(width: 110, height: 110)
            Text(
                battery == nil
                    ? Strings.dockNoBattery
                    : battery?.isPluggedIn == true
                        ? Strings.dockPluggedIn : left.map(Strings.dockBatteryLeft) ?? Strings.dockOnBattery
            )
            .font(Theme.Typeface.row)
            PillButton(title: Strings.dockBatterySettings) {
                if let url = URL(string: "x-apple.systempreferences:com.apple.Battery-Settings.extension") {
                    NSWorkspace.shared.open(url)
                }
            }
        }
        .padding(Theme.Space.large)
    }
}

private struct ActivityCard: View {
    let stats: Stats

    var body: some View {
        StatsCards(stats: stats)
            .onAppear { stats.setOpen(true) }
            .onDisappear { stats.setOpen(false) }
    }
}

private struct TimerCard: View {
    let dock: Dock

    var body: some View {
        let isActive = dock.countdown.isRunning || dock.countdown.isPaused
        VStack(spacing: Theme.Space.medium) {
            TimelineView(.periodic(from: dock.countdown.end ?? .now, by: 1)) { time in
                Text(Strings.clock(dock.countdown.left(at: time.date) ?? 0))
                    .font(Theme.Typeface.countdown).monospacedDigit()
                    .opacity(dock.countdown.isRunning ? 1 : 0.6)
            }
            if isActive {
                HStack(spacing: Theme.Space.small) {
                    PillButton(title: dock.countdown.isPaused ? Strings.timerResume : Strings.timerPause) {
                        dock.toggleCountdown()
                    }
                    PillButton(title: Strings.stop, isMain: true) { dock.cancelCountdown() }
                }
            }
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: Theme.Space.small), count: 2),
                spacing: Theme.Space.small
            ) {
                ForEach(Countdown.lengths, id: \.self) { minutes in
                    PillButton(title: Strings.minutes(minutes)) { dock.startCountdown(minutes: minutes) }
                }
            }
        }
        .padding(Theme.Space.large)
    }
}

// MARK: Folders

/// A picture of a file that can be opened and dragged out.
private struct DockFile<Label: View>: View {
    let file: URL
    let side: CGFloat
    let close: () -> Void
    @ViewBuilder let label: (Image) -> Label
    @State private var picture: NSImage?

    var body: some View {
        label(
            Image(
                nsImage: picture ?? NSWorkspace.shared.icon(forFile: file.path(percentEncoded: false)))
        )
        .contentShape(Rectangle())
        .onDrag { NSItemProvider(contentsOf: file) ?? NSItemProvider() }
        .onTapGesture {
            close()
            NSWorkspace.shared.open(file)
        }
        .task { picture = await DockFiles.picture(of: file, side: side) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DockFiles.name(of: file))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { NSWorkspace.shared.open(file) }
    }
}

struct DockFolderCard: View {
    static let side: CGFloat = 52
    static let row: CGFloat = 60
    /// How far the pictures lie from the right side of a fan of this height.
    static func lean(_ height: CGFloat) -> CGFloat {
        let rows = ((height - 2 * Theme.Space.medium) / row).rounded()
        return rows * rows * 0.9 + Theme.Space.large
    }

    let title: String
    let content: DockFiles.Content
    let view: DockFolder.View
    let openFinder: () -> Void
    let close: () -> Void

    var body: some View {
        if view == .fan { fan } else { grid }
    }

    private var more: String {
        let rest = content.count - content.files.count
        return rest > 0 ? Strings.dockMoreInFinder(rest) : Strings.dockOpenInFinder
    }

    /// The newest file is the lowest, nearest to the folder. The others lean to the right.
    private var fan: some View {
        let rows = content.files.count + 1
        return VStack(alignment: .trailing, spacing: 0) {
            ForEach(0..<rows, id: \.self) { index in
                let height = Double(rows - 1 - index)
                Group {
                    if index == 0 {
                        Button(action: openFinder) {
                            HStack(spacing: Theme.Space.small) {
                                name(more)
                                Image(systemName: "arrow.up.forward.circle.fill")
                                    .resizable().frame(width: 34, height: 34)
                                    .foregroundStyle(.white, Theme.Palette.zone)
                                    .frame(width: Self.side)
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        let file = content.files[content.files.count - index]
                        DockFile(file: file, side: Self.side, close: close) { image in
                            HStack(spacing: Theme.Space.small) {
                                name(DockFiles.name(of: file))
                                image.resizable().scaledToFit().frame(width: Self.side, height: Self.side)
                                    .shadow(radius: 3)
                            }
                        }
                    }
                }
                .frame(height: Self.row)
                .rotationEffect(.degrees(height * 0.7), anchor: .trailing)
                .offset(x: height * height * 0.9)
            }
        }
        .padding(.trailing, Double(rows * rows) * 0.9 + Theme.Space.large)
        .padding([.leading, .vertical], Theme.Space.medium)
        .fixedSize()
    }

    private func name(_ text: String) -> some View {
        Text(text).font(Theme.Typeface.row).lineLimit(1).truncationMode(.middle)
            .foregroundStyle(Theme.Palette.onPad)
            .padding(.horizontal, Theme.Space.medium).padding(.vertical, 5)
            .background(Theme.Palette.pad.opacity(0.88), in: Capsule())
            .frame(maxWidth: 240, alignment: .trailing)
    }

    private var grid: some View {
        let columns = min(max(content.files.count, 3), 6)
        let rows = (content.files.count + columns - 1) / columns
        return VStack(spacing: Theme.Space.medium) {
            Text(title).font(Theme.Typeface.heading).accessibilityAddTraits(.isHeader)
            if content.files.isEmpty {
                Text(Strings.dockEmptyFolder).foregroundStyle(Theme.Palette.onWindowMuted)
                    .frame(maxWidth: .infinity).padding(Theme.Space.large)
            }
            ScrollView {
                LazyVGrid(
                    columns: Array(
                        repeating: GridItem(.fixed(96), spacing: Theme.Space.small), count: columns),
                    spacing: Theme.Space.small
                ) {
                    ForEach(content.files, id: \.self) { file in
                        DockFile(file: file, side: 64, close: close) { image in
                            VStack(spacing: 4) {
                                image.resizable().scaledToFit().frame(width: 64, height: 64)
                                    .shadow(color: .black.opacity(0.35), radius: 1.5)
                                Text(DockFiles.name(of: file)).font(Theme.Typeface.caption).lineLimit(2)
                                    .multilineTextAlignment(.center).truncationMode(.middle)
                                    .frame(height: 30, alignment: .top)
                            }
                            .frame(width: 96)
                        }
                    }
                }
            }
            .scrollIndicators(rows > 4 ? .automatic : .never)
            .frame(height: min(CGFloat(rows), 4) * (98 + Theme.Space.small))
            PillButton(title: more, action: openFinder)
        }
        .padding(Theme.Space.large)
        .frame(width: CGFloat(columns) * (96 + Theme.Space.small) + 2 * Theme.Space.large)
        .modifier(DockCardGlass())
    }
}
