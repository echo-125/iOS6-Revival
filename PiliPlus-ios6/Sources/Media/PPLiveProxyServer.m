#import "PPLiveProxyServer.h"
#import "PPLiveAPI.h"
#import "PPAPIConstants.h"
#import "LegacyNetworkKit.h"
#import "PPAutotestLog.h"

#include <sys/socket.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <unistd.h>
#include <errno.h>
#include <string.h>
#include <sys/time.h>
#include <limits.h>
#include <stdarg.h>

#ifdef ENABLE_AUTOTEST
static void PPLiveProxyATLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    PPATLogAppend(line);
}
static volatile long gPPLiveProxyConnCreated = 0;
static volatile long gPPLiveProxyConnDealloced = 0;
#else
#define PPLiveProxyATLog(...) ((void)0)
#endif

static const int PPLiveProxyMaxConnections = 16;
static const size_t PPLiveProxyMaxRequestBytes = 8192;
static const NSUInteger PPLiveProxyMaxMapEntries = 64;
static const NSTimeInterval PPLiveProxySessionTTL = 3600.0;
// v1.4.1 (review P2-06): a slow prepare may ask for the seeded playlist after
// more than 3 s; keep it for 10 s, still consumed exactly once.
static const NSTimeInterval PPLiveProxySeedTTL = 10.0;
static const NSTimeInterval PPLiveProxyPlaylistTimeout = 10.0;
static const NSTimeInterval PPLiveProxySegmentTimeout = 8.0;
static const NSTimeInterval PPLiveProxySegmentConnectTimeout = 5.0;

static NSString *PPLiveProxyReason(int status) {
    switch (status) {
        case 200: return @"OK";
        case 400: return @"Bad Request";
        case 404: return @"Not Found";
        case 405: return @"Method Not Allowed";
        case 500: return @"Internal Server Error";
        case 502: return @"Bad Gateway";
        case 504: return @"Gateway Timeout";
        default: return @"Response";
    }
}

static BOOL PPLiveProxySendAll(int fd, const void *buffer, size_t length) {
    const char *bytes = (const char *)buffer;
    size_t sent = 0;
    while (sent < length) {
        ssize_t result = send(fd, bytes + sent, length - sent, 0);
        if (result > 0) {
            sent += (size_t)result;
            continue;
        }
        if (result < 0 && errno == EINTR) continue;
        return NO;
    }
    return YES;
}

static NSString *PPLiveProxyRandomToken(NSUInteger bytes) {
    unsigned char raw[32];
    if (bytes > sizeof(raw)) bytes = sizeof(raw);
    arc4random_buf(raw, bytes);
    NSMutableString *hex = [NSMutableString stringWithCapacity:bytes * 2];
    for (NSUInteger i = 0; i < bytes; i++) [hex appendFormat:@"%02x", raw[i]];
    return hex;
}

@interface PPLiveProxySession : NSObject
@property (nonatomic, copy) NSString *token;
@property (nonatomic, copy) NSString *roomId;
@property (nonatomic, copy) NSString *indexURL;
@property (nonatomic, copy) NSDictionary *headers;
@property (nonatomic, assign) NSTimeInterval expiresAt;
@property (nonatomic, strong) NSMutableDictionary *entries;   // key -> @{url, ext}
@property (nonatomic, strong) NSMutableDictionary *urlToKey;  // upstream URL -> key
@property (nonatomic, strong) NSMutableArray *order;
@property (nonatomic, assign) NSInteger nextID;
// v1.4.0 cold-start shortcut: the playlist fetched while registering the
// session is kept for a couple of seconds so AVPlayer's first index.m3u8
// request is answered locally instead of paying a second upstream round trip.
@property (nonatomic, strong) NSData *cachedPlaylistData;
@property (nonatomic, copy) NSString *cachedPlaylistFinalURL;
@property (nonatomic, assign) NSTimeInterval cachedPlaylistAt;
@property (nonatomic, assign) NSInteger lastMediaSequence;
@end

@implementation PPLiveProxySession
@end

@class PPLiveProxyConnection;

@interface PPLiveProxyServer () {
    int _listenFD;
    BOOL _running;
    BOOL _acceptThreadAlive;
    NSUInteger _acceptGeneration;
    unsigned short _port;
    NSLock *_lock;
    NSMutableDictionary *_sessions;
    NSMutableSet *_connections;
    NSUInteger _nextConnectionID;
    NSUInteger _totalRequestCount;
    NSUInteger _playlistRequestCount;
    NSUInteger _segmentRequestCount;
    NSUInteger _upstreamFailureCount;
    unsigned long long _bytesForwarded;
    NSTimeInterval _firstPlaylistAt;
    NSTimeInterval _firstSegmentAt;
    NSUInteger _maxMapEntryCount;
    NSString *_lastError;
    NSUInteger _seededPlaylistHitCount;
    NSUInteger _seededPlaylistExpiredCount;
    NSUInteger _playlistSequenceRegressionCount;
}
- (PPLiveProxySession *)sessionForToken:(NSString *)token;
- (NSDictionary *)entryForKey:(NSString *)key session:(PPLiveProxySession *)session;
- (NSString *)rewritePlaylist:(NSString *)body baseURL:(NSString *)baseURL session:(PPLiveProxySession *)session;
- (void)notePlaylistResponseBytes:(NSUInteger)bytes;
- (void)noteSegmentStartWithLength:(long long)contentLength;
- (void)noteBytesForwarded:(NSUInteger)bytes;
- (void)noteUpstreamFailure:(NSString *)reason;
- (void)setLastError:(NSString *)message;
- (void)connectionFinished:(PPLiveProxyConnection *)connection;
- (void)acceptLoop:(NSNumber *)generationNumber;
@end

