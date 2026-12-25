#import "RRStreamRelay.h"
#import "RRLogger.h"
#import "RRM3UParser.h"

#ifdef RR_ENABLE_LNK
#import "LegacyNetworkKit.h"
#endif

#include <sys/socket.h>
#include <sys/types.h>
#include <netinet/in.h>
#include <netinet/tcp.h>
#include <arpa/inet.h>
#include <netdb.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <string.h>
#include <stdlib.h>
#include <math.h>

static const NSTimeInterval kRRRelayTokenTTL = 3600.0;
static const NSInteger kRRRelayMaxRedirects = 8;
#ifdef RR_ENABLE_LNK
static const NSInteger kRRRelayMaxHLSMapEntries = 64;
#endif
static const NSUInteger kRRRelayWorkerStackBytes = 256 * 1024;
static NSString *const kRRUserAgent = @"RetroRadio-iOS6/1.0";

@interface RRRelaySession : NSObject
@property (nonatomic, copy)   NSString *token;
@property (nonatomic, copy)   NSString *upstreamURL;
@property (nonatomic, assign) BOOL isHLS;
@property (nonatomic, assign) NSTimeInterval expiresAt;
@property (nonatomic, assign) volatile int32_t cancelled;
@property (nonatomic, copy)   RRRelayMetadataBlock onMetadata;
@property (nonatomic, copy)   RRRelayStatusBlock onStatus;
@property (nonatomic, copy)   RRRelayProgressBlock onProgress;
@property (nonatomic, assign) CFAbsoluteTime startedAt;
@property (nonatomic, assign) CFAbsoluteTime lastProgressAt;
@property (nonatomic, assign) long long forwardedBytes;
@property (nonatomic, copy)   NSString *referer;
// HLS sliding window mapping: short key -> upstream absolute URL
@property (nonatomic, strong) NSMutableDictionary *hlsMap;
@property (nonatomic, strong) NSMutableArray *hlsOrder;
@property (nonatomic, assign) NSUInteger hlsNextID;
@end

@implementation RRRelaySession
- (instancetype)init {
    self = [super init];
    if (self) {
        _hlsMap = [NSMutableDictionary dictionary];
        _hlsOrder = [NSMutableArray array];
    }
    return self;
}
@end

#pragma mark - Helpers

static BOOL rr_send_all(int fd, const void *buf, size_t len) {
    const uint8_t *p = (const uint8_t *)buf;
    size_t sent = 0;
    while (sent < len) {
        ssize_t n = send(fd, p + sent, len - sent, 0);
        if (n > 0) {
            sent += (size_t)n;
        } else if (n < 0 && errno == EINTR) {
            continue;
        } else {
            return NO;
        }
    }
    return YES;
}

static void rr_tune_socket(int fd, int timeoutSec) {
    int one = 1;
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    if (timeoutSec > 0) {
        struct timeval tv;
        tv.tv_sec = timeoutSec;
        tv.tv_usec = 0;
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
    }
}

static int rr_connect_tcp(NSString *host, uint16_t port, int timeoutSec) {
    struct addrinfo hints, *res = NULL, *rp = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;
    char portBuf[16];
    snprintf(portBuf, sizeof(portBuf), "%u", (unsigned)port);
    if (getaddrinfo([host UTF8String], portBuf, &hints, &res) != 0) {
        return -1;
    }
    int fd = -1;
    for (rp = res; rp != NULL; rp = rp->ai_next) {
        fd = socket(rp->ai_family, rp->ai_socktype, rp->ai_protocol);
        if (fd < 0) continue;
        rr_tune_socket(fd, timeoutSec);
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        int cr = connect(fd, rp->ai_addr, rp->ai_addrlen);
        if (cr < 0 && errno == EINPROGRESS) {
            fd_set wfds;
            FD_ZERO(&wfds);
            FD_SET(fd, &wfds);
            struct timeval tv;
            tv.tv_sec = timeoutSec;
            tv.tv_usec = 0;
            int sr = select(fd + 1, NULL, &wfds, NULL, &tv);
            if (sr <= 0) {
                close(fd);
                fd = -1;
                continue;
            }
            int soerr = 0;
            socklen_t len = sizeof(soerr);
            if (getsockopt(fd, SOL_SOCKET, SO_ERROR, &soerr, &len) < 0 || soerr != 0) {
                close(fd);
                fd = -1;
                continue;
            }
        } else if (cr < 0) {
            close(fd);
            fd = -1;
            continue;
        }
        fcntl(fd, F_SETFL, flags);
        rr_tune_socket(fd, timeoutSec);
        break;
    }
    freeaddrinfo(res);
    return fd;
}

