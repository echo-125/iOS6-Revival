#ifdef ENABLE_AUTOTEST

#import "PPAutotestLive.h"
#import "PPLiveAPI.h"
#import "PPNetworkClient.h"
#import "PPAPIConstants.h"
#import "PPAutotestLog.h"
#import "LegacyNetworkKit.h"
#import "PPPlayerController.h"
#import "PPLiveProxyServer.h"
#import "PPProcessMetrics.h"
#import "PPVideoAccelCache.h"
#import "PPVideoProxyServer.h"
#import "PPHomeViewController.h"
#import "PPLiveRoomCell.h"
#import "PPLivePlayerViewController.h"
#import "PPRootTabBarController.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdarg.h>

@interface PPLivePlayerViewController (PPAutotestLiveAccess)
- (void)beginPlayback;
@end

static void PPLiveLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    PPATLogAppend(line);
}

static NSString *PPLiveSortedNumbers(NSSet *set) {
    NSArray *items = [[set allObjects] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
        return [(NSNumber *)a compare:(NSNumber *)b];
    }];
    NSMutableArray *parts = [NSMutableArray array];
    for (NSNumber *n in items) [parts addObject:[NSString stringWithFormat:@"%ld", (long)[n integerValue]]];
    return [NSString stringWithFormat:@"[%@]", [parts componentsJoinedByString:@","]];
}

static NSString *PPLiveHostOnly(NSString *urlString) {
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    return [url host] ?: @"-";
}

static NSString *PPLivePathOnly(NSString *urlString) {
    NSURL *url = [NSURL URLWithString:urlString ?: @""];
    return [url path] ?: @"-";
}

static NSString *PPLiveFirstURIInPlaylist(NSString *body) {
    if (![body isKindOfClass:[NSString class]]) return nil;
    NSArray *lines = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSString *raw in lines) {
        NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([line length] == 0 || [line hasPrefix:@"#"]) continue;
        return line;
    }
    return nil;
}

static NSInteger PPLiveSegmentLineCount(NSString *body) {
    NSInteger count = 0;
    NSArray *lines = [body componentsSeparatedByCharactersInSet:[NSCharacterSet newlineCharacterSet]];
    for (NSString *raw in lines) {
        NSString *line = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if ([line length] > 0 && ![line hasPrefix:@"#"]) count += 1;
    }
    return count;
}

typedef CGImageRef (*PPLiveScreenImageFn)(void);

static UIImage *PPLiveGrabScreen(void) {
    UIImage *image = nil;
    void *symbol = dlsym(RTLD_DEFAULT, "UIGetScreenImage");
    if (symbol != NULL) {
        union { void *ptr; PPLiveScreenImageFn fn; } convert;
        convert.ptr = symbol;
        CGImageRef cg = convert.fn();
        if (cg != NULL) {
            image = [UIImage imageWithCGImage:cg scale:[UIScreen mainScreen].scale orientation:UIImageOrientationUp];
            CGImageRelease(cg);
        }
    }
    if (image == nil) {
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        if (window != nil) {
            UIGraphicsBeginImageContextWithOptions(window.bounds.size, YES, 0.0);
            [window.layer renderInContext:UIGraphicsGetCurrentContext()];
            image = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
        }
    }
    return image;
}

static BOOL PPLiveSaveScreen(NSString *name) {
    if (![NSThread isMainThread]) {
        __block BOOL captured = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ captured = PPLiveSaveScreen(name); });
        return captured;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    (void)[fm createDirectoryAtPath:@"/var/mobile/piliplus_shots" withIntermediateDirectories:YES attributes:nil error:NULL];
    UIImage *image = PPLiveGrabScreen();
    if (image == nil) {
        PPLiveLog(@"LIVE_SCREEN name=%@ ok=0 reason=no-image", name);
        return NO;
    }
    NSData *png = UIImagePNGRepresentation(image);
    NSString *path = [@"/var/mobile/piliplus_shots" stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    BOOL ok = [png writeToFile:path atomically:YES];
    PPLiveLog(@"LIVE_SCREEN name=%@ ok=%d bytes=%lu pixels=%lu x %lu", name, ok ? 1 : 0, (unsigned long)[png length],
              (unsigned long)CGImageGetWidth(image.CGImage), (unsigned long)CGImageGetHeight(image.CGImage));
    return ok;
}

static BOOL PPLiveSaveRotatedLandscapeScreen(NSString *name) {
    if (![NSThread isMainThread]) {
        __block BOOL captured = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ captured = PPLiveSaveRotatedLandscapeScreen(name); });
        return captured;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    (void)[fm createDirectoryAtPath:@"/var/mobile/piliplus_shots" withIntermediateDirectories:YES attributes:nil error:NULL];
    UIImage *portrait = PPLiveGrabScreen();
    if (portrait == nil) return NO;
    CGSize sz = portrait.size;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz.height, sz.width), YES, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(ctx, sz.height / 2.0, sz.width / 2.0);
    CGContextRotateCTM(ctx, -M_PI_2);
    [portrait drawInRect:CGRectMake(-sz.width / 2.0, -sz.height / 2.0, sz.width, sz.height)];
    UIImage *landscape = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    NSData *png = UIImagePNGRepresentation(landscape);
    NSString *path = [@"/var/mobile/piliplus_shots" stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    BOOL ok = [png writeToFile:path atomically:YES];
    PPLiveLog(@"LIVE_SCREEN name=%@ ok=%d rotated=1 bytes=%lu pixels=%lu x %lu", name, ok ? 1 : 0, (unsigned long)[png length],
              (unsigned long)CGImageGetWidth(landscape.CGImage), (unsigned long)CGImageGetHeight(landscape.CGImage));
    return ok;
}

@interface PPAutotestLive ()
- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout;
@end

@implementation PPAutotestLive {
    PPAutotestRunner *__weak _runner;
}

+ (instancetype)sharedLive {
    static PPAutotestLive *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPAutotestLive alloc] init];
    }
    return shared;
}

- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout {
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    while ((CFAbsoluteTimeGetCurrent() - start) < timeout) {
        if (predicate != nil && predicate()) return YES;
        [NSThread sleepForTimeInterval:0.1];
    }
    return predicate != nil ? predicate() : NO;
}

#pragma mark - Stage 1: live_probe

