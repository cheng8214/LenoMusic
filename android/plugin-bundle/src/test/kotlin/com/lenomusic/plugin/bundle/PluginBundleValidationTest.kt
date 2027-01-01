package com.lenomusic.plugin.bundle

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.nio.ByteBuffer
import java.security.MessageDigest

class PluginBundleValidationTest {
    private val dex = ByteArray(512) { (it * 31 + 7).toByte() }.also {
        "dex\n".toByteArray().copyInto(it)
    }

    private fun header(dexBytes: ByteArray = dex) = PluginBundleHeader(
        id = "kuwo",
        name = "Test Plugin",
        version = "1.0.0",
        description = "test",
        apiVersion = 1,
        entryClass = "com.example.TestPlugin",
        dexSha256 = PluginBundleCodec.sha256Hex(dexBytes),
        dexSize = dexBytes.size,
        builtAt = "2027-01-01T00:00:00Z",
    )

    @Test
    fun sha256HexMatchesPublicReferenceVectorsAndIsLowercase() {
        assertEquals(
            "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
            PluginBundleCodec.sha256Hex(ByteArray(0)),
        )
        assertEquals(
            "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            PluginBundleCodec.sha256Hex("abc".toByteArray(Charsets.UTF_8)),
        )
        for (bytes in listOf(dex, ByteArray(1) { 0x80.toByte() }, ByteArray(32) { it.toByte() })) {
            val digest = PluginBundleCodec.sha256Hex(bytes)
            assertTrue("digest must be 64 lowercase hex characters: $digest", Regex("[0-9a-f]{64}").matches(digest))
        }
    }

    @Test
    fun validUnicodeAndIdClassBoundaryValuesRoundTrip() {
        val candidates = listOf(
            header().copy(
                id = "abc",
                name = "🎵 音乐插件",
                version = "1.0.0-beta+1",
                description = "line1\nline2 😀",
                entryClass = "_Entry",
            ),
            header().copy(id = "a" + "b".repeat(31), entryClass = "com.example.Plugin_2"),
            header().copy(entryClass = "Plugin"),
        )
        for (candidate in candidates) {
            val decoded = PluginBundleCodec.decode(PluginBundleCodec.encode(candidate, dex))
            assertEquals(candidate, decoded.header)
            assertArrayEquals(dex, decoded.dexBytes)
        }
    }

    @Test
    fun nonDexOrTooShortPayloadIsRejectedWithIllegalArgument() {
        val notDex = listOf(
            ByteArray(0),
            ByteArray(111).also { "dex\n".toByteArray().copyInto(it) },
            ByteArray(112),
            ByteArray(512) { 0x41 },
            dex.copyOf().also { it[0] = 'D'.code.toByte() },
            dex.copyOf().also { it[3] = '\r'.code.toByte() },
        )
        for (payload in notDex) {
            val error = expectFailure<IllegalArgumentException>("non-DEX payload size=${payload.size}") {
                PluginBundleCodec.encode(header(payload), payload)
            }
            assertTrue(error.message.orEmpty().contains("payload is not a DEX file"))
        }
    }

    @Test
    fun minimalDexShapeAtHeaderSizeBoundaryIsAccepted() {
        val minimal = dex.copyOf(112)
        val decoded = PluginBundleCodec.decode(PluginBundleCodec.encode(header(minimal), minimal))
        assertEquals(112, decoded.header.dexSize)
        assertArrayEquals(minimal, decoded.dexBytes)
    }

    @Test
    fun unsupportedHeaderFormatAndKeyIdAreRejected() {
        for (format in listOf(Int.MIN_VALUE, -1, 0, 2, Int.MAX_VALUE)) {
            val error = expectFailure<IllegalArgumentException>("format=$format") {
                PluginBundleCodec.encode(header().copy(format = format), dex)
            }
            assertTrue(error.message.orEmpty().contains("unsupported bundle header"))
        }
        for (keyId in listOf("", "android-v2", "ANDROID-V1", "android-v1 ", "unknown")) {
            val error = expectFailure<IllegalArgumentException>("keyId=$keyId") {
                PluginBundleCodec.encode(header().copy(keyId = keyId), dex)
            }
            assertTrue(error.message.orEmpty().contains("unsupported bundle header"))
        }
    }

