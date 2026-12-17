#import "PPVideoAccelCache.h"
#import "PPNetworkClient.h"
#import "PPAPIConstants.h"
#import "PPQueryCodec.h"

static const unsigned long long PPVideoChunkBytes = 256 * 1024;
static const unsigned long long PPVideoDefaultMaxBytes = 128ULL * 1024ULL * 1024ULL;
static const NSUInteger PPVideoMaxServeBytes = 2 * 1024 * 1024;

@implementation PPVideoAccelCache {
    unsigned long long _maxDiskBytes;
    NSLock *_lock;
    NSString *_directory;
    NSMutableDictionary *_totals;
    NSMutableSet *_prefetchKeys;
    NSUInteger _hitCount;
    NSUInteger _missCount;
    unsigned long long _bytesServed;
    unsigned long long _bytesStored;
    unsigned long long _generation;
    unsigned long long _cachedBytes;
    BOOL _usageInitialized;
}

+ (instancetype)sharedCache {
    static PPVideoAccelCache *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPVideoAccelCache alloc] init];
    }
    return shared;
}

+ (NSString *)mediaKeyForBvid:(NSString *)bvid cid:(long long)cid qn:(NSInteger)qn {
    return [NSString stringWithFormat:@"%@|%lld|%ld", bvid ?: @"", cid, (long)qn];
}

- (id)init {
    self = [super init];
    if (self) {
        _lock = [[NSLock alloc] init];
        _maxDiskBytes = PPVideoDefaultMaxBytes;
        _generation = 1;
        _cachedBytes = 0;
        _usageInitialized = NO;
        _totals = [[NSMutableDictionary alloc] init];
        _prefetchKeys = [[NSMutableSet alloc] init];
        NSArray *directories = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        if ([directories count] > 0) {
            _directory = [[[directories objectAtIndex:0] stringByAppendingPathComponent:@"PPVideoAccelCache"] copy];
        } else {
            _directory = @"/var/mobile/Library/Caches/PPVideoAccelCache";
        }
    }
    return self;
}

- (unsigned long long)maxDiskBytes {
    [_lock lock];
    unsigned long long value = _maxDiskBytes > 0 ? _maxDiskBytes : PPVideoDefaultMaxBytes;
    [_lock unlock];
    return value;
}

- (NSString *)directoryPath { return _directory; }
- (unsigned long long)generation { [_lock lock]; unsigned long long v = _generation; [_lock unlock]; return v; }
- (NSUInteger)hitCount { [_lock lock]; NSUInteger v = _hitCount; [_lock unlock]; return v; }
- (NSUInteger)missCount { [_lock lock]; NSUInteger v = _missCount; [_lock unlock]; return v; }
- (unsigned long long)bytesServedFromCache { [_lock lock]; unsigned long long v = _bytesServed; [_lock unlock]; return v; }
- (unsigned long long)bytesStored { [_lock lock]; unsigned long long v = _bytesStored; [_lock unlock]; return v; }

- (unsigned long long)diskUsageLocked {
    if (_directory == nil) return 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSDirectoryEnumerator *enumerator = [fm enumeratorAtPath:_directory];
    unsigned long long total = 0;
    for (NSString *relative in enumerator) {
        NSDictionary *attrs = [fm attributesOfItemAtPath:[_directory stringByAppendingPathComponent:relative] error:NULL];
        if ([[attrs objectForKey:NSFileType] isEqualToString:NSFileTypeRegular]) {
            total += [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
        }
    }
    return total;
}

- (unsigned long long)currentDiskUsageBytes {
    [_lock lock];
    unsigned long long value = [self diskUsageLocked];
    [_lock unlock];
    return value;
}

- (BOOL)ensureDirectoryLocked {
    if (_directory == nil) return NO;
    return [[NSFileManager defaultManager] createDirectoryAtPath:_directory
                                     withIntermediateDirectories:YES
                                                      attributes:nil
                                                           error:NULL] ||
           [[NSFileManager defaultManager] fileExistsAtPath:_directory];
}

- (NSString *)pathForHash:(NSString *)hash suffix:(NSString *)suffix {
    return [_directory stringByAppendingPathComponent:[hash stringByAppendingString:suffix]];
}

- (NSString *)chunkPathForHash:(NSString *)hash index:(unsigned long long)index part:(BOOL)part {
    return [self pathForHash:hash suffix:[NSString stringWithFormat:@"_%08llu.%@", index, part ? @"part" : @"chunk"]];
}

- (long long)totalLengthForHashLocked:(NSString *)hash {
    NSNumber *cached = [_totals objectForKey:hash];
    if (cached != nil) return [cached longLongValue];
    NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:[self pathForHash:hash suffix:@".meta"]];
    if ([meta isKindOfClass:[NSDictionary class]]) {
        long long total = [[meta objectForKey:@"total"] longLongValue];
        if (total > 0) {
            [_totals setObject:@(total) forKey:hash];
            return total;
        }
    }
    return 0;
}