- (void)runLiveProbeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPLiveLog(@"=== LIVE PROBE start ===");
    @try {
        PPLiveAPI *api = [PPLiveAPI sharedAPI];
        NSMutableArray *candidates = [NSMutableArray array];
        NSMutableSet *seenIds = [NSMutableSet set];
        for (NSInteger page = 1; page <= 2; page++) {
            NSError *feedError = nil;
            BOOL more = NO;
            NSArray *rooms = [api liveFeedPage:page hasMore:&more error:&feedError];
            PPLiveLog(@"LIVE_PROBE_FEED page=%ld rooms=%lu has_more=%d error=%@", (long)page, (unsigned long)[rooms count], more ? 1 : 0, feedError != nil ? [feedError localizedDescription] : @"none");
            for (id raw in rooms) {
                if (![raw isKindOfClass:[PPLiveRoomItem class]]) continue;
                PPLiveRoomItem *room = (PPLiveRoomItem *)raw;
                NSNumber *key = @(room.roomId);
                if ([seenIds containsObject:key]) continue;
                [seenIds addObject:key];
                [candidates addObject:room];
            }
            if (!more || [rooms count] == 0) break;
        }
        NSArray *ordered = [api selectDiverseRooms:candidates count:24];
        PPLiveLog(@"LIVE_PROBE_CANDIDATES total=%lu diverse_order=%lu", (unsigned long)[candidates count], (unsigned long)[ordered count]);

        NSMutableArray *accepted = [NSMutableArray array];
        for (PPLiveRoomItem *room in ordered) {
            if ((NSInteger)[accepted count] >= 10) break;
            NSError *probeError = nil;
            PPLivePlayInfo *pi = [api playInfoForRoom:room.roomId platform:@"web" qn:10000 error:&probeError];
            if (pi.apiCode == 0 && pi.liveStatus == 1 && [pi.streams count] > 0) {
                [accepted addObject:room];
                PPLiveLog(@"LIVE_PROBE_ACCEPT idx=%lu room=%lld area=%@ parent=%@ online=%lld title_len=%lu",
                          (unsigned long)[accepted count], room.roomId, room.areaName ?: @"-", room.parentAreaName ?: @"-", room.online, (unsigned long)[room.title length]);
            } else {
                PPLiveLog(@"LIVE_PROBE_SKIP room=%lld code=%ld live=%ld streams=%lu http=%ld error=%@",
                          room.roomId, (long)pi.apiCode, (long)pi.liveStatus, (unsigned long)[pi.streams count], (long)pi.httpStatus,
                          probeError != nil ? [probeError localizedDescription] : @"none");
            }
        }
        [runner check:@"live_probe_ten_live_rooms" condition:((NSInteger)[accepted count] == 10) detail:[NSString stringWithFormat:@"live_rooms=%lu candidates=%lu", (unsigned long)[accepted count], (unsigned long)[candidates count]]];
        if ([accepted count] == 0) {
            PPLiveLog(@"LIVE_PROBE_DECISION branch=B no_live_room_probed");
            [runner check:@"live_probe_gate_branch_A" condition:NO detail:@"no live room returned usable playinfo"];
            return;
        }

        NSArray *qns = @[@80, @150, @250, @10000];
        NSArray *platforms = @[@"web", @"h5"];
        NSInteger tsRooms[2] = {0, 0};
        NSInteger fmp4Rooms[2] = {0, 0};
        NSInteger flvRooms[2] = {0, 0};
        NSInteger tsEither = 0, fmp4Either = 0, flvEither = 0;
        NSMutableSet *tsReqUnion[2];
        NSMutableSet *tsAcceptUnion[2];
        NSMutableSet *fmp4ReqUnion[2];
        NSMutableSet *flvReqUnion[2];
        for (int i = 0; i < 2; i++) {
            tsReqUnion[i] = [NSMutableSet set];
            tsAcceptUnion[i] = [NSMutableSet set];
            fmp4ReqUnion[i] = [NSMutableSet set];
            flvReqUnion[i] = [NSMutableSet set];
        }
        NSMutableDictionary *tsURLByKey = [NSMutableDictionary dictionary];
        NSMutableDictionary *tsQNByKey = [NSMutableDictionary dictionary];

        for (NSUInteger ri = 0; ri < [accepted count]; ri++) {
            PPLiveRoomItem *room = (PPLiveRoomItem *)[accepted objectAtIndex:ri];
            BOOL roomTSAny = NO, roomFmp4Any = NO, roomFlvAny = NO;
            for (NSUInteger pi = 0; pi < [platforms count]; pi++) {
                NSString *platform = [platforms objectAtIndex:pi];
                BOOL tsAny = NO, fmp4Any = NO, flvAny = NO;
                NSMutableSet *roomTSReq = [NSMutableSet set];
                NSMutableSet *roomTSAccept = [NSMutableSet set];
                for (NSNumber *qnNumber in qns) {
                    NSInteger qn = [qnNumber integerValue];
                    NSError *probeError = nil;
                    CFAbsoluteTime started = CFAbsoluteTimeGetCurrent();
                    PPLivePlayInfo *pi2 = [api playInfoForRoom:room.roomId platform:platform qn:qn error:&probeError];
                    double elapsedMs = (CFAbsoluteTimeGetCurrent() - started) * 1000.0;
                    PPLiveStreamEndpoint *ts = [pi2 endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                    PPLiveStreamEndpoint *fmp4 = [pi2 endpointWithProtocol:@"http_hls" format:@"fmp4" codec:@"avc"];
                    PPLiveStreamEndpoint *flv = [pi2 endpointWithProtocol:@"http_stream" format:@"flv" codec:@"avc"];
                    if (ts != nil) {
                        tsAny = YES;
                        [roomTSReq addObject:qnNumber];
                        for (NSNumber *a in ts.acceptQN) [roomTSAccept addObject:a];
                        for (NSNumber *a in ts.acceptQN) [tsAcceptUnion[pi] addObject:a];
                        [tsReqUnion[pi] addObject:qnNumber];
                        NSString *key = [NSString stringWithFormat:@"%lld|%@", room.roomId, platform];
                        if ([tsURLByKey objectForKey:key] == nil && [ts.urls count] > 0) {
                            [tsURLByKey setObject:[ts.urls objectAtIndex:0] forKey:key];
                            [tsQNByKey setObject:qnNumber forKey:key];
                        }
                    }
                    if (fmp4 != nil) { fmp4Any = YES; [fmp4ReqUnion[pi] addObject:qnNumber]; }
                    if (flv != nil) { flvAny = YES; [flvReqUnion[pi] addObject:qnNumber]; }
                    PPLiveLog(@"LIVE_PROBE_ROW idx=%lu room=%lld platform=%@ qn=%ld http=%ld code=%ld live=%ld ts=%d fmp4=%d flv=%d current_qn=%@ accept_qn=%@ ms=%.0f error=%@",
                              (unsigned long)(ri + 1), room.roomId, platform, (long)qn, (long)pi2.httpStatus, (long)pi2.apiCode, (long)pi2.liveStatus,
                              ts != nil ? 1 : 0, fmp4 != nil ? 1 : 0, flv != nil ? 1 : 0,
                              ts != nil ? [NSString stringWithFormat:@"%ld", (long)ts.currentQN] : @"-",
                              ts != nil ? PPLiveSortedNumbers([NSSet setWithArray:ts.acceptQN]) : @"[]",
                              elapsedMs, probeError != nil ? [probeError localizedDescription] : @"none");
                }
                BOOL roomPlatformTS = tsAny;
                if (roomPlatformTS) { tsRooms[pi] += 1; roomTSAny = YES; }
                if (fmp4Any) { fmp4Rooms[pi] += 1; roomFmp4Any = YES; }
                if (flvAny) { flvRooms[pi] += 1; roomFlvAny = YES; }
                PPLiveLog(@"LIVE_PROBE_ROOM idx=%lu room=%lld platform=%@ ts=%d ts_req_qn=%@ ts_accept_qn=%@ fmp4=%d flv=%d",
                          (unsigned long)(ri + 1), room.roomId, platform, tsAny ? 1 : 0,
                          PPLiveSortedNumbers(roomTSReq), PPLiveSortedNumbers(roomTSAccept), fmp4Any ? 1 : 0, flvAny ? 1 : 0);
            }
            if (roomTSAny) tsEither += 1;
            if (roomFmp4Any) fmp4Either += 1;
            if (roomFlvAny) flvEither += 1;
        }
        NSUInteger total = [accepted count];
        PPLiveLog(@"LIVE_PROBE_MATRIX rooms=%lu qns=[80,150,250,10000] web=[ts=%ld/%lu fmp4=%ld/%lu flv=%ld/%lu] h5=[ts=%ld/%lu fmp4=%ld/%lu flv=%ld/%lu] either=[ts=%ld/%lu fmp4=%ld/%lu flv=%ld/%lu] ts_accept_qn_web=%@ ts_accept_qn_h5=%@ ts_req_qn_web=%@ ts_req_qn_h5=%@",
                  (unsigned long)total,
                  (long)tsRooms[0], (unsigned long)total, (long)fmp4Rooms[0], (unsigned long)total, (long)flvRooms[0], (unsigned long)total,
                  (long)tsRooms[1], (unsigned long)total, (long)fmp4Rooms[1], (unsigned long)total, (long)flvRooms[1], (unsigned long)total,
                  (long)tsEither, (unsigned long)total, (long)fmp4Either, (unsigned long)total, (long)flvEither, (unsigned long)total,
                  PPLiveSortedNumbers(tsAcceptUnion[0]), PPLiveSortedNumbers(tsAcceptUnion[1]), PPLiveSortedNumbers(tsReqUnion[0]), PPLiveSortedNumbers(tsReqUnion[1]));

        // ---- sample real device requests for the hit TS streams (up to 3 rooms x 2 platforms) ----
        NSMutableArray *samples = [NSMutableArray array];
        NSUInteger roomSamples = MIN((NSUInteger)3, [accepted count]);
        for (NSUInteger ri = 0; ri < roomSamples; ri++) {
            PPLiveRoomItem *room = (PPLiveRoomItem *)[accepted objectAtIndex:ri];
            for (NSUInteger pi = 0; pi < [platforms count]; pi++) {
                NSString *platform = [platforms objectAtIndex:pi];
                NSString *key = [NSString stringWithFormat:@"%lld|%@", room.roomId, platform];
                NSString *url = [tsURLByKey objectForKey:key];
                if ([url length] == 0) continue;
                [samples addObject:@{@"room": @(room.roomId), @"platform": platform, @"qn": [tsQNByKey objectForKey:key] ?: @0, @"url": url, @"idx": @(ri + 1)}];
            }
        }
        NSInteger sampleTotal = 0, sampleClean = 0, sampleAnyOK = 0;
        BOOL firstSample = YES;
        for (NSDictionary *sample in samples) {
            @autoreleasepool {
                NSString *url = [sample objectForKey:@"url"];
                NSString *platform = [sample objectForKey:@"platform"];
                long long roomId = [[sample objectForKey:@"room"] longLongValue];
                NSInteger qn = [[sample objectForKey:@"qn"] integerValue];
                sampleTotal += 1;
                NSDictionary *m3u8Headers = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"};
                LNKResponse *m3u8Response = nil;
                NSError *m3u8Error = nil;
                NSData *m3u8Data = [api fetchDataForURL:url headers:m3u8Headers timeout:15.0 response:&m3u8Response error:&m3u8Error];
                NSInteger m3u8Status = m3u8Response != nil ? m3u8Response.statusCode : -1;
                NSString *finalM3U8 = (m3u8Response.finalURL != nil) ? m3u8Response.finalURL : url;
                BOOL m3u8Redirect = (m3u8Response.finalURL != nil && ![m3u8Response.finalURL isEqualToString:url]);
                NSString *body = [[NSString alloc] initWithData:m3u8Data encoding:NSUTF8StringEncoding];
                if (body == nil) body = [[NSString alloc] initWithData:m3u8Data encoding:NSISOLatin1StringEncoding] ?: @"";
                BOOL extM3U = [body rangeOfString:@"#EXTM3U"].location != NSNotFound;
                BOOL hasMap = [body rangeOfString:@"#EXT-X-MAP"].location != NSNotFound;
                BOOL master = [body rangeOfString:@"#EXT-X-STREAM-INF"].location != NSNotFound;
                NSInteger segmentLines = PPLiveSegmentLineCount(body);
                PPLiveLog(@"LIVE_PROBE_M3U8 sample=%ld idx=%@ room=%lld platform=%@ qn=%ld host=%@ path=%@ status=%ld redirect=%d final_host=%@ bytes=%lu extm3u=%d extxmap=%d master=%d segments=%ld ctype=%@ error=%@",
                          (long)sampleTotal, [sample objectForKey:@"idx"], roomId, platform, (long)qn,
                          PPLiveHostOnly(url), PPLivePathOnly(url), (long)m3u8Status, m3u8Redirect ? 1 : 0, PPLiveHostOnly(finalM3U8),
                          (unsigned long)[m3u8Data length], extM3U ? 1 : 0, hasMap ? 1 : 0, master ? 1 : 0, (long)segmentLines,
                          (m3u8Response.headers[@"content-type"] ?: @"-"), m3u8Error != nil ? [m3u8Error localizedDescription] : @"none");

                NSString *mediaBody = body;
                NSString *mediaBase = finalM3U8;
                if (master && extM3U) {
                    NSString *variantURI = PPLiveFirstURIInPlaylist(body);
                    if ([variantURI length] > 0) {
                        NSString *variantURL = [[NSURL URLWithString:variantURI relativeToURL:[NSURL URLWithString:finalM3U8]] absoluteString];
                        LNKResponse *variantResponse = nil;
                        NSError *variantError = nil;
                        NSData *variantData = [api fetchDataForURL:variantURL headers:m3u8Headers timeout:15.0 response:&variantResponse error:&variantError];
                        NSString *variantBody = [[NSString alloc] initWithData:variantData encoding:NSUTF8StringEncoding];
                        if (variantBody == nil) variantBody = [[NSString alloc] initWithData:variantData encoding:NSISOLatin1StringEncoding] ?: @"";
                        PPLiveLog(@"LIVE_PROBE_VARIANT sample=%ld status=%ld host=%@ bytes=%lu extm3u=%d extxmap=%d segments=%ld error=%@",
                                  (long)sampleTotal, (long)(variantResponse != nil ? variantResponse.statusCode : -1), PPLiveHostOnly(variantURL),
                                  (unsigned long)[variantData length], [variantBody rangeOfString:@"#EXTM3U"].location != NSNotFound ? 1 : 0,
                                  [variantBody rangeOfString:@"#EXT-X-MAP"].location != NSNotFound ? 1 : 0, (long)PPLiveSegmentLineCount(variantBody),
                                  variantError != nil ? [variantError localizedDescription] : @"none");
                        if ([variantBody rangeOfString:@"#EXTM3U"].location != NSNotFound) {
                            mediaBody = variantBody;
                            mediaBase = variantResponse.finalURL ?: variantURL;
                            extM3U = YES;
                            hasMap = [mediaBody rangeOfString:@"#EXT-X-MAP"].location != NSNotFound;
                            segmentLines = PPLiveSegmentLineCount(mediaBody);
                        }
                    }
                }

                NSString *segmentURI = PPLiveFirstURIInPlaylist(mediaBody);
                NSString *segmentURL = nil;
                if ([segmentURI length] > 0) {
                    segmentURL = [[NSURL URLWithString:segmentURI relativeToURL:[NSURL URLWithString:mediaBase]] absoluteString];
                }
                LNKResponse *tsResponse = nil;
                NSError *tsError = nil;
                NSData *tsData = nil;
                if ([segmentURL length] > 0) {
                    NSDictionary *tsHeaders = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity", @"Range": @"bytes=0-1023"};
                    tsData = [api fetchDataForURL:segmentURL headers:tsHeaders timeout:18.0 response:&tsResponse error:&tsError];
                }
                unsigned char firstByte = 0;
                if ([tsData length] > 0) firstByte = ((const unsigned char *)[tsData bytes])[0];
                NSInteger tsStatus = tsResponse != nil ? tsResponse.statusCode : -1;
                BOOL tsRedirect = (tsResponse.finalURL != nil && segmentURL != nil && ![tsResponse.finalURL isEqualToString:segmentURL]);
                BOOL sync47 = ([tsData length] > 0 && firstByte == 0x47);
                PPLiveLog(@"LIVE_PROBE_TS sample=%ld room=%lld platform=%@ status=%ld bytes=%lu first_byte=0x%02X sync47=%d ctype=%@ redirect=%d final_host=%@ error=%@",
                          (long)sampleTotal, roomId, platform, (long)tsStatus, (unsigned long)[tsData length], (unsigned int)firstByte,
                          sync47 ? 1 : 0, (tsResponse.headers[@"content-type"] ?: @"-"), tsRedirect ? 1 : 0, PPLiveHostOnly(segmentURL ?: @"-"),
                          tsError != nil ? [tsError localizedDescription] : @"none");
                BOOL sampleOK = (m3u8Status == 200 && extM3U && tsStatus >= 200 && tsStatus < 300 && sync47);
                BOOL cleanTS = (sampleOK && !hasMap);
                if (sampleOK) sampleAnyOK += 1;
                if (cleanTS) sampleClean += 1;

                if (firstSample) {
                    firstSample = NO;
                    NSArray *tests = @[
                        @{@"name": @"canonical", @"headers": m3u8Headers},
                        @{@"name": @"no_referer", @"headers": @{@"User-Agent": PPAPIUserAgentWeb, @"Accept-Encoding": @"identity"}},
                        @{@"name": @"no_user_agent", @"headers": @{@"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"}},
                        @{@"name": @"bare", @"headers": @{@"Accept-Encoding": @"identity"}}
                    ];
                    for (NSDictionary *t in tests) {
                        LNKResponse *r = nil;
                        NSError *e = nil;
                        NSData *d = [api fetchDataForURL:url headers:[t objectForKey:@"headers"] timeout:15.0 response:&r error:&e];
                        NSString *b = [[NSString alloc] initWithData:d encoding:NSUTF8StringEncoding] ?: @"";
                        PPLiveLog(@"LIVE_PROBE_HEADER_TEST sample=1 variant=%@ status=%ld bytes=%lu extm3u=%d error=%@",
                                  [t objectForKey:@"name"], (long)(r != nil ? r.statusCode : -1), (unsigned long)[d length],
                                  [b rangeOfString:@"#EXTM3U"].location != NSNotFound ? 1 : 0, e != nil ? [e localizedDescription] : @"none");
                    }
                    if ([segmentURL length] > 0) {
                        LNKResponse *r = nil;
                        NSError *e = nil;
                        NSData *d = [api fetchDataForURL:segmentURL headers:@{@"User-Agent": PPAPIUserAgentWeb, @"Accept-Encoding": @"identity", @"Range": @"bytes=0-1023"} timeout:18.0 response:&r error:&e];
                        unsigned char b0 = [d length] > 0 ? ((const unsigned char *)[d bytes])[0] : 0;
                        PPLiveLog(@"LIVE_PROBE_TS_HEADER_TEST sample=1 variant=no_referer status=%ld bytes=%lu first_byte=0x%02X sync47=%d error=%@",
                                  (long)(r != nil ? r.statusCode : -1), (unsigned long)[d length], (unsigned int)b0, (b0 == 0x47) ? 1 : 0,
                                  e != nil ? [e localizedDescription] : @"none");
                    }
                }
            }
        }
        PPLiveLog(@"LIVE_PROBE_SAMPLES total=%ld anyOK=%ld cleanTS=%ld", (long)sampleTotal, (long)sampleAnyOK, (long)sampleClean);

        BOOL branchA = ((NSInteger)total == 10 && tsEither >= 6 && sampleClean > 0);
        PPLiveLog(@"LIVE_PROBE_DECISION branch=%@ ts_avc_either=%ld/%lu tsSamplesClean=%ld/%ld",
                  branchA ? @"A" : @"B", (long)tsEither, (unsigned long)total, (long)sampleClean, (long)sampleTotal);
        [runner check:@"live_probe_gate_branch_A" condition:branchA
               detail:[NSString stringWithFormat:@"branch=%@ ts_avc=%ld/%lu samplesClean=%ld/%ld hls_ts_accept_qn_web=%@ hls_ts_accept_qn_h5=%@",
                       branchA ? @"A" : @"B", (long)tsEither, (unsigned long)total, (long)sampleClean, (long)sampleTotal,
                       PPLiveSortedNumbers(tsAcceptUnion[0]), PPLiveSortedNumbers(tsAcceptUnion[1])]];
    } @catch (NSException *exception) {
        PPLiveLog(@"LIVE_PROBE_EXCEPTION %@ %@", [exception name], [exception reason]);
        [runner check:@"live_probe_uncaught_exception" condition:NO detail:[NSString stringWithFormat:@"%@ %@", [exception name], [exception reason]]];
    }
    PPLiveLog(@"=== LIVE PROBE done ===");
}

