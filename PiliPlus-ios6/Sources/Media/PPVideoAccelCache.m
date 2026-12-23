#import "PPVideoAccelCache.h"
#import "PPNetworkClient.h"
#import "PPAPIConstants.h"
#import "PPQueryCodec.h"
#ifdef ENABLE_AUTOTEST
#import "PPAutotestPerf.h"
#endif

static const unsigned long long PPVideoChunkBytes = 256 * 1024;
// v1.2.0 factory default: 256 MB (was 128 MB).
static const unsigned long long PPVideoDefaultMaxBytes = 256ULL * 1024ULL * 1024ULL;
static const NSUInteger PPVideoMaxServeBytes = 2 * 1024 * 1024;
static const unsigned long long PPVideoRAMMaxBytes = 24ULL * 1024ULL * 1024ULL;
static const unsigned long long PPVideoRAMPerKeyIngestMax = 4ULL * 1024ULL * 1024ULL;
static const NSUInteger PPVideoPrefetchBytes = 2 * 1024 * 1024;
// Orphan *.part cleanup cadence (store calls), minimum interval, and age threshold.
static const NSUInteger PPVideoSweepEveryNStores = 64;
static const NSTimeInterval PPVideoSweepMinInterval = 30.0;
static const NSTimeInterval PPVideoOrphanPartMaxAge = 600.0;

static void *PPVideoCacheIOQueueKey = &PPVideoCacheIOQueueKey;

@interface PPVideoAccelCache () {
    // ---- guarded by _lock (in-memory only; NO disk I/O while held) ----
    NSLock *_lock;
    unsigned long long _maxDiskBytes;
    NSMutableDictionary *_totals;       // hash -> NSNumber(totalLength)
    NSMutableSet *_prefetchKeys;
    NSUInteger _hitCount;
    NSUInteger _missCount;
    unsigned long long _bytesServed;
    unsigned long long _bytesStored;
    unsigned long long _generation;
    unsigned long long _cachedBytes;
    BOOL _usageInitialized;
    NSMutableDictionary *_knownFileSizes; // filename -> NSNumber(size) for chunk/part
    unsigned long long _queuedStoreBytes; // bytes retained by pending I/O blocks
    // v1.3.1: RAM LRU hot chunks + sequential prefix ingest (24 MB total).
    NSMutableDictionary *_ramChunks;
    NSMutableArray *_ramOrder;
    unsigned long long _ramBytes;
    NSMutableDictionary *_ramTotals;
    NSMutableDictionary *_ramHeads;
    NSMutableDictionary *_ramHeadStarts;
    NSMutableDictionary *_ramHeadOffsets;
    NSMutableDictionary *_ramIngested;
    NSMutableDictionary *_hashCache;
    NSUInteger _ramHitCount;
    unsigned long long _prefetchEpoch;
    NSTimeInterval _lastSweepAt;
    // ---- immutable ----
    NSString *_directory;
    // ---- I/O queues ----
    dispatch_queue_t _ioQueue;
    dispatch_queue_t _readIOQueue;
    NSUInteger _storeCounter;
}
@end

@implementation PPVideoAccelCache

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
        _knownFileSizes = [[NSMutableDictionary alloc] init];
        _queuedStoreBytes = 0;
        _ramChunks = [[NSMutableDictionary alloc] init];
        _ramOrder = [[NSMutableArray alloc] init];
        _ramTotals = [[NSMutableDictionary alloc] init];
        _ramHeads = [[NSMutableDictionary alloc] init];
        _ramHeadStarts = [[NSMutableDictionary alloc] init];
        _ramHeadOffsets = [[NSMutableDictionary alloc] init];
        _ramIngested = [[NSMutableDictionary alloc] init];
        _hashCache = [[NSMutableDictionary alloc] init];
        _ramBytes = 0;
        _ramHitCount = 0;
        _prefetchEpoch = 1;
        _lastSweepAt = 0.0;
        _ioQueue = dispatch_queue_create("com.piliplus.ios6.videoaccelcache.io", DISPATCH_QUEUE_SERIAL);
        dispatch_queue_set_specific(_ioQueue, PPVideoCacheIOQueueKey, PPVideoCacheIOQueueKey, NULL);
        _readIOQueue = dispatch_queue_create("com.piliplus.ios6.videoaccelcache.read", DISPATCH_QUEUE_SERIAL);
        NSArray *directories = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        if ([directories count] > 0) {
            _directory = [[[directories objectAtIndex:0] stringByAppendingPathComponent:@"PPVideoAccelCache"] copy];
        } else {
            _directory = @"/var/mobile/Library/Caches/PPVideoAccelCache";
        }
    }
    return self;
}

- (BOOL)onIOQueue {
    return dispatch_get_specific(PPVideoCacheIOQueueKey) != NULL;
}

#pragma mark - Lock-only accessors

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
- (unsigned long long)currentDiskUsageBytes { [_lock lock]; unsigned long long v = _cachedBytes; [_lock unlock]; return v; }
- (unsigned long long)currentRAMUsageBytes { [_lock lock]; unsigned long long v = _ramBytes; [_lock unlock]; return v; }
- (NSUInteger)ramHitCount { [_lock lock]; NSUInteger v = _ramHitCount; [_lock unlock]; return v; }

#pragma mark - Paths / meta

- (NSString *)pathForHash:(NSString *)hash suffix:(NSString *)suffix {
    return [_directory stringByAppendingPathComponent:[hash stringByAppendingString:suffix]];
}

- (NSString *)chunkPathForHash:(NSString *)hash index:(unsigned long long)index part:(BOOL)part {
    return [self pathForHash:hash suffix:[NSString stringWithFormat:@"_%08llu.%@", index, part ? @"part" : @"chunk"]];
}

