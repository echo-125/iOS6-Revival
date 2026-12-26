#import "RRImageCache.h"
#import "RRHTTPClient.h"
#import "RRPreferences.h"
#import "RRTheme.h"
#import "RRLogger.h"
#include <CommonCrypto/CommonDigest.h>
#include <ImageIO/ImageIO.h>
#include <string.h>

static const unsigned long long kRRArtworkDiskCapBytes = 15ULL * 1024ULL * 1024ULL;
static const NSUInteger kRRImageMaxDownloadBytes = 2621440; // 2.5 MB sanity cap

static uint16_t RRReadLE16(const uint8_t *p) { return (uint16_t)(p[0] | (p[1] << 8)); }
static uint32_t RRReadLE32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static UIImage *RRThumbnailFromImageDataSource(NSData *data, CGFloat maxPixel) {
    if (!data || [data length] == 0) return nil;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (!src) return nil;
    NSDictionary *opts = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @(MAX(16.0, maxPixel)),
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES
    };
    CGImageRef cg = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)opts);
    CFRelease(src);
    if (!cg) return nil;
    UIImage *img = [UIImage imageWithCGImage:cg scale:1.0 orientation:UIImageOrientationUp];
    CGImageRelease(cg);
    return img;
}

// Wrap an ICO DIB frame into a minimal BMP container so ImageIO can decode it.
static NSData *RRWrapICOBitmapFrame(NSData *dib) {
    if (!dib || [dib length] < 40) return nil;
    const uint8_t *src = (const uint8_t *)dib.bytes;
    uint32_t hdrSize = RRReadLE32(src);
    if (hdrSize < 40 || hdrSize > [dib length]) return nil;
    int32_t rawH = (int32_t)RRReadLE32(src + 8);
    if (rawH <= 0) return nil;
    int32_t realH = rawH / 2;
    uint16_t bpp = RRReadLE16(src + 14);
    uint32_t clrUsed = RRReadLE32(src + 32);
    uint32_t paletteBytes = 0;
    if (bpp <= 8) {
        uint32_t n = clrUsed ? clrUsed : (1u << bpp);
        paletteBytes = n * 4;
    }
    uint32_t pixelOffset = 14 + hdrSize + paletteBytes;
    if (pixelOffset >= 14 + (uint32_t)[dib length]) return nil;
    NSMutableData *out = [NSMutableData dataWithLength:14 + (NSUInteger)[dib length]];
    if (!out) return nil;
    uint8_t *p = (uint8_t *)out.mutableBytes;
    memcpy(p, "BM", 2);
    uint32_t fileSize = (uint32_t)(14 + [dib length]);
    memcpy(p + 2, &fileSize, 4);
    memcpy(p + 10, &pixelOffset, 4);
    memcpy(p + 14, src, [dib length]);
    memcpy(p + 14 + 8, &realH, 4);
    return out;
}

// Returns thumbnail CGImage-backed UIImage from ICO bytes (largest embedded PNG or BMP frame).
static UIImage *RRDecodeICOData(NSData *data, CGFloat maxPixel) {
    if (!data || [data length] < 22) return nil;
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = [data length];
    uint16_t count = RRReadLE16(b + 4);
    if (count == 0 || count > 256) return nil;
    NSInteger bestIdx = -1;
    double bestScore = -1;
    for (uint16_t i = 0; i < count; i++) {
        NSUInteger off = 6 + (NSUInteger)i * 16;
        if (off + 16 > len) break;
        uint8_t wb = b[off];
        uint8_t hb = b[off + 1];
        uint16_t bpp = RRReadLE16(b + off + 6);
        uint32_t bytesInRes = RRReadLE32(b + off + 8);
        uint32_t imgOff = RRReadLE32(b + off + 12);
        if (bytesInRes == 0 || imgOff >= len || imgOff + bytesInRes > len) continue;
        double w = wb ? wb : 256.0;
        double h = hb ? hb : 256.0;
        double score = w * h * 100.0 + bpp;
        if (score > bestScore) {
            bestScore = score;
            bestIdx = i;
        }
    }
    if (bestIdx < 0) return nil;
    const uint8_t *entry = b + 6 + (NSUInteger)bestIdx * 16;
    uint32_t bytesInRes = RRReadLE32(entry + 8);
    uint32_t imgOff = RRReadLE32(entry + 12);
    if (imgOff + bytesInRes > len) return nil;
    NSData *frame = [data subdataWithRange:NSMakeRange(imgOff, bytesInRes)];
    const uint8_t *fb = (const uint8_t *)frame.bytes;
    // Embedded PNG frame
    if ([frame length] >= 8 && fb[0] == 0x89 && fb[1] == 0x50 && fb[2] == 0x4E && fb[3] == 0x47) {
        return RRThumbnailFromImageDataSource(frame, maxPixel);
    }
    // BMP DIB frame wrapped into a minimal BMP file
    NSData *bmp = RRWrapICOBitmapFrame(frame);
    if (bmp) {
        UIImage *img = RRThumbnailFromImageDataSource(bmp, maxPixel);
        if (img) return img;
    }
    return nil;
}

