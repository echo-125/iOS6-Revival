#import "LMAudioProxy.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/time.h>
#include <stdlib.h>
#include <fcntl.h>

#import <Security/Security.h>

#import "LMAudioProxyConnection.h"
#import "LMAudioProxySession.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"

static const int kLMProxyMaxConnections = 16;
static const NSTimeInterval kLMProxySessionTTL = 600.0;

static NSString *LMProxyNewToken(void) {
	unsigned char raw[16];
	if (SecRandomCopyBytes(kSecRandomDefault, sizeof(raw), raw) != 0) {
		for (size_t i = 0; i < sizeof(raw); i++) {
			raw[i] = (unsigned char)(arc4random() & 0xff);
		}
	}
	NSMutableString *hex = [NSMutableString stringWithCapacity:32];
	for (size_t i = 0; i < sizeof(raw); i++) {
		[hex appendFormat:@"%02x", raw[i]];
	}
	return hex;
}

static NSString *LMProxyTokenPrefix(NSString *token) {
	return ([token length] > 6) ? [token substringToIndex:6] : (token ?: @"-");
}

static NSDictionary *LMProxySanitizeHeaders(NSDictionary *headers) {
	if (headers == nil) {
		return @{};
	}
	NSSet *allowed = [NSSet setWithObjects:
		@"user-agent", @"referer", @"cookie", @"authorization", nil];
	NSMutableDictionary *out = [NSMutableDictionary dictionary];
	for (NSString *name in headers) {
		if (![[name lowercaseString] isKindOfClass:[NSString class]]) {
			continue;
		}
		if ([allowed containsObject:[name lowercaseString]]) {
			id value = headers[name];
			if ([value isKindOfClass:[NSString class]] && [value length] > 0) {
				out[[name lowercaseString]] = value;
			}
		}
	}
	return out;
}

@interface LMAudioProxy () {
	int _listenFD;
	BOOL _running;
	unsigned short _port;
	NSLock *_lock;
	NSMutableDictionary *_sessions;
	NSMutableSet *_connections;
	NSMutableArray *_recentRanges;
	NSUInteger _nextConnectionID;
	NSUInteger _requestCount;
	NSUInteger _rangeRequestCount;
	NSUInteger _rangeMappingMismatches;
	NSUInteger _cancelledTaskCount;
	unsigned long long _bytesSent;
	NSInteger _maxBufferedBytes;
}
@end

@implementation LMAudioProxy

+ (instancetype)shared {
	static LMAudioProxy *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMAudioProxy alloc] init];
	});
	return shared;
}

+ (instancetype)sharedProxy { return [self shared]; }

- (id)init {
	self = [super init];
	if (self) {
		_listenFD = -1;
		_lock = [[NSLock alloc] init];
		_sessions = [NSMutableDictionary dictionary];
		_connections = [NSMutableSet set];
		_recentRanges = [NSMutableArray array];
	}
	return self;
}

- (BOOL)running { return _running; }
- (unsigned short)port { return _port; }

- (NSUInteger)resourceSessionCount {
	[_lock lock];
	NSUInteger n = [_sessions count];
	[_lock unlock];
	return n;
}

- (NSUInteger)activeConnectionCount {
	[_lock lock];
	NSUInteger n = [_connections count];
	[_lock unlock];
	return n;
}

- (NSUInteger)requestCount { [_lock lock]; NSUInteger n = _requestCount; [_lock unlock]; return n; }
- (NSUInteger)rangeRequestCount { [_lock lock]; NSUInteger n = _rangeRequestCount; [_lock unlock]; return n; }
- (NSUInteger)rangeMappingMismatches { [_lock lock]; NSUInteger n = _rangeMappingMismatches; [_lock unlock]; return n; }
- (NSUInteger)cancelledTaskCount { [_lock lock]; NSUInteger n = _cancelledTaskCount; [_lock unlock]; return n; }
- (unsigned long long)bytesSent { [_lock lock]; unsigned long long n = _bytesSent; [_lock unlock]; return n; }
- (NSInteger)maxBufferedBytes { [_lock lock]; NSInteger n = _maxBufferedBytes; [_lock unlock]; return n; }

#pragma mark - listener

