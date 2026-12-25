import SnugbarCore
import SwiftUI

/// The next event of the calendar, with a button to join.
struct MeetingCard: View {
    let dock: Dock

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            switch dock.meetingAccess {
            case .notAsked:
                CardHint(symbol: "calendar", text: Strings.calendarNote)
                PillButton(title: Strings.calendarAllow, isMain: true) {
                    Task { await dock.askForCalendar() }
                }
            case .refused: CardHint(symbol: "calendar.badge.exclamationmark", text: Strings.calendarRefused)
            case .allowed:
                if let meeting = dock.meeting {
                    TimelineView(.everyMinute) { time in
                        VStack(spacing: 4) {
                            Text(Strings.meetingWhen(meeting, at: time.date))
                                .font(Theme.Typeface.rowChosen).foregroundStyle(Theme.Palette.onWindowMuted)
                            Text(meeting.title).font(Theme.Typeface.heading).lineLimit(3)
                                .multilineTextAlignment(.center)
                            Text(meeting.start...meeting.end).font(Theme.Typeface.row)
                        }
                    }
                    if let link = meeting.link {
                        PillButton(title: Strings.meetingJoin, isMain: true) {
                            dock.closeCards()
                            NSWorkspace.shared.open(link)
                        }
                    }
                } else {
                    CardHint(symbol: "calendar", text: Strings.meetingNone)
                }
                PillButton(title: Strings.dockOpenCalendar) {
                    dock.closeCards()
                    NSWorkspace.shared.open(URL(filePath: "/System/Applications/Calendar.app"))
                }
            }
        }
        .padding(Theme.Space.large)
        .frame(maxWidth: .infinity)
        .onAppear { dock.readMeeting() }
    }
}

struct NoteCard: View {
    @Bindable var note: DockNote
    @FocusState private var isWriting: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Space.small) {
            TextEditor(text: $note.text)
                .font(Theme.Typeface.label.weight(.regular))
                .scrollContentBackground(.hidden)
                .focused($isWriting)
                .overlay(alignment: .topLeading) {
                    if note.text.isEmpty {
                        Text(Strings.dockNoteEmpty).font(Theme.Typeface.label.weight(.regular))
                            .foregroundStyle(Theme.Palette.onWindowMuted)
                            // Where the text of the editor begins.
                            .padding(.leading, 5).allowsHitTesting(false)
                    }
                }
                .frame(height: Theme.Size.dockNote)
                .accessibilityLabel(Strings.title(of: DockWidget.notes))
            if note.hasFailed { Notice(text: Strings.dockNoteFailed) }
        }
        .padding(Theme.Space.large)
        .onAppear { isWriting = true }
        .onDisappear { note.save() }
    }
}

/// The newest copies. A click pastes one into the app in front.
struct CopiesCard: View {
    private static let most = 8
    let dock: Dock
    /// Read only while the card is open. Nil until then, and while the history is off.
    @State var copies: [Clip]?

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            if !dock.settings.settings.clipboard.isOn {
                CardHint(symbol: "list.clipboard", text: Strings.notchHistoryOff)
            } else if let copies {
                if copies.isEmpty { CardHint(symbol: "list.clipboard", text: Strings.notchNoCopies) }
                VStack(spacing: 2) {
                    ForEach(copies.prefix(Self.most)) { clip in
                        Button {
                            dock.use(clip)
                        } label: {
                            HStack(spacing: Theme.Space.small) {
                                ClipPicture(clip: clip)
                                Text(clip.label).font(Theme.Typeface.row).lineLimit(1)
                                    .truncationMode(.middle)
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
                PillButton(title: Strings.openClipboard) { dock.openHistory() }
            }
        }
        .padding(Theme.Space.medium)
        .frame(maxWidth: .infinity)
        .task { if let found = await dock.tools?.copies?.recentCopies() { copies = found } }
    }
}

private struct CardHint: View {
    let symbol: String
    let text: String

    var body: some View {
        VStack(spacing: Theme.Space.small) {
            Image(systemName: symbol).font(Theme.Typeface.zoneIcon).accessibilityHidden(true)
            Text(text).font(Theme.Typeface.row).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(Theme.Palette.onWindowMuted)
        .padding(.vertical, Theme.Space.small)
    }
}
