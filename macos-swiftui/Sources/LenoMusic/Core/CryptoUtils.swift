import Foundation
import CommonCrypto
import CryptoKit
import zlib

// MARK: - General Crypto Helpers

enum CryptoUtils {
    static func md5Hex(_ string: String) -> String {
        md5Hex(Data(string.utf8))
    }

    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func aes128CBCEncrypt(data: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128 else { return nil }
        let outLen = data.count + kCCBlockSizeAES128
        var out = Data(count: outLen)
        var numBytes = 0
        let status = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { dataPtr in
                key.withUnsafeBytes { keyPtr in
                    iv.withUnsafeBytes { ivPtr in
                        CCCrypt(
                            CCOperation(kCCEncrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyPtr.baseAddress, key.count,
                            ivPtr.baseAddress,
                            dataPtr.baseAddress, data.count,
                            outPtr.baseAddress, outLen,
                            &numBytes
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        out.count = numBytes
        return out
    }

    static func hexToData(_ hex: String) -> Data {
        let chars = Array(hex.utf8)
        var out = Data(capacity: chars.count / 2)
        var i = 0
        while i + 1 < chars.count {
            func nibble(_ c: UInt8) -> UInt8? {
                if c >= 48 && c <= 57 { return c - 48 }
                if c >= 97 && c <= 102 { return c - 87 }
                if c >= 65 && c <= 70 { return c - 55 }
                return nil
            }
            if let hi = nibble(chars[i]), let lo = nibble(chars[i + 1]) {
                out.append((hi << 4) | lo)
            }
            i += 2
        }
        return out
    }

    static func dataToHex(_ data: Data) -> String {
        data.map { String(format: "%02x", $0) }.joined()
    }

    /// Inflate standard zlib-wrapped bytes (78 9C ... etc.) using system libz
    static func zlibDecompress(_ data: Data) -> Data? {
        guard data.count > 2 else { return nil }
        var stream = z_stream()
        guard inflateInit_(&stream, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            return nil
        }
        defer { inflateEnd(&stream) }

        var output = Data(capacity: max(data.count * 4, 4096))
        let chunkSize = 16384
        var buffer = [UInt8](repeating: 0, count: chunkSize)

        let result: Int32 = data.withUnsafeBytes { inPtr in
            guard let base = inPtr.baseAddress?.assumingMemoryBound(to: UInt8.self) else {
                return Z_DATA_ERROR
            }
            stream.next_in = UnsafeMutablePointer<UInt8>(mutating: base)
            stream.avail_in = uInt(data.count)

            var status: Int32 = Z_OK
            repeat {
                status = buffer.withUnsafeMutableBufferPointer { bufPtr in
                    stream.next_out = bufPtr.baseAddress
                    stream.avail_out = uInt(chunkSize)
                    return inflate(&stream, Z_NO_FLUSH)
                }
                let produced = chunkSize - Int(stream.avail_out)
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
            } while status == Z_OK
            return status
        }
        guard result == Z_STREAM_END else { return nil }
        return output
    }

    static func decodeGB18030(_ data: Data) -> String? {
        let cfEnc = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        let nsEnc = CFStringConvertEncodingToNSStringEncoding(cfEnc)
        let encoding = String.Encoding(rawValue: nsEnc)
        return String(data: data, encoding: encoding) ?? String(data: data, encoding: .utf8)
    }
}

// MARK: - Minimal BigUInt for 1024-bit RSA Modular Exponentiation

struct BigUInt: Comparable {
    // Little-endian limbs, base 2^32. No trailing zero limbs (0 is []).
    var limbs: [UInt32]

    init(_ limbs: [UInt32] = []) {
        self.limbs = limbs
        normalize()
    }

    init(bigEndianData data: Data) {
        let bytes = [UInt8](data)
        var out: [UInt32] = []
        var i = bytes.count
        while i > 0 {
            var limb: UInt32 = 0
            let start = max(0, i - 4)
            for j in start..<i {
                limb = (limb << 8) | UInt32(bytes[j])
            }
            out.append(limb)
            i = start
        }
        self.limbs = out
        normalize()
    }

    init(hex: String) {
        self.init(bigEndianData: CryptoUtils.hexToData(hex))
    }

    func toBigEndianData() -> Data {
        guard !limbs.isEmpty else { return Data([0]) }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(limbs.count * 4)
        for i in (0..<limbs.count).reversed() {
            let l = limbs[i]
            bytes.append(UInt8((l >> 24) & 0xFF))
            bytes.append(UInt8((l >> 16) & 0xFF))
            bytes.append(UInt8((l >> 8) & 0xFF))
            bytes.append(UInt8(l & 0xFF))
        }
        var start = 0
        while start + 1 < bytes.count && bytes[start] == 0 {
            start += 1
        }
        return Data(bytes[start...])
    }

    func toHex(minLength: Int = 0) -> String {
        let h = CryptoUtils.dataToHex(toBigEndianData())
        if h.count >= minLength { return h }
        return String(repeating: "0", count: minLength - h.count) + h
    }

    var isZero: Bool { limbs.isEmpty }

    var bitLength: Int {
        guard let top = limbs.last else { return 0 }
        return (limbs.count - 1) * 32 + (32 - top.leadingZeroBitCount)
    }

    mutating func normalize() {
        while let last = limbs.last, last == 0 {
            limbs.removeLast()
        }
    }

    static func < (lhs: BigUInt, rhs: BigUInt) -> Bool {
        if lhs.limbs.count != rhs.limbs.count {
            return lhs.limbs.count < rhs.limbs.count
        }
        for i in (0..<lhs.limbs.count).reversed() {
            if lhs.limbs[i] != rhs.limbs[i] {
                return lhs.limbs[i] < rhs.limbs[i]
            }
        }
        return false
    }

    static func + (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        let n = max(lhs.limbs.count, rhs.limbs.count)
        var out: [UInt32] = []
        out.reserveCapacity(n + 1)
        var carry: UInt64 = 0
        for i in 0..<n {
            let a = i < lhs.limbs.count ? UInt64(lhs.limbs[i]) : 0
            let b = i < rhs.limbs.count ? UInt64(rhs.limbs[i]) : 0
            let s = a + b + carry
            out.append(UInt32(truncatingIfNeeded: s))
            carry = s >> 32
        }
        if carry > 0 { out.append(UInt32(carry)) }
        return BigUInt(out)
    }

    static func - (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        precondition(lhs >= rhs, "BigUInt underflow")
        var out = lhs.limbs
        var borrow: Int64 = 0
        for i in 0..<out.count {
            let a = Int64(out[i])
            let b = i < rhs.limbs.count ? Int64(rhs.limbs[i]) : 0
            var diff = a - b - borrow
            if diff < 0 {
                diff += 1 << 32
                borrow = 1
            } else {
                borrow = 0
            }
            out[i] = UInt32(diff)
        }
        return BigUInt(out)
    }

    static func * (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        if lhs.isZero || rhs.isZero { return BigUInt() }
        var out = [UInt32](repeating: 0, count: lhs.limbs.count + rhs.limbs.count)
        for i in 0..<lhs.limbs.count {
            var carry: UInt64 = 0
            let a = UInt64(lhs.limbs[i])
            for j in 0..<rhs.limbs.count {
                let b = UInt64(rhs.limbs[j])
                let cur = UInt64(out[i + j]) + a * b + carry
                out[i + j] = UInt32(truncatingIfNeeded: cur)
                carry = cur >> 32
            }
            if carry > 0 {
                var k = i + rhs.limbs.count
                while carry > 0 {
                    let cur = UInt64(out[k]) + carry
                    out[k] = UInt32(truncatingIfNeeded: cur)
                    carry = cur >> 32
                    k += 1
                }
            }
        }
        return BigUInt(out)
    }

    func shiftedLeft(byBits shift: Int) -> BigUInt {
        guard !isZero, shift > 0 else { return self }
        let wordShift = shift / 32
        let bitShift = shift % 32
        var out = [UInt32](repeating: 0, count: wordShift)
        if bitShift == 0 {
            out.append(contentsOf: limbs)
        } else {
            var carry: UInt32 = 0
            for l in limbs {
                out.append((l << bitShift) | carry)
                carry = l >> (32 - bitShift)
            }
            if carry > 0 { out.append(carry) }
        }
        return BigUInt(out)
    }

    func modulo(_ modulus: BigUInt) -> BigUInt {
        if self < modulus { return self }
        var rem = self
        let modBits = modulus.bitLength
        while rem >= modulus {
            let shift = rem.bitLength - modBits
            if shift <= 0 {
                rem = rem - modulus
            } else {
                var candidate = modulus.shiftedLeft(byBits: shift)
                if candidate > rem {
                    candidate = modulus.shiftedLeft(byBits: shift - 1)
                }
                rem = rem - candidate
            }
        }
        return rem
    }

    static func powMod(base: BigUInt, exp: UInt64, modulus: BigUInt) -> BigUInt {
        var result = BigUInt([1])
        var b = base.modulo(modulus)
        var e = exp
        while e > 0 {
            if (e & 1) == 1 {
                result = (result * b).modulo(modulus)
            }
            e >>= 1
            if e > 0 {
                b = (b * b).modulo(modulus)
            }
        }
        return result
    }
}

// MARK: - Kuwo DES Variant (little-endian bit order)

enum KuwoDES {
    private static let secretKey = "ylzsxkwm"
    private static let rotLS = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
    private static let rotMask: [UInt64] = [0, 0x100001, 0x300003]

    private static let E = [
        31, 0, 1, 2, 3, 4, -1, -1, 3, 4, 5, 6, 7, 8, -1, -1,
        7, 8, 9, 10, 11, 12, -1, -1, 11, 12, 13, 14, 15, 16, -1, -1,
        15, 16, 17, 18, 19, 20, -1, -1, 19, 20, 21, 22, 23, 24, -1, -1,
        23, 24, 25, 26, 27, 28, -1, -1, 27, 28, 29, 30, 31, 30, -1, -1
    ]

    private static let IP1 = [
        39, 7, 47, 15, 55, 23, 63, 31, 38, 6, 46, 14, 54, 22, 62, 30,
        37, 5, 45, 13, 53, 21, 61, 29, 36, 4, 44, 12, 52, 20, 60, 28,
        35, 3, 43, 11, 51, 19, 59, 27, 34, 2, 42, 10, 50, 18, 58, 26,
        33, 1, 41, 9, 49, 17, 57, 25, 32, 0, 40, 8, 48, 16, 56, 24
    ]

    private static let IP2 = [
        57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3,
        61, 53, 45, 37, 29, 21, 13, 5, 63, 55, 47, 39, 31, 23, 15, 7,
        56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2,
        60, 52, 44, 36, 28, 20, 12, 4, 62, 54, 46, 38, 30, 22, 14, 6
    ]

    private static let PBOX = [
        15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9,
        1, 7, 23, 13, 31, 26, 2, 8, 18, 12, 29, 5, 21, 10, 3, 24
    ]

    private static let PC1 = [
        56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1,
        58, 50, 42, 34, 26, 18, 10, 2, 59, 51, 43, 35, 62, 54, 46, 38,
        30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36,
        28, 20, 12, 4, 27, 19, 11, 3
    ]

    private static let PC2 = [
        13, 16, 10, 23, 0, 4, -1, -1, 2, 27, 14, 5, 20, 9, -1, -1,
        22, 18, 11, 3, 25, 7, -1, -1, 15, 6, 26, 19, 12, 1, -1, -1,
        40, 51, 30, 36, 46, 54, -1, -1, 29, 39, 50, 44, 32, 47, -1, -1,
        43, 48, 38, 55, 33, 52, -1, -1, 45, 41, 49, 35, 28, 31, -1, -1
    ]

    private static let SBOX: [[UInt8]] = [
        [14,4,3,15,2,13,5,3,13,14,6,9,11,2,0,5,4,1,10,12,15,6,9,10,1,8,12,7,8,11,7,0,0,15,10,5,14,4,9,10,7,8,12,3,13,1,3,6,15,12,6,11,2,9,5,0,4,2,11,14,1,7,8,13],
        [15,0,9,5,6,10,12,9,8,7,2,12,3,13,5,2,1,14,7,8,11,4,0,3,14,11,13,6,4,1,10,15,3,13,12,11,15,3,6,0,4,10,1,7,8,4,11,14,13,8,0,6,2,15,9,5,7,1,10,12,14,2,5,9],
        [10,13,1,11,6,8,11,5,9,4,12,2,15,3,2,14,0,6,13,1,3,15,4,10,14,9,7,12,5,0,8,7,13,1,2,4,3,6,12,11,0,13,5,14,6,8,15,2,7,10,8,15,4,9,11,5,9,0,14,3,10,7,1,12],
        [7,10,1,15,0,12,11,5,14,9,8,3,9,7,4,8,13,6,2,1,6,11,12,2,3,0,5,14,10,13,15,4,13,3,4,9,6,10,1,12,11,0,2,5,0,13,14,2,8,15,7,4,15,1,10,7,5,6,12,11,3,8,9,14],
        [2,4,8,15,7,10,13,6,4,1,3,12,11,7,14,0,12,2,5,9,10,13,0,3,1,11,15,5,6,8,9,14,14,11,5,6,4,1,3,10,2,12,15,0,13,2,8,5,11,8,0,15,7,14,9,4,12,7,10,9,1,13,6,3],
        [12,9,0,7,9,2,14,1,10,15,3,4,6,12,5,11,1,14,13,0,2,8,7,13,15,5,4,10,8,3,11,6,10,4,6,11,7,9,0,6,4,2,13,1,9,15,3,8,15,3,1,14,12,5,11,0,2,12,14,7,5,10,8,13],
        [4,1,3,10,15,12,5,0,2,11,9,6,8,7,6,9,11,4,12,15,0,3,10,5,14,13,7,8,13,14,1,2,13,6,14,9,4,1,2,14,11,13,5,0,1,10,8,3,0,11,3,5,9,4,15,2,7,8,12,15,10,7,6,12],
        [13,7,10,0,6,9,5,15,8,4,3,10,11,14,12,5,2,11,9,6,15,12,0,3,4,1,14,13,1,2,7,8,1,2,12,15,10,4,0,3,13,14,6,9,7,8,9,6,15,1,5,12,3,10,14,5,8,7,11,0,4,13,2,11]
    ]

    private static func shuffle(_ table: [Int], bits: Int, value: UInt64) -> UInt64 {
        var out: UInt64 = 0
        for p in 0..<bits {
            let src = table[p]
            if src >= 0 && ((value >> src) & 1) != 0 {
                out |= (1 &<< p)
            }
        }
        return out
    }

    private static func makeSubkeys(_ keyInt: UInt64, decrypt: Bool) -> [UInt64] {
        var keys: [UInt64] = []
        keys.reserveCapacity(16)
        var cv = shuffle(PC1, bits: 56, value: keyInt)
        for i in 0..<16 {
            let amt = rotLS[i]
            let mask = rotMask[amt]
            cv = ((cv & mask) << (28 - amt)) | ((cv & ~mask) >> amt)
            keys.append(shuffle(PC2, bits: 64, value: cv))
        }
        return decrypt ? keys.reversed() : keys
    }

    private static func des64(_ keys: [UInt64], block: UInt64) -> UInt64 {
        let permuted = shuffle(IP2, bits: 64, value: block)
        var left = permuted & 0xFFFFFFFF
        var right = (permuted >> 32) & 0xFFFFFFFF
        for i in 0..<16 {
            let mixed = shuffle(E, bits: 64, value: right) ^ keys[i]
            var bits: UInt64 = 0
            for b in (0..<8).reversed() {
                let idx = Int((mixed >> (b * 8)) & 0xFF)
                bits = (bits << 4) | UInt64(SBOX[b][idx] & 15)
            }
            let nextRight = (left ^ shuffle(PBOX, bits: 32, value: bits)) & 0xFFFFFFFF
            left = right
            right = nextRight
        }
        let pre = (left << 32) | right
        return shuffle(IP1, bits: 64, value: pre)
    }

    static func encryptQuery(_ query: String) -> String {
        let msg = [UInt8](query.utf8)
        let keyBytes = [UInt8](secretKey.utf8)
        var keyInt: UInt64 = 0
        for i in 0..<min(8, keyBytes.count) {
            keyInt |= UInt64(keyBytes[i]) << (i * 8)
        }
        let keys = makeSubkeys(keyInt, decrypt: false)
        var out = Data()
        let fullBlocks = msg.count / 8
        for m in 0..<fullBlocks {
            var block: UInt64 = 0
            for i in 0..<8 {
                block |= UInt64(msg[m * 8 + i]) << (i * 8)
            }
            var enc = des64(keys, block: block).littleEndian
            withUnsafeBytes(of: &enc) { out.append(contentsOf: $0) }
        }
        // mode=0 always appends a tail block
        var tail: UInt64 = 0
        let rem = msg.count % 8
        for i in 0..<rem {
            tail |= UInt64(msg[fullBlocks * 8 + i]) << (i * 8)
        }
        var encTail = des64(keys, block: tail).littleEndian
        withUnsafeBytes(of: &encTail) { out.append(contentsOf: $0) }
        return out.base64EncodedString()
    }
}

// MARK: - Netease weapi Crypto

enum NeteaseCrypto {
    private static let iv = Data("0102030405060708".utf8)
    private static let keyOne = Data("0CoJUm6Qyw8W8jud".utf8)
    private static let keyTwoStr = "xYz9Kq2LmN8pR4sT"
    private static let keyTwo = Data(keyTwoStr.utf8)
    private static let pubExp: UInt64 = 65537
    private static let modulus = BigUInt(hex: "e0b509f6259df8642dbc35662901477df22677ec152b5ff68ace615bb7b725152b3ab17a876aea8a5aa76d2e417629ec4ee341f56135fccf695280104e0312ecbda92557c93870114af6c9d05c4f7f0c3685b7a46bee255932575cce10b424d813cfe4875d3e82047b97ddef52741d546b8e289dc6935b3ece0462db0a22b8e7")
    private static let cachedEncSecKey: String = {
        let rev = Data(String(keyTwoStr.reversed()).utf8)
        let m = BigUInt(bigEndianData: rev)
        let c = BigUInt.powMod(base: m, exp: pubExp, modulus: modulus)
        return c.toHex(minLength: 256)
    }()

    static func aesOnce(_ text: String, key: Data) -> String {
        guard let ct = CryptoUtils.aes128CBCEncrypt(data: Data(text.utf8), key: key, iv: iv) else {
            return ""
        }
        return ct.base64EncodedString()
    }

    static func weapiParams(_ json: String) -> String {
        aesOnce(aesOnce(json, key: keyOne), key: keyTwo)
    }

    static func weapiBody(_ json: String) -> String {
        let params = weapiParams(json)
            .replacingOccurrences(of: "+", with: "%2B")
            .replacingOccurrences(of: "/", with: "%2F")
            .replacingOccurrences(of: "=", with: "%3D")
        return "params=\(params)&encSecKey=\(cachedEncSecKey)"
    }
}

// MARK: - QQ QIMEI36 Crypto

enum QQCrypto {
    static let secret = "ZdJqM15EeO2zWc08"
    static let appKey = "0AND0HD6FE4HY80F"
    static let proxyURL = "https://api.tencentmusic.com/tme/trpc/proxy"
    static let proxyAppID = "qimei_qq_android"
    // Note: salt already includes appid prefix; do not prepend proxyAppID again.
    static let proxySignSalt = "qimei_qq_androidpzAuCmaFAaFaHrdakPjLIEqKrGnSOOvH"
    static let appVersion = "20.9.0.8"
    static let sdkVersion = "1.2.13.6"
    static let fallbackQ36 = "6c9d3cd110abca9b16311cee10001e717614"
    private static let hexChars = Array("0123456789abcdef")
    private static let deviceTokenKey = Data("lvcwmSYVr2Axv1gn".utf8)
    private static let deviceTokenIV = Data("Zs0ntDqG2jyhKN0c".utf8)
    private static let modulus = BigUInt(hex: "c4231830a2eb5fc2827170641e79d80fec51bda9a22e4b4ab37d1f205a4ae44d928cda25879f66a3429051663312a127faf8a246bdaaf63918417e90d7c95b5908aa6a2d0f852e4a6770294a548ac1c2fe8f1f252fb826f4ac86ab9a00e7ce47d002a56e7c4b51eb889acc60ca6adbc9f72e81f4d31b1dd7464805264530ab1d")
    private static let pubExp: UInt64 = 65537

    private static func randomString(len: Int, from pool: [Character]) -> String {
        String((0..<len).map { _ in pool.randomElement()! })
    }

    private static func aesB64(_ text: String, key: Data, iv: Data) -> String {
        guard let ct = CryptoUtils.aes128CBCEncrypt(data: Data(text.utf8), key: key, iv: iv) else {
            return ""
        }
        return ct.base64EncodedString()
    }

    private static func rsaPKCS1(_ msg: String) -> Data? {
        let m = [UInt8](msg.utf8)
        let psLen = 128 - 3 - m.count
        guard psLen >= 8 else { return nil }
        var em = Data(capacity: 128)
        em.append(0x00)
        em.append(0x02)
        for _ in 0..<psLen {
            em.append(UInt8.random(in: 1...255))
        }
        em.append(0x00)
        em.append(contentsOf: m)
        let v = BigUInt(bigEndianData: em)
        let c = BigUInt.powMod(base: v, exp: pubExp, modulus: modulus)
        return CryptoUtils.hexToData(c.toHex(minLength: 256))
    }

    private static func randomIMEI() -> String {
        let digits = (0..<14).map { _ in Int.random(in: 0...9) }
        var sum = 0
        for (i, d) in digits.enumerated() {
            if i % 2 == 1 {
                var t = d * 2
                if t > 9 { t -= 9 }
                sum += t
            } else {
                sum += d
            }
        }
        let check = (10 - (sum % 10)) % 10
        return digits.map(String.init).joined() + String(check)
    }

    private static func randomBeacon() -> String {
        let df = DateFormatter()
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-01"
        let stamp = df.string(from: Date())
        let r1 = Int.random(in: 100000...999999)
        let r2 = Int.random(in: 100000000...999999999)
        let tsSet: Set<Int> = [1, 2, 13, 14, 17, 18, 21, 22, 25, 26, 29, 30, 33, 34, 37, 38]
        var parts: [String] = []
        for i in 1...40 {
            if tsSet.contains(i) {
                parts.append("k\(i):\(stamp)\(r1).\(r2)")
            } else if i == 3 {
                parts.append("k3:0000000000000000")
            } else if i == 4 {
                parts.append("k4:\(randomString(len: 16, from: Array("123456789abcdef")))")
            } else {
                parts.append("k\(i):\(Int.random(in: 0...9999))")
            }
        }
        return parts.joined(separator: ";") + ";"
    }

    static func registerQimei() -> String {
        let cryptKey = randomString(len: 16, from: hexChars)
        let nonce = randomString(len: 16, from: hexChars)
        let ts = Int(Date().timeIntervalSince1970)
        guard let rsaBytes = rsaPKCS1(cryptKey) else { return "" }
        let keyB64 = rsaBytes.base64EncodedString()
        let androidId = randomString(len: 16, from: hexChars)
        let oz = aesB64(androidId, key: deviceTokenKey, iv: deviceTokenIV)
        let oo = aesB64("V2408A", key: deviceTokenKey, iv: deviceTokenIV)
        let df = DateFormatter()
        df.timeZone = TimeZone(secondsFromGMT: 0)
        df.dateFormat = "yyyy-MM-dd HH:mm:ss"
        let uptimes = df.string(from: Date().addingTimeInterval(-Double(Int.random(in: 0...14400))))
        let reservedObj: [String: String] = [
            "harmony": "0", "clone": "0", "containe": "",
            "oz": oz, "oo": oo, "kelong": "0", "ip": "192.168.1.2",
            "uptimes": uptimes, "multiUser": "0",
            "bod": "sun", "brd": "vivo", "dv": "PD2408", "firstLevel": "35",
            "manufact": "vivo", "name": "V2408A", "host": "comdg01150014",
            "kernel": "Linux localhost 6.6.89-android15-8-g1f71897ac249-abogki467805059-4k #1 SMP PREEMPT Thu Dec 11 01:56:00 UTC 2025 aarch64",
            "pre": "0", "av": appVersion, "ch": ""
        ]
        guard let reservedData = try? JSONSerialization.data(withJSONObject: reservedObj),
              let reservedStr = String(data: reservedData, encoding: .utf8) else { return "" }
        let payloadObj: [String: Any] = [
            "androidId": androidId,
            "platformId": 1,
            "appKey": appKey,
            "appVersion": appVersion,
            "beaconIdSrc": randomBeacon(),
            "brand": "vivo",
            "channelId": "10003505",
            "cid": "",
            "imei": randomIMEI(),
            "imsi": "",
            "mac": "",
            "model": "V2408A",
            "networkType": "wifi",
            "oaid": "",
            "osVersion": "Android 15,level 35",
            "qimei": "",
            "qimei36": "",
            "sdkVersion": sdkVersion,
            "targetSdkVersion": "30",
            "audit": "",
            "userId": "{}",
            "packageId": "com.tencent.qqmusic",
            "deviceType": "Phone",
            "sdkName": "",
            "reserved": reservedStr
        ]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadObj),
              let keyData = cryptKey.data(using: .utf8),
              let enc = CryptoUtils.aes128CBCEncrypt(data: payloadData, key: keyData, iv: keyData) else {
            return ""
        }
        let paramsB64 = enc.base64EncodedString()
        let extra = "{\"appKey\":\"\(appKey)\"}"
        let sign = CryptoUtils.md5Hex(keyB64 + paramsB64 + "\(ts * 1000)" + nonce + secret + extra)
        let hsign = CryptoUtils.md5Hex(proxySignSalt + "\(ts)")

        let reqObj: [String: Any] = [
            "app": 0,
            "os": 1,
            "qimeiParams": [
                "key": keyB64,
                "params": paramsB64,
                "time": "\(ts)",
                "nonce": nonce,
                "sign": sign,
                "extra": extra
            ]
        ]
        guard let reqData = try? JSONSerialization.data(withJSONObject: reqObj) else { return "" }
        let headers = [
            "Host": "api.tencentmusic.com",
            "method": "GetQimei",
            "service": "trpc.tme_datasvr.qimeiproxy.QimeiProxy",
            "appid": proxyAppID,
            "sign": hsign,
            "user-agent": "QQMusic",
            "timestamp": "\(ts)",
            "Content-Type": "application/json"
        ]
        let resp = HTTPClient.syncRequest(url: proxyURL, method: "POST", body: reqData, headers: headers, timeout: 15)
        guard resp.ok,
              let root = try? JSONSerialization.jsonObject(with: resp.data) as? [String: Any],
              let innerStr = root["data"] as? String,
              let innerData = innerStr.data(using: .utf8),
              let mid = try? JSONSerialization.jsonObject(with: innerData) as? [String: Any] else {
            return ""
        }
        if let d = mid["data"] as? [String: Any], let q = d["q36"] as? String {
            return q
        }
        return (mid["q36"] as? String) ?? ""
    }
}
