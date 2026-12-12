#import "LMAudioProxyConnection.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/time.h>
#include <limits.h>

#import "LMAudioProxy.h"
#import "LMAudioProxySession.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import "LMNetworkClient.h"
#import "LegacyNetworkKit.h"

static const size_t kLMProxyMaxRequest = 8192;

typedef struct {
	BOOL valid;
	BOOL isRange;
	BOOL suffix;
	long long start;
	long long end;     // -1 = open ended
	long long suffixLen;
} LMProxyRange;

// Strict unsigned decimal parse: digits only, no sign, no whitespace, overflow-safe.
static BOOL LMProxyParseUnsigned(NSString *text, long long *outValue) {
	if (![text isKindOfClass:[NSString class]] || [text length] == 0) {
		return NO;
	}
	long long value = 0;
	for (NSUInteger i = 0; i < [text length]; i++) {
		unichar c = [text characterAtIndex:i];
		if (c < '0' || c > '9') {
			return NO;
		}
		int digit = (int)(c - '0');
		if (value > (LLONG_MAX - digit) / 10) {
			return NO;
		}
		value = value * 10 + digit;
	}
	*outValue = value;
	return YES;
}

// R11: never tolerate dirty input. Anything malformed -> valid=NO -> 400.
static LMProxyRange LMProxyParseRange(NSString *header) {
	LMProxyRange r;
	memset(&r, 0, sizeof(r));
	r.valid = YES;
	r.end = -1;
	if (header == nil || [header length] == 0) {
		return r;
	}
	NSString *trimmed = [header stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (![[trimmed lowercaseString] hasPrefix:@"bytes="]) {
		r.valid = NO;
		return r;
	}
	NSString *spec = [trimmed substringFromIndex:6];
	if ([spec rangeOfString:@","].location != NSNotFound) {
		r.valid = NO; // multi-range unsupported: reject, never mis-serve
		return r;
	}
	NSArray *parts = [spec componentsSeparatedByString:@"-"];
	if ([parts count] != 2) {
		r.valid = NO;
		return r;
	}
	NSString *a = [parts objectAtIndex:0];
	NSString *b = [parts objectAtIndex:1];
	r.isRange = YES;
	if ([a length] == 0) {
		r.suffix = YES;
		long long len = 0;
		if (!LMProxyParseUnsigned(b, &len) || len <= 0) {
			r.valid = NO;
			return r;
		}
		r.suffixLen = len;
		return r;
	}
	long long start = 0;
	if (!LMProxyParseUnsigned(a, &start)) {
		r.valid = NO;
		return r;
	}
	r.start = start;
	if ([b length] > 0) {
		long long end = 0;
		if (!LMProxyParseUnsigned(b, &end) || end < start) {
			r.valid = NO;
			return r;
		}
		r.end = end;
	}
	return r;
}

static const char *LMProxyReason(int status) {
	switch (status) {
		case 200: return "OK";
		case 204: return "No Content";
		case 206: return "Partial Content";
		case 301: return "Moved Permanently";
		case 302: return "Found";
		case 400: return "Bad Request";
		case 403: return "Forbidden";
		case 404: return "Not Found";
		case 405: return "Method Not Allowed";
		case 410: return "Gone";
		case 416: return "Range Not Satisfiable";
		case 500: return "Internal Server Error";
		case 502: return "Bad Gateway";
		case 503: return "Service Unavailable";
		case 504: return "Gateway Timeout";
		default: return "Response";
	}
}

static BOOL LMProxySendAll(int fd, const void *buf, size_t len) {
	const char *p = (const char *)buf;
	size_t sent = 0;
	while (sent < len) {
		ssize_t n = send(fd, p + sent, len - sent, 0);
		if (n > 0) {
			sent += (size_t)n;
			continue;
		}
		if (n < 0 && errno == EINTR) {
			continue;
		}
		return NO;
	}
	return YES;
}

@interface LMAudioProxyConnection () {
	int _fd;
	// The socket is touched by the connection's own `run` thread and by the
	// LNK consumer thread (header + body writes). Closing it while another
	// thread is inside send() either fails with EBADF or, if the descriptor
	// number was recycled, writes the audio bytes of one track into a different
	// connection. Every send goes through acquireFD/releaseFD and the descriptor
	// is closed exactly once, by whoever drops the last reference.
	int _fdUsers;
	BOOL _fdCloseRequested;
	NSUInteger _cid;
	__weak LMAudioProxy *_proxy;
	dispatch_semaphore_t _sem;
	LMAudioProxySession *_session;
	LNKMediaStream *_stream;
	NSString *_token;
	NSString *_method;
	NSString *_localRange;
	NSString *_upstreamRange;
	NSString *_contentRange;
	NSString *_playbackSessionID;
	NSString *_cancelReason;
	NSError *_error;
	BOOL _done;
	BOOL _closed;
	BOOL _finished;
	BOOL _headersSent;
	BOOL _sendBody;
	BOOL _forcedStop;
	unsigned long long _bytesSent;
	long long _expectedBytes;
	NSInteger _maxBuf;
	NSInteger _pauseCount;
	NSInteger _resumeCount;
	NSInteger _status;
	NSTimeInterval _startedAt;
	NSTimeInterval _cancelDeadline;
}
@end

@implementation LMAudioProxyConnection

- (instancetype)initWithFD:(int)fd
			  connectionID:(NSUInteger)connectionID
					 proxy:(LMAudioProxy *)proxy {
	self = [super init];
	if (self) {
		_fd = fd;
		_cid = connectionID;
		_proxy = proxy;
		_sem = dispatch_semaphore_create(0);
		_expectedBytes = -1;
		_status = 0;
		_maxBuf = 0;
	}
	return self;
}

- (NSUInteger)connectionID { return _cid; }
- (NSString *)token { return _token; }
- (unsigned long long)bytesSent { return _bytesSent; }
- (BOOL)cancelled { return (_cancelReason != nil); }
- (NSString *)cancelReason { return _cancelReason; }
- (NSInteger)maxBufferedBytes { return _maxBuf; }
- (NSInteger)pauseCount { return _pauseCount; }
- (NSInteger)resumeCount { return _resumeCount; }
- (NSInteger)upstreamStatus { return _status; }
- (NSString *)localRange { return _localRange; }
- (NSString *)contentRange { return _contentRange; }

- (void)dealloc {
	// If the object was released without a clean finish, the descriptor would
	// leak for the lifetime of the process. Close it here if nobody else holds
	// a reference; a concurrent holder keeps it alive and closes it itself.
	BOOL closeNow = NO;
	@synchronized (self) {
		if (_fd >= 0 && _fdUsers == 0) {
			closeNow = YES;
			_closed = YES;
		} else if (_fd >= 0) {
			_fdCloseRequested = YES;
		}
	}
	if (closeNow) {
		int fd = _fd;
		_fd = -1;
		shutdown(fd, SHUT_RDWR);
		close(fd);
	}
}

#pragma mark - descriptor lifetime

// Take a reference on the socket for the duration of one blocking send/recv.
// Returns -1 when the descriptor is already closed, in which case the caller
// must treat the transfer as finished.
- (int)acquireFD {
	@synchronized (self) {
		if (_fd < 0 || _closed) return -1;
		_fdUsers += 1;
		return _fd;
	}
}

- (void)releaseFD {
	int fdToClose = -1;
	@synchronized (self) {
		if (_fdUsers > 0) _fdUsers -= 1;
		if (_fdUsers == 0 && _fdCloseRequested && _fd >= 0) {
			fdToClose = _fd;
			_fd = -1;
		}
	}
	if (fdToClose >= 0) {
		shutdown(fdToClose, SHUT_RDWR);
		close(fdToClose);
	}
}

// Locked readers for cross-thread flags (R10).
- (BOOL)isDone { @synchronized (self) { return _done; } }
- (BOOL)forcedStop { @synchronized (self) { return _forcedStop; } }
- (NSTimeInterval)cancelDeadline { @synchronized (self) { return _cancelDeadline; } }

- (void)start {
	[NSThread detachNewThreadSelector:@selector(run) toTarget:self withObject:nil];
}

- (void)run {
	@autoreleasepool {
		_startedAt = CFAbsoluteTimeGetCurrent();
		NSString *request = [self readRequest];
		if (request == nil) {
			[self sendSimpleError:400 reason:@"Bad Request"];
			[self finishOnce];
			return;
		}

		NSArray *lines = [request componentsSeparatedByString:@"\r\n"];
		if ([lines count] < 1) {
			[self sendSimpleError:400 reason:@"Bad Request"];
			[self finishOnce];
			return;
		}
		NSArray *tokens = [[lines objectAtIndex:0] componentsSeparatedByString:@" "];
		if ([tokens count] < 2) {
			[self sendSimpleError:400 reason:@"Bad Request"];
			[self finishOnce];
			return;
		}
		_method = [[tokens objectAtIndex:0] copy];
		NSString *path = [tokens objectAtIndex:1];
		NSRange q = [path rangeOfString:@"?"];
		if (q.location != NSNotFound) {
			path = [path substringToIndex:q.location];
		}

		NSMutableDictionary *headers = [NSMutableDictionary dictionary];
		for (NSUInteger i = 1; i < [lines count]; i++) {
			NSString *line = [lines objectAtIndex:i];
			NSRange colon = [line rangeOfString:@":"];
			if (colon.location == NSNotFound) {
				continue;
			}
			NSString *name = [[line substringToIndex:colon.location] lowercaseString];
			NSString *value = [[line substringFromIndex:colon.location + 1]
				stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
			if ([name length] > 0) {
				headers[name] = value;
			}
		}
		_playbackSessionID = [headers objectForKey:@"x-playback-session-id"];

		[_proxy noteRequest];

		if (![path hasPrefix:@"/audio/"]) {
			[self sendSimpleError:404 reason:@"Not Found"];
			[self finishOnce];
			return;
		}
		NSString *token = [path substringFromIndex:7];
		if ([token length] < 16) {
			[self sendSimpleError:404 reason:@"Not Found"];
			[self finishOnce];
			return;
		}
		_token = [token copy];

		LMAudioProxySession *session = [_proxy sessionForToken:token];
		if (session == nil) {
			// A revoked token is 410 Gone (it existed, it was withdrawn); a token
			// that was never issued stays 404. Conflating the two made AVFoundation
			// give up instead of re-resolving the track.
			BOOL revoked = [_proxy wasTokenInvalidated:token];
			[self sendSimpleError:(revoked ? 410 : 404)
				reason:(revoked ? @"Gone" : @"Not Found")];
			[self finishOnce];
			return;
		}
		if (session.state != LMAudioProxySessionStateActive || [session isExpiredNow]) {
			// R03: try a re-resolve once before giving up with 410.
			if ([session isExpiredNow] || session.state == LMAudioProxySessionStateExpired) {
				[session performReResolve];
			}
		}
		if (session.state != LMAudioProxySessionStateActive || [session isExpiredNow]) {
			if ([session isExpiredNow]) {
				session.state = LMAudioProxySessionStateExpired;
			}
			[self sendSimpleError:410 reason:@"Gone"];
			[self finishOnce];
			return;
		}
		_session = session;
		if (!([_method isEqualToString:@"GET"] || [_method isEqualToString:@"HEAD"])) {
			[self sendSimpleError:405 reason:@"Method Not Allowed"];
			[self finishOnce];
			return;
		}

		LMProxyRange range = LMProxyParseRange([headers objectForKey:@"range"]);
		if (!range.valid) {
			[self sendSimpleError:400 reason:@"Bad Request"];
			[self finishOnce];
			return;
		}
		if (range.isRange) {
			_localRange = [[headers objectForKey:@"range"] copy];
			_upstreamRange = [_localRange copy];
		}

		LNKRequest *req = [LNKRequest requestWithURL:_session.originalURL];
		req.timeout = 600.0;
		req.connectTimeout = 20.0;
		NSMutableDictionary *upHeaders = [NSMutableDictionary dictionary];
		if (_session.upstreamHeaders) {
			[upHeaders addEntriesFromDictionary:_session.upstreamHeaders];
		}
		// HEAD must reach the CDN as HEAD: it is how AVFoundation probes a stream
		// for length and range support before issuing the GET.
		req.method = _method;
		if (range.isRange) {
			// Pass the already-validated 64-bit Range text through verbatim.
			// `byteRange` is an NSRange (NSUInteger), so a legitimate offset past
			// 2^31 wrapped to a small/negative value on armv7 and the CDN served
			// the wrong bytes of the file.
			[upHeaders setObject:_localRange forKey:@"Range"];
			_upstreamRange = [_localRange copy];
			[_proxy noteRangeRequest];
		}
		req.headers = upHeaders;

		__weak LMAudioProxyConnection *weakSelf = self;
		_stream = [[LMNetworkClient mediaClient] mediaStreamRequest:req
			onResponse:^(LNKMediaResponse *response) {
				[weakSelf handleResponse:response];
			}
			onData:^(NSData *chunk) {
				[weakSelf handleData:chunk];
			}
			onComplete:^(NSError *error) {
				[weakSelf handleComplete:error];
			}];

		while (![self isDone]) {
			long r = dispatch_semaphore_wait(_sem,
				dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)));
			if (r == 0) {
				break;
			}
			if ([self forcedStop]) {
				break;
			}
			NSTimeInterval deadline = [self cancelDeadline];
			if (deadline > 0 && CFAbsoluteTimeGetCurrent() > deadline) {
				break;
			}
			if ([self peerClosed]) {
				[self cancelUpstream:@"downstream closed"];
			}
		}
		if (![self isDone]) {
			[self cancelUpstream:([self forcedStop] ? @"proxy stop" : @"proxy wait timeout")];
		}
		[self finishOnce];
	}
}

