import Foundation

/// Layouts written to a file to keep or share. A file may come from a stranger, so nothing in it is trusted.
public struct LayoutFile: Codable, Equatable, Sendable {
    public static let maxBytes = 1_000_000
    private static let knownFormat = "snugbar-layouts"
    /// From before the app was renamed.
    private static let oldFormat = "zonepad-layouts"
    private static let currentVersion = 2

    public enum Invalid: Error, Equatable {
        case notLayouts
        case newerVersion
    }

    public let format: String
    public let version: Int
    public let layouts: [PadLayout]

    /// - Parameter home: the user's home folder, replaced with "~" so a shared file doesn't carry their name.
    public init(exporting layouts: [PadLayout], home: String) {
        format = Self.knownFormat
        version = Self.currentVersion
        let ids = Set(layouts.map(\.id))
        self.layouts = layouts.map { layout in
            layout.mappingActions { action in
                switch action {
                case .openFile(let path) where path == home || path.hasPrefix(home + "/"):
                    return .openFile(path: "~" + path.dropFirst(home.count))
                // Another Mac gives the same Apple Shortcut another identifier, but it can be run by name.
                case .runShortcut(_, let name): return .runShortcut(id: name, name: name)
                case .goToLayout(let id) where !ids.contains(id): return nil
                default: return action
                }
            }
        }
    }

    /// The layouts in a file, with new identifiers so they never replace the user's own.
    public static func read(_ data: Data, home: String) throws(Invalid) -> [PadLayout] {
        guard data.count <= maxBytes, let header = try? JSONDecoder().decode(Header.self, from: data),
            [knownFormat, oldFormat].contains(header.format)
        else { throw .notLayouts }
        guard header.version <= currentVersion else { throw .newerVersion }
        guard let file = try? JSONDecoder().decode(Self.self, from: data), !file.layouts.isEmpty,
            file.layouts.count <= Configuration.maxLayouts
        else { throw .notLayouts }
        let ids = Dictionary(file.layouts.map { ($0.id, UUID()) }, uniquingKeysWith: { first, _ in first })
        return file.layouts.map { layout in
            layout.mappingActions(id: ids[layout.id] ?? UUID()) { action in
                switch action {
                case .openFile(let path) where path == "~" || path.hasPrefix("~/"):
                    return .openFile(path: home + path.dropFirst())
                case .openFile(let path) where !path.hasPrefix("/"): return nil
                case .goToLayout(let id): return ids[id].map { .goToLayout($0) }
                default: return action
                }
            }
        }
    }

    private struct Header: Decodable {
        let format: String
        let version: Int
    }
}

extension PadLayout {
    /// A copy with every action changed, steps included. Losing one step empties the whole zone.
    fileprivate func mappingActions(id: UUID? = nil, _ change: (ZoneAction) -> ZoneAction?) -> PadLayout {
        let zones = zones.map { zone in
            guard let action = zone.action else { return zone }
            var changed = zone
            if case .sequence(let steps) = action {
                let mapped = steps.compactMap(change)
                changed.action = mapped.count == steps.count ? .sequence(mapped) : nil
            } else {
                changed.action = change(action)
            }
            return changed.action == nil ? Zone(width: zone.width) : changed
        }
        return PadLayout(
            id: id ?? self.id, name: name, style: style, grid: grid, controls: controls, zones: zones,
            apps: apps)
    }
}
