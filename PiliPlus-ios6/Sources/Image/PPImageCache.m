#import "PPImageCache.h"
#import "PPAPIConstants.h"
#import "PPNetworkClient.h"
#import "PPQueryCodec.h"
#import "LegacyNetworkKit.h"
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

static NSOperationQueue *PPImagePrefetchQueue(void) {
    static NSOperationQueue *queue = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = [[NSOperationQueue alloc] init];
        queue.name = @"com.piliplus.ios6.imageprefetch";
        queue.maxConcurrentOperationCount = 5;
    });
    return queue;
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
@property (nonatomic, strong, readwrite) NSData *rawData;
@property (nonatomic, assign, readwrite) NSTimeInterval decodeMilliseconds;
@property (nonatomic, assign, readwrite) BOOL memoryCacheHit;
@property (nonatomic, assign, readwrite) BOOL diskCacheHit;
@property (nonatomic, assign, readwrite) BOOL needsDiskStore;
@end
@implementation PPImageFetchResult
@end

@interface PPImageCache () {
    NSLock *_lock;
    NSMutableDictionary *_memoryCache;
    NSMutableDictionary *_memoryCosts;
    NSMutableArray *_memoryOrder;
    NSMutableDictionary *_avatarMemoryCache;
    NSUInteger _memoryTotal;
    NSMutableSet *_prefetchKeys;
    NSMutableSet *_inFlightKeys;
    NSMutableDictionary *_inFlightConditions;   // v1.4.1: url -> NSCondition (no busy polling)
    NSTimeInterval _lastDiskEvictAt;
    NSUInteger _prefetchGeneration;
    NSUInteger _diskGeneration;
    dispatch_queue_t _diskIOQueue;
}
- (NSString *)imageCacheDirectory;
- (void)storeImage:(UIImage *)image cost:(NSUInteger)cost forURLString:(NSString *)urlString;
@end

@implementation PPImageCache

+ (instancetype)sharedCache {
    static PPImageCache *sharedCache = nil;
    @synchronized (self) {
        if (sharedCache == nil) sharedCache = [[PPImageCache alloc] init];
    }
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
        _avatarMemoryCache = [[NSMutableDictionary alloc] init];
        _prefetchKeys = [[NSMutableSet alloc] init];
        _inFlightKeys = [[NSMutableSet alloc] init];
        _inFlightConditions = [[NSMutableDictionary alloc] init];
        _lastDiskEvictAt = 0.0;
        _prefetchGeneration = 1;
        _diskGeneration = 1;
        _diskIOQueue = dispatch_queue_create("com.piliplus.ios6.imagediskio", DISPATCH_QUEUE_SERIAL);
        dispatch_set_target_queue(_diskIOQueue, dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0));
        // v1.3.1: aggressive RAM pool (real decoded bitmap bytes). 48 MB holds
        // roughly 250-300 Retina covers/avatars on the 512 MB device.
        _maxMemoryBytes = 48 * 1024 * 1024;
        _maxMemoryCount = 300;
        _maxDiskBytes = 128ULL * 1024ULL * 1024ULL;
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
    [_lock lock];
    NSUInteger total = _memoryTotal;
    [_lock unlock];
    return total;
}