@interface PPLiveProxyConnection : NSObject {
    int _fd;
    BOOL _fdClosed;
    BOOL _cancelled;
    BOOL _upstreamCancelled;
    NSUInteger _connectionID;
    __weak PPLiveProxyServer *_proxy;
    NSString *_token;
    NSString *_method;
    NSString *_file;
    PPLiveProxySession *_session;
    LNKMediaStream *_stream;
    BOOL _segmentHeadersSent;
    BOOL _segmentResponseOK;
    unsigned long long _segmentBytesSent;
    NSError *_segmentError;
}
- (instancetype)initWithFD:(int)fd connectionID:(NSUInteger)connectionID proxy:(PPLiveProxyServer *)proxy;
- (NSString *)token;
- (void)start;
- (void)shutdown;
- (void)cancelUpstream;
@end

@implementation PPLiveProxyServer

+ (instancetype)sharedServer {
    static PPLiveProxyServer *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPLiveProxyServer alloc] init];
    }
    return shared;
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
        _firstPlaylistAt = 0.0;
        _firstSegmentAt = 0.0;
        _maxMapEntryCount = 0;
        _lastError = nil;
    }
    return self;
}

- (BOOL)isRunning { [_lock lock]; BOOL v = _running; [_lock unlock]; return v; }
- (unsigned short)port { [_lock lock]; unsigned short v = _port; [_lock unlock]; return v; }
- (NSUInteger)activeConnectionCount { [_lock lock]; NSUInteger v = [_connections count]; [_lock unlock]; return v; }
- (NSUInteger)totalRequestCount { [_lock lock]; NSUInteger v = _totalRequestCount; [_lock unlock]; return v; }
- (NSUInteger)playlistRequestCount { [_lock lock]; NSUInteger v = _playlistRequestCount; [_lock unlock]; return v; }
- (NSUInteger)segmentRequestCount { [_lock lock]; NSUInteger v = _segmentRequestCount; [_lock unlock]; return v; }
- (NSUInteger)upstreamFailureCount { [_lock lock]; NSUInteger v = _upstreamFailureCount; [_lock unlock]; return v; }
- (unsigned long long)bytesForwarded { [_lock lock]; unsigned long long v = _bytesForwarded; [_lock unlock]; return v; }
- (NSTimeInterval)firstPlaylistAt { [_lock lock]; NSTimeInterval v = _firstPlaylistAt; [_lock unlock]; return v; }
- (NSTimeInterval)firstSegmentAt { [_lock lock]; NSTimeInterval v = _firstSegmentAt; [_lock unlock]; return v; }
- (NSUInteger)maxMapEntryCount { [_lock lock]; NSUInteger v = _maxMapEntryCount; [_lock unlock]; return v; }
- (NSUInteger)sessionCount { [_lock lock]; NSUInteger v = [_sessions count]; [_lock unlock]; return v; }
- (NSString *)lastError { [_lock lock]; NSString *v = [_lastError copy]; [_lock unlock]; return v; }
- (NSUInteger)currentMapEntryCount {
    [_lock lock];
    NSUInteger total = 0;
    for (NSString *token in _sessions) {
        PPLiveProxySession *session = [_sessions objectForKey:token];
        total += [session.entries count];
    }
    [_lock unlock];
    return total;
}

