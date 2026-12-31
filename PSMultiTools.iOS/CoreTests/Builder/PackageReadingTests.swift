import XCTest
@testable import Core

/// Builds packages with real encryption and reads them with the parts of the app that check and extract packages of any program.
final class PackageReadingTests: XCTestCase {
    private static let contentId = "UP9000-PPSA00000_00-PROSPERO00000000"
    private static let passcode = "abcdefghijklmnopqrstuvwxyz-_0123"

    private final class Content: Ps5ImageContent {
        private let image: Ps5Image

        init(_ image: Ps5Image) { self.image = image }

        var paths: [String] { image.files.map(\.path) }

        func readStart(_ path: String, _ count: Int) throws -> [UInt8] { Array(try image.readFile(path, Operation()).prefix(count)) }

        func close() { image.close() }
    }

    override func setUp() { BuildData.useAppFiles() }

    func testAPackedApplicationCanBeCheckedAndExtracted() throws { try check("sizes", Ps5PackageOptions()) }

    func testAnApplicationThatIsNotPackedCanBeCheckedAndExtracted() throws { try check("sizes", Ps5PackageOptions(isPacked: false)) }

    func testMixedDataComesBackAsItWas() throws { try check("mixed", Ps5PackageOptions()) }

    func testAnAddOnCanBeCheckedAndExtracted() throws {
        try check("addon-key", Ps5PackageOptions(passcode: Self.passcode, isAddOn: true, entitlementKey: "00112233445566778899aabbccddeeff"))
    }

    /// Builds a sample, checks the package in all ways and compares all files.
    private func check(_ name: String, _ options: Ps5PackageOptions) throws {
        let source = try BuildData.folderOf(BuildData.sample(name))
        let files = try Ps5AppFiles.of(source, Operation())
        let target = BuildData.MemoryFolder()
        let file = try Ps5PackageBuilder.build(files, target, name + ".pkg", options, Operation()).file
        XCTAssertEqual(Array(target.entries.keys), [name + ".pkg"])

        try use(Ps5Package.open(file)) { pack in
            XCTAssertEqual(pack.contentId, Self.contentId)
            XCTAssertEqual(pack.param?.contentVersion, "01.002.003")
            XCTAssertTrue(pack.isFakeSigned)
            let report = try Ps5PackageCheck.run(pack, Self.contentId, true, Operation(), openImage: { Content(try Ps5Image.open(file, options.passcode, Operation())) })
            XCTAssertEqual(report.state, .right, report.lines.map { "\($0.state) \($0.name): \($0.text)" }.joined(separator: "\n"))
        }

        try use(Ps5Image.open(file, options.passcode, Operation())) { image in
            let samples = files.tree.files.filter { $0.path != Ps5AppFiles.param }
            let expected = samples.map(\.path) + (options.isAddOn ? [] : ["sce_sys/about/right.sprx", "sce_sys/keystone"])
            XCTAssertEqual(image.files.map(\.path), expected.sorted())
            let emptyFolders = files.tree.folders.filter { folder in !(expected + files.tree.folders).contains { $0.hasPrefix(folder + "/") } }
            XCTAssertEqual(image.emptyFolders, emptyFolders.sorted())
            for sample in samples {
                let content = try image.readFile(sample.path, Operation())
                if ProgramSigner.hasProgramName(sample.path) {
                    XCTAssertTrue(try Ps5Executables.canStart(BuildData.MemoryFile(sample.path, content)), sample.path)
                } else {
                    XCTAssertTrue(try source.file(sample.path).data == content, sample.path)
                }
            }
        }
    }

    func testNetworkFilesNeedThePasscodeOfThePackage() throws {
        let files = try Ps5AppFiles.of(try BuildData.folderOf(BuildData.sample("passcode")), Operation())
        let file = try Ps5PackageBuilder.build(files, BuildData.MemoryFolder(), "a.pkg", Ps5PackageOptions(passcode: Self.passcode), Operation()).file
        try use(Ps5Package.open(file)) { pack in
            let entry = try XCTUnwrap(pack.entries.first { $0.name == "nptitle.dat" })
            XCTAssertTrue(entry.isEncrypted)
            XCTAssertNil(try pack.decrypt(entry, Ps5PackageOptions.defaultPasscode))
            XCTAssertEqual(try pack.decrypt(entry, Self.passcode), try files.tree.find("sce_sys/nptitle.dat")?.read())
            XCTAssertNotNil(pack.entries.first { $0.name == "license.dat" })
            XCTAssertEqual(try pack.readFile("snd0.at9"), try files.tree.find("sce_sys/snd0.at9")?.read())
        }
    }
}
