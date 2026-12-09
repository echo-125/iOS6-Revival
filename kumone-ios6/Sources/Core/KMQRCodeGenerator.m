#import "KMQRCodeGenerator.h"

#include <stdint.h>
#include <stdlib.h>
#include <string.h>

// ISO/IEC 18004 Version 1..10 Error Correction Level M parameters.
// Ref: QR Code specification Table 7 / Table 9.
typedef struct {
	uint8_t version;
	uint8_t size;          // 17 + 4 * version
	uint16_t totalDataBytes;
	uint8_t ecBytesPerBlock;
	uint8_t group1Blocks;
	uint8_t group1DataBytes;
	uint8_t group2Blocks;
	uint8_t group2DataBytes;
} KMQRVersionSpec;

static const KMQRVersionSpec kQRSpecs[10] = {
	{ 1, 21,  16, 10, 1, 16, 0,  0 }, // capacity: 14 bytes (8-bit len)
	{ 2, 25,  28, 16, 1, 28, 0,  0 }, // capacity: 26 bytes
	{ 3, 29,  44, 26, 1, 44, 0,  0 }, // capacity: 42 bytes
	{ 4, 33,  64, 18, 2, 32, 0,  0 }, // capacity: 62 bytes
	{ 5, 37,  86, 24, 2, 43, 0,  0 }, // capacity: 84 bytes
	{ 6, 41, 108, 16, 4, 27, 0,  0 }, // capacity: 106 bytes
	{ 7, 45, 124, 18, 4, 31, 0,  0 }, // capacity: 122 bytes
	{ 8, 49, 154, 22, 2, 38, 2, 39 }, // capacity: 152 bytes
	{ 9, 53, 182, 22, 3, 36, 2, 37 }, // capacity: 180 bytes
	{10, 57, 216, 26, 4, 43, 1, 44 }, // capacity: 213 bytes (16-bit len)
};

// Alignment pattern center coordinates for versions 1..10 (terminated by 0).
static const uint8_t kAlignCenters[10][4] = {
	{ 0,  0,  0, 0 }, // v1: none
	{ 6, 18,  0, 0 }, // v2
	{ 6, 22,  0, 0 }, // v3
	{ 6, 26,  0, 0 }, // v4
	{ 6, 30,  0, 0 }, // v5
	{ 6, 34,  0, 0 }, // v6
	{ 6, 22, 38, 0 }, // v7
	{ 6, 24, 42, 0 }, // v8
	{ 6, 26, 46, 0 }, // v9
	{ 6, 28, 50, 0 }, // v10
};

#define KM_QR_MAX_SIZE 57

static uint8_t gf_mul(uint8_t x, uint8_t y) {
	uint8_t r = 0;
	for (int i = 0; i < 8; i++) {
		if (y & 1) {
			r ^= x;
		}
		uint8_t hi = (uint8_t)(x & 0x80);
		x <<= 1;
		if (hi) {
			x ^= 0x1D; // 0x11D mod 256
		}
		y >>= 1;
	}
	return r;
}

static void rs_compute_ec(const uint8_t *data, size_t data_len, uint8_t ec_len, uint8_t *out_ec) {
	// Generator polynomial degree ec_len (max 26):
	// poly[k] = coeff of x^(deg - k), poly[0] = 1.
	uint8_t poly[32];
	memset(poly, 0, sizeof(poly));
	poly[0] = 1;
	uint8_t root = 1;
	for (uint8_t i = 0; i < ec_len; i++) {
		for (int k = (int)i + 1; k >= 1; k--) {
			poly[k] = poly[k] ^ gf_mul(poly[k - 1], root);
		}
		root = gf_mul(root, 2);
	}

	memset(out_ec, 0, ec_len);
	for (size_t i = 0; i < data_len; i++) {
		uint8_t factor = data[i] ^ out_ec[0];
		memmove(out_ec, out_ec + 1, ec_len - 1);
		out_ec[ec_len - 1] = 0;
		for (uint8_t j = 0; j < ec_len; j++) {
			out_ec[j] ^= gf_mul(poly[j + 1], factor);
		}
	}
}

typedef struct {
	uint8_t modules[KM_QR_MAX_SIZE][KM_QR_MAX_SIZE]; // 0 = white, 1 = black
	uint8_t isFunc[KM_QR_MAX_SIZE][KM_QR_MAX_SIZE];  // 1 = function pattern
	int size;
} KMQRGrid;

