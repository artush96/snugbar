import SwiftUI

struct SymbolPicker: View {
    static let symbols = [
        "star", "heart", "bolt", "flame", "house", "person", "person.2", "envelope", "message", "phone",
        "video", "calendar", "clock", "timer", "bell", "bookmark", "tag", "flag", "paperclip", "link",
        "doc", "doc.text", "folder", "tray", "archivebox", "note.text", "book", "graduationcap", "pencil",
        "paintbrush", "scissors", "wrench", "hammer", "gearshape", "terminal", "keyboard", "display",
        "laptopcomputer", "printer", "camera", "photo", "music.note", "headphones", "mic", "speaker.wave.2",
        "play", "pause", "globe", "map", "location", "airplane", "car", "cart", "creditcard", "chart.bar",
        "lightbulb", "moon", "sun.max", "cloud", "lock", "key", "eye", "magnifyingglass", "trash",
    ]

    let selected: String?
    let choose: (String?) -> Void

    var body: some View {
        VStack(spacing: Theme.Space.medium) {
            ChoiceButton(isOn: selected == nil) {
                choose(nil)
            } content: {
                Text(Strings.automatic)
            }
            ScrollView {
                LazyVGrid(
                    columns: Array(repeating: GridItem(.fixed(Theme.Size.hitTarget)), count: 6),
                    spacing: Theme.Space.small
                ) {
                    ForEach(Self.symbols, id: \.self) { symbol in
                        ChoiceButton(isOn: symbol == selected) {
                            choose(symbol)
                        } content: {
                            Image(systemName: symbol)
                        }
                        .accessibilityLabel(symbol.replacingOccurrences(of: ".", with: " "))
                    }
                }
            }
            .frame(height: 300)
        }
        .foregroundStyle(Theme.Palette.onWindow)
        .padding(Theme.Space.large)
        .background(Theme.Palette.window)
    }
}
