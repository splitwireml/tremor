import Testing
@testable import TremorCore

@Suite("RingBuffer Tests")
struct RingBufferTests {
    @Test("Empty buffer starts empty")
    func emptyBufferStartsWithZeroCount() {
        let buffer = RingBuffer<Int>(capacity: 5)
        #expect(buffer.isEmpty)
        #expect(buffer.count == 0)
        #expect(buffer.last == nil)
        #expect(buffer.elements.isEmpty)
        #expect(buffer.suffix(3).isEmpty)
    }

    @Test("Preserves order up to exact capacity")
    func underAndExactCapacityPreservesOrder() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(10)
        buffer.append(20)
        buffer.append(30)

        #expect(!buffer.isEmpty)
        #expect(buffer.count == 3)
        #expect(buffer.last == 30)
        #expect(buffer.elements == [10, 20, 30])
        #expect(buffer.suffix(2) == [20, 30])
    }

    @Test("Overwriting wraps around chronologically")
    func overwritingWrapsAroundInChronologicalOrder() {
        var buffer = RingBuffer<Int>(capacity: 4)
        for value in 1...7 {
            buffer.append(value)
        }

        #expect(buffer.count == 4)
        #expect(buffer.last == 7)
        #expect(buffer.elements == [4, 5, 6, 7])
        #expect(buffer.suffix(2) == [6, 7])
        #expect(buffer.suffix(10) == [4, 5, 6, 7])
    }

    @Test("removeAll resets storage cleanly")
    func removeAllResetsBufferCleanly() {
        var buffer = RingBuffer<String>(capacity: 2)
        buffer.append("a")
        buffer.append("b")
        buffer.removeAll()

        #expect(buffer.isEmpty)
        #expect(buffer.count == 0)
        #expect(buffer.last == nil)

        buffer.append("c")
        #expect(buffer.elements == ["c"])
        #expect(buffer.last == "c")
    }
}