static NSString *rr_parse_icy_stream_title(const uint8_t *bytes, size_t len) {
    if (!bytes || len == 0) return nil;
    // Trim trailing null padding bytes.
    while (len > 0 && bytes[len - 1] == 0) len--;
    if (len == 0) return nil;
    NSString *str = [[NSString alloc] initWithBytes:bytes length:len encoding:NSUTF8StringEncoding];
    if (!str) {
        str = [[NSString alloc] initWithBytes:bytes length:len encoding:NSISOLatin1StringEncoding];
    }
    if (!str) return nil;
    NSRange start = [str rangeOfString:@"StreamTitle='"];
    if (start.location == NSNotFound) return nil;
    NSUInteger vStart = start.location + start.length;
    NSRange end = [str rangeOfString:@"';" options:0 range:NSMakeRange(vStart, [str length] - vStart)];
    if (end.location == NSNotFound) {
        end = [str rangeOfString:@"'" options:0 range:NSMakeRange(vStart, [str length] - vStart)];
    }
    if (end.location == NSNotFound || end.location <= vStart) return nil;
    NSString *title = [[str substringWithRange:NSMakeRange(vStart, end.location - vStart)]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    return ([title length] > 0) ? title : nil;
}

#pragma mark - ICY Demuxer

typedef struct {
    size_t metaint;
    size_t untilMeta;
    BOOL inMetaLen;
    BOOL inMetaBody;
    size_t metaLen;
    size_t metaPos;
    uint8_t metaBuf[4096];
} rr_icy_state;

static void rr_icy_init(rr_icy_state *st, size_t metaint) {
    memset(st, 0, sizeof(*st));
    st->metaint = metaint;
    st->untilMeta = metaint;
}

static BOOL rr_icy_feed(rr_icy_state *st,
                        const uint8_t *inBuf,
                        size_t inLen,
                        int clientFD,
                        long long *forwardedBytes,
                        void (^onMeta)(NSString *title),
                        void (^onAudio)(const uint8_t *bytes, size_t len)) {
    if (st->metaint == 0) {
        if (!rr_send_all(clientFD, inBuf, inLen)) return NO;
        if (forwardedBytes) *forwardedBytes += (long long)inLen;
        if (onAudio) onAudio(inBuf, inLen);
        return YES;
    }

    size_t pos = 0;
    while (pos < inLen) {
        if (!st->inMetaLen && !st->inMetaBody) {
            size_t avail = inLen - pos;
            size_t take = (avail < st->untilMeta) ? avail : st->untilMeta;
            if (take > 0) {
                if (!rr_send_all(clientFD, inBuf + pos, take)) return NO;
                if (forwardedBytes) *forwardedBytes += (long long)take;
                if (onAudio) onAudio(inBuf + pos, take);
                pos += take;
                st->untilMeta -= take;
            }
            if (st->untilMeta == 0) {
                st->inMetaLen = YES;
            }
        } else if (st->inMetaLen) {
            uint8_t lenByte = inBuf[pos++];
            st->inMetaLen = NO;
            size_t mlen = (size_t)lenByte * 16;
            if (mlen == 0) {
                st->untilMeta = st->metaint;
            } else {
                st->inMetaBody = YES;
                st->metaLen = (mlen <= sizeof(st->metaBuf)) ? mlen : sizeof(st->metaBuf);
                st->metaPos = 0;
                // If somehow > 4096, we still consume exact mlen; lenByte max is 255 -> 4080 <= 4096.
            }
        } else {
            size_t need = st->metaLen - st->metaPos;
            size_t avail = inLen - pos;
            size_t take = (avail < need) ? avail : need;
            memcpy(st->metaBuf + st->metaPos, inBuf + pos, take);
            st->metaPos += take;
            pos += take;
            if (st->metaPos >= st->metaLen) {
                NSString *title = rr_parse_icy_stream_title(st->metaBuf, st->metaLen);
                if (title && onMeta) {
                    onMeta(title);
                }
                st->inMetaBody = NO;
                st->metaLen = 0;
                st->metaPos = 0;
                st->untilMeta = st->metaint;
            }
        }
    }
    return YES;
}

#pragma mark - RRStreamRelay

@interface RRStreamRelay () {
    int _listenFD;
    uint16_t _port;
    volatile int32_t _running;
    NSLock *_lock;
    NSMutableDictionary *_sessions;
    NSMutableSet *_revokedTokens;
    volatile int32_t _activeConnections;
    volatile int64_t _totalBytesForwarded;
    volatile int32_t _icyMetaCount;
    volatile int32_t _hlsPlaylistHits;
    volatile int32_t _hlsSegmentHits;
    NSInteger _lastHTTPStatus;
    NSInteger _lastMetaint;
    NSString *_lastContentType;
    NSString *_lastStreamTitle;
    NSUInteger _tokenSeq;
    id _lnkClient;
    NSLock *_statsLock;
    CFAbsoluteTime _energyTimes[128];
    float _energyVals[128];
    int _energyIdx;
    int _energyCount;
    CFAbsoluteTime _rateTimes[32];
    long long _rateBytes[32];
    int _rateIdx;
    int _rateCount;
    volatile int32_t _rxPulseCount;
    volatile int32_t _lastRxMicros;
    NSMutableData *_mp3Pending;
    NSMutableData *_aacPending;
    double _aacAvgLen;
    uint32_t _aacPrevLen;
}
@end

@implementation RRStreamRelay

+ (instancetype)sharedRelay {
    static RRStreamRelay *sRelay = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sRelay = [[RRStreamRelay alloc] init];
    });
    return sRelay;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _listenFD = -1;
        _lock = [[NSLock alloc] init];
        _sessions = [NSMutableDictionary dictionary];
        _revokedTokens = [NSMutableSet set];
        _statsLock = [[NSLock alloc] init];
        _mp3Pending = [NSMutableData data];
        _aacPending = [NSMutableData data];
        _aacAvgLen = 0;
        _aacPrevLen = 0;
    }
    return self;
}

- (void)dealloc {
    [self stop];
}

- (uint16_t)port { return _port; }
- (BOOL)isRunning { return _running != 0; }
- (NSInteger)activeConnections { return (NSInteger)_activeConnections; }
- (long long)totalBytesForwarded { return (long long)_totalBytesForwarded; }
- (NSInteger)icyMetaCount { return (NSInteger)_icyMetaCount; }
- (NSInteger)hlsPlaylistHits { return (NSInteger)_hlsPlaylistHits; }
- (NSInteger)hlsSegmentHits { return (NSInteger)_hlsSegmentHits; }

- (NSInteger)lastHTTPStatus {
    [_lock lock];
    NSInteger v = _lastHTTPStatus;
    [_lock unlock];
    return v;
}
- (NSInteger)lastMetaint {
    [_lock lock];
    NSInteger v = _lastMetaint;
    [_lock unlock];
    return v;
}
- (NSString *)lastContentType {
    [_lock lock];
    NSString *v = _lastContentType;
    [_lock unlock];
    return v;
}
- (NSString *)lastStreamTitle {
    [_lock lock];
    NSString *v = _lastStreamTitle;
    [_lock unlock];
    return v;
}

- (void)configureTLSClient:(id)lnkClient {
    [_lock lock];
    _lnkClient = lnkClient;
    [_lock unlock];
}

- (void)addBytesForwarded:(long long)delta {
    if (delta <= 0) return;
    __sync_add_and_fetch(&_totalBytesForwarded, delta);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    long long total = (long long)_totalBytesForwarded;
    [_statsLock lock];
    _rxPulseCount = _rxPulseCount + 1;
    _lastRxMicros = (int32_t)(now * 1000000.0);
    _rateTimes[_rateIdx] = now;
    _rateBytes[_rateIdx] = total;
    _rateIdx = (_rateIdx + 1) % 32;
    if (_rateCount < 32) _rateCount++;
    [_statsLock unlock];
}

- (NSInteger)rxPulseCount { return (NSInteger)_rxPulseCount; }

// 1-second sliding-window byte delta -> KB/s
- (double)recentKBps {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    long long curTotal = (long long)_totalBytesForwarded;
    [_statsLock lock];
    if (_rateCount < 2) { [_statsLock unlock]; return 0.0; }
    long long oldBytes = curTotal;
    CFAbsoluteTime oldTime = now;
    double bestErr = 1e9;
    for (int k = 0; k < _rateCount; k++) {
        CFAbsoluteTime tt = _rateTimes[k];
        double age = now - tt;
        if (age < 0.2 || age > 5.0) continue;
        double err = fabs(age - 1.0);
        if (err < bestErr) { bestErr = err; oldBytes = _rateBytes[k]; oldTime = tt; }
    }
    [_statsLock unlock];
    double dt = now - oldTime;
    if (dt < 0.15) return 0.0;
    long long diff = curTotal - oldBytes;
    if (diff <= 0) return 0.0;
    return ((double)diff / dt) / 1024.0;
}

#pragma mark - Audio Energy Analyzer (MP3 global_gain / AAC-ADTS activity)

- (void)appendEnergyLocked:(float)val timestamp:(CFAbsoluteTime)now {
    if (val < 0.0f) val = 0.0f;
    if (val > 1.0f) val = 1.0f;
    _energyTimes[_energyIdx] = now;
    _energyVals[_energyIdx] = val;
    _energyIdx = (_energyIdx + 1) % 128;
    if (_energyCount < 128) _energyCount++;
}

- (CGFloat)latestAudioEnergy {
    [_statsLock lock];
    float v = (_energyCount > 0) ? _energyVals[(_energyIdx - 1 + 128) % 128] : 0.0f;
    [_statsLock unlock];
    return (CGFloat)v;
}

