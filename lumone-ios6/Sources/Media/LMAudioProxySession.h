#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, LMAudioProxySessionState) {
	LMAudioProxySessionStateActive = 0,
	LMAudioProxySessionStateInvalidated,
	LMAudioProxySessionStateExpired
};

// Called when the coordinator wants a fresh URL for this resource (R03). The
// block should refresh originalURL/upstreamHeaders in place and return YES.
typedef BOOL (^LMAudioProxyReResolveBlock)(NSString **newURL, NSDictionary **newHeaders);

// Resource session: one AVPlayerItem / one registered remote audio URL. It can
// own many short-lived HTTP connections (one per Range request).
@interface LMAudioProxySession : NSObject

@property (nonatomic, readonly, copy) NSString *token;
@property (nonatomic, copy) NSString *originalURL;
@property (nonatomic, copy) NSDictionary *upstreamHeaders;
@property (nonatomic, readonly, copy) NSString *trackId;
@property (nonatomic, readonly, copy) NSString *contentType;
@property (nonatomic, readonly) NSTimeInterval createdAt;
@property (nonatomic, assign) NSTimeInterval expiresAt;
@property (nonatomic, assign) LMAudioProxySessionState state;
@property (nonatomic, copy) LMAudioProxyReResolveBlock reResolveBlock;

- (instancetype)initWithToken:(NSString *)token
						  url:(NSString *)url
					  headers:(NSDictionary *)headers
					  trackId:(NSString *)trackId
				  contentType:(NSString *)contentType
					expiresAt:(NSTimeInterval)expiresAt;

- (BOOL)isExpiredNow;
// Attempts a re-resolve; returns YES when a new URL was applied.
- (BOOL)performReResolve;

@end