- (void)evictDiskCacheIfNeeded {
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    unsigned long long limit = 0;
    [_lock lock];
    if (now - _lastDiskEvictAt < 2.0) {
        [_lock unlock];
        return;
    }
    _lastDiskEvictAt = now;
    limit = _maxDiskBytes > 0 ? _maxDiskBytes : 128ULL * 1024ULL * 1024ULL;
    [_lock unlock];
    NSString *directory = [self imageCacheDirectory];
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
    if (image != nil && [_memoryOrder containsObject:urlString]) {
        [_memoryOrder removeObject:urlString];
        [_memoryOrder addObject:urlString];
    }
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
    NSNumber *oldCost = [_memoryCosts objectForKey:urlString];
    if (oldCost != nil) {
        NSUInteger old = [oldCost unsignedIntegerValue];
        _memoryTotal = (_memoryTotal >= old) ? (_memoryTotal - old) : 0;
        [_memoryOrder removeObject:urlString];
    }
    // v1.4.1 (review P2-12): a single image larger than the whole pool must not
    // pin itself in memory; the pool is also allowed to drain to zero entries.
    if (effectiveCost > _maxMemoryBytes) {
        [_memoryCache removeObjectForKey:urlString];
        [_memoryCosts removeObjectForKey:urlString];
        [_memoryOrder removeObject:urlString];
        [_lock unlock];
        return;
    }
    [_memoryCache setObject:image forKey:urlString];
    [_memoryCosts setObject:@(effectiveCost) forKey:urlString];
    [_memoryOrder addObject:urlString];
    _memoryTotal += effectiveCost;
    while (([_memoryOrder count] > _maxMemoryCount || _memoryTotal > _maxMemoryBytes) && [_memoryOrder count] > 0) {
        NSString *victim = [_memoryOrder objectAtIndex:0];
        NSNumber *costValue = [_memoryCosts objectForKey:victim];
        NSUInteger vc = costValue != nil ? [costValue unsignedIntegerValue] : 0;
        _memoryTotal = (_memoryTotal >= vc) ? (_memoryTotal - vc) : 0;
        [_memoryOrder removeObjectAtIndex:0];
        [_memoryCache removeObjectForKey:victim];
        [_memoryCosts removeObjectForKey:victim];
    }
    [_lock unlock];
}

- (PPImageFetchResult *)fetchImageDataFromSourceURL:(NSString *)sourceURL
                                         width:(NSInteger)width
                                        height:(NSInteger)height
                                    forceReload:(BOOL)forceReload
                                         error:(NSError **)error {
    return [self fetchImageDataFromSourceURL:sourceURL width:width height:height forceReload:forceReload taskHandler:NULL error:error];
}

- (PPImageFetchResult *)fetchImageDataFromSourceURL:(NSString *)sourceURL
                                              width:(NSInteger)width
                                             height:(NSInteger)height
                                        forceReload:(BOOL)forceReload
                                        taskHandler:(void (^)(LNKTask *task))taskHandler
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
        NSData *diskData = nil;
        if (diskPath != nil) {
            diskData = [NSData dataWithContentsOfFile:diskPath];
        }
        if ([diskData length] >= 2) {
            const unsigned char *bytes = (const unsigned char *)[diskData bytes];
            result.rawData = diskData;
            result.byteLength = [diskData length];
            result.diskCacheHit = YES;
            result.httpStatus = 0;
            result.jpegMagicOK = (bytes[0] == 0xFF && bytes[1] == 0xD8);
            return result;
        }
    }
    NSDictionary *headers = @{
        @"User-Agent": PPAPIUserAgentWeb,
        @"Accept": @"image/jpeg,image/*;q=0.8",
        @"Accept-Encoding": @"identity"
    };
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSData *data = nil;
    __block NSInteger status = -1;
    __block NSDictionary *responseHeaders = nil;
    __block NSError *requestError = nil;
    LNKTask *task = [[PPNetworkClient sharedClient] GETDataURL:normalized headers:headers timeout:30.0 usingImageClient:YES completion:^(NSData *respData, NSInteger respStatus, NSDictionary *respHeaders, NSError *respError) {
        data = respData;
        status = respStatus;
        responseHeaders = respHeaders;
        requestError = respError;
        dispatch_semaphore_signal(semaphore);
    }];
    if (taskHandler != NULL && task != nil) taskHandler(task);
    long waitResult = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(32.0 * NSEC_PER_SEC)));
    if (waitResult != 0 && task != nil) {
        [task cancel];
        if (requestError == nil) requestError = [NSError errorWithDomain:@"com.piliplus.ios6.image" code:-1001 userInfo:@{NSLocalizedDescriptionKey: @"image download timed out"}];
    }
    result.httpStatus = status;
    result.contentType = PPImageHeaderValue(responseHeaders, @"Content-Type") ?: @"";
    result.byteLength = [data length];
    if (requestError != nil || status < 200 || status >= 300 || [data length] < 2) {
        if (error != NULL) *error = requestError ?: [NSError errorWithDomain:@"com.piliplus.ios6.image" code:2 userInfo:@{NSLocalizedDescriptionKey: @"image download failed"}];
        return result;
    }
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    result.jpegMagicOK = (bytes[0] == 0xFF && bytes[1] == 0xD8);
    result.rawData = data;
    result.needsDiskStore = YES;
    return result;
}

