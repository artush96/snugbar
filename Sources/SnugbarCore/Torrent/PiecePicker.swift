import Foundation

public enum FilePriority: Int, Codable, CaseIterable, Sendable { case skip, low, normal, high }

/// Decides which block is asked from whom.
public struct PiecePicker: Sendable {
    public struct Work: Sendable {
        /// How many were asked for each block. -1 means it is here.
        var asked: [Int]
        public var data: [UInt8]
        var missing: Int
    }

    /// Pieces that are in memory at the same time, in bytes.
    static let mostMemory = 96 << 20
    /// The first and last part of a film, so a player can open it early.
    static let edge = 2 << 20

    public let info: TorrentInfo
    public private(set) var have: PieceSet
    public private(set) var priorities: [FilePriority]
    public var isInOrder = false
    private var wanted: [FilePriority]
    private var edges: Set<Int> = []
    private var owners: [Int]
    private var works: [Int: Work] = [:]
    /// Below it, in order, everything wanted is here.
    private var salt: Int

    public init(_ info: TorrentInfo, have: PieceSet, priorities: [FilePriority]? = nil, salt: Int = 0) {
        self.info = info
        self.have = have
        self.salt = salt
        let normal = [FilePriority](repeating: .normal, count: info.files.count)
        self.priorities = priorities?.count == info.files.count ? priorities ?? normal : normal
        owners = Array(repeating: 0, count: info.pieces)
        wanted = []
        plan()
    }

    private mutating func plan() {
        wanted = Array(repeating: .skip, count: info.pieces)
        edges = []
        for (file, priority) in zip(info.files, priorities) where priority != .skip {
            let range = info.pieces(of: file)
            // A piece at the border belongs to two files.
            for piece in range where wanted[piece].rawValue < priority.rawValue { wanted[piece] = priority }
            for end in [file.offset, max(file.offset, file.offset + file.size - Self.edge)]
            where file.size > 0 {
                edges.insert(end / info.pieceLength)
            }
        }
        for piece in works.keys where wanted[piece] == .skip { works[piece] = nil }
    }

    public mutating func set(_ priority: FilePriority, for files: [Int]) {
        for file in files where priorities.indices.contains(file) { priorities[file] = priority }
        plan()
    }

    public mutating func seen(_ pieces: PieceSet, isGone: Bool = false) {
        for (piece, isSet) in pieces.bits.enumerated() where isSet && owners.indices.contains(piece) {
            owners[piece] += isGone ? -1 : 1
        }
    }
    public mutating func seen(_ piece: Int) { if owners.indices.contains(piece) { owners[piece] += 1 } }

    public func isWanted(_ piece: Int) -> Bool {
        wanted.indices.contains(piece) && wanted[piece] != .skip && !have.has(piece)
    }
    public func isInteresting(_ pieces: PieceSet) -> Bool {
        pieces.bits.indices.contains { pieces.bits[$0] && isWanted($0) }
    }
    /// Everything the user chose is here.
    public var isDone: Bool { !wanted.indices.contains(where: isWanted) }

    /// Bytes of the chosen files.
    public var wantedSize: Int {
        wanted.indices.reduce(0) { $0 + (wanted[$1] == .skip ? 0 : info.length(of: $1)) }
    }
    public var doneSize: Int {
        wanted.indices.reduce(0) { $0 + (wanted[$1] != .skip && have.has($1) ? info.length(of: $1) : 0) }
    }
    public var haveSize: Int {
        wanted.indices.reduce(0) { $0 + (have.has($1) ? info.length(of: $1) : 0) }
    }
    public func done(of file: TorrentFile) -> Int {
        info.pieces(of: file).reduce(0) { sum, piece in
            guard have.has(piece) else { return sum }
            let start = max(piece * info.pieceLength, file.offset)
            let end = min((piece + 1) * info.pieceLength, file.offset + file.size)
            return sum + max(end - start, 0)
        }
    }

