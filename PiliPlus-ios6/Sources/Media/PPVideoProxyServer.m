#import "PPVideoProxyServer.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/time.h>
#include <limits.h>

#import "PPNetworkClient.h"
#import "PPQueryCodec.h"
#import "PPVideoAccelCache.h"
#import "PPPreferences.h"
#import "LegacyNetworkKit.h"
#import <stdarg.h>
#import "PPAutotestLog.h"
#ifdef ENABLE_AUTOTEST
#import "PPAutotestPerf.h"
#endif

#ifdef ENABLE_AUTOTEST
static void PPProxyATLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    PPATLogAppend(line);
}
#else
#define PPProxyATLog(...) ((void)0)
#endif

#ifdef ENABLE_AUTOTEST
static volatile long gPPProxyConnCreated = 0;
static volatile long gPPProxyConnDealloced = 0;
#endif

static const int PPProxyMaxConnections = 12;
static const size_t PPProxyMaxRequestBytes = 8192;
static const NSTimeInterval PPProxySessionTTL = 1800.0;
static const NSUInteger PPProxyMaxCacheServeBytes = 2 * 1024 * 1024;

static NSString *PPProxyReason(int status) {
    switch (status) {
        case 200: return @"OK";
        case 204: return @"No Content";
        case 206: return @"Partial Content";
        case 400: return @"Bad Request";
        case 403: return @"Forbidden";
        case 404: return @"Not Found";
        case 405: return @"Method Not Allowed";
        case 416: return @"Range Not Satisfiable";
        case 500: return @"Internal Server Error";
        case 502: return @"Bad Gateway";
        case 504: return @"Gateway Timeout";
        default: return @"Response";
    }
}

static BOOL PPProxySendAll(int fd, const void *buffer, size_t length) {
    const char *bytes = (const char *)buffer;
    size_t sent = 0;
    while (sent < length) {
        ssize_t result = send(fd, bytes + sent, length - sent, 0);
        if (result > 0) {
            sent += (size_t)result;
            continue;
        }
        if (result < 0 && errno == EINTR) {
            continue;
        }
        return NO;
    }
    return YES;
}

static BOOL PPProxyRangeLooksValid(NSString *range) {
    if ([range length] == 0) return YES;
    NSString *trimmed = [range stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![[trimmed lowercaseString] hasPrefix:@"bytes="]) return NO;
    if ([trimmed rangeOfString:@","].location != NSNotFound) return NO;
    return YES;
}

static BOOL PPProxyStatusIsRetryable(NSInteger status) {
    return (status == 403 || status == 404 || status == 408 || status == 429 || status >= 500);
}