- (UIImage *)decodeImageResult:(PPImageFetchResult *)result width:(NSInteger)width height:(NSInteger)height {
    if (result == nil) return nil;
    if (result.image != nil) return result.image;
    NSData *raw = result.rawData;
    if ([raw length] < 2) return nil;
    NSTimeInterval decodeStart = CFAbsoluteTimeGetCurrent();
    UIImage *image = PPImageDecodeBitmap(raw, width, height);
    result.decodeMilliseconds = (CFAbsoluteTimeGetCurrent() - decodeStart) * 1000.0;
    result.image = image;
    if (image == nil) return nil;
    NSString *normalized = result.normalizedURL;
    if ([normalized length] > 0) [self storeImage:image cost:0 forURLString:normalized];
    if (result.needsDiskStore && [normalized length] > 0) {
        NSString *directory = [self imageCacheDirectory];
        NSString *diskPath = [self diskCachePathForURLString:normalized];
        NSData *diskPayload = raw;
        result.needsDiskStore = NO;
        if ([directory length] > 0 && [diskPath length] > 0) {
            [_lock lock];
            NSUInteger diskGen = _diskGeneration;
            [_lock unlock];
            __weak PPImageCache *weakSelf = self;
            dispatch_async(_diskIOQueue, ^{
                @autoreleasepool {
                    PPImageCache *ss = weakSelf;
                    if (ss == nil) return;
                    [ss->_lock lock];
                    BOOL stale = (diskGen != ss->_diskGeneration);
                    [ss->_lock unlock];
                    if (stale) return;
                    NSFileManager *fm = [NSFileManager defaultManager];
                    [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:nil error:NULL];
                    [diskPayload writeToFile:diskPath atomically:YES];
                    [ss evictDiskCacheIfNeeded];
                }
            });
        }
    }
    return image;
}

- (PPImageFetchResult *)fetchImageFromSourceURL:(NSString *)sourceURL
                                         width:(NSInteger)width
                                        height:(NSInteger)height
                                    forceReload:(BOOL)forceReload
                                         error:(NSError **)error {
    PPImageFetchResult *result = [self fetchImageDataFromSourceURL:sourceURL width:width height:height forceReload:forceReload error:error];
    if (result == nil) return nil;
    if (result.image == nil) {
        UIImage *image = [self decodeImageResult:result width:width height:height];
        if (image == nil) {
            if (error != NULL && *error == nil) *error = [NSError errorWithDomain:@"com.piliplus.ios6.image" code:3 userInfo:@{NSLocalizedDescriptionKey: @"UIImage decode failed"}];
            return result;
        }
    }
    if (result.diskCacheHit) {
        NSString *diskPath = [self diskCachePathForURLString:result.normalizedURL];
        if (diskPath != nil) {
            [_lock lock];
            NSUInteger diskGen = _diskGeneration;
            [_lock unlock];
            __weak PPImageCache *weakSelf = self;
            dispatch_async(_diskIOQueue, ^{
                @autoreleasepool {
                    PPImageCache *ss = weakSelf;
                    if (ss == nil) return;
                    [ss->_lock lock];
                    BOOL stale = (diskGen != ss->_diskGeneration);
                    [ss->_lock unlock];
                    if (stale) return;
                    (void)[[NSFileManager defaultManager] setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:diskPath error:NULL];
                }
            });
        }
    }
    return result;
}

- (void)cancelPrefetches {
    [_lock lock];
    _prefetchGeneration += 1;
    [_prefetchKeys removeAllObjects];
    [_inFlightKeys removeAllObjects];
    NSArray *conditions = [_inFlightConditions allValues];
    [_inFlightConditions removeAllObjects];
    [_lock unlock];
    // v1.4.1: never leave a waiter blocked when the owner was cancelled.
    for (NSCondition *condition in conditions) {
        [condition lock];
        [condition broadcast];
        [condition unlock];
    }
    [PPImagePrefetchQueue() cancelAllOperations];
}

- (BOOL)beginInFlightForNormalizedURL:(NSString *)normalizedURL {
    if ([normalizedURL length] == 0) return YES;
    [_lock lock];
    BOOL acquired = ![_inFlightKeys containsObject:normalizedURL];
    if (acquired) {
        [_inFlightKeys addObject:normalizedURL];
        if ([_inFlightConditions objectForKey:normalizedURL] == nil) {
            [_inFlightConditions setObject:[[NSCondition alloc] init] forKey:normalizedURL];
        }
    }
    [_lock unlock];
    return acquired;
}