- (BOOL)isChunkOrPartName:(NSString *)name {
    NSString *ext = [name pathExtension];
    return [ext isEqualToString:@"chunk"] || [ext isEqualToString:@"part"];
}

// I/O queue only. Reads the on-disk .meta when not cached in memory.
- (long long)totalLengthForHash:(NSString *)hash {
    [_lock lock];
    NSNumber *cached = [_totals objectForKey:hash];
    [_lock unlock];
    if (cached != nil) return [cached longLongValue];
    NSDictionary *meta = [NSDictionary dictionaryWithContentsOfFile:[self pathForHash:hash suffix:@".meta"]];
    if ([meta isKindOfClass:[NSDictionary class]]) {
        long long total = [[meta objectForKey:@"total"] longLongValue];
        if (total > 0) {
            [_lock lock];
            [_totals setObject:@(total) forKey:hash];
            [_lock unlock];
            return total;
        }
    }
    return 0;
}

// I/O queue only.
- (void)saveTotalLength:(long long)totalLength hash:(NSString *)hash {
    if (totalLength <= 0) return;
    if ([self totalLengthForHash:hash] == totalLength) return;
    NSDictionary *meta = @{@"total": @(totalLength)};
    (void)[meta writeToFile:[self pathForHash:hash suffix:@".meta"] atomically:YES];
    [_lock lock];
    [_totals setObject:@(totalLength) forKey:hash];
    [_lock unlock];
}

// I/O queue only. Single directory scan: computes chunk+part total and rebuilds
// the known-size index. No nested enumeration.
- (unsigned long long)scanDirectoryOnIO:(NSMutableDictionary *)outSizes {
    unsigned long long total = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *names = [fm contentsOfDirectoryAtPath:_directory error:NULL];
    for (NSString *name in names) {
        if (![self isChunkOrPartName:name]) continue;
        NSDictionary *attrs = [fm attributesOfItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL];
        if (![[attrs objectForKey:NSFileType] isEqualToString:NSFileTypeRegular]) continue;
        unsigned long long size = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
        total += size;
        if (outSizes != nil) [outSizes setObject:@(size) forKey:name];
    }
    return total;
}

// I/O queue only. Reconciles in-memory accounting with what is really on disk.
- (unsigned long long)reconcileOnIO {
    NSMutableDictionary *sizes = [NSMutableDictionary dictionary];
    unsigned long long total = [self scanDirectoryOnIO:sizes];
    [_lock lock];
    [_knownFileSizes removeAllObjects];
    [_knownFileSizes addEntriesFromDictionary:sizes];
    _cachedBytes = total;
    _usageInitialized = YES;
    [_lock unlock];
    return total;
}

// I/O queue only. Removes stale/orphan *.part and *.meta left by interrupted
// sessions. Runs periodically, never on the per-chunk hot path.
- (void)sweepOrphansOnIO {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *names = [fm contentsOfDirectoryAtPath:_directory error:NULL];
    if ([names count] == 0) return;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
    NSMutableSet *hashesWithData = [NSMutableSet set];
    NSMutableSet *hashesWithMeta = [NSMutableSet set];
    NSMutableArray *orphanParts = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *ext = [name pathExtension];
        if ([ext isEqualToString:@"chunk"] || [ext isEqualToString:@"part"]) {
            NSString *hash = [[name componentsSeparatedByString:@"_"] objectAtIndex:0];
            if ([hash length] > 0) [hashesWithData addObject:hash];
            if ([ext isEqualToString:@"part"]) {
                NSDictionary *attrs = [fm attributesOfItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL];
                NSDate *mtime = [attrs objectForKey:NSFileModificationDate];
                NSTimeInterval age = mtime != nil ? now - [mtime timeIntervalSince1970] : PPVideoOrphanPartMaxAge + 1.0;
                NSString *hash2 = [[name componentsSeparatedByString:@"_"] objectAtIndex:0];
                if (age >= PPVideoOrphanPartMaxAge || ![fm fileExistsAtPath:[self pathForHash:hash2 suffix:@".meta"]]) {
                    [orphanParts addObject:name];
                }
            }
        } else if ([ext isEqualToString:@"meta"]) {
            [hashesWithMeta addObject:[name stringByDeletingPathExtension]];
        }
    }
    for (NSString *name in orphanParts) {
        unsigned long long size = [[[_knownFileSizes objectForKey:name] copy] unsignedLongLongValue];
        if ([fm removeItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL]) {
            [_lock lock];
            NSNumber *known = [_knownFileSizes objectForKey:name];
            unsigned long long actual = [known unsignedLongLongValue];
            if (known != nil) {
                if (actual <= _cachedBytes) _cachedBytes -= actual; else _cachedBytes = 0;
                [_knownFileSizes removeObjectForKey:name];
            }
            [_lock unlock];
            (void)size;
        }
    }
    for (NSString *hash in hashesWithMeta) {
        if ([hashesWithData containsObject:hash]) continue;
        // Only drop metadata that has no chunk/part and no in-flight prefetch
        // for a key we just started (prefetch keys are media keys, not hashes,
        // so a freshly written .meta without data is simply orphaned).
        if ([fm removeItemAtPath:[self pathForHash:hash suffix:@".meta"] error:NULL]) {
            [_lock lock];
            [_totals removeObjectForKey:hash];
            [_lock unlock];
        }
    }
}