static BOOL PPProxyParseByteRange(NSString *range, unsigned long long *startOut, unsigned long long *endOut, BOOL *hasEndOut) {
    if (![range isKindOfClass:[NSString class]]) return NO;
    NSString *trimmed = [range stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![[trimmed lowercaseString] hasPrefix:@"bytes="]) return NO;
    NSString *spec = [[trimmed substringFromIndex:6] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([spec length] == 0 || [spec hasPrefix:@"-"] || [spec rangeOfString:@","].location != NSNotFound) return NO;
    NSRange dash = [spec rangeOfString:@"-"];
    if (dash.location == NSNotFound || dash.location == 0) return NO;
    NSString *startText = [spec substringToIndex:dash.location];
    NSString *endText = [spec substringFromIndex:dash.location + 1];
    for (NSUInteger i = 0; i < [startText length]; i++) {
        unichar c = [startText characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    for (NSUInteger i = 0; i < [endText length]; i++) {
        unichar c = [endText characterAtIndex:i];
        if (c < '0' || c > '9') return NO;
    }
    *startOut = strtoull([startText UTF8String], NULL, 10);
    if ([endText length] == 0) {
        *endOut = ULLONG_MAX;
        if (hasEndOut) *hasEndOut = NO;
    } else {
        *endOut = strtoull([endText UTF8String], NULL, 10);
        if (hasEndOut) *hasEndOut = YES;
    }
    return YES;
}

static void PPProxyParseContentRange(NSString *value, unsigned long long *startOut, long long *totalOut) {
    if (startOut) *startOut = 0;
    if (totalOut) *totalOut = -1;
    if (![value isKindOfClass:[NSString class]]) return;
    NSArray *parts = [value componentsSeparatedByString:@"/"];
    if ([parts count] != 2) return;
    if (totalOut) *totalOut = [[parts objectAtIndex:1] longLongValue];
    NSString *left = [[parts objectAtIndex:0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([left hasPrefix:@"bytes "]) left = [left substringFromIndex:6];
    NSRange dash = [left rangeOfString:@"-"];
    if (dash.location == NSNotFound) return;
    NSString *startText = [left substringToIndex:dash.location];
    if (startOut) *startOut = strtoull([startText UTF8String], NULL, 10);
}

@interface PPVideoProxySession : NSObject
@property (nonatomic, copy) NSString *token;
@property (nonatomic, copy) NSArray *candidateURLs;
@property (nonatomic, copy) NSString *contentType;
@property (nonatomic, copy) NSString *cacheKey;
@property (nonatomic, assign) unsigned long long cacheGeneration;
@property (nonatomic, assign) NSTimeInterval expiresAt;
@end

@implementation PPVideoProxySession
@end

@class PPVideoProxyConnection;

@interface PPVideoProxyServer () {
    int _listenFD;
    BOOL _running;
    BOOL _acceptThreadAlive;
    NSUInteger _acceptGeneration;
    unsigned short _port;
    NSLock *_lock;
    NSMutableDictionary *_sessions;
    NSMutableSet *_connections;
    NSUInteger _nextConnectionID;
    NSUInteger _peakConnectionCount;
    NSUInteger _totalRequestCount;
    NSUInteger _partialResponseCount;
    NSUInteger _upstreamSwitchCount;
    unsigned long long _bytesForwarded;
    NSUInteger _rejectedConnectionCount;
}
- (PPVideoProxySession *)sessionForToken:(NSString *)token;
- (void)noteTotalRequest;
- (void)notePartialResponse;
- (void)noteUpstreamSwitch;
- (void)noteBytesForwarded:(unsigned long long)bytes;
- (void)connectionFinished:(PPVideoProxyConnection *)connection;
- (void)acceptLoop:(NSNumber *)generationNumber;
@end

@interface PPVideoProxyConnection : NSObject {
    int _fd;
    int _fdUsers;
    BOOL _fdCloseRequested;
    BOOL _closed;
    BOOL _finished;
    BOOL _done;
    BOOL _cancelled;
    BOOL _headersSent;
    BOOL _sendBody;
    NSUInteger _connectionID;
    __weak PPVideoProxyServer *_proxy;
    NSString *_token;
    NSString *_method;
    NSString *_localRange;
    PPVideoProxySession *_session;
    LNKMediaStream *_stream;
    dispatch_semaphore_t _attemptSemaphore;
    NSString *_cancelReason;
    NSInteger _upstreamStatus;
    NSString *_contentRange;
    long long _contentLength;
    BOOL _acceptsRanges;
    unsigned long long _bytesSent;
    NSInteger _maxBufferedBytes;
    unsigned long long _upstreamRangeStart;
    long long _upstreamTotalLength;
    unsigned long long _upstreamBytesReceived;
    NSTimeInterval _attemptStart;
    NSTimeInterval _windowStart;
    unsigned long long _windowBytes;
}
- (instancetype)initWithFD:(int)fd connectionID:(NSUInteger)connectionID proxy:(PPVideoProxyServer *)proxy;
- (NSString *)token;
- (void)start;
- (void)shutdown;
- (void)abortAttempt:(NSString *)reason;
- (void)serveCachedPrefixData:(NSData *)cached cacheStart:(unsigned long long)start cacheEnd:(unsigned long long)end totalLength:(long long)total requested:(NSUInteger)requested;
@end

@implementation PPVideoProxyServer

+ (instancetype)sharedServer {
    static PPVideoProxyServer *sharedServer = nil;
    if (sharedServer == nil) {
        sharedServer = [[PPVideoProxyServer alloc] init];
    }
    return sharedServer;
}

- (id)init {
    self = [super init];
    if (self) {
        _listenFD = -1;
        _running = NO;
        _port = 0;
        _lock = [[NSLock alloc] init];
        _sessions = [[NSMutableDictionary alloc] init];
        _connections = [[NSMutableSet alloc] init];
    }
    return self;
}

- (BOOL)isRunning { [_lock lock]; BOOL value = _running; [_lock unlock]; return value; }
- (unsigned short)port { [_lock lock]; unsigned short value = _port; [_lock unlock]; return value; }
- (NSUInteger)activeConnectionCount { [_lock lock]; NSUInteger value = [_connections count]; [_lock unlock]; return value; }
- (NSUInteger)peakConcurrentConnectionCount { [_lock lock]; NSUInteger value = _peakConnectionCount; [_lock unlock]; return value; }
- (NSUInteger)totalRequestCount { [_lock lock]; NSUInteger value = _totalRequestCount; [_lock unlock]; return value; }
- (NSUInteger)partialResponseCount { [_lock lock]; NSUInteger value = _partialResponseCount; [_lock unlock]; return value; }
- (NSUInteger)upstreamSwitchCount { [_lock lock]; NSUInteger value = _upstreamSwitchCount; [_lock unlock]; return value; }
- (unsigned long long)bytesForwarded { [_lock lock]; unsigned long long value = _bytesForwarded; [_lock unlock]; return value; }
- (NSUInteger)rejectedConnectionCount { [_lock lock]; NSUInteger value = _rejectedConnectionCount; [_lock unlock]; return value; }

- (BOOL)startWithError:(NSError **)error {
    [_lock lock];
    if (_running && _acceptThreadAlive && _listenFD >= 0) {
        [_lock unlock];
        return YES;
    }
    int staleFD = _listenFD;
    _listenFD = -1;
    _running = NO;
    _acceptThreadAlive = NO;
    _acceptGeneration += 1;
    _port = 0;
    [_lock unlock];
    if (staleFD >= 0) { shutdown(staleFD, SHUT_RDWR); close(staleFD); }

    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.videoproxy" code:1 userInfo:@{NSLocalizedDescriptionKey: @"socket creation failed"}];
        return NO;
    }
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    struct sockaddr_in address;
    memset(&address, 0, sizeof(address));
    address.sin_len = sizeof(address);
    address.sin_family = AF_INET;
    address.sin_port = htons(0);
    address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    if (bind(fd, (struct sockaddr *)&address, sizeof(address)) != 0 || listen(fd, 64) != 0) {
        close(fd);
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.videoproxy" code:2 userInfo:@{NSLocalizedDescriptionKey: @"loopback bind failed"}];
        return NO;
    }
    socklen_t length = sizeof(address);
    if (getsockname(fd, (struct sockaddr *)&address, &length) != 0) {
        close(fd);
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.videoproxy" code:3 userInfo:@{NSLocalizedDescriptionKey: @"getsockname failed"}];
        return NO;
    }
    unsigned short actualPort = ntohs(address.sin_port);
    [_lock lock];
    _listenFD = fd;
    _port = actualPort;
    _running = YES;
    _acceptThreadAlive = YES;
    _acceptGeneration += 1;
    NSUInteger generation = _acceptGeneration;
    [_lock unlock];

    NSThread *thread = [[NSThread alloc] initWithTarget:self selector:@selector(acceptLoop:) object:@(generation)];
    [thread setStackSize:512 * 1024];
    [thread start];
    return YES;
}

- (void)acceptLoop:(NSNumber *)generationNumber {
    NSUInteger generation = [generationNumber unsignedIntegerValue];
    @autoreleasepool {
        while (YES) {
            [_lock lock];
            int listenFD = _listenFD;
            BOOL running = _running;
            NSUInteger currentGeneration = _acceptGeneration;
            [_lock unlock];
            if (!running || listenFD < 0 || currentGeneration != generation) break;
            struct sockaddr_in client;
            socklen_t length = sizeof(client);
            int clientFD = accept(listenFD, (struct sockaddr *)&client, &length);
            if (clientFD < 0) {
                int acceptErrno = errno;
                if (acceptErrno == EINTR) continue;
                // Transient accept failures must not kill the listener while
                // _running stays YES (leaving a dead loopback port).
                if (acceptErrno == ECONNABORTED || acceptErrno == EMFILE || acceptErrno == ENFILE || acceptErrno == ENOBUFS || acceptErrno == ENOMEM) {
                    [NSThread sleepForTimeInterval:0.05];
                    continue;
                }
                break;
            }
            int one = 1;
            setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
            setsockopt(clientFD, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
            int sendBuffer = 256 * 1024;
            int receiveBuffer = 128 * 1024;
            setsockopt(clientFD, SOL_SOCKET, SO_SNDBUF, &sendBuffer, sizeof(sendBuffer));
            setsockopt(clientFD, SOL_SOCKET, SO_RCVBUF, &receiveBuffer, sizeof(receiveBuffer));
            struct timeval timeout;
            timeout.tv_sec = 20;
            timeout.tv_usec = 0;
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            timeout.tv_sec = 30;
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));

            [_lock lock];
            if (!_running || _acceptGeneration != generation || [_connections count] >= (NSUInteger)PPProxyMaxConnections) {
                _rejectedConnectionCount += 1;
                [_lock unlock];
                close(clientFD);
                continue;
            }
            _nextConnectionID += 1;
            PPVideoProxyConnection *connection = [[PPVideoProxyConnection alloc] initWithFD:clientFD
                                                                             connectionID:_nextConnectionID
                                                                                    proxy:self];
            [_connections addObject:connection];
            NSUInteger active = [_connections count];
            if (active > _peakConnectionCount) _peakConnectionCount = active;
            [_lock unlock];
            [connection start];
        }
        [_lock lock];
        if (_acceptGeneration == generation) _acceptThreadAlive = NO;
        [_lock unlock];
    }
}

- (void)stop {
    [_lock lock];
    int fd = _listenFD;
    _listenFD = -1;
    _running = NO;
    _acceptThreadAlive = NO;
    _acceptGeneration += 1;
    NSArray *connections = [_connections allObjects];
    [_connections removeAllObjects];
    [_sessions removeAllObjects];
    [_lock unlock];
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        close(fd);
    }
    for (PPVideoProxyConnection *connection in connections) {
        [connection shutdown];
    }
}

- (void)invalidateAll {
    [_lock lock];
    NSArray *connections = [_connections allObjects];
    [_sessions removeAllObjects];
    [_lock unlock];
    for (PPVideoProxyConnection *connection in connections) {
        [connection shutdown];
    }
}

- (NSDictionary *)registerURLs:(NSArray *)candidateURLs contentType:(NSString *)contentType {
    return [self registerURLs:candidateURLs contentType:contentType cacheKey:nil];
}

- (NSDictionary *)registerURLs:(NSArray *)candidateURLs contentType:(NSString *)contentType cacheKey:(NSString *)cacheKey {
    NSMutableArray *sanitized = [NSMutableArray array];
    if ([candidateURLs isKindOfClass:[NSArray class]]) {
        for (id candidate in candidateURLs) {
            if ([candidate isKindOfClass:[NSString class]] && [candidate length] > 0 && ![sanitized containsObject:candidate]) {
                [sanitized addObject:candidate];
            }
        }
    }
    if ([sanitized count] == 0) return nil;
    // Manual CDN preference is applied only to upos-* candidates. Akamai and
    // mcdn URLs never have their signed Host rewritten.
    sanitized = [[PPPreferences applyCDNPreferenceToCandidates:sanitized
                                                          mode:[[PPPreferences sharedPreferences] cdnMode]] mutableCopy];
    if ([sanitized count] == 0) return nil;
    NSError *startError = nil;
    if (![self startWithError:&startError]) {
        (void)startError;
        return nil;
    }
    NSString *token = PPRandomHexToken(16);
    PPVideoProxySession *session = [[PPVideoProxySession alloc] init];
    session.token = token;
    session.candidateURLs = [sanitized copy];
    session.contentType = [contentType length] > 0 ? [contentType copy] : @"video/mp4";
    session.cacheKey = [cacheKey length] > 0 ? [cacheKey copy] : nil;
    session.cacheGeneration = [cacheKey length] > 0 ? [[PPVideoAccelCache sharedCache] generation] : 0;
    session.expiresAt = CFAbsoluteTimeGetCurrent() + PPProxySessionTTL;
    [_lock lock];
    // v1.4.1 (review P2-05): bounded session table, expired entries dropped here
    // as well as on lookup, so a leaked token cannot pin memory forever.
    if ([_sessions count] >= 32) {
        NSTimeInterval now = CFAbsoluteTimeGetCurrent();
        NSMutableArray *expired = [NSMutableArray array];
        for (NSString *key in _sessions) {
            PPVideoProxySession *existing = [_sessions objectForKey:key];
            if (existing.expiresAt <= now) [expired addObject:key];
        }
        for (NSString *key in expired) [_sessions removeObjectForKey:key];
        while ([_sessions count] >= 32) {
            [_sessions removeObjectForKey:[[_sessions allKeys] objectAtIndex:0]];
        }
    }
    [_sessions setObject:session forKey:token];
    unsigned short port = _port;
    [_lock unlock];
    NSString *localURL = [NSString stringWithFormat:@"http://127.0.0.1:%u/stream/%@.mp4", (unsigned int)port, token];
    return @{@"token": token, @"localURL": localURL, @"expiresAt": @(session.expiresAt)};
}

- (NSString *)localURLForToken:(NSString *)token {
    if ([token length] == 0) return nil;
    [_lock lock];
    BOOL running = _running;
    unsigned short port = _port;
    [_lock unlock];
    if (!running || port == 0) return nil;
    return [NSString stringWithFormat:@"http://127.0.0.1:%u/stream/%@.mp4", (unsigned int)port, token];
}

- (void)invalidateToken:(NSString *)token {
    if ([token length] == 0) return;
    NSMutableArray *victims = [NSMutableArray array];
    [_lock lock];
    [_sessions removeObjectForKey:token];
    for (PPVideoProxyConnection *connection in _connections) {
        if ([[connection token] isEqualToString:token]) [victims addObject:connection];
    }
    [_lock unlock];
    for (PPVideoProxyConnection *connection in victims) [connection shutdown];
}

- (PPVideoProxySession *)sessionForToken:(NSString *)token {
    if ([token length] == 0) return nil;
    [_lock lock];
    PPVideoProxySession *session = [_sessions objectForKey:token];
    if (session != nil && CFAbsoluteTimeGetCurrent() >= session.expiresAt) {
        [_sessions removeObjectForKey:token];
        session = nil;
    }
    [_lock unlock];
    return session;
}

- (void)noteTotalRequest { [_lock lock]; _totalRequestCount += 1; [_lock unlock]; }
- (void)notePartialResponse { [_lock lock]; _partialResponseCount += 1; [_lock unlock]; }
- (void)noteUpstreamSwitch { [_lock lock]; _upstreamSwitchCount += 1; [_lock unlock]; }
- (void)noteBytesForwarded:(unsigned long long)bytes { [_lock lock]; _bytesForwarded += bytes; [_lock unlock]; }
- (void)connectionFinished:(PPVideoProxyConnection *)connection { [_lock lock]; [_connections removeObject:connection]; [_lock unlock]; }

#ifdef ENABLE_AUTOTEST
+ (long)ppConnectionsCreated { return __sync_add_and_fetch(&gPPProxyConnCreated, 0); }
+ (long)ppConnectionsDealloced { return __sync_add_and_fetch(&gPPProxyConnDealloced, 0); }
#endif
@end

@implementation PPVideoProxyConnection

- (instancetype)initWithFD:(int)fd connectionID:(NSUInteger)connectionID proxy:(PPVideoProxyServer *)proxy {
    self = [super init];
    if (self) {
#ifdef ENABLE_AUTOTEST
        __sync_add_and_fetch(&gPPProxyConnCreated, 1);
#endif
        _fd = fd;
        _connectionID = connectionID;
        _proxy = proxy;
        _contentLength = -1;
        _bytesSent = 0;
    }
    return self;
}

- (NSString *)token { return _token; }

- (void)dealloc {
#ifdef ENABLE_AUTOTEST
    __sync_add_and_fetch(&gPPProxyConnDealloced, 1);
#endif
    int fdToClose = -1;
    @synchronized (self) {
        if (_fd >= 0 && _fdUsers == 0) {
            fdToClose = _fd;
            _fd = -1;
            _closed = YES;
        } else if (_fd >= 0) {
            _fdCloseRequested = YES;
        }
    }
    if (fdToClose >= 0) {
        shutdown(fdToClose, SHUT_RDWR);
        close(fdToClose);
    }
}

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

- (BOOL)isDone { @synchronized (self) { return _done; } }
- (BOOL)isCancelled { @synchronized (self) { return _cancelled; } }
- (BOOL)headersSent { @synchronized (self) { return _headersSent; } }
- (BOOL)forcedStop { @synchronized (self) { return _cancelReason != nil && [_cancelReason isEqualToString:@"proxy stop"]; } }

- (void)start {
    // v1.4.1 (review P1-06): bounded stack for every connection thread.
    NSThread *worker = [[NSThread alloc] initWithTarget:self selector:@selector(run) object:nil];
    [worker setStackSize:256 * 1024];
    [worker start];
}

- (BOOL)sendFullRangeHeaders:(unsigned long long)start end:(unsigned long long)end total:(long long)total requested:(NSUInteger)requested {
    NSMutableString *header = [NSMutableString string];
    [header appendString:@"HTTP/1.1 206 Partial Content\r\n"];
    [header appendFormat:@"Content-Type: %@\r\n", _session.contentType.length > 0 ? _session.contentType : @"video/mp4"];
    [header appendFormat:@"Content-Length: %lu\r\n", (unsigned long)requested];
    [header appendFormat:@"Content-Range: bytes %llu-%llu/%lld\r\n", start, end, total];
    [header appendString:@"Accept-Ranges: bytes\r\nConnection: close\r\n\r\n"];
    int cfd = [self acquireFD];
    if (cfd < 0) return NO;
    BOOL ok = PPProxySendAll(cfd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
    [self releaseFD];
    return ok;
}

// Serve a fully declared 206 response using cached prefix bytes and continue
// seamlessly from offset (start+served) via a Range request for the remainder.
// The client always receives exactly requested bytes, never a truncated 206.
- (void)serveCachedPrefixData:(NSData *)cached cacheStart:(unsigned long long)start cacheEnd:(unsigned long long)end totalLength:(long long)total requested:(NSUInteger)requested {
    NSUInteger served = (NSUInteger)[cached length];
    if (served == 0 || served > requested || total <= 0 || end >= (unsigned long long)total) { [self finishOnce]; return; }
#ifdef ENABLE_AUTOTEST
    PPPerfTraceMark(@"cache_prefix", [NSString stringWithFormat:@"conn=%lu start=%llu served=%lu requested=%lu", (unsigned long)_connectionID, start, (unsigned long)served, (unsigned long)requested]);
#endif
    if (![self sendFullRangeHeaders:start end:end total:total requested:requested]) { [self finishOnce]; return; }
    int cfd = [self acquireFD];
    BOOL sent = (cfd >= 0);
    if (sent) {
        sent = PPProxySendAll(cfd, [cached bytes], [cached length]);
        [self releaseFD];
    }
    if (!sent) { [self finishOnce]; return; }
    [_proxy notePartialResponse];
    [_proxy noteBytesForwarded:(unsigned long long)served];
    if (served >= requested) {
        @synchronized (self) { _headersSent = YES; _done = YES; _bytesSent = served; }
        [self finishOnce];
        return;
    }
    unsigned long long contStart = start + (unsigned long long)served;
    @synchronized (self) {
        _headersSent = YES;
        _sendBody = NO;
        _upstreamRangeStart = contStart;
        _upstreamTotalLength = total;
        _upstreamBytesReceived = 0;
        _bytesSent = served;
    }
    NSArray *candidates = _session.candidateURLs;
    for (NSUInteger index = 0; index < [candidates count]; index++) {
        if ([self isCancelled] || [self forcedStop]) break;
        if ([self peerClosed]) { [self cancelUpstream:@"downstream closed"]; break; }
        NSString *candidate = [candidates objectAtIndex:index];
        NSString *rangeHeader = [NSString stringWithFormat:@"bytes=%llu-%llu", contStart, end];
        dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
        _attemptSemaphore = semaphore;
        @synchronized (self) {
            _attemptStart = CFAbsoluteTimeGetCurrent();
            _windowStart = _attemptStart;
            _windowBytes = 0;
            _upstreamStatus = 0;
            _sendBody = NO;
        }
        __weak PPVideoProxyConnection *weakConn = self;
        LNKMediaStream *stream = [[PPNetworkClient sharedClient]
            mediaStreamRequestWithURL:candidate
                                method:@"GET"
                           rangeHeader:rangeHeader
                               timeout:5.0
                           bufferBytes:256 * 1024
                        connectTimeout:2.5
                            onResponse:^(LNKMediaResponse *response) {
                                PPVideoProxyConnection *ss = weakConn;
                                if (ss == nil) return;
                                BOOL ok = NO;
                                long long respTotal = response.contentLength;
                                unsigned long long respStart = 0;
                                if ([response.contentRange length] > 0) {
                                    PPProxyParseContentRange(response.contentRange, &respStart, &respTotal);
                                }
                                if (response.statusCode == 206 && respStart == contStart && respTotal > 0) ok = YES;
                                if (!ok) {
                                    [ss abortAttempt:[NSString stringWithFormat:@"continuation status %ld start=%llu", (long)response.statusCode, respStart]];
                                    return;
                                }
                                @synchronized (ss) {
                                    ss->_upstreamStatus = response.statusCode;
                                    ss->_contentRange = [response.contentRange copy];
                                    ss->_contentLength = response.contentLength;
                                    ss->_acceptsRanges = response.acceptsRanges;
                                    ss->_upstreamRangeStart = respStart;
                                    ss->_upstreamTotalLength = respTotal;
                                    ss->_sendBody = YES;
                                    ss->_headersSent = YES;
                                }
#ifdef ENABLE_AUTOTEST
                                PPPerfTraceMark(@"continuation_response", [NSString stringWithFormat:@"conn=%lu status=%ld start=%llu", (unsigned long)ss->_connectionID, (long)response.statusCode, respStart]);
#endif
                            }
                                onData:^(NSData *chunk) {
                                    PPVideoProxyConnection *ss = weakConn;
                                    if (ss != nil) [ss handleData:chunk];
                                }
                                onComplete:^(NSError *error) {
                                    (void)error;
                                    PPVideoProxyConnection *ss = weakConn;
                                    if (ss != nil) { @synchronized (ss) { ss->_done = YES; } }
                                    dispatch_semaphore_signal(semaphore);
                                }];
        @synchronized (self) { _stream = stream; }
        if (stream == nil) continue;
        while (YES) {
            long wr = dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)));
            if (wr == 0) break;
            if ([self forcedStop] || [self isCancelled]) { [self cancelUpstream:@"proxy stop"]; break; }
            if ([self peerClosed]) { [self cancelUpstream:@"downstream closed"]; break; }
            BOOL body = NO;
            NSTimeInterval attemptStart = 0.0;
            @synchronized (self) { body = _sendBody; attemptStart = _attemptStart; }
            if (!body && CFAbsoluteTimeGetCurrent() - attemptStart >= 6.0) {
                [self abortAttempt:@"continuation startup timeout"];
                break;
            }
        }
        if ([self forcedStop] || [self isCancelled] || [self peerClosed]) break;
        BOOL body = NO;
        @synchronized (self) { body = _sendBody; }
        if (body) break;
    }
    [self finishOnce];
}

