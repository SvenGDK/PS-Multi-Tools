import XCTest
@testable import Core

final class FtpListTests: XCTestCase {
    private func time(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Int {
        Int(Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!.timeIntervalSince1970 * 1000)
    }

    func testReadsTheListsOfMlsd() throws {
        XCTAssertEqual(
            FtpList.parseMlsd("/data", "type=file;size=12;modify=20260101120000;UNIX.mode=0755;UNIX.owner=root; a b.txt"),
            FtpEntry(path: "/data/a b.txt", name: "a b.txt", isFolder: false, size: 12, modified: 1_767_268_800_000, mode: 755, owner: "root")
        )
        XCTAssertEqual(FtpList.parseMlsd("/", "Type=DIR;Modify=20260101120000.123;UNIX.uid=5;  x"), FtpEntry(path: "/ x", name: " x", isFolder: true, modified: 1_767_268_800_000, owner: "5"))
        XCTAssertEqual(FtpList.parseMlsd("/data/", "type=OS.unix=slink:/x;size=-5; l"), FtpEntry(path: "/data/l", name: "l", isFolder: false, isLink: true))
        // Wrong numbers do not get into sums.
        XCTAssertEqual(FtpList.parseMlsd("/", "type=file;size=18446744073709551615;modify=19700101000000;UNIX.mode=0; a"), FtpEntry(path: "/a", name: "a", isFolder: false))
        XCTAssertEqual(FtpList.parseMlsd("/", "type=file;size=9223372036854775807;modify=2026; a")?.size, 0)
        for line in ["type=cdir; .", "type=pdir; ..", "type=dir; .", "type=dir; ..", "type=file; ", "type=file;", "", "type=dir; /"] { XCTAssertNil(FtpList.parseMlsd("/data", line), line) }
    }

    func testReadsTheListsOfUnix() throws {
        let now = time(2026, 3, 10, 12)
        func read(_ line: String) -> FtpEntry? { FtpList.parseUnix("/data", line, now: now) }
        XCTAssertEqual(
            read("drwxr-xr-x   2 root     wheel          512 Jan 31 23:59 my folder"),
            FtpEntry(path: "/data/my folder", name: "my folder", isFolder: true, size: 512, modified: time(2026, 1, 31, 23, 59), mode: 755, owner: "root")
        )
        // Without a year the date is in the last twelve months.
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Dec 24 18:00 x")?.modified, time(2025, 12, 24, 18))
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Mar 11 11:00 x")?.modified, time(2026, 3, 11, 11), "The clock of a console can be a little ahead.")
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Feb 03  2019  x"), FtpEntry(path: "/data/ x", name: " x", isFolder: false, size: 5, modified: time(2019, 2, 3), mode: 644, owner: "a"))
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Feb  3 10:20:30 2021 x")?.modified, time(2021, 2, 3, 10, 20))
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Jan  1  1970 x")?.modified, 0)
        // Devices have two numbers in place of a size, and some servers leave out the number of links.
        XCTAssertEqual(read("crw-rw-rw- 1 root wheel 1, 3 Jan 01 2020 null")?.size, 3)
        XCTAssertEqual(read("-rwsr-Sr-t root wheel 7 Jan 01 2020 x"), FtpEntry(path: "/data/x", name: "x", isFolder: false, size: 7, modified: time(2020, 1, 1), mode: 745, owner: "root"))
        XCTAssertEqual(read("lrwxrwxrwx 1 root wheel 0 Jan 01 2020 link -> /system -> x"), FtpEntry(path: "/data/link", name: "link", isFolder: false, isLink: true, modified: time(2020, 1, 1), mode: 777, owner: "root"))
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Jan 01 2020 \u{3000}2024 \u{2028}日本")?.name, "\u{3000}2024 \u{2028}日本")
        for line in ["", "total 5", "drwxr-xr-x 1 a b 0 Jan 01 2020 .", "drwxr-xr-x 1 a b 0 Jan 01 2020 ..", "drwxr-xr-x 1 a b 0 Jan 01 2020 ", "drwxr-xr-x 1 a b 0 Jan 01 2020 /", "xrwxr-xr-x 1 a b 0 Jan 01 2020 x"] {
            XCTAssertNil(read(line), line)
        }
        XCTAssertEqual(read("-rw-r--r-- 1 a b 5 Foo 01 2020 x")?.modified, 0)
    }

    func testHandlesPathsOfConsoles() {
        XCTAssertEqual(["data//homebrew/", "", "/", "./a/./b", "/a /b", "/a/../b"].map(RemotePath.clean), ["/data/homebrew", "/", "/", "/a/b", "/a /b", "/a/../b"])
        XCTAssertEqual(RemotePath.combine("/", "a"), "/a")
        XCTAssertEqual(["/a/b", "/a", "/", "a/b/"].map(RemotePath.folderOf), ["/a", "/", "/", "/a"])
        XCTAssertEqual(["/a/b ", "/a/", "/"].map(RemotePath.nameOf), ["b ", "a", ""])
        XCTAssertEqual(RemotePath.relative("/data", "/data/a/b"), "a/b")
        XCTAssertEqual(RemotePath.relative("/", "/a"), "a")
        // An accent at the beginning of a name does not swallow the slash in front of it.
        XCTAssertEqual(RemotePath.nameOf("/a/\u{301}b"), "\u{301}b")
    }
}