#pragma mark - callbacks (LNK consumer thread)

- (void)handleResponse:(LNKMediaResponse *)response {
	BOOL shouldCancel = NO;
	BOOL noBody = NO;
	@synchronized (self) {
		if (_closed || _finished) {
			shouldCancel = YES;
		} else {
			_status = response.statusCode;
			_contentRange = [response.contentRange copy];
			if (response.contentLength >= 0) {
				_expectedBytes = response.contentLength;
			}
			_headersSent = YES;
			noBody = (response.statusCode >= 400 ||
					  response.statusCode == 204 ||
					  [_method isEqualToString:@"HEAD"]);
			_sendBody = !noBody;
		}
	}
	if (shouldCancel) {
		[self cancelUpstream:@"response unusable"];
		return;
	}
	// R10: the blocking header write happens OUTSIDE the lock.
	if (![self writeHeadersForResponse:response noBody:noBody]) {
		@synchronized (self) {
			if (_cancelReason == nil) _cancelReason = @"downstream header write failed";
		}
		[self cancelUpstream:@"downstream header write failed"];
	}
}

- (void)handleData:(NSData *)chunk {
	BOOL sendBody = NO;
	@synchronized (self) {
		if (_closed || _finished) {
			return;
		}
		sendBody = _sendBody;
	}
	// R10: send() is blocking; never hold the lock across it.
	if (sendBody) {
		int fd = [self acquireFD];
		BOOL ok = (fd >= 0);
		if (ok) {
			ok = LMProxySendAll(fd, [chunk bytes], [chunk length]);
			[self releaseFD];
		}
		if (!ok) {
			@synchronized (self) {
				if (_cancelReason == nil) _cancelReason = @"downstream body write failed";
			}
			[self cancelUpstream:@"downstream body write failed"];
			return;
		}
		@synchronized (self) {
			_bytesSent += (unsigned long long)[chunk length];
		}
		[_proxy noteBytesSent:(unsigned long long)[chunk length]];
	}
	@synchronized (self) {
		NSInteger buffered = (NSInteger)[_stream bufferedBytes];
		if (buffered > _maxBuf) {
			_maxBuf = buffered;
			[_proxy noteMaxBuffered:buffered];
		}
	}
}

