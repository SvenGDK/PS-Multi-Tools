import XCTest
@testable import Core

/// Compares the conversion of HDR colors with values that are calculated from the standards: SMPTE ST 2084 (PQ), BT.2020, BT.2408 and sRGB.
final class JpegXrColorTests: XCTestCase {
    private func color(_ r: Int, _ g: Int, _ b: Int) -> UInt32 { ImagingSamples.color(r, g, b) }

    /// Red, green and blue of a pixel.
    private func parts(_ pixel: UInt32) -> [Int] { [16, 8, 0].map { Int(pixel >> $0 & 255) } }

    private func toLinear(_ number: Double) -> Double { number <= 0.04045 ? number / 12.92 : pow((number + 0.055) / 1.055, 2.4) }

    private func toSrgb(_ light: Double) -> Double { light <= 0.0031308 ? light * 12.92 : 1.055 * pow(light, 1 / 2.4) - 0.055 }

    private func fromPq(_ number: Double) -> Double {
        let power = pow(number, 1 / 78.84375)
        return 10000 * pow(max(power - 0.8359375, 0) / (18.8515625 - 18.6875 * power), 1 / 0.1593017578125)
    }

    /// The colors in the middle of each square with 16 x 16 pixels.
    private func squares(_ name: String) throws -> [[Int]] {
        let picture = try JpegXrImage.decode(JpegXrSamples.load().file(name))
        return (0..<picture.width * picture.height / 256).map { i in parts(picture.argb[(i / 8 * 16 + 8) * picture.width + i % 8 * 16 + 8]) }
    }

    func testKnowsTheLightOfThePqCurve() {
        let table = JpegXrTone.pqTable()
        // The numbers for 100, 203 and 1000 candela from BT.2408: 51, 58 and 75 percent of the signal.
        let known: [(Int, Double)] = [(0, 0), (520, 100), (594, 203), (769, 1000), (1023, 10000)]
        for (number, nits) in known { XCTAssertEqual(Double(table[number]) * 203, nits, accuracy: nits * 0.01, "\(number)") }
        for number in 0...1023 {
            let expected = fromPq(Double(number) / 1023)
            XCTAssertEqual(Double(table[number]) * 203, expected, accuracy: 0.001 + expected * 1e-5, "\(number)")
        }
    }

    func testGivesBackEverySrgbColor() {
        let tone = JpegXrTone.forScRgb(1)
        XCTAssertEqual(tone.scale, 1)
        for number in 0...255 {
            let light = Float(toLinear(Double(number) / 255))
            let rest = Float(toLinear(Double(255 - number) / 255))
            XCTAssertEqual(tone.toPixel(light, light, light), color(number, number, number))
            XCTAssertEqual(tone.toPixel(light, 0, rest), color(number, 0, 255 - number))
        }
    }

    func testKeepsDarkAndMiddleTonesAndTheDetailsOfBrightParts() {
        for peak in [1.1, 1.5, 2.0, 5.0, 20.0, 49.0] {
            let tone = JpegXrTone.forPq(peak)
            func gray(_ light: Double) -> Int { parts(tone.toPixel(Float(light), Float(light), Float(light)))[2] }
            var last = 0
            for i in 0...20_000 {
                let light = Double(i) / 20_000 * peak
                let number = gray(light)
                let ordinary = Int((toSrgb(min(light, 1)) * 255).rounded())
                // More light never gets darker, nothing gets brighter than it was, and a tenth of white stays as it is.
                XCTAssertTrue(number >= last && number <= ordinary + 1, "\(peak) \(light)")
                if light < 0.1 { XCTAssertLessThanOrEqual(abs(number - ordinary), 1, "\(peak) \(light)") }
                last = number
            }
            XCTAssertEqual(last, 255, "\(peak)")
            XCTAssertTrue((100...252).contains(gray(peak / 4)), "\(peak): \(gray(peak / 4))")
        }
        // Light behind the peak is white, and there is an end at 10000 candela.
        XCTAssertEqual(JpegXrTone.forPq(5).toPixel(9, 9, 9), color(255, 255, 255))
        XCTAssertEqual(JpegXrTone.forPq(100_000).toPixel(1, 0.5, 0.2), JpegXrTone.forPq(10000 / 203).toPixel(1, 0.5, 0.2))
    }