static void grid_set_func(KMQRGrid *g, int r, int c, uint8_t black) {
	if (r >= 0 && r < g->size && c >= 0 && c < g->size) {
		g->modules[r][c] = black ? 1 : 0;
		g->isFunc[r][c] = 1;
	}
}

static void draw_finder(KMQRGrid *g, int top, int left) {
	for (int dr = -1; dr <= 7; dr++) {
		for (int dc = -1; dc <= 7; dc++) {
			int r = top + dr;
			int c = left + dc;
			if (r < 0 || r >= g->size || c < 0 || c >= g->size) {
				continue;
			}
			uint8_t black = 0;
			if (dr >= 0 && dr <= 6 && dc >= 0 && dc <= 6) {
				int dist = abs(dr - 3);
				int dcAbs = abs(dc - 3);
				if (dcAbs > dist) {
					dist = dcAbs;
				}
				black = (dist != 2) ? 1 : 0;
			}
			grid_set_func(g, r, c, black);
		}
	}
}

static void draw_alignment(KMQRGrid *g, int cr, int cc) {
	for (int dr = -2; dr <= 2; dr++) {
		for (int dc = -2; dc <= 2; dc++) {
			int dist = abs(dr);
			int dcAbs = abs(dc);
			if (dcAbs > dist) {
				dist = dcAbs;
			}
			grid_set_func(g, cr + dr, cc + dc, (dist != 1) ? 1 : 0);
		}
	}
}

static void draw_format_bits(KMQRGrid *g, int mask) {
	// EC Level M = 00 (0). Format data = (0 << 3) | mask = mask.
	uint32_t data = (uint32_t)mask;
	uint32_t rem = data << 10;
	for (int i = 4; i >= 0; i--) {
		if ((rem >> (i + 10)) & 1) {
			rem ^= (0x537U << i);
		}
	}
	uint32_t bits = ((data << 10) | rem) ^ 0x5412U;

	for (int i = 0; i <= 5; i++) {
		grid_set_func(g, 8, i, (bits >> (14 - i)) & 1);
	}
	grid_set_func(g, 8, 7, (bits >> 8) & 1);
	grid_set_func(g, 8, 8, (bits >> 7) & 1);
	grid_set_func(g, 7, 8, (bits >> 6) & 1);
	for (int i = 9; i < 15; i++) {
		grid_set_func(g, 14 - i, 8, (bits >> (14 - i)) & 1);
	}

	for (int i = 0; i < 8; i++) {
		grid_set_func(g, 8, g->size - 1 - i, (bits >> i) & 1);
	}
	for (int i = 8; i < 15; i++) {
		grid_set_func(g, g->size - 15 + i, 8, (bits >> i) & 1);
	}
	grid_set_func(g, g->size - 8, 8, 1); // dark module
}

static void draw_version_bits(KMQRGrid *g, int version) {
	if (version < 7) {
		return;
	}
	uint32_t rem = (uint32_t)version << 12;
	for (int i = 5; i >= 0; i--) {
		if ((rem >> (i + 12)) & 1) {
			rem ^= (0x1F25U << i);
		}
	}
	uint32_t bits = ((uint32_t)version << 12) | rem;
	for (int i = 0; i < 18; i++) {
		uint8_t bit = (bits >> i) & 1;
		int a = g->size - 11 + (i % 3);
		int b = i / 3;
		grid_set_func(g, a, b, bit);
		grid_set_func(g, b, a, bit);
	}
}

static void draw_function_patterns(KMQRGrid *g, int version) {
	memset(g, 0, sizeof(*g));
	g->size = 17 + 4 * version;

	// Timing patterns first (so finders overwrite cleanly if needed)
	for (int i = 0; i < g->size; i++) {
		uint8_t bit = (i % 2 == 0) ? 1 : 0;
		grid_set_func(g, 6, i, bit);
		grid_set_func(g, i, 6, bit);
	}

	// Finders
	draw_finder(g, 0, 0);
	draw_finder(g, 0, g->size - 7);
	draw_finder(g, g->size - 7, 0);

	// Alignment patterns
	const uint8_t *centers = kAlignCenters[version - 1];
	int numCenters = 0;
	while (numCenters < 4 && centers[numCenters] != 0) {
		numCenters++;
	}
	for (int i = 0; i < numCenters; i++) {
		for (int j = 0; j < numCenters; j++) {
			if ((i == 0 && j == 0) ||
				(i == 0 && j == numCenters - 1) ||
				(i == numCenters - 1 && j == 0)) {
				continue;
			}
			draw_alignment(g, centers[i], centers[j]);
		}
	}

	// Reserve format & version areas before placing data codewords.
	draw_format_bits(g, 0);
	draw_version_bits(g, version);
}

