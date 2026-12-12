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

@interface LMAudioProxy () {
	int _listenFD;
	BOOL _running;
	unsigned short _port;
	// Port the listener should try to reclaim on restart. Keeps the loopback URL
	// handed to AVFoundation stable across a suspension/rebuild.
	unsigned short _preferredPort;
	// Bumped for every start(). An accept loop from an older generation exits
	// instead of closing the socket that a newer listener now owns.
	NSUInteger _listenerGeneration;
	NSLock *_lock;
	NSMutableDictionary *_sessions;
	NSMutableSet *_connections;
	NSMutableArray *_recentRanges;
	// Recently revoked tokens, so a post-invalidate request answers 410 (Gone)
	// instead of 404 (unknown), which is what tells AVFoundation to re-resolve
	// rather than treat the URL as permanently broken.
	NSMutableArray *_invalidatedTokens;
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
		_invalidatedTokens = [NSMutableArray array];
	}
	return self;
}

- (BOOL)running {
	[_lock lock];
	BOOL r = _running;
	[_lock unlock];
	return r;
}

- (unsigned short)port {
	[_lock lock];
	unsigned short p = _port;
	[_lock unlock];
	return p;
}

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

// Binds a loopback listener. Tries `requestedPort` first (0 = ephemeral) so a
// restarted proxy keeps the same URL; falls back to an ephemeral port when the
// old one is still in TIME_WAIT or was taken by another process.
- (BOOL)bindListenerOnPort:(unsigned short)requestedPort {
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
	addr.sin_port = htons(requestedPort);
	addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
	if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0 ||
		listen(fd, 16) != 0) {
		LMLog(@"PROXY start: bind/listen on %u failed errno=%d", (unsigned)requestedPort, errno);
		close(fd);
		return NO;
	}
	socklen_t alen = sizeof(addr);
	if (getsockname(fd, (struct sockaddr *)&addr, &alen) != 0) {
		close(fd);
		return NO;
	}
	unsigned short actual = ntohs(addr.sin_port);
	[_lock lock];
	_listenFD = fd;
	_port = actual;
	_preferredPort = actual;
	_running = YES;
	_listenerGeneration += 1;
	NSUInteger gen = _listenerGeneration;
	[_lock unlock];
	LMLog(@"PROXY listening 127.0.0.1:%u (gen=%lu)", (unsigned int)actual, (unsigned long)gen);
	[self startAcceptLoop:gen];
	return YES;
}

- (void)startAcceptLoop:(NSUInteger)generation {
	NSThread *thread = [[NSThread alloc] initWithTarget:self
		selector:@selector(acceptLoopWithGeneration:) object:@(generation)];
	[thread setStackSize:512 * 1024];
	[thread start];
}

- (BOOL)start {
	[_lock lock];
	BOOL already = _running;
	unsigned short preferred = _preferredPort;
	[_lock unlock];
	if (already) {
		return YES;
	}
	// Reclaim the previous port first: AVFoundation may still hold an AVPlayerItem
	// pointing at the old loopback URL, and a different port would 404 it.
	if (preferred != 0 && [self bindListenerOnPort:preferred]) {
		return YES;
	}
	return [self bindListenerOnPort:0];
}

- (BOOL)ensureRunning {
	[_lock lock];
	int fd = _listenFD;
	BOOL wasRunning = _running;
	BOOL alive = wasRunning && (fd >= 0) && (fcntl(fd, F_GETFL) != -1);
	[_lock unlock];
	if (alive) {
		return YES;
	}
	if (wasRunning) {
		// Half-dead listener (socket closed by the OS after suspension): rebuild.
		LMLog(@"PROXY ensureRunning: listener half-dead, rebuilding");
		[self stop];
	}
	return [self start];
}

