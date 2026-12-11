#import "LMAudioProxySession.h"

@implementation LMAudioProxySession

- (instancetype)initWithToken:(NSString *)token
						  url:(NSString *)url
					  headers:(NSDictionary *)headers
					  trackId:(NSString *)trackId
				  contentType:(NSString *)contentType
					expiresAt:(NSTimeInterval)expiresAt {
	self = [super init];
	if (self) {
		_token = [token copy];
		_originalURL = [url copy];
		_upstreamHeaders = [headers copy];
		_trackId = [trackId copy];
		_contentType = [contentType copy];
		_createdAt = CFAbsoluteTimeGetCurrent();
		_expiresAt = expiresAt;
		_state = LMAudioProxySessionStateActive;
	}
	return self;
}

- (BOOL)isExpiredNow {
	return (CFAbsoluteTimeGetCurrent() >= self.expiresAt);
}

- (BOOL)performReResolve {
	if (self.reResolveBlock == nil) {
		return NO;
	}
	NSString *newURL = nil;
	NSDictionary *newHeaders = nil;
	BOOL ok = self.reResolveBlock(&newURL, &newHeaders);
	if (ok && [newURL length] > 0) {
		self.originalURL = newURL;
		if (newHeaders != nil) {
			self.upstreamHeaders = newHeaders;
		}
		self.state = LMAudioProxySessionStateActive;
		return YES;
	}
	return NO;
}

@end
