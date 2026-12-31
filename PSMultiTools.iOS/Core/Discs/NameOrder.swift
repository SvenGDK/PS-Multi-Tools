import Foundation

/// Compares two names by their capital letters, sign by sign. Discs and packages need this order. It does not depend on the language.
/// The usual comparison without case uses small letters, which puts "_" at another place. The result is negative when the first name comes first.
func compareCapitals(_ a: String, _ b: String) -> Int {
    var first = a.utf16.makeIterator()
    var second = b.utf16.makeIterator()
    while true {
        guard let left = first.next() else { return second.next() == nil ? 0 : -1 }
        guard let right = second.next() else { return 1 }
        let order = Int(capitalUnit(left)) - Int(capitalUnit(right))
        if order != 0 { return order }
    }
}

/// The capital letter when it is a single one. "ß" and other letters without a capital form of their own stay as they are.
private func capitalUnit(_ unit: UInt16) -> UInt16 {
    if unit < 128 { return (97...122).contains(unit) ? unit - 32 : unit }
    guard let sign = Unicode.Scalar(unit) else { return unit }
    // Some Greek letters have a single capital form only at the beginning of a word. The other form has two letters.
    for form in [sign.properties.uppercaseMapping, sign.properties.titlecaseMapping] {
        let units = Array(form.utf16)
        if units.count == 1 { return units[0] }
    }
    return unit
}
