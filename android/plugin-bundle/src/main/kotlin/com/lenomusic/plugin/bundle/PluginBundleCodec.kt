package com.lenomusic.plugin.bundle

import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.decodeFromJsonElement
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.security.GeneralSecurityException
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

@Serializable
data class PluginBundleHeader(
    val format: Int = PluginBundleCodec.FORMAT_VERSION,
    val keyId: String = PluginBundleCodec.KEY_ID,
    val id: String,
    val name: String,
    val version: String,
    val description: String = "",
    val apiVersion: Int,
    val entryClass: String,
    val dexSha256: String,
    val dexSize: Int,
    val builtAt: String = "",
)

data class DecodedPluginBundle(
    val header: PluginBundleHeader,
    val dexBytes: ByteArray,
) {
    // Data classes with ByteArray need explicit structural equals for tests.
    override fun equals(other: Any?): Boolean =
        other is DecodedPluginBundle && header == other.header && dexBytes.contentEquals(other.dexBytes)

    override fun hashCode(): Int = 31 * header.hashCode() + dexBytes.contentHashCode()
}

class PluginBundleException(message: String, cause: Throwable? = null) : Exception(message, cause)

/**
 * LMAPLG01 container:
 * Layout (all integers big-endian):
 *   0..7   ASCII "LMAPLG01"
 *   8..9   u16 container format (1)
 *  10..11  u16 key slot (1)
 *  12..15  u32 header JSON length
 *  16..    UTF-8 JSON PluginBundleHeader (exactly headerLength bytes)
 *  next 12  AES-GCM nonce
 *  rest     AES-256-GCM ciphertext || 16-byte authentication tag over raw classes.dex
 *
 * AAD covers bytes [0, 16 + headerLength), so the container prefix and header JSON are authenticated.
 * Resource bounds: header JSON is at most MAX_HEADER_BYTES and the complete container is at most
 * MAX_BUNDLE_BYTES. [decode] reports malformed or unauthenticated input as [PluginBundleException].
 * [encode] rejects invalid arguments with either [IllegalArgumentException] (shape, digest, size or
 * nonce arguments) or [PluginBundleException] (header policy / cryptographic failure).
 *
 * The key is embedded in the open-source client: this is obfuscation + tamper detection, not DRM
 * and not a server-side trust boundary.
 */
object PluginBundleCodec {
    const val MAGIC = "LMAPLG01"
    const val FORMAT_VERSION = 1
    const val KEY_ID = "android-v1"
    const val MAX_HEADER_BYTES = 64 * 1024
    const val MAX_BUNDLE_BYTES = 16 * 1024 * 1024
    private const val KEY_SLOT: Short = 1
    private const val NONCE_LEN = 12
    private const val TAG_BITS = 128
    private const val TAG_LEN = 16
    private const val HEADER_MAGIC_LEN = 16
    private const val MIN_BUNDLE_BYTES = HEADER_MAGIC_LEN + NONCE_LEN + TAG_LEN
    private const val MIN_DEX_BYTES = 112
    private const val MAX_JSON_NESTING = 32

    private val magicBytes = MAGIC.toByteArray(Charsets.US_ASCII)
    private val dexMagic = byteArrayOf(0x64, 0x65, 0x78, 0x0a) // "dex\n"
    // Two-character platform ids (notably "qq") are part of the public plugin namespace.
    private val idRegex = Regex("[a-z][a-z0-9_]{1,31}")
    private val entryClassRegex = Regex("[A-Za-z_][A-Za-z0-9_]*(?:\\.[A-Za-z_][A-Za-z0-9_]*)*")
    private val sha256Regex = Regex("[0-9a-f]{64}")
    private val jsonIntegerRegex = Regex("-?(?:0|[1-9][0-9]*)")
    private val integerHeaderFields = setOf("format", "apiVersion", "dexSize")
    private val stringHeaderFields = setOf(
        "keyId", "id", "name", "version", "description", "entryClass", "dexSha256", "builtAt",
    )
    private val hexDigits = "0123456789abcdef".toCharArray()

    private val json = Json { ignoreUnknownKeys = false; encodeDefaults = true }
    private val keyMaterial: ByteArray = MessageDigest.getInstance("SHA-256")
        .digest("LenoMusic-Android|LMAPLG01|bundle-key|v1".toByteArray(Charsets.UTF_8))

