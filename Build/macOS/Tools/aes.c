/*
 * aes.c of fwpkg for macOS, with the encryption library of the system.
 *
 * Copyright (C) 2026  SvenGDK
 *
 * This program is free software: you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program.  If not, see <http://www.gnu.org/licenses/>.
 */

#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <CommonCrypto/CommonCryptor.h>

#include "types.h"
#include "aes.h"

#define BLOCK 16

static void Run(CCOperation operation, CCMode mode, void *src, void *dst, u32 len, u8 *key, u32 keyLen, u8 *iv)
{
	CCCryptorRef cryptor;
	size_t       done = 0;

	if (CCCryptorCreateWithMode(operation, mode, kCCAlgorithmAES, ccNoPadding, iv, key, keyLen, NULL, 0, 0, kCCModeOptionCTR_BE, &cryptor) != kCCSuccess ||
	    CCCryptorUpdate(cryptor, src, len, dst, len, &done) != kCCSuccess || done != len) {
		fprintf(stderr, "ERROR: The data could not be encrypted or decrypted!\n");
		exit(1);
	}
	CCCryptorRelease(cryptor);
}

/* Like the functions of OpenSSL, all of these leave the start value for the data that follows in iv. */

void AES_CTR128_Encrypt(void *src, void *dst, u32 len, u8 *key, u8 *iv)
{
	u32 blocks = (len + BLOCK - 1) / BLOCK;
	s32 i;

	Run(kCCEncrypt, kCCModeCTR, src, dst, len, key, kCCKeySizeAES128, iv);
	for (i = BLOCK - 1; i >= 0 && blocks > 0; i--) {
		blocks += iv[i];
		iv[i]   = (u8)blocks;
		blocks >>= 8;
	}
}

void AES_CBC256_Encrypt(void *src, void *dst, u32 len, u8 *key, u8 *iv)
{
	Run(kCCEncrypt, kCCModeCBC, src, dst, len, key, kCCKeySizeAES256, iv);
	if (len >= BLOCK) memcpy(iv, (u8 *)dst + len - BLOCK, BLOCK);
}

void AES_CBC256_Decrypt(void *src, void *dst, u32 len, u8 *key, u8 *iv)
{
	u8 last[BLOCK];

	if (len >= BLOCK) memcpy(last, (u8 *)src + len - BLOCK, BLOCK);
	Run(kCCDecrypt, kCCModeCBC, src, dst, len, key, kCCKeySizeAES256, iv);
	if (len >= BLOCK) memcpy(iv, last, BLOCK);
}