- (BOOL)start {
	if (_running) {
		return YES;
	}
	int fd = socket(AF_INET, SOCK_STREAM, 0);
	if (fd < 0) {
		LMLog(@"PROXY start: socket failed errno=%d", errno);
		return NO;
	}
	int one = 1;
	setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
	struct sockaddr_in addr;
	memset(&addr, 0, sizeof(addr));
	addr.sin_len = sizeof(addr);
	addr.sin_family = AF_INET;
	addr.sin_port = htons(0);
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 ||
		listen(fd, 16) != 0) {
		LMLog(@"PROXY start: bind/listen failed errno=%d", errno);
		close(fd);
		return NO;
	}
	socklen_t alen = sizeof(addr);
	if (getsockname(fd, (struct sockaddr *)&addr, &alen) != 0) {
		close(fd);
		return NO;
	}
	_listenFD = fd;
	_port = ntohs(addr.sin_port);
	_running = YES;
	LMLog(@"PROXY listening 127.0.0.1:%u", (unsigned int)_port);
	[NSThread detachNewThreadSelector:@selector(acceptLoop) toTarget:self withObject:nil];
	return YES;
}

- (BOOL)ensureRunning {
	[_lock lock];
	BOOL alive = _running && (_listenFD >= 0) && (fcntl(_listenFD, F_GETFL) != -1);
	[_lock unlock];
	if (alive) {
		return YES;
	}
	if (_running) {
		// Half-dead listener (socket closed by the OS after suspension): rebuild.
		[self stop];
	}
	return [self start];
}