- (void)handleComplete:(NSError *)error {
	// Decide under the lock, but never send() while holding it: the peer may have
	// stopped reading, and a blocking write inside @synchronized(self) froze the
	// cancel path (which needs the same lock) until the socket timeout fired.
	BOOL sendError = NO;
	int errorStatus = 0;
	@synchronized (self) {
		if (_done) {
			return;
		}
		_done = YES;
		_error = error;
		_pauseCount = [_stream pauseCount];
		_resumeCount = [_stream resumeCount];
		if (!_headersSent && !_closed && _cancelReason == nil) {
			errorStatus = (error != nil && error.code == LNKErrorCodeTimeout) ? 504 : 502;
			sendError = YES;
			_headersSent = YES;
		}
	}
	if (sendError) {
		[self sendSimpleError:errorStatus
			reason:(errorStatus == 504 ? @"Gateway Timeout" : @"Bad Gateway")];
	}
	dispatch_semaphore_signal(_sem);
}

#pragma mark - HTTP output

- (BOOL)writeHeadersForResponse:(LNKMediaResponse *)response noBody:(BOOL)noBody {
	NSMutableString *h = [NSMutableString string];
	[h appendFormat:@"HTTP/1.1 %ld %s\r\n", (long)response.statusCode,
		LMProxyReason((int)response.statusCode)];
	NSString *ct = response.contentType;
	if ([ct length] == 0) {
		ct = _session.contentType;
	}
	if ([ct length] == 0) {
		NSString *path = [[_session.originalURL componentsSeparatedByString:@"?"] objectAtIndex:0];
		NSString *ext = [[path pathExtension] lowercaseString];
		if ([ext isEqualToString:@"mp3"]) ct = @"audio/mpeg";
		else if ([ext isEqualToString:@"m4a"] || [ext isEqualToString:@"mp4"] || [ext isEqualToString:@"aac"]) ct = @"audio/mp4";
		else ct = @"application/octet-stream";
	}
	[h appendFormat:@"Content-Type: %@\r\n", ct];
	// A HEAD reply carries no body but MUST echo the entity length the CDN
	// reported, or AVFoundation concludes the stream has zero bytes.
	if (response.contentLength >= 0) {
		[h appendFormat:@"Content-Length: %lld\r\n", response.contentLength];
	} else if (noBody) {
		[h appendFormat:@"Content-Length: 0\r\n"];
	}
	if ([response.contentRange length] > 0) {
		[h appendFormat:@"Content-Range: %@\r\n", response.contentRange];
	}
	if (response.acceptsRanges) {
		[h appendFormat:@"Accept-Ranges: bytes\r\n"];
	}
	[h appendFormat:@"Connection: close\r\n\r\n"];
	int fd = [self acquireFD];
	if (fd < 0) return NO;
	BOOL ok = LMProxySendAll(fd, [h UTF8String],
		[h lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
	[self releaseFD];
	return ok;
}

- (void)sendSimpleError:(int)status reason:(NSString *)reason {
	(void)reason;
	NSMutableString *h = [NSMutableString string];
	[h appendFormat:@"HTTP/1.1 %d %s\r\n", status, LMProxyReason(status)];
	[h appendFormat:@"Content-Type: text/plain\r\n"];
	[h appendFormat:@"Content-Length: 0\r\n"];
	[h appendFormat:@"Connection: close\r\n\r\n"];
	int fd = [self acquireFD];
	if (fd < 0) return;
	LMProxySendAll(fd, [h UTF8String], [h lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
	[self releaseFD];
}

#pragma mark - request read / peer detection

- (NSString *)readRequest {
	char buf[kLMProxyMaxRequest];
	size_t used = 0;
	BOOL sawTerminator = NO;
	while (used < kLMProxyMaxRequest - 1) {
		int fd = [self acquireFD];
		if (fd < 0) {
			return nil;
		}
		ssize_t n = recv(fd, buf + used, kLMProxyMaxRequest - 1 - used, 0);
		[self releaseFD];
		if (n > 0) {
			used += (size_t)n;
			buf[used] = '\0';
			if (strstr(buf, "\r\n\r\n") != NULL) {
				sawTerminator = YES;
				break;
			}
			continue;
		}
		if (n == 0) {
			break;
		}
		if (errno == EINTR) {
			continue;
		}
		return nil;
	}
	if (used == 0) {
		return nil;
	}
	buf[used] = '\0';
	// A header block that never terminated is a truncated/aborted request. The
	// old code accepted it and then parsed whatever partial line it got, which
	// produced nonsense tokens and, worse, a 400 that looked like a server bug.
	if (!sawTerminator) {
		LMLog(@"PROXY conn=%lu request missing CRLFCRLF (%lu bytes)", (unsigned long)_cid,
			(unsigned long)used);
		return nil;
	}
	NSString *text = [NSString stringWithUTF8String:buf];
	if (text == nil) {
		text = [[NSString alloc] initWithBytes:buf length:used encoding:NSISOLatin1StringEncoding];
	}
	return text;
}

- (BOOL)peerClosed {
	int fd = [self acquireFD];
	if (fd < 0) {
		return YES;
	}
	char c = 0;
	ssize_t n = recv(fd, &c, 1, MSG_PEEK | MSG_DONTWAIT);
	[self releaseFD];
	if (n == 0) {
		return YES;
	}
	if (n < 0) {
		if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) {
			return NO;
		}
		return YES;
	}
	return NO;
}

#pragma mark - lifecycle

- (void)cancelUpstream:(NSString *)reason {
	@synchronized (self) {
		if (_cancelReason == nil) {
			_cancelReason = [reason copy];
		}
		if (_cancelDeadline <= 0) {
			_cancelDeadline = CFAbsoluteTimeGetCurrent() + 5.0;
		}
	}
	[_stream cancel];
}

- (void)shutdown {
	@synchronized (self) {
		_forcedStop = YES;
	}
	[self cancelUpstream:@"proxy stop"];
	// Wake the reader immediately; the descriptor itself is closed by
	// closeSocket/finishOnce once the in-flight send has drained.
	int fd = [self acquireFD];
	if (fd >= 0) {
		shutdown(fd, SHUT_RDWR);
		[self releaseFD];
	}
}

- (void)closeSocket {
	int fdToClose = -1;
	@synchronized (self) {
		if (_closed) {
			return;
		}
		_closed = YES;
		if (_fdUsers == 0 && _fd >= 0) {
			fdToClose = _fd;
			_fd = -1;
		} else {
			// A consumer callback is mid-send: it owns the last reference and
			// will close the descriptor when it returns.
			_fdCloseRequested = YES;
		}
	}
	if (fdToClose >= 0) {
		shutdown(fdToClose, SHUT_RDWR);
		close(fdToClose);
	}
}

- (void)finishOnce {
	@synchronized (self) {
		if (_finished) {
			return;
		}
		_finished = YES;
	}
	[self closeSocket];

	NSString *host = _session ? ([[NSURL URLWithString:_session.originalURL] host] ?: @"?") : @"-";
	NSString *prefix = ([_token length] > 6) ? [_token substringToIndex:6] : (_token ?: @"-");
	LMLog(@"PROXY conn=%lu token=%@ method=%@ range=%@ upRange=%@ host=%@ status=%ld cr=%@ bytes=%llu/%lld bufMax=%ld pause=%ld resume=%ld cancel=%@ dur=%.1fs err=%@",
		(unsigned long)_cid, prefix, _method ?: @"-",
		_localRange ?: @"-", _upstreamRange ?: @"-", host, (long)_status, _contentRange ?: @"-",
		_bytesSent, _expectedBytes, (long)_maxBuf, (long)_pauseCount, (long)_resumeCount,
		_cancelReason ?: @"-", CFAbsoluteTimeGetCurrent() - _startedAt,
		_error.localizedDescription ?: @"-");

	[_proxy connectionFinished:self];
}

@end