#pragma mark - Stage 2: live_poc

- (NSArray *)livePickRooms:(NSInteger)want api:(PPLiveAPI *)api {
    NSMutableArray *candidates = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSInteger page = 1; page <= 2; page++) {
        BOOL more = NO;
        NSArray *rooms = [api liveFeedPage:page hasMore:&more error:NULL];
        for (id raw in rooms) {
            if (![raw isKindOfClass:[PPLiveRoomItem class]]) continue;
            PPLiveRoomItem *room = (PPLiveRoomItem *)raw;
            NSNumber *key = @(room.roomId);
            if ([seen containsObject:key]) continue;
            [seen addObject:key];
            [candidates addObject:room];
        }
        if (!more || [rooms count] == 0) break;
    }
    NSArray *ordered = [api selectDiverseRooms:candidates count:24];
    NSMutableArray *picked = [NSMutableArray array];
    for (PPLiveRoomItem *room in ordered) {
        if ((NSInteger)[picked count] >= want) break;
        PPLiveLog(@"LIVE_POC_PICK_TRY room=%lld area=%@ parent=%@ online=%lld", room.roomId, room.areaName ?: @"-", room.parentAreaName ?: @"-", room.online);
        for (NSNumber *qnNumber in @[@250, @10000, @150, @80]) {
            PPLivePlayInfo *info = [api playInfoForRoom:room.roomId platform:@"web" qn:[qnNumber integerValue] error:NULL];
            PPLiveStreamEndpoint *ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
            if (info.apiCode == 0 && info.liveStatus == 1 && ts != nil && [ts.urls count] > 0) {
                [picked addObject:@{@"room": room, @"playinfo": info, @"endpoint": ts, @"qn": qnNumber, @"url": [ts.urls objectAtIndex:0]}];
                PPLiveLog(@"LIVE_POC_PICK idx=%lu room=%lld qn=%ld accept_qn=%@ url_host=%@", (unsigned long)[picked count], room.roomId, (long)[qnNumber integerValue], PPLiveSortedNumbers([NSSet setWithArray:ts.acceptQN]), PPLiveHostOnly([ts.urls objectAtIndex:0]));
                break;
            }
        }
    }
    return picked;
}