static int mask_predicate(int mask, int r, int c) {
	switch (mask) {
		case 0: return ((r + c) % 2) == 0;
		case 1: return (r % 2) == 0;
		case 2: return (c % 3) == 0;
		case 3: return ((r + c) % 3) == 0;
		case 4: return ((r / 2 + c / 3) % 2) == 0;
		case 5: return ((r * c) % 2 + (r * c) % 3) == 0;
		case 6: return (((r * c) % 2 + (r * c) % 3) % 2) == 0;
		case 7: return (((r + c) % 2 + (r * c) % 3) % 2) == 0;
		default: return 0;
	}
}

static int penalty_score(const KMQRGrid *g) {
	int penalty = 0;
	int n = g->size;

	// Rule 1: 5+ consecutive same-color modules in row or column.
	for (int r = 0; r < n; r++) {
		int runColor = g->modules[r][0];
		int runLen = 1;
		for (int c = 1; c < n; c++) {
			if (g->modules[r][c] == runColor) {
				runLen++;
			} else {
				if (runLen >= 5) penalty += 3 + (runLen - 5);
				runColor = g->modules[r][c];
				runLen = 1;
			}
		}
		if (runLen >= 5) penalty += 3 + (runLen - 5);
	}
	for (int c = 0; c < n; c++) {
		int runColor = g->modules[0][c];
		int runLen = 1;
		for (int r = 1; r < n; r++) {
			if (g->modules[r][c] == runColor) {
				runLen++;
			} else {
				if (runLen >= 5) penalty += 3 + (runLen - 5);
				runColor = g->modules[r][c];
				runLen = 1;
			}
		}
		if (runLen >= 5) penalty += 3 + (runLen - 5);
	}

	// Rule 2: 2x2 blocks of same color.
	for (int r = 0; r < n - 1; r++) {
		for (int c = 0; c < n - 1; c++) {
			uint8_t v = g->modules[r][c];
			if (v == g->modules[r][c + 1] &&
				v == g->modules[r + 1][c] &&
				v == g->modules[r + 1][c + 1]) {
				penalty += 3;
			}
		}
	}

	// Rule 3: 1:1:3:1:1 finder-like patterns in rows/cols.
	for (int r = 0; r < n; r++) {
		for (int c = 0; c <= n - 11; c++) {
			const uint8_t *m = &g->modules[r][c];
			if ((m[0]==1 && m[1]==0 && m[2]==1 && m[3]==1 && m[4]==1 && m[5]==0 && m[6]==1 && m[7]==0 && m[8]==0 && m[9]==0 && m[10]==0) ||
				(m[0]==0 && m[1]==0 && m[2]==0 && m[3]==0 && m[4]==1 && m[5]==0 && m[6]==1 && m[7]==1 && m[8]==1 && m[9]==0 && m[10]==1)) {
				penalty += 40;
			}
		}
	}
	for (int c = 0; c < n; c++) {
		for (int r = 0; r <= n - 11; r++) {
			if ((g->modules[r][c]==1 && g->modules[r+1][c]==0 && g->modules[r+2][c]==1 && g->modules[r+3][c]==1 && g->modules[r+4][c]==1 && g->modules[r+5][c]==0 && g->modules[r+6][c]==1 && g->modules[r+7][c]==0 && g->modules[r+8][c]==0 && g->modules[r+9][c]==0 && g->modules[r+10][c]==0) ||
				(g->modules[r][c]==0 && g->modules[r+1][c]==0 && g->modules[r+2][c]==0 && g->modules[r+3][c]==0 && g->modules[r+4][c]==1 && g->modules[r+5][c]==0 && g->modules[r+6][c]==1 && g->modules[r+7][c]==1 && g->modules[r+8][c]==1 && g->modules[r+9][c]==0 && g->modules[r+10][c]==1)) {
				penalty += 40;
			}
		}
	}

	// Rule 4: dark/total ratio deviation from 50%.
	int dark = 0;
	for (int r = 0; r < n; r++) {
		for (int c = 0; c < n; c++) {
			dark += g->modules[r][c];
		}
	}
	int total = n * n;
	int k = abs(dark * 20 - 10 * total) / total;
	penalty += k * 10;
	return penalty;
}

