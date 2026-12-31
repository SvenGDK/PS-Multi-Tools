import Foundation

/// Keeps the values that were used last, for example open files.
struct LastUsed<Key: Hashable, Value> {
    private let most: Int
    private var values: [Key: (value: Value, use: Int)] = [:]
    private var uses = 0

    init(most: Int) { self.most = most }

    /// The value of a key. It counts as used now.
    mutating func get(_ key: Key) -> Value? {
        guard let value = values[key]?.value else { return nil }
        uses += 1
        values[key] = (value, uses)
        return value
    }

    /// Adds a value and returns the one that has to leave for it, if any.
    @discardableResult
    mutating func put(_ key: Key, _ value: Value) -> Value? {
        uses += 1
        if let old = values.updateValue((value, uses), forKey: key) { return old.value }
        if values.count <= most { return nil }
        let oldest = values.min { $0.value.use < $1.value.use }!.key
        return values.removeValue(forKey: oldest)?.value
    }

    /// Forgets everything and returns what there was.
    @discardableResult
    mutating func removeAll() -> [Value] {
        let all = values.values.map(\.value)
        values = [:]
        return all
    }
}