- (void)run {
    @autoreleasepool {
        NSString *request = [self readRequest];
        if (request == nil) {
            [self sendSimpleError:400];
            [self finishOnce];
            return;
        }
        NSArray *lines = [request componentsSeparatedByString:@"\r\n"];
        if ([lines count] < 1) {
            [self sendSimpleError:400];
            [self finishOnce];
            return;
        }
        NSArray *requestTokens = [[lines objectAtIndex:0] componentsSeparatedByString:@" "];
        if ([requestTokens count] < 2) {
            [self sendSimpleError:400];
            [self finishOnce];
            return;
        }
        _method = [[requestTokens objectAtIndex:0] copy];
        NSString *path = [requestTokens objectAtIndex:1];
        NSRange queryRange = [path rangeOfString:@"?"];
        if (queryRange.location != NSNotFound) {
            path = [path substringToIndex:queryRange.location];
        }

        NSMutableDictionary *headers = [NSMutableDictionary dictionary];
        for (NSUInteger index = 1; index < [lines count]; index++) {
            NSString *line = [lines objectAtIndex:index];
            NSRange colon = [line rangeOfString:@":"];
            if (colon.location == NSNotFound) continue;
            NSString *name = [[line substringToIndex:colon.location] lowercaseString];
            NSString *value = [[line substringFromIndex:colon.location + 1]
                stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            if ([name length] > 0) headers[name] = value;
        }

        if (![path hasPrefix:@"/stream/"]) {
            [self sendSimpleError:404];
            [self finishOnce];
            return;
        }
        NSString *fileName = [path lastPathComponent];
        if (![[fileName lowercaseString] hasSuffix:@".mp4"]) {
            [self sendSimpleError:404];
            [self finishOnce];
            return;
        }
        NSString *token = [fileName stringByDeletingPathExtension];
        if ([token length] < 16) {
            [self sendSimpleError:404];
            [self finishOnce];
            return;
        }
        _token = [token copy];
        _session = [_proxy sessionForToken:token];
        if (_session == nil) {
            [self sendSimpleError:404];
            [self finishOnce];
            return;
        }
        if (!([_method isEqualToString:@"GET"] || [_method isEqualToString:@"HEAD"])) {
            [self sendSimpleError:405];
            [self finishOnce];
            return;
        }
        NSString *range = [headers objectForKey:@"range"];
        if (!PPProxyRangeLooksValid(range)) {
            [self sendSimpleError:400];
            [self finishOnce];
            return;
        }
        _localRange = [range copy];
        [_proxy noteTotalRequest];
        PPProxyATLog(@"PROXY_REQ method=%@ range=%@ cache=%d", _method, _localRange.length > 0 ? _localRange : @"-", _session.cacheKey.length > 0 ? 1 : 0);
#ifdef ENABLE_AUTOTEST
        PPPerfTraceMark(@"proxy_req", [NSString stringWithFormat:@"conn=%lu method=%@ range=%@", (unsigned long)_connectionID, _method, _localRange.length > 0 ? _localRange : @"-"]);
#endif

        // Cache fast path: answer a Range entirely from local 256 KB chunks with
        // HTTP 206 Partial Content without touching the network.
        if ([_session.cacheKey length] > 0 && [_method isEqualToString:@"GET"] && [range length] > 0) {
            unsigned long long cacheStart = 0;
            unsigned long long cacheEnd = 0;
            BOOL hasEnd = NO;
            if (PPProxyParseByteRange(range, &cacheStart, &cacheEnd, &hasEnd)) {
                // iOS 6 AVPlayer rejects a 206 response whose Content-Range is
                // shorter than the requested range (it expects one continuous
                // stream). Only serve from cache when every requested byte is
                // present in complete chunks; partially covered large ranges
                // go to the upstream path unchanged.
                if (hasEnd && cacheEnd >= cacheStart &&
                    cacheEnd - cacheStart + 1 <= (unsigned long long)PPProxyMaxCacheServeBytes) {
                    NSUInteger requested = (NSUInteger)(cacheEnd - cacheStart + 1);
                    NSUInteger servedLength = 0;
                    long long totalLength = 0;
                    NSData *cached = [[PPVideoAccelCache sharedCache] cachedDataForMediaKey:_session.cacheKey
                                                                                   offset:cacheStart
                                                                                maxLength:requested
                                                                                outLength:&servedLength
                                                                              totalLength:&totalLength];
                    if (cached != nil && servedLength > 0 && servedLength <= requested && totalLength > 0 &&
                        cacheEnd < (unsigned long long)totalLength) {
                        PPProxyATLog(@"PROXY_CACHE_HIT range=%@ start=%llu requested=%lu served=%lu total=%lld", range, cacheStart, (unsigned long)requested, (unsigned long)servedLength, totalLength);
                        if (servedLength == requested) {
                            NSMutableString *header = [NSMutableString string];
                            [header appendString:@"HTTP/1.1 206 Partial Content\r\n"];
                            [header appendFormat:@"Content-Type: %@\r\n", _session.contentType.length > 0 ? _session.contentType : @"video/mp4"];
                            [header appendFormat:@"Content-Length: %lu\r\n", (unsigned long)servedLength];
                            [header appendFormat:@"Content-Range: bytes %llu-%llu/%lld\r\n",
                                cacheStart, cacheStart + (unsigned long long)servedLength - 1, totalLength];
                            [header appendString:@"Accept-Ranges: bytes\r\nConnection: close\r\n\r\n"];
                            int cfd = [self acquireFD];
                            BOOL ok = (cfd >= 0);
                            if (ok) {
                                ok = PPProxySendAll(cfd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]) &&
                                     PPProxySendAll(cfd, [cached bytes], [cached length]);
                                [self releaseFD];
                            }
                            if (ok) {
                                @synchronized (self) { _headersSent = YES; _done = YES; }
                                [_proxy notePartialResponse];
                                [_proxy noteBytesForwarded:(unsigned long long)servedLength];
                                [self finishOnce];
                                return;
                            }
                            [self finishOnce];
                            return;
                        }
                        if (servedLength >= 131072 || (NSUInteger)servedLength * 2 >= requested) {
                            [self serveCachedPrefixData:cached cacheStart:cacheStart cacheEnd:cacheEnd totalLength:totalLength requested:requested];
                            return;
                        }
                        // Too little prefix: a single upstream request is cheaper
                        // than opening a continuation Range for the remainder.
                    }
                }
                PPProxyATLog(@"PROXY_CACHE_MISS range=%@ start=%llu", range, cacheStart);
            }
        }

        // v1.3.1: large open startup Range (bytes=0-N). Wait briefly for the
        // 2 MB head prefetch, then send the cached prefix immediately and
        // continue the remaining bytes from the upstream Range seamlessly.
        if ([_session.cacheKey length] > 0 && [_method isEqualToString:@"GET"] && [range length] > 0) {
            unsigned long long ls = 0, le = 0; BOOL lHasEnd = NO;
            if (PPProxyParseByteRange(range, &ls, &le, &lHasEnd) && lHasEnd && le >= ls &&
                (le - ls + 1) > (unsigned long long)PPProxyMaxCacheServeBytes) {
                PPVideoAccelCache *pcache = [PPVideoAccelCache sharedCache];
                if (ls == 0) {
                    // Prefetch is started only after the current item is ready, so
                    // a short start-of-file wait cannot delay another startup.
                    NSTimeInterval waitDeadline = CFAbsoluteTimeGetCurrent() + 0.45;
                    while (CFAbsoluteTimeGetCurrent() < waitDeadline) {
                        if ([pcache ramPrefixBytesForMediaKey:_session.cacheKey] >= 512 * 1024) break;
                        if (![pcache isPrefetchingMediaKey:_session.cacheKey]) break;
                        usleep(15000);
                    }
                }
                NSUInteger lRequested = (NSUInteger)(le - ls + 1);
                NSUInteger lServed = 0; long long lTotal = 0;
                NSData *lCached = [pcache cachedDataForMediaKey:_session.cacheKey offset:ls
                                                       maxLength:MIN(lRequested, (NSUInteger)PPProxyMaxCacheServeBytes)
                                                       outLength:&lServed totalLength:&lTotal];
                if (lCached != nil && lServed >= 131072 && lTotal > 0 && le < (unsigned long long)lTotal) {
                    PPProxyATLog(@"PROXY_CACHE_PREFIX range=%@ served=%lu total=%lld", range, (unsigned long)lServed, lTotal);
                    [self serveCachedPrefixData:lCached cacheStart:ls cacheEnd:le totalLength:lTotal requested:lRequested];
                    return;
                }
            }
        }

        NSArray *candidates = _session.candidateURLs;
        NSUInteger candidateCount = [candidates count];
        for (NSUInteger index = 0; index < candidateCount; index++) {
            if ([self isCancelled]) break;
            if (index > 0) [_proxy noteUpstreamSwitch];
            @synchronized (self) {
                _done = NO;
                _headersSent = NO;
                _sendBody = NO;
                _upstreamStatus = 0;
                _contentRange = nil;
                _contentLength = -1;
                _acceptsRanges = NO;
                _upstreamRangeStart = 0;
                _upstreamTotalLength = -1;
                _upstreamBytesReceived = 0;
                _attemptStart = CFAbsoluteTimeGetCurrent();
                _windowStart = _attemptStart;
                _windowBytes = 0;
            }
            dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
            _attemptSemaphore = semaphore;
            dispatch_semaphore_t attemptSemaphore = semaphore;
            NSString *candidate = [candidates objectAtIndex:index];
            __weak PPVideoProxyConnection *weakConn = self;
            LNKMediaStream *stream = [[PPNetworkClient sharedClient]
                mediaStreamRequestWithURL:candidate
                                    method:_method
                               rangeHeader:_localRange
                                   timeout:5.0
                               bufferBytes:256 * 1024
                            connectTimeout:2.5
                                onResponse:^(LNKMediaResponse *response) {
                                    PPVideoProxyConnection *ss = weakConn;
                                    if (ss != nil) [ss handleResponse:response];
                                }
                                onData:^(NSData *chunk) {
                                    PPVideoProxyConnection *ss = weakConn;
                                    if (ss != nil) [ss handleData:chunk];
                                }
                                onComplete:^(NSError *error) {
                                    (void)error;
                                    PPVideoProxyConnection *ss = weakConn;
                                    if (ss != nil) {
                                        @synchronized (ss) {
                                            ss->_done = YES;
                                        }
                                    }
                                    dispatch_semaphore_signal(attemptSemaphore);
                                }];
            @synchronized (self) { _stream = stream; }
            if (stream == nil) {
                continue;
            }

            while (YES) {
                long waitResult = dispatch_semaphore_wait(semaphore,
                    dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)));
                if (waitResult == 0) break;
                if ([self forcedStop]) {
                    [self cancelUpstream:@"proxy stop"];
                    break;
                }
                if ([self peerClosed]) {
                    [self cancelUpstream:@"downstream closed"];
                    break;
                }
                NSTimeInterval now = CFAbsoluteTimeGetCurrent();
                if (![self headersSent]) {
                    // Worst-case startup budget: abandon a candidate that has not
                    // delivered headers within ~9 s and immediately try the next.
                    NSTimeInterval attemptStart;
                    @synchronized (self) { attemptStart = _attemptStart; }
                    if (now - attemptStart >= 6.5) {
                        [self abortAttempt:@"startup timeout"];
                        break;
                    }
                } else {
                    // Effective low-speed guard: libcurl's low-speed limit is rate
                    // based; the proxy additionally requires >=16 KB/s averaged
                    // over a 5 s window during startup/seek tail.
                    // v1.2.0 (audit P2-6): counters are snapshotted under the lock.
                    NSTimeInterval attemptStart = 0.0;
                    NSTimeInterval windowStart = 0.0;
                    unsigned long long received = 0;
                    unsigned long long windowBytes = 0;
                    @synchronized (self) {
                        attemptStart = _attemptStart;
                        windowStart = _windowStart;
                        received = _upstreamBytesReceived;
                        windowBytes = _windowBytes;
                    }
                    if (now - attemptStart >= 15.0) continue;
                    if (now - windowStart >= 5.0) {
                        unsigned long long delta = received >= windowBytes ? (received - windowBytes) : 0;
                        if (delta < 16ULL * 1024ULL * 5ULL) {
                            [self cancelUpstream:@"low speed"];
                            break;
                        }
                        @synchronized (self) {
                            _windowBytes = received;
                            _windowStart = now;
                        }
                    }
                }
            }
            if ([self isCancelled] || [self forcedStop]) break;
            if ([self peerClosed]) {
                [self cancelUpstream:@"downstream closed"];
                break;
            }
            if ([self headersSent]) break;
        }
        if (![self headersSent] && ![self isCancelled]) {
            [self sendSimpleError:502];
        }
        [self finishOnce];
    }
}

