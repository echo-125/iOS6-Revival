#import <Foundation/Foundation.h>

// Bounded (default 256 MB) temporary chunk cache for video startup/seek.
// Lives in Library/Caches/PPVideoAccelCache; this is NOT offline download.
//
// v1.2.0 (audit P1-1 + P1-2):
//  * Every byte that lands in *.part is accounted immediately; sealing a *.part
//    into *.chunk only adds the delta. Cold start performs one disk reconcile.
//  * All disk reads/writes/eviction/sweeps run on a private serial I/O queue;
//    the global NSLock only guards in-memory counters/indexes (never disk I/O).
//  * Eviction is a single directory scan sorted by modification time (LRU),
//    no nested enumeration and no O(n^2) metadata pass.
@interface PPVideoAccelCache : NSObject

@property (nonatomic, assign) unsigned long long maxDiskBytes;
// Accounted bytes (chunk + part). Lock-only, never touches disk.
@property (nonatomic, assign, readonly) unsigned long long currentDiskUsageBytes;
@property (nonatomic, assign, readonly) NSUInteger hitCount;
@property (nonatomic, assign, readonly) NSUInteger missCount;
@property (nonatomic, assign, readonly) unsigned long long bytesServedFromCache;
@property (nonatomic, assign, readonly) unsigned long long bytesStored;
@property (nonatomic, copy, readonly) NSString *directoryPath;
@property (nonatomic, assign, readonly) unsigned long long generation;
// v1.3.1: RAM hot-chunk LRU (default 24 MB) for hot startup and repeat seek.
@property (nonatomic, assign, readonly) unsigned long long currentRAMUsageBytes;
@property (nonatomic, assign, readonly) NSUInteger ramHitCount;

+ (instancetype)sharedCache;
+ (NSString *)mediaKeyForBvid:(NSString *)bvid cid:(long long)cid qn:(NSInteger)qn;

// Streams are anchored at chunk-aligned 256 KB boundaries. Partial chunks live
// in *.part files and become visible as *.chunk only once complete.
- (void)storeUpstreamData:(NSData *)data
                   offset:(unsigned long long)offset
                 mediaKey:(NSString *)mediaKey
              totalLength:(long long)totalLength;
- (void)storeUpstreamData:(NSData *)data
                   offset:(unsigned long long)offset
                 mediaKey:(NSString *)mediaKey
              totalLength:(long long)totalLength
               generation:(unsigned long long)generation;
- (NSData *)cachedDataForMediaKey:(NSString *)mediaKey
                           offset:(unsigned long long)offset
                        maxLength:(NSUInteger)maxLength
                        outLength:(NSUInteger *)outLength
                      totalLength:(long long *)outTotalLength;
- (void)schedulePrefetchWithMediaKey:(NSString *)mediaKey candidates:(NSArray *)candidates;
- (void)clearAllCache;
// Releases only RAM buffered chunks/heads; disk cache is kept.
- (void)clearRAMCache;
- (BOOL)isPrefetchingMediaKey:(NSString *)mediaKey;
// Lock-only contiguous RAM prefix length (offset 0) available for a media key.
- (NSUInteger)ramPrefixBytesForMediaKey:(NSString *)mediaKey;
- (void)cancelPrefetches;

// Blocks until every queued disk operation has finished (diagnostics/tests).
- (void)flushDiskOperations;
// Flushes the I/O queue, rescans the cache directory once, repairs the
// in-memory accounting to match disk and returns the on-disk byte total.
- (unsigned long long)reconcileDiskUsage;
// Number of bytes of chunk+part files currently present on disk (I/O queue).
- (unsigned long long)onDiskUsageBytes;

@end
