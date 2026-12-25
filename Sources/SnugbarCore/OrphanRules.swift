import Foundation

/// An app that seems to be gone while some of its files are still here.
public struct Orphan: Equatable, Sendable, Identifiable {
    public let id: String
    /// Where something of it was seen.
    public let places: [LibraryPlace]
    /// False when another app of the same maker is installed, or when a command line tool could have left the same files.
    public let isLikely: Bool

    public init(id: String, places: [LibraryPlace], isLikely: Bool) {
        self.id = id
        self.places = places
        self.isLikely = isLikely
    }
}

/// Finds apps that were deleted long ago by the folders that macOS makes for them.
public enum OrphanRules {
    /// macOS makes these for apps, and names them by the ID. Preferences and receipts prove nothing: tools have them too.
    public static let places: [LibraryPlace] = [.containers, .scripts, .savedState, .webKit, .webStorage]
    /// Ready-made parts that many apps contain.
    private static let parts = [
        "org.sparkle-project", "com.firebase", "com.crashlytics", "com.google.keystone", "com.plausiblelabs",
    ]

    /// - Parameters:
    ///   - entries: the names found in each of `places`.
    ///   - installed: the IDs of everything that is still here, also of helpers and of programs that start by themselves.
    public static func find(
        _ entries: [(place: LibraryPlace, name: String)], installed: Set<String>
    ) -> [Orphan] {
        let installed = Set(installed.map { $0.lowercased() }.filter { $0.contains(".") })
        let makers = Set(installed.map(maker))
        /// Those with a folder that carries nothing but the ID of the app.
        var surely: Set<String> = []
        var seen: [String: (id: String, places: Set<LibraryPlace>)] = [:]
        for (place, name) in entries {
            // Groups are shared between apps, so their name isn't the ID of one.
            guard places.contains(place), !name.hasPrefix("."), !name.lowercased().hasPrefix("group") else {
                continue
            }
            let id = LeftoverRules.plainID(name, keepsCase: true)
            let key = id.lowercased()
            guard isID(key), !key.hasPrefix("group"), !key.contains("com.apple."),
                !parts.contains(where: { key == $0 || LeftoverRules.extends(key, $0) }),
                !installed.contains(where: { key == $0 || LeftoverRules.extends(key, $0) })
            else { continue }
            seen[key, default: (id, [])].places.insert(place)
            // With the code of the maker's team in front it is a shared folder, and its users may have other names.
            if name.lowercased().hasPrefix(key), place != .webStorage { surely.insert(key) }
        }
        // Helpers and extensions count as a part of their app.
        var found: [String: (id: String, places: Set<LibraryPlace>)] = [:]
        for (key, value) in seen.sorted(by: { ($0.key.count, $0.key) < ($1.key.count, $1.key) }) {
            if let app = found.keys.first(where: { LeftoverRules.extends(key, $0) }) {
                found[app]?.places.formUnion(value.places)
                if surely.contains(key) { surely.insert(app) }
                continue
            }
            let start = value.id.split(separator: ".").prefix(3).joined(separator: ".")
            let short = start.lowercased()
            // Unless something installed begins the same way.
            let isFree = !installed.contains { $0 == short || LeftoverRules.extends($0, short) }
            let id = isFree ? start : value.id
            found[id.lowercased(), default: (id, [])].places.formUnion(value.places)
            if surely.contains(key) { surely.insert(id.lowercased()) }
        }
        return found.values.map { id, places in
            let maker = maker(id.lowercased())
            return Orphan(
                id: id, places: Self.places.filter(places.contains),
                isLikely: !makers.contains(maker) && surely.contains(id.lowercased()))
        }
        .sorted { $0.id.lowercased() < $1.id.lowercased() }
    }

    private static func isID(_ name: String) -> Bool {
        let parts = name.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count >= 3 && parts.allSatisfy { !$0.isEmpty } && !name.contains(" ")
            && parts[0].count <= 12 && parts[0].allSatisfy(\.isLetter)
    }

    /// Without exceptions for large makers: when one app of theirs is here, their other files may belong to it.
    private static func maker(_ id: String) -> String {
        id.split(separator: ".").prefix(2).joined(separator: ".")
    }

    /// "net.maker.Hand-Mirror" is most likely "Hand Mirror", and "com.shazam.mac" is "Shazam".
    public static func name(of id: String) -> String {
        let parts = id.split(separator: ".").map(String.init)
        guard let last = parts.last else { return id }
        let name = last.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
        guard parts.count >= 3, LeftoverRules.plainWords.contains(last.lowercased()) || last.count <= 4 else {
            return name
        }
        let maker = parts[1].prefix(1).uppercased() + parts[1].dropFirst()
        return ["mac", "macos", "app", "osx"].contains(last.lowercased()) ? maker : maker + " " + name
    }
}
