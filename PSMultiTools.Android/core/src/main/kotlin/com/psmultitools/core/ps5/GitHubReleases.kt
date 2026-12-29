package com.psmultitools.core.ps5

import com.psmultitools.core.downloads.DownloadResolver
import com.psmultitools.core.downloads.FileDownload
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder

/** The release pages of projects on GitHub, for [PayloadStore] and [YouTubeToolbox]. */
class GitHubReleases(private val resolver: DownloadResolver = DownloadResolver()) : ReleaseSource {
    override fun find(repo: String, asset: String, operation: Operation): ReleaseFile? =
        resolver.latestRelease(repo, asset, operation)?.let { ReleaseFile(it.fileName ?: asset, it.url, it.version, it.sha256) }

    override fun load(file: ReleaseFile, folder: StorageFolder, name: String, operation: Operation): StorageFile =
        FileDownload().download(file.url, folder, name, operation, file.sha256)
}
