#import "LMAudioProxySession.h"

const NSTimeInterval kLMAudioProxySessionTTLSeconds = 1500.0;

NSDictionary *LMAudioProxySanitizeHeadersPublic(NSDictionary *headers) {
	if (![headers isKindOfClass:[NSDictionary class]]) {
		return @{};
	}
	NSSet *allowed = [NSSet setWithObjects:
		@"user-agent", @"referer", @"cookie", @"authorization", nil];
	NSMutableDictionary *out = [NSMutableDictionary dictionary];
	for (id rawName in headers) {
		// Header keys come from provider JSON; a number or NSNull key would make
		// -lowercaseString an unrecognized selector and take the proxy down.
		if (![rawName isKindOfClass:[NSString class]]) {
			continue;
		}
		NSString *name = [(NSString *)rawName lowercaseString];
		if (![allowed containsObject:name]) {
			continue;
		}
		id value = [headers objectForKey:rawName];
		if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
			out[name] = value;
		}
	}
	return out;
}

// The session is read by the proxy's request thread and mutated by re-resolve
// attempts coming from AVFoundation's connection threads. All mutable state is
// guarded by `_lock`, and a re-resolve in flight is shared rather than repeated.
@interface LMAudioProxySession () {
	NSLock *_lock;
	BOOL _resolving;
	BOOL _reResolveFailed;
}
- (BOOL)hasFailedReResolve;
- (BOOL)waitForResolution;
@end

@implementation LMAudioProxySession

- (instancetype)initWithToken:(NSString *)token
						  url:(NSString *)url
					  headers:(NSDictionary *)headers
					  trackId:(NSString *)trackId
				  contentType:(NSString *)contentType
					expiresAt:(NSTimeInterval)expiresAt {
	self = [super init];
	if (self) {
		_lock = [[NSLock alloc] init];
		_token = [token copy];
		_originalURL = [url copy];
		_upstreamHeaders = [LMAudioProxySanitizeHeadersPublic(headers) copy];
		_trackId = [trackId copy];
		_contentType = [contentType copy];
		_createdAt = CFAbsoluteTimeGetCurrent();
		_expiresAt = expiresAt;
		_state = LMAudioProxySessionStateActive;
	}
	return self;
}

- (BOOL)isExpiredNow {
	[_lock lock];
	NSTimeInterval expires = _expiresAt;
	[_lock unlock];
	return (CFAbsoluteTimeGetCurrent() >= expires);
}

// True once a re-resolve attempt has failed: the session will never come back,
// so callers must answer 410 immediately instead of retrying on every Range
// request and stalling playback for the full resolve timeout each time.
- (BOOL)hasFailedReResolve {
	[_lock lock];
	BOOL failed = _reResolveFailed;
	[_lock unlock];
	return failed;
}

- (BOOL)waitForResolution {
	// Bounded wait: if the in-flight attempt is slow, fail over to the caller's
	// own verdict rather than blocking a socket thread indefinitely.
	NSTimeInterval deadline = CFAbsoluteTimeGetCurrent() + 12.0;
	while (CFAbsoluteTimeGetCurrent() < deadline) {
		[_lock lock];
		BOOL resolving = _resolving;
		LMAudioProxySessionState state = _state;
		[_lock unlock];
		if (!resolving) {
			return (state == LMAudioProxySessionStateActive && ![self isExpiredNow]);
		}
		[NSThread sleepForTimeInterval:0.05];
	}
	return NO;
}

// Refreshes the upstream URL/headers and pushes expiresAt forward. AVFoundation
// keeps a single local URL for the whole item, so a session that never extends
// its TTL goes 410 in the middle of a long track (the provider hands out URLs
// valid for 1200 s, but the proxy default was 600 s).
- (BOOL)performReResolve {
	LMAudioProxyReResolveBlock block = nil;
	[_lock lock];
	if (_resolving) {
		// Someone else is already asking the provider: share their result by
		// waiting for the state to settle instead of firing a second request that
		// the CDN may rate-limit.
		[_lock unlock];
		return [self waitForResolution];
	}
	block = _reResolveBlock;
	if (block == nil) {
		_reResolveFailed = YES;
		[_lock unlock];
		return NO;
	}
	_resolving = YES;
	[_lock unlock];

	NSString *newURL = nil;
	NSDictionary *newHeaders = nil;
	BOOL ok = NO;
	@try {
		ok = block(&newURL, &newHeaders);
	} @catch (__unused NSException *e) {
		ok = NO;
	}

	[_lock lock];
	_resolving = NO;
	if (ok && [newURL isKindOfClass:[NSString class]] && [newURL length] > 0) {
		_originalURL = [newURL copy];
		if (newHeaders != nil) {
			// Re-sanitize: the provider can return a fresh header set, and the
			// proxy must only ever forward the allow-listed names.
			_upstreamHeaders = [LMAudioProxySanitizeHeadersPublic(newHeaders) copy];
		}
		// A successful re-resolve restarts the clock. Without this the session
		// stayed logically expired and the very next Range request answered 410.
		_expiresAt = CFAbsoluteTimeGetCurrent() + kLMAudioProxySessionTTLSeconds;
		_state = LMAudioProxySessionStateActive;
		_reResolveFailed = NO;
		[_lock unlock];
		return YES;
	}
	_state = LMAudioProxySessionStateExpired;
	_reResolveFailed = YES;
	[_lock unlock];
	return NO;
}

@end