// Sample the timestamped ring buffer at (now - delay) to stay in sync with the speaker.
- (CGFloat)audioEnergyDelayedBy:(NSTimeInterval)delaySeconds {
    if (delaySeconds < 0) delaySeconds = 0;
    CFAbsoluteTime target = CFAbsoluteTimeGetCurrent() - delaySeconds;
    [_statsLock lock];
    float best = 0.0f;
    double bestDiff = 1e9;
    int cnt = _energyCount;
    for (int k = 0; k < cnt; k++) {
        int idx = (_energyIdx - 1 - k + 128 * 4) % 128;
        double diff = fabs(_energyTimes[idx] - target);
        if (diff < bestDiff) { bestDiff = diff; best = _energyVals[idx]; }
    }
    float latest = (_energyCount > 0) ? _energyVals[(_energyIdx - 1 + 128) % 128] : 0.0f;
    [_statsLock unlock];
    // If the requested delay falls outside the ring window, fall back to the freshest sample
    // so the visualizer never goes dead on short buffers.
    if (bestDiff > 1.2) return (CGFloat)latest;
    return (CGFloat)best;
}

- (void)feedAudioBytes:(const uint8_t *)bytes length:(size_t)len isMP3:(BOOL)isMP3 {
    if (!bytes || len == 0) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    [_statsLock lock];
    if (isMP3) {
        [_mp3Pending appendBytes:bytes length:len];
        const uint8_t *b = (const uint8_t *)_mp3Pending.bytes;
        NSUInteger n = [_mp3Pending length];
        NSUInteger pos = 0;
        static const int kBitrates[16] = {0,32,40,48,56,64,80,96,112,128,160,192,224,256,320,0};
        static const int kSampleRates[3] = {44100,48000,32000};
        while (n - pos >= 4) {
            if (!(b[pos] == 0xFF && (b[pos+1] & 0xE0) == 0xE0)) { pos++; continue; }
            int ver = (b[pos+1] >> 3) & 3;
            int layer = (b[pos+1] >> 1) & 3;
            int brIdx = (b[pos+2] >> 4) & 0xF;
            int srIdx = (b[pos+2] >> 2) & 3;
            int pad = (b[pos+2] >> 1) & 1;
            if (ver != 3 || layer != 1 || brIdx <= 0 || brIdx >= 15 || srIdx >= 3) { pos++; continue; }
            int frameLen = 144 * kBitrates[brIdx] * 1000 / kSampleRates[srIdx] + pad;
            if (frameLen < 24 || frameLen > 2000) { pos++; continue; }
            if (n - pos < (NSUInteger)frameLen) break;
            BOOL mono = (((b[pos+3] >> 6) & 3) == 3);
            NSUInteger sideLen = mono ? 17 : 32;
            if (frameLen >= (int)(4 + sideLen + 2)) {
                int bitOff = mono ? 39 : 41;
                NSUInteger byi = pos + 4 + (NSUInteger)(bitOff / 8);
                int sh = bitOff % 8;
                uint8_t g = (uint8_t)(((b[byi] << sh) | (b[byi + 1] >> (8 - sh))) & 0xFF);
                float gainNorm = (g - 150.0f) / 55.0f;
                if (gainNorm < 0) gainNorm = 0;
                if (gainNorm > 1) gainNorm = 1;
                NSUInteger bodyStart = pos + 4 + sideLen;
                NSUInteger bodyEnd = pos + (NSUInteger)frameLen;
                if (bodyEnd > bodyStart + 256) bodyEnd = bodyStart + 256;
                float sum = 0; int cnt = 0;
                for (NSUInteger k = bodyStart + 1; k < bodyEnd; k++) {
                    int dff = (int)b[k] - (int)b[k-1];
                    sum += (float)(dff < 0 ? -dff : dff);
                    cnt++;
                }
                float byteEnergy = (cnt > 0) ? (sum / (float)cnt / 96.0f) : 0.0f;
                if (byteEnergy > 1) byteEnergy = 1;
                float energy = gainNorm * 0.80f + byteEnergy * 0.20f;
                [self appendEnergyLocked:energy timestamp:now];
            }
            pos += (NSUInteger)frameLen;
        }
        if (pos > 0) [_mp3Pending replaceBytesInRange:NSMakeRange(0, pos) withBytes:NULL length:0];
        if ([_mp3Pending length] > 8192) [_mp3Pending setLength:0];
    } else {
        [_aacPending appendBytes:bytes length:len];
        const uint8_t *b = (const uint8_t *)_aacPending.bytes;
        NSUInteger n = [_aacPending length];
        NSUInteger pos = 0;
        BOOL foundAny = NO;
        while (n - pos >= 7) {
            if (!(b[pos] == 0xFF && (b[pos+1] & 0xF6) == 0xF0)) { pos++; continue; }
            uint32_t frameLen = ((uint32_t)(b[pos+3] & 0x03) << 11) | ((uint32_t)b[pos+4] << 3) | ((uint32_t)b[pos+5] >> 5);
            NSUInteger hdrLen = (b[pos+1] & 0x01) ? 7 : 9;
            if (frameLen < hdrLen + 8 || frameLen > 8191) { pos++; continue; }
            if (n - pos < frameLen) break;
            foundAny = YES;
            uint32_t bodyLen = frameLen - (uint32_t)hdrLen;
            if (_aacAvgLen <= 1.0) _aacAvgLen = (double)bodyLen;
            float rel = (float)((double)bodyLen / _aacAvgLen);
            float change = fabsf(rel - 1.0f) * 1.6f;
            if (change > 1) change = 1;
            float sizeScore = (float)((double)bodyLen / (_aacAvgLen * 1.35 + 1.0));
            if (sizeScore > 1) sizeScore = 1;
            float sum = 0; int cnt = 0;
            NSUInteger bs = pos + hdrLen;
            NSUInteger be = pos + (NSUInteger)frameLen;
            NSUInteger stride = (be > bs && (be - bs) > 256) ? ((be - bs) / 256) : 1;
            if (stride == 0) stride = 1;
            for (NSUInteger k = bs + stride; k < be; k += stride) {
                int dff = (int)b[k] - (int)b[k - stride];
                sum += (float)(dff < 0 ? -dff : dff);
                cnt++;
            }
            float byteVar = (cnt > 0) ? (sum / (float)cnt / 80.0f) : 0.0f;
            if (byteVar > 1) byteVar = 1;
            float activity = 0.30f * sizeScore + 0.45f * change + 0.25f * byteVar;
            if (activity < 0.06f) activity = 0.06f;
            [self appendEnergyLocked:activity timestamp:now];
            _aacAvgLen = _aacAvgLen * 0.9 + (double)bodyLen * 0.1;
            _aacPrevLen = bodyLen;
            pos += frameLen;
        }
        if (pos > 0) [_aacPending replaceBytesInRange:NSMakeRange(0, pos) withBytes:NULL length:0];
        if (!foundAny && [_aacPending length] >= 256) {
            NSUInteger m = [_aacPending length];
            float sum = 0; int cnt = 0; NSUInteger stride = 4;
            for (NSUInteger k = stride; k < m; k++) {
                int dff = (int)b[k] - (int)b[k - stride];
                sum += (float)(dff < 0 ? -dff : dff);
                cnt++;
                if (cnt >= 512) break;
            }
            float v = (cnt > 0) ? (sum / (float)cnt / 72.0f) : 0.0f;
            if (v > 1) v = 1;
            v = 0.15f + 0.75f * v;
            [self appendEnergyLocked:v timestamp:now];
            [_aacPending setLength:0];
        } else if ([_aacPending length] > 16384) {
            [_aacPending setLength:0];
        }
    }
    [_statsLock unlock];
}

