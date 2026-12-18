#import "PPImageCache.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPQueryCodec.h"
#import <ImageIO/ImageIO.h>

static UIImage *PPImageDecodeBitmap(NSData *data, NSInteger width, NSInteger height) {
    if ([data length] == 0) return nil;
    (void)width; (void)height;
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (source == NULL) return [UIImage imageWithData:data];
    CGImageRef thumbnail = CGImageSourceCreateImageAtIndex(source, 0, NULL);
    CFRelease(source);
    if (thumbnail == NULL) return [UIImage imageWithData:data];
    size_t w = CGImageGetWidth(thumbnail);
    size_t h = CGImageGetHeight(thumbnail);
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(NULL, w, h, 8, w * 4, space,
        kCGImageAlphaNoneSkipLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (context == NULL) {
        UIImage *fallback = [UIImage imageWithCGImage:thumbnail];
        CGImageRelease(thumbnail);
        return fallback;
    }
    CGContextDrawImage(context, CGRectMake(0.0, 0.0, w, h), thumbnail);
    CGImageRef decoded = CGBitmapContextCreateImage(context);
    CGContextRelease(context);
    CGImageRelease(thumbnail);
    UIImage *image = decoded != NULL ? [UIImage imageWithCGImage:decoded] : nil;
    if (decoded != NULL) CGImageRelease(decoded);
    return image;
}

static NSString *PPImageHeaderValue(NSDictionary *headers, NSString *name) {
    for (NSString *key in headers) {
        if ([key caseInsensitiveCompare:name] == NSOrderedSame) return [headers objectForKey:key];
    }
    return nil;
}

@interface PPImageFetchResult ()
@property (nonatomic, copy, readwrite) NSString *sourceURL;
@property (nonatomic, copy, readwrite) NSString *normalizedURL;
@property (nonatomic, assign, readwrite) NSInteger httpStatus;
@property (nonatomic, copy, readwrite) NSString *contentType;
@property (nonatomic, assign, readwrite) NSUInteger byteLength;
@property (nonatomic, assign, readwrite) BOOL jpegMagicOK;
@property (nonatomic, strong, readwrite) UIImage *image;
@property (nonatomic, assign, readwrite) NSTimeInterval decodeMilliseconds;
@property (nonatomic, assign, readwrite) BOOL memoryCacheHit;
@property (nonatomic, assign, readwrite) BOOL diskCacheHit;
@end
@implementation PPImageFetchResult
@end

@interface PPImageCache () {
    NSLock *_lock;
    NSMutableDictionary *_memoryCache;
    NSMutableDictionary *_memoryCosts;
    NSMutableArray *_memoryOrder;
    NSMutableDictionary *_avatarMemoryCache;
}
- (NSString *)imageCacheDirectory;
- (void)storeImage:(UIImage *)image cost:(NSUInteger)cost forURLString:(NSString *)urlString;
@end

@implementation PPImageCache

+ (instancetype)sharedCache {
    static PPImageCache *sharedCache = nil;
    if (sharedCache == nil) sharedCache = [[PPImageCache alloc] init];
    return sharedCache;
}

+ (NSString *)normalizedJPEGURLString:(NSString *)sourceURL width:(NSInteger)width height:(NSInteger)height {
    if (![sourceURL isKindOfClass:[NSString class]] || [sourceURL length] == 0) return nil;
    NSString *url = [sourceURL stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([url hasPrefix:@"//"]) url = [@"https:" stringByAppendingString:url];
    else if ([url hasPrefix:@"http://"]) url = [@"https://" stringByAppendingString:[url substringFromIndex:7]];
    else if (![url hasPrefix:@"https://"]) url = [@"https://" stringByAppendingString:url];
    NSRange query = [url rangeOfString:@"?"];
    if (query.location != NSNotFound) url = [url substringToIndex:query.location];
    NSRange fragment = [url rangeOfString:@"#"];
    if (fragment.location != NSNotFound) url = [url substringToIndex:fragment.location];
    NSRange suffix = [url rangeOfString:@"@"];
    if (suffix.location != NSNotFound) url = [url substringToIndex:suffix.location];
    NSInteger w = width > 0 ? width : 320;
    NSInteger h = height > 0 ? height : 200;
    if (height <= 0) {
        return [url stringByAppendingFormat:@"@%ldw.jpg", (long)w];
    }
    if (w <= 320) return [url stringByAppendingFormat:@"@%ldw_%ldh_1c_75q.jpg", (long)w, (long)h];
    return [url stringByAppendingFormat:@"@%ldw_%ldh_1c.jpg", (long)w, (long)h];
}

- (id)init {
    self = [super init];
    if (self) {
        _lock = [[NSLock alloc] init];
        _memoryCache = [[NSMutableDictionary alloc] init];
        _memoryCosts = [[NSMutableDictionary alloc] init];
        _memoryOrder = [[NSMutableArray alloc] init];
        _maxMemoryBytes = 10 * 1024 * 1024;
        _maxMemoryCount = 80;
        // v1.2.0 factory default: 128 MB image disk cache.
        _maxDiskBytes = 128ULL * 1024ULL * 1024ULL;
        _avatarMemoryCache = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (NSString *)imageCacheDirectory {
    NSArray *directories = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
    if ([directories count] == 0) return nil;
    return [[directories objectAtIndex:0] stringByAppendingPathComponent:@"PPImageCache"];
}

- (unsigned long long)currentDiskUsageBytes {
    NSString *directory = [self imageCacheDirectory];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:directory];
    unsigned long long total = 0;
    for (NSString *relative in enumerator) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:[directory stringByAppendingPathComponent:relative] error:NULL];
        if ([[attrs objectForKey:NSFileType] isEqualToString:NSFileTypeRegular]) total += [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
    }
    return total;
}

- (NSUInteger)currentMemoryUsageBytes {
    NSUInteger total = 0;
    [_lock lock];
    for (NSNumber *value in [_memoryCosts allValues]) total += [value unsignedIntegerValue];
    [_lock unlock];
    return total;
}

- (void)evictDiskCacheIfNeeded {
    NSString *directory = [self imageCacheDirectory];
    unsigned long long limit = _maxDiskBytes > 0 ? _maxDiskBytes : 128ULL * 1024ULL * 1024ULL;
    unsigned long long usage = [self currentDiskUsageBytes];
    if (usage <= limit) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:directory error:NULL]) {
        if (![[name pathExtension] isEqualToString:@"jpg"]) continue;
        NSString *full = [directory stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:full error:NULL];
        if (attrs == nil) continue;
        [files addObject:@[[attrs objectForKey:NSFileModificationDate] ?: [NSDate distantPast], full, [attrs objectForKey:NSFileSize] ?: @0]];
    }
    [files sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
    }];
    for (NSArray *entry in files) {
        if (usage <= limit) break;
        unsigned long long size = [[entry objectAtIndex:2] unsignedLongLongValue];
        if ([fm removeItemAtPath:[entry objectAtIndex:1] error:NULL]) {
            usage = (size <= usage) ? usage - size : 0;
        }
    }
}