- (void)handleResponse:(LNKMediaResponse *)response {
    NSInteger status = response.statusCode;
#ifdef ENABLE_AUTOTEST
    LNKMetrics *metrics = response.metrics;
    PPPerfTraceMark(@"upstream_response", [NSString stringWithFormat:@"conn=%lu status=%ld dns_ms=%.1f connect_ms=%.1f tls_ms=%.1f firstByte_ms=%.1f", (unsigned long)_connectionID, (long)status, metrics.dns * 1000.0, metrics.connect * 1000.0, metrics.tls * 1000.0, metrics.firstByte * 1000.0]);
#endif
    @synchronized (self) {
        _upstreamStatus = status;
        _contentRange = [response.contentRange copy];
        _contentLength = response.contentLength;
        _acceptsRanges = response.acceptsRanges;
        _upstreamRangeStart = 0;
        _upstreamTotalLength = response.contentLength;
        if ([response.contentRange length] > 0) {
            PPProxyParseContentRange(response.contentRange, &_upstreamRangeStart, &_upstreamTotalLength);
        } else if (status != 200) {
            _upstreamTotalLength = -1;
        }
    }
    if (PPProxyStatusIsRetryable(status)) {
        [self abortAttempt:[NSString stringWithFormat:@"upstream status %ld", (long)status]];
        return;
    }
    BOOL acceptable = (status == 200 || status == 206 || status == 416 ||
                       (status >= 400 && status < 500));
    if (!acceptable) {
        [self abortAttempt:[NSString stringWithFormat:@"upstream status %ld", (long)status]];
        return;
    }
    BOOL noBody = ([_method isEqualToString:@"HEAD"] || status == 416 || status == 204);
    BOOL wroteHeaders = [self writeHeadersForResponse:response noBody:noBody];
    if (!wroteHeaders) {
        [self cancelUpstream:@"downstream header write failed"];
        return;
    }
    @synchronized (self) {
        _headersSent = YES;
        _sendBody = !noBody;
        if (status == 206) [_proxy notePartialResponse];
        if (noBody) {
            _done = YES;
            if (_attemptSemaphore != nil) dispatch_semaphore_signal(_attemptSemaphore);
        }
    }
    if (noBody) {
        [_stream cancel];
    }
}