- (void)reportSessionProgress:(RRRelaySession *)session stage:(NSInteger)stage bytes:(long long)bytes {
    if (!session || !session.onProgress) return;
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    [_lock lock];
    if (stage == 1) {
        session.lastProgressAt = 0;
    } else {
        if (now - session.lastProgressAt < 0.3) { [_lock unlock]; return; }
        session.lastProgressAt = now;
    }
    NSTimeInterval elapsed = now - session.startedAt;
    RRRelayProgressBlock blk = session.onProgress;
    BOOL cancelled = session.cancelled != 0;
    [_lock unlock];
    if (cancelled || !blk) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!session.cancelled) blk(stage, bytes, elapsed);
    });
}

- (long long)addSessionBytes:(long long)delta session:(RRRelaySession *)session {
    [_lock lock];
    session.forwardedBytes += delta;
    long long v = session.forwardedBytes;
    [_lock unlock];
    return v;
}

- (void)resetStats {
    [_lock lock];
    _totalBytesForwarded = 0;
    _icyMetaCount = 0;
    _hlsPlaylistHits = 0;
    _hlsSegmentHits = 0;
    _lastHTTPStatus = 0;
    _lastMetaint = 0;
    _lastContentType = nil;
    _lastStreamTitle = nil;
    [_lock unlock];
    [_statsLock lock];
    _rxPulseCount = 0;
    _rateCount = 0;
    _rateIdx = 0;
    _energyCount = 0;
    _energyIdx = 0;
    [_mp3Pending setLength:0];
    [_aacPending setLength:0];
    _aacAvgLen = 0;
    [_statsLock unlock];
}

- (BOOL)startIfNeeded {
    [_lock lock];
    if (_running && _listenFD >= 0) {
        [_lock unlock];
        return YES;
    }
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    if (fd < 0) {
        [_lock unlock];
        return NO;
    }
    int one = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
    setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));
    setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));

    struct sockaddr_in addr;
    memset(&addr, 0, sizeof(addr));
    addr.sin_family = AF_INET;
    addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
    addr.sin_port = 0;

    if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) < 0) {
        close(fd);
        [_lock unlock];
        return NO;
    }
    socklen_t alen = sizeof(addr);
    if (getsockname(fd, (struct sockaddr *)&addr, &alen) < 0) {
        close(fd);
        [_lock unlock];
        return NO;
    }
    if (listen(fd, 16) < 0) {
        close(fd);
        [_lock unlock];
        return NO;
    }
    _listenFD = fd;
    _port = ntohs(addr.sin_port);
    _running = 1;
    [_lock unlock];

    NSThread *acceptThread = [[NSThread alloc] initWithTarget:self selector:@selector(acceptLoop) object:nil];
    [acceptThread setStackSize:kRRRelayWorkerStackBytes];
    [acceptThread start];
    [[RRLogger sharedLogger] logFormat:@"RRStreamRelay started on 127.0.0.1:%u", (unsigned)_port];
    return YES;
}

- (void)stop {
    [_lock lock];
    _running = 0;
    int fd = _listenFD;
    _listenFD = -1;
    _port = 0;
    for (RRRelaySession *s in [_sessions allValues]) {
        s.cancelled = 1;
    }
    [_sessions removeAllObjects];
    [_lock unlock];
    if (fd >= 0) close(fd);
}

- (NSURL *)registerStreamURL:(NSString *)upstreamURL
                       isHLS:(BOOL)isHLS
                  onMetadata:(RRRelayMetadataBlock)onMetadata
                    onStatus:(RRRelayStatusBlock)onStatus
                       token:(NSString **)outToken {
    return [self registerStreamURL:upstreamURL isHLS:isHLS onMetadata:onMetadata onStatus:onStatus onProgress:nil token:outToken];
}

- (NSURL *)registerStreamURL:(NSString *)upstreamURL
                       isHLS:(BOOL)isHLS
                  onMetadata:(RRRelayMetadataBlock)onMetadata
                    onStatus:(RRRelayStatusBlock)onStatus
                  onProgress:(RRRelayProgressBlock)onProgress
                       token:(NSString **)outToken {
    if (!upstreamURL || [upstreamURL length] == 0) return nil;
    if (![self startIfNeeded]) return nil;

    [_lock lock];
    _tokenSeq++;
    NSString *tok = [NSString stringWithFormat:@"s%lu_%u", (unsigned long)_tokenSeq, (unsigned)arc4random()];
    RRRelaySession *s = [[RRRelaySession alloc] init];
    s.token = tok;
    s.upstreamURL = upstreamURL;
    s.isHLS = isHLS || [RRM3UParser isHLSURL:upstreamURL];
    s.expiresAt = CFAbsoluteTimeGetCurrent() + kRRRelayTokenTTL;
    s.startedAt = CFAbsoluteTimeGetCurrent();
    s.lastProgressAt = 0;
    s.forwardedBytes = 0;
    s.onMetadata = onMetadata;
    s.onStatus = onStatus;
    s.onProgress = onProgress;
    _sessions[tok] = s;
    if ([_sessions count] > 32) {
        NSArray *keys = [_sessions keysSortedByValueUsingComparator:^NSComparisonResult(RRRelaySession *a, RRRelaySession *b) {
            if (a.expiresAt < b.expiresAt) return NSOrderedAscending;
            if (a.expiresAt > b.expiresAt) return NSOrderedDescending;
            return NSOrderedSame;
        }];
        for (NSUInteger i = 0; i < [keys count] && [_sessions count] > 24; i++) {
            RRRelaySession *old = _sessions[keys[i]];
            old.cancelled = 1;
            [_revokedTokens addObject:keys[i]];
            [_sessions removeObjectForKey:keys[i]];
        }
    }
    [_lock unlock];

    if (outToken) *outToken = tok;
    NSString *local = s.isHLS
        ? [NSString stringWithFormat:@"http://127.0.0.1:%u/hls/%@/index.m3u8", (unsigned)_port, tok]
        : [NSString stringWithFormat:@"http://127.0.0.1:%u/stream/%@", (unsigned)_port, tok];
    return [NSURL URLWithString:local];
}

- (void)touchSession:(RRRelaySession *)session {
    if (!session) return;
    [_lock lock];
    session.expiresAt = CFAbsoluteTimeGetCurrent() + kRRRelayTokenTTL;
    [_lock unlock];
}

- (void)setReferer:(NSString *)referer forToken:(NSString *)token {
    if (!token) return;
    [_lock lock];
    RRRelaySession *s = _sessions[token];
    if (s) s.referer = [referer copy];
    [_lock unlock];
}

- (void)invalidateToken:(NSString *)token {
    if (!token) return;
    [_lock lock];
    RRRelaySession *s = _sessions[token];
    if (s) {
        s.cancelled = 1;
        [_sessions removeObjectForKey:token];
        [_revokedTokens addObject:token];
        if ([_revokedTokens count] > 128) {
            NSArray *old = [[_revokedTokens allObjects] subarrayWithRange:NSMakeRange(0, 32)];
            for (NSString *k in old) [_revokedTokens removeObject:k];
        }
    }
    [_lock unlock];
}