    /// - Parameter except: what this one was already asked for.
    public mutating func pick(from pieces: PieceSet, count: Int, except: Set<BlockID>) -> [BlockID] {
        var picked: [BlockID] = []
        // First what was begun: only a whole piece can be checked and shared.
        for piece in works.keys.sorted(by: isBefore) where pieces.has(piece) {
            take(piece, atMost: 0, count: count, except: except, into: &picked)
            if picked.count >= count { return picked }
        }
        while picked.count < count, works.count * info.pieceLength < Self.mostMemory || works.isEmpty {
            guard let next = best(of: pieces) else { break }
            let length = info.length(of: next)
            let blocks = (length - 1) / TorrentInfo.block + 1
            works[next] = Work(
                asked: Array(repeating: 0, count: blocks), data: Array(repeating: 0, count: length),
                missing: blocks)
            take(next, atMost: 0, count: count, except: except, into: &picked)
        }
        // Close to the end everyone may be asked, so one slow answer doesn't hold up all.
        if picked.isEmpty, best(of: nil) == nil {
            for piece in works.keys where pieces.has(piece) {
                take(piece, atMost: 2, count: count, except: except, into: &picked)
                if picked.count >= count { break }
            }
        }
        return picked
    }

    private mutating func take(
        _ piece: Int, atMost: Int, count: Int, except: Set<BlockID>, into picked: inout [BlockID]
    ) {
        guard let blocks = works[piece]?.asked.count else { return }
        for number in 0..<blocks where picked.count < count {
            guard let asked = works[piece]?.asked[number], asked >= 0, asked <= atMost else { continue }
            let block = block(number, of: piece)
            guard !except.contains(block), !picked.contains(block) else { continue }
            works[piece]?.asked[number] += 1
            picked.append(block)
        }
    }

    private func block(_ number: Int, of piece: Int) -> BlockID {
        let offset = number * TorrentInfo.block
        return BlockID(
            piece: piece, offset: offset, length: min(TorrentInfo.block, info.length(of: piece) - offset))
    }

    private func isBefore(_ one: Int, _ other: Int) -> Bool {
        if wanted[one] != wanted[other] { return wanted[one].rawValue > wanted[other].rawValue }
        if isInOrder {
            let isEdge = edges.contains(one)
            return isEdge != edges.contains(other) ? isEdge : one < other
        }
        if owners[one] != owners[other] { return owners[one] < owners[other] }
        // Not the same for everybody, so all have something to give to each other.
        return mixed(one) < mixed(other)
    }
    private func mixed(_ piece: Int) -> Int { (piece &* 7_919 &+ salt) & 0xFFFF }

    private func best(of pieces: PieceSet?) -> Int? {
        var best: Int?
        for piece in wanted.indices where isWanted(piece) && works[piece] == nil {
            guard pieces?.has(piece) ?? true else { continue }
            if let known = best, !isBefore(piece, known) { continue }
            best = piece
        }
        return best
    }

    /// It didn't come.
    public mutating func giveBack(_ blocks: some Sequence<BlockID>) {
        for block in blocks {
            let number = block.offset / TorrentInfo.block
            guard let asked = works[block.piece]?.asked, asked.indices.contains(number), asked[number] > 0
            else { continue }
            works[block.piece]?.asked[number] -= 1
        }
    }

    /// - Returns: the whole piece when this was the last part of it. It still has to be checked.
    public mutating func received(_ piece: Int, offset: Int, _ data: [UInt8]) -> [UInt8]? {
        let number = offset / TorrentInfo.block
        guard offset % TorrentInfo.block == 0, let asked = works[piece]?.asked,
            asked.indices.contains(number),
            asked[number] >= 0, block(number, of: piece).length == data.count
        else { return nil }
        works[piece]?.asked[number] = -1
        works[piece]?.data.replaceSubrange(offset..<offset + data.count, with: data)
        works[piece]?.missing -= 1
        guard works[piece]?.missing == 0 else { return nil }
        return works[piece]?.data
    }

    /// After the check. A wrong one is loaded again.
    public mutating func finished(_ piece: Int, isRight: Bool) {
        works[piece] = nil
        if isRight { have.insert(piece) }
    }

    public mutating func setHave(_ pieces: PieceSet) {
        have = pieces
        works = [:]
    }
}
