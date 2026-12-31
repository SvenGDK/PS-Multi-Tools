import XCTest
@testable import Core

/// The small files of a package. The expected checksums are those of the Android app.
final class SystemFilesTests: XCTestCase {
    override func setUp() { BuildData.useAppFiles() }

    func testKeystonesBelongToThePasscode() {
        XCTAssertEqual(BuildData.hash(SystemFiles.createKeystone(Ps5PackageOptions.defaultPasscode)), "eac33dff8211aa288d5fa2b74477b06a92b561e4b4fb330b1c5be202f5abb19f")
        XCTAssertEqual(BuildData.hash(SystemFiles.createKeystone("abcdefghijklmnopqrstuvwxyz-_0123")), "8dc810f19f9e3d81bdaa073377fa9251f5227a8b92f7c4e9895d146b4719c819")
    }

    func testLicensesHaveTheRightSignature() throws {
        let app = "UP9000-PPSA00000_00-PROSPERO00000000"
        let licenses = [
            ("standard", "ffb7abefa419a4941d83326242d614b771208c591b21f1fcc4f6e4c9ddd9e172"), ("DEMO", "7cc77df5313f95e48c7d6f3267c6aa733bfd3315b71ec0fd3ac9e044fab57795"),
            ("upgradable", "e8886e89d51ce101b3c5f1082b7ce6ba1f96bcf57257f27661df23a23e1348ae"),
        ]
        for (kind, checksum) in licenses { XCTAssertEqual(BuildData.hash(try LicenseFiles.createLicense(app, false, kind, nil)), checksum, kind) }
        XCTAssertEqual(BuildData.hash(LicenseFiles.createInfo(app, false, nil)), "f31151b52f3486b66536814e701433fbccf5f15dbdb324827066470e0026b618")

        let addOn = "EP1000-PPSA00001_00-ABCDEFGHIJKLMNOP"
        let key = (0..<16).map { UInt8($0) }
        XCTAssertEqual(BuildData.hash(try LicenseFiles.createLicense(addOn, true, "", key)), "67fc542205215310adbd3f1d807fc06bfa018dbd624280a629750bc3170a804d")
        XCTAssertEqual(BuildData.hash(LicenseFiles.createInfo(addOn, true, key)), "2668105b3c6649f7d006f3ca5c2bcd68a798cf8f6b354b085bf894339a4d882a")
    }

    func testDamagedNetworkFilesAreFound() throws {
        var random = JavaRandom(77)
        var lines: [String] = []
        for i in 0..<400 {
            let name = i % 2 == 0 ? "npbind.dat" : "nptitle.dat"
            var data = bytes(i % 2 == 0 ? 532 : 160)
            if i % 2 == 0 {
                data.put(0, [0xD2, 0x94, 0xA0, 0x18, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 2, 0x14])
                data.put(0x80, [0, 0x20, 0, 8, 1, 2, 3, 4, 5, 6, 7, 8, 0, 0x10, 0, 12])
                data.put(0x90, Array("NPWR00001_00".utf8))
            } else {
                data.put(0, Array("NPTD".utf8))
                data[7] = 0x80
                data.put(0x10, Array("PPSA00001_00".utf8))
            }
            for _ in 0..<random.nextInt(4) {
                let at = random.nextInt(random.nextInt(2) == 0 ? 0x20 : 0xA0)
                data[at] = random.nextInt(2) == 0 ? 0 : UInt8(random.nextInt(256))
            }
            lines.append(try SystemFiles.problemOf(name, SourceFile(path: "sce_sys/" + name, data: data)) ?? "null")
        }
        XCTAssertEqual(lines.filter { $0 == "null" }.count, 318)
        XCTAssertEqual(BuildData.hash(lines.joined(separator: "\n").utf8Bytes), "539fc6b6b076f9ebbbb9db4548a81553df9f2a987fe6a0362376f2282c1ff9e2")
    }

    func testArchivesGetTheRightChecksum() throws {
        let checksums = [
            95: "ad0b6d4757eedb7afbb1ebb8cb29f2b8849d2bdcc9cba8d5def61362c04cc2b5", 96: "4f6e65c8a65a5b7aaa7f8e7f511dc17d805cbe8b49903fa683db4ddc24900d38",
            97: "f026444c3f24f712f004cca728f199fd5503d02ce4ca26db5c16eaf50d005a52", 500_000: "4d865db5a93a2b17fb66b2392478167da9d543f28e39da308d7353c4a0098f41",
        ]
        for (size, checksum) in checksums {
            var data = Samples.random(size, 8)
            data.put(0, [0xB2, 0x28, 0xC6, 0x0A])
            let repaired = try SystemFiles.repairArchive(SourceFile(path: "a.ucp", data: data), Operation()).read()
            XCTAssertEqual(BuildData.hash(repaired), checksum, "\(size)")
            XCTAssertEqual(try SystemFiles.repairArchive(SourceFile(path: "a.ucp", data: repaired), Operation()).read(), repaired)
        }
    }

    func testPathsHaveTheHashesOfTheFormat() {
        let hashes: [String: UInt64] = [
            "": 0x2984_2E87_F7FA_7305, "a": 0x21A4_2E83_F7FA_7305, "eboot.bin": 0xF16A_60EE_E4F2_47FC, "EBOOT.BIN": 0xF16A_60EE_E4F2_47FC, "12345678": 0x7D63_5A41_311C_9601,
            "123456789": 0x5174_E527_958E_4A02, "sce_sys/about/right.sprx": 0xAEC9_F8DA_C5E9_F40B,
        ]
        for (path, hash) in hashes { XCTAssertEqual(PathTable.hash(path), hash, path) }
        var table = PathTable()
        for i in 0..<1000 { table.addNode("folder \(i % 7)/File \(i).dat", i, i % 5 == 0, i % 3 == 0, i * 77, isEmpty: i % 11 == 0) }
        for i in 0..<1000 { table.addSize("size \(i % 7)/File \(i).dat", i * 123_456_789 * 1000, i * 77) }
        XCTAssertEqual(BuildData.hash(table.toBytes()), "0914ee3ae573426864fdd94060c2bb82f0acc1b61b4a94fd49c72981deb5a512")
    }

    func testXmlLeavesOutWhatItDoesNotAllow() throws {
        let texts = [
            "plain", "", "a<b>&\"c'", "\t\n\r\r\n\r", "\u{0}\u{1}\u{1F}x\u{7F}\u{85}\u{FFFE}\u{FFFF}y\u{FFFD}", "Größe 日本 😀 \u{E000} \u{EE00} \u{F8FF}", "\r",
        ]
        let stream = ByteArrayOutput()
        let xml = XmlOutput(stream: stream)
        try xml.group("root", [("a", 1), ("b", "x\"y")]) {
            for text in texts {
                try xml.text("text", text, [("value", text)])
                try xml.group("group") { try xml.empty("empty", [("value", text)]) }
            }
            for i in 0..<5000 { try xml.text("number", i, [("i", i * i)]) }
        }
        try xml.finish()
        XCTAssertTrue(stream.data.text().hasPrefix("<?xml version=\"1.0\" encoding=\"utf-8\"?>\n<root a=\"1\" b=\"x&quot;y\">\n  <text value=\"plain\">plain</text>\n  <group>\n"))
        XCTAssertEqual(BuildData.hash(stream.data), "4ccd596bd02dc4213493a96a6cb2c3774f5abf6d5248ca08a1cb1a5f1876e11c")
    }
}
