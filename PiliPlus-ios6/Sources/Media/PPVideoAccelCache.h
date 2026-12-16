#import <Foundation/Foundation.h>

// Bounded (default 64 MB) temporary chunk cache for video startup/seek.
// Lives in Library/Caches/PPVideoAccelCache; this is NOT offline download.
@interface PPVideoAccelCache : NSObject

@property (nonatomic, assign) unsigned long long maxDiskBytes;
@property (nonatomic, assign, readonly) unsigned long long currentDiskUsageBytes;
@property (nonatomic, assign, readonly) NSUInteger hitCount;
@property (nonatomic, assign, readonly) NSUInteger missCount;
@property (nonatomic, assign, readonly) unsigned long long bytesServedFromCache;
@property (nonatomic, assign, readonly) unsigned long long bytesStored;
@property (nonatomic, copy, readonly) NSString *directoryPath;
@property (nonatomic, assign, readonly) unsigned long long generation;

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

@end