- (NSString *)diskCachePathForURLString:(NSString *)urlString {
    NSString *directory = [self imageCacheDirectory];
    if ([directory length] == 0 || [urlString length] == 0) return nil;
    return [directory stringByAppendingPathComponent:[PPMD5Hex(urlString) stringByAppendingString:@".jpg"]];
}

- (UIImage *)imageForURLString:(NSString *)urlString {
    if ([urlString length] == 0) return nil;
    [_lock lock];
    UIImage *image = [_memoryCache objectForKey:urlString];
    [_lock unlock];
    return image;
}

- (void)storeImage:(UIImage *)image forURLString:(NSString *)urlString {
    [self storeImage:image cost:0 forURLString:urlString];
}

- (void)storeImage:(UIImage *)image cost:(NSUInteger)cost forURLString:(NSString *)urlString {
    if (image == nil || [urlString length] == 0) return;
    NSUInteger effectiveCost = cost > 0 ? cost : (NSUInteger)(CGImageGetWidth(image.CGImage) * CGImageGetHeight(image.CGImage) * 4);
    [_lock lock];
    if ([_memoryCache objectForKey:urlString] == nil) [_memoryOrder addObject:urlString];
    [_memoryCache setObject:image forKey:urlString];
    [_memoryCosts setObject:@(effectiveCost) forKey:urlString];
    NSUInteger total = 0;
    for (NSNumber *value in [_memoryCosts allValues]) total += [value unsignedIntegerValue];
    while (([_memoryOrder count] > _maxMemoryCount || total > _maxMemoryBytes) && [_memoryOrder count] > 1) {
        NSString *victim = [_memoryOrder objectAtIndex:0];
        NSNumber *costValue = [_memoryCosts objectForKey:victim];
        total -= [costValue unsignedIntegerValue];
        [_memoryOrder removeObjectAtIndex:0];
        [_memoryCache removeObjectForKey:victim];
        [_memoryCosts removeObjectForKey:victim];
    }
    [_lock unlock];
}