- (BOOL)startWithError:(NSError **)error {
    [_lock lock];
    if (_running && _acceptThreadAlive && _listenFD >= 0) { [_lock unlock]; return YES; }
    // A previous accept thread may have exited on its own (transient accept
    // failure): never trust _running alone, release any stale socket and rebind.
    int staleFD = _listenFD;
    _listenFD = -1;
    _running = NO;
    _acceptThreadAlive = NO;
    _acceptGeneration += 1;   // invalidate any lingering old accept thread immediately
    _port = 0;
    [_lock unlock];
    if (staleFD >= 0) { shutdown(staleFD, SHUT_RDWR); close(staleFD); }
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.liveproxy" code:1 userInfo:@{NSLocalizedDescriptionKey: @"socket creation failed"}];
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
    if (bind(fd, (struct sockaddr *)&address, sizeof(address)) != 0 || listen(fd, 32) != 0) {
        close(fd);
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.liveproxy" code:2 userInfo:@{NSLocalizedDescriptionKey: @"loopback bind failed"}];
        return NO;
    }
    socklen_t length = sizeof(address);
    if (getsockname(fd, (struct sockaddr *)&address, &length) != 0) {
        close(fd);
        if (error != NULL) *error = [NSError errorWithDomain:@"com.piliplus.ios6.liveproxy" code:3 userInfo:@{NSLocalizedDescriptionKey: @"getsockname failed"}];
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
                // Transient accept failures (ECONNABORTED/EMFILE/ENFILE/ENOBUFS)
                // must not kill the listener: exiting while _running stays YES
                // makes startWithError: return "already running" forever, so every
                // later live session gets a dead loopback port (AVPlayer "直播连接中断",
                // and retry does the same). Back off briefly; only exit on EBADF/EINVAL
                // or when stop() has already cleared _running.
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
            timeout.tv_sec = 12;
            timeout.tv_usec = 0;
            setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            timeout.tv_sec = 20;
            timeout.tv_usec = 0;
            setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
            [_lock lock];
            if (!_running || _acceptGeneration != generation || [_connections count] >= (NSUInteger)PPLiveProxyMaxConnections) {
                [_lock unlock];
                close(clientFD);
                continue;
            }
            _nextConnectionID += 1;
            PPLiveProxyConnection *connection = [[PPLiveProxyConnection alloc] initWithFD:clientFD connectionID:_nextConnectionID proxy:self];
            [_connections addObject:connection];
            [_lock unlock];
            [connection start];
        }
        // The listener thread is gone: clear the liveness flag so the next
        // startWithError: rebinds instead of reporting a dead proxy as ready.
        // Guard with the generation so a stale thread exiting after stop()+start()
        // cannot clear the flag of the new listener.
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
    for (PPLiveProxyConnection *connection in connections) [connection shutdown];
}

- (void)invalidateAll {
    [_lock lock];
    NSArray *connections = [_connections allObjects];
    [_sessions removeAllObjects];
    _firstPlaylistAt = 0.0;
    _firstSegmentAt = 0.0;
    [_lock unlock];
    for (PPLiveProxyConnection *connection in connections) [connection shutdown];
}

- (NSDictionary *)registerUpstreamPlaylistURL:(NSString *)url headers:(NSDictionary *)headers roomId:(NSString *)roomId {
    if ([url length] == 0) return nil;
    NSError *startError = nil;
    if (![self startWithError:&startError]) {
        [self setLastError:startError != nil ? [startError localizedDescription] : @"live proxy start failed"];
        return nil;
    }
    NSMutableDictionary *h = [NSMutableDictionary dictionary];
    if ([headers isKindOfClass:[NSDictionary class]]) [h addEntriesFromDictionary:headers];
    if ([h objectForKey:@"User-Agent"] == nil) [h setObject:PPAPIUserAgentWeb forKey:@"User-Agent"];
    if ([h objectForKey:@"Referer"] == nil) [h setObject:@"https://live.bilibili.com/" forKey:@"Referer"];
    if ([h objectForKey:@"Accept-Encoding"] == nil) [h setObject:@"identity" forKey:@"Accept-Encoding"];
    PPLiveProxySession *session = [[PPLiveProxySession alloc] init];
    session.token = PPLiveProxyRandomToken(16);
    session.roomId = roomId ?: @"";
    session.indexURL = [url copy];
    session.headers = [h copy];
    session.expiresAt = CFAbsoluteTimeGetCurrent() + PPLiveProxySessionTTL;
    session.entries = [NSMutableDictionary dictionary];
    session.urlToKey = [NSMutableDictionary dictionary];
    session.order = [NSMutableArray array];
    session.nextID = 0;
    session.cachedPlaylistAt = 0.0;
    [_lock lock];
    [_sessions setObject:session forKey:session.token];
    unsigned short port = _port;
    [_lock unlock];
    NSString *localURL = [NSString stringWithFormat:@"http://127.0.0.1:%u/live/%@/index.m3u8", (unsigned int)port, session.token];
    return @{@"token": session.token, @"localURL": localURL};
}

- (BOOL)seedPlaylistCacheForToken:(NSString *)token data:(NSData *)data finalURL:(NSString *)finalURL {
    if ([token length] == 0 || [data length] == 0) return NO;
    [_lock lock];
    PPLiveProxySession *session = [_sessions objectForKey:token];
    BOOL ok = NO;
    if (session != nil) {
        session.cachedPlaylistData = data;
        session.cachedPlaylistFinalURL = [finalURL length] > 0 ? finalURL : session.indexURL;
        session.cachedPlaylistAt = CFAbsoluteTimeGetCurrent();
        ok = YES;
    }
    [_lock unlock];
    PPLiveProxyATLog(@"LIVE_PROXY_SEED token=%@ bytes=%lu ok=%d", token, (unsigned long)[data length], ok ? 1 : 0);
    return ok;
}