- (void)acceptLoopWithGeneration:(NSNumber *)generationBox {
	@autoreleasepool {
		NSUInteger generation = [generationBox unsignedIntegerValue];
		while (YES) {
			int listenFD = -1;
			[_lock lock];
			// A newer listener replaced us: exit without touching its socket.
			if (generation != _listenerGeneration || !_running || _listenFD < 0) {
				[_lock unlock];
				break;
			}
			listenFD = _listenFD;
			[_lock unlock];

			struct sockaddr_in caddr;
			socklen_t clen = sizeof(caddr);
			// accept() deliberately outside the lock: it blocks.
			int cfd = accept(listenFD, (struct sockaddr *)&caddr, &clen);
			if (cfd < 0) {
				[_lock lock];
				BOOL stillMine = (generation == _listenerGeneration) && _running;
				[_lock unlock];
				if (!stillMine) {
					break;
				}
				if (errno == EINTR) {
					continue;
				}
				// Fatal listener errors: the fd was closed/invalidated while the
				// app was suspended. Stop spinning and let ensureRunning rebuild.
				if (errno == EBADF || errno == ENOTCONN || errno == EINVAL || errno == ENOTSOCK) {
					LMLog(@"PROXY listener died errno=%d; will rebuild on next use", errno);
					int deadFD = -1;
					[_lock lock];
					if (generation == _listenerGeneration) {
						_running = NO;
						deadFD = _listenFD;
						_listenFD = -1;
						// Retire this generation so a rebuild always opens a new one.
						_listenerGeneration += 1;
					}
					[_lock unlock];
					if (deadFD >= 0) close(deadFD);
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
			if (generation != _listenerGeneration) {
				[_lock unlock];
				close(cfd);
				break;
			}
			if ([_connections count] >= (NSUInteger)kLMProxyMaxConnections) {
				conn = nil;
			} else {
				_nextConnectionID += 1;
				conn = [[LMAudioProxyConnection alloc] initWithFD:cfd
												   connectionID:_nextConnectionID
														  proxy:self];
				[_connections addObject:conn];
			}
			[_lock unlock];
			if (conn == nil) {
				LMLog(@"PROXY reject conn (limit %d)", kLMProxyMaxConnections);
				close(cfd);
				continue;
			}
			[conn start];
		}
		LMLog(@"PROXY accept loop exit (gen=%lu)", (unsigned long)generation);
	}
}

- (void)stop {
	[_lock lock];
	BOOL wasRunning = _running;
	int fd = _listenFD;
	_listenFD = -1;
	_running = NO;
	NSArray *conns = [_connections allObjects];
	NSArray *sessions = [_sessions allValues];
	for (LMAudioProxySession *s in sessions) {
		s.state = LMAudioProxySessionStateInvalidated;
	}
	[_sessions removeAllObjects];
	[_connections removeAllObjects];
	[_lock unlock];
	// shutdown()/close() outside the lock: accept() may be blocked on this very
	// descriptor in another thread.
	if (fd >= 0) {
		shutdown(fd, SHUT_RDWR);
		close(fd);
	}
	for (LMAudioProxyConnection *c in conns) {
		[c shutdown];
	}
	if (wasRunning) {
		LMLog(@"PROXY stopped (shut down %lu connections)", (unsigned long)[conns count]);
	}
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
	NSTimeInterval expires = CFAbsoluteTimeGetCurrent() + kLMAudioProxySessionTTLSeconds;
	LMAudioProxySession *session =
		[[LMAudioProxySession alloc] initWithToken:token
												url:url
											headers:LMAudioProxySanitizeHeadersPublic(headers)
											trackId:trackId
										contentType:contentType
										  expiresAt:expires];
	session.expiresAt = expires;
	[_sessions setObject:session forKey:token];
	unsigned short port = _port;
	[_lock unlock];

	NSString *local = [NSString stringWithFormat:@"http://127.0.0.1:%u/audio/%@",
		(unsigned int)port, token];
	LMLog(@"PROXY register track=%@ token=%.6s ttl=%.0fs", trackId ?: @"-",
		[token UTF8String], kLMAudioProxySessionTTLSeconds);
	return @{@"token": token, @"localURL": local, @"expiresAt": @(expires)};
}

- (NSString *)localURLForToken:(NSString *)token {
	if ([token length] == 0) {
		return nil;
	}
	[_lock lock];
	BOOL running = _running;
	unsigned short port = _port;
	[_lock unlock];
	if (!running) {
		return nil;
	}
	return [NSString stringWithFormat:@"http://127.0.0.1:%u/audio/%@",
		(unsigned int)port, token];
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
		// Drop the entry as well: marking it invalid kept the session object (and
		// its re-resolve block, which closes over the track) alive in the registry
		// for the whole process lifetime, one per track ever played.
		[_sessions removeObjectForKey:token];
		// Remember the token so a later request for it answers 410 Gone (it
		// existed and was revoked) rather than 404 Not Found (never existed).
		[_invalidatedTokens addObject:token];
		while ([_invalidatedTokens count] > 32) {
			[_invalidatedTokens removeObjectAtIndex:0];
		}
	}
	NSMutableArray *victims = [NSMutableArray array];
	for (LMAudioProxyConnection *c in _connections) {
		if ([[c token] isEqualToString:token]) {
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

- (BOOL)wasTokenInvalidated:(NSString *)token {
	if ([token length] == 0) return NO;
	[_lock lock];
	BOOL known = [_invalidatedTokens containsObject:token];
	[_lock unlock];
	return known;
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