// I/O queue only. Single scan + mtime-sorted LRU eviction; also removes meta
// files that no longer have any chunk/part. Re-syncs accounting to disk.
- (void)evictIfNeededOnIO:(BOOL)force {
    unsigned long long limit = 0;
    [_lock lock];
    limit = _maxDiskBytes > 0 ? _maxDiskBytes : PPVideoDefaultMaxBytes;
    unsigned long long accounted = _cachedBytes;
    [_lock unlock];
    if (!force && accounted <= limit) return;

    NSFileManager *fm = [NSFileManager defaultManager];
    NSArray *names = [fm contentsOfDirectoryAtPath:_directory error:NULL];
    if ([names count] == 0) {
        [_lock lock];
        [_knownFileSizes removeAllObjects];
        _cachedBytes = 0;
        [_totals removeAllObjects];
        _usageInitialized = YES;
        [_lock unlock];
        return;
    }
    NSMutableArray *dataFiles = [NSMutableArray array];
    NSMutableSet *hashesWithData = [NSMutableSet set];
    NSMutableArray *metaNames = [NSMutableArray array];
    for (NSString *name in names) {
        NSString *ext = [name pathExtension];
        BOOL isChunk = [ext isEqualToString:@"chunk"];
        BOOL isPart = [ext isEqualToString:@"part"];
        if (!isChunk && !isPart) {
            if ([ext isEqualToString:@"meta"]) [metaNames addObject:name];
            continue;
        }
        NSDictionary *attrs = [fm attributesOfItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL];
        if (attrs == nil) continue;
        NSString *hash = [[name componentsSeparatedByString:@"_"] objectAtIndex:0];
        if ([hash length] > 0) [hashesWithData addObject:hash];
        NSDate *date = [attrs objectForKey:NSFileModificationDate] ?: [NSDate distantPast];
        unsigned long long size = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
        [dataFiles addObject:@[date, name, @(size)]];
    }
    [dataFiles sortUsingComparator:^NSComparisonResult(id a, id b) {
        return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
    }];
    unsigned long long usage = 0;
    for (NSArray *entry in dataFiles) usage += [[entry objectAtIndex:2] unsignedLongLongValue];
    NSMutableDictionary *sizes = [NSMutableDictionary dictionaryWithCapacity:[dataFiles count]];
    for (NSArray *entry in dataFiles) {
        [sizes setObject:[entry objectAtIndex:2] forKey:[entry objectAtIndex:1]];
    }
    for (NSArray *entry in dataFiles) {
        if (usage <= limit) break;
        NSString *name = [entry objectAtIndex:1];
        unsigned long long size = [[entry objectAtIndex:2] unsignedLongLongValue];
        if ([fm removeItemAtPath:[_directory stringByAppendingPathComponent:name] error:NULL]) {
            usage = (size <= usage) ? usage - size : 0;
            [sizes removeObjectForKey:name];
        }
    }
    for (NSString *metaName in metaNames) {
        NSString *hash = [metaName stringByDeletingPathExtension];
        if ([hashesWithData containsObject:hash]) continue;
        if ([fm removeItemAtPath:[self pathForHash:hash suffix:@".meta"] error:NULL]) {
            [_lock lock];
            [_totals removeObjectForKey:hash];
            [_lock unlock];
        }
    }
    [_lock lock];
    [_knownFileSizes removeAllObjects];
    [_knownFileSizes addEntriesFromDictionary:sizes];
    _cachedBytes = usage;
    _usageInitialized = YES;
    [_lock unlock];
}

#pragma mark - RAM hot chunk LRU (v1.3.1)

- (NSString *)ramChunkKeyForHash:(NSString *)hash index:(unsigned long long)index {
    return [NSString stringWithFormat:@"%@|%llu", hash, index];
}

// Caller must hold _lock.
- (void)ramPutChunkLocked:(NSData *)chunk hash:(NSString *)hash index:(unsigned long long)index total:(long long)total {
    if ([chunk length] == 0 || [hash length] == 0) return;
    BOOL full = ([chunk length] == PPVideoChunkBytes);
    BOOL lastPartial = (total > 0 && (index + 1ULL) * PPVideoChunkBytes >= (unsigned long long)total &&
                        [chunk length] == (NSUInteger)((unsigned long long)total - index * PPVideoChunkBytes));
    if (!full && !lastPartial) return;
    if (total > 0) [_ramTotals setObject:@(total) forKey:hash];
    NSString *key = [self ramChunkKeyForHash:hash index:index];
    NSData *old = [_ramChunks objectForKey:key];
    if (old != nil) {
        _ramBytes = (_ramBytes >= (unsigned long long)[old length]) ? (_ramBytes - (unsigned long long)[old length]) : 0;
        [_ramOrder removeObject:key];
    }
    [_ramOrder addObject:key];
    [_ramChunks setObject:chunk forKey:key];
    _ramBytes += (unsigned long long)[chunk length];
    while (_ramBytes > PPVideoRAMMaxBytes && [_ramOrder count] > 1) {
        NSString *victim = [_ramOrder objectAtIndex:0];
        NSData *victimData = [_ramChunks objectForKey:victim];
        if (victimData != nil) _ramBytes = (_ramBytes >= (unsigned long long)[victimData length]) ? (_ramBytes - (unsigned long long)[victimData length]) : 0;
        [_ramOrder removeObjectAtIndex:0];
        [_ramChunks removeObjectForKey:victim];
    }
}

- (void)ramTouchKeyLocked:(NSString *)key {
    if (key == nil || [_ramChunks objectForKey:key] == nil) return;
    [_ramOrder removeObject:key];
    [_ramOrder addObject:key];
}

