#import <Foundation/Foundation.h>

// v1.3.2 live PoC: a tiny loopback HLS proxy dedicated to live streams.
// Deliberately separate from PPVideoProxyServer / PPVideoAccelCache: live
// segments are streamed straight through and never touch the VOD disk cache.
@interface PPLiveProxyServer : NSObject

@property (nonatomic, assign, readonly, getter=isRunning) BOOL running;
@property (nonatomic, assign, readonly) unsigned short port;
@property (nonatomic, assign, readonly) NSUInteger activeConnectionCount;
@property (nonatomic, assign, readonly) NSUInteger totalRequestCount;
@property (nonatomic, assign, readonly) NSUInteger playlistRequestCount;
@property (nonatomic, assign, readonly) NSUInteger segmentRequestCount;
@property (nonatomic, assign, readonly) NSUInteger upstreamFailureCount;
@property (nonatomic, assign, readonly) unsigned long long bytesForwarded;
@property (nonatomic, assign, readonly) NSTimeInterval firstPlaylistAt;  // CFAbsoluteTime
@property (nonatomic, assign, readonly) NSTimeInterval firstSegmentAt;   // CFAbsoluteTime
@property (nonatomic, assign, readonly) NSUInteger currentMapEntryCount;
@property (nonatomic, assign, readonly) NSUInteger maxMapEntryCount;
@property (nonatomic, assign, readonly) NSUInteger sessionCount;
@property (nonatomic, copy, readonly) NSString *lastError;

+ (instancetype)sharedServer;
- (BOOL)startWithError:(NSError **)error;

// Registers one room's media-playlist URL and returns
// @{@"token": ..., @"localURL": http://127.0.0.1:<port>/live/<token>/index.m3u8}.
- (NSDictionary *)registerUpstreamPlaylistURL:(NSString *)url
                                      headers:(NSDictionary *)headers
                                       roomId:(NSString *)roomId;
// v1.4.0 cold start: hand a freshly fetched upstream media playlist to the
// session so AVPlayer's first index.m3u8 request is answered from memory.
- (BOOL)seedPlaylistCacheForToken:(NSString *)token data:(NSData *)data finalURL:(NSString *)finalURL;
// v1.4.0: pull the seeded playlist exactly once (atomic take + clear).
- (NSData *)takeSeededPlaylistForToken:(NSString *)token finalURL:(NSString **)outFinalURL;
// Read-only counters for the acceptance asserts.
@property (nonatomic, assign, readonly) NSUInteger seededPlaylistHitCount;
@property (nonatomic, assign, readonly) NSUInteger playlistSequenceRegressionCount;
@property (nonatomic, assign, readonly) NSUInteger seededPlaylistExpiredCount;
- (void)invalidateToken:(NSString *)token;
- (void)invalidateAll;

#ifdef ENABLE_AUTOTEST
+ (long)ppConnectionsCreated;
+ (long)ppConnectionsDealloced;
+ (long)ppLiveConnections;
#endif
@end
