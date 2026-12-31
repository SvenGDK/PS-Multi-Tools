import SwiftUI

private let project = "https://github.com/SvenGDK/PS-Multi-Tools"

/// Version, updates, links and licenses.
struct AboutPage: View {
    var body: some View {
        let updates = Updates.shared
        PageFrame(t("About")) {
            ScrollContent {
                AppCard(padding: 20) {
                    HStack(spacing: 20) {
                        Image("Logo").resizable().scaledToFit().frame(width: 76)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("PS Multi Tools").font(.title2.bold()).foregroundStyle(palette.fg)
                            Hint(t("Backup manager and toolbox for PlayStation consoles"))
                            Hint(t("Version {0}", AppHost.version) + ", \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
                        }
                    }
                    Hint(t("Copyright SvenGDK 2011-2027. Free software under the AGPL-3.0 license."))
                }
                CardSection(t("Updates")) {
                    if !updates.text.isEmpty { Hint(updates.text) }
                    if let notes = updates.found?.notes, !notes.isEmpty { Text(notes).font(.subheadline).foregroundStyle(palette.fgDim) }
                    FlowRow(spacing: 10) {
                        if let found = updates.found { PrimaryButton(t("Download"), icon: .download) { FileActions.browse(found.file) } }
                        SecondaryButton(t("Check for updates"), icon: .refreshCw, enabled: !updates.isChecking) { updates.check(isSilent: false) }
                        SecondaryButton(t("All versions"), icon: .externalLink) { FileActions.browse(UpdateCheck.releases) }
                    }
                }
                CardSection(t("Help")) {
                    Hint(t("When you report a problem, describe the steps that lead to it and attach the newest log file."))
                    FlowRow(spacing: 10) {
                        SecondaryButton(t("Project page"), icon: .externalLink) { FileActions.browse(project) }
                        SecondaryButton(t("Report a problem"), icon: .bug) { FileActions.browse(project + "/issues") }
                        SecondaryButton(t("Log files"), icon: .scrollText) { if let log = AppLog.newest { FileActions.share([log]) } }
                        SecondaryButton(t("License"), icon: .fileText) { AppHost.shared.navigator.open(.license(Credit.own.name)) }
                    }
                }
                ListCard {
                    Heading(t("Libraries by other developers")).padding(EdgeInsets(top: 16, leading: 16, bottom: 6, trailing: 16))
                    ForEach(Credit.all) { credit in
                        if credit.id != Credit.all[0].id { RowDivider() }
                        CardRow(credit.name, "\(credit.by), \(credit.license)", .codeXml) { AppHost.shared.navigator.open(.license(credit.name)) }
                    }
                }
            }
        }
    }
}

/// A work with its license.
struct Credit: Identifiable {
    let name: String
    let by: String
    /// Name of a text in the folder Licenses.
    let license: String
    let page: String
    /// The lines that the license wants to see with every copy.
    let notice: String

    var id: String { name }

    static let own = Credit(name: "PS Multi Tools", by: "SvenGDK", license: "AGPL-3.0", page: project, notice: "Copyright (C) 2011-2027 SvenGDK")

    /// Libraries, programs and pictures of other developers in the app.
    static let all = [
        Credit(name: ".NET runtime", by: ".NET Foundation", license: "MIT", page: "https://github.com/dotnet/runtime", notice: "Copyright (c) .NET Foundation and Contributors"),
        Credit(name: "DirectPackageInstaller", by: "marcussacana", license: "GPL-3.0", page: "https://github.com/marcussacana/DirectPackageInstaller", notice: "Copyright (C) marcussacana"),
        Credit(name: "jxrlib", by: "Microsoft", license: "BSD-2-Clause", page: "https://github.com/4creators/jxrlib", notice: "Copyright (c) Microsoft Corp. All rights reserved."),
        Credit(name: "LibAtrac9", by: "Alex Barney", license: "MIT", page: "https://github.com/Thealexbarney/LibAtrac9", notice: "Copyright (c) 2018 Alex Barney"),
        Credit(name: "LibOrbisPkg", by: "maxton, OpenOrbis", license: "LGPL-3.0", page: "https://github.com/OpenOrbis/LibOrbisPkg", notice: "Copyright (C) maxton, OpenOrbis"),
        Credit(name: "LibProsperoPkg", by: "SvenGDK", license: "GPL-3.0", page: "https://github.com/SvenGDK/LibProsperoPKG", notice: "Copyright (C) SvenGDK"),
        Credit(name: "Lucide icons", by: "Lucide contributors", license: "ISC", page: "https://lucide.dev", notice: "Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2022 as part of Feather (MIT). All other copyright (c) for Lucide are held by Lucide Contributors 2022."),
        Credit(name: "LZRC decoder of libkirk and sign_np", by: "tpu, Hykem", license: "GPL-3.0", page: "https://github.com/swarzesherz/sign_np", notice: "Copyright (C) 2013 tpu, 2015 Hykem"),
        Credit(name: "ooz", by: "Powzix", license: "GPL-3.0", page: "https://github.com/powzix/ooz", notice: "Copyright (C) 2016 Powzix"),
        Credit(name: "pkg-sender", by: "Loopayeh", license: "MIT", page: "https://github.com/Loopayeh/pkg-sender", notice: "Copyright (c) 2026 Loopayeh"),
    ]
}

/// Notice and license text of the app or of a work in it.
struct LicensePage: View {
    let name: String
    @State private var paragraphs: [String] = []

    var body: some View {
        if let credit = (Credit.all + [Credit.own]).first(where: { $0.name == name }) {
            PageFrame(credit.name) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 12) {
                        AppCard {
                            Text(credit.notice).font(.body).foregroundStyle(palette.fg)
                            Hint(t("License") + ": " + credit.license)
                        }
                        ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, text in Text(text).font(.subheadline).foregroundStyle(palette.fgDim) }
                    }
                    .padding(EdgeInsets(top: 6, leading: Metrics.edge, bottom: 20, trailing: Metrics.edge))
                    .frame(maxWidth: Metrics.column)
                    .frame(maxWidth: .infinity)
                }
                .environment(\.layoutDirection, .leftToRight)
            } actions: { BarAction(.externalLink, t("Project page")) { FileActions.browse(credit.page) } }
                .task { paragraphs = await inBackground { Self.read(credit.license) } }
        }
    }

    /// The paragraphs of a license. The files have fixed line ends, which do not fit on small screens.
    private nonisolated static func read(_ license: String) -> [String] {
        let text = (AppFiles.text("licenses/\(license).txt") ?? "").replacingOccurrences(of: "\r\n", with: "\n")
        return Pattern("\n[ \t]*\n").split(text).map { $0.components(separatedBy: "\n").map { $0.trim() }.filter { !$0.isEmpty }.joined(separator: " ") }
            // The form of a notice, the real one stands above.
            .filter { !$0.isEmpty && !($0.hasPrefix("Copyright") && $0.contains("<year>")) }
    }
}