- (void)handleData:(NSData *)chunk {
    BOOL shouldSend = NO;
    BOOL firstUpstreamData = NO;
    @synchronized (self) {
        firstUpstreamData = (_upstreamBytesReceived == 0);
        if (_closed || _finished || _cancelled) return;
        shouldSend = _sendBody;
    }
    if (!shouldSend) return;
    int fd = [self acquireFD];
    BOOL sent = (fd >= 0);
    if (sent) {
        sent = PPProxySendAll(fd, [chunk bytes], [chunk length]);
        [self releaseFD];
    }
    if (!sent) {
        [self cancelUpstream:@"downstream body write failed"];
        return;
    }
    @synchronized (self) {
        _bytesSent += (unsigned long long)[chunk length];
        _upstreamBytesReceived += (unsigned long long)[chunk length];
        NSInteger buffered = (NSInteger)[_stream bufferedBytes];
        if (buffered > _maxBufferedBytes) _maxBufferedBytes = buffered;
    }
#ifdef ENABLE_AUTOTEST
    if (firstUpstreamData) PPPerfTraceMark(@"upstream_first_data", [NSString stringWithFormat:@"conn=%lu bytes=%lu", (unsigned long)_connectionID, (unsigned long)[chunk length]]);
#endif
    [_proxy noteBytesForwarded:(unsigned long long)[chunk length]];

    NSString *cacheKey = _session.cacheKey;
    if ([cacheKey length] > 0) {
        unsigned long long upstreamOffset;
        long long totalLength;
        @synchronized (self) {
            upstreamOffset = _upstreamRangeStart + _upstreamBytesReceived - (unsigned long long)[chunk length];
            totalLength = _upstreamTotalLength;
        }
        [[PPVideoAccelCache sharedCache] storeUpstreamData:chunk
                                                    offset:upstreamOffset
                                                   mediaKey:cacheKey
                                                totalLength:totalLength
                                                 generation:_session.cacheGeneration];
    }
}