typedef NS_ENUM(NSInteger, RRImageFormat) {
    RRImageFormatUnknown = 0,
    RRImageFormatPNG,
    RRImageFormatJPEG,
    RRImageFormatICO,
    RRImageFormatGIF,
    RRImageFormatUnsupported // SVG / WebP / HTML -> graceful letter badge
};

static RRImageFormat RRDetectImageFormat(NSData *data, NSString *url) {
    if (!data || [data length] < 8) return RRImageFormatUnknown;
    const uint8_t *b = (const uint8_t *)data.bytes;
    NSUInteger len = [data length];
    if (b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E && b[3] == 0x47) return RRImageFormatPNG;
    if (b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) return RRImageFormatJPEG;
    if (b[0] == 0x00 && b[1] == 0x00 && (b[2] == 0x01 || b[2] == 0x02) && b[3] == 0x00) return RRImageFormatICO;
    if (len >= 6 && memcmp(b, "GIF87a", 6) == 0) return RRImageFormatGIF;
    if (len >= 6 && memcmp(b, "GIF89a", 6) == 0) return RRImageFormatGIF;
    if (len >= 12 && memcmp(b, "RIFF", 4) == 0 && memcmp(b + 8, "WEBP", 4) == 0) return RRImageFormatUnsupported;
    // SVG / XML / HTML
    if (b[0] == '<') {
        NSString *head = [[NSString alloc] initWithBytes:b length:MIN((NSUInteger)256, len) encoding:NSISOLatin1StringEncoding];
        NSString *low = [head lowercaseString] ?: @"";
        if ([low rangeOfString:@"<svg"].location != NSNotFound ||
            [low rangeOfString:@"<!doctype html"].location != NSNotFound ||
            [low rangeOfString:@"<html"].location != NSNotFound) {
            return RRImageFormatUnsupported;
        }
    }
    NSString *lowURL = [[url lowercaseString] componentsSeparatedByString:@"?"][0] ?: @"";
    if ([lowURL hasSuffix:@".svg"] || [lowURL hasSuffix:@".webp"]) return RRImageFormatUnsupported;
    return RRImageFormatUnknown;
}

@interface RRImageCache () {
    NSCache *_memCache;
    NSString *_diskDir;
    NSString *_artworkDiskDir;
    dispatch_queue_t _workQueue;
    NSMutableDictionary *_inFlight;
    NSInteger _hitCount;
    NSInteger _decodedCount;
    NSInteger _failedCount;
    NSInteger _httpsDecodedCount;
    NSInteger _icoDecodedCount;
}
@end

@implementation RRImageCache

+ (instancetype)sharedCache {
    static RRImageCache *sCache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sCache = [[RRImageCache alloc] init];
    });
    return sCache;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _memCache = [[NSCache alloc] init];
        _memCache.countLimit = 64;
        _memCache.totalCostLimit = 4 * 1024 * 1024; // 4 MB cap (v1.2 memory budget)
        _diskDir = [RRCachesDir stringByAppendingPathComponent:@"favicons"];
        _artworkDiskDir = [_diskDir stringByAppendingPathComponent:@"artworks"];
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:NULL];
        [fm createDirectoryAtPath:_artworkDiskDir withIntermediateDirectories:YES attributes:nil error:NULL];
        _workQueue = dispatch_queue_create("com.example.retroradio.imgcache", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_workQueue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
        _inFlight = [NSMutableDictionary dictionary];
    }
    return self;
}

- (NSInteger)hitCount { return _hitCount; }
- (NSInteger)decodedCount { return _decodedCount; }
- (NSInteger)failedCount { return _failedCount; }
- (NSInteger)httpsDecodedCount { return _httpsDecodedCount; }
- (NSInteger)icoDecodedCount { return _icoDecodedCount; }
- (NSUInteger)memoryCountLimit { return _memCache.countLimit; }
- (NSUInteger)memoryCostLimit { return _memCache.totalCostLimit; }

- (NSString *)statsSummary {
    return [NSString stringWithFormat:@"hit=%ld decoded=%ld failed=%ld httpsDecoded=%ld ico=%ld",
        (long)_hitCount, (long)_decodedCount, (long)_failedCount, (long)_httpsDecodedCount, (long)_icoDecodedCount];
}

- (NSString *)md5ForString:(NSString *)str {
    const char *c = [str UTF8String];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5(c, (CC_LONG)strlen(c), digest);
    NSMutableString *out = [NSMutableString stringWithCapacity:32];
    for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) [out appendFormat:@"%02x", digest[i]];
    return out;
}