    fun encode(header: PluginBundleHeader, dexBytes: ByteArray, nonce: ByteArray = defaultNonce(dexBytes)): ByteArray {
        require(isDexBytes(dexBytes)) { "payload is not a DEX file" }
        require(header.format == FORMAT_VERSION && header.keyId == KEY_ID) { "unsupported bundle header" }
        validateHeader(header)
        require(header.dexSize == dexBytes.size) { "dexSize mismatch" }
        require(nonce.size == NONCE_LEN) { "nonce must be $NONCE_LEN bytes" }

        val headerBytes = json.encodeToString(header).toByteArray(Charsets.UTF_8)
        if (headerBytes.size > MAX_HEADER_BYTES) {
            throw PluginBundleException("header JSON too large")
        }
        val containerSize = HEADER_MAGIC_LEN.toLong() + headerBytes.size + NONCE_LEN + TAG_LEN + dexBytes.size
        require(containerSize <= MAX_BUNDLE_BYTES.toLong()) { "bundle exceeds $MAX_BUNDLE_BYTES bytes" }
        require(header.dexSha256 == sha256Hex(dexBytes)) { "dexSha256 mismatch" }

        val aad = ByteBuffer.allocate(HEADER_MAGIC_LEN + headerBytes.size)
            .put(magicBytes)
            .putShort(FORMAT_VERSION.toShort())
            .putShort(KEY_SLOT)
            .putInt(headerBytes.size)
            .put(headerBytes)
            .array()
        val ciphertext = try {
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.ENCRYPT_MODE, SecretKeySpec(keyMaterial, "AES"), GCMParameterSpec(TAG_BITS, nonce))
            cipher.updateAAD(aad)
            cipher.doFinal(dexBytes)
        } catch (e: GeneralSecurityException) {
            throw PluginBundleException("bundle encryption failed", e)
        }