static BOOL encode_qr(const uint8_t *bytes, size_t len, KMQRGrid *outGrid) {
	if (len == 0 || len > 213) {
		return NO;
	}
	const KMQRVersionSpec *spec = NULL;
	for (int i = 0; i < 10; i++) {
		int lenBits = (kQRSpecs[i].version >= 10) ? 16 : 8;
		size_t headerBits = 4 + (size_t)lenBits;
		size_t availBytes = kQRSpecs[i].totalDataBytes;
		if (headerBits + len * 8 <= availBytes * 8) {
			spec = &kQRSpecs[i];
			break;
		}
	}
	if (spec == NULL) {
		return NO;
	}

	uint8_t dataBytes[256];
	memset(dataBytes, 0, sizeof(dataBytes));
	size_t bitPos = 0;

	// Helper macro to append `n` bits of `val` MSB-first.
	#define APPEND_BITS(val, n) do { \
		uint32_t _v = (uint32_t)(val); \
		for (int _b = (n) - 1; _b >= 0; _b--) { \
			if ((_v >> _b) & 1U) { \
				dataBytes[bitPos >> 3] |= (uint8_t)(1U << (7 - (bitPos & 7))); \
			} \
			bitPos++; \
		} \
	} while (0)

	APPEND_BITS(0x4, 4); // Byte mode
	int lenBits = (spec->version >= 10) ? 16 : 8;
	APPEND_BITS((uint32_t)len, lenBits);
	for (size_t i = 0; i < len; i++) {
		APPEND_BITS(bytes[i], 8);
	}
	size_t maxBits = (size_t)spec->totalDataBytes * 8;
	size_t term = maxBits - bitPos;
	if (term > 4) term = 4;
	APPEND_BITS(0, (int)term);
	while (bitPos & 7) {
		bitPos++;
	}
	size_t bytePos = bitPos >> 3;
	uint8_t pad = 0xEC;
	while (bytePos < spec->totalDataBytes) {
		dataBytes[bytePos++] = pad;
		pad = (pad == 0xEC) ? 0x11 : 0xEC;
	}
	#undef APPEND_BITS

	// Split into blocks and compute RS EC codewords.
	int totalBlocks = spec->group1Blocks + spec->group2Blocks;
	uint8_t blockData[8][64];
	uint8_t blockDataLen[8];
	uint8_t blockEC[8][32];

	size_t offset = 0;
	for (int b = 0; b < totalBlocks; b++) {
		uint8_t dLen = (b < spec->group1Blocks) ? spec->group1DataBytes : spec->group2DataBytes;
		blockDataLen[b] = dLen;
		memcpy(blockData[b], dataBytes + offset, dLen);
		offset += dLen;
		rs_compute_ec(blockData[b], dLen, spec->ecBytesPerBlock, blockEC[b]);
	}

	// Interleave data then EC codewords.
	uint8_t finalCodewords[350];
	size_t finalLen = 0;
	uint8_t maxDataLen = spec->group2Blocks > 0 ? spec->group2DataBytes : spec->group1DataBytes;
	for (uint8_t col = 0; col < maxDataLen; col++) {
		for (int b = 0; b < totalBlocks; b++) {
			if (col < blockDataLen[b]) {
				finalCodewords[finalLen++] = blockData[b][col];
			}
		}
	}
	for (uint8_t col = 0; col < spec->ecBytesPerBlock; col++) {
		for (int b = 0; b < totalBlocks; b++) {
			finalCodewords[finalLen++] = blockEC[b][col];
		}
	}

	// Place codewords into unmasked grid.
	KMQRGrid base;
	draw_function_patterns(&base, spec->version);

	size_t bitIdx = 0;
	size_t totalBits = finalLen * 8;
	int dir = -1; // up
	for (int right = base.size - 1; right >= 1; right -= 2) {
		if (right == 6) {
			right = 5; // skip vertical timing column
		}
		for (int vert = 0; vert < base.size; vert++) {
			int r = (dir < 0) ? (base.size - 1 - vert) : vert;
			for (int j = 0; j < 2; j++) {
				int c = right - j;
				if (!base.isFunc[r][c]) {
					uint8_t bit = 0;
					if (bitIdx < totalBits) {
						bit = (finalCodewords[bitIdx >> 3] >> (7 - (bitIdx & 7))) & 1;
						bitIdx++;
					}
					base.modules[r][c] = bit;
				}
			}
		}
		dir = -dir;
	}

	// Pick best mask.
	int bestScore = 0x7FFFFFFF;
	for (int m = 0; m < 8; m++) {
		KMQRGrid cand = base;
		for (int r = 0; r < cand.size; r++) {
			for (int c = 0; c < cand.size; c++) {
				if (!cand.isFunc[r][c] && mask_predicate(m, r, c)) {
					cand.modules[r][c] ^= 1;
				}
			}
		}
		draw_format_bits(&cand, m);
		int score = penalty_score(&cand);
		if (score < bestScore) {
			bestScore = score;
			*outGrid = cand;
		}
	}
	return YES;
}

