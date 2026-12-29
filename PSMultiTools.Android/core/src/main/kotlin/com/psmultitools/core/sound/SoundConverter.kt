package com.psmultitools.core.sound

import com.psmultitools.core.io.FileNames
import com.psmultitools.core.io.Operation
import com.psmultitools.core.io.StorageFile
import com.psmultitools.core.io.StorageFolder
import com.psmultitools.core.text.Texts

/** Saves AT9 sounds as WAV files. The other direction needs a program of the console maker that does not exist for phones. */
object SoundConverter {
    /** Name of the WAV file when the user chooses none. */
    fun waveName(name: String): String = FileNames.stem(name) + ".wav"

    /** Writes the WAV file and adds its name and format to the log. */
    fun toWave(file: StorageFile, folder: StorageFolder, operation: Operation, format: WaveFormat = WaveFormat.Pcm16, name: String = waveName(file.name)): StorageFile {
        val result = Atrac9File.open(file).saveWave(folder, name, format, operation)
        operation.log(Texts.titled(result.name, SoundInfo.read(result).toString()))
        return result
    }
}
