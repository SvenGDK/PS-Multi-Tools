import XCTest
@testable import Core

/// Builds packages from the same files as the C# program and compares every byte, all notes and all messages.
final class PackageBuilderTests: XCTestCase {
    override func setUp() { BuildData.useAppFiles() }

    func testPackagesAreTheSameAsThoseOfTheDesktopProgram() throws {
        let expected = Dictionary(uniqueKeysWithValues: try BuildData.groups("packages-expected.txt").map { ($0.name, $0.lines) })
        var differences: [String] = []
        var count = 0
        for sample in try Samples.read(BuildData.lines("packages.txt")) {
            let source = try BuildData.folderOf(sample)
            for kind in ["packed", "stored"] where !sample.options.contains(kind == "packed" ? "stored" : "packed") {
                let name = sample.name + " " + kind
                differences += BuildData.compare(name, expected[name], try build(sample, source, kind))
                count += 1
            }
        }
        XCTAssertEqual(differences.joined(separator: "\n"), "")
        XCTAssertEqual(count, expected.count)
    }

    /// Several packages can follow each other on one thread. The system ends an app that keeps the memory of all of them.
    func testTheMemoryOfABuildIsFreeAfterwards() throws {
        let files = try Ps5AppFiles.of(try BuildData.folderOf(BuildData.sample("mixed")), Operation())
        func build() throws { _ = try Ps5PackageBuilder.build(files, BuildData.MemoryFolder(), "a.pkg", Ps5PackageOptions(), Operation(), encrypt: BuildData.encrypt) }
        try build()
        let before = Self.usedMemory
        for _ in 0..<6 { try build() }
        XCTAssertLessThan(Self.usedMemory - before, 100 << 20, "The builds have kept memory.")
    }

    /// What the system counts as the memory of this process.
    private static var usedMemory: Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint) : 0
    }

    private func build(_ sample: Samples.Case, _ source: BuildData.MemoryFolder, _ kind: String) throws -> [String] {
        var lines: [String] = []
        let log = Atomic<[String]>([])
        let target = BuildData.MemoryFolder("target")
        do {
            let files = try Ps5AppFiles.of(source, Operation())
            lines += files.replacedPrograms.map { "replaced " + $0 }
            if let problem = try files.findProblem(Operation()) { lines.append("problem " + problem) }
            var options = Ps5PackageOptions(isPacked: kind == "packed", isAddOn: sample.options.contains("addon"))
            for option in sample.options {
                if option.hasPrefix("passcode=") { options.passcode = option.substringAfter("=") }
                if option.hasPrefix("key=") { options.entitlementKey = option.substringAfter("=") }
            }
            let operation = Operation { line in log.run { $0.append(line) } }
            let result = try Ps5PackageBuilder.build(files, target, "\(sample.name)-\(kind).pkg", options, operation, encrypt: BuildData.encrypt)
            lines += result.notes.map { "note " + $0 }
            lines += log.value.map { "log " + $0 }
            lines.append("file \(result.file.size) \(BuildData.hash(try result.file.readAll()))")
        } catch let error as UserException {
            lines += log.value.map { "log " + $0 }
            lines.append("error " + error.message)
            XCTAssertEqual(target.entries.count, 0, "Files are left after an error.")
        }
        return lines
    }
}