- (NSData *)takeSeededPlaylistForToken:(NSString *)token finalURL:(NSString **)outFinalURL {
    if ([token length] == 0) return nil;
    NSData *data = nil;
    [_lock lock];
    PPLiveProxySession *session = [_sessions objectForKey:token];
    if (session != nil && [session.cachedPlaylistData length] > 0 &&
        (CFAbsoluteTimeGetCurrent() - session.cachedPlaylistAt) > PPLiveProxySeedTTL) {
        session.cachedPlaylistData = nil;
        session.cachedPlaylistFinalURL = nil;
        session.cachedPlaylistAt = 0.0;
        _seededPlaylistExpiredCount += 1;
        PPLiveProxyATLog(@"LIVE_PROXY_SEED_EXPIRED token=%@ total=%lu", token, (unsigned long)_seededPlaylistExpiredCount);
    }
    if (session != nil && [session.cachedPlaylistData length] > 0 &&
        (CFAbsoluteTimeGetCurrent() - session.cachedPlaylistAt) <= PPLiveProxySeedTTL) {
        data = session.cachedPlaylistData;
        if (outFinalURL != NULL) *outFinalURL = session.cachedPlaylistFinalURL;
        // One-shot: consuming the seed must leave nothing behind for the next
        // playlist refresh (serving the same playlist twice made AVPlayer
        // replay audio frames on iOS 6 and produced the echo/延音 report).
        session.cachedPlaylistData = nil;
        session.cachedPlaylistFinalURL = nil;
        session.cachedPlaylistAt = 0.0;
        _seededPlaylistHitCount += 1;
        PPLiveProxyATLog(@"LIVE_PROXY_SEED_CONSUME token=%@ bytes=%lu total_hits=%lu", token,
                         (unsigned long)[data length], (unsigned long)_seededPlaylistHitCount);
    }
    [_lock unlock];
    return data;
}

- (NSUInteger)seededPlaylistHitCount {
    [_lock lock];
    NSUInteger value = _seededPlaylistHitCount;
    [_lock unlock];
    return value;
}

- (NSUInteger)playlistSequenceRegressionCount {
    [_lock lock];
    NSUInteger value = _playlistSequenceRegressionCount;
    [_lock unlock];
    return value;
}

- (NSUInteger)seededPlaylistExpiredCount {
    [_lock lock];
    NSUInteger value = _seededPlaylistExpiredCount;
    [_lock unlock];
    return value;
}


- (void)noteMediaSequence:(NSInteger)sequence token:(NSString *)token {
    if (sequence < 0) return;
    [_lock lock];
    PPLiveProxySession *session = [_sessions objectForKey:token];
    if (session != nil) {
        if (session.lastMediaSequence >= 0 && sequence < session.lastMediaSequence) {
            _playlistSequenceRegressionCount += 1;
            PPLiveProxyATLog(@"LIVE_PROXY_SEQ_REGRESS token=%@ last=%ld new=%ld", token,
                             (long)session.lastMediaSequence, (long)sequence);
        } else {
            session.lastMediaSequence = sequence;
        }
    }
    [_lock unlock];
}




- (void)invalidateToken:(NSString *)token {
    if ([token length] == 0) return;
    NSMutableArray *victims = [NSMutableArray array];
    [_lock lock];
    [_sessions removeObjectForKey:token];
    for (PPLiveProxyConnection *connection in _connections) {
        if ([[connection token] isEqualToString:token]) [victims addObject:connection];
    }
    [_lock unlock];
    for (PPLiveProxyConnection *connection in victims) [connection shutdown];
}

- (PPLiveProxySession *)sessionForToken:(NSString *)token {
    if ([token length] == 0) return nil;
    [_lock lock];
    PPLiveProxySession *session = [_sessions objectForKey:token];
    if (session != nil && CFAbsoluteTimeGetCurrent() >= session.expiresAt) {
        [_sessions removeObjectForKey:token];
        session = nil;
    }
    [_lock unlock];
    return session;
}

- (NSDictionary *)entryForKey:(NSString *)key session:(PPLiveProxySession *)session {
    if ([key length] == 0 || session == nil) return nil;
    [_lock lock];
    NSDictionary *entry = [[session.entries objectForKey:key] copy];
    [_lock unlock];
    return entry;
}

- (NSString *)keyForUpstreamURL:(NSString *)url session:(PPLiveProxySession *)session playlist:(BOOL)playlist {
    [_lock lock];
    NSString *existing = [session.urlToKey objectForKey:url];
    if ([existing length] > 0) {
        [_lock unlock];
        return existing;
    }
    session.nextID += 1;
    NSString *key = [NSString stringWithFormat:@"%@%ld", playlist ? @"p" : @"s", (long)session.nextID];
    NSDictionary *entry = @{@"url": url, @"ext": playlist ? @"m3u8" : @"ts"};
    [session.entries setObject:entry forKey:key];
    [session.urlToKey setObject:key forKey:url];
    [session.order addObject:key];
    while ([session.order count] > PPLiveProxyMaxMapEntries) {
        NSString *oldKey = [session.order objectAtIndex:0];
        [session.order removeObjectAtIndex:0];
        NSDictionary *oldEntry = [session.entries objectForKey:oldKey];
        NSString *oldURL = [oldEntry objectForKey:@"url"];
        if ([oldURL length] > 0 && [[session.urlToKey objectForKey:oldURL] isEqualToString:oldKey]) {
            [session.urlToKey removeObjectForKey:oldURL];
        }
        [session.entries removeObjectForKey:oldKey];
    }
    NSUInteger count = [session.entries count];
    if (count > _maxMapEntryCount) _maxMapEntryCount = count;
    [_lock unlock];
    return key;
}