- (void)saveTotalLength:(long long)totalLength hash:(NSString *)hash {
    if (totalLength <= 0) return;
    if ([self totalLengthForHashLocked:hash] == totalLength) return;
    NSDictionary *meta = @{@"total": @(totalLength)};
    (void)[meta writeToFile:[self pathForHash:hash suffix:@".meta"] atomically:YES];
    [_totals setObject:@(totalLength) forKey:hash];
}

- (void)evictLocked {
    unsigned long long usage = _cachedBytes;
    unsigned long long limit = _maxDiskBytes > 0 ? _maxDiskBytes : PPVideoDefaultMaxBytes;
    if (usage <= limit) return;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:_directory error:NULL]) {
        if (![[name pathExtension] isEqualToString:@"chunk"] && ![[name pathExtension] isEqualToString:@"part"]) continue;
        NSString *fullPath = [_directory stringByAppendingPathComponent:name];
        NSDictionary *attrs = [fm attributesOfItemAtPath:fullPath error:NULL];
        if (attrs == nil) continue;
        NSDate *date = [attrs objectForKey:NSFileModificationDate] ?: [NSDate distantPast];
        [files addObject:@[date, fullPath, [attrs objectForKey:NSFileSize] ?: @0, name]];
    }
    [files sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
    }];
    for (NSArray *entry in files) {
        if (usage <= limit) break;
        NSString *fullPath = [entry objectAtIndex:1];
        unsigned long long size = [[entry objectAtIndex:2] unsignedLongLongValue];
        if ([fm removeItemAtPath:fullPath error:NULL]) {
            if (size <= usage) usage -= size; else usage = 0;
            if (size <= _cachedBytes) _cachedBytes -= size; else _cachedBytes = 0;
        }
    }
    // Remove metadata left behind without any chunk files.
    for (NSString *name in [fm contentsOfDirectoryAtPath:_directory error:NULL]) {
        if (![[name pathExtension] isEqualToString:@"meta"]) continue;
        NSString *hash = [name stringByDeletingPathExtension];
        BOOL hasChunk = NO;
        for (NSString *other in [fm contentsOfDirectoryAtPath:_directory error:NULL]) {
            if ([other hasPrefix:[hash stringByAppendingString:@"_"]] && [[other pathExtension] isEqualToString:@"chunk"]) {
                hasChunk = YES;
                break;
            }
        }
        if (!hasChunk) {
            [fm removeItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL];
            [_totals removeObjectForKey:hash];
        }
    }
}

- (BOOL)hasCompleteFirstChunkForMediaKey:(NSString *)mediaKey {
    if ([mediaKey length] == 0) return NO;
    NSString *hash = PPMD5Hex(mediaKey);
    [_lock lock];
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:[self chunkPathForHash:hash index:0 part:NO]];
    [_lock unlock];
    return exists;
}

- (void)storeUpstreamData:(NSData *)data
                   offset:(unsigned long long)offset
                 mediaKey:(NSString *)mediaKey
              totalLength:(long long)totalLength {
    [self storeUpstreamData:data offset:offset mediaKey:mediaKey totalLength:totalLength generation:[self generation]];
}

