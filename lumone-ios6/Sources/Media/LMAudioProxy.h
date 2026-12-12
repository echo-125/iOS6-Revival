#import <Foundation/Foundation.h>

@class LMAudioProxySession;
@class LMAudioProxyConnection;

// Loopback HTTP reverse proxy: AVPlayer -> http://127.0.0.1:PORT/audio/TOKEN
// -> LNK media stream (via the dedicated mediaClient) -> real HTTPS CDN.
// Binds 127.0.0.1 (INADDR_LOOPBACK) only. Never writes audio to disk.
@interface LMAudioProxy : NSObject

@property (nonatomic, readonly) BOOL running;
@property (nonatomic, readonly) unsigned short port;
@property (nonatomic, readonly) NSUInteger resourceSessionCount;
@property (nonatomic, readonly) NSUInteger activeConnectionCount;
@property (nonatomic, readonly) NSUInteger requestCount;
@property (nonatomic, readonly) NSUInteger rangeRequestCount;
@property (nonatomic, readonly) NSUInteger rangeMappingMismatches;
@property (nonatomic, readonly) NSUInteger cancelledTaskCount;
@property (nonatomic, readonly) unsigned long long bytesSent;
@property (nonatomic, readonly) NSInteger maxBufferedBytes;

+ (instancetype)shared;
+ (instancetype)sharedProxy;

- (BOOL)start;
- (void)stop;
// Rebuilds the listener if it is not running (e.g. after background suspension).
- (BOOL)ensureRunning;

// Registers one resource session. Returns @{@"token", @"localURL", @"expiresAt"}.
- (NSDictionary *)registerURL:(NSString *)url
					  headers:(NSDictionary *)headers
					  trackId:(NSString *)trackId
				  contentType:(NSString *)contentType;

- (NSString *)localURLForToken:(NSString *)token;
- (void)invalidateToken:(NSString *)token;
// YES when `token` was issued and then explicitly revoked (answer 410, not 404).
- (BOOL)wasTokenInvalidated:(NSString *)token;
// Clears every session and closes every connection (logout / reset).
- (void)invalidateAll;

// Used by LMAudioProxyConnection (internal).
- (LMAudioProxySession *)sessionForToken:(NSString *)token;
- (void)noteRequest;
- (void)noteRangeRequest;
- (void)noteRangeMappingMismatch;
- (void)noteCancelledTask;
- (void)noteMaxBuffered:(NSInteger)value;
- (void)noteBytesSent:(unsigned long long)value;
- (void)connectionFinished:(LMAudioProxyConnection *)connection;

- (NSArray *)recentRangeRecords;

@end