- (NSString *)cachedHashForMediaKey:(NSString *)mediaKey {
    if ([mediaKey length] == 0) return @"";
    [_lock lock];
    NSString *cached = [_hashCache objectForKey:mediaKey];
    [_lock unlock];
    if (cached != nil) return cached;
    NSString *hash = PPMD5Hex(mediaKey);
    if ([hash length] > 0) {
        [_lock lock];
        if ([_hashCache count] > 64) [_hashCache removeAllObjects];
        [_hashCache setObject:hash forKey:mediaKey];
        [_lock unlock];
    }
    return hash;
}

// Extract aligned 256 KB chunks from sequentially ingested bytes starting at 0.
// RAM ingest is intentionally capped per key so a long playback cannot evict
// the startup head or bloat memory beyond the LRU budget.
- (void)ramIngestData:(NSData *)data offset:(unsigned long long)offset hash:(NSString *)hash totalLength:(long long)totalLength generation:(unsigned long long)generation {
    if ([data length] == 0 || [hash length] == 0) return;
    [_lock lock];
    if (generation != _generation) { [_lock unlock]; return; }
    if (totalLength > 0) [_ramTotals setObject:@(totalLength) forKey:hash];
    unsigned long long ingested = [[_ramIngested objectForKey:hash] unsignedLongLongValue];
    if (offset == 0 && (ingested == 0 || (unsigned long long)[data length] > ingested)) {
        // A complete head prefetch can supersede a tiny probe (e.g. bytes=0-1)
        // that already ingested 2 bytes for the same key.
        [_ramHeads removeObjectForKey:hash];
        [_ramHeadStarts setObject:@0 forKey:hash];
        [_ramHeadOffsets setObject:@0 forKey:hash];
        [_ramIngested setObject:@0 forKey:hash];
        ingested = 0;
    }
    if (offset != ingested || ingested >= PPVideoRAMPerKeyIngestMax) { [_lock unlock]; return; }
    NSUInteger allow = MIN([data length], (NSUInteger)(PPVideoRAMPerKeyIngestMax - ingested));
    if (totalLength > 0 && offset + (unsigned long long)allow > (unsigned long long)totalLength) {
        allow = (NSUInteger)((unsigned long long)totalLength - offset);
    }
    if (allow == 0) { [_lock unlock]; return; }
    NSMutableData *head = [_ramHeads objectForKey:hash];
    if (head == nil) {
        head = [NSMutableData data];
        [_ramHeads setObject:head forKey:hash];
        [_ramHeadStarts setObject:@0 forKey:hash];
        [_ramHeadOffsets setObject:@0 forKey:hash];
    }
    [head appendBytes:[data bytes] length:allow];
    [_ramIngested setObject:@(ingested + (unsigned long long)allow) forKey:hash];
    unsigned long long headStart = [[_ramHeadStarts objectForKey:hash] unsignedLongLongValue];
    NSUInteger headOffset = [[_ramHeadOffsets objectForKey:hash] unsignedIntegerValue];
    while ([head length] - headOffset >= PPVideoChunkBytes) {
        NSData *chunk = [head subdataWithRange:NSMakeRange(headOffset, PPVideoChunkBytes)];
        unsigned long long index = headStart / PPVideoChunkBytes;
        [self ramPutChunkLocked:chunk hash:hash index:index total:totalLength];
        headOffset += PPVideoChunkBytes;
        headStart += PPVideoChunkBytes;
        [_ramHeadStarts setObject:@(headStart) forKey:hash];
    }
    NSUInteger remaining = [head length] - headOffset;
    if (remaining == 0) {
        [head setLength:0];
        headOffset = 0;
    } else if (totalLength > 0 && headStart + (unsigned long long)remaining == (unsigned long long)totalLength) {
        unsigned long long index = headStart / PPVideoChunkBytes;
        NSData *tail = [head subdataWithRange:NSMakeRange(headOffset, remaining)];
        [self ramPutChunkLocked:tail hash:hash index:index total:totalLength];
        [head setLength:0];
        headOffset = 0;
        remaining = 0;
    } else if (headOffset >= 512 * 1024) {
        [head replaceBytesInRange:NSMakeRange(0, headOffset) withBytes:NULL length:0];
        headOffset = 0;
    }
    [_ramHeadOffsets setObject:@(headOffset) forKey:hash];
    // Keep partial-head bytes within the total RAM budget as well.
    if (_ramBytes + (unsigned long long)remaining > PPVideoRAMMaxBytes) {
        [_ramHeads removeObjectForKey:hash];
        [_ramIngested removeObjectForKey:hash];
        [_ramHeadStarts removeObjectForKey:hash];
        [_ramHeadOffsets removeObjectForKey:hash];
    }
    [_lock unlock];
}

- (NSUInteger)ramPrefixBytesForMediaKey:(NSString *)mediaKey {
    if ([mediaKey length] == 0) return 0;
    NSString *hash = [self cachedHashForMediaKey:mediaKey];
    [_lock lock];
    long long total = [[_ramTotals objectForKey:hash] longLongValue];
    if (total <= 0) { [_lock unlock]; return 0; }
    NSMutableData *head = [_ramHeads objectForKey:hash];
    unsigned long long headStart = [[_ramHeadStarts objectForKey:hash] unsignedLongLongValue];
    NSUInteger headOffset = [[_ramHeadOffsets objectForKey:hash] unsignedIntegerValue];
    unsigned long long available = headStart;
    if (head != nil && [head length] > headOffset) available += (unsigned long long)([head length] - headOffset);
    // Head may start at 0 with no chunks yet; otherwise verify chunk 0..N are present.
    unsigned long long chunkCount = headStart / PPVideoChunkBytes;
    unsigned long long contiguousChunks = 0;
    while (contiguousChunks < chunkCount) {
        NSString *key = [self ramChunkKeyForHash:hash index:contiguousChunks];
        if ([_ramChunks objectForKey:key] == nil) break;
        contiguousChunks += 1;
    }
    if (contiguousChunks < chunkCount) available = contiguousChunks * PPVideoChunkBytes;
    if (available > (unsigned long long)total) available = (unsigned long long)total;
    [_lock unlock];
    return (NSUInteger)available;
}

