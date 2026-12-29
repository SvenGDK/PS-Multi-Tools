// Part of LibAtrac9 by Alex Barney (MIT License, see LICENSE.txt), https://github.com/Thealexbarney/LibAtrac9
package com.psmultitools.core.sound.atrac9

/** Makes up the high frequencies of a frame from its lower ones, noise and a few values in the stream. */
internal object BandExtension {
    /** Number of extension bands for a number of units. */
    fun bandCount(units: Int): Int = group(units)[2]

    /** How many values the stream has for a mode. */
    fun valueCount(mode: Int, bands: Int): Int = valueBits[mode][bands].size

    fun valueBits(mode: Int, bands: Int, index: Int): Int = valueBits[mode][bands][index]

    fun apply(block: Block) {
        if (!block.hasExtension || !block.hasExtensionData) return
        for (channel in block.channels) apply(channel, block.unitCount)
    }

    private fun apply(channel: Channel, firstUnit: Int) {
        val spectrum = channel.spectrum
        val scales = channel.extensionScales
        val values = channel.extensionValues
        val (secondUnit, thirdUnit, bands) = group(firstUnit)
        val endUnit = maxOf(thirdUnit, 22)
        val first = Tables.unitStart[firstUnit]
        val second = Tables.unitStart[secondUnit]
        val third = Tables.unitStart[thirdUnit]
        val end = Tables.unitStart[endUnit]

        // Each group mirrors the frequencies below it.
        for (i in 0 until second - first) spectrum[first + i] = spectrum[first - i - 1]
        for (i in 0 until third - second) spectrum[second + i] = spectrum[second - i - 1]
        for (i in 0 until end - third) spectrum[third + i] = spectrum[third - i - 1]

        when (channel.extensionMode) {
            0 -> {
                val tables = noiseScales[bands - 3]
                val sources = noiseScaleValues[bands - 3]
                for (i in tables.indices) scales[i] = tables[i][values[sources[i]]]
                val last = endUnit - 1
                scales[last - firstUnit] = Tables.spectrumScale[channel.scaleFactors[firstUnit]]
                addNoise(channel, Tables.unitStart[last], Tables.unitSize[last])
                scaleUnits(spectrum, scales, firstUnit, endUnit)
            }
            1 -> {
                for (unit in firstUnit until endUnit) scales[unit - firstUnit] = Tables.spectrumScale[channel.scaleFactors[unit]]
                addNoise(channel, first, end - first)
                scaleUnits(spectrum, scales, firstUnit, endUnit)
            }
            2 -> {
                scale(spectrum, first, second, twoScales[values[0]])
                scale(spectrum, second, third, twoScales[values[1]])
            }
            3 -> {
                val rate = StrictMath.pow(2.0, slopeRates[values[1]])
                var scale = slopeStarts[values[0]]
                for (i in first until end) {
                    scale *= rate
                    spectrum[i] *= scale
                }
            }
            else -> {
                val scale = simpleScales[values[0]]
                scale(spectrum, first, second, 0.7079468 * scale)
                scale(spectrum, second, third, 0.5011902 * scale)
                scale(spectrum, third, end, 0.3548279 * scale)
            }
        }
    }

    private fun scale(spectrum: DoubleArray, start: Int, end: Int, scale: Double) {
        for (i in start until end) spectrum[i] *= scale
    }

    private fun scaleUnits(spectrum: DoubleArray, scales: DoubleArray, firstUnit: Int, endUnit: Int) {
        for (unit in firstUnit until endUnit) scale(spectrum, Tables.unitStart[unit], Tables.unitStart[unit + 1], scales[unit - firstUnit])
    }

    private fun addNoise(channel: Channel, start: Int, count: Int) {
        val factors = channel.scaleFactors
        val noise = channel.noise ?: NoiseGenerator((543 * (factors[8] + factors[12] + factors[15] + 1)) and 0xFFFF).also { channel.noise = it }
        for (i in start until start + count) channel.spectrum[i] = noise.next() / 65535.0 * 2.0 - 1.0
    }

    private fun group(units: Int): IntArray = groups.getOrNull(units - FIRST_UNITS) ?: throw Atrac9Exception("The number of units does not fit a band extension.")

    /** The groups start with 13 units. */
    private const val FIRST_UNITS = 13

    /** First unit of the second and of the third group, number of bands. */
    private val groups = arrayOf(
        intArrayOf(16, 21, 0), intArrayOf(18, 22, 1), intArrayOf(20, 22, 2), intArrayOf(21, 22, 3),
        intArrayOf(21, 22, 3), intArrayOf(23, 24, 4), intArrayOf(23, 24, 4), intArrayOf(24, 24, 5),
    )

    private val none = IntArray(0)

