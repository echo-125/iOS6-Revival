#import <Foundation/Foundation.h>

@class LMTrack;
@class LMPlaybackResource;

// Provider-agnostic error model shared by every music source.
extern NSString *const LMProviderErrorDomain;

typedef NS_ENUM(NSInteger, LMProviderErrorCode) {
	LMProviderErrorNeedsLogin = 9001, // biz code 301 / not logged in
	LMProviderErrorAuth        = 9002, // HTTP 401/403
	LMProviderErrorNetwork     = 9003, // transport / TLS / timeout
	LMProviderErrorBusiness    = 9004, // other non-200 biz code
	LMProviderErrorParse       = 9005, // malformed payload
};

// A pluggable music source. P2 only implements NetEase; P5 adds pyncmd/kuwo/kugou.
@protocol LMProviderProtocol <NSObject>

@property (nonatomic, readonly, copy) NSString *providerIdentifier;

- (BOOL)isLoggedIn;
- (void)logout;

// Resolve one concrete playable resource for a track. Implementations must not
// silently fall back to cleartext when credentials are involved.
- (void)resolvePlaybackResourceForTrack:(LMTrack *)track
                             completion:(void (^)(LMPlaybackResource *resource, NSError *error))completion;

@end