@implementation KMQRCodeGenerator

+ (UIImage *)qrImageForString:(NSString *)text pixelSize:(CGFloat)pixelSize {
	if ([text length] == 0 || pixelSize <= 0.0) {
		return nil;
	}
	NSData *utf8 = [text dataUsingEncoding:NSUTF8StringEncoding];
	if ([utf8 length] == 0) {
		return nil;
	}

	KMQRGrid grid;
	memset(&grid, 0, sizeof(grid));
	if (!encode_qr((const uint8_t *)[utf8 bytes], [utf8 length], &grid)) {
		return nil;
	}

	// Quiet zone of 2 modules on each side keeps the 200x200 image crisp and scannable.
	int border = 2;
	int totalModules = grid.size + border * 2;
	int imgPx = (int)pixelSize;
	if (imgPx < totalModules) {
		imgPx = totalModules;
	}

	// Allocate opaque 32-bit RGBA buffer filled white.
	size_t bytesPerRow = (size_t)imgPx * 4;
	uint8_t *pixels = (uint8_t *)malloc((size_t)imgPx * bytesPerRow);
	if (pixels == NULL) {
		return nil;
	}
	memset(pixels, 0xFF, (size_t)imgPx * bytesPerRow);

	// Nearest-neighbor module mapping: exact pure black/white, zero anti-aliasing.
	int cellPx = imgPx / totalModules;
	if (cellPx < 1) {
		cellPx = 1;
	}
	int drawnSize = cellPx * totalModules;
	int pad = (imgPx - drawnSize) / 2;

	for (int r = 0; r < grid.size; r++) {
		for (int c = 0; c < grid.size; c++) {
			if (grid.modules[r][c] == 0) {
				continue;
			}
			int x0 = pad + (c + border) * cellPx;
			int y0 = pad + (r + border) * cellPx;
			for (int py = y0; py < y0 + cellPx && py < imgPx; py++) {
				uint8_t *rowPtr = pixels + (size_t)py * bytesPerRow;
				for (int px = x0; px < x0 + cellPx && px < imgPx; px++) {
					uint8_t *p = rowPtr + (size_t)px * 4;
					p[0] = 0;
					p[1] = 0;
					p[2] = 0;
					p[3] = 255;
				}
			}
		}
	}

	CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(pixels,
											 (size_t)imgPx,
											 (size_t)imgPx,
											 8,
											 bytesPerRow,
											 colorSpace,
											 kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(colorSpace);
	if (ctx == NULL) {
		free(pixels);
		return nil;
	}
	CGImageRef cgImg = CGBitmapContextCreateImage(ctx);
	CGContextRelease(ctx);
	free(pixels);
	if (cgImg == NULL) {
		return nil;
	}
	UIImage *image = [UIImage imageWithCGImage:cgImg scale:1.0 orientation:UIImageOrientationUp];
	CGImageRelease(cgImg);
	return image;
}

+ (NSUInteger)darkPixelCountInImage:(UIImage *)image totalPixels:(NSUInteger *)totalOut {
	if (image == nil) {
		if (totalOut) *totalOut = 0;
		return 0;
	}
	CGImageRef cgImg = [image CGImage];
	if (cgImg == NULL) {
		if (totalOut) *totalOut = 0;
		return 0;
	}
	size_t w = CGImageGetWidth(cgImg);
	size_t h = CGImageGetHeight(cgImg);
	if (w == 0 || h == 0) {
		if (totalOut) *totalOut = 0;
		return 0;
	}
	size_t bytesPerRow = w * 4;
	uint8_t *buf = (uint8_t *)calloc(h, bytesPerRow);
	if (buf == NULL) {
		if (totalOut) *totalOut = 0;
		return 0;
	}
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGContextRef ctx = CGBitmapContextCreate(buf, w, h, 8, bytesPerRow, cs,
											 kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(cs);
	if (ctx != NULL) {
		CGContextDrawImage(ctx, CGRectMake(0, 0, (CGFloat)w, (CGFloat)h), cgImg);
		CGContextRelease(ctx);
	}
	NSUInteger dark = 0;
	NSUInteger total = (NSUInteger)(w * h);
	for (NSUInteger i = 0; i < total; i++) {
		if (buf[i * 4] < 128) {
			dark++;
		}
	}
	free(buf);
	if (totalOut) {
		*totalOut = total;
	}
	return dark;
}

@end
