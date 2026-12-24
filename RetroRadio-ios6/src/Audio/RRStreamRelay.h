#import <Foundation/Foundation.h>

typedef void (^RRRelayMetadataBlock)(NSString *streamTitle);
typedef void (^RRRelayStatusBlock)(NSInteger httpStatus, NSString *contentType, NSInteger metaint);

@interface RRStreamRelay : NSObject

@property (nonatomic, readonly) uint16_t port;
@property (nonatomic, readonly) BOOL isRunning;
@property (nonatomic, readonly) NSInteger activeConnections;
@property (nonatomic, readonly) long long totalBytesForwarded;
@property (nonatomic, readonly) NSInteger icyMetaCount;
@property (nonatomic, readonly) NSInteger lastHTTPStatus;
@property (nonatomic, readonly) NSInteger lastMetaint;
@property (nonatomic, readonly, copy) NSString *lastContentType;
@property (nonatomic, readonly, copy) NSString *lastStreamTitle;
@property (nonatomic, readonly) NSInteger hlsPlaylistHits;
@property (nonatomic, readonly) NSInteger hlsSegmentHits;

+ (instancetype)sharedRelay;

- (BOOL)startIfNeeded;
- (void)stop;

// Registers an upstream stream URL (HTTP, HTTPS, or HLS .m3u8) and returns
// the local loopback URL http://127.0.0.1:<port>/... for AVPlayer.
- (NSURL *)registerStreamURL:(NSString *)upstreamURL
					   isHLS:(BOOL)isHLS
				  onMetadata:(RRRelayMetadataBlock)onMetadata
					onStatus:(RRRelayStatusBlock)onStatus
					   token:(NSString **)outToken;

- (void)invalidateToken:(NSString *)token;
- (void)resetStats;

// Optional upstream HTTPS handler hook (wired in M2 with LegacyNetworkKit).
- (void)configureTLSClient:(id)lnkClient;

@end
