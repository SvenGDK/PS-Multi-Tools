package com.psmultitools.app.pages

import android.content.res.AssetManager
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.psmultitools.app.storage.FileActions
import com.psmultitools.app.theme.*
import com.psmultitools.app.ui.AppCard
import com.psmultitools.app.ui.BottomSpace
import com.psmultitools.app.ui.Edge
import com.psmultitools.app.ui.Hint
import com.psmultitools.app.ui.IconAction
import com.psmultitools.app.ui.PageFrame
import com.psmultitools.app.ui.Text
import com.psmultitools.core.text.t
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal const val PROJECT = "https://github.com/SvenGDK/PS-Multi-Tools"

/**
 * A work with its license.
 * @property notice The lines that the license wants to see with every copy.
 * @property license Name of a text in the folder Licenses.
 */
internal class Credit(val name: String, val by: String, val license: String, val page: String, val notice: String)

internal val ownCredit = Credit("PS Multi Tools", "SvenGDK", "AGPL-3.0", PROJECT, "Copyright (C) 2011-2027 SvenGDK")

/** Libraries, programs and pictures of other developers in the app. */
internal val credits = listOf(
    Credit(".NET runtime", ".NET Foundation", "MIT", "https://github.com/dotnet/runtime", "Copyright (c) .NET Foundation and Contributors"),
    Credit("AndroidX, Jetpack Compose", "The Android Open Source Project", "Apache-2.0", "https://developer.android.com/jetpack/androidx", "Copyright (C) The Android Open Source Project"),
    Credit(
        "Apache Commons Codec, Compress, IO, Lang", "The Apache Software Foundation", "Apache-2.0", "https://commons.apache.org",
        "Apache Commons Codec, Copyright 2002-2025 The Apache Software Foundation\n" +
            "Apache Commons Compress, Copyright 2002-2025 The Apache Software Foundation\n" +
            "Apache Commons IO, Copyright 2002-2025 The Apache Software Foundation\n" +
            "Apache Commons Lang, Copyright 2001-2025 The Apache Software Foundation\n" +
            "This product includes software developed at The Apache Software Foundation (https://www.apache.org/).",
    ),
    Credit("DirectPackageInstaller", "marcussacana", "GPL-3.0", "https://github.com/marcussacana/DirectPackageInstaller", "Copyright (C) marcussacana"),
    Credit("jxrlib", "Microsoft", "BSD-2-Clause", "https://github.com/4creators/jxrlib", "Copyright (c) Microsoft Corp. All rights reserved."),
    Credit("Kotlin, kotlinx.coroutines, kotlinx.serialization", "JetBrains", "Apache-2.0", "https://github.com/JetBrains/kotlin", "Copyright 2010-2026 JetBrains s.r.o. and Kotlin Programming Language contributors"),
    Credit("LibAtrac9", "Alex Barney", "MIT", "https://github.com/Thealexbarney/LibAtrac9", "Copyright (c) 2018 Alex Barney"),
    Credit("LibOrbisPkg", "maxton, OpenOrbis", "LGPL-3.0", "https://github.com/OpenOrbis/LibOrbisPkg", "Copyright (C) maxton, OpenOrbis"),
    Credit("LibProsperoPkg", "SvenGDK", "GPL-3.0", "https://github.com/SvenGDK/LibProsperoPKG", "Copyright (C) SvenGDK"),
    Credit("Lucide icons", "Lucide contributors", "ISC", "https://lucide.dev", "Copyright (c) for portions of Lucide are held by Cole Bemis 2013-2022 as part of Feather (MIT). All other copyright (c) for Lucide are held by Lucide Contributors 2022."),
    Credit("LZRC decoder of libkirk and sign_np", "tpu, Hykem", "GPL-3.0", "https://github.com/swarzesherz/sign_np", "Copyright (C) 2013 tpu, 2015 Hykem"),
    Credit("ooz", "Powzix", "GPL-3.0", "https://github.com/powzix/ooz", "Copyright (C) 2016 Powzix"),
    Credit("pkg-sender", "Loopayeh", "MIT", "https://github.com/Loopayeh/pkg-sender", "Copyright (c) 2026 Loopayeh"),
    Credit("XZ for Java", "The Tukaani Project", "0BSD", "https://tukaani.org/xz/java.html", "Copyright (C) The XZ for Java authors and contributors"),
)

/** Notice and license text of the app or of a work in it. */
@Composable
fun LicensePage(name: String) {
    val credit = (credits + ownCredit).firstOrNull { it.name == name } ?: return
    val assets = LocalContext.current.assets
    val paragraphs by produceState(emptyList<String>(), credit) { value = withContext(Dispatchers.IO) { readLicense(assets, credit.license) } }
    PageFrame(credit.name, actions = { IconAction(AppIcons.ExternalLink, t("Project page")) { FileActions.browse(credit.page) } }) {
        LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(horizontal = Edge, vertical = 4.dp), verticalArrangement = Arrangement.spacedBy(12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            item {
                AppCard(Modifier.widthIn(max = 720.dp)) {
                    Text(credit.notice, style = MaterialTheme.typography.bodyLarge, color = palette.fg)
                    Hint(t("License") + ": " + credit.license)
                }
            }
            items(paragraphs) { Column(Modifier.widthIn(max = 720.dp).fillMaxWidth()) { Text(it, style = MaterialTheme.typography.bodyMedium, color = palette.fgDim) } }
            item { BottomSpace() }
        }
    }
}

/** The paragraphs of a license. The files have fixed line ends, which do not fit on small screens. */
private fun readLicense(assets: AssetManager, name: String): List<String> =
    assets.open("licenses/$name.txt").use { it.readBytes() }.toString(Charsets.UTF_8).split(Regex("\r?\n[ \t]*\r?\n"))
        .map { text -> text.lineSequence().map { it.trim() }.filter { it.isNotEmpty() }.joinToString(" ") }
        // The form of a notice, the real one stands above.
        .filterNot { it.isEmpty() || it.startsWith("Copyright") && "<year>" in it }