- (PPImageFetchResult *)fetchImageFromSourceURL:(NSString *)sourceURL
                                         width:(NSInteger)width
                                        height:(NSInteger)height
                                    forceReload:(BOOL)forceReload
                                         error:(NSError **)error {
    NSString *normalized = [[self class] normalizedJPEGURLString:sourceURL width:width height:height];
    if ([normalized length] == 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.image" code:1 userInfo:@{NSLocalizedDescriptionKey: @"invalid image URL"}];
        return nil;
    }
    PPImageFetchResult *result = [[PPImageFetchResult alloc] init];
    result.sourceURL = sourceURL;
    result.normalizedURL = normalized;

    if (!forceReload) {
        UIImage *cached = [self imageForURLString:normalized];
        if (cached != nil) {
            result.image = cached;
            result.memoryCacheHit = YES;
            result.byteLength = 0;
            return result;
        }
        NSString *diskPath = [self diskCachePathForURLString:normalized];
        NSData *diskData = diskPath != nil ? [NSData dataWithContentsOfFile:diskPath] : nil;
        if ([diskData length] >= 2) {
            NSTimeInterval start = CFAbsoluteTimeGetCurrent();
            UIImage *diskImage = PPImageDecodeBitmap(diskData, width, height);
            result.decodeMilliseconds = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
            if (diskImage != nil) {
                result.image = diskImage;
                result.byteLength = [diskData length];
                result.diskCacheHit = YES;
                result.httpStatus = 0;
                const unsigned char *bytes = (const unsigned char *)[diskData bytes];
                result.jpegMagicOK = (bytes[0] == 0xFF && bytes[1] == 0xD8);
                [self storeImage:diskImage cost:0 forURLString:normalized];
                if (diskPath != nil) (void)[[NSFileManager defaultManager] setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:diskPath error:NULL];
                return result;
            }
        }
    }

    NSDictionary *headers = @{
        @"User-Agent": PPAPIUserAgentWeb,
        @"Accept": @"image/jpeg,image/*;q=0.8",
        @"Accept-Encoding": @"identity"
    };
    NSInteger status = -1;
    NSDictionary *responseHeaders = nil;
    NSError *requestError = nil;
    NSData *data = [[PPNetworkClient sharedClient] GETDataSynchronousURL:normalized headers:headers timeout:30.0 statusCode:&status responseHeaders:&responseHeaders error:&requestError];
    result.httpStatus = status;
    result.contentType = PPImageHeaderValue(responseHeaders, @"Content-Type") ?: @"";
    result.byteLength = [data length];
    if (requestError != nil || status < 200 || status >= 300 || [data length] < 2) {
        if (error != NULL) *error = requestError ?: [NSError errorWithDomain:@"com.piliplus.ios6.image" code:2 userInfo:@{NSLocalizedDescriptionKey: @"image download failed"}];
        return result;
    }
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    result.jpegMagicOK = (bytes[0] == 0xFF && bytes[1] == 0xD8);
    NSTimeInterval decodeStart = CFAbsoluteTimeGetCurrent();
    UIImage *image = PPImageDecodeBitmap(data, width, height);
    result.decodeMilliseconds = (CFAbsoluteTimeGetCurrent() - decodeStart) * 1000.0;
    result.image = image;
    if (image == nil) {
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.image" code:3 userInfo:@{NSLocalizedDescriptionKey: @"UIImage decode failed"}];
        return result;
    }
    NSString *directory = [self imageCacheDirectory];
    if ([directory length] > 0) {
        [[NSFileManager defaultManager] createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
        NSString *diskPath = [self diskCachePathForURLString:normalized];
        if ([diskPath length] > 0) [data writeToFile:diskPath atomically:YES];
        [self evictDiskCacheIfNeeded];
    }
    [self storeImage:image cost:0 forURLString:normalized];
    return result;
}

- (void)clearMemoryCache {
    [_lock lock];
    [_memoryCache removeAllObjects];
    [_memoryCosts removeAllObjects];
    [_memoryOrder removeAllObjects];
    [_avatarMemoryCache removeAllObjects];
    [_lock unlock];
}

#pragma mark - Circular avatar pre-clipping (v1.2.0, audit P2-4)

// Pure CPU bitmap work (runs on the caller's background queue; never touches a
// layer and never uses CoreGraphics clipping paths on screen).
- (UIImage *)circularAvatarFromImage:(UIImage *)image diameter:(CGFloat)diameter {
    if (image == nil || diameter <= 0.0) return image;
    CGFloat side = ceil(diameter * 2.0) / 2.0;
    CGSize target = CGSizeMake(side, side);
    UIGraphicsBeginImageContextWithOptions(target, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) { UIGraphicsEndImageContext(); return image; }
    // Aspect-fill into the square, then clip to an inscribed circle once.
    CGSize src = image.size;
    CGFloat scale = 1.0;
    if (src.width > 0.0 && src.height > 0.0) {
        scale = MAX(side / src.width, side / src.height);
    }
    CGFloat drawW = src.width * scale;
    CGFloat drawH = src.height * scale;
    CGRect drawRect = CGRectMake((side - drawW) / 2.0, (side - drawH) / 2.0, drawW, drawH);
    CGContextAddEllipseInRect(ctx, CGRectMake(0.0, 0.0, side, side));
    CGContextClip(ctx);
    [image drawInRect:drawRect];
    UIImage *round = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return round != nil ? round : image;
}

- (NSString *)avatarCacheKeyForURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    return [NSString stringWithFormat:@"avatar|%.0f|%@", (double)diameter, urlString ?: @""];
}