- (NSString *)rewritePlaylist:(NSString *)body baseURL:(NSString *)baseURL session:(PPLiveProxySession *)session {
    if (![body isKindOfClass:[NSString class]] || session == nil) return @"";
    NSURL *base = [NSURL URLWithString:baseURL ?: @""];
    NSMutableString *out = [NSMutableString stringWithCapacity:[body length] + 256];
    NSUInteger length = [body length];
    NSUInteger pos = 0;
    while (pos < length) {
        NSUInteger lineStart = 0, lineEnd = 0, contentsEnd = 0;
        [body getLineStart:&lineStart end:&lineEnd contentsEnd:&contentsEnd forRange:NSMakeRange(pos, 0)];
        if (lineEnd <= pos) break;
        NSString *line = [body substringWithRange:NSMakeRange(lineStart, contentsEnd - lineStart)];
        NSString *newline = [body substringWithRange:NSMakeRange(contentsEnd, lineEnd - contentsEnd)];
        NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([trimmed length] == 0 || [trimmed hasPrefix:@"#"]) {
            [out appendString:line];
            [out appendString:newline];
        } else {
            NSURL *resolved = [NSURL URLWithString:trimmed relativeToURL:base];
            NSString *absolute = [resolved absoluteString];
            if ([absolute length] == 0) {
                [out appendString:line];
                [out appendString:newline];
            } else {
                NSString *ext = [[[NSURL URLWithString:absolute] pathExtension] lowercaseString];
                BOOL playlist = [ext isEqualToString:@"m3u8"];
                NSString *key = [self keyForUpstreamURL:absolute session:session playlist:playlist];
                [out appendFormat:@"http://127.0.0.1:%u/live/%@/%@.%@", (unsigned int)_port, session.token, key, playlist ? @"m3u8" : @"ts"];
                [out appendString:newline];
            }
        }
        pos = lineEnd;
    }
    return out;
}

- (void)notePlaylistResponseBytes:(NSUInteger)bytes {
    [_lock lock];
    _playlistRequestCount += 1;
    _totalRequestCount += 1;
    _bytesForwarded += bytes;
    if (_firstPlaylistAt <= 0.0) _firstPlaylistAt = CFAbsoluteTimeGetCurrent();
    [_lock unlock];
}
- (void)noteSegmentStartWithLength:(long long)contentLength {
    (void)contentLength;
    [_lock lock];
    _segmentRequestCount += 1;
    _totalRequestCount += 1;
    if (_firstSegmentAt <= 0.0) _firstSegmentAt = CFAbsoluteTimeGetCurrent();
    [_lock unlock];
}
- (void)noteBytesForwarded:(NSUInteger)bytes { [_lock lock]; _bytesForwarded += bytes; [_lock unlock]; }
- (void)noteUpstreamFailure:(NSString *)reason {
    [_lock lock];
    _upstreamFailureCount += 1;
    if ([reason length] > 0) _lastError = [reason copy];
    [_lock unlock];
}
- (void)setLastError:(NSString *)message {
    if ([message length] == 0) return;
    [_lock lock];
    _lastError = [message copy];
    [_lock unlock];
}
- (void)connectionFinished:(PPLiveProxyConnection *)connection {
    [_lock lock];
    [_connections removeObject:connection];
    [_lock unlock];
}

#ifdef ENABLE_AUTOTEST
+ (long)ppConnectionsCreated { return __sync_add_and_fetch(&gPPLiveProxyConnCreated, 0); }
+ (long)ppConnectionsDealloced { return __sync_add_and_fetch(&gPPLiveProxyConnDealloced, 0); }
+ (long)ppLiveConnections { return [self ppConnectionsCreated] - [self ppConnectionsDealloced]; }
#endif
@end

@implementation PPLiveProxyConnection

- (instancetype)initWithFD:(int)fd connectionID:(NSUInteger)connectionID proxy:(PPLiveProxyServer *)proxy {
    self = [super init];
    if (self) {
#ifdef ENABLE_AUTOTEST
        __sync_add_and_fetch(&gPPLiveProxyConnCreated, 1);
#endif
        _fd = fd;
        _fdClosed = NO;
        _cancelled = NO;
        _upstreamCancelled = NO;
        _connectionID = connectionID;
        _proxy = proxy;
    }
    return self;
}

- (NSString *)token { return _token; }

- (void)dealloc {
#ifdef ENABLE_AUTOTEST
    __sync_add_and_fetch(&gPPLiveProxyConnDealloced, 1);
#endif
    @synchronized (self) {
        if (_fd >= 0 && !_fdClosed) {
            shutdown(_fd, SHUT_RDWR);
            close(_fd);
            _fd = -1;
            _fdClosed = YES;
        }
    }
}