    @Test
    fun invalidPluginIdsAreRejected() {
        for (id in listOf("ab", "qq", "a" + "b".repeat(31))) {
            val valid = header().copy(id = id)
            assertEquals(valid, PluginBundleCodec.decode(PluginBundleCodec.encode(valid, dex)).header)
        }
        val invalid = listOf(
            "", "a", "a".repeat(33), "Abc", "1abc", "_abc", "ab-c", "ab c",
            "abc\n", "abc.def", "插件id", "abc\u0000",
        )
        for (id in invalid) {
            expectHeaderRejected(header().copy(id = id), "invalid plugin id")
        }
    }

    @Test
    fun invalidEntryClassesAreRejected() {
        val invalid = listOf(
            "", "1Plugin", ".Plugin", "com..Plugin", "com.Plugin.", "com.Plugin..Inner",
            "com.Plugin-Name", "com/Plugin", "com Plugin", "com.Plugin;X", "com.1Plugin",
            "com.Plugin\n", "com.\$Plugin",
        )
        for (entryClass in invalid) {
            expectHeaderRejected(header().copy(entryClass = entryClass), "invalid entryClass")
        }
    }

    @Test
    fun missingOrControlContainingNameAndVersionAreRejected() {
        for (blank in listOf("", " ", "\t\r\n")) {
            expectHeaderRejected(header().copy(name = blank), "missing name/version")
            expectHeaderRejected(header().copy(version = blank), "missing name/version")
        }
        for (bad in listOf("Bad\u0000Value", "Bad\nValue", "Bad\u007fValue", "Bad\u0085Value")) {
            expectHeaderRejected(header().copy(name = bad), "invalid name/version")
            expectHeaderRejected(header().copy(version = bad), "invalid name/version")
        }
    }

    @Test
    fun unsupportedApiVersionsAreRejected() {
        for (api in listOf(Int.MIN_VALUE, -1, 0, 2, 99, Int.MAX_VALUE)) {
            expectHeaderRejected(header().copy(apiVersion = api), "unsupported plugin apiVersion $api")
        }
    }

    @Test
    fun malformedDexSha256StringsAreRejected() {
        val invalid = listOf(
            "", "0".repeat(63), "0".repeat(65), "A".repeat(64),
            "g" + "0".repeat(63), " " + "0".repeat(64), "0".repeat(63) + "\n",
        )
        for (sha in invalid) {
            expectHeaderRejected(header().copy(dexSha256 = sha), "invalid dexSha256")
        }
    }

    @Test
    fun nonPositiveDexSizesAreRejected() {
        for (size in listOf(Int.MIN_VALUE, -1, 0)) {
            expectHeaderRejected(header().copy(dexSize = size), "invalid dexSize")
        }
    }

    @Test
    fun dexSizeAndDigestMismatchesAreRejectedWithIllegalArgument() {
        for (size in listOf(dex.size - 1, dex.size + 1, Int.MAX_VALUE)) {
            val error = expectFailure<IllegalArgumentException>("dexSize=$size") {
                PluginBundleCodec.encode(header().copy(dexSize = size), dex)
            }
            assertEquals("dexSize mismatch", error.message)
        }
        for (sha in listOf("0".repeat(64), PluginBundleCodec.sha256Hex("abc".toByteArray()))) {
            val error = expectFailure<IllegalArgumentException>("sha=$sha") {
                PluginBundleCodec.encode(header().copy(dexSha256 = sha), dex)
            }
            assertEquals("dexSha256 mismatch", error.message)
        }
    }