- (void)acceptLoop {
    @autoreleasepool {
        while (_running) {
            int lfd = _listenFD;
            if (lfd < 0) break;
            struct sockaddr_in caddr;
            socklen_t clen = sizeof(caddr);
            int cfd = accept(lfd, (struct sockaddr *)&caddr, &clen);
            if (cfd < 0) {
                if (!_running) break;
                if (errno == EINTR) continue;
                usleep(10000);
                continue;
            }
            rr_tune_socket(cfd, 15);
            NSThread *worker = [[NSThread alloc] initWithTarget:self selector:@selector(handleClientFDNumber:) object:@(cfd)];
            [worker setStackSize:kRRRelayWorkerStackBytes];
            [worker start];
        }
    }
}

- (void)writeSimpleHTTP:(int)fd status:(int)code reason:(NSString *)reason {
    NSString *resp = [NSString stringWithFormat:
        @"HTTP/1.1 %d %@\r\nContent-Length: 0\r\nConnection: close\r\n\r\n", code, reason];
    NSData *d = [resp dataUsingEncoding:NSUTF8StringEncoding];
    rr_send_all(fd, [d bytes], [d length]);
}

- (void)recordStatus:(NSInteger)status contentType:(NSString *)ct metaint:(NSInteger)mi session:(RRRelaySession *)s {
    [_lock lock];
    _lastHTTPStatus = status;
    _lastContentType = ct;
    _lastMetaint = mi;
    [_lock unlock];
    if (s && s.onStatus) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!s.cancelled) s.onStatus(status, ct, mi);
        });
    }
}

- (void)recordMeta:(NSString *)title session:(RRRelaySession *)s {
    if (!title || [title length] == 0) return;
    [_lock lock];
    _lastStreamTitle = title;
    _icyMetaCount++;
    [_lock unlock];
    if (s && s.onMetadata) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!s.cancelled) s.onMetadata(title);
        });
    }
}

- (void)handleClientFDNumber:(NSNumber *)fdNum {
    @autoreleasepool {
        int cfd = [fdNum intValue];
        __sync_add_and_fetch(&_activeConnections, 1);

        @try {
            [self handleClientFD:cfd];
        } @finally {
            close(cfd);
            __sync_sub_and_fetch(&_activeConnections, 1);
        }
    }
}

- (void)handleClientFD:(int)cfd {
    // Read local HTTP request header
    char reqBuf[4096];
    size_t reqLen = 0;
    while (reqLen < sizeof(reqBuf) - 1) {
        ssize_t n = recv(cfd, reqBuf + reqLen, sizeof(reqBuf) - 1 - reqLen, 0);
        if (n <= 0) return;
        reqLen += (size_t)n;
        reqBuf[reqLen] = '\0';
        if (strstr(reqBuf, "\r\n\r\n") != NULL) break;
    }
    char *lineEnd = strstr(reqBuf, "\r\n");
    if (!lineEnd) return;
    NSString *reqLine = [[NSString alloc] initWithBytes:reqBuf length:(NSUInteger)(lineEnd - reqBuf) encoding:NSUTF8StringEncoding];
    NSArray *parts = [reqLine componentsSeparatedByString:@" "];
    if ([parts count] < 2) return;
    NSString *method = [parts[0] uppercaseString];
    NSString *path = parts[1];
    BOOL isHEAD = [method isEqualToString:@"HEAD"];

    if ([path hasPrefix:@"/stream/"]) {
        NSString *token = [path substringFromIndex:[@"/stream/" length]];
        NSRange q = [token rangeOfString:@"?"];
        if (q.location != NSNotFound) token = [token substringToIndex:q.location];

        RRRelaySession *session = nil;
        BOOL revoked = NO;
        [_lock lock];
        session = _sessions[token];
        if (!session) revoked = [_revokedTokens containsObject:token];
        [_lock unlock];

        if (!session || session.cancelled || CFAbsoluteTimeGetCurrent() > session.expiresAt) {
            [self writeSimpleHTTP:cfd status:(revoked || session) ? 410 : 404 reason:(revoked || session) ? @"Gone" : @"Not Found"];
            return;
        }
        [self serveAudioStreamSession:session clientFD:cfd isHEAD:isHEAD];
        return;
    }

    if ([path hasPrefix:@"/hls/"]) {
        NSString *rest = [path substringFromIndex:[@"/hls/" length]];
        NSRange slash = [rest rangeOfString:@"/"];
        if (slash.location == NSNotFound) {
            [self writeSimpleHTTP:cfd status:404 reason:@"Not Found"];
            return;
        }
        NSString *token = [rest substringToIndex:slash.location];
        NSString *leaf = [rest substringFromIndex:slash.location + 1];

        RRRelaySession *session = nil;
        BOOL revoked = NO;
        [_lock lock];
        session = _sessions[token];
        if (!session) revoked = [_revokedTokens containsObject:token];
        [_lock unlock];

        if (!session || session.cancelled || CFAbsoluteTimeGetCurrent() > session.expiresAt) {
            [self writeSimpleHTTP:cfd status:(revoked || session) ? 410 : 404 reason:(revoked || session) ? @"Gone" : @"Not Found"];
            return;
        }
        [self serveHLSSession:session leaf:leaf clientFD:cfd isHEAD:isHEAD];
        return;
    }

    [self writeSimpleHTTP:cfd status:404 reason:@"Not Found"];
}

