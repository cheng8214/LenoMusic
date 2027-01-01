package com.lenomusic.plugin.bundle

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

class PluginBundleCodecTest {
    private val dex = ByteArray(512) { (it * 31 + 7).toByte() }.also {
        "dex\n".toByteArray().copyInto(it)
    }
    private fun header() = PluginBundleHeader(
        id = "kuwo",
        name = "酷我音乐",
        version = "1.0.0",
        description = "test",
        apiVersion = 1,
        entryClass = "com.lenomusic.plugin.kuwo.KuwoSourcePlugin",
        dexSha256 = PluginBundleCodec.sha256Hex(dex),
        dexSize = dex.size,
        builtAt = "2027-01-01T00:00:00Z",
    )

    @Test
    fun roundTripAuthenticatesAndRestoresExactDex() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        assertArrayEquals("LMAPLG01".toByteArray(), encoded.copyOfRange(0, 8))
        val decoded = PluginBundleCodec.decode(encoded)
        assertEquals(header(), decoded.header)
        assertArrayEquals(dex, decoded.dexBytes)
        assertTrue("nonce must be deterministic for reproducible assets", encoded.contentEquals(PluginBundleCodec.encode(header(), dex)))
    }

    @Test
    fun ciphertextTamperIsRejectedByGcm() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        encoded[encoded.size - 20] = (encoded[encoded.size - 20].toInt() xor 1).toByte()
        val error = expectBundleError(encoded)
        assertEquals("authentication failed", error.message)
    }

    @Test
    fun headerTamperIsRejectedByAad() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        val needle = "酷我音乐".toByteArray()
        val at = indexOf(encoded, needle)
        assertTrue(at > 0)
        encoded[at + 1] = (encoded[at + 1].toInt() xor 0x20).toByte()
        expectBundleError(encoded)
    }

    @Test
    fun wrongMagicAndBadDigestAreRejected() {
        val encoded = PluginBundleCodec.encode(header(), dex)
        encoded[0] = 'X'.code.toByte()
        assertEquals("not an LMAPLG01 plugin bundle", expectBundleError(encoded).message)

        try {
            PluginBundleCodec.encode(header().copy(dexSha256 = "0".repeat(64)), dex)
            fail("expected bad digest rejection")
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message.orEmpty().contains("dexSha256"))
        }
    }

    @Test
    fun rejectsUnsupportedApiVersion() {
        val bad = header().copy(apiVersion = 99)
        try {
            PluginBundleCodec.encode(bad, dex)
            fail("expected API mismatch")
        } catch (e: PluginBundleException) {
            assertTrue(e.message.orEmpty().contains("apiVersion"))
        } catch (e: IllegalArgumentException) {
            assertTrue(e.message.orEmpty().contains("unsupported"))
        }
    }

    private fun expectBundleError(bytes: ByteArray): PluginBundleException {
        try {
            PluginBundleCodec.decode(bytes)
        } catch (e: PluginBundleException) {
            return e
        }
        fail("bundle should have been rejected")
        throw AssertionError()
    }

    private fun indexOf(haystack: ByteArray, needle: ByteArray): Int {
        outer@ for (i in 0..haystack.size - needle.size) {
            for (j in needle.indices) if (haystack[i + j] != needle[j]) continue@outer
            return i
        }
        return -1
    }
}
