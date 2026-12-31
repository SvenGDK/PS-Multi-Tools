/// The release pages of projects on GitHub, for ``PayloadStore`` and ``YouTubeToolbox``.
final class GitHubReleases: ReleaseSource {
    private let resolver: DownloadResolver

    init(resolver: DownloadResolver = DownloadResolver()) { self.resolver = resolver }

    func find(_ repo: String, _ asset: String, _ operation: Operation) throws -> ReleaseFile? {
        try resolver.latestRelease(repo, asset, operation: operation).map { ReleaseFile(name: $0.fileName ?? asset, url: $0.url, version: $0.version, sha256: $0.sha256) }
    }

    func load(_ file: ReleaseFile, _ folder: StorageFolder, _ name: String, _ operation: Operation) throws -> StorageFile {
        try FileDownload().download(file.url, folder, name, operation, sha256: file.sha256)
    }
}