- (void)serveAudioStreamSession:(RRRelaySession *)session clientFD:(int)cfd isHEAD:(BOOL)isHEAD {
    NSString *url = session.upstreamURL;
#ifdef RR_ENABLE_LNK
    if ([[url lowercaseString] hasPrefix:@"https://"]) {
        [self serveHTTPSAudioStreamSession:session clientFD:cfd isHEAD:isHEAD];
        return;
    }
#endif
    // Direct POSIX HTTP reader (supports ICY 200 OK, HTTP/1.0, HTTP/1.1, redirects, icy-metaint).
    NSString *currentURL = url;
    for (NSInteger hop = 0; hop < kRRRelayMaxRedirects; hop++) {
        if (session.cancelled) return;
#ifdef RR_ENABLE_LNK
        if ([[currentURL lowercaseString] hasPrefix:@"https://"]) {
            // HTTP redirected to HTTPS: seamlessly switch to LNK TLS handler!
            [self serveHTTPSAudioStreamSession:session overrideURL:currentURL clientFD:cfd isHEAD:isHEAD];
            return;
        }
#endif
        NSURL *parsed = [NSURL URLWithString:currentURL];
        NSString *host = [parsed host];
        if (!host || [host length] == 0) {
            [self writeSimpleHTTP:cfd status:502 reason:@"Bad Gateway"];
            return;
        }
        uint16_t port = [[parsed port] unsignedShortValue];
        if (port == 0) port = 80;
        NSString *reqPath = [parsed path];
        if (!reqPath || [reqPath length] == 0) reqPath = @"/";
        if ([parsed query]) reqPath = [reqPath stringByAppendingFormat:@"?%@", [parsed query]];

        int ufd = rr_connect_tcp(host, port, 10);
        if (ufd < 0) {
            [self writeSimpleHTTP:cfd status:502 reason:@"Upstream Connect Failed"];
            return;
        }

        NSString *hostHeader = (port == 80) ? host : [NSString stringWithFormat:@"%@:%u", host, (unsigned)port];
        NSString *refLine = ([session.referer length] > 0)
            ? [NSString stringWithFormat:@"Referer: %@\r\n", session.referer] : @"";
        NSString *req = [NSString stringWithFormat:
            @"GET %@ HTTP/1.0\r\n"
            @"Host: %@\r\n"
            @"User-Agent: %@\r\n"
            @"Accept: */*\r\n"
            @"Icy-MetaData: 1\r\n"
            @"%@"
            @"Connection: close\r\n\r\n",
            reqPath, hostHeader, kRRUserAgent, refLine];
        NSData *reqData = [req dataUsingEncoding:NSUTF8StringEncoding];
        if (!rr_send_all(ufd, [reqData bytes], [reqData length])) {
            close(ufd);
            [self writeSimpleHTTP:cfd status:502 reason:@"Upstream Send Failed"];
            return;
        }

        // Read upstream headers byte-by-byte until \r\n\r\n (or \n\n) so no audio bytes are lost in header buf.
        NSMutableData *hdrData = [NSMutableData dataWithCapacity:512];
        uint8_t ch;
        int matchState = 0;
        BOOL headerDone = NO;
        while (!headerDone && [hdrData length] < 16384 && !session.cancelled) {
            ssize_t n = recv(ufd, &ch, 1, 0);
            if (n <= 0) break;
            [hdrData appendBytes:&ch length:1];
            if (ch == '\r') {
                if (matchState == 0 || matchState == 2) matchState++;
                else matchState = 1;
            } else if (ch == '\n') {
                if (matchState == 1) matchState = 2;
                else if (matchState == 3 || matchState == 2) { headerDone = YES; }
                else matchState = 2; // tolerate LF-only
            } else {
                matchState = 0;
            }
        }
        if (!headerDone) {
            close(ufd);
            [self writeSimpleHTTP:cfd status:502 reason:@"Invalid Upstream Headers"];
            return;
        }

        NSString *hdrStr = [[NSString alloc] initWithData:hdrData encoding:NSISOLatin1StringEncoding];
        NSArray *lines = [hdrStr componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
        NSInteger status = 0;
        NSString *contentType = @"audio/mpeg";
        NSString *location = nil;
        NSInteger metaint = 0;

        for (NSUInteger i = 0; i < [lines count]; i++) {
            NSString *line = [lines[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([line length] == 0) continue;
            if (i == 0) {
                NSArray *sp = [line componentsSeparatedByString:@" "];
                if ([sp count] >= 2) status = [sp[1] integerValue];
                continue;
            }
            NSRange col = [line rangeOfString:@":"];
            if (col.location == NSNotFound) continue;
            NSString *k = [[line substringToIndex:col.location] lowercaseString];
            NSString *v = [[line substringFromIndex:col.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if ([k isEqualToString:@"content-type"]) contentType = v;
            else if ([k isEqualToString:@"location"]) location = v;
            else if ([k isEqualToString:@"icy-metaint"]) metaint = [v integerValue];
        }

        if ((status == 301 || status == 302 || status == 303 || status == 307 || status == 308) && [location length] > 0) {
            close(ufd);
            NSURL *next = [NSURL URLWithString:location relativeToURL:parsed];
            currentURL = [[next absoluteURL] absoluteString];
            continue;
        }
        if (status < 200 || status >= 300) {
            close(ufd);
            [self recordStatus:status contentType:contentType metaint:metaint session:session];
            [self writeSimpleHTTP:cfd status:502 reason:@"Upstream Error"];
            return;
        }

        [self recordStatus:status contentType:contentType metaint:metaint session:session];
        [self touchSession:session];

        // Write clean HTTP/1.1 200 OK header to AVPlayer (Connection: close, Accept-Ranges: none)
        NSString *outHdr = [NSString stringWithFormat:
            @"HTTP/1.1 200 OK\r\n"
            @"Content-Type: %@\r\n"
            @"Accept-Ranges: none\r\n"
            @"Cache-Control: no-cache\r\n"
            @"Connection: close\r\n\r\n",
            contentType ?: @"audio/mpeg"];
        NSData *outHdrData = [outHdr dataUsingEncoding:NSUTF8StringEncoding];
        if (!rr_send_all(cfd, [outHdrData bytes], [outHdrData length])) {
            close(ufd);
            return;
        }
        if (isHEAD) {
            close(ufd);
            return;
        }

        NSString *ctLow = [(contentType ?: @"audio/mpeg") lowercaseString];
        BOOL isMP3 = ([ctLow rangeOfString:@"mpeg"].location != NSNotFound ||
                      [ctLow rangeOfString:@"mp3"].location != NSNotFound ||
                      [ctLow rangeOfString:@"icy"].location != NSNotFound);
        [self reportSessionProgress:session stage:1 bytes:0];

        rr_icy_state icy;
        rr_icy_init(&icy, (metaint > 0 && metaint <= 1048576) ? (size_t)metaint : 0);

        // Short recv timeout so cancelled sessions tear down within ~1s instead of waiting 10s.
        rr_tune_socket(ufd, 1);

        uint8_t buf[8192];
        __weak RRStreamRelay *weakSelf = self;
        while (!session.cancelled && _running) {
            ssize_t n = recv(ufd, buf, sizeof(buf), 0);
            if (n < 0 && (errno == EAGAIN || errno == EWOULDBLOCK)) {
                if (session.cancelled || !_running) break;
                continue;
            }
            if (n > 0) {
                long long fwd = 0;
                BOOL ok = rr_icy_feed(&icy, buf, (size_t)n, cfd, &fwd, ^(NSString *title) {
                    [weakSelf recordMeta:title session:session];
                }, ^(const uint8_t *abytes, size_t alen) {
                    [weakSelf feedAudioBytes:abytes length:alen isMP3:isMP3];
                });
                if (fwd > 0) {
                    [weakSelf addBytesForwarded:fwd];
                    long long sb = [weakSelf addSessionBytes:fwd session:session];
                    [weakSelf reportSessionProgress:session stage:2 bytes:sb];
                }
                if (!ok) break;
            } else if (n < 0 && errno == EINTR) {
                continue;
            } else {
                break;
            }
        }
        close(ufd);
        return;
    }
    [self writeSimpleHTTP:cfd status:502 reason:@"Too Many Redirects"];
}

#pragma mark - M2 HTTPS + HLS Support (guarded by RR_ENABLE_LNK)

#ifdef RR_ENABLE_LNK

- (void)serveHTTPSAudioStreamSession:(RRRelaySession *)session clientFD:(int)cfd isHEAD:(BOOL)isHEAD {
    [self serveHTTPSAudioStreamSession:session overrideURL:session.upstreamURL clientFD:cfd isHEAD:isHEAD];
}

- (void)serveHTTPSAudioStreamSession:(RRRelaySession *)session overrideURL:(NSString *)urlStr clientFD:(int)cfd isHEAD:(BOOL)isHEAD {
    LNKClient *client = nil;
    NSString *referer = nil;
    [_lock lock];
    client = (LNKClient *)_lnkClient;
    referer = [session.referer copy];
    [_lock unlock];
    if (!client) {
        [self writeSimpleHTTP:cfd status:503 reason:@"TLS Client Unavailable"];
        return;
    }
    LNKRequest *req = [LNKRequest requestWithURL:urlStr];
    if ([referer length] > 0) [req setHeader:referer forName:@"Referer"];
    req.connectTimeout = 12.0;
    req.timeout = 25.0; // low-speed stall timeout; LNKModeMediaStream exempts wall-clock cap
    req.mediaBufferBytes = 256 * 1024;
    [req setHeader:kRRUserAgent forName:@"User-Agent"];
    [req setHeader:@"1" forName:@"Icy-MetaData"];
    [req setHeader:@"identity" forName:@"Accept-Encoding"];

    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL clientDead = NO;
    __block BOOL isMP3Flag = YES;
    __block rr_icy_state icy;
    rr_icy_init(&icy, 0);
    __weak RRStreamRelay *weakSelf = self;

    LNKMediaStream *stream = [client mediaStreamRequest:req
        onResponse:^(LNKMediaResponse *response) {
            if (session.cancelled) {
                clientDead = YES;
                return;
            }
            NSString *ct = response.contentType ?: @"audio/mpeg";
            NSString *miStr = [response headerNamed:@"icy-metaint"];
            NSInteger mi = miStr ? [miStr integerValue] : 0;
            [weakSelf recordStatus:response.statusCode contentType:ct metaint:mi session:session];

            if (response.statusCode < 200 || response.statusCode >= 300) {
                [weakSelf writeSimpleHTTP:cfd status:502 reason:@"Upstream HTTPS Error"];
                clientDead = YES;
                return;
            }
            rr_icy_init(&icy, (mi > 0 && mi <= 1048576) ? (size_t)mi : 0);
            NSString *ctLow = [ct lowercaseString];
            isMP3Flag = ([ctLow rangeOfString:@"mpeg"].location != NSNotFound ||
                         [ctLow rangeOfString:@"mp3"].location != NSNotFound ||
                         [ctLow rangeOfString:@"icy"].location != NSNotFound);
            [self touchSession:session];

            NSString *outHdr = [NSString stringWithFormat:
                @"HTTP/1.1 200 OK\r\n"
                @"Content-Type: %@\r\n"
                @"Accept-Ranges: none\r\n"
                @"Cache-Control: no-cache\r\n"
                @"Connection: close\r\n\r\n", ct];
            NSData *d = [outHdr dataUsingEncoding:NSUTF8StringEncoding];
            if (!rr_send_all(cfd, [d bytes], [d length]) || isHEAD) {
                clientDead = YES;
            } else {
                [weakSelf reportSessionProgress:session stage:1 bytes:0];
            }
        }
        onData:^(NSData *chunk) {
            if (clientDead || session.cancelled || !weakSelf) return;
            long long fwd = 0;
            BOOL ok = rr_icy_feed(&icy, (const uint8_t *)[chunk bytes], [chunk length], cfd, &fwd, ^(NSString *title) {
                [weakSelf recordMeta:title session:session];
            }, ^(const uint8_t *abytes, size_t alen) {
                [weakSelf feedAudioBytes:abytes length:alen isMP3:isMP3Flag];
            });
            if (fwd > 0 && weakSelf) {
                [weakSelf addBytesForwarded:fwd];
                long long sb = [weakSelf addSessionBytes:fwd session:session];
                [weakSelf reportSessionProgress:session stage:2 bytes:sb];
            }
            if (!ok) clientDead = YES;
        }
        onComplete:^(NSError *error) {
            (void)error;
            dispatch_semaphore_signal(done);
        }];

    // Poll cancellation & client disconnect while streaming.
    while (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(200 * NSEC_PER_MSEC))) != 0) {
        if (clientDead || session.cancelled || !_running) {
            [stream cancel];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3 * NSEC_PER_SEC)));
            break;
        }
    }
}