    func testKeepsTheHueOfBrightColors() {
        let tone = JpegXrTone.forPq(20)
        for (r, g, b) in [(12.0, 6.0, 3.0), (1.0, 8.0, 4.0), (3.0, 3.5, 18.0)] {
            let colors = parts(tone.toPixel(Float(r), Float(g), Float(b))).map { toLinear(Double($0) / 255) }
            XCTAssertEqual(colors[1] / colors[0], g / r, accuracy: g / r * 0.03)
            XCTAssertEqual(colors[2] / colors[1], b / g, accuracy: b / g * 0.03)
        }
    }

    func testMovesColorsThatSrgbDoesNotHaveToTheNearestGray() {
        let tone = JpegXrTone.forPq(1)
        // Pure green of BT.2020 with a quarter of the light of white.
        let colors = parts(tone.toPixel(-0.587641 / 4, 1.1329 / 4, -0.100579 / 4))
        XCTAssertEqual(colors.min(), 0)
        XCTAssertEqual(colors.max(), colors[1])
        func gray(_ r: Double, _ g: Double, _ b: Double) -> Double { 0.2126 * r + 0.7152 * g + 0.0722 * b }
        let before = gray(-0.587641 / 4, 1.1329 / 4, -0.100579 / 4)
        let light = colors.map { toLinear(Double($0) / 255) }
        XCTAssertEqual(gray(light[0], light[1], light[2]), before, accuracy: before * 0.02)
        // Light below zero is black.
        XCTAssertEqual(tone.toPixel(-1, -0.5, -0.1), color(0, 0, 0))
    }

    func testIgnoresAFewVeryBrightPixels() {
        var peak = JpegXrPeak()
        for i in 0..<100_000 { peak.add(i % 3 == 0 ? 0.5 : 1) }
        XCTAssertEqual(peak.find(), 1, accuracy: 0.02)
        for _ in 0..<40 { peak.add(45) }
        XCTAssertEqual(peak.find(), 1, accuracy: 0.02)
        for _ in 0..<200 { peak.add(20) }
        XCTAssertEqual(peak.find(), 20, accuracy: 0.4)
        XCTAssertLessThanOrEqual(JpegXrPeak().find(), 0.001)
        // Numbers that are none and light below zero do not end the app.
        for light in [Float.nan, -.nan, .infinity, -.infinity, -1, 0] { peak.add(light) }
    }

    private func eachSquare(_ name: String, _ check: (_ place: Int, _ light: [Double], _ colors: [Int]) -> Void) throws {
        let light = try JpegXrSamples.load().light(name.substringBefore("-"))
        let squares = try squares(name)
        XCTAssertEqual(light.count, squares.count)
        for i in light.indices { check(i, light[i], squares[i]) }
    }

    func testShowsAnOrdinaryPictureInAnHdrFileWithoutAChange() throws {
        for name in ["ordinary-48bppRGB", "ordinary-101010"] {
            try eachSquare(name) { place, light, colors in
                // One step of the 10 bits changes the light by about 1 percent of the strongest color.
                let error = light.max()! * 0.008 + 0.01
                for i in 0..<3 {
                    let least = toSrgb(max(0, light[i] - error) / 203) * 255 - 1
                    let most = toSrgb(min(203, light[i] + error) / 203) * 255 + 1
                    XCTAssertTrue((least...most).contains(Double(colors[i])), "\(name) \(place) \(i): \(colors)")
                }
            }
        }
    }

    func testMakesOnlyTheBrightPartsOfAnHdrPictureDarker() throws {
        let ordinary = try squares("ordinary-48bppRGB")
        let light = try JpegXrSamples.load().light("bright")
        for name in ["bright-48bppRGB", "bright-101010", "bright-half"] {
            let bright = try squares(name)
            for i in light.indices {
                // The brightest light is 4000 candela: up to 40 nothing changes.
                if light[i].max()! <= 40 { XCTAssertTrue(zip(ordinary[i], bright[i]).allSatisfy { abs($0 - $1) <= 2 }, "\(name) \(i): \(ordinary[i]) \(bright[i])") }
                XCTAssertLessThanOrEqual(bright[i].max()!, 255, "\(name) \(i)")
            }
            let gray = Array(bright[24...28])
            XCTAssertTrue(gray.allSatisfy { $0[0] == $0[1] && $0[1] == $0[2] }, name)
            let steps = [bright[7][0]] + gray.map { $0[0] }
            XCTAssertTrue(zip(steps, steps.dropFirst()).allSatisfy { $0 < $1 }, "\(name): \(steps)")
            XCTAssertTrue((190...225).contains(bright[7][0]), name)
            XCTAssertEqual(steps.last, 255, name)
        }
    }