- (void)acceptLoop {
	@autoreleasepool {
		while (_running) {
			struct sockaddr_in caddr;
			socklen_t clen = sizeof(caddr);
			int cfd = accept(_listenFD, (struct sockaddr *)&caddr, &clen);
			if (cfd < 0) {
				if (!_running) {
					break;
				}
				if (errno == EINTR) {
					continue;
				}
				// Fatal listener errors: the fd was closed/invalidated while the
				// app was suspended. Stop spinning and let ensureRunning rebuild.
				if (errno == EBADF || errno == ENOTCONN || errno == EINVAL || errno == ENOTSOCK) {
					LMLog(@"PROXY listener died errno=%d; will rebuild on next use", errno);
					_running = NO;
					if (_listenFD >= 0) {
						close(_listenFD);
						_listenFD = -1;
					}
					break;
				}
				LMLog(@"PROXY accept error errno=%d", errno);
				[NSThread sleepForTimeInterval:0.2];
				continue;
			}
			int one = 1;
			setsockopt(cfd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
			struct timeval tv;
			tv.tv_sec = 15;
			tv.tv_usec = 0;
			setsockopt(cfd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
			tv.tv_sec = 10;
			setsockopt(cfd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));

			LMAudioProxyConnection *conn = nil;
			[_lock lock];
			if ([_connections count] >= (NSUInteger)kLMProxyMaxConnections) {
				[_lock unlock];
				LMLog(@"PROXY reject conn (limit %d)", kLMProxyMaxConnections);
				close(cfd);
				continue;
			}
			_nextConnectionID += 1;
			conn = [[LMAudioProxyConnection alloc] initWithFD:cfd
											   connectionID:_nextConnectionID
													  proxy:self];
			[_connections addObject:conn];
			[_lock unlock];
			[conn start];
		}
		LMLog(@"PROXY accept loop exit");
	}
}

- (void)stop {
	if (!_running) {
		return;
	}
	_running = NO;
	if (_listenFD >= 0) {
		shutdown(_listenFD, SHUT_RDWR);
		close(_listenFD);
		_listenFD = -1;
	}
	[_lock lock];
	NSArray *conns = [_connections allObjects];
	NSArray *sessions = [_sessions allValues];
	for (LMAudioProxySession *s in sessions) {
		s.state = LMAudioProxySessionStateInvalidated;
	}
	[_sessions removeAllObjects];
	[_connections removeAllObjects];
	[_lock unlock];
	for (LMAudioProxyConnection *c in conns) {
		[c shutdown];
	}
	LMLog(@"PROXY stopped (shut down %lu connections)", (unsigned long)[conns count]);
}

#pragma mark - registry

- (NSDictionary *)registerURL:(NSString *)url
					  headers:(NSDictionary *)headers
					  trackId:(NSString *)trackId
				  contentType:(NSString *)contentType {
	if ([url length] == 0) {
		return nil;
	}
	// Always verify/rebuild the listener before handing out a local URL.
	[self ensureRunning];
	NSString *token = nil;
	[_lock lock];
	do {
		token = LMProxyNewToken();
	} while ([_sessions objectForKey:token] != nil);
	NSTimeInterval expires = CFAbsoluteTimeGetCurrent() + kLMProxySessionTTL;
	LMAudioProxySession *session =
		[[LMAudioProxySession alloc] initWithToken:token
												url:url
											headers:LMProxySanitizeHeaders(headers)
											trackId:trackId
										contentType:contentType
										  expiresAt:expires];
	session.expiresAt = expires;
	[_sessions setObject:session forKey:token];
	[_lock unlock];

	NSString *local = [NSString stringWithFormat:@"http://127.0.0.1:%u/audio/%@",
		(unsigned int)_port, token];
	LMLog(@"PROXY register track=%@ token=%.6s ttl=%.0fs", trackId ?: @"-",
		[token UTF8String], kLMProxySessionTTL);
	return @{@"token": token, @"localURL": local, @"expiresAt": @(expires)};
}

- (NSString *)localURLForToken:(NSString *)token {
	if (!_running || [token length] == 0) {
		return nil;
	}
	return [NSString stringWithFormat:@"http://127.0.0.1:%u/audio/%@",
		(unsigned int)_port, token];
}

- (LMAudioProxySession *)sessionForToken:(NSString *)token {
	if ([token length] == 0) {
		return nil;
	}
	[_lock lock];
	LMAudioProxySession *s = [_sessions objectForKey:token];
	if (s != nil && s.state == LMAudioProxySessionStateActive && [s isExpiredNow]) {
		s.state = LMAudioProxySessionStateExpired;
	}
	[_lock unlock];
	return s;
}

- (void)invalidateToken:(NSString *)token {
	if ([token length] == 0) {
		return;
	}
	[_lock lock];
	LMAudioProxySession *s = [_sessions objectForKey:token];
	if (s != nil) {
		s.state = LMAudioProxySessionStateInvalidated;
	}
	NSMutableArray *victims = [NSMutableArray array];
	for (LMAudioProxyConnection *c in _connections) {
		if ([c.token isEqualToString:token]) {
			[victims addObject:c];
		}
	}
	[_lock unlock];
	for (LMAudioProxyConnection *c in victims) {
		[c shutdown];
	}
	LMLog(@"PROXY invalidate token=%.6s conns=%lu", [token UTF8String],
		(unsigned long)[victims count]);
}

- (void)invalidateAll {
	[_lock lock];
	NSArray *sessions = [_sessions allValues];
	NSArray *conns = [_connections allObjects];
	for (LMAudioProxySession *s in sessions) {
		s.state = LMAudioProxySessionStateInvalidated;
	}
	[_sessions removeAllObjects];
	[_lock unlock];
	for (LMAudioProxyConnection *c in conns) {
		[c shutdown];
	}
	LMLog(@"PROXY invalidateAll sessions=%lu conns=%lu", (unsigned long)[sessions count],
		(unsigned long)[conns count]);
}

#pragma mark - stats

- (NSArray *)recentRangeRecords {
	[_lock lock];
	NSArray *copy = [_recentRanges copy];
	[_lock unlock];
	return copy;
}

- (void)noteRequest { [_lock lock]; _requestCount += 1; [_lock unlock]; }
- (void)noteRangeRequest { [_lock lock]; _rangeRequestCount += 1; [_lock unlock]; }
- (void)noteRangeMappingMismatch { [_lock lock]; _rangeMappingMismatches += 1; [_lock unlock]; }
- (void)noteCancelledTask { [_lock lock]; _cancelledTaskCount += 1; [_lock unlock]; }

- (void)noteMaxBuffered:(NSInteger)value {
	[_lock lock];
	if (value > _maxBufferedBytes) {
		_maxBufferedBytes = value;
	}
	[_lock unlock];
}

- (void)noteBytesSent:(unsigned long long)value {
	[_lock lock];
	_bytesSent += value;
	[_lock unlock];
}

- (void)connectionFinished:(LMAudioProxyConnection *)connection {
	[_lock lock];
	[_connections removeObject:connection];
	_bytesSent += [connection bytesSent];
	if ([connection cancelled]) {
		_cancelledTaskCount += 1;
	}
	if ([connection maxBufferedBytes] > _maxBufferedBytes) {
		_maxBufferedBytes = [connection maxBufferedBytes];
	}
	if ([[connection localRange] length] > 0) {
		[_recentRanges addObject:@{
			@"token": LMProxyTokenPrefix([connection token]),
			@"range": [connection localRange] ?: @"-",
			@"status": @([connection upstreamStatus]),
			@"contentRange": [connection contentRange] ?: @"-",
			@"bytes": @([connection bytesSent]),
			@"cancelled": @([connection cancelled]),
		}];
		while ([_recentRanges count] > 100) {
			[_recentRanges removeObjectAtIndex:0];
		}
	}
	NSUInteger remaining = [_connections count];
	[_lock unlock];
	LMLog(@"PROXY conn=%lu finished bytes=%llu cancelled=%d active=%lu",
		(unsigned long)[connection connectionID], [connection bytesSent],
		[connection cancelled] ? 1 : 0, (unsigned long)remaining);
}

@end