- (NSString *)registerHLSURL:(NSString *)absURL inSession:(RRRelaySession *)session isPlaylist:(BOOL)isPL {
    [_lock lock];
    // Reuse existing mapping if present
    for (NSString *k in session.hlsMap) {
        if ([session.hlsMap[k] isEqualToString:absURL]) {
            [_lock unlock];
            return [NSString stringWithFormat:@"http://127.0.0.1:%u/hls/%@/%@", (unsigned)_port, session.token, k];
        }
    }
    session.hlsNextID++;
    NSString *ext = isPL ? @"m3u8" : @"ts";
    NSString *lower = [absURL lowercaseString];
    if (!isPL) {
        if ([lower rangeOfString:@".aac"].location != NSNotFound) ext = @"aac";
        else if ([lower rangeOfString:@".m4s"].location != NSNotFound) ext = @"m4s";
    }
    NSString *key = [NSString stringWithFormat:@"s%lu.%@", (unsigned long)session.hlsNextID, ext];
    session.hlsMap[key] = absURL;
    [session.hlsOrder addObject:key];
    while ((NSInteger)[session.hlsOrder count] > kRRRelayMaxHLSMapEntries) {
        NSString *oldKey = [session.hlsOrder objectAtIndex:0];
        [session.hlsOrder removeObjectAtIndex:0];
        [session.hlsMap removeObjectForKey:oldKey];
    }
    [_lock unlock];
    return [NSString stringWithFormat:@"http://127.0.0.1:%u/hls/%@/%@", (unsigned)_port, session.token, key];
}