    @Test
    fun invalidNonceLengthsAreRejectedWithIllegalArgument() {
        for (size in listOf(0, 1, 8, 11, 13, 16, 24, 32, 1024)) {
            val error = expectFailure<IllegalArgumentException>("nonce size=$size") {
                PluginBundleCodec.encode(header(), dex, ByteArray(size))
            }
            assertTrue(error.message.orEmpty().contains("nonce must be 12 bytes"))
        }
    }

    @Test
    fun repeatedEncodeWithDefaultNonceIsByteDeterministic() {
        val h = header()
        val first = PluginBundleCodec.encode(h, dex)
        val second = PluginBundleCodec.encode(h.copy(), dex.copyOf())
        assertArrayEquals(first, second)
        assertEquals(12, PluginBundleCodec.defaultNonce(dex).size)
        assertArrayEquals(PluginBundleCodec.defaultNonce(dex), PluginBundleCodec.defaultNonce(dex.copyOf()))
        val legacyDerivation = MessageDigest.getInstance("SHA-256")
            .digest("nonce".toByteArray(Charsets.UTF_8) + dex)
            .copyOfRange(0, 12)
        assertArrayEquals("streaming digest must preserve the legacy nonce bytes", legacyDerivation, PluginBundleCodec.defaultNonce(dex))
        val decoded = PluginBundleCodec.decode(first)
        assertEquals(h, decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)

        val other = dex.copyOf().also { it[it.lastIndex] = (it[it.lastIndex].toInt() xor 1).toByte() }
        assertFalse(
            "different DEX inputs should not share the same derived nonce",
            PluginBundleCodec.defaultNonce(dex).contentEquals(PluginBundleCodec.defaultNonce(other)),
        )
    }

    @Test
    fun explicitTwelveByteNonceIsDeterministicAndChangesCiphertext() {
        val h = header()
        val nonceA = ByteArray(12) { (0x20 + it).toByte() }
        val nonceB = ByteArray(12) { (0x70 + it).toByte() }
        val first = PluginBundleCodec.encode(h, dex, nonceA)
        val second = PluginBundleCodec.encode(h, dex, nonceA)
        val third = PluginBundleCodec.encode(h, dex, nonceB)
        assertArrayEquals(first, second)
        assertFalse(first.contentEquals(third))
        assertArrayEquals(dex, PluginBundleCodec.decode(first).dexBytes)
        assertArrayEquals(dex, PluginBundleCodec.decode(third).dexBytes)
        assertFalse(first.contentEquals(PluginBundleCodec.encode(h, dex)))
    }

    @Test
    fun codecDoesNotMutateCallerBuffers() {
        val h = header()
        val hBefore = h.copy()
        val nonce = ByteArray(12) { (0x40 + it).toByte() }
        val nonceBefore = nonce.copyOf()
        val encoded = PluginBundleCodec.encode(h, dex, nonce)
        assertEquals(hBefore, h)
        assertArrayEquals(nonceBefore, nonce)
        val encodedBefore = encoded.copyOf()
        val decoded = PluginBundleCodec.decode(encoded)
        assertArrayEquals(encodedBefore, encoded)
        assertEquals(hBefore, decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)
    }

    @Test
    fun oversizedHeaderMetadataAndJsonAreRejectedByEncode() {
        val metadataError = expectFailure<PluginBundleException>("raw metadata cap") {
            PluginBundleCodec.encode(header().copy(description = "x".repeat(PluginBundleCodec.MAX_HEADER_BYTES)), dex)
        }
        assertEquals("header metadata too large", metadataError.message)

        val expandingDescriptions = listOf(
            "\"".repeat(40_000), // JSON escaping doubles the byte count
            "音".repeat(22_000), // three UTF-8 bytes from one UTF-16 code unit
        )
        for (description in expandingDescriptions) {
            val error = expectFailure<PluginBundleException>("expanded JSON cap") {
                PluginBundleCodec.encode(header().copy(description = description), dex)
            }
            assertEquals("header JSON too large", error.message)
        }
    }