- (void)endInFlightForNormalizedURL:(NSString *)normalizedURL {
    if ([normalizedURL length] == 0) return;
    [_lock lock];
    [_inFlightKeys removeObject:normalizedURL];
    NSCondition *condition = [_inFlightConditions objectForKey:normalizedURL];
    [_inFlightConditions removeObjectForKey:normalizedURL];
    [_lock unlock];
    if (condition != nil) {
        [condition lock];
        [condition broadcast];
        [condition unlock];
    }
}

// v1.4.1 (review P1-02): block on the owner's condition (sleep, not spin) and
// wake as soon as the bitmap is published, the owner is cancelled, or the
// timeout expires. Called from a background download operation only.
- (void)waitForInFlightURL:(NSString *)normalizedURL
                   timeout:(NSTimeInterval)timeout
                 cancelled:(BOOL (^)(void))isCancelled {
    if ([normalizedURL length] == 0) return;
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while (YES) {
        if (isCancelled != NULL && isCancelled()) return;
        if ([deadline timeIntervalSinceNow] <= 0.0) return;
        [_lock lock];
        NSCondition *condition = [_inFlightConditions objectForKey:normalizedURL];
        BOOL inFlight = [_inFlightKeys containsObject:normalizedURL];
        BOOL imageInMemory = ([_memoryCache objectForKey:normalizedURL] != nil);
        [_lock unlock];
        if (condition == nil || !inFlight || imageInMemory) return;
        // Lock order is strictly condition -> _lock (endInFlight/cancelPrefetches
        // always release _lock before locking condition), so re-checking state
        // under both eliminates lost wakeups without risking deadlock.
        [condition lock];
        [_lock lock];
        BOOL stillWaiting = ([_inFlightConditions objectForKey:normalizedURL] == condition &&
                             [_inFlightKeys containsObject:normalizedURL] &&
                             [_memoryCache objectForKey:normalizedURL] == nil);
        [_lock unlock];
        if (!stillWaiting || (isCancelled != NULL && isCancelled())) {
            [condition unlock];
            return;
        }
        NSDate *step = [NSDate dateWithTimeIntervalSinceNow:0.25];
        if ([step compare:deadline] == NSOrderedDescending) step = deadline;
        [condition waitUntilDate:step];
        [condition unlock];
    }
}

- (BOOL)isInFlightForNormalizedURL:(NSString *)normalizedURL {
    if ([normalizedURL length] == 0) return NO;
    [_lock lock];
    BOOL v = [_inFlightKeys containsObject:normalizedURL];
    [_lock unlock];
    return v;
}

- (void)prefetchImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height {
    NSString *normalized = [[self class] normalizedJPEGURLString:urlString width:width height:height];
    if ([normalized length] == 0) return;
    if ([self imageForURLString:normalized] != nil) return;
    [_lock lock];
    if ([_prefetchKeys containsObject:normalized]) { [_lock unlock]; return; }
    [_prefetchKeys addObject:normalized];
    NSUInteger gen = _prefetchGeneration;
    [_lock unlock];
    __weak PPImageCache *weakSelf = self;
    __weak NSBlockOperation *weakOp = nil;
    NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            if (weakOp.isCancelled) return;
            PPImageCache *ss = weakSelf;
            if (ss == nil) return;
            [_lock lock]; BOOL stale = (gen != ss->_prefetchGeneration); [_lock unlock];
            if (stale) return;
            if (![ss beginInFlightForNormalizedURL:normalized]) {
                [ss->_lock lock]; [ss->_prefetchKeys removeObject:normalized]; [ss->_lock unlock];
                return;
            }
            PPImageFetchResult *result = [ss fetchImageDataFromSourceURL:urlString width:width height:height forceReload:NO error:NULL];
            if (weakOp.isCancelled || result == nil) {
                [ss endInFlightForNormalizedURL:normalized];
                [ss->_lock lock]; [ss->_prefetchKeys removeObject:normalized]; [ss->_lock unlock];
                return;
            }
            if (result.image == nil && result.rawData != nil) {
                (void)[ss decodeImageResult:result width:width height:height];
            }
            [ss endInFlightForNormalizedURL:normalized];
            [ss->_lock lock];
            [ss->_prefetchKeys removeObject:normalized];
            [ss->_lock unlock];
        }
    }];
    op.queuePriority = NSOperationQueuePriorityLow;
    weakOp = op;
    [PPImagePrefetchQueue() addOperation:op];
}