- (void)start {
    // v1.4.1 (review P1-06): bounded stack for every connection thread.
    NSThread *worker = [[NSThread alloc] initWithTarget:self selector:@selector(run) object:nil];
    [worker setStackSize:256 * 1024];
    [worker start];
}

- (void)shutdown {
    LNKMediaStream *stream = nil;
    int fdToShutdown = -1;
    @synchronized (self) {
        _cancelled = YES;
        _upstreamCancelled = YES;
        stream = _stream;
        if (_fd >= 0 && !_fdClosed) fdToShutdown = _fd;
    }
    if (stream != nil) [stream cancel];
    if (fdToShutdown >= 0) shutdown(fdToShutdown, SHUT_RDWR);
}

- (void)cancelUpstream {
    LNKMediaStream *stream = nil;
    @synchronized (self) {
        _upstreamCancelled = YES;
        stream = _stream;
    }
    if (stream != nil) [stream cancel];
}

- (void)finish {
    int fdToClose = -1;
    @synchronized (self) {
        if (_fd >= 0 && !_fdClosed) {
            fdToClose = _fd;
            _fd = -1;
            _fdClosed = YES;
        }
    }
    // Normal completion: close only; shutdown(SHUT_RDWR) immediately after a
    // small write may reset the connection before the client reads it.
    if (fdToClose >= 0) close(fdToClose);
    [_proxy connectionFinished:self];
}

- (NSString *)readRequest {
    char buffer[PPLiveProxyMaxRequestBytes];
    size_t used = 0;
    BOOL sawTerminator = NO;
    while (used < PPLiveProxyMaxRequestBytes - 1) {
        ssize_t result = recv(_fd, buffer + used, PPLiveProxyMaxRequestBytes - 1 - used, 0);
        if (result > 0) {
            used += (size_t)result;
            buffer[used] = '\0';
            if (strstr(buffer, "\r\n\r\n") != NULL) { sawTerminator = YES; break; }
            continue;
        }
        if (result == 0) break;
        if (errno == EINTR) continue;
        return nil;
    }
    if (!sawTerminator || used == 0) return nil;
    buffer[used] = '\0';
    NSString *request = [NSString stringWithUTF8String:buffer];
    if (request == nil) request = [[NSString alloc] initWithBytes:buffer length:used encoding:NSISOLatin1StringEncoding];
    return request;
}

- (BOOL)sendSimpleError:(int)status {
    NSMutableString *header = [NSMutableString string];
    [header appendFormat:@"HTTP/1.1 %d %@\r\n", status, PPLiveProxyReason(status)];
    [header appendString:@"Content-Type: text/plain\r\nContent-Length: 0\r\nCache-Control: no-store\r\nConnection: close\r\n\r\n"];
    return PPLiveProxySendAll(_fd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
}

- (BOOL)sendPlaylistResponse:(NSData *)body {
    NSMutableString *header = [NSMutableString string];
    [header appendString:@"HTTP/1.1 200 OK\r\n"];
    [header appendString:@"Content-Type: application/vnd.apple.mpegurl\r\n"];
    [header appendFormat:@"Content-Length: %lu\r\n", (unsigned long)[body length]];
    [header appendString:@"Cache-Control: no-cache, no-store, must-revalidate\r\n"];
    [header appendString:@"Pragma: no-cache\r\n"];
    [header appendString:@"Connection: close\r\n\r\n"];
    if (!PPLiveProxySendAll(_fd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding])) return NO;
    if ([body length] > 0 && !PPLiveProxySendAll(_fd, [body bytes], [body length])) return NO;
    return YES;
}