        return ByteArray(aad.size + NONCE_LEN + ciphertext.size).also { out ->
            aad.copyInto(out, 0)
            nonce.copyInto(out, aad.size)
            ciphertext.copyInto(out, aad.size + NONCE_LEN)
        }
    }

    fun decode(bundle: ByteArray): DecodedPluginBundle {
        try {
            if (bundle.size > MAX_BUNDLE_BYTES) throw PluginBundleException("bundle exceeds $MAX_BUNDLE_BYTES bytes")
            if (bundle.size < MIN_BUNDLE_BYTES) throw PluginBundleException("bundle too short")
            if (!hasMagic(bundle)) throw PluginBundleException("not an LMAPLG01 plugin bundle")
            val buffer = ByteBuffer.wrap(bundle)
            buffer.position(8)
            val format = buffer.short.toInt() and 0xffff
            val keySlot = buffer.short.toInt() and 0xffff
            val headerLen = buffer.int
            if (format != FORMAT_VERSION) throw PluginBundleException("unsupported bundle format $format")
            if (keySlot != KEY_SLOT.toInt()) throw PluginBundleException("unsupported key slot $keySlot")
            if (headerLen <= 0 || headerLen > MAX_HEADER_BYTES) {
                throw PluginBundleException("invalid header length")
            }
            val minimumEnd = HEADER_MAGIC_LEN.toLong() + headerLen + NONCE_LEN + TAG_LEN
            if (minimumEnd > bundle.size.toLong()) throw PluginBundleException("invalid header length")
            val aadEnd = HEADER_MAGIC_LEN + headerLen
            val headerJson = decodeHeaderUtf8(bundle, HEADER_MAGIC_LEN, headerLen)
            validateJsonNesting(headerJson)
            val headerElement = json.parseToJsonElement(headerJson)
            validateHeaderJsonTypes(headerElement)
            val header = json.decodeFromJsonElement<PluginBundleHeader>(headerElement)
            validateHeader(header)
            if (header.format != format || header.keyId != KEY_ID) throw PluginBundleException("header/container mismatch")
            val ciphertextOffset = aadEnd + NONCE_LEN
            val nonce = bundle.copyOfRange(aadEnd, ciphertextOffset)
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, SecretKeySpec(keyMaterial, "AES"), GCMParameterSpec(TAG_BITS, nonce))
            cipher.updateAAD(bundle, 0, aadEnd)
            // Do not copy the ciphertext first: GCM can consume the original slice directly.
            val dex = try {
                cipher.doFinal(bundle, ciphertextOffset, bundle.size - ciphertextOffset)
            } catch (e: Exception) {
                throw PluginBundleException("authentication failed", e)
            }
            if (!isDexBytes(dex)) {
                throw PluginBundleException("decrypted payload is not DEX")
            }
            if (dex.size != header.dexSize || sha256Hex(dex) != header.dexSha256) throw PluginBundleException("DEX digest mismatch")
            return DecodedPluginBundle(header, dex)
        } catch (e: PluginBundleException) {
            throw e
        } catch (e: Exception) {
            throw PluginBundleException("malformed bundle: ${e.message}", e)
        }
    }

    fun defaultNonce(dexBytes: ByteArray): ByteArray = digestTag("nonce", dexBytes).copyOfRange(0, NONCE_LEN)

    fun sha256Hex(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256").digest(bytes).toHex()

    private fun digestTag(tag: String, bytes: ByteArray): ByteArray =
        MessageDigest.getInstance("SHA-256").run {
            update(tag.toByteArray(Charsets.UTF_8))
            update(bytes)
            digest()
        }

    private fun ByteArray.toHex(): String {
        val out = CharArray(size * 2)
        for (i in indices) {
            val value = this[i].toInt() and 0xff
            out[i * 2] = hexDigits[value ushr 4]
            out[i * 2 + 1] = hexDigits[value and 0x0f]
        }
        return String(out)
    }

    private fun hasMagic(bytes: ByteArray): Boolean {
        for (i in magicBytes.indices) if (bytes[i] != magicBytes[i]) return false
        return true
    }

    private fun isDexBytes(bytes: ByteArray): Boolean {
        if (bytes.size < MIN_DEX_BYTES) return false
        for (i in dexMagic.indices) if (bytes[i] != dexMagic[i]) return false
        return true
    }

    private fun decodeHeaderUtf8(bytes: ByteArray, offset: Int, length: Int): String {
        val decoder = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
        return try {
            decoder.decode(ByteBuffer.wrap(bytes, offset, length)).toString()
        } catch (e: CharacterCodingException) {
            throw PluginBundleException("header is not valid UTF-8", e)
        }
    }

    private fun hasUnpairedSurrogate(value: String): Boolean {
        var i = 0
        while (i < value.length) {
            val c = value[i]
            if (c in '\uD800'..'\uDBFF') {
                if (i + 1 >= value.length || value[i + 1] !in '\uDC00'..'\uDFFF') return true
                i += 2
            } else {
                if (c in '\uDC00'..'\uDFFF') return true
                i += 1
            }
        }
        return false
    }

    private fun validateJsonNesting(json: String) {
        var depth = 0
        var inString = false
        var escaped = false
        for (c in json) {
            if (inString) {
                when {
                    escaped -> escaped = false
                    c == '\\' -> escaped = true
                    c == '"' -> inString = false
                }
                continue
            }
            when (c) {
                '"' -> inString = true
                '{', '[' -> {
                    depth += 1
                    if (depth > MAX_JSON_NESTING) {
                        throw IllegalArgumentException("header JSON nesting exceeds $MAX_JSON_NESTING")
                    }
                }
                '}', ']' -> if (depth > 0) depth -= 1
            }
        }
    }

    private fun isControlChar(c: Char): Boolean = c.code < 0x20 || c.code in 0x7f..0x9f

    private fun validateHeaderJsonTypes(root: JsonElement) {
        if (root !is JsonObject) throw IllegalArgumentException("header JSON must be an object")
        for (name in integerHeaderFields) {
            val value = root[name] ?: continue
            if (value !is JsonPrimitive || value is JsonNull || value.isString || !jsonIntegerRegex.matches(value.content)) {
                throw IllegalArgumentException("header field '$name' must be a JSON integer")
            }
        }
        for (name in stringHeaderFields) {
            val value = root[name] ?: continue
            if (value !is JsonPrimitive || value is JsonNull || !value.isString) {
                throw IllegalArgumentException("header field '$name' must be a JSON string")
            }
        }
    }

    private fun validateHeader(h: PluginBundleHeader) {
        if (!idRegex.matches(h.id)) throw PluginBundleException("invalid plugin id")
        if (h.name.isBlank() || h.version.isBlank()) throw PluginBundleException("missing name/version")
        if (h.name.any(::isControlChar) || h.version.any(::isControlChar)) {
            throw PluginBundleException("invalid name/version")
        }
        if (h.apiVersion != 1) throw PluginBundleException("unsupported plugin apiVersion ${h.apiVersion}")
        if (!entryClassRegex.matches(h.entryClass)) throw PluginBundleException("invalid entryClass")
        if (!sha256Regex.matches(h.dexSha256)) throw PluginBundleException("invalid dexSha256")
        if (h.dexSize <= 0) throw PluginBundleException("invalid dexSize")
        val strings = arrayOf(h.keyId, h.id, h.name, h.version, h.description, h.entryClass, h.dexSha256, h.builtAt)
        var metadataChars = 0L
        for (value in strings) {
            if (hasUnpairedSurrogate(value)) throw PluginBundleException("header contains invalid Unicode")
            metadataChars += value.length
        }
        if (metadataChars > MAX_HEADER_BYTES.toLong()) throw PluginBundleException("header metadata too large")
    }
}
