// Match LenoZlib's five public functions, including -2 for a short output buffer.
#include <zlib.h>
#include <stdint.h>
#include <limits.h>
int zl_version(void) { return 1; }
int zl_bound(int n) {
    if (n < 0 || compressBound(n) > INT_MAX - 32) return 0;
    return (int)compressBound(n) + 32;
}
static int transform(int compressing, int level, int bits, const char *src, int n,
                     unsigned char *out, int cap) {
    if (n < 0 || cap < 0 || !out || (!src && n)) return -1;
    z_stream z = {0};
    z.next_in = (Bytef *)src;
    z.avail_in = (uInt)n;
    z.next_out = out;
    z.avail_out = (uInt)cap;
    int rc = compressing ? deflateInit2(&z, level, Z_DEFLATED, bits, 8, Z_DEFAULT_STRATEGY)
                         : inflateInit2(&z, bits);
    if (rc != Z_OK) return -1;
    rc = compressing ? deflate(&z, Z_FINISH) : inflate(&z, Z_FINISH);
    int result = rc == Z_STREAM_END ? (int)z.total_out :
        ((rc == Z_BUF_ERROR || rc == Z_OK) && z.avail_out == 0 ? -2 : -1);
    if (compressing) deflateEnd(&z); else inflateEnd(&z);
    return result;
}
int zl_compress(int l, int w, const char *s, int n, unsigned char *d, int cap) {
    return transform(1, l, w, s, n, d, cap);
}
int zl_decompress(int w, const char *s, int n, unsigned char *d, int cap) {
    return transform(0, 0, w, s, n, d, cap);
}
uint32_t zl_crc32(uint32_t seed, const char *s, int n) {
    return n <= 0 ? seed : (uint32_t)crc32(seed, (const Bytef *)s, (uInt)n);
}
