package com.lenomusic.plugin.bundle

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test
import java.nio.ByteBuffer
import java.util.Random

class PluginBundleAdversarialTest {
    private val dex = ByteArray(512) { (it * 31 + 7).toByte() }.also {
        "dex\n".toByteArray().copyInto(it)
    }

    private fun header() = PluginBundleHeader(
        id = "kuwo",
        name = "Test Plugin",
        version = "1.0.0",
        description = "test",
        apiVersion = 1,
        entryClass = "com.example.TestPlugin",
        dexSha256 = PluginBundleCodec.sha256Hex(dex),
        dexSize = dex.size,
        builtAt = "2027-01-01T00:00:00Z",
    )

    private val rawHeaderJson: String
        get() = """{"format":1,"keyId":"android-v1","id":"kuwo","name":"Raw Plugin","version":"1.0.0","description":"raw","apiVersion":1,"entryClass":"com.example.RawPlugin","dexSha256":"${"0".repeat(64)}","dexSize":112,"builtAt":"2027-01-01T00:00:00Z"}"""

    @Test
    fun everyProperPrefixIsRejectedAsPluginBundleException() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (length in 0 until encoded.size) {
            expectBundleError(encoded.copyOf(length))
        }
        val decoded = PluginBundleCodec.decode(encoded)
        assertEquals(header(), decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)
    }

    @Test
    fun appendedGarbageIsRejectedAsAuthenticationFailure() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (extra in intArrayOf(1, 2, 15, 16, 17, 31, 32, 64, 4096)) {
            val garbage = ByteArray(extra) { (it * 37 + 11).toByte() }
            val error = expectBundleError(encoded + garbage)
            assertEquals("extra=$extra should be part of authenticated ciphertext", "authentication failed", error.message)
        }
    }

    @Test
    fun everyNonceCiphertextAndTagByteIsAuthenticated() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        val headerLen = ByteBuffer.wrap(encoded).getInt(12)
        val aadEnd = 16 + headerLen
        val nonceEnd = aadEnd + 12
        assertEquals(aadEnd + 12 + dex.size + 16, encoded.size)
        for (offset in aadEnd until encoded.size) {
            val tampered = encoded.copyOf()
            tampered[offset] = (tampered[offset].toInt() xor 1).toByte()
            val region = when {
                offset < nonceEnd -> "nonce"
                offset < encoded.size - 16 -> "ciphertext"
                else -> "tag"
            }
            val error = expectBundleError(tampered)
            assertEquals("$region byte at $offset must fail GCM", "authentication failed", error.message)
        }
        val decoded = PluginBundleCodec.decode(encoded)
        assertArrayEquals(dex, decoded.dexBytes)
    }

    @Test
    fun everyAadByteIsAuthenticated() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        val headerLen = ByteBuffer.wrap(encoded).getInt(12)
        val aadEnd = 16 + headerLen
        for (offset in 0 until aadEnd) {
            val tampered = encoded.copyOf()
            tampered[offset] = (tampered[offset].toInt() xor 1).toByte()
            expectBundleError(tampered)
        }
        val decoded = PluginBundleCodec.decode(encoded)
        assertEquals(header(), decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)
    }

    @Test
    fun semanticallyValidHeaderFieldChangesStillFailAuthentication() {
        val h = header().copy(
            id = "kuwo",
            name = "Audit Plugin",
            version = "1.0.0",
            description = "description-marker",
            entryClass = "com.example.AuditPlugin",
            builtAt = "2027-01-01T00:00:00Z",
        )
        val encoded = PluginBundleCodec.encode(h, dex)
        val headerLen = ByteBuffer.wrap(encoded).getInt(12)
        val jsonText = String(encoded, 16, headerLen, Charsets.UTF_8)
        val originalSha = h.dexSha256
        val changedLast = if (originalSha.last() == '0') '1' else '0'
        val replacements = listOf(
            "\"Audit Plugin\"" to "\"Audit Plugen\"",
            "\"1.0.0\"" to "\"1.0.1\"",
            "\"description-marker\"" to "\"description-marked\"",
            "\"com.example.AuditPlugin\"" to "\"com.example.AuditPluhin\"",
            "\"$originalSha\"" to "\"${originalSha.dropLast(1)}$changedLast\"",
            "\"dexSize\":512" to "\"dexSize\":513",
            "\"2027-01-01T00:00:00Z\"" to "\"2028-01-01T00:00:00Z\"",
            "\"id\":\"kuwo\"" to "\"id\":\"kuwp\"",
        )
        for ((old, new) in replacements) {
            val modifiedText = jsonText.replace(old, new)
            assertNotEquals("replacement needle not found: $old", jsonText, modifiedText)
            assertEquals("replacement must preserve header byte length for $old", jsonText.length, modifiedText.length)
            val modifiedBytes = modifiedText.toByteArray(Charsets.UTF_8)
            assertEquals(headerLen, modifiedBytes.size)
            val tampered = encoded.copyOf()
            modifiedBytes.copyInto(tampered, 16)
            val error = expectBundleError(tampered)
            assertEquals("$old tamper must pass metadata policy and then fail AAD/GCM", "authentication failed", error.message)
        }
    }

    @Test
    fun wrongMagicIsRejectedAtEveryMagicByte() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (offset in 0 until 8) {
            val tampered = encoded.copyOf()
            tampered[offset] = (tampered[offset].toInt() xor 1).toByte()
            val error = expectBundleError(tampered)
            assertEquals("magic byte $offset", "not an LMAPLG01 plugin bundle", error.message)
        }
    }

    @Test
    fun unsupportedContainerFormatsAreRejected() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (value in intArrayOf(0, 2, 3, 0x7fff, 0x8000, 0xffff)) {
            val error = expectBundleError(patchedShort(encoded, 8, value))
            assertEquals("unsupported bundle format $value", error.message)
        }
    }

    @Test
    fun unsupportedKeySlotsAreRejected() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (value in intArrayOf(0, 2, 0x7fff, 0x8000, 0xffff)) {
            val error = expectBundleError(patchedShort(encoded, 10, value))
            assertEquals("unsupported key slot $value", error.message)
        }
    }

    @Test
    fun invalidHugeAndNeighborHeaderLengthsAreRejectedSafely() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        for (value in intArrayOf(0, -1, Int.MIN_VALUE, Int.MAX_VALUE, PluginBundleCodec.MAX_HEADER_BYTES + 1, 0x7fff0000)) {
            val error = expectBundleError(patchedInt(encoded, 12, value))
            assertEquals("headerLen=$value", "invalid header length", error.message)
        }
        val actual = ByteBuffer.wrap(encoded).getInt(12)
        for (delta in intArrayOf(-12, -1, 1, 12)) {
            expectBundleError(patchedInt(encoded, 12, actual + delta))
        }
    }

    @Test
    fun headerLengthLimitIsInclusiveAndRejectsOneByteOver() {
        val jsonBytes = rawHeaderJson.toByteArray(Charsets.UTF_8)
        assertTrue(jsonBytes.size < PluginBundleCodec.MAX_HEADER_BYTES)
        val padded = ByteArray(PluginBundleCodec.MAX_HEADER_BYTES) { 0x20 }
        jsonBytes.copyInto(padded)
        val atLimit = expectBundleError(rawBundle(headerBytes = padded))
        assertEquals("valid JSON padded to the inclusive cap should reach GCM", "authentication failed", atLimit.message)

        val tooLong = ByteArray(PluginBundleCodec.MAX_HEADER_BYTES + 1) { 0x20 }
        val overLimit = expectBundleError(rawBundle(headerBytes = tooLong))
        assertEquals("invalid header length", overLimit.message)
    }

    @Test
    fun malformedHeaderJsonIsWrappedInPluginBundleException() {
        val raw = rawHeaderJson
        val malformed = listOf(
            "{", "[]", "null", "true", "123", "\"text\"", "{not json}",
            raw.dropLast(1),
            raw + "{}",
            raw + " trailing",
            raw.replace("\"apiVersion\":1", "\"apiVersion\":\"1\""),
            raw.replace("\"id\":\"kuwo\",", ""),
        )
        for ((index, json) in malformed.withIndex()) {
            val error = expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
            assertTrue("case $index expected wrapped JSON error, got ${error.message}; tail=${json.takeLast(24)}", error.message.orEmpty().startsWith("malformed bundle:"))
            assertNotNull(error.cause)
        }
    }

    @Test
    fun wrongJsonScalarTypesAreRejectedInsteadOfBeingCoerced() {
        val raw = rawHeaderJson
        val replacements = listOf(
            Triple("\"apiVersion\":1", "\"apiVersion\":\"1\"", "quoted apiVersion"),
            Triple("\"format\":1", "\"format\":\"1\"", "quoted format"),
            Triple("\"dexSize\":112", "\"dexSize\":\"112\"", "quoted dexSize"),
            Triple("\"apiVersion\":1", "\"apiVersion\":1.0", "fractional apiVersion"),
            Triple("\"apiVersion\":1", "\"apiVersion\":1e0", "exponent apiVersion"),
            Triple("\"apiVersion\":1", "\"apiVersion\":true", "boolean apiVersion"),
            Triple("\"apiVersion\":1", "\"apiVersion\":null", "null apiVersion"),
            Triple("\"id\":\"kuwo\"", "\"id\":123", "numeric id"),
            Triple("\"name\":\"Raw Plugin\"", "\"name\":true", "boolean name"),
            Triple("\"description\":\"raw\"", "\"description\":null", "null description"),
            Triple("\"version\":\"1.0.0\"", "\"version\":[]", "array version"),
        )
        for ((old, new, label) in replacements) {
            assertTrue("needle missing for $label", raw.contains(old))
            val json = raw.replace(old, new)
            val error = expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
            assertTrue("$label must be rejected as malformed JSON schema, got ${error.message}", error.message.orEmpty().startsWith("malformed bundle:"))
            assertTrue("$label must fail explicit scalar type validation", error.cause is IllegalArgumentException)
        }
    }

    @Test
    fun unknownHeaderFieldsAreRejected() {
        val raw = rawHeaderJson
        val unknownFields = listOf(
            raw.dropLast(1) + ",\"futureField\":true}",
            raw.dropLast(1) + ",\"Id\":\"kuwo\"}",
            raw.dropLast(1) + ",\"nested\":{\"x\":1}}",
        )
        for (json in unknownFields) {
            val error = expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
            assertTrue("unknown field must be rejected by strict JSON policy: ${error.message}", error.message.orEmpty().startsWith("malformed bundle:"))
            assertNotNull(error.cause)
        }
    }

    @Test
    fun invalidUtf8HeaderBytesAreRejectedStrictly() {
        val invalidSequences = listOf(
            byteArrayOf(0xC3.toByte(), 0x28),
            byteArrayOf(0xE2.toByte(), 0x82.toByte()),
            byteArrayOf(0xC0.toByte(), 0xAF.toByte()),
            byteArrayOf(0xED.toByte(), 0xA0.toByte(), 0x80.toByte()),
            byteArrayOf(0xF4.toByte(), 0x90.toByte(), 0x80.toByte(), 0x80.toByte()),
            byteArrayOf(0x80.toByte()),
            byteArrayOf(0xF5.toByte(), 0x80.toByte(), 0x80.toByte(), 0x80.toByte()),
            byteArrayOf(0xFE.toByte(), 0xFF.toByte()),
        )
        for (sequence in invalidSequences) {
            val headerBytes = rawHeaderWithDescriptionBytes(sequence)
            val error = expectBundleError(rawBundle(headerBytes = headerBytes))
            assertEquals("malformed UTF-8 must not be replaced with U+FFFD", "header is not valid UTF-8", error.message)
        }
    }

    @Test
    fun invalidEscapedSurrogatesAreRejectedButAValidPairIsAccepted() {
        val raw = rawHeaderJson
        val invalidEscapes = listOf("\\ud800", "\\udc00", "\\udc00\\ud800")
        for (escaped in invalidEscapes) {
            val json = raw.replace("\"description\":\"raw\"", "\"description\":\"" + escaped + "\"")
            val error = expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
            assertEquals("header contains invalid Unicode", error.message)
        }
        val validEscaped = "\\ud83c\\udfb5"
        val validJson = raw.replace("\"description\":\"raw\"", "\"description\":\"" + validEscaped + "\"")
        val acceptedPair = expectBundleError(rawBundle(validJson.toByteArray(Charsets.UTF_8)))
        assertEquals("a valid JSON surrogate pair must pass header validation", "authentication failed", acceptedPair.message)
    }

    @Test
    fun invalidHeaderPolicyValuesAreRejectedBeforeAuthentication() {
        val raw = rawHeaderJson
        val cases = listOf(
            Triple("\"id\":\"kuwo\"", "\"id\":\"Bad\"", "invalid plugin id"),
            Triple("\"entryClass\":\"com.example.RawPlugin\"", "\"entryClass\":\"com..RawPlugin\"", "invalid entryClass"),
            Triple("\"apiVersion\":1", "\"apiVersion\":2", "unsupported plugin apiVersion 2"),
            Triple("\"version\":\"1.0.0\"", "\"version\":\"   \"", "missing name/version"),
            Triple("\"name\":\"Raw Plugin\"", "\"name\":\"\"", "missing name/version"),
            Triple("\"version\":\"1.0.0\"", "\"version\":\"1.0\\u0000\"", "invalid name/version"),
            Triple("\"dexSha256\":\"${"0".repeat(64)}\"", "\"dexSha256\":\"${"A".repeat(64)}\"", "invalid dexSha256"),
            Triple("\"dexSize\":112", "\"dexSize\":0", "invalid dexSize"),
            Triple("\"format\":1", "\"format\":2", "header/container mismatch"),
            Triple("\"keyId\":\"android-v1\"", "\"keyId\":\"android-v2\"", "header/container mismatch"),
        )
        for ((old, new, expected) in cases) {
            assertTrue("needle missing: $old", raw.contains(old))
            val json = raw.replace(old, new)
            val error = expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
            assertEquals("replacement $old -> $new", expected, error.message)
        }
    }

    @Test
    fun pathologicalJsonInsideHeaderLimitAlwaysThrowsPluginBundleException() {
        val depth = (PluginBundleCodec.MAX_HEADER_BYTES - 32) / 2
        val deep = "[".repeat(depth) + "]".repeat(depth)
        assertTrue(deep.toByteArray(Charsets.UTF_8).size <= PluginBundleCodec.MAX_HEADER_BYTES)
        expectBundleError(rawBundle(deep.toByteArray(Charsets.UTF_8)))

        val hugeNumber = "9".repeat(60_000)
        for (value in listOf(hugeNumber, "-" + hugeNumber)) {
            val json = rawHeaderJson.replace("\"apiVersion\":1", "\"apiVersion\":" + value)
            assertTrue(json.length <= PluginBundleCodec.MAX_HEADER_BYTES)
            expectBundleError(rawBundle(json.toByteArray(Charsets.UTF_8)))
        }
    }

    @Test
    fun deterministicCorruptionSweepOnlyThrowsPluginBundleException() {
        val random = Random(0x5EED_5EEDL)
        repeat(300) {
            val bytes = ByteArray(random.nextInt(1024))
            random.nextBytes(bytes)
            expectBundleError(bytes)
        }
        val base = PluginBundleCodec.encode(header(), dex)
        repeat(280) {
            val tampered = base.copyOf()
            val position = random.nextInt(tampered.size)
            val mask = 1 + random.nextInt(255)
            tampered[position] = (tampered[position].toInt() xor mask).toByte()
            expectBundleError(tampered)
        }
        repeat(100) {
            expectBundleError(base.copyOf(random.nextInt(base.size)))
        }
        repeat(100) {
            val junk = ByteArray(1 + random.nextInt(128))
            random.nextBytes(junk)
            expectBundleError(base + junk)
        }
    }

    @Test
    fun oversizedDecodeInputIsRejectedBeforeMagicOrCrypto() {
        val oversized = ByteArray(PluginBundleCodec.MAX_BUNDLE_BYTES + 1)
        val error = expectBundleError(oversized)
        assertEquals("bundle exceeds ${PluginBundleCodec.MAX_BUNDLE_BYTES} bytes", error.message)
    }

    private fun rawBundle(
        headerBytes: ByteArray = rawHeaderJson.toByteArray(Charsets.UTF_8),
        format: Int = PluginBundleCodec.FORMAT_VERSION,
        keySlot: Int = 1,
        declaredHeaderLen: Int = headerBytes.size,
        tailBytes: Int = 28,
    ): ByteArray = ByteBuffer.allocate(16 + headerBytes.size + tailBytes)
        .put(PluginBundleCodec.MAGIC.toByteArray(Charsets.US_ASCII))
        .putShort(format.toShort())
        .putShort(keySlot.toShort())
        .putInt(declaredHeaderLen)
        .put(headerBytes)
        .put(ByteArray(tailBytes))
        .array()

    private fun rawHeaderWithDescriptionBytes(value: ByteArray): ByteArray {
        val source = rawHeaderJson.toByteArray(Charsets.UTF_8)
        val marker = "\"raw\"".toByteArray(Charsets.UTF_8)
        val at = indexOf(source, marker)
        require(at >= 0)
        return source.copyOfRange(0, at) + byteArrayOf(0x22) + value + byteArrayOf(0x22) + source.copyOfRange(at + marker.size, source.size)
    }

    private fun patchedShort(source: ByteArray, offset: Int, value: Int): ByteArray =
        source.copyOf().also { ByteBuffer.wrap(it).putShort(offset, value.toShort()) }

    private fun patchedInt(source: ByteArray, offset: Int, value: Int): ByteArray =
        source.copyOf().also { ByteBuffer.wrap(it).putInt(offset, value) }

    private fun expectBundleError(bytes: ByteArray): PluginBundleException {
        try {
            val decoded = PluginBundleCodec.decode(bytes)
            fail("bundle should have been rejected, but decoded ${decoded.header.id} with ${decoded.dexBytes.size} bytes")
        } catch (e: PluginBundleException) {
            return e
        }
        throw AssertionError("unreachable")
    }

    private fun indexOf(haystack: ByteArray, needle: ByteArray): Int {
        outer@ for (i in 0..haystack.size - needle.size) {
            for (j in needle.indices) if (haystack[i + j] != needle[j]) continue@outer
            return i
        }
        return -1
    }
}