    /** Bits of each value, by mode and number of bands. */
    private val valueBits = arrayOf(
        arrayOf(none, none, none, intArrayOf(5, 4, 3, 3), intArrayOf(4, 4, 3, 4), intArrayOf(4, 5)),
        arrayOf(none, none, none, none, none, none),
        arrayOf(none, none, none, intArrayOf(6, 6), intArrayOf(6, 6), intArrayOf(6)),
        arrayOf(none, none, none, intArrayOf(4, 4), intArrayOf(4, 4), intArrayOf(4, 4)),
        arrayOf(intArrayOf(3), intArrayOf(3), intArrayOf(3), none, none, none),
    )

    /** The value that each table of [noiseScales] is used with. */
    private val noiseScaleValues = arrayOf(intArrayOf(0, 0, 1, 2, 3), intArrayOf(0, 0, 1, 2, 3), intArrayOf(0, 1, 1))

    /** Scales of the units in mode 0 for three, four and five bands. */
    private val noiseScales = arrayOf(
        arrayOf(
            doubleArrayOf(
                0.000000e+0, 1.988220e-1, 2.514343e-1, 2.960510e-1, 3.263550e-1, 3.771362e-1, 3.786926e-1, 4.540405e-1,
                4.877625e-1, 5.262451e-1, 5.447083e-1, 5.737000e-1, 6.212158e-1, 6.222839e-1, 6.560974e-1, 6.896667e-1,
                7.555542e-1, 7.677917e-1, 7.918091e-1, 7.971497e-1, 8.188171e-1, 8.446045e-1, 9.790649e-1, 9.822083e-1,
                9.846191e-1, 9.859314e-1, 9.863586e-1, 9.863892e-1, 9.873352e-1, 9.881287e-1, 9.898682e-1, 9.913330e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 9.982910e-1, 7.592773e-2, 7.179565e-1, 9.851379e-1, 5.340271e-1, 9.013672e-1, 6.349182e-1,
                7.226257e-1, 1.948547e-1, 7.628174e-1, 9.873657e-1, 8.112183e-1, 2.715454e-1, 9.734192e-1, 1.443787e-1,
                4.640198e-1, 3.249207e-1, 3.790894e-1, 8.276367e-2, 5.954590e-1, 2.864380e-1, 9.806824e-1, 7.929077e-1,
                6.292114e-1, 4.887085e-1, 2.905273e-1, 1.301880e-1, 3.140869e-1, 5.482483e-1, 4.210815e-1, 1.182861e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 3.155518e-2, 8.581543e-2, 1.364746e-1, 1.858826e-1, 2.368469e-1, 2.888184e-1, 3.432617e-1,
                4.012451e-1, 4.623108e-1, 5.271301e-1, 5.954895e-1, 6.681213e-1, 7.448425e-1, 8.245239e-1, 9.097290e-1,
            ),
            doubleArrayOf(0.000000e+0, 4.418945e-2, 1.303711e-1, 2.273560e-1, 3.395996e-1, 4.735718e-1, 6.267090e-1, 8.003845e-1),
            doubleArrayOf(0.000000e+0, 2.804565e-2, 9.683228e-2, 1.849976e-1, 3.005981e-1, 4.470520e-1, 6.168518e-1, 8.007813e-1),
        ),
        arrayOf(
            doubleArrayOf(
                0.000000e+0, 2.708740e-1, 3.479614e-1, 3.578186e-1, 5.083618e-1, 5.299072e-1, 5.819092e-1, 6.381836e-1,
                7.276917e-1, 7.595520e-1, 7.878723e-1, 9.707336e-1, 9.713135e-1, 9.736023e-1, 9.759827e-1, 9.832458e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 2.330627e-1, 5.891418e-1, 7.170410e-1, 2.036438e-1, 1.613464e-1, 6.668701e-1, 9.481201e-1,
                9.769897e-1, 5.111694e-1, 3.522644e-1, 8.209534e-1, 2.933960e-1, 9.757690e-1, 5.289917e-1, 4.372253e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 4.360962e-2, 1.056519e-1, 1.590576e-1, 2.078857e-1, 2.572937e-1, 3.082581e-1, 3.616028e-1,
                4.191589e-1, 4.792175e-1, 5.438538e-1, 6.125183e-1, 6.841125e-1, 7.589417e-1, 8.365173e-1, 9.148254e-1,
            ),
            doubleArrayOf(0.000000e+0, 4.074097e-2, 1.164551e-1, 2.077026e-1, 3.184509e-1, 4.532166e-1, 6.124268e-1, 7.932129e-1),
            doubleArrayOf(
                0.000000e+0, 8.880615e-3, 2.932739e-2, 5.593872e-2, 8.825684e-2, 1.259155e-1, 1.721497e-1, 2.270813e-1,
                2.901611e-1, 3.579712e-1, 4.334106e-1, 5.147095e-1, 6.023254e-1, 6.956177e-1, 7.952881e-1, 8.977356e-1,
            ),
        ),
        arrayOf(
            doubleArrayOf(
                0.000000e+0, 7.379150e-2, 1.806335e-1, 2.687073e-1, 3.407898e-1, 4.047546e-1, 4.621887e-1, 5.168762e-1,
                5.703125e-1, 6.237488e-1, 6.763611e-1, 7.288208e-1, 7.808533e-1, 8.337708e-1, 8.874512e-1, 9.418030e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 7.980347e-2, 1.615295e-1, 1.665649e-1, 1.822205e-1, 2.185669e-1, 2.292175e-1, 2.456665e-1,
                2.666321e-1, 3.306580e-1, 3.330688e-1, 3.765259e-1, 4.085083e-1, 4.400024e-1, 4.407654e-1, 4.817505e-1,
                4.924011e-1, 5.320740e-1, 5.893860e-1, 6.131287e-1, 6.212463e-1, 6.278076e-1, 6.308899e-1, 7.660828e-1,
                7.850647e-1, 7.910461e-1, 7.929382e-1, 8.038330e-1, 9.834900e-1, 9.846191e-1, 9.852295e-1, 9.862671e-1,
            ),
            doubleArrayOf(
                0.000000e+0, 6.084290e-1, 3.672791e-1, 3.151855e-1, 1.488953e-1, 2.571716e-1, 5.103455e-1, 3.311157e-1,
                5.426025e-2, 4.254456e-1, 7.998352e-1, 7.873230e-1, 5.418701e-1, 2.925110e-1, 8.468628e-2, 1.410522e-1,
                9.819641e-1, 9.609070e-1, 3.530884e-2, 9.729004e-2, 5.758362e-1, 9.941711e-1, 7.215576e-1, 7.183228e-1,
                2.028809e-1, 9.588623e-2, 2.032166e-1, 1.338806e-1, 5.003357e-1, 1.874390e-1, 9.804993e-1, 1.107788e-1,
            ),
        ),
    )

