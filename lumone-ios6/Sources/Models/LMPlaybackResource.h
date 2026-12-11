#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LMResourceKind) {
	LMResourceKindDirectURL = 0, // playable directly (local file, or plain URL)
	LMResourceKindProxied   = 1, // must go through the loopback media proxy
};

// One concrete, playable resource for one song. A song may have several
// candidates (official/kuwo/kugou, different bitrates), each of which can expire
// and each of which may carry mandatory headers. Making it an object lets the
// playback layer reason about candidates instead of special-casing sources.
@interface LMPlaybackResource : NSObject

@property (nonatomic, copy)   NSString *urlString;
@property (nonatomic, copy)   NSString *mime;            // audio/mpeg | audio/mp4
@property (nonatomic, assign) NSInteger bitrate;
@property (nonatomic, copy)   NSString *source;          // netease|pyncmd|kuwo|kugou|local
@property (nonatomic, assign) BOOL isTrial;
@property (nonatomic, assign) NSTimeInterval expiresAt;  // 0 = never
@property (nonatomic, assign) LMResourceKind kind;
@property (nonatomic, copy)   NSDictionary *requiredHeaders;

- (BOOL)isExpiredAt:(NSTimeInterval)now;
- (BOOL)isUsableAt:(NSTimeInterval)now;

@end