    func testReadsScRgbWithOrdinaryLightAsSrgb() throws {
        // The number 1 is white with 80 candela. The brightest square has 203, so this is an HDR picture that ends at white.
        try eachSquare("ordinary-half") { place, light, colors in
            for i in 0..<3 { XCTAssertLessThanOrEqual(abs(colors[i] - Int((toSrgb(light[i] / 203) * 255).rounded())), 1, "\(place) \(i): \(colors)") }
        }
        // The same picture with a white of 80 candela.
        let tone = JpegXrTone.forScRgb(1.04)
        XCTAssertEqual(tone.scale, 1)
        XCTAssertEqual(tone.toPixel(1, 0.5, 0), color(255, 188, 0))
    }

    func testFindsHdrProfilesByNameNumbersOrCurve() {
        func curve(_ count: Int, _ light: (Double) -> Double) -> [Int] {
            (0..<count).map { Int((min(max(light(Double($0) / Double(count - 1)), 0), 1) * 65535).rounded()) }
        }
        let names = [("ScreenCapturePQ", true), ("Rec. 2100 PQ", true), ("sRGB IEC61966-2.1", false), ("Rec. 2100 HLG", false)]
        for (name, isPq) in names { XCTAssertEqual(JpegXrProfile.isPq(JpegXrSamples.profile(name)), isPq, name) }
        for count in [1024, 4096] { XCTAssertTrue(JpegXrProfile.isPq(JpegXrSamples.profile("HDR10", curve: curve(count) { fromPq($0) / 10000 }))) }
        for power in [1.0, 1.8, 2.2, 2.4, 2.6] { XCTAssertFalse(JpegXrProfile.isPq(JpegXrSamples.profile("Screen", curve: curve(1024) { pow($0, power) })), "\(power)") }
        XCTAssertFalse(JpegXrProfile.isPq(JpegXrSamples.profile("Screen", curve: curve(1024, toLinear))))
        // The numbers of the tag cicp count more than the name.
        XCTAssertTrue(JpegXrProfile.isPq(JpegXrSamples.profile("Display", codes: [9, 16, 0, 1])))
        XCTAssertFalse(JpegXrProfile.isPq(JpegXrSamples.profile("Display PQ", codes: [1, 13, 0, 1])))
        // Damaged profiles are no HDR profiles, and they are no reason to stop.
        let profile = JpegXrSamples.profile("Rec. 2100 PQ", curve: curve(64) { fromPq($0) / 10000 })
        for length in stride(from: 0, to: profile.count, by: 3) { _ = JpegXrProfile.isPq(profile.part(0, length)) }
        for place in 128..<profile.count {
            for value in [0, 0x7F, 0xFF] as [UInt8] {
                var bad = profile
                bad[place] = value
                _ = JpegXrProfile.isPq(bad)
            }
        }
    }

    func testNeedsTheProfileForColorsWith16Bits() throws {
        let file = try JpegXrSamples.load().file("ordinary-48bppRGB")
        let hdr = try JpegXrImage.decode(file)
        // The same file with another name of the profile, and without one.
        var renamed = file
        renamed.put(file.indexOf(JpegXrSamples.utf16("ScreenCapturePQ")), JpegXrSamples.utf16("ScreenCaptureXY"))
        var without = file
        let length = JpegXrSamples.tag(file, 0x8773) - 4
        without.putI32le(length, 0)
        let plain = try JpegXrImage.decode(renamed)
        XCTAssertNotEqual(hdr.argb, plain.argb)
        XCTAssertEqual(try JpegXrImage.decode(without).argb, plain.argb)
        // Without the curve the number for white, 58 percent of the signal, is a gray.
        XCTAssertLessThanOrEqual(abs(parts(plain.argb[8 * 128 + 7 * 16 + 8])[2] - 148), 1)
        XCTAssertGreaterThan(file.i32le(length), 300)
    }
}
