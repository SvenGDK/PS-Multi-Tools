import SwiftUI

/// A chosen game with its picture.
struct GameRow: View {
    let game: Ps3GameSummary
    /// The symbol for a game without a picture.
    let fallback: AppIcon
    /// Name and folder of the chosen file.
    let place: String
    let enabled: Bool
    let onClear: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                // The pictures of PS3 games have 320 x 176 dots.
                DecodedPicture(game.cover, size: 320) { picture in
                    ZStack {
                        if let picture {
                            Image(decorative: picture, scale: 1).resizable().interpolation(.high).scaledToFit()
                        } else {
                            IconView(fallback, size: 26).foregroundStyle(palette.fgDim)
                        }
                    }
                    .frame(width: 96, height: 53)
                    .background(palette.bgSunken)
                    .clipShape(.rect(cornerRadius: 8))
                }
                Text(Texts.inOrder(game.title)).font(.headline).foregroundStyle(palette.fg).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
                IconAction(.x, t("Remove"), enabled: enabled, action: onClear)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(Texts.inOrder(game.description)).font(.subheadline).foregroundStyle(palette.fg).fixedSize(horizontal: false, vertical: true)
                Hint(place, maxLines: 2)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The key of a disc. It belongs to one image.
@MainActor @Observable
final class DiscKeyState {
    private(set) var text = ""
    /// Where the key comes from, or what to do without one.
    var note = ""
    private(set) var error: String?
    /// True when the key opens the image. Nil when the app does not know it.
    private(set) var isRight: Bool?
    /// Changes when the user has to do something at the field. The page scrolls to it.
    private(set) var calls = 0
    /// Folder with many key files, which have the names of the images. The app remembers it.
    let folder = FolderState("ps3.key-folder")

    var isMissing: Bool { DiscKeys.parse(text) == nil }

    func set(_ text: String, note: String = "") {
        self.text = text
        self.note = note
        error = nil
        isRight = nil
    }

    /// Takes over the result of a test.
    func check(_ isRight: Bool?) {
        self.isRight = isRight
        if isRight == false { error = t("The key does not belong to this image. The game files are still not readable after decrypting them.") }
    }

    /// - Parameter isCall: True when the user has to correct the key before the work can start.
    func refuse(_ problem: Error, isCall: Bool = false) {
        error = describe(problem)
        if isCall { calls += 1 }
    }
}

/// The field for the key of a disc, with the other ways to get one.
struct KeyInput: View {
    let state: DiscKeyState
    let enabled: Bool
    let onText: (String) -> Void
    let onChooseFile: () -> Void
    let onFolder: () -> Void

    var body: some View {
        TextInput(t("Key"), text: Binding { state.text } set: { onText($0) }, help: state.note, error: state.error, enabled: enabled, isCode: true, lines: 2) {
            if state.isRight == true { IconView(.circleCheck).foregroundStyle(palette.ok).accessibilityElement(children: .ignore).accessibilityLabel(t("Matches")) }
        }
        .comesIntoView(on: state.calls)
        SecondaryButton(t("Choose file"), icon: .keyRound, enabled: enabled, action: onChooseFile)
        FolderInput(t("Keys (.dkey files)"), state.folder, enabled: enabled, canClear: true) { _ in onFolder() }
        if state.isMissing { DataFileRow(kind: .redump) }
    }
}
