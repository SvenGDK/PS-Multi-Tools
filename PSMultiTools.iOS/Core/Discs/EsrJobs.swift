import Foundation

/// Adds the ESR patch to PS2 DVD images and removes it, with suggested names, checks and the result in words.
enum EsrJobs {
    /// The state of an image for the page.
    static func label(_ state: EsrState) -> String {
        state.isPatched ? t("Patched for ESR") : state.isAreaFree ? t("Not patched") : t("Not patched. The sectors for the patch contain data.")
    }

    /// Suggested name for a changed copy.
    static func copyName(_ source: String, _ isAdding: Bool) -> String { FileNames.stem(source) + (isAdding ? " (ESR).iso" : " (original).iso") }

    /// Checks an image right before the work starts. Stops when it has the wanted state already.
    /// The result is a warning that the user has to confirm, or nil. The title for it is "The image has data where the patch goes".
    static func warning(_ file: StorageFile, _ isAdding: Bool) throws -> String? {
        let state = try EsrPatch.check(file)
        if state.isPatched == isAdding { throw UserException(isAdding ? t("This image is already patched.") : t("This image is not patched.")) }
        if state.isAreaFree { return nil }
        return t("The patch replaces data in the sectors 14, 15 and 128 to 139 of this image. It can be removed later, but this data stays lost. Keep a copy of the original.")
    }

    /// Changes the file itself.
    static func change(_ file: StorageFile, _ isAdding: Bool, _ operation: Operation) throws -> JobOutcome {
        try operation.begin(isAdding ? t("Adding the patch") : t("Removing the patch"))
        if isAdding { try EsrPatch.apply(file) } else { try EsrPatch.remove(file) }
        return outcome(file, isAdding)
    }

    /// Writes a changed copy and keeps the original.
    static func copy(_ file: StorageFile, _ isAdding: Bool, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> JobOutcome {
        if try folder.wouldReplace(name, [file]) { throw UserException(t("The copy needs a different name or folder than the original.")) }
        return outcome(try EsrPatch.copy(file, folder, name, isAdding, operation), isAdding)
    }

    private static func outcome(_ file: StorageFile, _ isAdding: Bool) -> JobOutcome {
        let message = isAdding ? t("{0} was patched. Burn it to a DVD and start it with ESR.", file.name) : t("The patch was removed from {0}.", file.name)
        return JobOutcome(message: message, files: [file])
    }
}