- (void)storeUpstreamData:(NSData *)data
                   offset:(unsigned long long)offset
                 mediaKey:(NSString *)mediaKey
              totalLength:(long long)totalLength
               generation:(unsigned long long)generation {
    if ([data length] == 0 || [mediaKey length] == 0) return;
    NSString *hash = PPMD5Hex(mediaKey);
    [_lock lock];
    if (generation != _generation) { [_lock unlock]; return; }
    if (!_usageInitialized) {
        _cachedBytes = [self diskUsageLocked];
        _usageInitialized = YES;
    }
    if (![self ensureDirectoryLocked]) { [_lock unlock]; return; }
    if (totalLength > 0) [self saveTotalLength:totalLength hash:hash];
    NSFileManager *fm = [NSFileManager defaultManager];
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    NSUInteger processed = 0;
    NSUInteger length = [data length];
    long long total = totalLength > 0 ? totalLength : [self totalLengthForHashLocked:hash];
    while (processed < length) {
        unsigned long long absolute = offset + (unsigned long long)processed;
        if (total > 0 && absolute >= (unsigned long long)total) break;
        unsigned long long index = absolute / PPVideoChunkBytes;
        unsigned long long within = absolute % PPVideoChunkBytes;
        NSUInteger take = (NSUInteger)MIN((unsigned long long)(length - processed), PPVideoChunkBytes - within);
        if (total > 0 && absolute + take > (unsigned long long)total) {
            take = (NSUInteger)((unsigned long long)total - absolute);
        }
        if (take == 0) break;
        NSString *chunkPath = [self chunkPathForHash:hash index:index part:NO];
        if ([fm fileExistsAtPath:chunkPath]) {
            // A completed chunk is immutable. Ignore overlapping upstream
            // copies; they are already represented by the sealed chunk.
            processed += take;
            continue;
        }
        NSString *partPath = [self chunkPathForHash:hash index:index part:YES];
        NSDictionary *partAttributes = [fm attributesOfItemAtPath:partPath error:NULL];
        unsigned long long partSize = [[partAttributes objectForKey:NSFileSize] unsignedLongLongValue];
        unsigned long long expected = PPVideoChunkBytes;
        if (total > 0 && (index + 1) * PPVideoChunkBytes >= (unsigned long long)total) {
            expected = (unsigned long long)total - index * PPVideoChunkBytes;
        }
        if (partSize > expected) {
            (void)[fm removeItemAtPath:partPath error:NULL];
            partSize = 0;
        }
        // Only append data that directly continues the contiguous prefix of
        // this chunk. Concurrent AVPlayer range requests may arrive out of
        // order; a hole must never be exposed as a complete chunk.
        if (within > partSize) {
            processed += take;
            continue;
        }
        unsigned long long segmentEnd = within + (unsigned long long)take;
        if (segmentEnd <= partSize) {
            processed += take;
            continue;
        }
        NSUInteger skip = (NSUInteger)(partSize > within ? partSize - within : 0);
        if (skip >= take) {
            processed += take;
            continue;
        }
        NSData *tail = [NSData dataWithBytes:bytes + processed + skip length:take - skip];
        if (partSize == 0) {
            (void)[tail writeToFile:partPath atomically:YES];
        } else {
            if (![fm fileExistsAtPath:partPath]) (void)[fm createFileAtPath:partPath contents:nil attributes:nil];
            NSFileHandle *handle = [NSFileHandle fileHandleForUpdatingAtPath:partPath];
            if (handle == nil) {
                processed += take;
                continue;
            }
            @try {
                [handle seekToFileOffset:partSize];
                [handle writeData:tail];
            } @catch (NSException *exception) {
                (void)exception;
            } @finally {
                [handle closeFile];
            }
        }
        partSize += (unsigned long long)(take - skip);
        if (partSize >= expected) {
            (void)[fm removeItemAtPath:chunkPath error:NULL];
            if ([fm moveItemAtPath:partPath toPath:chunkPath error:NULL]) {
                _bytesStored += partSize;
                _cachedBytes += partSize;
                // Touch LRU timestamp on write.
                (void)[fm setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:chunkPath error:NULL];
            }
        }
        processed += take;
    }
    [self evictLocked];
    [_lock unlock];
}

- (NSData *)cachedDataForMediaKey:(NSString *)mediaKey
                           offset:(unsigned long long)offset
                        maxLength:(NSUInteger)maxLength
                        outLength:(NSUInteger *)outLength
                      totalLength:(long long *)outTotalLength {
    if (outLength) *outLength = 0;
    if (outTotalLength) *outTotalLength = 0;
    if ([mediaKey length] == 0 || maxLength == 0) return nil;
    NSString *hash = PPMD5Hex(mediaKey);
    [_lock lock];
    if (![self ensureDirectoryLocked]) { _missCount += 1; [_lock unlock]; return nil; }
    long long total = [self totalLengthForHashLocked:hash];
    if (total <= 0) { _missCount += 1; [_lock unlock]; return nil; }
    unsigned long long index = offset / PPVideoChunkBytes;
    unsigned long long within = offset % PPVideoChunkBytes;
    NSString *chunkPath = [self chunkPathForHash:hash index:index part:NO];
    NSData *first = [NSData dataWithContentsOfFile:chunkPath];
    if ([first length] == 0 || within >= (unsigned long long)[first length] ||
        (within == 0 && [first length] < (NSUInteger)MIN(PPVideoChunkBytes, (unsigned long long)total))) {
        _missCount += 1;
        [_lock unlock];
        return nil;
    }
    NSMutableData *result = [NSMutableData data];
    NSUInteger cap = MIN(maxLength, PPVideoMaxServeBytes);
    NSUInteger take = (NSUInteger)MIN((unsigned long long)([first length] - within), (unsigned long long)cap);
    [result appendBytes:(const unsigned char *)[first bytes] + within length:take];
    index += 1;
    while ([result length] < cap && index * PPVideoChunkBytes < (unsigned long long)total) {
        NSData *next = [NSData dataWithContentsOfFile:[self chunkPathForHash:hash index:index part:NO]];
        NSUInteger expected = (NSUInteger)MIN(PPVideoChunkBytes, (unsigned long long)total - index * PPVideoChunkBytes);
        if ([next length] < expected) break;
        NSUInteger nextTake = MIN(expected, cap - [result length]);
        [result appendBytes:[next bytes] length:nextTake];
        if (nextTake < expected) break;
        index += 1;
    }
    if ([result length] == 0) { _missCount += 1; [_lock unlock]; return nil; }
    // LRU: touch the served chunk. This runs on a proxy connection thread.
    (void)[[NSFileManager defaultManager] setAttributes:@{NSFileModificationDate: [NSDate date]}
                                          ofItemAtPath:chunkPath error:NULL];
    _hitCount += 1;
    _bytesServed += (unsigned long long)[result length];
    if (outLength) *outLength = [result length];
    if (outTotalLength) *outTotalLength = total;
    [_lock unlock];
    return [result copy];
}

