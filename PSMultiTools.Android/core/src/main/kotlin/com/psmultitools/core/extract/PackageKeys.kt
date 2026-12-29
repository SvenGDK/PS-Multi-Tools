// The keys of PS4 and PS5 packages.
//
// Ported from LibOrbisPkg, Copyright (c) 2018-2020 Maxton. License: LGPL-3.0
// Ported from LibProsperoPkg - A library for building and inspecting PS5 packages.
// Copyright (C) 2026 SvenGDK. License: GPL-3.0
package com.psmultitools.core.extract

import com.psmultitools.core.io.hmacSha256
import com.psmultitools.core.io.parseHex
import com.psmultitools.core.io.putI32be
import com.psmultitools.core.io.putI32le
import java.math.BigInteger
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.spec.IvParameterSpec
import javax.crypto.spec.SecretKeySpec

/** SHA-256 for PS4 packages, SHA3-256 for most keys of PS5 packages. */
internal typealias Hash = (ByteArray) -> ByteArray

/** Makes the keys of a package. All of them come from its content ID and its passcode. */
internal object PackageKeys {
    const val PASSCODE_LENGTH = 32
    const val CONTENT_ID_LENGTH = 36

    /** The number of the key for the image. */
    const val IMAGE = 1

    /** The number of the key for encrypted metadata. */
    const val METADATA = 3

    val SHA256: Hash = { MessageDigest.getInstance("SHA-256").digest(it) }
    val SHA3: Hash = { Sha3.of(it) }

    /** One of the keys of a package. */
    fun fromPasscode(contentId: String, passcode: String, index: Int, hash: Hash): ByteArray {
        val number = ByteArray(4).also { it.putI32be(0, index) }
        val id = contentId.toByteArray(Charsets.US_ASCII).copyOf(48)
        return hash(hash(number) + hash(id) + passcode.toByteArray(Charsets.US_ASCII))
    }

    /** The value that a package stores to check one of its keys. */
    fun checkValue(key: ByteArray, hash: Hash): ByteArray {
        val digest = hash(key)
        return ByteArray(key.size) { (digest[it].toInt() xor key[it].toInt()).toByte() }
    }

    /**
     * The keys for the sectors of an image: the one for the data and the one for the tweak.
     * @param key Key number 1 of the package.
     * @param seed The seed in the superblock of the image.
     * @param isNew True for images whose key is mixed with the seed once more.
     */
    fun ofImage(key: ByteArray, seed: ByteArray, isNew: Boolean): Pair<ByteArray, ByteArray> {
        val number = ByteArray(4).also { it.putI32le(0, 1) }
        val both = hmacSha256(if (isNew) hmacSha256(key, seed) else key, number + seed)
        return both.copyOfRange(16, 32) to both.copyOfRange(0, 16)
    }

    /** Decrypts an entry. Its key comes from its row in the table of the package and from a key of the package. The cipher takes whole blocks of 16 bytes. */
    fun cipherOf(row: ByteArray, key: ByteArray, hash: Hash): Cipher {
        val both = hash(row + key)
        return Cipher.getInstance("AES/CBC/NoPadding").apply { init(Cipher.DECRYPT_MODE, SecretKeySpec(both, 16, 16, "AES"), IvParameterSpec(both, 0, 16)) }
    }

    /** Decrypts data for the publishing tools with a published key. Returns null when the data was made for another key. */
    fun decryptRsa(data: ByteArray, key: RsaKey): ByteArray? {
        if (data.size != RsaKey.SIZE) return null
        val plain = key.decrypt(data)
        // Two bytes, some random bytes that are not zero, a zero, and then the message.
        if (plain[0].toInt() != 0 || plain[1].toInt() != 2) return null
        val end = (2 until plain.size).firstOrNull { plain[it].toInt() == 0 } ?: return null
        return if (end < 10) null else plain.copyOfRange(end + 1, plain.size)
    }
}

/** A private RSA key with 2048 bits. The numbers of the key are the ones of the usual short calculation with both primes. */
internal class RsaKey private constructor(prime1: String, prime2: String, exponent1: String, exponent2: String, coefficient: String) {
    private val p = number(prime1)
    private val q = number(prime2)
    private val dp = number(exponent1)
    private val dq = number(exponent2)
    private val inverse = number(coefficient)

    fun decrypt(data: ByteArray): ByteArray {
        val value = BigInteger(1, data)
        val first = value.modPow(dp, p)
        val second = value.modPow(dq, q)
        val result = second + q * (inverse * (first - second)).mod(p)
        val bytes = result.toByteArray()
        // The number has no zeros in front, or one more for the sign.
        val size = minOf(bytes.size, SIZE)
        return ByteArray(SIZE).also { System.arraycopy(bytes, bytes.size - size, it, SIZE - size, size) }
    }

    private fun number(hex: String) = BigInteger(1, parseHex(hex)!!)