- (void)prefetchAvatarURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    if ([urlString length] == 0 || diameter <= 0.0) return;
    NSInteger side = (NSInteger)ceil(diameter);
    NSInteger fetchSide = side <= 36 ? 96 : 160;
    NSString *normalized = [[self class] normalizedJPEGURLString:urlString width:fetchSide height:fetchSide];
    if ([normalized length] == 0) return;
    if ([self circularAvatarForURLString:normalized diameter:diameter] != nil) return;
    NSString *key = [@"avatar|" stringByAppendingString:normalized];
    [_lock lock];
    if ([_prefetchKeys containsObject:key]) { [_lock unlock]; return; }
    [_prefetchKeys addObject:key];
    NSUInteger gen = _prefetchGeneration;
    [_lock unlock];
    __weak PPImageCache *weakSelf = self;
    __weak NSBlockOperation *weakOp = nil;
    NSBlockOperation *op = [NSBlockOperation blockOperationWithBlock:^{
        @autoreleasepool {
            if (weakOp.isCancelled) return;
            PPImageCache *ss = weakSelf;
            if (ss == nil) return;
            [_lock lock]; BOOL stale = (gen != ss->_prefetchGeneration); [_lock unlock];
            if (stale) return;
            (void)[ss avatarImageForURLString:urlString diameter:diameter];
            [ss->_lock lock];
            [ss->_prefetchKeys removeObject:key];
            [ss->_lock unlock];
        }
    }];
    op.queuePriority = NSOperationQueuePriorityLow;
    weakOp = op;
    [PPImagePrefetchQueue() addOperation:op];
}

- (void)clearMemoryCache {
    [self cancelPrefetches];
    [_lock lock];
    [_memoryCache removeAllObjects];
    [_memoryCosts removeAllObjects];
    [_memoryOrder removeAllObjects];
    [_avatarMemoryCache removeAllObjects];
    _memoryTotal = 0;
    [_lock unlock];
}

#pragma mark - Circular avatar pre-clipping (v1.2.0, audit P2-4)

- (UIImage *)circularAvatarFromImage:(UIImage *)image diameter:(CGFloat)diameter {
    if (image == nil || diameter <= 0.0) return image;
    CGFloat side = ceil(diameter * 2.0) / 2.0;
    CGSize target = CGSizeMake(side, side);
    UIGraphicsBeginImageContextWithOptions(target, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (ctx == NULL) { UIGraphicsEndImageContext(); return image; }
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
        if ([_avatarMemoryCache count] > 240) [_avatarMemoryCache removeAllObjects];
        [_avatarMemoryCache setObject:round forKey:key];
        [_lock unlock];
    }
    return round;
}

- (UIImage *)avatarImageForURLString:(NSString *)urlString diameter:(CGFloat)diameter {
    if ([urlString length] == 0) return nil;
    NSInteger side = (NSInteger)ceil(diameter);
    NSInteger fetchSide = side <= 36 ? 96 : 160;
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
        if ([_avatarMemoryCache count] > 240) [_avatarMemoryCache removeAllObjects];
        [_avatarMemoryCache setObject:round forKey:key];
        [_lock unlock];
    }
    return round;
}

- (void)clearDiskCache {
    NSString *directory = [self imageCacheDirectory];
    [_lock lock];
    _diskGeneration += 1;
    _lastDiskEvictAt = 0.0;
    [_lock unlock];
    if ([directory length] > 0) {
        dispatch_async(_diskIOQueue, ^{
            @autoreleasepool {
                [[NSFileManager defaultManager] removeItemAtPath:directory error:NULL];
            }
        });
    }
}
- (void)setMaxDiskBytes:(unsigned long long)maxDiskBytes {
    [_lock lock];
    _maxDiskBytes = maxDiskBytes;
    _lastDiskEvictAt = 0.0;
    [_lock unlock];
    dispatch_async(_diskIOQueue, ^{
        @autoreleasepool {
            [self evictDiskCacheIfNeeded];
        }
    });
}

@end