- (void)runLivePocWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPLiveLog(@"=== LIVE POC start ===");
    PPLiveAPI *api = [PPLiveAPI sharedAPI];
    PPLiveProxyServer *proxy = [PPLiveProxyServer sharedServer];
    PPPlayerController *player = [PPPlayerController sharedController];
    unsigned long long vodDiskBefore = [[PPVideoAccelCache sharedCache] onDiskUsageBytes];
    NSInteger readyCount = 0, switchMovedCount = 0, exitCleanCount = 0, playAttempts = 0;
    NSInteger steadyStalls = 0, steadyRecovered = 0, steadyUnrecovered = 0, steadySamples = 0;
    double steadyMaxWait = 0.0, steadyRSS0 = 0.0, steadyRSS20 = 0.0, steadyRSS40 = 0.0, steadyRSS60 = 0.0, steadyPeakRSS = 0.0;
    BOOL steadyHadError = NO;
    __block UIView *host = nil;
    @try {
        // Pick spare candidates so a room whose edge is failing (a real upstream
        // condition, not a code fault) is skipped instead of failing the run.
        NSArray *picked = [self livePickRooms:6 api:api];
        [runner check:@"live_poc_three_live_rooms_picked" condition:([picked count] >= 3) detail:[NSString stringWithFormat:@"picked=%lu", (unsigned long)[picked count]]];
        if ([picked count] < 3) return;

        dispatch_sync(dispatch_get_main_queue(), ^{
            UIWindow *window = [[UIApplication sharedApplication] keyWindow];
            host = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 180.0)];
            host.backgroundColor = [UIColor blackColor];
            host.userInteractionEnabled = NO;
            if (window != nil) {
                [window addSubview:host];
                [window bringSubviewToFront:host];
            }
            [player stop];
            [player resetPlayerInstance];
            [player attachToView:host];
            [player layoutPlayerLayerInView:host];
        });
        __block BOOL readyFlag = NO;
        __block BOOL errorFlag = NO;
        __block NSString *playerErrorText = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            player.readyHandler = ^(NSTimeInterval milliseconds) {
                (void)milliseconds;
                readyFlag = YES;
            };
            player.errorHandler = ^(NSError *error) {
                errorFlag = YES;
                playerErrorText = [error localizedDescription] ?: @"player error";
            };
            player.timeHandler = nil;
            player.completionHandler = nil;
        });
        for (NSUInteger idx = 0; idx < [picked count]; idx++) {
            if (readyCount >= 3) break;
            @autoreleasepool {
                NSDictionary *pick = [picked objectAtIndex:idx];
                PPLiveRoomItem *room = [pick objectForKey:@"room"];
                NSInteger pickedQN = [[pick objectForKey:@"qn"] integerValue];
                [proxy invalidateAll];
                readyFlag = NO;
                errorFlag = NO;
                playerErrorText = @"";
                CFAbsoluteTime tEnter = CFAbsoluteTimeGetCurrent();
                PPLivePlayInfo *info = [api playInfoForRoom:room.roomId platform:@"web" qn:pickedQN error:NULL];
                PPLiveStreamEndpoint *ts = [info endpointWithProtocol:@"http_hls" format:@"ts" codec:@"avc"];
                CFAbsoluteTime tPlayinfo = CFAbsoluteTimeGetCurrent();
                if (info.apiCode != 0 || info.liveStatus != 1 || ts == nil || [ts.urls count] == 0) {
                    PPLiveLog(@"LIVE_POC_ROOM_SKIP idx=%lu room=%lld code=%ld live=%ld", (unsigned long)(idx + 1), room.roomId, (long)info.apiCode, (long)info.liveStatus);
                    continue;
                }
                NSDictionary *session = [proxy registerUpstreamPlaylistURL:[ts.urls objectAtIndex:0]
                                                                  headers:@{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"}
                                                                   roomId:[NSString stringWithFormat:@"%lld", room.roomId]];
                NSString *token = [session objectForKey:@"token"];
                NSString *localURL = [session objectForKey:@"localURL"];
                if ([token length] == 0 || [localURL length] == 0) {
                    PPLiveLog(@"LIVE_POC_ROOM_SKIP idx=%lu room=%lld reason=proxy_register_failed err=%@", (unsigned long)(idx + 1), room.roomId, [proxy lastError] ?: @"-");
                    continue;
                }
                playAttempts += 1;
                // Warm the CDN playlist path (DNS/TLS + edge) on the media
                // client before AVPlayer starts, mirroring the UI flow.
                CFAbsoluteTime warmStart = CFAbsoluteTimeGetCurrent();
                LNKResponse *warmResponse = nil;
                NSError *warmError = nil;
                NSDictionary *warmHeaders = @{@"User-Agent": PPAPIUserAgentWeb, @"Referer": @"https://live.bilibili.com/", @"Accept-Encoding": @"identity"};
                NSData *warmData = [[PPLiveAPI sharedAPI] fetchDataForURL:[ts.urls objectAtIndex:0] headers:warmHeaders timeout:12.0 response:&warmResponse error:&warmError];
                double warmMs = (CFAbsoluteTimeGetCurrent() - warmStart) * 1000.0;
                PPLiveLog(@"LIVE_POC_WARM idx=%lu room=%lld status=%ld bytes=%lu ms=%.0f error=%@", (unsigned long)(idx + 1), room.roomId, (long)(warmResponse != nil ? warmResponse.statusCode : -1), (unsigned long)[warmData length], warmMs, warmError != nil ? [warmError localizedDescription] : @"none");
                dispatch_sync(dispatch_get_main_queue(), ^{
                    [player prepareWithURL:[NSURL URLWithString:localURL] autoplay:YES mediaTag:[NSString stringWithFormat:@"live:%lld", room.roomId]];
                });
                CFAbsoluteTime waitStart = CFAbsoluteTimeGetCurrent();
                BOOL ready = NO;
                while ((CFAbsoluteTimeGetCurrent() - waitStart) < 25.0) {
                    if (readyFlag) { ready = YES; break; }
                    if (errorFlag) break;
                    [NSThread sleepForTimeInterval:0.1];
                }
                CFAbsoluteTime tReady = CFAbsoluteTimeGetCurrent();
                double playinfoMs = (tPlayinfo - tEnter) * 1000.0;
                double firstM3U8Ms = proxy.firstPlaylistAt > 0.0 ? (proxy.firstPlaylistAt - tEnter) * 1000.0 : -1.0;
                double firstTsMs = proxy.firstSegmentAt > 0.0 ? (proxy.firstSegmentAt - tEnter) * 1000.0 : -1.0;
                double readyMs = (tReady - tEnter) * 1000.0;
                NSString *playerErrorDetail = playerErrorText;
                if (errorFlag) {
                    NSError *itemError = player.player.currentItem.error;
                    if (itemError != nil) playerErrorDetail = [NSString stringWithFormat:@"%@ domain=%@ code=%ld underlying=%@", playerErrorText, itemError.domain, (long)itemError.code, [itemError.userInfo objectForKey:NSUnderlyingErrorKey] ?: @"-"];
                }
                PPLiveLog(@"LIVE_POC_STARTUP idx=%lu room=%lld qn=%ld ready=%d error=%d playinfo_ms=%.0f warm_ms=%.0f first_m3u8_ms=%.0f first_ts_ms=%.0f ready_ms=%.0f playlists=%lu segments=%lu failures=%lu active=%lu live=%ld err=%@",
                          (unsigned long)(idx + 1), room.roomId, (long)pickedQN, ready ? 1 : 0, errorFlag ? 1 : 0,
                          playinfoMs, warmMs, firstM3U8Ms, firstTsMs, readyMs,
                          (unsigned long)proxy.playlistRequestCount, (unsigned long)proxy.segmentRequestCount, (unsigned long)proxy.upstreamFailureCount,
                          (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], playerErrorDetail);
                if (ready) readyCount += 1;
                if (!ready) {
                    dispatch_sync(dispatch_get_main_queue(), ^{ [player stop]; });
                    [proxy invalidateToken:token];
                    CFAbsoluteTime failExit = CFAbsoluteTimeGetCurrent();
                    BOOL cleaned = NO;
                    while ((CFAbsoluteTimeGetCurrent() - failExit) < 8.0) {
                        if ([proxy activeConnectionCount] == 0 && [PPLiveProxyServer ppLiveConnections] == 0) { cleaned = YES; break; }
                        [NSThread sleepForTimeInterval:0.1];
                    }
                    if (cleaned) exitCleanCount += 1;
                    PPLiveLog(@"LIVE_POC_EXIT idx=%lu room=%lld ready=0 cleaned=%d wait_ms=%.0f active=%lu live=%ld map=%lu sessions=%lu", (unsigned long)(idx + 1), room.roomId, cleaned ? 1 : 0, (CFAbsoluteTimeGetCurrent() - failExit) * 1000.0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.sessionCount);
                    continue;
                }

                if (readyCount == 1) {
                    // 60 s continuous steady-state playback monitoring.
                    CFAbsoluteTime steadyStart = CFAbsoluteTimeGetCurrent();
                    steadyRSS0 = [PPProcessMetrics residentMegabytes];
                    steadyRSS20 = steadyRSS0;
                    steadyRSS40 = steadyRSS0;
                    steadyRSS60 = steadyRSS0;
                    steadyPeakRSS = steadyRSS0;
                    BOOL got20 = NO, got40 = NO;
                    NSTimeInterval lastTime = player.currentTime;
                    CFAbsoluteTime lastProgress = steadyStart;
                    BOOL inStall = NO;
                    while (YES) {
                        CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
                        double elapsed = now - steadyStart;
                        if (elapsed >= 60.0) break;
                        CFAbsoluteTime beforeWait = CFAbsoluteTimeGetCurrent();
                        dispatch_sync(dispatch_get_main_queue(), ^{ (void)0; });
                        double waitMs = (CFAbsoluteTimeGetCurrent() - beforeWait) * 1000.0;
                        if (waitMs > steadyMaxWait) steadyMaxWait = waitMs;
                        NSTimeInterval cur = player.currentTime;
                        double rss = [PPProcessMetrics residentMegabytes];
                        if (rss > steadyPeakRSS) steadyPeakRSS = rss;
                        if (!got20 && elapsed >= 20.0) { steadyRSS20 = rss; got20 = YES; }
                        if (!got40 && elapsed >= 40.0) { steadyRSS40 = rss; got40 = YES; }
                        if (elapsed >= 59.0) steadyRSS60 = rss;
                        if (fabs(cur - lastTime) > 0.25) {
                            lastTime = cur;
                            lastProgress = now;
                            if (inStall) {
                                inStall = NO;
                                steadyRecovered += 1;
                                PPLiveLog(@"LIVE_POC_STALL_RECOVERED elapsed=%.1f", elapsed);
                            }
                        } else if ((now - lastProgress) > 2.5 && !inStall) {
                            inStall = YES;
                            steadyStalls += 1;
                            PPLiveLog(@"LIVE_POC_STALL_DETECTED elapsed=%.1f rate=%.2f time=%.1f", elapsed, player.player.rate, cur);
                        }
                        steadySamples += 1;
                        if (errorFlag) { steadyHadError = YES; break; }
                        [NSThread sleepForTimeInterval:0.5];
                    }
                    if (inStall) steadyUnrecovered += 1;
                    double steadyDuration = CFAbsoluteTimeGetCurrent() - steadyStart;
                    if (!got20) steadyRSS20 = [PPProcessMetrics residentMegabytes];
                    if (!got40) steadyRSS40 = steadyRSS20;
                    if (steadyRSS60 <= 0.0) steadyRSS60 = [PPProcessMetrics residentMegabytes];
                    PPLiveLog(@"LIVE_POC_STEADY idx=%lu room=%lld duration_s=%.1f samples=%ld stalls=%ld recovered=%ld unrecovered=%ld max_main_wait_ms=%.1f rss0_mb=%.1f rss20_mb=%.1f rss40_mb=%.1f rss60_mb=%.1f peak_rss_mb=%.1f map_entries=%lu max_map_entries=%lu playlists=%lu segments=%lu bytes=%llu upstream_failures=%lu error=%d",
                              (unsigned long)(idx + 1), room.roomId, steadyDuration, (long)steadySamples, (long)steadyStalls, (long)steadyRecovered, (long)steadyUnrecovered,
                              steadyMaxWait, steadyRSS0, steadyRSS20, steadyRSS40, steadyRSS60, steadyPeakRSS,
                              (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.maxMapEntryCount,
                              (unsigned long)proxy.playlistRequestCount, (unsigned long)proxy.segmentRequestCount,
                              proxy.bytesForwarded, (unsigned long)proxy.upstreamFailureCount, steadyHadError ? 1 : 0);
                } else {
                    // Rooms 2 and 3: switch in place, verify new room is actually advancing.
                    CFAbsoluteTime switchStart = CFAbsoluteTimeGetCurrent();
                    NSTimeInterval t0 = player.currentTime;
                    BOOL moved = NO;
                    while ((CFAbsoluteTimeGetCurrent() - switchStart) < 8.0) {
                        if (fabs(player.currentTime - t0) > 0.5) moved = YES;
                        if (errorFlag) break;
                        [NSThread sleepForTimeInterval:0.25];
                    }
                    if (moved) switchMovedCount += 1;
                    PPLiveLog(@"LIVE_POC_SWITCH idx=%lu room=%lld moved=%d elapsed_s=%.1f rate=%.2f error=%d active=%lu live=%ld map=%lu",
                              (unsigned long)(idx + 1), room.roomId, moved ? 1 : 0, CFAbsoluteTimeGetCurrent() - switchStart, player.player.rate, errorFlag ? 1 : 0,
                              (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount);
                }

                // Leave the room: stop AVPlayer first, then invalidate the session and wait for full reclaim.
                CFAbsoluteTime exitStart = CFAbsoluteTimeGetCurrent();
                dispatch_sync(dispatch_get_main_queue(), ^{ [player stop]; });
                [proxy invalidateToken:token];
                BOOL cleaned = NO;
                while ((CFAbsoluteTimeGetCurrent() - exitStart) < 8.0) {
                    if ([proxy activeConnectionCount] == 0 && [PPLiveProxyServer ppLiveConnections] == 0) { cleaned = YES; break; }
                    [NSThread sleepForTimeInterval:0.1];
                }
                if (cleaned) exitCleanCount += 1;
                PPLiveLog(@"LIVE_POC_EXIT idx=%lu room=%lld cleaned=%d wait_ms=%.0f active=%lu live=%ld map=%lu sessions=%lu",
                          (unsigned long)(idx + 1), room.roomId, cleaned ? 1 : 0, (CFAbsoluteTimeGetCurrent() - exitStart) * 1000.0,
                          (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.sessionCount);
            }
        }
    } @catch (NSException *exception) {
        PPLiveLog(@"LIVE_POC_EXCEPTION %@ %@", [exception name], [exception reason]);
        [runner check:@"live_poc_uncaught_exception" condition:NO detail:[NSString stringWithFormat:@"%@ %@", [exception name], [exception reason]]];
    } @finally {
        dispatch_sync(dispatch_get_main_queue(), ^{
            [player stop];
            [player detachPlayerLayer];
            player.readyHandler = nil;
            player.errorHandler = nil;
            if (host != nil) [host removeFromSuperview];
        });
        [proxy invalidateAll];
        CFAbsoluteTime finalStart = CFAbsoluteTimeGetCurrent();
        while ((CFAbsoluteTimeGetCurrent() - finalStart) < 5.0) {
            if ([proxy activeConnectionCount] == 0 && [PPLiveProxyServer ppLiveConnections] == 0) break;
            [NSThread sleepForTimeInterval:0.1];
        }
    }

    unsigned long long vodDiskAfter = [[PPVideoAccelCache sharedCache] onDiskUsageBytes];
    BOOL finalZero = ([proxy activeConnectionCount] == 0 && [PPLiveProxyServer ppLiveConnections] == 0 && proxy.currentMapEntryCount == 0 && [[PPVideoProxyServer sharedServer] activeConnectionCount] == 0);
    double rssDelta = steadyRSS60 - steadyRSS0;
    double rssTailDelta = steadyRSS60 - steadyRSS40;
    PPLiveLog(@"LIVE_POC_SUMMARY ready=%ld/3 switched_play=%ld/2 exits_clean=%ld/3 stalls=%ld recovered=%ld unrecovered=%ld samples=%ld max_main_wait_ms=%.1f rss=[%.1f@0s,%.1f@20s,%.1f@40s,%.1f@60s] peak=%.1f delta=%.1f tail_delta=%.1f map_entries=%lu max_map=%lu final_active=%lu final_live=%ld final_map=%lu vod_disk_before=%llu vod_disk_after=%llu",
              (long)readyCount, (long)switchMovedCount, (long)exitCleanCount, (long)steadyStalls, (long)steadyRecovered, (long)steadyUnrecovered, (long)steadySamples,
              steadyMaxWait, steadyRSS0, steadyRSS20, steadyRSS40, steadyRSS60, steadyPeakRSS, rssDelta, rssTailDelta,
              (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.maxMapEntryCount,
              (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, vodDiskBefore, vodDiskAfter);
    [runner check:@"live_poc_three_rooms_ready" condition:(readyCount == 3) detail:[NSString stringWithFormat:@"ready=%ld/3", (long)readyCount]];
    [runner check:@"live_poc_room_switches_play" condition:(switchMovedCount == 2) detail:[NSString stringWithFormat:@"switch_play=%ld/2", (long)switchMovedCount]];
    [runner check:@"live_poc_60s_no_unrecovered_stall" condition:(steadyUnrecovered == 0 && steadySamples >= 100 && !steadyHadError) detail:[NSString stringWithFormat:@"samples=%ld stalls=%ld recovered=%ld unrecovered=%ld player_error=%d", (long)steadySamples, (long)steadyStalls, (long)steadyRecovered, (long)steadyUnrecovered, steadyHadError ? 1 : 0]];
    [runner check:@"live_poc_main_thread_wait_le_16ms" condition:(steadyMaxWait <= 16.0) detail:[NSString stringWithFormat:@"max_main_wait_ms=%.1f", steadyMaxWait]];
    [runner check:@"live_poc_rss_curve_flat" condition:(rssDelta <= 12.0 && rssTailDelta <= 8.0) detail:[NSString stringWithFormat:@"rss0=%.1f rss20=%.1f rss40=%.1f rss60=%.1f delta=%.1f tail_delta=%.1f peak=%.1f", steadyRSS0, steadyRSS20, steadyRSS40, steadyRSS60, rssDelta, rssTailDelta, steadyPeakRSS]];
    [runner check:@"live_poc_map_window_bounded" condition:(proxy.maxMapEntryCount > 0 && proxy.maxMapEntryCount <= 64) detail:[NSString stringWithFormat:@"max_map_entries=%lu current=%lu", (unsigned long)proxy.maxMapEntryCount, (unsigned long)proxy.currentMapEntryCount]];
    [runner check:@"live_poc_exit_reclaims_zero" condition:(exitCleanCount == playAttempts && finalZero) detail:[NSString stringWithFormat:@"exits_clean=%ld/%ld active=%lu live=%ld map=%lu sessions=%lu vod_proxy_active=%lu", (long)exitCleanCount, (long)playAttempts, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.sessionCount, (unsigned long)[[PPVideoProxyServer sharedServer] activeConnectionCount]]];
    [runner check:@"live_poc_no_vod_disk_cache_write" condition:(vodDiskBefore == vodDiskAfter) detail:[NSString stringWithFormat:@"vod_disk_before=%llu vod_disk_after=%llu", vodDiskBefore, vodDiskAfter]];
    PPLiveLog(@"=== LIVE POC done ===");
}

#pragma mark - Stage 3: live_ui

- (void)runLiveUIModeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPLiveLog(@"=== LIVE UI start ===");
    PPLiveProxyServer *proxy = [PPLiveProxyServer sharedServer];
    __block PPRootTabBarController *root = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
        if (root != nil) {
            for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
        }
    });
    [runner check:@"live_ui_root" condition:root != nil detail:@"root tab bar"];
    if (root == nil) return;
    UINavigationController *homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
    PPHomeViewController *home = (PPHomeViewController *)[homeNav.viewControllers objectAtIndex:0];
    dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:4]; });
    BOOL loaded = [self waitUntil:^BOOL{ return (home.currentChannel == 4 && home.liveRoomCount > 0); } timeout:30.0];
    [runner check:@"live_ui_list_loaded" condition:loaded detail:[NSString stringWithFormat:@"live_rooms=%ld", (long)home.liveRoomCount]];
    if (!loaded) return;
    [NSThread sleepForTimeInterval:2.2];
    PPLiveSaveScreen(@"30_live_list");
    __block BOOL listOK = NO;
    __block NSString *listDetail = @"";
    __block long long firstRoomId = 0;
    __block NSString *firstRoomTitle = @"";
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [home valueForKey:@"_tableView"];
        NSInteger rows = [home tableView:tv numberOfRowsInSection:0];
        UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        NSArray *liveItems = [home valueForKey:@"_liveItems"];
        PPLiveRoomItem *first = [liveItems count] > 0 ? [liveItems objectAtIndex:0] : nil;
        firstRoomId = first.roomId;
        firstRoomTitle = [first.title copy] ?: @"";
        UILabel *title = [cell valueForKey:@"_titleLabel"];
        UILabel *owner = [cell valueForKey:@"_ownerLabel"];
        UILabel *meta = [cell valueForKey:@"_metaLabel"];
        UIView *cover = [cell valueForKey:@"_cover"];
        CGFloat rowH = [home tableView:tv heightForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        listOK = (rows > 0 && rows == home.liveRoomCount && [cell isKindOfClass:[PPLiveRoomCell class]] && [title.text length] > 0 && [owner.text length] > 0 && [meta.text length] > 0 && cover != nil && tv.hidden == NO && !home.isShowingLivePlaceholder && fabs(rowH - 100.0) < 0.1);
        listDetail = [NSString stringWithFormat:@"rows=%ld rowH=%.0f title=%@ owner=%@ meta=%@ placeholder=%d", (long)rows, rowH, title.text ?: @"-", owner.text ?: @"-", meta.text ?: @"-", home.isShowingLivePlaceholder ? 1 : 0];
    });
    [runner check:@"live_ui_list_card_layout" condition:listOK detail:listDetail];
    PPLiveLog(@"LIVE_UI_LIST %@ first_room=%lld first_title=%@", listDetail, firstRoomId, firstRoomTitle);

    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [home valueForKey:@"_tableView"];
        [home tableView:tv didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
    });
    BOOL pushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
    PPLivePlayerViewController *live = pushed ? (PPLivePlayerViewController *)homeNav.topViewController : nil;
    BOOL ready = pushed ? [self waitUntil:^BOOL{ return ([[live valueForKey:@"_ready"] boolValue] == YES); } timeout:30.0] : NO;
    if (pushed && !ready) {
        PPLiveLog(@"LIVE_UI_PLAYER_RETRY room=%@ after transient first attempt", [live valueForKey:@"_roomId"]);
        dispatch_sync(dispatch_get_main_queue(), ^{ [live beginPlayback]; });
        ready = [self waitUntil:^BOOL{ return ([[live valueForKey:@"_ready"] boolValue] == YES); } timeout:35.0];
    }
    [runner check:@"live_ui_player_pushed_and_ready" condition:(pushed && ready) detail:[NSString stringWithFormat:@"pushed=%d ready=%d", pushed ? 1 : 0, ready ? 1 : 0]];
    if (pushed && !ready) {
        PPLiveSaveScreen(@"33_live_ui_not_ready_debug");
        PPLiveLog(@"LIVE_UI_NOT_READY window=%d containerWindow=%d errorFlag=%@", live.view.window != nil ? 1 : 0, [[live valueForKey:@"_playerContainer"] window] != nil ? 1 : 0, [live valueForKey:@"_ready"]);
    }
    if (pushed && ready) {
        [NSThread sleepForTimeInterval:2.5];
        PPLiveSaveScreen(@"31_live_playing_portrait");
        __block BOOL playerOK = NO;
        __block NSString *playerDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *pc = [live valueForKey:@"_playerContainer"];
            UIButton *back = [live valueForKey:@"_backButton"];
            UIButton *quality = [live valueForKey:@"_qualityButton"];
            UIButton *pause = [live valueForKey:@"_playPauseButton"];
            UIButton *reconnect = [live valueForKey:@"_reconnectButton"];
            UIButton *fs = [live valueForKey:@"_fullscreenButton"];
            UIImageView *top = [live valueForKey:@"_scrimTop"];
            UIImageView *bottom = [live valueForKey:@"_scrimBottom"];
            UILabel *title = [live valueForKey:@"_titleLabel"];
            UILabel *owner = [live valueForKey:@"_ownerLabel"];
            UILabel *status = [live valueForKey:@"_statusLabel"];
            NSArray *buttons = @[back, quality, pause, reconnect, fs];
            BOOL sizesOK = YES;
            for (UIButton *b in buttons) if (b == nil || b.bounds.size.height < 44.0 || b.bounds.size.width < 44.0) sizesOK = NO;
            playerOK = (pc != nil && fabs(pc.frame.size.height - floor(pc.frame.size.width * 9.0 / 16.0)) < 0.6 && sizesOK && top.image != nil && bottom.image != nil && [title.text length] > 0 && [owner.text length] > 0 && [status.text rangeOfString:@"直播中"].location != NSNotFound && !live.isFullscreenMode);
            playerDetail = [NSString stringWithFormat:@"video=%.0fx%.0f buttons44=%d quality=%@ qns=%lu title=%@ status=%@", pc.frame.size.width, pc.frame.size.height, sizesOK ? 1 : 0, live.displayedQualityLabel, (unsigned long)[[live valueForKey:@"_availableQNs"] count], title.text ?: @"-", status.text ?: @"-"];
        });
        [runner check:@"live_ui_player_portrait_layout" condition:playerOK detail:playerDetail];
        PPLiveLog(@"LIVE_UI_PLAYER %@", playerDetail);

        __block NSInteger qnBefore = live.selectedQN;
        __block NSUInteger qnCount = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{ qnCount = [[live valueForKey:@"_availableQNs"] count]; });
        if (qnCount > 1) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIButton *qb = [live valueForKey:@"_qualityButton"];
                [qb sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            BOOL switched = [self waitUntil:^BOOL{ return (live.selectedQN != qnBefore && [[live valueForKey:@"_ready"] boolValue] == YES); } timeout:30.0];
            PPLiveLog(@"LIVE_UI_QUALITY before_qn=%ld after_qn=%ld label=%@ ready=%d qns=%lu", (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel, switched ? 1 : 0, (unsigned long)qnCount);
            [runner check:@"live_ui_quality_cycles_available_ts_qn" condition:(switched && live.selectedQN != qnBefore) detail:[NSString stringWithFormat:@"%ld -> %ld (%@), available=%lu", (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel, (unsigned long)qnCount]];
            [NSThread sleepForTimeInterval:2.0];
            PPLiveSaveScreen(@"31b_live_playing_quality_switched");
        } else {
            PPLiveLog(@"LIVE_UI_QUALITY single_qn=%ld label=%@", (long)qnBefore, live.displayedQualityLabel);
            [runner check:@"live_ui_quality_cycles_available_ts_qn" condition:(qnCount == 1) detail:@"single available ts+avc tier"];
        }

        dispatch_sync(dispatch_get_main_queue(), ^{
            UIButton *fb = [live valueForKey:@"_fullscreenButton"];
            [fb sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        [NSThread sleepForTimeInterval:1.8];
        __block BOOL fsOK = NO;
        __block NSString *fsDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *pc = [live valueForKey:@"_playerContainer"];
            UIView *overlay = [live valueForKey:@"_fullscreenOverlay"];
            fsOK = (live.isFullscreenMode && [[UIApplication sharedApplication] isStatusBarHidden] && pc.bounds.size.width == 480.0 && pc.bounds.size.height == 320.0 && overlay != nil && overlay.superview != nil);
            fsDetail = [NSString stringWithFormat:@"fullscreen=%d statusHidden=%d bounds=%.0fx%.0f overlay=%d", live.isFullscreenMode ? 1 : 0, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0, pc.bounds.size.width, pc.bounds.size.height, overlay != nil ? 1 : 0];
        });
        PPLiveSaveRotatedLandscapeScreen(@"32_live_fullscreen_landscape");
        [runner check:@"live_ui_fullscreen_rotated_480x320" condition:fsOK detail:fsDetail];
        PPLiveLog(@"LIVE_UI_FULLSCREEN %@", fsDetail);
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIButton *fb = [live valueForKey:@"_fullscreenButton"];
            [fb sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        [NSThread sleepForTimeInterval:0.6];
        __block BOOL exitOK = NO;
        __block NSString *exitDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *pc = [live valueForKey:@"_playerContainer"];
            exitOK = (!live.isFullscreenMode && ![[UIApplication sharedApplication] isStatusBarHidden] && fabs(pc.frame.size.width - 320.0) < 0.6 && fabs(pc.frame.size.height - 180.0) < 0.6);
            exitDetail = [NSString stringWithFormat:@"fullscreen=%d statusHidden=%d frame=%.0fx%.0f", live.isFullscreenMode ? 1 : 0, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0, pc.frame.size.width, pc.frame.size.height];
        });
        [runner check:@"live_ui_fullscreen_exit_restores" condition:exitOK detail:exitDetail];

        // Entering background must stop the stream and release every loopback
        // connection; becoming active again resumes the same room.
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        });
        BOOL bgStopped = [self waitUntil:^BOOL{ return ([[live valueForKey:@"_ready"] boolValue] == NO && proxy.activeConnectionCount == 0 && [PPLiveProxyServer ppLiveConnections] == 0 && proxy.currentMapEntryCount == 0); } timeout:6.0];
        PPLiveLog(@"LIVE_UI_BACKGROUND stopped=%d active=%lu live=%ld map=%lu ready=%d wants=%d", bgStopped ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, [[live valueForKey:@"_ready"] boolValue] ? 1 : 0, [[live valueForKey:@"_wantsPlayback"] boolValue] ? 1 : 0);
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidBecomeActiveNotification object:nil];
        });
        BOOL fgResumed = [self waitUntil:^BOOL{ return ([[live valueForKey:@"_ready"] boolValue] == YES); } timeout:30.0];
        [runner check:@"live_ui_background_stops_foreground_resumes" condition:(bgStopped && fgResumed) detail:[NSString stringWithFormat:@"bg_stopped=%d fg_ready=%d active=%lu live=%ld map=%lu", bgStopped ? 1 : 0, fgResumed ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount]];
        PPLiveLog(@"LIVE_UI_FOREGROUND resumed=%d active=%lu live=%ld", fgResumed ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections]);

        dispatch_sync(dispatch_get_main_queue(), ^{
            UIButton *bb = [live valueForKey:@"_backButton"];
            [bb sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        BOOL popped = [self waitUntil:^BOOL{ return ![homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        CFAbsoluteTime exitStart = CFAbsoluteTimeGetCurrent();
        BOOL reclaimed = NO;
        while ((CFAbsoluteTimeGetCurrent() - exitStart) < 8.0) {
            if (proxy.activeConnectionCount == 0 && [PPLiveProxyServer ppLiveConnections] == 0 && proxy.currentMapEntryCount == 0) { reclaimed = YES; break; }
            [NSThread sleepForTimeInterval:0.1];
        }
        [runner check:@"live_ui_back_reclaims_proxy" condition:(popped && reclaimed) detail:[NSString stringWithFormat:@"popped=%d active=%lu live=%ld map=%lu sessions=%lu vod_active=%lu", popped ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount, (unsigned long)proxy.sessionCount, (unsigned long)[[PPVideoProxyServer sharedServer] activeConnectionCount]]];
        PPLiveLog(@"LIVE_UI_BACK popped=%d reclaimed=%d active=%lu live=%ld map=%lu", popped ? 1 : 0, reclaimed ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount);
    }

    if (firstRoomId > 0) {
        // Let the animated back transition finish before injecting a deep link.
        [NSThread sleepForTimeInterval:1.2];
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"piliplus://live/%lld", firstRoomId]];
            [root handleDeepLinkURL:url];
        });
        BOOL linkPushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        PPLivePlayerViewController *live2 = linkPushed ? (PPLivePlayerViewController *)homeNav.topViewController : nil;
        BOOL linkReady = linkPushed ? [self waitUntil:^BOOL{ return ([[live2 valueForKey:@"_ready"] boolValue] == YES); } timeout:30.0] : NO;
        __block long long linkedRoomId = 0;
        if (linkPushed) dispatch_sync(dispatch_get_main_queue(), ^{ linkedRoomId = [[live2 valueForKey:@"_roomId"] longLongValue]; });
        [runner check:@"live_ui_deeplink_room_plays" condition:(linkPushed && linkReady && linkedRoomId == firstRoomId) detail:[NSString stringWithFormat:@"pushed=%d ready=%d room=%lld expected=%lld", linkPushed ? 1 : 0, linkReady ? 1 : 0, linkedRoomId, firstRoomId]];
        PPLiveLog(@"LIVE_UI_DEEPLINK pushed=%d ready=%d room=%lld", linkPushed ? 1 : 0, linkReady ? 1 : 0, linkedRoomId);
        if (linkPushed) {
            [NSThread sleepForTimeInterval:0.8];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
            [self waitUntil:^BOOL{ return (proxy.activeConnectionCount == 0 && [PPLiveProxyServer ppLiveConnections] == 0); } timeout:8.0];
        }
    }
    dispatch_sync(dispatch_get_main_queue(), ^{
        [home selectChannel:0];
        root.selectedIndex = 0;
    });
    PPLiveLog(@"=== LIVE UI done ===");
}

@end

#endif