- (NSData *)ramReadForHash:(NSString *)hash offset:(unsigned long long)offset maxLength:(NSUInteger)maxLength outLength:(NSUInteger *)outLength outTotalLength:(long long *)outTotalLength {
    [_lock lock];
    long long total = [[_ramTotals objectForKey:hash] longLongValue];
    if (total <= 0) total = [[_totals objectForKey:hash] longLongValue];
    if (total <= 0) { [_lock unlock]; return nil; }
    NSUInteger cap = MIN(maxLength, PPVideoMaxServeBytes);
    NSMutableData *result = [NSMutableData data];
    NSMutableArray *touched = [NSMutableArray array];
    NSMutableData *head = [_ramHeads objectForKey:hash];
    unsigned long long headStart = [[_ramHeadStarts objectForKey:hash] unsignedLongLongValue];
    NSUInteger headOffset = [[_ramHeadOffsets objectForKey:hash] unsignedIntegerValue];
    NSUInteger headAvail = (head != nil && [head length] > headOffset) ? ([head length] - headOffset) : 0;
    unsigned long long cursor = offset;
    if (headAvail > 0 && cursor >= headStart && cursor < headStart + (unsigned long long)headAvail && [result length] < cap) {
        NSUInteger within = (NSUInteger)(cursor - headStart);
        NSUInteger take = MIN(headAvail - within, cap - [result length]);
        [result appendBytes:(const unsigned char *)[head bytes] + headOffset + within length:take];
        cursor += take;
    }
    unsigned long long chunkIndex = cursor / PPVideoChunkBytes;
    unsigned long long within = cursor % PPVideoChunkBytes;
    while ([result length] < cap && chunkIndex * PPVideoChunkBytes < (unsigned long long)total) {
        NSString *key = [self ramChunkKeyForHash:hash index:chunkIndex];
        NSData *chunk = [_ramChunks objectForKey:key];
        if (chunk == nil || within >= (unsigned long long)[chunk length]) break;
        NSUInteger take = MIN((NSUInteger)[chunk length] - (NSUInteger)within, cap - [result length]);
        [result appendBytes:(const unsigned char *)[chunk bytes] + within length:take];
        [touched addObject:key];
        if (take < [chunk length] - (NSUInteger)within) break;
        chunkIndex += 1;
        within = 0;
    }
    for (NSString *key in touched) [self ramTouchKeyLocked:key];
    if ([result length] == 0) { [_lock unlock]; return nil; }
    _ramHitCount += 1;
    if (outLength) *outLength = [result length];
    if (outTotalLength) *outTotalLength = total;
    NSData *copy = [result copy];
    [_lock unlock];
    return copy;
}

- (void)ramPopulateFromDiskResult:(NSData *)data hash:(NSString *)hash offset:(unsigned long long)offset served:(NSUInteger)served total:(long long)total {
    if (data == nil || served == 0 || total <= 0) return;
    if (offset % PPVideoChunkBytes != 0) return;
    NSUInteger pos = 0;
    unsigned long long index = offset / PPVideoChunkBytes;
    [_lock lock];
    if (_generation == 0) { [_lock unlock]; return; }
    while (pos < served) {
        NSUInteger remain = served - pos;
        unsigned long long chunkRemain = (unsigned long long)total - index * PPVideoChunkBytes;
        NSUInteger expected = (NSUInteger)MIN((unsigned long long)PPVideoChunkBytes, chunkRemain);
        if (remain < expected) break;
        NSData *chunk = [data subdataWithRange:NSMakeRange(pos, expected)];
        [self ramPutChunkLocked:chunk hash:hash index:index total:total];
        pos += expected;
        index += 1;
    }
    [_lock unlock];
}

#pragma mark - Store (I/O queue)

