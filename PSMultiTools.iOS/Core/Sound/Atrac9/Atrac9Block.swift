// Part of LibAtrac9 by Alex Barney (MIT License, see Atrac9Decoder.swift), https://github.com/Thealexbarney/LibAtrac9
import Foundation

/// State of a substream. It is used again for every frame.
final class Atrac9Block {
    let config: Atrac9Config
    let type: Atrac9BlockType
    let channels: [Atrac9Channel]

    var isFirstInSuperframe = false
    var reusesBands = false

    var bandCount = 0
    var unitCount = 0

    /// From this unit on both channels share the spectrum of the primary one.
    var stereoUnit = 0

    /// First unit behind the ones that are made up from lower frequencies.
    var extensionUnit = 0
    var previousUnitCount = 0

    let gradient = Atrac9Channel.list()
    var gradientMode = 0
    var gradientStartUnit = 0
    var gradientStartValue = 0
    var gradientEndUnit = 0
    var gradientEndValue = 0
    var gradientBoundary = 0

    var primaryChannel = 0
    var invertsUnit = [Bool](repeating: false, count: Atrac9Channel.units)

    var hasExtension = false
    var hasExtensionData = false

    init(_ config: Atrac9Config, _ type: Atrac9BlockType) {
        self.config = config
        self.type = type
        channels = (0..<type.channels).map { Atrac9Channel($0, config) }
    }

    deinit { gradient.deallocate() }
}

/// State of a channel. The lists have no checks, so nobody may use a unit behind the last one. ``Atrac9Tables/bandsToUnits`` has none.
final class Atrac9Channel {
    /// Length of the lists with one number for each frequency.
    static let frequencies = 256

    /// Highest number of units. The lists have one place more.
    static let units = 30

    let index: Int
    let mdct: Atrac9Mdct
    let spectrum: UnsafeMutablePointer<Double>
    let quantized: UnsafeMutablePointer<Int32>
    let quantizedFine: UnsafeMutablePointer<Int32>

    /// Units that the stream has values for.
    var codedUnits = 0
    let scaleFactors = list()
    let previousScaleFactors = list()

    let precisions = list()
    let finePrecisions = list()
    let precisionMask = list()
    let books = list()

    var extensionMode = 0
    var extensionValueCount = 0
    var extensionValues = [0, 0, 0, 0]
    var noise: Atrac9Noise?

    init(_ index: Int, _ config: Atrac9Config) {
        self.index = index
        mdct = Atrac9Mdct(config.frameSamplesPower)
        spectrum = Self.zeros(Self.frequencies)
        quantized = Self.zeros(Self.frequencies)
        quantizedFine = Self.zeros(Self.frequencies)
    }

    deinit {
        spectrum.deallocate()
        quantized.deallocate()
        quantizedFine.deallocate()
        for list in [scaleFactors, previousScaleFactors, precisions, finePrecisions, precisionMask, books] { list.deallocate() }
    }

    /// One number for each unit.
    static func list() -> UnsafeMutablePointer<Int> { zeros(units + 1) }

    private static func zeros<T: Numeric>(_ count: Int) -> UnsafeMutablePointer<T> {
        let list = UnsafeMutablePointer<T>.allocate(capacity: count)
        list.initialize(repeating: 0, count: count)
        return list
    }
}

/// The random numbers of the format, an Xorshift generator with four words of 16 bits.
struct Atrac9Noise {
    private var a: Int
    private var b: Int
    private var c: Int
    private var d: Int

    init(_ seed: Int) {
        let start = 0x4D93 * (seed ^ seed >> 14)
        a = (3 - start) & 0xFFFF
        b = (2 - start) & 0xFFFF
        c = (1 - start) & 0xFFFF
        d = -start & 0xFFFF
    }

    /// Fills frequencies with numbers from -1 to 1.
    mutating func fill(_ spectrum: UnsafeMutablePointer<Double>, _ range: Range<Int>) { for i in range { spectrum[i] = Double(next()) / 65535 * 2 - 1 } }

    private mutating func next() -> Int {
        let mixed = (d ^ d << 5) & 0xFFFF
        d = c
        c = b
        b = a
        a = (mixed ^ a ^ (mixed ^ a >> 5) >> 4) & 0xFFFF
        return a
    }
}