    companion object {
        const val SIZE = 256

        /** Opens the image key of fake packages. */
        val FAKE by lazy {
            RsaKey(
                "FEF6BF1D69AB16250847556B86E43588722AB13DF8B644CAB3AB19D10424280A7455B8154509CC131CF2BA37A903908F0210FF257986CC18509A105F5B4C1C4E" +
                    "B0A7E359B12DA0C6B0202C213312B3AF723483CD522FAF0F205A1BC0E2A376340FD7FCC141C9F979401742213E9DFDC7C150DE445AC931896A7805BE65B4E82D",
                "C79E4758007D6282B0D22281D4A8971B790C3AB0D7C930E3C3538E57EFF09B9FB39052C6942236AAE64A5F721D70E87658C8B291CE9CC3E9097F2E4797CC9039" +
                    "153531DE1F0C8C0DC1C292BE97BF2F91A18C7D50A8212FD7A29A7EB5A72A9002D9F33DD1EBB8E05A799E7D8DCA186DBD9EA180286B2AFE51249B6F4D84778023",
                "6D48E0544025C84129524227EBD2C7AB6B9C270AB41F944EFA421DB7BCB9AEBC046F758F105F89ACAB9CD2FAE6A4138368D45638FEE52B78449C34E65AA0BE05" +
                    "70AD15C32D31AC975D88FCC1623DE2ED11DBB69EFC5A5A03F6CF08D45D90C92AB99BCFC81A65F35BE87FCFA5A64C5C2A120F92A5E3F0171E9A974586FDDB5425",
                "2A51CE02442850E830207C9C55BF6039BCD1F0E768F8085B611FA7BFD0E88BB5B1D5D916AC750C6DF2E0B59775D268161F007D8B17E8784841712B18968011DB" +
                    "68399CD6E0724286F01B160D3E12943D25A8A9309E545AD6366CD68C20628FA16B1F7C6DB2B1C12EAD36029C3ACA2F09D2459EEBF2BC6CAA3B3E90BC3867354D",
                "0B671C0D6C57D3E7056594315655FD2808FA058ACC5539619763A016273DEDC116402A12EA6FD9D85856A8568B0D385E1E803B5F40806F624F28A269F3D3F7FD" +
                    "B2C3524320929D978DA01507156EA40D56D3371AC49EDF0249B80A8462F5FAB93FA40976CCAAB99BA64FC16A64CED877AB4BF9A0AEDAF167877C985C7EB873F5",
            )
        }

        /** Opens key number 3 of a package. */
        val METADATA by lazy {
            RsaKey(
                "F967AD9912310C56A22E161C46B34D5B43BE42A2F686968042C3C73FC342F58749339F075D6E2C04FDE3E1B2AE0A0CF0C7A61CA16350C8099C5124526C5E5EBD" +
                    "1E2706BBBC9E94E135D46DB3CB3C68DD68B3FE6CCB8D8220762363B7E96810014EDCBA275D01C12D805E2BAF826BD884B6105286A7898EAE9AE289C6F7D587FB",
                "D7A10F9A8BF2C91195329A8CF0D94047F568A00DBDC1FC432F65F9C3610F257754ADD758AC8440608D3FF3658975B5C62C511A2F1F22E4431154BEC9B4C7B51B" +
                    "050BBC569ACD4AD973685E5CFB92B78B0DFFF507CAB4C89B963C079E3E6B2A11F28AB18AD72E1BA5532406ED50B89067B1E241C69201EE10F061BBFBB27D4A73",
                "52CC2DA09C9E75E728EE3DDEE345D14F941CCCC88729453B8D6EAB6E2AA7C71543A3048F905FEBF3384A77FA36B71576B6011A8E258782F155D8C6432AC0E598" +
                    "C932D1946FD901BA0681E06D88F2242A2501645CBFF2D999673EF672EEE4E2335CF80040E32A9AF43D2286443CFB0AA57C3FCCF5F116C4AC88B4DE6294926A13",
                "7C9DAD39E0D560149448197F8895D58B80AD858A4B773785D077BBBF89714A72CB726838EC02C67DC6440633511CC0FF958F0D75DC25BB0B7391A96D42D803B7" +
                    "68D41E7562A37035797800C8F5EF15B9FC4E475AC870705B5298C0C2584A7096CCB810E12F788B2BA17FF9ACDEF0BB2BE266E3229231215792C4B8F23E762037",
                "459755D422085EF35CB4057AFDAA4242AD9A8CA06CBB1D6854546E3E32E3537376F13E01EAD3CFEBEB233EC0BECEEC2C895FA8273A4CB7E674BC454C26C825FF" +
                    "34632537E14810C193A6AFEBBAE3A2F13DEF63D8F4FDD3EEE25DE933CCADBA755C85AFCEA93DD1A217F3F698B3508E5EF6EB028EA162A7D62CEC91FF1540D2E3",
            )
        }
    }
}