- (void)storeOnIO:(NSData *)data
           offset:(unsigned long long)offset
             hash:(NSString *)hash
      totalLength:(long long)totalLength
       generation:(unsigned long long)generation {
    NSFileManager *fm = [NSFileManager defaultManager];
    [_lock lock];
    BOOL stale = (generation != _generation);
    BOOL needInit = !_usageInitialized;
    [_lock unlock];
    if (stale) return;
    if (needInit) (void)[self reconcileOnIO];
    if (![fm createDirectoryAtPath:_directory withIntermediateDirectories:YES attributes:nil error:NULL] &&
        ![fm fileExistsAtPath:_directory]) return;
    if (totalLength > 0) [self saveTotalLength:totalLength hash:hash];
    NSUInteger processed = 0;
    NSUInteger length = [data length];
    long long total = totalLength > 0 ? totalLength : [self totalLengthForHash:hash];
    while (processed < length) {
        [_lock lock];
        stale = (generation != _generation);
        [_lock unlock];
        if (stale) return;
        unsigned long long absolute = offset + (unsigned long long)processed;
        if (total > 0 && absolute >= (unsigned long long)total) break;
        unsigned long long index = absolute / PPVideoChunkBytes;
        unsigned long long within = absolute % PPVideoChunkBytes;
        NSUInteger take = (NSUInteger)MIN((unsigned long long)(length - processed), PPVideoChunkBytes - within);
        if (total > 0 && absolute + take > (unsigned long long)total) {
            take = (NSUInteger)((unsigned long long)total - absolute);
        }
        if (take == 0) break;
        NSString *chunkName = [NSString stringWithFormat:@"%@_%08llu.chunk", hash, index];
        NSString *partName = [NSString stringWithFormat:@"%@_%08llu.part", hash, index];
        NSString *chunkPath = [self pathForHash:hash suffix:[NSString stringWithFormat:@"_%08llu.chunk", index]];
        NSString *partPath = [self pathForHash:hash suffix:[NSString stringWithFormat:@"_%08llu.part", index]];
        if ([fm fileExistsAtPath:chunkPath]) {
            // A completed chunk is immutable. Ignore overlapping upstream copies.
            processed += take;
            continue;
        }
        NSDictionary *partAttributes = [fm attributesOfItemAtPath:partPath error:NULL];
        unsigned long long partSize = [[partAttributes objectForKey:NSFileSize] unsignedLongLongValue];
        unsigned long long expected = PPVideoChunkBytes;
        if (total > 0 && (index + 1) * PPVideoChunkBytes >= (unsigned long long)total) {
            expected = (unsigned long long)total - index * PPVideoChunkBytes;
        }
        if (partSize > expected) {
            if ([fm removeItemAtPath:partPath error:NULL]) {
                [_lock lock];
                if (partSize <= _cachedBytes) _cachedBytes -= partSize; else _cachedBytes = 0;
                [_knownFileSizes removeObjectForKey:partName];
                [_lock unlock];
            }
            partSize = 0;
        }
        // Only append data that directly continues the contiguous prefix of
        // this chunk; a hole must never be exposed as a complete chunk.
        if (within > partSize) { processed += take; continue; }
        unsigned long long segmentEnd = within + (unsigned long long)take;
        if (segmentEnd <= partSize) { processed += take; continue; }
        NSUInteger skip = (NSUInteger)(partSize > within ? partSize - within : 0);
        if (skip >= take) { processed += take; continue; }
        NSData *tail = [data subdataWithRange:NSMakeRange(processed + skip, take - skip)];
        unsigned long long oldPartSize = partSize;
        BOOL wrote = NO;
        if (oldPartSize == 0) {
            wrote = [tail writeToFile:partPath atomically:YES];
        } else {
            if (![fm fileExistsAtPath:partPath]) (void)[fm createFileAtPath:partPath contents:nil attributes:nil];
            NSFileHandle *handle = [NSFileHandle fileHandleForUpdatingAtPath:partPath];
            if (handle != nil) {
                @try {
                    [handle seekToFileOffset:oldPartSize];
                    [handle writeData:tail];
                    wrote = YES;
                } @catch (NSException *exception) {
                    (void)exception;
                } @finally {
                    [handle closeFile];
                }
            }
        }
        if (!wrote) { processed += take; continue; }
        NSDictionary *afterAttrs = [fm attributesOfItemAtPath:partPath error:NULL];
        unsigned long long newPartSize = [[afterAttrs objectForKey:NSFileSize] unsignedLongLongValue];
        if (newPartSize > oldPartSize) {
            unsigned long long delta = newPartSize - oldPartSize;
            [_lock lock];
            if (generation == _generation) {
                _cachedBytes += delta;                       // .part on disk is accounted immediately
                [_knownFileSizes setObject:@(newPartSize) forKey:partName];
            }
            [_lock unlock];
        }
        partSize = newPartSize;
        if (partSize >= expected) {
            [_lock lock];
            stale = (generation != _generation);
            [_lock unlock];
            if (stale) return;
            (void)[fm removeItemAtPath:chunkPath error:NULL];
            if ([fm moveItemAtPath:partPath toPath:chunkPath error:NULL]) {
                (void)[fm setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:chunkPath error:NULL];
                [_lock lock];
                if (generation == _generation) {
                    NSNumber *known = [_knownFileSizes objectForKey:partName];
                    [_knownFileSizes removeObjectForKey:partName];
                    [_knownFileSizes setObject:@(partSize) forKey:chunkName];
                    // Sealing only adds the delta between what was already
                    // accounted for the .part and the real on-disk chunk size.
                    unsigned long long already = [known unsignedLongLongValue];
                    if (partSize > already && already < _cachedBytes + partSize) {
                        // already is included in _cachedBytes; add only the growth.
                        if (already <= partSize) _cachedBytes += (partSize - already);
                    } else if (known == nil) {
                        _cachedBytes += partSize;
                    }
                    _bytesStored += partSize;
                }
                [_lock unlock];
            }
        }
        processed += take;
    }
    NSTimeInterval now = CFAbsoluteTimeGetCurrent();
    [_lock lock];
    _storeCounter += 1;
    BOOL shouldSweep = (_storeCounter % PPVideoSweepEveryNStores == 0 && (now - _lastSweepAt) >= PPVideoSweepMinInterval);
    if (shouldSweep) _lastSweepAt = now;
    unsigned long long accounted = _cachedBytes;
    unsigned long long limit = _maxDiskBytes > 0 ? _maxDiskBytes : PPVideoDefaultMaxBytes;
    [_lock unlock];
    if (accounted > limit) [self evictIfNeededOnIO:NO];
    else if (shouldSweep) [self sweepOrphansOnIO];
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
    NSString *hash = [self cachedHashForMediaKey:mediaKey];
    NSUInteger length = [data length];
    [self ramIngestData:data offset:offset hash:hash totalLength:totalLength generation:generation];
    // v1.2.0: best-effort acceleration cache with a bounded in-flight queue.
    // The proxy can deliver far more data than the contiguous-prefix rule can
    // store (AVPlayer reads a long video out of order during startup). Without
    // a bound those queued chunks would stay retained in memory and inflate RSS
    // (switch5 delta 2->5 regressed to 22.6 MB). Drop new chunks while the I/O
    // backlog exceeds 1 MB; playback never depends on the cache.
    BOOL skip = NO;
    [_lock lock];
    if (generation != _generation || _queuedStoreBytes >= 2ULL * 1024ULL * 1024ULL) {
        skip = YES;
    } else {
        // Quick pre-filter using the in-memory file-size index (no disk I/O):
        // skip immutable chunks and out-of-order data that cannot be appended.
        unsigned long long index = offset / PPVideoChunkBytes;
        unsigned long long within = offset % PPVideoChunkBytes;
        NSString *chunkName = [NSString stringWithFormat:@"%@_%08llu.chunk", hash, index];
        NSString *partName = [NSString stringWithFormat:@"%@_%08llu.part", hash, index];
        if ([_knownFileSizes objectForKey:chunkName] != nil) {
            skip = YES;
        } else {
            NSNumber *knownPart = [_knownFileSizes objectForKey:partName];
            unsigned long long partSize = knownPart != nil ? [knownPart unsignedLongLongValue] : 0;
            if (within > partSize) skip = YES;
        }
        if (!skip) _queuedStoreBytes += (unsigned long long)length;
    }
    [_lock unlock];
    if (skip) return;
    NSData *payload = [data copy];
    dispatch_async(_ioQueue, ^{
        @autoreleasepool {
            [self storeOnIO:payload offset:offset hash:hash totalLength:totalLength generation:generation];
            [self->_lock lock];
            unsigned long long queued = self->_queuedStoreBytes;
            self->_queuedStoreBytes = (queued >= (unsigned long long)length) ? (queued - (unsigned long long)length) : 0;
            [self->_lock unlock];
        }
    });
}