    /** Mode 2: one scale for each of the first two groups. */
    private val twoScales = doubleArrayOf(
        4.272461e-4, 1.312256e-3, 2.441406e-3, 3.692627e-3, 4.913330e-3, 6.134033e-3, 7.507324e-3, 8.972168e-3,
        1.049805e-2, 1.223755e-2, 1.406860e-2, 1.599121e-2, 1.800537e-2, 2.026367e-2, 2.264404e-2, 2.517700e-2,
        2.792358e-2, 3.073120e-2, 3.344727e-2, 3.631592e-2, 3.952026e-2, 4.275513e-2, 4.608154e-2, 4.968262e-2,
        5.355835e-2, 5.783081e-2, 6.195068e-2, 6.677246e-2, 7.196045e-2, 7.745361e-2, 8.319092e-2, 8.993530e-2,
        9.759521e-2, 1.056213e-1, 1.138916e-1, 1.236267e-1, 1.348267e-1, 1.470337e-1, 1.603394e-1, 1.755676e-1,
        1.905823e-1, 2.071228e-1, 2.245178e-1, 2.444153e-1, 2.658997e-1, 2.897644e-1, 3.146057e-1, 3.450012e-1,
        3.766174e-1, 4.122620e-1, 4.505615e-1, 4.893799e-1, 5.305481e-1, 5.731201e-1, 6.157837e-1, 6.580811e-1,
        6.985168e-1, 7.435303e-1, 7.865906e-1, 8.302612e-1, 8.718567e-1, 9.125671e-1, 9.575806e-1, 9.996643e-1,
    )

    /** Mode 3: a scale that changes from frequency to frequency by a power of two. */
    private val slopeStarts = doubleArrayOf(
        3.491211e-1, 5.371094e-1, 6.782227e-1, 7.910156e-1, 9.057617e-1, 1.024902e+0, 1.156250e+0, 1.290527e+0,
        1.458984e+0, 1.664551e+0, 1.929688e+0, 2.278320e+0, 2.831543e+0, 3.659180e+0, 5.257813e+0, 8.373047e+0,
    )
    private val slopeRates = doubleArrayOf(
        -2.913818e-1, -2.541504e-1, -1.664429e-1, -1.476440e-1, -1.342163e-1, -1.220703e-1, -1.117554e-1, -1.026611e-1,
        -9.436035e-2, -8.483887e-2, -7.476807e-2, -6.304932e-2, -4.492188e-2, -2.447510e-2, +1.831055e-4, +4.174805e-2,
    )

    /** Mode 4: one scale for everything. */
    private val simpleScales = doubleArrayOf(3.610229e-2, 1.260681e-1, 2.227478e-1, 3.338318e-1, 4.662170e-1, 6.221313e-1, 7.989197e-1, 9.939575e-1)
}
