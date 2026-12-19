#import <Foundation/Foundation.h>

@interface PPVideoProxyServer : NSObject

@property (nonatomic, assign, readonly, getter=isRunning) BOOL running;
@property (nonatomic, assign, readonly) unsigned short port;
@property (nonatomic, assign, readonly) NSUInteger activeConnectionCount;
@property (nonatomic, assign, readonly) NSUInteger peakConcurrentConnectionCount;
@property (nonatomic, assign, readonly) NSUInteger totalRequestCount;
@property (nonatomic, assign, readonly) NSUInteger partialResponseCount;
@property (nonatomic, assign, readonly) NSUInteger upstreamSwitchCount;
@property (nonatomic, assign, readonly) unsigned long long bytesForwarded;
@property (nonatomic, assign, readonly) NSUInteger rejectedConnectionCount;

+ (instancetype)sharedServer;
- (BOOL)startWithError:(NSError **)error;
- (void)stop;

// Registers one AVPlayerItem resource. URLs are tried in order when an upstream
// attempt fails before response headers have been sent.
// v1.4.1 (review P2-04): per-session HTTP headers were accepted but ignored;
// upstream requests use PPNetworkClient's default header set, so the parameter
// is gone to stop implying otherwise.
- (NSDictionary *)registerURLs:(NSArray *)candidateURLs
                   contentType:(NSString *)contentType;
- (NSDictionary *)registerURLs:(NSArray *)candidateURLs
                   contentType:(NSString *)contentType
                      cacheKey:(NSString *)cacheKey;
- (NSString *)localURLForToken:(NSString *)token;
- (void)invalidateToken:(NSString *)token;
- (void)invalidateAll;

#ifdef ENABLE_AUTOTEST
+ (long)ppConnectionsCreated;
+ (long)ppConnectionsDealloced;
#endif
@end