#pragma mark - Read (I/O queue, lock never held across disk)

- (NSData *)readCachedDataOnIOForHash:(NSString *)hash
                               offset:(unsigned long long)offset
                            maxLength:(NSUInteger)maxLength
                           outLength:(NSUInteger *)outLength
                         outTotalLength:(long long *)outTotalLength {
    if (outLength) *outLength = 0;
    if (outTotalLength) *outTotalLength = 0;
    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm fileExistsAtPath:_directory]) return nil;
    long long total = [self totalLengthForHash:hash];
    if (total <= 0) return nil;
    unsigned long long index = offset / PPVideoChunkBytes;
    unsigned long long within = offset % PPVideoChunkBytes;
    NSString *chunkPath = [self chunkPathForHash:hash index:index part:NO];
    NSData *first = [NSData dataWithContentsOfFile:chunkPath];
    if ([first length] == 0 || within >= (unsigned long long)[first length] ||
        (within == 0 && [first length] < (NSUInteger)MIN(PPVideoChunkBytes, (unsigned long long)total))) {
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
    if ([result length] == 0) return nil;
    // LRU touch on the served chunk (async on write queue so reads return immediately).
    dispatch_async(_ioQueue, ^{
        @autoreleasepool {
            (void)[[NSFileManager defaultManager] setAttributes:@{NSFileModificationDate: [NSDate date]} ofItemAtPath:chunkPath error:NULL];
        }
    });
    if (outLength) *outLength = [result length];
    if (outTotalLength) *outTotalLength = total;
    return [result copy];
}

- (NSData *)cachedDataForMediaKey:(NSString *)mediaKey
                           offset:(unsigned long long)offset
                        maxLength:(NSUInteger)maxLength
                        outLength:(NSUInteger *)outLength
                      totalLength:(long long *)outTotalLength {
    if (outLength) *outLength = 0;
    if (outTotalLength) *outTotalLength = 0;
    if ([mediaKey length] == 0 || maxLength == 0) return nil;
    NSString *hash = [self cachedHashForMediaKey:mediaKey];
    __block NSData *result = nil;
    __block NSUInteger served = 0;
    __block long long total = 0;
    result = [self ramReadForHash:hash offset:offset maxLength:maxLength outLength:&served outTotalLength:&total];
    if (result == nil) {
        // Dedicated read queue keeps local Range hits unblocked by pending
        // .part writes, evictions, or orphan sweeps on _ioQueue.
        if ([self onIOQueue]) {
            @autoreleasepool {
                result = [self readCachedDataOnIOForHash:hash offset:offset maxLength:maxLength outLength:&served outTotalLength:&total];
            }
        } else {
            dispatch_sync(_readIOQueue, ^{
                @autoreleasepool {
                    result = [self readCachedDataOnIOForHash:hash offset:offset maxLength:maxLength outLength:&served outTotalLength:&total];
                }
            });
        }
        if (result != nil) [self ramPopulateFromDiskResult:result hash:hash offset:offset served:served total:total];
    }
    // RAM path already reset the result; keep hit/miss accounting in one place.
    [_lock lock];
    if (result == nil) {
        _missCount += 1;
    } else {
        _hitCount += 1;
        _bytesServed += (unsigned long long)served;
    }
    [_lock unlock];
    if (result != nil) {
        if (outLength) *outLength = served;
        if (outTotalLength) *outTotalLength = total;
    }
    return result;
}

#pragma mark - Prefetch

- (BOOL)hasCompleteFirstChunkForMediaKey:(NSString *)mediaKey {
    if ([mediaKey length] == 0) return NO;
    NSString *hash = [self cachedHashForMediaKey:mediaKey];
    return [[NSFileManager defaultManager] fileExistsAtPath:[self chunkPathForHash:hash index:0 part:NO]];
}