- (BOOL)writeHeadersForResponse:(LNKMediaResponse *)response noBody:(BOOL)noBody {
    NSMutableString *header = [NSMutableString string];
    [header appendFormat:@"HTTP/1.1 %ld %@\r\n", (long)response.statusCode, PPProxyReason((int)response.statusCode)];
    NSString *contentType = [_session.contentType length] > 0 ? _session.contentType : @"video/mp4";
    [header appendFormat:@"Content-Type: %@\r\n", contentType];
    // v1.2.0 (audit P2-5): noBody responses (416/204 and HEAD) never forward a
    // body. Declare Content-Length: 0 for 416/204 so the client does not wait
    // for bytes that never arrive; HEAD keeps the resource length it describes.
    // A 416 also carries "Content-Range: bytes */total" when the total is known.
    BOOL headRequest = [_method isEqualToString:@"HEAD"];
    if (noBody && !headRequest) {
        [header appendString:@"Content-Length: 0\r\n"];
        if (response.statusCode == 416) {
            long long total = _upstreamTotalLength;
            if (total < 0 && [response.contentRange length] > 0) {
                PPProxyParseContentRange(response.contentRange, NULL, &total);
            }
            if (total >= 0) {
                [header appendFormat:@"Content-Range: bytes */%lld\r\n", total];
            }
        }
    } else {
        if (response.contentLength >= 0) {
            [header appendFormat:@"Content-Length: %lld\r\n", response.contentLength];
        }
        if ([response.contentRange length] > 0) {
            [header appendFormat:@"Content-Range: %@\r\n", response.contentRange];
        }
    }
    [header appendString:@"Accept-Ranges: bytes\r\n"];
    [header appendString:@"Connection: close\r\n\r\n"];
    int fd = [self acquireFD];
    if (fd < 0) return NO;
    BOOL sent = PPProxySendAll(fd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
    [self releaseFD];
    return sent;
}

- (void)sendSimpleError:(int)status {
    PPProxyATLog(@"PROXY_ERROR status=%d range=%@", status, _localRange.length > 0 ? _localRange : @"-");
    NSMutableString *header = [NSMutableString string];
    [header appendFormat:@"HTTP/1.1 %d %@\r\n", status, PPProxyReason(status)];
    [header appendString:@"Content-Type: text/plain\r\n"];
    [header appendString:@"Content-Length: 0\r\n"];
    [header appendString:@"Connection: close\r\n\r\n"];
    int fd = [self acquireFD];
    if (fd < 0) return;
    PPProxySendAll(fd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
    [self releaseFD];
}

- (NSString *)readRequest {
    char buffer[PPProxyMaxRequestBytes];
    size_t used = 0;
    BOOL sawTerminator = NO;
    while (used < PPProxyMaxRequestBytes - 1) {
        int fd = [self acquireFD];
        if (fd < 0) return nil;
        ssize_t result = recv(fd, buffer + used, PPProxyMaxRequestBytes - 1 - used, 0);
        [self releaseFD];
        if (result > 0) {
            used += (size_t)result;
            buffer[used] = '\0';
            if (strstr(buffer, "\r\n\r\n") != NULL) {
                sawTerminator = YES;
                break;
            }
            continue;
        }
        if (result == 0) break;
        if (errno == EINTR) continue;
        return nil;
    }
    if (!sawTerminator || used == 0) return nil;
    buffer[used] = '\0';
    NSString *request = [NSString stringWithUTF8String:buffer];
    if (request == nil) {
        request = [[NSString alloc] initWithBytes:buffer length:used encoding:NSISOLatin1StringEncoding];
    }
    return request;
}

- (BOOL)peerClosed {
    int fd = [self acquireFD];
    if (fd < 0) return YES;
    char byte = 0;
    ssize_t result = recv(fd, &byte, 1, MSG_PEEK | MSG_DONTWAIT);
    [self releaseFD];
    if (result == 0) return YES;
    if (result < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK || errno == EINTR) return NO;
        return YES;
    }
    return NO;
}

- (void)abortAttempt:(NSString *)reason {
    @synchronized (self) {
        if (_cancelReason == nil) _cancelReason = [reason copy];
        _sendBody = NO;
    }
    [_stream cancel];
}

- (void)cancelUpstream:(NSString *)reason {
    @synchronized (self) {
        if (_cancelReason == nil) _cancelReason = [reason copy];
        _cancelled = YES;
        _sendBody = NO;
    }
    [_stream cancel];
}

- (void)shutdown {
    @synchronized (self) {
        _cancelReason = [@"proxy stop" copy];
        _cancelled = YES;
    }
    [_stream cancel];
    int fd = [self acquireFD];
    if (fd >= 0) {
        shutdown(fd, SHUT_RDWR);
        [self releaseFD];
    }
}

- (void)closeSocket {
    int fdToClose = -1;
    @synchronized (self) {
        if (_closed) return;
        _closed = YES;
        if (_fdUsers == 0 && _fd >= 0) {
            fdToClose = _fd;
            _fd = -1;
        } else {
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
        if (_finished) return;
        _finished = YES;
    }
    LNKMediaStream *streamToCancel = _stream;
    _stream = nil;
    [streamToCancel cancel];
    [self closeSocket];
    [_proxy connectionFinished:self];
}

@end
