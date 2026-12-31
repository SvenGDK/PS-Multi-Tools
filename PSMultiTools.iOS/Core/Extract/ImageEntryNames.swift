// Based on LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Based on LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
import Foundation

/// The names of the metadata files that packages store with a number only.
enum ImageEntryNames {
    private static let ps4: [Int: String] = {
        var names: [Int: String] = [:]
        addShared(&names)
        return names
    }()

    private static let ps5: [Int: String] = {
        var names = ps4
        addPs5(&names)
        return names
    }()

    private static let languages = 31

    /// Nil when the number is not known.
    static func ofPs4(_ id: Int) -> String? { ps4[id] }

    /// Nil when the number is not known.
    static func ofPs5(_ id: Int) -> String? { ps5[id] }

    private static func addShared(_ names: inout [Int: String]) {
        names[0x1] = ".digests"
        names[0x10] = ".entry_keys"
        names[0x20] = ".image_key"
        names[0x80] = ".general_digests"
        names[0x100] = ".metas"
        names[0x200] = ".entry_names"
        addRow(&names, 0x400, [
            "license.dat", "license.info", "nptitle.dat", "npbind.dat", "selfinfo.dat", nil, "imageinfo.dat", "target-deltainfo.dat", "origin-deltainfo.dat",
            "psreserved.dat",
        ])
        addRow(&names, 0x1000, [
            "param.sfo", "playgo-chunk.dat", "playgo-chunk.sha", "playgo-manifest.xml", "pronunciation.xml", "pronunciation.sig", "pic1.png", "pubtoolinfo.dat",
            "app/playgo-chunk.dat", "app/playgo-chunk.sha", "app/playgo-manifest.xml", "shareparam.json", "shareoverlayimage.png", "save_data.png",
            "shareprivacyguardimage.png",
        ])
        addLanguages(&names, 0x1200, "icon0", ".png")
        names[0x1220] = "pic0.png"
        names[0x1240] = "snd0.at9"
        for i in 0..<languages { names[0x1241 + i] = "pic1_\(two(i)).png" }
        addLanguages(&names, 0x1260, "changeinfo/changeinfo", ".xml")
        addLanguages(&names, 0x1280, "icon0", ".dds")
        names[0x12A0] = "pic0.dds"
        addLanguages(&names, 0x12C0, "pic1", ".dds")
        for i in 0..<100 { names[0x1400 + i] = "trophy/trophy\(two(i)).trp" }
        for i in 0..<10 { names[0x1600 + i] = "keymap_rp/0\(two(i + 1)).png" }
        for language in 0..<languages { for i in 0..<10 { names[0x1610 + language * 16 + i] = "keymap_rp/\(two(language))/0\(two(i + 1)).png" } }
    }

    private static func addPs5(_ names: inout [Int: String]) {
        names[0x40A] = "imagedigs.dat"
        for i in 0..<32 {
            names[0x1480 + i] = "trophy2/trophy\(two(i)).ucp"
            names[0x14A0 + i] = "uds/uds\(two(i)).ucp"
        }
        names[0x2000] = "param.json"
        addRow(&names, 0x2010, ["playgo-hash-table.dat", "playgo-ficm.dat"])
        addRow(&names, 0x2020, ["uds/npbind.dat", "trophy2/npbind.dat"])
        addLanguages(&names, 0x2040, "pic2", ".png")
        addLanguages(&names, 0x2060, "pic2", ".dds")
    }

    private static func addRow(_ names: inout [Int: String], _ first: Int, _ row: [String?]) {
        for (i, name) in row.enumerated() { if let name { names[first + i] = name } }
    }

    /// A file for all languages, and behind it one for each language.
    private static func addLanguages(_ names: inout [Int: String], _ first: Int, _ name: String, _ ending: String) {
        names[first] = name + ending
        for i in 0..<languages { names[first + 1 + i] = "\(name)_\(two(i))\(ending)" }
    }

    private static func two(_ number: Int) -> String { String(number).padStart(2, "0") }
}