- (void)schedulePrefetchWithMediaKey:(NSString *)mediaKey candidates:(NSArray *)candidates {
    if ([mediaKey length] == 0 || [candidates count] == 0) return;
    if ([self hasCompleteFirstChunkForMediaKey:mediaKey]) return;
    [_lock lock];
    if ([_prefetchKeys containsObject:mediaKey]) { [_lock unlock]; return; }
    [_prefetchKeys addObject:mediaKey];
    unsigned long long epoch = _prefetchEpoch;
    [_lock unlock];
    NSString *candidate = [[candidates objectAtIndex:0] copy];
    unsigned long long prefetchGeneration = [self generation];
    NSDictionary *headers = @{
        @"User-Agent": PPAPIUserAgentWeb,
        @"Referer": PPAPIReferer,
        @"Accept-Encoding": @"identity",
        @"Range": [NSString stringWithFormat:@"bytes=0-%lu", (unsigned long)(PPVideoPrefetchBytes - 1)]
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
                    [_lock lock]; BOOL stale = (epoch != strongSelf->_prefetchEpoch); [_lock unlock];
                    if (!stale && offset == 0) {
                        [strongSelf storeUpstreamData:payload offset:0 mediaKey:mediaKey totalLength:total generation:prefetchGeneration];
#ifdef ENABLE_AUTOTEST
                        PPPerfTraceMark(@"prefetch_store", [NSString stringWithFormat:@"bytes=%lu total=%lld ram_prefix=%lu", (unsigned long)[payload length], total, (unsigned long)[strongSelf ramPrefixBytesForMediaKey:mediaKey]]);
#endif
                    }
                }
                [strongSelf->_lock lock];
                if (epoch == strongSelf->_prefetchEpoch) [strongSelf->_prefetchKeys removeObject:mediaKey];
                [strongSelf->_lock unlock];
            }
        });
    }];
}

- (void)clearRAMCache {
    [_lock lock];
    [_ramChunks removeAllObjects];
    [_ramOrder removeAllObjects];
    [_ramTotals removeAllObjects];
    [_ramHeads removeAllObjects];
    [_ramHeadStarts removeAllObjects];
    [_ramHeadOffsets removeAllObjects];
    [_ramIngested removeAllObjects];
    _ramBytes = 0;
    _ramHitCount = 0;
    [_lock unlock];
}

- (BOOL)isPrefetchingMediaKey:(NSString *)mediaKey {
    if ([mediaKey length] == 0) return NO;
    [_lock lock];
    BOOL active = [_prefetchKeys containsObject:mediaKey];
    [_lock unlock];
    return active;
}

- (void)cancelPrefetches {
    [_lock lock];
    _prefetchEpoch += 1;
    [_prefetchKeys removeAllObjects];
    [_lock unlock];
}

#pragma mark - Maintenance

- (void)flushDiskOperations {
    if ([self onIOQueue]) return;
    dispatch_sync(_ioQueue, ^{});
}

- (unsigned long long)reconcileDiskUsage {
    __block unsigned long long total = 0;
    if ([self onIOQueue]) return [self reconcileOnIO];
    dispatch_sync(_ioQueue, ^{ total = [self reconcileOnIO]; });
    return total;
}

- (unsigned long long)onDiskUsageBytes {
    __block unsigned long long total = 0;
    dispatch_sync(_ioQueue, ^{ total = [self scanDirectoryOnIO:nil]; });
    return total;
}

- (void)clearAllCache {
    [_lock lock];
    _generation += 1;
    _prefetchEpoch += 1;
    [_ramChunks removeAllObjects];
    [_ramOrder removeAllObjects];
    [_ramTotals removeAllObjects];
    [_ramHeads removeAllObjects];
    [_ramHeadStarts removeAllObjects];
    [_ramHeadOffsets removeAllObjects];
    [_ramIngested removeAllObjects];
    [_hashCache removeAllObjects];
    _ramBytes = 0;
    _ramHitCount = 0;
    [_prefetchKeys removeAllObjects];
    [_totals removeAllObjects];
    [_knownFileSizes removeAllObjects];
    _hitCount = 0;
    _missCount = 0;
    _bytesServed = 0;
    _bytesStored = 0;
    _cachedBytes = 0;
    _queuedStoreBytes = 0;
    _usageInitialized = YES;
    [_lock unlock];
    dispatch_async(_ioQueue, ^{
        @autoreleasepool {
            (void)[[NSFileManager defaultManager] removeItemAtPath:self->_directory error:NULL];
        }
    });
}

- (void)setMaxDiskBytes:(unsigned long long)maxDiskBytes {
    [_lock lock];
    _maxDiskBytes = maxDiskBytes > 0 ? maxDiskBytes : PPVideoDefaultMaxBytes;
    unsigned long long limit = _maxDiskBytes;
    BOOL needInit = !_usageInitialized;
    unsigned long long accounted = _cachedBytes;
    [_lock unlock];
    // Eviction runs on the private I/O queue; wait for it so the caller (and
    // the settings UI) observes the new, bounded usage on return. The global
    // lock is never held while scanning or deleting files.
    if ([self onIOQueue]) {
        if (needInit) (void)[self reconcileOnIO];
        [self evictIfNeededOnIO:YES];
        return;
    }
    dispatch_sync(_ioQueue, ^{
        @autoreleasepool {
            if (needInit) (void)[self reconcileOnIO];
            if (needInit || accounted > limit) [self evictIfNeededOnIO:YES];
        }
    });
}

@end
