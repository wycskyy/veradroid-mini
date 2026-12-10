/* VeraDroid: lz4 for the staging zram of 3.0.35 / 3.10.53 (lzo only there). GPL-2.0.
 * The lz4 code is lib/lz4 of Amazon's linux-4.1.15 (BSD-2-Clause / GPL), compiled into zram.ko with vd_ names.
 * One algorithm per module (Mini uses one zram device); it can only change while the device is not initialised. */
#ifndef VD_LZ4_H
#define VD_LZ4_H
#include <linux/lzo.h>
extern int vd_zram_lz4;		/* 1: lz4 */
extern int vd_lz4_allowed;	/* module parameter vd_lz4: offer lz4 in comp_algorithm at all */
int vd_lz4_compress(const unsigned char *src, size_t src_len, unsigned char *dst, size_t *dst_len, void *wrkmem);
int vd_lz4_decompress_unknownoutputsize(const unsigned char *src, size_t src_len, unsigned char *dest, size_t *dest_len);
#define VD_LZ4_MEM_COMPRESS (4096 * sizeof(unsigned char *))
#define VD_ZWORKMEM (LZO1X_MEM_COMPRESS > VD_LZ4_MEM_COMPRESS ? LZO1X_MEM_COMPRESS : VD_LZ4_MEM_COMPRESS)
static inline int vd_zcompress(const unsigned char *s, size_t sl, unsigned char *d, size_t *dl, void *w)
{
	return vd_zram_lz4 ? vd_lz4_compress(s, sl, d, dl, w) : lzo1x_1_compress(s, sl, d, dl, w);
}
static inline int vd_zdecompress(const unsigned char *s, size_t sl, unsigned char *d, size_t *dl)
{
	return vd_zram_lz4 ? vd_lz4_decompress_unknownoutputsize(s, sl, d, dl) : lzo1x_decompress_safe(s, sl, d, dl);
}
ssize_t vd_comp_algorithm_show(int init_done, char *buf);
ssize_t vd_comp_algorithm_store(int init_done, const char *buf, size_t len);
#endif
