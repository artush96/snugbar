import Foundation

/// Choosing a file of an open folder with the keyboard.
public enum FolderPick {
    public enum Key: Sendable { case left, right, up, down }

    /// - Parameters:
    ///   - columns: 1 for a fan, where the first file is the lowest.
    ///   - isFan: up goes to the next one.
    public static func move(_ index: Int?, _ key: Key, count: Int, columns: Int, isFan: Bool = false) -> Int?
    {
        guard count > 0 else { return nil }
        guard let index, (0..<count).contains(index) else { return 0 }
        let step =
            switch key {
            case .left: isFan ? 0 : -1
            case .right: isFan ? 0 : 1
            case .up: isFan ? 1 : -columns
            case .down: isFan ? -1 : columns
            }
        let next = index + step
        if (0..<count).contains(next) { return next }
        // From a full row down into the last, shorter one.
        if key == .down, !isFan, index / columns < (count - 1) / columns { return count - 1 }
        return index
    }

    /// The first name that begins with what was typed.
    public static func find(_ typed: String, in names: [String]) -> Int? {
        guard !typed.isEmpty else { return nil }
        return names.firstIndex {
            $0.range(of: typed, options: [.anchored, .caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}
