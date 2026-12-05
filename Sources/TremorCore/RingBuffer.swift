import Foundation

/// Fixed-capacity ring buffer with O(1) append and zero heap reallocations after initialization.
public struct RingBuffer<Element: Sendable>: Sendable {
    private var storage: ContiguousArray<Element?>
    private var writeIndex: Int = 0

    public let capacity: Int
    public private(set) var count: Int = 0

    public init(capacity: Int) {
        let safeCapacity = max(1, capacity)
        self.capacity = safeCapacity
        self.storage = ContiguousArray<Element?>(repeating: nil, count: safeCapacity)
    }

    public var isEmpty: Bool {
        count == 0
    }

    public var last: Element? {
        guard count > 0 else { return nil }
        let idx = (writeIndex - 1 + capacity) % capacity
        return storage[idx]
    }

    public mutating func append(_ element: Element) {
        storage[writeIndex] = element
        writeIndex = (writeIndex + 1) % capacity
        if count < capacity {
            count += 1
        }
    }

    public mutating func removeAll() {
        for i in 0..<storage.count {
            storage[i] = nil
        }
        writeIndex = 0
        count = 0
    }

    /// Returns stored elements in chronological order (oldest to newest).
    public var elements: [Element] {
        suffix(count)
    }

    /// Returns up to `maxLength` most recent elements in chronological order.
    public func suffix(_ maxLength: Int) -> [Element] {
        guard count > 0, maxLength > 0 else { return [] }
        let take = min(count, maxLength)
        var result: [Element] = []
        result.reserveCapacity(take)

        let start = (writeIndex - take + capacity) % capacity
        for offset in 0..<take {
            let idx = (start + offset) % capacity
            if let value = storage[idx] {
                result.append(value)
            }
        }
        return result
    }
}
