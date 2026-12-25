#import <Foundation/Foundation.h>

typedef void (^RRRelayMetadataBlock)(NSString *streamTitle);
typedef void (^RRRelayStatusBlock)(NSInteger httpStatus, NSString *contentType, NSInteger metaint);
// stage: 1 = upstream HTTP 200 headers received, 2 = audio chunks receiving (throttled 0.3s)
typedef void (^RRRelayProgressBlock)(NSInteger stage, long long bytesForwarded, NSTimeInterval elapsed);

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
@property (nonatomic, readonly) NSInteger rxPulseCount;

+ (instancetype)sharedRelay;

- (BOOL)startIfNeeded;
- (void)stop;

- (NSURL *)registerStreamURL:(NSString *)upstreamURL
                       isHLS:(BOOL)isHLS
                  onMetadata:(RRRelayMetadataBlock)onMetadata
                    onStatus:(RRRelayStatusBlock)onStatus
                       token:(NSString **)outToken;

- (NSURL *)registerStreamURL:(NSString *)upstreamURL
                       isHLS:(BOOL)isHLS
                  onMetadata:(RRRelayMetadataBlock)onMetadata
                    onStatus:(RRRelayStatusBlock)onStatus
                  onProgress:(RRRelayProgressBlock)onProgress
                       token:(NSString **)outToken;

- (void)invalidateToken:(NSString *)token;
- (void)setReferer:(NSString *)referer forToken:(NSString *)token;
- (void)resetStats;

// Live telemetry (1s sliding window) + audio-energy visualizer samples
- (double)recentKBps;
- (CGFloat)latestAudioEnergy;
- (CGFloat)audioEnergyDelayedBy:(NSTimeInterval)delaySeconds;

// Optional upstream HTTPS handler hook (wired in M2 with LegacyNetworkKit).
- (void)configureTLSClient:(id)lnkClient;

@end