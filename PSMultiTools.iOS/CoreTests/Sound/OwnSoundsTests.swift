import XCTest
@testable import Core

/// Decodes sounds of games. Only runs when PSMT_SOUNDS has the paths of AT9 files, separated by line breaks.
/// For each one it prints the format, the number of samples and the hashes of the three kinds of WAV files, as the desktop version makes them.
final class OwnSoundsTests: XCTestCase {
    func testDecodesOwnSounds() throws {
        let paths = (ProcessInfo.processInfo.environment["PSMT_SOUNDS"] ?? "").lines().filter { !$0.isEmpty }
        try XCTSkipIf(paths.isEmpty, "PSMT_SOUNDS has no sounds.")
        let folder = try temporaryFolder()
        for path in paths {
            let file = DiskFile(path)
            do {
                let sound = try Atrac9File.open(file)
                let begin = clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID)
                var hashes: [String] = []
                for format in WaveFormat.allCases {
                    let wave = try sound.saveWave(folder, "sound.wav", format, Operation())
                    hashes.append(try use(wave.open()) { try FileChecksums.of($0, Operation()) }.sha256.prefix(32).uppercased())
                }
                let seconds = Double(clock_gettime_nsec_np(CLOCK_THREAD_CPUTIME_ID) - begin) / 1e9
                let factor = Int(Double(sound.info.duration) * 3 / 1000 / seconds)
                print("## \(file.name)|\(sound.info)|\(sound.info.samples)|\(hashes.joined(separator: "|"))|\(factor) times faster than playing")
            } catch let error as UserException {
                print("## \(file.name)|error: \(error.message)| \(error.cause.map { "\($0)" } ?? "")")
            }
        }
    }
}
