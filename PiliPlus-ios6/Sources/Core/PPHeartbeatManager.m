#import "PPHeartbeatManager.h"
#import "PPAPIConstants.h"
#import "PPCookieStore.h"
#import "PPNetworkClient.h"
#import "PPPreferences.h"

@implementation PPHeartbeatManager {
    NSMutableDictionary *_sessions;
    NSInteger _lastHTTPStatus;
    NSInteger _lastAPICode;
    NSString *_lastEvent;
    NSTimeInterval _lastPlayedTime;
    NSUInteger _reportCount;
}

+ (instancetype)sharedManager {
    static PPHeartbeatManager *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPHeartbeatManager alloc] init];
    }
    return shared;
}

- (id)init {
    self = [super init];
    if (self) {
        _sessions = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (NSInteger)lastHTTPStatus { @synchronized (self) { return _lastHTTPStatus; } }
- (NSInteger)lastAPICode { @synchronized (self) { return _lastAPICode; } }
- (NSString *)lastEvent { @synchronized (self) { return [_lastEvent copy]; } }
- (NSTimeInterval)lastPlayedTime { @synchronized (self) { return _lastPlayedTime; } }
- (NSUInteger)reportCount { @synchronized (self) { return _reportCount; } }

+ (NSDictionary *)heartbeatParametersForAid:(long long)aid
                                        cid:(long long)cid
                                       bvid:(NSString *)bvid
                                 playedTime:(NSTimeInterval)playedTime
                                   realtime:(NSTimeInterval)realtime
                                    startTs:(long long)startTs
                                       csrf:(NSString *)csrf {
    long long played = (long long)MAX(0.0, playedTime);
    long long real = (long long)MAX(0.0, realtime);
    return @{@"aid": @(aid),
             @"cid": @(cid),
             @"bvid": bvid ?: @"",
             @"played_time": @(played),
             @"realtime": @(real),
             @"start_ts": @(startTs),
             @"type": @3,
             @"dt": @2,
             @"play_type": @0,
             @"csrf": csrf ?: @""};
}

- (void)resetSessionForBvid:(NSString *)bvid cid:(long long)cid {
    if ([bvid length] == 0) return;
    NSString *key = [NSString stringWithFormat:@"%@|%lld", bvid, cid];
    @synchronized (self) { [_sessions removeObjectForKey:key]; }
}

- (void)reportPosition:(NSTimeInterval)position
              duration:(NSTimeInterval)duration
                   aid:(long long)aid
                   cid:(long long)cid
                  bvid:(NSString *)bvid
                 event:(NSString *)event {
    if ([[PPPreferences sharedPreferences] incognitoMode]) return;
    PPCookieStore *store = [PPCookieStore sharedStore];
    if (!store.isLoggedIn || aid <= 0 || cid <= 0 || [bvid length] == 0) return;
    NSString *csrf = [store valueForKey:PPCookieKeyBiliJct] ?: @"";
    NSString *key = [NSString stringWithFormat:@"%@|%lld", bvid, cid];
    long long now = (long long)[[NSDate date] timeIntervalSince1970];
    long long startTs = now;
    NSTimeInterval realtime = 0.0;
    @synchronized (self) {
        NSDictionary *session = [_sessions objectForKey:key];
        if (session == nil) {
            session = @{@"start": @(now)};
            [_sessions setObject:session forKey:key];
        }
        startTs = [[session objectForKey:@"start"] longLongValue];
        realtime = MAX(0.0, (NSTimeInterval)(now - startTs));
    }
    NSDictionary *params = [[self class] heartbeatParametersForAid:aid cid:cid bvid:bvid playedTime:position realtime:realtime startTs:startTs csrf:csrf];
    NSString *eventCopy = [event copy] ?: @"playing";
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
        @autoreleasepool {
            NSInteger status = -1;
            NSError *error = nil;
            id json = [[PPNetworkClient sharedClient] POSTQueryJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/click-interface/web/heartbeat"]
                                                                       parameters:params
                                                                             kind:PPNetworkRequestKindWeb
                                                                     extraHeaders:nil
                                                                          timeout:15.0
                                                                       statusCode:&status
                                                                            error:&error];
            NSInteger code = ([json isKindOfClass:[NSDictionary class]]) ? [[json objectForKey:@"code"] integerValue] : -1;
            if (code != 0 || error != nil) {
                // Lightweight fallback endpoint (same non-secret progress fields).
                NSDictionary *fallback = @{@"aid": @(aid), @"cid": @(cid), @"bvid": bvid ?: @"",
                                           @"progress": @((long long)MAX(0.0, position)),
                                           @"csrf": csrf ?: @""};
                NSInteger fallbackStatus = -1;
                NSError *fallbackError = nil;
                id fallbackJSON = [[PPNetworkClient sharedClient] POSTQueryJSONSynchronousURL:[PPAPIBaseURL stringByAppendingString:@"/x/v2/history/report"]
                                                                                   parameters:fallback
                                                                                         kind:PPNetworkRequestKindWeb
                                                                                 extraHeaders:nil
                                                                                      timeout:15.0
                                                                                   statusCode:&fallbackStatus
                                                                                        error:&fallbackError];
                if (fallbackJSON != nil || fallbackError == nil) {
                    status = fallbackStatus;
                    code = ([fallbackJSON isKindOfClass:[NSDictionary class]]) ? [[fallbackJSON objectForKey:@"code"] integerValue] : code;
                }
            }
            @synchronized (self) {
                _lastHTTPStatus = status;
                _lastAPICode = code;
                _lastEvent = [eventCopy copy];
                _lastPlayedTime = position;
                _reportCount += 1;
            }
        }
    });
}

@end