- (NSUInteger)bitmapCostForImage:(UIImage *)img {
    CGImageRef cg = img.CGImage;
    if (!cg) return 4096;
    return CGImageGetWidth(cg) * CGImageGetHeight(cg) * 4;
}

- (void)loadIconForURL:(NSString *)urlString size:(CGFloat)size completion:(void (^)(UIImage *, NSString *))completion {
    CGFloat px = (size >= 100.0) ? 240.0 : 80.0;
    [self loadImageForURL:urlString pixelSize:px artwork:NO completion:completion];
}

- (void)loadArtworkForURL:(NSString *)urlString pixelSize:(CGFloat)pixelSize completion:(void (^)(UIImage *, NSString *))completion {
    [self loadImageForURL:urlString pixelSize:(pixelSize > 0 ? pixelSize : 240.0) artwork:YES completion:completion];
}

- (void)loadImageForURL:(NSString *)urlString
              pixelSize:(CGFloat)pixelSize
                artwork:(BOOL)isArtwork
             completion:(void (^)(UIImage *, NSString *))completion {
    if (!urlString || [urlString length] == 0 || (![urlString hasPrefix:@"http://"] && ![urlString hasPrefix:@"https://"])) {
        if (completion) completion(nil, urlString);
        return;
    }
    // Reject unsupported formats by URL extension up front (graceful letter-badge degradation).
    NSString *lowerPath = [[urlString lowercaseString] componentsSeparatedByString:@"?"][0] ?: @"";
    if ([lowerPath hasSuffix:@".svg"] || [lowerPath hasSuffix:@".webp"]) {
        _failedCount++;
        [[RRLogger sharedLogger] logFormat:@"IMG skip unsupported %@ (%@) %@",
            [lowerPath hasSuffix:@".svg"] ? @"svg" : @"webp", [self statsSummary], urlString];
        if (completion) completion(nil, urlString);
        return;
    }

    CGFloat px = MAX(16.0, pixelSize);
    NSString *hash = [self md5ForString:urlString];
    NSString *memKey = [NSString stringWithFormat:@"%@|%.0f|%d", hash, px, isArtwork ? 1 : 0];
    UIImage *cached = [_memCache objectForKey:memKey];
    if (cached) {
        _hitCount++;
        if (completion) completion(cached, urlString);
        return;
    }

    NSString *dir = isArtwork ? _artworkDiskDir : _diskDir;
    NSString *diskPath = [dir stringByAppendingPathComponent:[NSString stringWithFormat:@"%@_%.0f.png", hash, px]];
    dispatch_async(_workQueue, ^{
        NSData *diskData = [NSData dataWithContentsOfFile:diskPath];
        if (diskData && [diskData length] > 32) {
            UIImage *thumb = [UIImage imageWithData:diskData];
            if (thumb) {
                CGFloat pt = px / 2.0;
                UIImage *baked = [RRTheme bakeRoundedArtwork:thumb size:pt radius:(isArtwork ? 10.0 : (pt >= 50.0 ? 8.0 : 6.0)) glossy:YES];
                if (baked) {
                    self->_hitCount++;
                    [self->_memCache setObject:baked forKey:memKey cost:[self bitmapCostForImage:baked]];
                    [[RRLogger sharedLogger] logFormat:@"IMG disk-hit %@ %@", [self statsSummary], urlString];
                    dispatch_async(dispatch_get_main_queue(), ^{
                        if (completion) completion(baked, urlString);
                    });
                    return;
                }
            }
        }

        // Deduplicate concurrent network fetches for the same key
        BOOL startFetch = NO;
        @synchronized (self->_inFlight) {
            NSMutableArray *cbs = self->_inFlight[memKey];
            if (!cbs) {
                cbs = [NSMutableArray array];
                self->_inFlight[memKey] = cbs;
                startFetch = YES;
            }
            if (completion) [cbs addObject:[completion copy]];
        }
        if (!startFetch) return;

        // 100% via RRHTTPClient (static OpenSSL 3.5 + libcurl): UA + redirects + 8s timeout.
        [[RRHTTPClient sharedClient] GETData:urlString timeout:8.0 completion:^(NSData *data, NSInteger statusCode, NSError *error) {
            if (error || statusCode < 200 || statusCode >= 300 || !data || [data length] < 32 || [data length] > kRRImageMaxDownloadBytes) {
                self->_failedCount++;
                [[RRLogger sharedLogger] logFormat:@"IMG fail status=%ld bytes=%lu %@ host=%@",
                    (long)statusCode, (unsigned long)[data length], [self statsSummary], [[NSURL URLWithString:urlString] host] ?: @"-"];
                [self finishKey:memKey image:nil url:urlString];
                return;
            }
            RRImageFormat fmt = RRDetectImageFormat(data, urlString);
            if (fmt == RRImageFormatUnsupported) {
                self->_failedCount++;
                [[RRLogger sharedLogger] logFormat:@"IMG unsupported-format %@", [self statsSummary]];
                [self finishKey:memKey image:nil url:urlString];
                return;
            }
            dispatch_async(self->_workQueue, ^{
                UIImage *thumb = nil;
                if (fmt == RRImageFormatICO) {
                    thumb = RRDecodeICOData(data, px);
                    if (thumb) self->_icoDecodedCount++;
                } else {
                    thumb = RRThumbnailFromImageDataSource(data, px);
                }
                if (!thumb || thumb.size.width < 8 || thumb.size.height < 8) {
                    self->_failedCount++;
                    [[RRLogger sharedLogger] logFormat:@"IMG decode-fail fmt=%ld %@", (long)fmt, [self statsSummary]];
                    [self finishKey:memKey image:nil url:urlString];
                    return;
                }
                // Persist the downsampled thumbnail (small PNG) for fast disk hits
                NSData *thumbData = UIImagePNGRepresentation(thumb);
                if (thumbData) [thumbData writeToFile:diskPath atomically:YES];
                if (isArtwork) [self enforceArtworkDiskCap];

                CGFloat pt = px / 2.0;
                UIImage *baked = [RRTheme bakeRoundedArtwork:thumb size:pt radius:(isArtwork ? 10.0 : (pt >= 50.0 ? 8.0 : 6.0)) glossy:YES];
                if (baked) {
                    self->_decodedCount++;
                    if ([urlString hasPrefix:@"https://"]) self->_httpsDecodedCount++;
                    [self->_memCache setObject:baked forKey:memKey cost:[self bitmapCostForImage:baked]];
                } else {
                    self->_failedCount++;
                }
                [[RRLogger sharedLogger] logFormat:@"IMG decoded fmt=%ld px=%.0f %@ host=%@",
                    (long)fmt, px, [self statsSummary], [[NSURL URLWithString:urlString] host] ?: @"-"];
                [self finishKey:memKey image:baked url:urlString];
            });
        }];
    });
}

