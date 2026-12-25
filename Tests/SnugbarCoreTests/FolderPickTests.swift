import Testing

@testable import SnugbarCore

struct FolderPickTests {
    @Test func theArrowsStayInTheGrid() {
        func go(_ index: Int?, _ key: FolderPick.Key) -> Int? {
            FolderPick.move(index, key, count: 8, columns: 3)
        }
        #expect(go(nil, .down) == 0 && go(99, .left) == 0)
        #expect(go(0, .left) == 0 && go(0, .up) == 0 && go(0, .right) == 1 && go(1, .down) == 4)
        #expect(go(5, .down) == 7 && go(7, .down) == 7 && go(7, .right) == 7 && go(4, .up) == 1)
        #expect(FolderPick.move(nil, .up, count: 0, columns: 3) == nil)
        // The first file of a fan is the lowest.
        #expect(FolderPick.move(0, .up, count: 3, columns: 1, isFan: true) == 1)
        #expect(FolderPick.move(0, .down, count: 3, columns: 1, isFan: true) == 0)
        #expect(FolderPick.move(2, .up, count: 3, columns: 1, isFan: true) == 2)
        #expect(FolderPick.move(1, .left, count: 3, columns: 1, isFan: true) == 1)
    }

    @Test func typingFindsAName() {
        let names = ["Letter.txt", "Éclair.png", "list.txt"]
        #expect(FolderPick.find("li", in: names) == 2 && FolderPick.find("e", in: names) == 1)
        #expect(FolderPick.find("", in: names) == nil && FolderPick.find("x", in: names) == nil)
    }
}