- (UIImage *)circularAvatarForURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    if ([urlString length] == 0 || diameter <= 0.0) return nil;
    NSString *key = [self avatarCacheKeyForURLString:urlString diameter:diameter];
    [_lock lock];
    UIImage *cached = [_avatarMemoryCache objectForKey:key];
    [_lock unlock];
    if (cached != nil) return cached;
    UIImage *source = [self imageForURLString:urlString];
    if (source == nil) return nil;
    UIImage *round = [self circularAvatarFromImage:source diameter:diameter];
    if (round != nil) {
        [_lock lock];
        if ([_avatarMemoryCache count] > 120) [_avatarMemoryCache removeAllObjects];
        [_avatarMemoryCache setObject:round forKey:key];
        [_lock unlock];
    }
    return round;
}

- (UIImage *)avatarImageForURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    if ([urlString length] == 0) return nil;
    NSInteger side = (NSInteger)ceil(diameter);
    NSInteger fetchSide = side <= 36 ? 96 : 160;
    // Reuse the in-memory source if it is already loaded (avoid a second fetch).
    NSString *normalized = [[self class] normalizedJPEGURLString:urlString width:fetchSide height:fetchSide];
    UIImage *source = [self imageForURLString:normalized];
    if (source == nil) {
        PPImageFetchResult *result = [self fetchImageFromSourceURL:urlString width:fetchSide height:fetchSide forceReload:NO error:NULL];
        source = result.image;
    }
    if (source == nil) return nil;
    NSString *key = [self avatarCacheKeyForURLString:normalized diameter:diameter];
    [_lock lock];
    UIImage *cached = [_avatarMemoryCache objectForKey:key];
    [_lock unlock];
    if (cached != nil) return cached;
    UIImage *round = [self circularAvatarFromImage:source diameter:diameter];
    if (round != nil) {
        [_lock lock];
        if ([_avatarMemoryCache count] > 120) [_avatarMemoryCache removeAllObjects];
        [_avatarMemoryCache setObject:round forKey:key];
        [_lock unlock];
    }
    return round;
}

- (void)clearDiskCache {
    NSString *directory = [self imageCacheDirectory];
    if ([directory length] > 0) [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
}
- (void)setMaxDiskBytes:(unsigned long long)maxDiskBytes {
    _maxDiskBytes = maxDiskBytes;
    [self evictDiskCacheIfNeeded];
}

@end