- (void)schedulePrefetchWithMediaKey:(NSString *)mediaKey candidates:(NSArray *)candidates {
    if ([mediaKey length] == 0 || [candidates count] == 0) return;
    if ([self hasCompleteFirstChunkForMediaKey:mediaKey]) return;
    [_lock lock];
    if ([_prefetchKeys containsObject:mediaKey]) { [_lock unlock]; return; }
    [_prefetchKeys addObject:mediaKey];
    [_lock unlock];
    NSString *candidate = [[candidates objectAtIndex:0] copy];
    unsigned long long prefetchGeneration = [self generation];
    NSDictionary *headers = @{
        @"User-Agent": PPAPIUserAgentWeb,
        @"Referer": PPAPIReferer,
        @"Accept-Encoding": @"identity",
        @"Range": @"bytes=0-1048575"
    };
    __weak PPVideoAccelCache *weakSelf = self;
    // P0-3: fetch the head via the MEDIA client (shares the media connection cache
    // and is kicked off at route selection, before AVPlayer asks for bytes=0-1).
    [[PPNetworkClient sharedClient] fetchDataWithMediaClientURL:candidate headers:headers timeout:8.0 completion:^(NSData *data, NSDictionary *responseHeaders, NSInteger status, NSError *error) {
        PPVideoAccelCache *strongSelf = weakSelf;
        if (strongSelf == nil) return;
        NSData *payload = [data copy];
        NSDictionary *respHeaders = [responseHeaders copy];
        // Disk write must never run on the main thread; parse + store off-main.
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            @autoreleasepool {
                if (error == nil && (status == 200 || status == 206) && [payload length] > 0) {
                    unsigned long long offset = 0;
                    long long total = -1;
                    for (NSString *key in respHeaders) {
                        if ([key caseInsensitiveCompare:@"Content-Range"] != NSOrderedSame) continue;
                        NSString *value = [respHeaders objectForKey:key];
                        NSArray *bySlash = [value componentsSeparatedByString:@"/"];
                        if ([bySlash count] == 2) {
                            total = [[bySlash objectAtIndex:1] longLongValue];
                            NSArray *rangeParts = [[bySlash objectAtIndex:0] componentsSeparatedByString:@" "];
                            if ([rangeParts count] == 2) {
                                NSArray *bounds = [[rangeParts objectAtIndex:1] componentsSeparatedByString:@"-"];
                                if ([bounds count] == 2) offset = [[bounds objectAtIndex:0] longLongValue];
                            }
                        }
                    }
                    if (total <= 0) {
                        for (NSString *key in respHeaders) {
                            if ([key caseInsensitiveCompare:@"Content-Length"] == NSOrderedSame) total = [[respHeaders objectForKey:key] longLongValue];
                        }
                    }
                    if (offset == 0) [strongSelf storeUpstreamData:payload offset:0 mediaKey:mediaKey totalLength:total generation:prefetchGeneration];
                }
                [strongSelf->_lock lock];
                [strongSelf->_prefetchKeys removeObject:mediaKey];
                [strongSelf->_lock unlock];
            }
        });
    }];
}

- (void)clearAllCache {
    [_lock lock];
    _generation += 1;
    (void)[[NSFileManager defaultManager] removeItemAtPath:_directory error:NULL];
    [_totals removeAllObjects];
    _hitCount = 0;
    _missCount = 0;
    _bytesServed = 0;
    _bytesStored = 0;
    _cachedBytes = 0;
    _usageInitialized = YES;
    [_lock unlock];
}

- (void)setMaxDiskBytes:(unsigned long long)maxDiskBytes {
    [_lock lock];
    _maxDiskBytes = maxDiskBytes > 0 ? maxDiskBytes : PPVideoDefaultMaxBytes;
    if (!_usageInitialized) {
        _cachedBytes = [self diskUsageLocked];
        _usageInitialized = YES;
    }
    if (_cachedBytes > _maxDiskBytes) [self evictLocked];
    [_lock unlock];
}

@end