- (NSString *)rewriteHLSPlaylist:(NSString *)body baseURL:(NSString *)baseURL session:(RRRelaySession *)session {
    NSURL *base = [NSURL URLWithString:baseURL];
    NSArray *lines = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    NSMutableArray *outLines = [NSMutableArray arrayWithCapacity:[lines count]];
    BOOL nextIsPlaylist = NO;

    for (NSString *rawLine in lines) {
        NSString *line = [rawLine stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([line length] == 0) {
            [outLines addObject:@""];
            continue;
        }
        NSRange vlco = [line rangeOfString:@"#EXTVLCOPT:http-referrer="];
        if (vlco.location != NSNotFound) {
            NSString *ref = [line substringFromIndex:vlco.location + vlco.length];
            if ([ref length] > 0) {
                [_lock lock];
                session.referer = ref;
                [_lock unlock];
            }
        }
        if ([line hasPrefix:@"#EXT-X-STREAM-INF"]) {
            nextIsPlaylist = YES;
            [outLines addObject:line];
            continue;
        }
        if ([line hasPrefix:@"#"]) {
            // Rewrite URI="..." attributes inside tags (e.g. #EXT-X-KEY, #EXT-X-MAP)
            NSRange uriRange = [line rangeOfString:@"URI=\""];
            if (uriRange.location != NSNotFound) {
                NSUInteger s = uriRange.location + uriRange.length;
                NSRange e = [line rangeOfString:@"\"" options:0 range:NSMakeRange(s, [line length] - s)];
                if (e.location != NSNotFound) {
                    NSString *orig = [line substringWithRange:NSMakeRange(s, e.location - s)];
                    if ([orig hasPrefix:@"//"]) orig = [@"https:" stringByAppendingString:orig];
                    NSString *abs = [[NSURL URLWithString:orig relativeToURL:base] absoluteURL].absoluteString;
                    if (abs) {
                        NSString *rewritten = [self registerHLSURL:abs inSession:session isPlaylist:NO];
                        line = [line stringByReplacingCharactersInRange:NSMakeRange(s, e.location - s) withString:rewritten];
                    }
                }
            }
            [outLines addObject:line];
            continue;
        }
        if ([line hasPrefix:@"//"]) line = [@"https:" stringByAppendingString:line];
        NSURL *absURL = [NSURL URLWithString:line relativeToURL:base];
        NSString *abs = [[absURL absoluteURL] absoluteString];
        if (abs) {
            BOOL isPL = nextIsPlaylist || [RRM3UParser isHLSURL:abs];
            nextIsPlaylist = NO;
            [outLines addObject:[self registerHLSURL:abs inSession:session isPlaylist:isPL]];
        } else {
            [outLines addObject:line];
        }
    }
    return [outLines componentsJoinedByString:@"\n"];
}

- (void)serveHLSSession:(RRRelaySession *)session leaf:(NSString *)leaf clientFD:(int)cfd isHEAD:(BOOL)isHEAD {
    LNKClient *client = nil;
    NSString *referer = nil;
    [_lock lock];
    client = (LNKClient *)_lnkClient;
    referer = [session.referer copy];
    [_lock unlock];
    if (!client) {
        [self writeSimpleHTTP:cfd status:503 reason:@"TLS Client Unavailable"];
        return;
    }
    NSString *targetURL = nil;
    BOOL isPlaylist = [leaf hasSuffix:@".m3u8"];
    if ([leaf isEqualToString:@"index.m3u8"]) {
        targetURL = session.upstreamURL;
        isPlaylist = YES;
    } else {
        [_lock lock];
        targetURL = session.hlsMap[leaf];
        [_lock unlock];
    }
    if (!targetURL) {
        [self writeSimpleHTTP:cfd status:404 reason:@"Segment Expired"];
        return;
    }

    LNKRequest *req = [LNKRequest requestWithURL:targetURL];
    if ([referer length] > 0) [req setHeader:referer forName:@"Referer"];
    req.connectTimeout = 10.0;
    req.timeout = 15.0;
    [req setHeader:kRRUserAgent forName:@"User-Agent"];
    [req setHeader:@"identity" forName:@"Accept-Encoding"];

    if (isPlaylist) {
        dispatch_semaphore_t done = dispatch_semaphore_create(0);
        __block LNKResponse *respObj = nil;
        __block NSData *respData = nil;
        __block NSError *respErr = nil;
        [client sendRequest:req completion:^(LNKResponse *response, NSData *data, NSError *error) {
            respObj = response;
            respData = data;
            respErr = error;
            dispatch_semaphore_signal(done);
        }];
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(16 * NSEC_PER_SEC)));
        if (session.cancelled) return;
        if (respErr || !respObj || respObj.statusCode < 200 || respObj.statusCode >= 300 || !respData) {
            [self recordStatus:respObj ? respObj.statusCode : 0 contentType:@"application/vnd.apple.mpegurl" metaint:0 session:session];
            [self writeSimpleHTTP:cfd status:502 reason:@"HLS Playlist Fetch Failed"];
            return;
        }
        __sync_add_and_fetch(&_hlsPlaylistHits, 1);
        [self recordStatus:respObj.statusCode contentType:@"application/vnd.apple.mpegurl" metaint:0 session:session];
        [self touchSession:session];

        NSString *rawText = [[NSString alloc] initWithData:respData encoding:NSUTF8StringEncoding];
        if (!rawText) rawText = [[NSString alloc] initWithData:respData encoding:NSISOLatin1StringEncoding];
        NSString *finalBase = respObj.finalURL ?: targetURL;
        NSString *rewritten = [self rewriteHLSPlaylist:rawText ?: @"" baseURL:finalBase session:session];
        NSData *outData = [rewritten dataUsingEncoding:NSUTF8StringEncoding];
        NSString *hdr = [NSString stringWithFormat:
            @"HTTP/1.1 200 OK\r\n"
            @"Content-Type: application/vnd.apple.mpegurl\r\n"
            @"Content-Length: %lu\r\n"
            @"Cache-Control: no-cache\r\n"
            @"Connection: close\r\n\r\n", (unsigned long)[outData length]];
        NSData *hdrData = [hdr dataUsingEncoding:NSUTF8StringEncoding];
        rr_send_all(cfd, [hdrData bytes], [hdrData length]);
        if (!isHEAD && [outData length] > 0) {
            rr_send_all(cfd, [outData bytes], [outData length]);
            __sync_add_and_fetch(&_totalBytesForwarded, (long long)[outData length]);
        }
        return;
    }

    // Stream HLS segment (.ts / .aac) zero-disk straight to AVPlayer
    __sync_add_and_fetch(&_hlsSegmentHits, 1);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block BOOL clientDead = NO;
    __weak RRStreamRelay *weakSelf = self;
    LNKMediaStream *stream = [client mediaStreamRequest:req
        onResponse:^(LNKMediaResponse *response) {
            if (session.cancelled) { clientDead = YES; return; }
            if (response.statusCode < 200 || response.statusCode >= 300) {
                [weakSelf writeSimpleHTTP:cfd status:502 reason:@"HLS Segment Error"];
                clientDead = YES;
                return;
            }
            NSString *ct = response.contentType ?: @"video/MP2T";
            NSMutableString *hdr = [NSMutableString stringWithFormat:
                @"HTTP/1.1 200 OK\r\nContent-Type: %@\r\n", ct];
            if (response.contentLength >= 0) {
                [hdr appendFormat:@"Content-Length: %lld\r\n", response.contentLength];
            }
            [hdr appendString:@"Connection: close\r\n\r\n"];
            NSData *d = [hdr dataUsingEncoding:NSUTF8StringEncoding];
            if (!rr_send_all(cfd, [d bytes], [d length]) || isHEAD) {
                clientDead = YES;
            } else if (weakSelf) {
                [weakSelf reportSessionProgress:session stage:1 bytes:0];
            }
        }
        onData:^(NSData *chunk) {
            if (clientDead || session.cancelled) return;
            if (!rr_send_all(cfd, [chunk bytes], [chunk length])) {
                clientDead = YES;
            } else if (weakSelf) {
                long long chunkLen = (long long)[chunk length];
                [weakSelf addBytesForwarded:chunkLen];
                [weakSelf feedAudioBytes:(const uint8_t *)[chunk bytes] length:[chunk length] isMP3:NO];
                long long sb = [weakSelf addSessionBytes:chunkLen session:session];
                [weakSelf reportSessionProgress:session stage:2 bytes:sb];
            }
        }
        onComplete:^(NSError *error) {
            (void)error;
            dispatch_semaphore_signal(done);
        }];

    while (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(200 * NSEC_PER_MSEC))) != 0) {
        if (clientDead || session.cancelled || !_running) {
            [stream cancel];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2 * NSEC_PER_SEC)));
            break;
        }
    }
}

#else

- (void)serveHLSSession:(RRRelaySession *)session leaf:(NSString *)leaf clientFD:(int)cfd isHEAD:(BOOL)isHEAD {
    (void)session; (void)leaf; (void)isHEAD;
    [self writeSimpleHTTP:cfd status:501 reason:@"HLS Relay Enabled In M2"];
}

#endif

@end
