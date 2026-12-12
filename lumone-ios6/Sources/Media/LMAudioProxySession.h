#import <Foundation/Foundation.h>

// Session TTL for a registered loopback resource. AVFoundation holds one local
// URL per AVPlayerItem, so the session must outlive a real track (and resume
// after a long pause): the provider's own URLs are valid for ~1200 s, and the
// re-resolve hook extends this further on every refresh.
extern const NSTimeInterval kLMAudioProxySessionTTLSeconds;

typedef NS_ENUM(NSInteger, LMAudioProxySessionState) {
	LMAudioProxySessionStateActive = 0,
	LMAudioProxySessionStateInvalidated,
	LMAudioProxySessionStateExpired
};

// Called when the coordinator wants a fresh URL for this resource (R03). The
// block should fill in newURL/newHeaders and return YES; the session sanitizes
// and applies them, and refreshes its own expiry.
typedef BOOL (^LMAudioProxyReResolveBlock)(NSString **newURL, NSDictionary **newHeaders);

// Filters a provider-supplied header dictionary down to the names the proxy is
// allowed to forward (user-agent/referer/cookie/authorization), dropping
// non-string keys instead of crashing on -lowercaseString.
NSDictionary *LMAudioProxySanitizeHeadersPublic(NSDictionary *headers);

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
// Attempts a re-resolve; returns YES when a new URL was applied (and the TTL was
// pushed forward). Concurrent callers share one in-flight attempt.
- (BOOL)performReResolve;

@end
