import XCTest
@testable import Core

final class WebAddressTests: XCTestCase {
    func testEncodesWhatARequestMustNotHave() {
        let addresses = [
            "https://example.invalid/a%20b/[CEX].rar": "https://example.invalid/a%20b/%5BCEX%5D.rar",
            " HTTP://Example.invalid:8080/K\u{E4}se \u{1F600}.zip#top ": "http://Example.invalid:8080/K%C3%A4se%20%F0%9F%98%80.zip",
            "https://example.invalid?a=[1]&b=100%&c=%zz%4": "https://example.invalid?a=%5B1%5D&b=100%25&c=%25zz%254",
            "https://b\u{FC}cher.invalid/{a|b}\"<>^`\\": "https://xn--bcher-kva.invalid/%7Ba%7Cb%7D%22%3C%3E%5E%60%5C",
            "https://user@example.invalid/(a)!'*,;:@&=+$~": "https://user@example.invalid/(a)!'*,;:@&=+$~",
            "http://[::1]:80/a": "http://[::1]:80/a",
        ]
        for (text, clean) in addresses { XCTAssertEqual(WebAddress.clean(text), clean) }
        for text in ["", "example.invalid", "ftp://example.invalid/", "http://", "http:///a", "https:/a", "://a", "mirror:/a", "http://a b/", "http://[1/", "http://a:99999/", "http://a:x/", "http://a..b\u{FC}/", "http://.b\u{FC}/"] {
            XCTAssertNil(WebAddress.clean(text), text)
        }
    }

    func testReadsServerAndFileName() {
        XCTAssertEqual(WebAddress.hostOf("https://Example.INVALID:81/a"), "example.invalid")
        XCTAssertEqual(WebAddress.hostOf("https://me:x@example.invalid/a@b"), "example.invalid")
        XCTAssertNil(WebAddress.hostOf("sony:ps3"))
        let names = [
            "https://example.invalid/a/b%20c.zip?d=/e": "b c.zip", "https://example.invalid/a/": "a", "https://example.invalid": "", "https://example.invalid/": "", "no address": "",
            "https://example.invalid/%E3%82%B2%E3%83%BC%zz+%F0%9F%98%80": "\u{30B2}\u{30FC}%zz+\u{1F600}",
        ]
        for (address, name) in names { XCTAssertEqual(WebAddress.fileNameOf(address), name, address) }
    }

    func testWritesNamesOfServersWithForeignLetters() {
        // Examples of RFC 3492 and names that exist.
        let names = [
            "m\u{FC}nchen.example": "xn--mnchen-3ya.example", "\u{4ED6}\u{4EEC}\u{4E3A}\u{4EC0}\u{4E48}\u{4E0D}\u{8BF4}\u{4E2D}\u{6587}": "xn--ihqwcrb4cv8a8dqg056pqjye",
            "\u{43F}\u{440}\u{438}\u{43C}\u{435}\u{440}.\u{440}\u{444}": "xn--e1afmkfd.xn--p1ai", "B\u{DC}CHER.example": "xn--bcher-kva.example",
            "\u{30C6}\u{30B9}\u{30C8}\u{3002}example": "xn--zckzah.example",
        ]
        for (name, ascii) in names { XCTAssertEqual(WebAddress.hostOf("https://\(name)/"), ascii) }
        XCTAssertNil(WebAddress.clean("https://\(String(repeating: "\u{FC}", count: 80)).example/"))
    }
}