- (void)servePlaylistFile:(NSString *)file {
    BOOL isIndex = [file isEqualToString:@"index.m3u8"];
    NSString *key = nil;
    NSString *upstream = nil;
    if (isIndex) {
        upstream = _session.indexURL;
    } else {
        key = [file stringByDeletingPathExtension];
        NSDictionary *entry = [_proxy entryForKey:key session:_session];
        upstream = [entry objectForKey:@"url"];
    }
    if ([upstream length] == 0) {
        PPLiveProxyATLog(@"LIVE_PROXY_ERROR token=%@ file=%@ reason=unknown_entry", _session.token, file);
        [self sendSimpleError:404];
        return;
    }
    LNKResponse *response = nil;
    NSError *fetchError = nil;
    NSData *data = nil;
    NSString *cachedFinalURL = nil;
    // v1.4.0: take the seeded playlist ATOMICALLY and exactly once; a second
    // serve of the same window is what makes AVPlayer re-emit audio frames.
    if (isIndex) {
        data = [_proxy takeSeededPlaylistForToken:_session.token finalURL:&cachedFinalURL];
        if (data != nil) {
            PPLiveProxyATLog(@"LIVE_PROXY_PLAYLIST_CACHE_HIT token=%@ file=%@ bytes=%lu", _session.token, file, (unsigned long)[data length]);
        }
    }
    CFAbsoluteTime fetchStart = CFAbsoluteTimeGetCurrent();
    if (data == nil) {
        data = [[PPLiveAPI sharedAPI] fetchDataForURL:upstream headers:_session.headers timeout:PPLiveProxyPlaylistTimeout response:&response error:&fetchError];
    }
    double fetchMs = (CFAbsoluteTimeGetCurrent() - fetchStart) * 1000.0;
    (void)fetchMs;
    NSInteger status = (data != nil && cachedFinalURL != nil && response == nil) ? 200 : (response != nil ? response.statusCode : -1);
    PPLiveProxyATLog(@"LIVE_PROXY_PLAYLIST_FETCH token=%@ file=%@ status=%ld bytes=%lu ms=%.0f", _session.token, file, (long)status, (unsigned long)[data length], fetchMs);
    if (fetchError != nil || status != 200 || [data length] == 0) {
        NSString *reason = [NSString stringWithFormat:@"playlist upstream status=%ld err=%@", (long)status, fetchError != nil ? [fetchError localizedDescription] : @"none"];
        [_proxy noteUpstreamFailure:reason];
        PPLiveProxyATLog(@"LIVE_PROXY_ERROR token=%@ file=%@ %@", _session.token, file, reason);
        [self sendSimpleError:502];
        return;
    }
    NSString *body = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (body == nil) body = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding] ?: @"";
    // Audio-continuity guard: MEDIA-SEQUENCE must never move backwards, otherwise
    // AVPlayer re-fetches an already played window (audible echo/延音).
    NSRange seqRange = [body rangeOfString:@"#EXT-X-MEDIA-SEQUENCE:"];
    if (seqRange.location != NSNotFound) {
        NSString *tail = [body substringFromIndex:NSMaxRange(seqRange)];
        NSRange lineEnd = [tail rangeOfCharacterFromSet:[NSCharacterSet newlineCharacterSet]];
        if (lineEnd.location != NSNotFound) tail = [tail substringToIndex:lineEnd.location];
        NSInteger seq = (NSInteger)[tail longLongValue];
        [_proxy noteMediaSequence:seq token:_session.token];
    }
    NSString *finalURL = response.finalURL != nil ? response.finalURL : (cachedFinalURL != nil ? cachedFinalURL : upstream);
    NSString *rewritten = [_proxy rewritePlaylist:body baseURL:finalURL session:_session];
    NSData *outData = [rewritten dataUsingEncoding:NSUTF8StringEncoding];
    PPLiveProxyATLog(@"LIVE_PROXY_PLAYLIST_BODY token=%@ file=%@ body=%@", _session.token, file, [rewritten stringByReplacingOccurrencesOfString:@"\n" withString:@" | "]);
    if (![self sendPlaylistResponse:outData]) {
        PPLiveProxyATLog(@"LIVE_PROXY_ERROR token=%@ file=%@ reason=playlist_send_failed", _session.token, file);
        return;
    }
    [_proxy notePlaylistResponseBytes:[outData length]];
    PPLiveProxyATLog(@"LIVE_PROXY_PLAYLIST token=%@ file=%@ upstream_status=%ld bytes=%lu entries=%lu", _session.token, file, (long)status, (unsigned long)[outData length], (unsigned long)[_proxy currentMapEntryCount]);
}

