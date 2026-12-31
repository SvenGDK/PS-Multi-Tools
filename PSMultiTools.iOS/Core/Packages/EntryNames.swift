// The names come from LibOrbisPkg, a library for reading and writing PS4 packages, and from LibProsperoPkg, a library for building and inspecting PS5 packages.
// LibOrbisPkg: Copyright (C) maxton and contributors. License: GNU Lesser General Public License, version 3
// LibProsperoPkg: Copyright (C) 2026 SvenGDK. License: GNU General Public License, version 3
import Foundation

/// Names of the files in the container of PS4 and PS5 packages. Most packages have a table with the names, the others only have the number of a file.
enum EntryNames {
    static let digests = 0x0001
    static let entryKeys = 0x0010
    static let imageKey = 0x0020
    static let names = 0x0200
    static let licenseDat = 0x0400
    static let imageDigests = 0x040A
    static let paramSfo = 0x1000
    static let paramJson = 0x2000

    private static let shared: [Int: String] = [
        digests: ".digests", entryKeys: ".entry_keys", imageKey: ".image_key", 0x0080: ".general_digests", 0x0100: ".metas", names: ".entry_names",
        licenseDat: "license.dat", 0x0401: "license.info", 0x0402: "nptitle.dat", 0x0403: "npbind.dat", 0x0404: "selfinfo.dat", 0x0406: "imageinfo.dat",
        0x0407: "target-deltainfo.dat", 0x0408: "origin-deltainfo.dat", 0x0409: "psreserved.dat",
        paramSfo: "param.sfo", 0x1001: "playgo-chunk.dat", 0x1002: "playgo-chunk.sha", 0x1003: "playgo-manifest.xml",
        0x1004: "pronunciation.xml", 0x1005: "pronunciation.sig",
        0x1006: "pic1.png", 0x1007: "pubtoolinfo.dat", 0x1008: "app/playgo-chunk.dat", 0x1009: "app/playgo-chunk.sha", 0x100A: "app/playgo-manifest.xml",
        0x100B: "shareparam.json", 0x100C: "shareoverlayimage.png", 0x100D: "save_data.png", 0x100E: "shareprivacyguardimage.png",
        0x1200: "icon0.png", 0x1220: "pic0.png", 0x1240: "snd0.at9", 0x1260: "changeinfo/changeinfo.xml", 0x1280: "icon0.dds", 0x12A0: "pic0.dds", 0x12C0: "pic1.dds",
    ]

    private static let onlyPs5: [Int: String] = [
        imageDigests: "imagedigs.dat", paramJson: "param.json", 0x2010: "playgo-hash-table.dat", 0x2011: "playgo-ficm.dat",
        0x2020: "uds/npbind.dat", 0x2021: "trophy2/npbind.dat", 0x2040: "pic2.png", 0x2060: "pic2.dds",
    ]

    /// Name of a file of a PS4 package, or nil for an unknown number.
    static func ofPs4(_ id: Int) -> String? { shared[id] ?? numbered(id) }

    /// Name of a file of a PS5 package, or nil for an unknown number.
    static func ofPs5(_ id: Int) -> String? {
        if let name = onlyPs5[id] ?? shared[id] { return name }
        switch id {
        case 0x2041...0x205F: return "pic2_\(two(id - 0x2041)).png"
        case 0x2061...0x207F: return "pic2_\(two(id - 0x2061)).dds"
        case 0x1480...0x149F: return "trophy2/trophy\(two(id - 0x1480)).ucp"
        case 0x14A0...0x14BF: return "uds/uds\(two(id - 0x14A0)).ucp"
        default: return numbered(id)
        }
    }

    /// Files that exist for several languages, trophy sets or keyboard layouts have numbers one after the other.
    private static func numbered(_ id: Int) -> String? {
        switch id {
        case 0x1201...0x121F: "icon0_\(two(id - 0x1201)).png"
        case 0x1241...0x125F: "pic1_\(two(id - 0x1241)).png"
        case 0x1261...0x127F: "changeinfo/changeinfo_\(two(id - 0x1261)).xml"
        case 0x1281...0x129F: "icon0_\(two(id - 0x1281)).dds"
        case 0x12C1...0x12DF: "pic1_\(two(id - 0x12C1)).dds"
        case 0x1400...0x1463: "trophy/trophy\(two(id - 0x1400)).trp"
        case 0x1600...0x1609: "keymap_rp/0\(two(id - 0x1600 + 1)).png"
        case 0x1610...0x17F9: id & 15 < 10 ? "keymap_rp/\(two((id - 0x1610) >> 4))/0\(two(id & 15 + 1)).png" : nil
        default: nil
        }
    }

    private static func two(_ number: Int) -> String { String(number).padStart(2, "0") }
}