- (void)enforceArtworkDiskCap {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *files = [fm contentsOfDirectoryAtPath:_artworkDiskDir error:NULL];
    if (!files) return;
    NSMutableArray *items = [NSMutableArray array];
    unsigned long long total = 0;
    for (NSString *fn in files) {
        NSString *full = [_artworkDiskDir stringByAppendingPathComponent:fn];
        NSDictionary *attr = [fm attributesOfItemAtPath:full error:NULL];
        if (!attr) continue;
        unsigned long long sz = [attr fileSize];
        total += sz;
        [items addObject:@{@"path": full, @"date": attr[NSFileModificationDate] ?: [NSDate distantPast], @"size": @(sz)}];
    }
    if (total <= kRRArtworkDiskCapBytes) return;
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        return [a[@"date"] compare:b[@"date"]];
    }];
    for (NSDictionary *it in items) {
        if (total <= kRRArtworkDiskCapBytes) break;
        [fm removeItemAtPath:it[@"path"] error:NULL];
        total -= [it[@"size"] unsignedLongLongValue];
    }
}

- (void)finishKey:(NSString *)memKey image:(UIImage *)img url:(NSString *)url {
    NSArray *cbs = nil;
    @synchronized (_inFlight) {
        cbs = [_inFlight[memKey] copy];
        [_inFlight removeObjectForKey:memKey];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^cb)(UIImage *, NSString *) in cbs) {
            cb(img, url);
        }
    });
}

- (void)clearMemoryCache {
    [_memCache removeAllObjects];
}

- (void)clearDiskCache {
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm removeItemAtPath:_diskDir error:NULL];
    // Always recreate directories immediately so subsequent writes never fail silently!
    [fm createDirectoryAtPath:_diskDir withIntermediateDirectories:YES attributes:nil error:NULL];
    [fm createDirectoryAtPath:_artworkDiskDir withIntermediateDirectories:YES attributes:nil error:NULL];
    [self clearMemoryCache];
}

- (unsigned long long)diskCacheBytes {
    NSFileManager *fm = [NSFileManager defaultManager];
    unsigned long long total = 0;
    for (NSString *dir in @[_diskDir, _artworkDiskDir]) {
        NSArray *files = [fm contentsOfDirectoryAtPath:dir error:NULL];
        for (NSString *fn in files) {
            NSDictionary *attr = [fm attributesOfItemAtPath:[dir stringByAppendingPathComponent:fn] error:NULL];
            total += [attr fileSize];
        }
    }
    return total;
}

@end