- (void)serveSegmentFile:(NSString *)file {
    NSString *key = [file stringByDeletingPathExtension];
    NSDictionary *entry = [_proxy entryForKey:key session:_session];
    NSString *upstream = [entry objectForKey:@"url"];
    if ([upstream length] == 0) {
        PPLiveProxyATLog(@"LIVE_PROXY_ERROR token=%@ file=%@ reason=unknown_segment", _session.token, file);
        [self sendSimpleError:404];
        return;
    }
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __weak PPLiveProxyConnection *weakSelf = self;
    LNKMediaStream *stream = [[PPLiveAPI sharedAPI] mediaStreamForURL:upstream
                                                            headers:_session.headers
                                                            timeout:PPLiveProxySegmentTimeout
                                                     connectTimeout:PPLiveProxySegmentConnectTimeout
                                                        bufferBytes:256 * 1024
                                                         onResponse:^(LNKMediaResponse *response) {
        PPLiveProxyConnection *ss = weakSelf;
        if (ss == nil) return;
        if (response == nil || (response.statusCode != 200 && response.statusCode != 206)) {
            [ss->_proxy noteUpstreamFailure:[NSString stringWithFormat:@"segment upstream status=%ld", (long)(response != nil ? response.statusCode : -1)]];
            [ss cancelUpstream];
            return;
        }
        BOOL ok = NO;
        @synchronized (ss) {
            if (ss->_cancelled || ss->_upstreamCancelled) return;
            NSMutableString *header = [NSMutableString string];
            [header appendString:@"HTTP/1.1 200 OK\r\n"];
            [header appendString:@"Content-Type: video/MP2T\r\n"];
            if (response.contentLength >= 0) [header appendFormat:@"Content-Length: %lld\r\n", response.contentLength];
            [header appendString:@"Cache-Control: no-cache\r\nConnection: close\r\n\r\n"];
            ok = PPLiveProxySendAll(ss->_fd, [header UTF8String], [header lengthOfBytesUsingEncoding:NSUTF8StringEncoding]);
            if (ok) {
                ss->_segmentHeadersSent = YES;
                ss->_segmentResponseOK = YES;
            }
        }
        if (!ok) { [ss cancelUpstream]; return; }
        [ss->_proxy noteSegmentStartWithLength:response.contentLength];
        PPLiveProxyATLog(@"LIVE_PROXY_SEGMENT_START token=%@ file=%@ upstream_status=%ld length=%lld", ss->_session.token, ss->_file, (long)response.statusCode, response.contentLength);
    } onData:^(NSData *chunk) {
        PPLiveProxyConnection *ss = weakSelf;
        if (ss == nil || [chunk length] == 0) return;
        BOOL ok = NO;
        @synchronized (ss) {
            if (ss->_cancelled || ss->_upstreamCancelled || !ss->_segmentHeadersSent) return;
            ok = PPLiveProxySendAll(ss->_fd, [chunk bytes], [chunk length]);
            if (ok) ss->_segmentBytesSent += (unsigned long long)[chunk length];
        }
        if (!ok) { [ss cancelUpstream]; return; }
        [ss->_proxy noteBytesForwarded:[chunk length]];
    } onComplete:^(NSError *error) {
        PPLiveProxyConnection *ss = weakSelf;
        if (ss != nil) {
            @synchronized (ss) { ss->_segmentError = error; }
        }
        dispatch_semaphore_signal(semaphore);
    }];
    BOOL cancelNow = NO;
    @synchronized (self) {
        _stream = stream;
        cancelNow = (_cancelled || _upstreamCancelled);
    }
    if (cancelNow && stream != nil) [stream cancel];
    long long waited = 0;
    while (YES) {
        if (dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, 200 * NSEC_PER_MSEC)) == 0) break;
        waited += 200;
        BOOL isCancelled = NO;
        @synchronized (self) { isCancelled = _cancelled || _upstreamCancelled; }
        if (isCancelled) { [stream cancel]; break; }
        if (waited > 25000) { [stream cancel]; break; }
    }
    BOOL hadHeaders = NO;
    BOOL hadError = NO;
    NSError *streamError = nil;
    unsigned long long bytesSent = 0;
    @synchronized (self) {
        hadHeaders = _segmentHeadersSent;
        hadError = (_segmentError != nil);
        streamError = _segmentError;
        bytesSent = _segmentBytesSent;
        _stream = nil;
    }
    if (!hadHeaders && !_cancelled) {
        [_proxy noteUpstreamFailure:[NSString stringWithFormat:@"segment stream failed err=%@", streamError != nil ? [streamError localizedDescription] : @"cancelled"]];
        [self sendSimpleError:502];
    }
    PPLiveProxyATLog(@"LIVE_PROXY_SEGMENT_END token=%@ file=%@ bytes=%llu headers=%d error=%d", _session.token, file, bytesSent, hadHeaders ? 1 : 0, hadError ? 1 : 0);
}

- (void)run {
    @autoreleasepool {
        NSString *request = [self readRequest];
        if (request == nil) { [self finish]; return; }
        NSRange firstLineEnd = [request rangeOfString:@"\r\n"];
        NSString *firstLine = firstLineEnd.location == NSNotFound ? request : [request substringToIndex:firstLineEnd.location];
        NSArray *parts = [firstLine componentsSeparatedByString:@" "];
        if ([parts count] < 2) { [self sendSimpleError:400]; [self finish]; return; }
        _method = [[parts objectAtIndex:0] uppercaseString];
        NSString *rawPath = [parts objectAtIndex:1];
        NSRange query = [rawPath rangeOfString:@"?"];
        NSString *path = query.location == NSNotFound ? rawPath : [rawPath substringToIndex:query.location];
        NSArray *components = [path componentsSeparatedByString:@"/"];
        if ([components count] < 4 || ![[components objectAtIndex:1] isEqualToString:@"live"]) {
            [self sendSimpleError:404];
            [self finish];
            return;
        }
        _token = [[components objectAtIndex:2] copy];
        _file = [[components objectAtIndex:3] copy];
        _session = [_proxy sessionForToken:_token];
        PPLiveProxyATLog(@"LIVE_PROXY_REQ method=%@ file=%@ token=%@ session=%d", _method, _file, _token, _session != nil ? 1 : 0);
        if (_session == nil) {
            [self sendSimpleError:404];
            [self finish];
            return;
        }
        if (![_method isEqualToString:@"GET"]) {
            [self sendSimpleError:405];
            [self finish];
            return;
        }
        if ([_file isEqualToString:@"index.m3u8"] || [_file hasSuffix:@".m3u8"]) {
            [self servePlaylistFile:_file];
        } else if ([_file hasSuffix:@".ts"]) {
            [self serveSegmentFile:_file];
        } else {
            [self sendSimpleError:404];
        }
        [self finish];
    }
}

@end