    @Test
    fun largeButWithinLimitHeaderStillRoundTrips() {
        val candidate = header().copy(description = "x".repeat(60_000))
        val decoded = PluginBundleCodec.decode(PluginBundleCodec.encode(candidate, dex))
        assertEquals(candidate, decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)
    }

    @Test
    fun unpairedSurrogatesAreRejectedWhileValidPairsAreAccepted() {
        for (bad in listOf("bad\uD800name", "bad\uDC00name", "\uD83D", "\uDFB5", "\uD800\uD800", "\uDC00\uD800")) {
            expectHeaderRejected(header().copy(name = bad), "header contains invalid Unicode")
            expectHeaderRejected(header().copy(version = bad), "header contains invalid Unicode")
            expectHeaderRejected(header().copy(description = bad), "header contains invalid Unicode")
        }
        val emoji = "🎵🚀\uD83D\uDE00"
        val candidate = header().copy(name = emoji, description = "prefix-" + emoji + "-suffix")
        val decoded = PluginBundleCodec.decode(PluginBundleCodec.encode(candidate, dex))
        assertEquals(emoji, decoded.header.name)
        assertEquals(candidate.description, decoded.header.description)
    }

    @Test
    fun encodeRejectsBundleLargerThanResourceCap() {
        val oversized = ByteArray(PluginBundleCodec.MAX_BUNDLE_BYTES + 1)
        "dex\n".toByteArray().copyInto(oversized)
        val candidate = header().copy(dexSize = oversized.size, dexSha256 = "0".repeat(64))
        val error = expectFailure<IllegalArgumentException>("oversized encoded bundle") {
            PluginBundleCodec.encode(candidate, oversized, ByteArray(12))
        }
        assertTrue(error.message.orEmpty().contains("bundle exceeds ${PluginBundleCodec.MAX_BUNDLE_BYTES} bytes"))
    }

    @Test
    fun encodedLayoutPreservesDocumentedBigEndianContainerFormat() {
        val h = header()
        val encoded = PluginBundleCodec.encode(h, dex)
        val buffer = ByteBuffer.wrap(encoded)
        val headerLen = buffer.getInt(12)
        assertEquals("LMAPLG01", String(encoded, 0, 8, Charsets.US_ASCII))
        assertEquals(PluginBundleCodec.FORMAT_VERSION, buffer.getShort(8).toInt() and 0xffff)
        assertEquals(1, buffer.getShort(10).toInt() and 0xffff)
        assertTrue(headerLen > 0 && headerLen <= PluginBundleCodec.MAX_HEADER_BYTES)
        val headerEnd = 16 + headerLen
        val nonceEnd = headerEnd + 12
        assertArrayEquals(PluginBundleCodec.defaultNonce(dex), encoded.copyOfRange(headerEnd, nonceEnd))
        assertEquals(dex.size + 16, encoded.size - nonceEnd)
        val parsed = PluginBundleCodec.decode(encoded)
        assertEquals(h, parsed.header)
        assertArrayEquals(dex, parsed.dexBytes)
    }

    private fun expectHeaderRejected(candidate: PluginBundleHeader, messagePart: String) {
        val error = expectFailure<PluginBundleException>("expected header rejection: $messagePart") {
            PluginBundleCodec.encode(candidate, dex)
        }
        assertTrue("message '${error.message}' should contain '$messagePart'", error.message.orEmpty().contains(messagePart))
    }

    private inline fun <reified T : Throwable> expectFailure(label: String, block: () -> Unit): T {
        try {
            block()
        } catch (e: Throwable) {
            if (e is T) return e
            throw AssertionError("$label: expected ${T::class.java.simpleName}, got ${e.javaClass.name}: ${e.message}", e)
        }
        throw AssertionError("$label: expected ${T::class.java.simpleName}, but the call succeeded")
    }
}
