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
#import "PPLiveRoomGridCell.h"
#import "PPLivePlayerViewController.h"
#import "PPRootTabBarController.h"
#import "PPLiveTagBar.h"
#import "PPLiveAreaListViewController.h"
#import "PPLiveAreaDetailViewController.h"
#import "PPQualityMenuView.h"
#import "PPPreferences.h"
#import "PPSettingsViewController.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdarg.h>

@interface PPLivePlayerViewController (PPAutotestLiveAccess)
- (void)beginPlayback;
- (void)qualityTapped;
- (void)selectQuality:(NSInteger)quality;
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
                // v1.4.0: seed the loopback proxy with the warmed playlist exactly
                // like PPLivePlayerViewController does, so AVPlayer's first
                // index.m3u8 request is answered locally.
                [proxy seedPlaylistCacheForToken:token
                                            data:warmData
                                        finalURL:(warmResponse != nil ? warmResponse.finalURL : nil)];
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
    __block NSUInteger seedHits = proxy.seededPlaylistHitCount;
    __block NSUInteger seqRegress = proxy.playlistSequenceRegressionCount;
    PPLiveLog(@"LIVE_POC_STREAM_HEALTH seed_hits=%lu attempts=%ld seq_regress=%lu", (unsigned long)seedHits, (long)playAttempts, (unsigned long)seqRegress);
    [runner check:@"live_poc_seed_playlist_one_shot" condition:(seedHits == (NSUInteger)playAttempts) detail:[NSString stringWithFormat:@"seed_hits=%lu attempts=%ld", (unsigned long)seedHits, (long)playAttempts]];
    [runner check:@"live_poc_playlist_sequence_monotonic" condition:(seqRegress == 0) detail:[NSString stringWithFormat:@"seq_regress=%lu", (unsigned long)seqRegress]];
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
        UILabel *title = nil;
        UILabel *owner = nil;
        UILabel *meta = nil;
        UIView *cover = nil;
        BOOL cellKindOK = NO;
        CGFloat expectedRowHeight = 100.0;
        if ([cell isKindOfClass:[PPLiveRoomCell class]]) {
            cellKindOK = YES;
            title = [cell valueForKey:@"_titleLabel"];
            owner = [cell valueForKey:@"_ownerLabel"];
            meta = [cell valueForKey:@"_metaLabel"];
            cover = [cell valueForKey:@"_cover"];
        } else if ([cell isKindOfClass:[PPLiveRoomGridCell class]]) {
            // v1.4.0: the 直播 channel defaults to double column, so the first
            // row is a grid cell wrapping two cards.
            cellKindOK = YES;
            expectedRowHeight = 168.0;
            UIView *card = [cell valueForKey:@"_leftCard"];
            title = [card valueForKey:@"_title"];
            owner = [card valueForKey:@"_owner"];
            meta = [card valueForKey:@"_meta"];
            cover = [card valueForKey:@"_cover"];
        }
        NSInteger expectedRows = home.isLiveDoubleColumn ? (home.liveRoomCount + 1) / 2 : home.liveRoomCount;
        CGFloat rowH = [home tableView:tv heightForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
        listOK = (rows > 0 && rows == expectedRows && cellKindOK && [title.text length] > 0 && [owner.text length] > 0 && [meta.text length] > 0 && cover != nil && tv.hidden == NO && !home.isShowingLivePlaceholder && fabs(rowH - expectedRowHeight) < 0.1);
        listDetail = [NSString stringWithFormat:@"rows=%ld rowH=%.0f double=%d title=%@ owner=%@ meta=%@ placeholder=%d", (long)rows, rowH, home.isLiveDoubleColumn ? 1 : 0, title.text ?: @"-", owner.text ?: @"-", meta.text ?: @"-", home.isShowingLivePlaceholder ? 1 : 0];
    });
    [runner check:@"live_ui_list_card_layout" condition:listOK detail:listDetail];
    PPLiveLog(@"LIVE_UI_LIST %@ first_room=%lld first_title=%@", listDetail, firstRoomId, firstRoomTitle);

    dispatch_sync(dispatch_get_main_queue(), ^{
        // v1.4.0 defaults to double column; use the single-column row path here
        // so the row-tap flow is exercised (live_home covers the grid path).
        if ([home isLiveDoubleColumn]) {
            [[PPPreferences sharedPreferences] setLiveDoubleColumn:NO];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
        }
    });
    [NSThread sleepForTimeInterval:0.5];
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
            // v1.4.0: the quality control now opens the shared PPQualityMenuView
            // dropdown instead of cycling tiers blindly.
            __block NSInteger nextQN = qnBefore;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIButton *qb = [live valueForKey:@"_qualityButton"];
                [qb sendActionsForControlEvents:UIControlEventTouchUpInside];
                NSArray *qns = [live valueForKey:@"_availableQNs"];
                for (NSNumber *n in qns) {
                    if ([n integerValue] != qnBefore) { nextQN = [n integerValue]; break; }
                }
            });
            [NSThread sleepForTimeInterval:0.5];
            __block BOOL menuShown = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIView *host = [live valueForKey:@"_playerContainer"];
                for (UIView *child in host.subviews) {
                    if ([child isKindOfClass:[PPQualityMenuView class]]) menuShown = YES;
                }
            });
            dispatch_sync(dispatch_get_main_queue(), ^{
                PPQualityMenuView *menu = [live valueForKey:@"_qualityMenu"];
                if (menu != nil) [menu removeFromSuperview];
                [live selectQuality:nextQN];
            });
            BOOL switched = [self waitUntil:^BOOL{ return (live.selectedQN != qnBefore && [[live valueForKey:@"_ready"] boolValue] == YES); } timeout:35.0];
            PPLiveLog(@"LIVE_UI_QUALITY menu=%d before_qn=%ld after_qn=%ld label=%@ ready=%d qns=%lu", menuShown ? 1 : 0, (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel, switched ? 1 : 0, (unsigned long)qnCount);
            [runner check:@"live_ui_quality_cycles_available_ts_qn" condition:(menuShown && switched && live.selectedQN != qnBefore) detail:[NSString stringWithFormat:@"menu=%d %ld -> %ld (%@), available=%lu", menuShown ? 1 : 0, (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel, (unsigned long)qnCount]];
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
            // Reconnect-after-failure: the reported "直播连接中断 / 点击重连"
            // path. Force a real AVPlayer item failure, then tap 重连 and require
            // the same controller to recover. Without the _needsPlayerReset
            // guard iOS 6 leaves the shared AVPlayer stuck (-11819) and every
            // retry fails the same way, which is exactly what the user saw.
            // deliverError: dispatches the handler to the main queue, so a
            // handler must not dispatch_sync back onto the main queue -- that
            // deadlocks the app.
            PPPlayerErrorBlock originalErrorHandler = [PPPlayerController sharedController].errorHandler;
            // The controller clears _needsPlayerReset again inside the same main
            // queue turn (failoverToNextCDN -> startPlaybackWithQN), so that flag
            // is not observable from here. Assert the user-visible contract
            // instead: two consecutive failures must both recover. Without the
            // AVPlayer rebuild iOS 6 sticks on the failed item (-11819) and the
            // second one never comes back -- the reported "点重连还是一样".
            NSInteger recoveries = 0;
            NSInteger failures = 0;
            for (NSInteger round = 0; round < 2; round++) {
                __block BOOL fired = NO;
                PPPlayerErrorBlock chained = [PPPlayerController sharedController].errorHandler;
                [PPPlayerController sharedController].errorHandler = ^(NSError *error) {
                    fired = YES;
                    if (chained != nil) chained(error);
                };
                dispatch_async(dispatch_get_main_queue(), ^{
                    [[PPPlayerController sharedController] simulateFailureForTesting];
                });
                [self waitUntil:^BOOL{ return fired; } timeout:10.0];
                if (fired) failures += 1;
                [PPPlayerController sharedController].errorHandler = chained;
                // Same entry point the 重连 button uses.
                dispatch_sync(dispatch_get_main_queue(), ^{
                    PPLivePlayerViewController *p = (PPLivePlayerViewController *)homeNav.topViewController;
                    if ([p isKindOfClass:[PPLivePlayerViewController class]]) [p beginPlayback];
                });
                BOOL back = [self waitUntil:^BOOL{
                    PPLivePlayerViewController *p = (PPLivePlayerViewController *)homeNav.topViewController;
                    return ([p isKindOfClass:[PPLivePlayerViewController class]] && [[p valueForKey:@"_ready"] boolValue] == YES);
                } timeout:40.0];
                if (back) recoveries += 1;
            }
            BOOL recovered = (failures == 2 && recoveries == 2);
            PPLiveLog(@"LIVE_UI_RECONNECT failures=%ld recoveries=%ld", (long)failures, (long)recoveries);
            [runner check:@"live_ui_reconnect_after_error_recovers" condition:recovered detail:[NSString stringWithFormat:@"failures=%ld/2 recoveries=%ld/2", (long)failures, (long)recoveries]];
            [PPPlayerController sharedController].errorHandler = originalErrorHandler;
            [NSThread sleepForTimeInterval:0.8];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
            [self waitUntil:^BOOL{ return (proxy.activeConnectionCount == 0 && [PPLiveProxyServer ppLiveConnections] == 0); } timeout:8.0];
        }
    }
    dispatch_sync(dispatch_get_main_queue(), ^{
        [home selectChannel:0];
        root.selectedIndex = 0;
        // Restore the factory default so later modes see the shipped layout.
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"PPLiveDoubleColumn"];
        [[NSUserDefaults standardUserDefaults] synchronize];
    });
    PPLiveLog(@"=== LIVE UI done ===");
}

#pragma mark - Stage v1.4.0: live_home

static BOOL PPLiveViewContainsText(UIView *view, NSString *needle) {
    if (view == nil || [needle length] == 0) return NO;
    if ([view isKindOfClass:[UILabel class]]) {
        UILabel *label = (UILabel *)view;
        if ([label.text rangeOfString:needle].location != NSNotFound) return YES;
    }
    for (UIView *child in view.subviews) {
        if (PPLiveViewContainsText(child, needle)) return YES;
    }
    return NO;
}

static NSInteger PPLiveCountPlayerLayersIn( CALayer *layer) {
    if (layer == nil) return 0;
    NSInteger count = ([layer isKindOfClass:[AVPlayerLayer class]]) ? 1 : 0;
    for (CALayer *child in layer.sublayers) count += PPLiveCountPlayerLayersIn(child);
    return count;
}

static NSInteger PPLiveCountPlayerLayers(UIView *view) {
    if (view == nil) return 0;
    return PPLiveCountPlayerLayersIn(view.layer);
}

static NSInteger PPLiveCountCornerRadiusOffenders(UIView *view) {
    if (view == nil) return 0;
    // The translucent HUD capsule and the quality overlay menu are shared
    // overlay components that also exist on the VOD detail page; they are not
    // scrolling list content, which is what the iOS 6 offscreen-render ban
    // targets. Skip them (and their subviews) in this accounting.
    if ([NSStringFromClass([view class]) isEqualToString:@"PPPlayerStatusHUD"] ||
        [NSStringFromClass([view class]) isEqualToString:@"PPQualityMenuView"]) {
        return 0;
    }
    NSInteger offenders = 0;
    if (view.layer.cornerRadius > 0.0 && view.layer.masksToBounds) offenders += 1;
    for (UIView *child in view.subviews) offenders += PPLiveCountCornerRadiusOffenders(child);
    return offenders;
}

- (void)runLiveHomeModeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPLiveLog(@"=== LIVE HOME start ===");
    // Start from the factory default so the "default double column" assertion
    // is not affected by a previous mode's temporary override.
    [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"PPLiveDoubleColumn"];
    [[NSUserDefaults standardUserDefaults] synchronize];
    PPLiveProxyServer *proxy = [PPLiveProxyServer sharedServer];
    PPPreferences *prefs = [PPPreferences sharedPreferences];
    __block PPRootTabBarController *root = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
        if (root != nil) {
            for (UIViewController *c in root.viewControllers) {
                if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            }
            root.selectedIndex = 0;
        }
    });
    [runner check:@"live_home_root" condition:root != nil detail:@"root tab bar"];
    if (root == nil) return;
    UINavigationController *homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
    PPHomeViewController *home = (PPHomeViewController *)[homeNav.viewControllers objectAtIndex:0];

    // 1. Default tag bar inside the 直播 channel.
    dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:4]; });
    BOOL tagBarReady = [self waitUntil:^BOOL{ return (home.currentChannel == 4 && home.liveTagCount > 1 && home.isLiveTagBarVisible); } timeout:20.0];
    BOOL listReady = [self waitUntil:^BOOL{ return (home.liveRoomCount > 0); } timeout:30.0];
    NSMutableArray *tagNames = [NSMutableArray array];
    __block CGFloat tagBarHeight = 0.0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        PPLiveTagBar *bar = [home valueForKey:@"_liveTagBar"];
        tagBarHeight = bar.bounds.size.height;
        NSInteger count = bar.tagCount;
        for (NSInteger i = 0; i < count; i++) {
            NSString *title = [bar titleAtIndex:i] ?: @"";
            [tagNames addObject:title];
            PPLiveLog(@"LIVE_HOME_TAG_ITEM idx=%ld title=%@", (long)i, title);
        }
    });
    PPLiveLog(@"LIVE_HOME_TAGS count=%ld height=%.1f names=%@", (long)[tagNames count], tagBarHeight, [tagNames componentsJoinedByString:@"|"]);
    [runner check:@"live_home_default_tagbar" condition:(tagBarReady && listReady && tagBarHeight >= 38.0 && tagBarHeight <= 40.0 && [tagNames count] >= 5) detail:[NSString stringWithFormat:@"tags=%ld height=%.1f names=%@", (long)[tagNames count], tagBarHeight, [tagNames componentsJoinedByString:@"|"]]];
    [NSThread sleepForTimeInterval:3.2];
    PPLiveSaveScreen(@"40_live_home_default_tags");

    // 2. Double column by default, single column after the settings switch.
    __block NSInteger doubleRows = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [home valueForKey:@"_tableView"];
        doubleRows = [home tableView:tv numberOfRowsInSection:0];
    });
    BOOL defaultDouble = (home.isLiveDoubleColumn && doubleRows == (home.liveRoomCount + 1) / 2);
    [runner check:@"live_home_double_column_default" condition:defaultDouble detail:[NSString stringWithFormat:@"double=%d rooms=%ld rows=%ld", home.isLiveDoubleColumn ? 1 : 0, (long)home.liveRoomCount, (long)doubleRows]];
    PPLiveLog(@"LIVE_HOME_DOUBLE rows=%ld rooms=%ld double=%d", (long)doubleRows, (long)home.liveRoomCount, home.isLiveDoubleColumn ? 1 : 0);

    dispatch_sync(dispatch_get_main_queue(), ^{
        prefs.liveDoubleColumn = NO;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
    });
    [NSThread sleepForTimeInterval:0.5];
    __block NSInteger singleRows = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [home valueForKey:@"_tableView"];
        singleRows = [home tableView:tv numberOfRowsInSection:0];
    });
    [runner check:@"live_home_settings_switch_single" condition:(!home.isLiveDoubleColumn && singleRows == home.liveRoomCount) detail:[NSString stringWithFormat:@"single=%d rows=%ld rooms=%ld", !home.isLiveDoubleColumn ? 1 : 0, (long)singleRows, (long)home.liveRoomCount]];
    PPLiveSaveScreen(@"41_live_home_single_column");

    dispatch_sync(dispatch_get_main_queue(), ^{
        prefs.liveDoubleColumn = YES;
        [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
    });
    [NSThread sleepForTimeInterval:0.5];
    __block NSInteger backRows = 0;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [home valueForKey:@"_tableView"];
        backRows = [home tableView:tv numberOfRowsInSection:0];
    });
    [runner check:@"live_home_settings_switch_double_back" condition:(home.isLiveDoubleColumn && backRows == (home.liveRoomCount + 1) / 2) detail:[NSString stringWithFormat:@"rows=%ld rooms=%ld", (long)backRows, (long)home.liveRoomCount]];

    // 3. Switch a default category and confirm the rooms really belong to it.
    NSString *tagTitle = nil;
    NSInteger chosenIndex = -1;
    for (NSInteger i = 1; i < (NSInteger)[tagNames count]; i++) {
        NSString *name = [tagNames objectAtIndex:i];
        if ([name isEqualToString:@"英雄联盟"] || [name isEqualToString:@"CS2"] || [name isEqualToString:@"王者荣耀"] || [name isEqualToString:@"单机游戏"] || [name isEqualToString:@"颜值"]) {
            tagTitle = name;
            chosenIndex = i;
            break;
        }
    }
    if (chosenIndex < 0 && (NSInteger)[tagNames count] > 2) {
        chosenIndex = 2;
        tagTitle = [tagNames objectAtIndex:2];
    }
    BOOL tagSwitchOK = NO;
    __block NSInteger matchedRooms = 0;
    NSInteger tagRoomCount = 0;
    if (chosenIndex > 0 && [tagTitle length] > 0) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectLiveTagAtIndex:chosenIndex]; });
        BOOL switched = [self waitUntil:^BOOL{ return (home.selectedLiveTagIndex == chosenIndex && home.liveRoomCount > 0); } timeout:30.0];
        tagRoomCount = home.liveRoomCount;
        __block NSString *sample = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSArray *items = [home valueForKey:@"_liveItems"];
            NSMutableArray *names = [NSMutableArray array];
            for (PPLiveRoomItem *room in items) {
                NSString *area = room.areaName ?: @"";
                NSString *parent = room.parentAreaName ?: @"";
                if ([area rangeOfString:tagTitle].location != NSNotFound || [parent rangeOfString:tagTitle].location != NSNotFound) {
                    matchedRooms += 1;
                }
                if ([names count] < 3) [names addObject:[NSString stringWithFormat:@"%@/%@", parent, area]];
            }
            sample = [names componentsJoinedByString:@" , "];
        });
        tagSwitchOK = switched;
        PPLiveLog(@"LIVE_HOME_TAG_SWITCH index=%ld tag=%@ rooms=%ld matched=%ld sample=%@", (long)chosenIndex, tagTitle, (long)tagRoomCount, (long)matchedRooms, sample);
    }
    [runner check:@"live_home_tag_switch_matches_area" condition:(tagSwitchOK && tagRoomCount > 0 && matchedRooms * 2 >= tagRoomCount) detail:[NSString stringWithFormat:@"tag=%@ rooms=%ld matched=%ld", tagTitle ?: @"-", (long)tagRoomCount, (long)matchedRooms]];
    [NSThread sleepForTimeInterval:2.6];
    PPLiveSaveScreen(@"42_live_home_tag_switched");

    if (chosenIndex > 0) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectLiveTagAtIndex:0]; });
        [self waitUntil:^BOOL{ return (home.selectedLiveTagIndex == 0 && home.liveRoomCount > 0); } timeout:20.0];
        [NSThread sleepForTimeInterval:0.8];
    }

// 3b. v1.4.0 hard asserts: default quality preference + tap-to-room identity.
    {
        PPPreferences *prefs2 = [PPPreferences sharedPreferences];
        NSInteger savedQuality = prefs2.liveDefaultQuality;
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"PPLiveDefaultQuality"];
        BOOL factoryLowest = (prefs2.liveDefaultQuality == 0);
        prefs2.liveDefaultQuality = 400;
        BOOL persisted400 = (prefs2.liveDefaultQuality == 400);
        prefs2.liveDefaultQuality = savedQuality;
        PPLiveLog(@"LIVE_HOME_QUALITY_PREF factory_lowest=%d persisted400=%d restored=%ld", factoryLowest ? 1 : 0, persisted400 ? 1 : 0, (long)savedQuality);
        [runner check:@"live_home_default_quality_pref" condition:(factoryLowest && persisted400) detail:[NSString stringWithFormat:@"factory_lowest=%d persisted400=%d", factoryLowest ? 1 : 0, persisted400 ? 1 : 0]];
    }

    // Tap the double-column LEFT card, then the RIGHT card, and verify identity.
    __block NSInteger firstRoomId = 0;
    __block NSString *firstRoomTitle = @"";
    __block NSInteger secondRoomId = 0;
    __block NSString *secondRoomTitle = @"";
    dispatch_sync(dispatch_get_main_queue(), ^{
        NSArray *items = [home valueForKey:@"_liveItems"];
        if ([items count] > 1) {
            PPLiveRoomItem *a = [items objectAtIndex:0];
            PPLiveRoomItem *b = [items objectAtIndex:1];
            firstRoomId = a.roomId;
            firstRoomTitle = [a.title copy] ?: @"";
            secondRoomId = b.roomId;
            secondRoomTitle = [b.title copy] ?: @"";
        }
    });
    // Ensure double column for the grid tap checks.
    if (!home.isLiveDoubleColumn) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectLiveTagAtIndex:0]; });
        [[PPPreferences sharedPreferences] setLiveDoubleColumn:YES];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
        });
        [NSThread sleepForTimeInterval:0.6];
        firstRoomId = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSArray *items = [home valueForKey:@"_liveItems"];
            if ([items count] > 1) {
                PPLiveRoomItem *a = [items objectAtIndex:0];
                PPLiveRoomItem *b = [items objectAtIndex:1];
                firstRoomId = a.roomId;
                firstRoomTitle = [a.title copy] ?: @"";
                secondRoomId = b.roomId;
                secondRoomTitle = [b.title copy] ?: @"";
            }
        });
    }
    BOOL leftOK = NO, rightOK = NO, singleOK = NO;
    NSString *leftDetail = @"-", *rightDetail = @"-", *singleDetail = @"-";
    if (firstRoomId > 0 && secondRoomId > 0) {
        // LEFT card of row 0.
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *tv = [home valueForKey:@"_tableView"];
            PPLiveRoomGridCell *cell = (PPLiveRoomGridCell *)[tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
            if ([cell isKindOfClass:[PPLiveRoomGridCell class]] && cell.onSelect != nil) cell.onSelect(0);
        });
        BOOL pushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        if (pushed) {
            PPLivePlayerViewController *p = (PPLivePlayerViewController *)homeNav.topViewController;
            long long rid = [[p valueForKey:@"_roomId"] longLongValue];
            NSString *title = [p activeRoomTitle];
            leftOK = (rid == firstRoomId && [title isEqualToString:firstRoomTitle]);
            leftDetail = [NSString stringWithFormat:@"want=%ld/%@ got=%lld/%@", (long)firstRoomId, firstRoomTitle, rid, title];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popViewControllerAnimated:NO]; });
            [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPHomeViewController class]]; } timeout:6.0];
            [NSThread sleepForTimeInterval:0.4];
        }
        // RIGHT card of row 0.
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *tv = [home valueForKey:@"_tableView"];
            PPLiveRoomGridCell *cell = (PPLiveRoomGridCell *)[tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
            if ([cell isKindOfClass:[PPLiveRoomGridCell class]] && cell.onSelect != nil) cell.onSelect(1);
        });
        pushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        if (pushed) {
            PPLivePlayerViewController *p = (PPLivePlayerViewController *)homeNav.topViewController;
            long long rid = [[p valueForKey:@"_roomId"] longLongValue];
            NSString *title = [p activeRoomTitle];
            rightOK = (rid == secondRoomId && [title isEqualToString:secondRoomTitle]);
            rightDetail = [NSString stringWithFormat:@"want=%ld/%@ got=%lld/%@", (long)secondRoomId, secondRoomTitle, rid, title];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popViewControllerAnimated:NO]; });
            [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPHomeViewController class]]; } timeout:6.0];
            [NSThread sleepForTimeInterval:0.4];
        }
        // Single-column row tap.
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[PPPreferences sharedPreferences] setLiveDoubleColumn:NO];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
        });
        [NSThread sleepForTimeInterval:0.6];
        __block NSInteger rowOneRoomId = 0;
        __block NSString *rowOneTitle = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSArray *items = [home valueForKey:@"_liveItems"];
            if ([items count] > 1) {
                PPLiveRoomItem *b = [items objectAtIndex:1];
                rowOneRoomId = b.roomId;
                rowOneTitle = [b.title copy] ?: @"";
            }
            UITableView *tv = [home valueForKey:@"_tableView"];
            [home tableView:tv didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
        });
        pushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        if (pushed) {
            PPLivePlayerViewController *p = (PPLivePlayerViewController *)homeNav.topViewController;
            long long rid = [[p valueForKey:@"_roomId"] longLongValue];
            NSString *title = [p activeRoomTitle];
            singleOK = (rid == rowOneRoomId && [title isEqualToString:rowOneTitle]);
            singleDetail = [NSString stringWithFormat:@"want=%ld/%@ got=%lld/%@", (long)rowOneRoomId, rowOneTitle, rid, title];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popViewControllerAnimated:NO]; });
            [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPHomeViewController class]]; } timeout:6.0];
            [NSThread sleepForTimeInterval:0.4];
        }
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[PPPreferences sharedPreferences] setLiveDoubleColumn:YES];
            [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
        });
        [NSThread sleepForTimeInterval:0.5];
    }
    PPLiveLog(@"LIVE_HOME_TAP left=%d [%@] right=%d [%@] single=%d [%@]", leftOK ? 1 : 0, leftDetail, rightOK ? 1 : 0, rightDetail, singleOK ? 1 : 0, singleDetail);
    [runner check:@"live_home_tap_left_card_identity" condition:leftOK detail:leftDetail];
    [runner check:@"live_home_tap_right_card_identity" condition:rightOK detail:rightDetail];
    [runner check:@"live_home_tap_single_card_identity" condition:singleOK detail:singleDetail];

    // 3c. Rapid tag switch A -> B: A's late response must not pollute B.
    {
        NSInteger a = 6;
        NSInteger b = 9;
        for (NSInteger i = 1; i < (NSInteger)[tagNames count]; i++) {
            NSString *n = [tagNames objectAtIndex:i];
            if ([n isEqualToString:@"聊天室"]) a = i;
            if ([n isEqualToString:@"英雄联盟"] || [n isEqualToString:@"王者荣耀"] || [n isEqualToString:@"CS2"]) {
                b = i;
                break;
            }
        }
        if ((NSInteger)[tagNames count] > b && a != b) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                [home selectLiveTagAtIndex:a];
                [home selectLiveTagAtIndex:b];
            });
            NSString *bTitle = [tagNames objectAtIndex:b];
            BOOL settled = [self waitUntil:^BOOL{ return (home.selectedLiveTagIndex == b && home.liveRoomCount > 0); } timeout:25.0];
            __block NSInteger matched = 0;
            __block NSInteger total = 0;
            dispatch_sync(dispatch_get_main_queue(), ^{
                NSArray *items = [home valueForKey:@"_liveItems"];
                total = (NSInteger)[items count];
                for (PPLiveRoomItem *room in items) {
                    NSString *area = room.areaName ?: @"";
                    NSString *parent = room.parentAreaName ?: @"";
                    if ([area rangeOfString:bTitle].location != NSNotFound || [parent rangeOfString:bTitle].location != NSNotFound) matched += 1;
                }
            });
            PPLiveLog(@"LIVE_HOME_TAG_RACE a=%@ b=%@ total=%ld matched=%ld settled=%d", [tagNames objectAtIndex:a], bTitle, (long)total, (long)matched, settled ? 1 : 0);
            // Sub-areas of the same big category (e.g. 云顶之弈 under 网游) legitimately do
            // not carry the tag name itself, so allow a small tolerance while still
            // catching real cross-talk from tag A.
            [runner check:@"live_home_tag_race_no_crosstalk" condition:(settled && total > 0 && matched * 10 >= total * 9) detail:[NSString stringWithFormat:@"b=%@ total=%ld matched=%ld", bTitle, (long)total, (long)matched]];
            dispatch_sync(dispatch_get_main_queue(), ^{ [home selectLiveTagAtIndex:0]; });
            [self waitUntil:^BOOL{ return (home.selectedLiveTagIndex == 0 && home.liveRoomCount > 0); } timeout:25.0];
            [NSThread sleepForTimeInterval:0.6];
        }
    }

    // 4. "全部" opens the pink-nav area page with every group and sub tag.
    __block BOOL expandPushed = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        PPLiveTagBar *bar = [home valueForKey:@"_liveTagBar"];
        id delegate = bar.delegate;
        if ([delegate respondsToSelector:@selector(liveTagBarDidTapExpand:)]) {
            [delegate performSelector:@selector(liveTagBarDidTapExpand:) withObject:bar];
        }
        expandPushed = YES;
    });
    BOOL areaPushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLiveAreaListViewController class]]; } timeout:6.0];
    PPLiveAreaListViewController *areaVC = areaPushed ? (PPLiveAreaListViewController *)homeNav.topViewController : nil;
    BOOL areaLoaded = areaPushed ? [self waitUntil:^BOOL{ return (areaVC.groupCount > 5 && areaVC.subTagCount > 0); } timeout:25.0] : NO;
    __block NSInteger groupCount = 0;
    __block NSInteger totalSubs = 0;
    __block BOOL navBarVisible = NO;
    __block NSInteger radiusOffenders = 0;
    if (areaPushed) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSArray *groups = [areaVC valueForKey:@"_groups"];
            groupCount = (NSInteger)[groups count];
            for (PPLiveAreaGroup *group in groups) totalSubs += (NSInteger)[group.tags count];
            navBarVisible = !homeNav.navigationBar.hidden;
            radiusOffenders = PPLiveCountCornerRadiusOffenders(areaVC.view);
        });
    }
    PPLiveLog(@"LIVE_HOME_AREAS groups=%ld subs=%ld navbar=%d corners=%ld", (long)groupCount, (long)totalSubs, navBarVisible ? 1 : 0, (long)radiusOffenders);
    [runner check:@"live_home_area_list_all_groups" condition:(areaPushed && areaLoaded && groupCount >= 10 && totalSubs >= 200 && navBarVisible) detail:[NSString stringWithFormat:@"pushed=%d groups=%ld subs=%ld nav=%d", areaPushed ? 1 : 0, (long)groupCount, (long)totalSubs, navBarVisible ? 1 : 0]];
    [runner check:@"live_home_area_list_no_offscreen_corner" condition:(radiusOffenders == 0) detail:[NSString stringWithFormat:@"corner_offenders=%ld", (long)radiusOffenders]];

    // v1.4.1 (review P1-03): same check for the left-rail/all-areas page.
    if (areaPushed) {
        __block CGFloat gridInset = 0.0;
        __block BOOL gridBarVisible = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITabBar *bar = areaVC.tabBarController.tabBar;
            gridBarVisible = (bar != nil && !bar.hidden);
            UIScrollView *grid = [areaVC valueForKey:@"_gridScrollView"];
            gridInset = grid.contentInset.bottom;
            CGFloat maxOffset = MAX(0.0, grid.contentSize.height - grid.bounds.size.height + grid.contentInset.bottom);
            [grid setContentOffset:CGPointMake(0.0, maxOffset) animated:NO];
        });
        for (NSInteger pass = 0; pass < 3; pass++) {
            [NSThread sleepForTimeInterval:0.7];
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIScrollView *grid = [areaVC valueForKey:@"_gridScrollView"];
                CGFloat maxOffset = MAX(0.0, grid.contentSize.height - grid.bounds.size.height + grid.contentInset.bottom);
                if (fabs(grid.contentOffset.y - maxOffset) > 1.0) [grid setContentOffset:CGPointMake(0.0, maxOffset) animated:NO];
            });
        }
        [NSThread sleepForTimeInterval:0.5];
        PPLiveLog(@"LIVE_HOME_AREA_BOTTOM tabbar=%d inset=%.0f", gridBarVisible ? 1 : 0, gridInset);
        [runner check:@"live_home_area_bottom_not_overlapped" condition:(!gridBarVisible || gridInset > 0.0) detail:[NSString stringWithFormat:@"tabbar=%d inset=%.0f", gridBarVisible ? 1 : 0, gridInset]];
        PPLiveSaveScreen(@"43b_live_area_grid_bottom");
    }
    [NSThread sleepForTimeInterval:1.4];
    PPLiveSaveScreen(@"43_live_area_all_groups");

    // 5. Switch a big category, then open a sub tag's detail list.
    __block NSInteger group1subs = 0;
    __block NSString *group1name = @"";
    if (areaPushed && groupCount > 1) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [areaVC selectGroupAtIndex:1]; });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{
            group1subs = areaVC.subTagCount;
            group1name = areaVC.selectedGroupName;
            radiusOffenders = PPLiveCountCornerRadiusOffenders(areaVC.view);
        });
        PPLiveLog(@"LIVE_HOME_AREA_GROUP index=1 name=%@ subs=%ld", group1name, (long)group1subs);
        [runner check:@"live_home_area_group_switch" condition:(group1subs > 5 && [group1name length] > 0) detail:[NSString stringWithFormat:@"name=%@ subs=%ld", group1name, (long)group1subs]];
        [NSThread sleepForTimeInterval:1.0];
        PPLiveSaveScreen(@"44_live_area_group_selected");
    }
    BOOL detailPushed = NO;
    BOOL detailLoaded = NO;
    __block NSInteger detailRooms = 0;
    __block NSInteger detailSorts = 0;
    __block NSString *detailTitle = @"";
    if (areaPushed && group1subs > 0) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [areaVC openTagAtIndex:0]; });
        detailPushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLiveAreaDetailViewController class]]; } timeout:6.0];
        PPLiveAreaDetailViewController *detail = detailPushed ? (PPLiveAreaDetailViewController *)homeNav.topViewController : nil;
        detailLoaded = detailPushed ? [self waitUntil:^BOOL{ return (detail.roomCount > 0); } timeout:30.0] : NO;
        if (detailPushed) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                detailRooms = detail.roomCount;
                detailSorts = detail.sortTagCount;
                detailTitle = detail.title ?: @"";
            });
        }
        PPLiveLog(@"LIVE_HOME_AREA_DETAIL title=%@ rooms=%ld sorts=%ld double=%d", detailTitle, (long)detailRooms, (long)detailSorts, detail.isDoubleColumn ? 1 : 0);
        [runner check:@"live_home_area_detail_list" condition:(detailPushed && detailLoaded && detailRooms > 0 && detailSorts >= 1) detail:[NSString stringWithFormat:@"title=%@ rooms=%ld sorts=%ld", detailTitle, (long)detailRooms, (long)detailSorts]];

        // v1.4.1 (review P1-03): the last row must stay above the tab bar.
        if (detailPushed) {
            __block CGFloat detailInset = 0.0;
            __block CGFloat lastRowMaxY = 0.0;
            __block CGFloat tabBarMinY = 0.0;
            __block BOOL tabBarVisible = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                PPLiveAreaDetailViewController *detail = (PPLiveAreaDetailViewController *)homeNav.topViewController;
                // Stop the footer paging so "bottom" is a finite, observable state.
                [detail setValue:@NO forKey:@"_hasMore"];
                UITableView *tv = [detail valueForKey:@"_tableView"];
                UITabBar *bar = detail.tabBarController.tabBar;
                tabBarVisible = (bar != nil && !bar.hidden);
                tabBarMinY = tabBarVisible ? bar.frame.origin.y : detail.view.bounds.size.height;
                detailInset = tv.contentInset.bottom;
                CGFloat maxOffset = MAX(0.0, tv.contentSize.height - tv.bounds.size.height + tv.contentInset.bottom);
                [tv setContentOffset:CGPointMake(0.0, maxOffset) animated:NO];
            });
            for (NSInteger pass = 0; pass < 4; pass++) {
                [NSThread sleepForTimeInterval:0.8];
                dispatch_sync(dispatch_get_main_queue(), ^{
                    PPLiveAreaDetailViewController *detail = (PPLiveAreaDetailViewController *)homeNav.topViewController;
                    UITableView *tv = [detail valueForKey:@"_tableView"];
                    CGFloat maxOffset = MAX(0.0, tv.contentSize.height - tv.bounds.size.height + tv.contentInset.bottom);
                    if (fabs(tv.contentOffset.y - maxOffset) > 1.0) [tv setContentOffset:CGPointMake(0.0, maxOffset) animated:NO];
                });
            }
            [NSThread sleepForTimeInterval:0.6];
            dispatch_sync(dispatch_get_main_queue(), ^{
                PPLiveAreaDetailViewController *detail = (PPLiveAreaDetailViewController *)homeNav.topViewController;
                UITableView *tv = [detail valueForKey:@"_tableView"];
                NSArray *cells = [tv visibleCells];
                for (UITableViewCell *cell in cells) {
                    CGFloat maxY = CGRectGetMaxY(cell.frame) - tv.contentOffset.y;
                    if (maxY > lastRowMaxY) lastRowMaxY = maxY;
                }
            });
            PPLiveLog(@"LIVE_HOME_DETAIL_BOTTOM tabbar=%d tabbar_y=%.0f inset=%.0f last_row_maxY=%.0f", tabBarVisible ? 1 : 0, tabBarMinY, detailInset, lastRowMaxY);
            [runner check:@"live_home_detail_bottom_not_overlapped" condition:(!tabBarVisible || (detailInset >= tabBarMinY - 1.0 && lastRowMaxY <= tabBarMinY + 1.0)) detail:[NSString stringWithFormat:@"tabbar=%d y=%.0f inset=%.0f lastMaxY=%.0f", tabBarVisible ? 1 : 0, tabBarMinY, detailInset, lastRowMaxY]];
            PPLiveSaveScreen(@"45b_live_area_detail_bottom");
        }
        [NSThread sleepForTimeInterval:2.6];
        PPLiveSaveScreen(@"45_live_area_detail_list");
    }

    // 6. Open a room from the detail list: tab bar must be hidden, no PoC text.
    if (detailPushed && detailRooms > 0) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPLiveAreaDetailViewController *detail = (PPLiveAreaDetailViewController *)homeNav.topViewController;
            [detail openRoomAtIndex:0];
        });
        BOOL playerPushed = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPLivePlayerViewController class]]; } timeout:6.0];
        PPLivePlayerViewController *live = playerPushed ? (PPLivePlayerViewController *)homeNav.topViewController : nil;
        BOOL playerReady = playerPushed ? [self waitUntil:^BOOL{ return ([[live valueForKey:@"_ready"] boolValue] == YES); } timeout:35.0] : NO;
        __block BOOL tabHidden = NO;
        __block BOOL pocText = NO;
        __block NSInteger playerCorners = 0;
        __block NSString *infoTitle = @"";
        __block NSString *infoMeta = @"";
        if (playerPushed) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                tabHidden = (live.hidesBottomBarWhenPushed && home.tabBarController.tabBar.hidden);
                pocText = (PPLiveViewContainsText(live.view, @"只读直播 PoC") ||
                           PPLiveViewContainsText(live.view, @"无弹幕") ||
                           PPLiveViewContainsText(live.view, @"暂停 / 重连"));
                playerCorners = PPLiveCountCornerRadiusOffenders(live.view);
                infoTitle = [[live valueForKey:@"_titleLabel"] text] ?: @"";
                UIView *facts = [live valueForKey:@"_factsCard"];
                NSString *roomText = [(UILabel *)[facts viewWithTag:212] text];
                NSString *areaText = [(UILabel *)[facts viewWithTag:210] text];
                infoMeta = [NSString stringWithFormat:@"房间 %@ · 分区 %@", roomText ?: @"-", areaText ?: @"-"];
            });
        }
        __block NSInteger playerLayers = 0;
        if (playerPushed) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                playerLayers = PPLiveCountPlayerLayers(live.view);
            });
        }
        NSUInteger seedHits = proxy.seededPlaylistHitCount;
        NSUInteger seqRegress = proxy.playlistSequenceRegressionCount;
            PPLiveLog(@"LIVE_HOME_SINGLE_PLAYER layers=%ld seed_hits=%lu seq_regress=%lu", (long)playerLayers, (unsigned long)seedHits, (unsigned long)seqRegress);
        [runner check:@"live_home_single_avplayer" condition:(playerPushed && playerLayers == 1) detail:[NSString stringWithFormat:@"avplayer_layers=%ld", (long)playerLayers]];
        __block NSInteger lowestQN = 0;
        __block NSInteger actualQN = 0;
        if (playerPushed) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                NSArray *qns = [live valueForKey:@"_availableQNs"];
                NSInteger minQN = NSIntegerMax;
                for (NSNumber *n in qns) if ([n integerValue] < minQN) minQN = [n integerValue];
                lowestQN = (minQN == NSIntegerMax) ? 0 : minQN;
                actualQN = live.selectedQN;
            });
        }
        PPLiveLog(@"LIVE_HOME_LOWEST_QUALITY actual=%ld expected_min=%ld", (long)actualQN, (long)lowestQN);
        [runner check:@"live_home_player_lowest_quality_default" condition:(playerPushed && lowestQN > 0 && actualQN == lowestQN) detail:[NSString stringWithFormat:@"actual=%ld min=%ld", (long)actualQN, (long)lowestQN]];
        [runner check:@"live_home_seed_playlist_one_shot" condition:(seedHits == 1) detail:[NSString stringWithFormat:@"seed_hits=%lu", (unsigned long)seedHits]];
        [runner check:@"live_home_playlist_sequence_monotonic" condition:(seqRegress == 0) detail:[NSString stringWithFormat:@"seq_regress=%lu", (unsigned long)seqRegress]];
        PPLiveLog(@"LIVE_HOME_PLAYER ready=%d tabbar_hidden=%d poc_text=%d corners=%ld title=%@ meta=%@", playerReady ? 1 : 0, tabHidden ? 1 : 0, pocText ? 1 : 0, (long)playerCorners, infoTitle, infoMeta);
        [runner check:@"live_home_player_no_bottombar_no_poc_text" condition:(playerPushed && tabHidden && !pocText && playerCorners == 0 && [infoTitle length] > 0 && [infoMeta rangeOfString:@"房间"].location != NSNotFound) detail:[NSString stringWithFormat:@"tabbar_hidden=%d poc_text=%d corners=%ld title=%@ meta=%@", tabHidden ? 1 : 0, pocText ? 1 : 0, (long)playerCorners, infoTitle, infoMeta]];
        [runner check:@"live_home_player_ready" condition:playerReady detail:@"detail list room opens and becomes ready"];

        // 7. Quality menu (PPQualityMenuView) in portrait, switch a tier, verify.
        __block NSInteger qnCount = 0;
        __block NSInteger qnBefore = 0;
        if (playerReady) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                qnCount = (NSInteger)[[live valueForKey:@"_availableQNs"] count];
                qnBefore = live.selectedQN;
                [live qualityTapped];
            });
            [NSThread sleepForTimeInterval:0.5];
            __block BOOL menuVisible = NO;
            __block NSInteger menuRows = 0;
            __block NSInteger menuCorners = 0;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIView *host = [live valueForKey:@"_playerContainer"];
                for (UIView *child in host.subviews) {
                    if ([child isKindOfClass:[PPQualityMenuView class]]) {
                        menuVisible = YES;
                        menuRows = (NSInteger)[[child valueForKey:@"_qualities"] count];
                        menuCorners = PPLiveCountCornerRadiusOffenders(child);
                    }
                }
            });
            PPLiveLog(@"LIVE_HOME_QUALITY_MENU visible=%d rows=%ld qns=%ld corners=%ld", menuVisible ? 1 : 0, (long)menuRows, (long)qnCount, (long)menuCorners);
            [runner check:@"live_home_quality_menu_portrait" condition:(menuVisible && menuRows == qnCount && qnCount >= 1) detail:[NSString stringWithFormat:@"visible=%d rows=%ld qns=%ld", menuVisible ? 1 : 0, (long)menuRows, (long)qnCount]];
            if ([live valueForKey:@"_qualityMenu"] == nil) { /* menu dismissed by empty tap */ }
            [NSThread sleepForTimeInterval:0.4];
            PPLiveSaveScreen(@"46_live_quality_menu");
            if (qnCount > 1) {
                __block NSInteger nextQN = qnBefore;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    NSArray *qns = [live valueForKey:@"_availableQNs"];
                    for (NSNumber *n in qns) {
                        if ([n integerValue] != qnBefore) { nextQN = [n integerValue]; break; }
                    }
                    PPQualityMenuView *menu = [live valueForKey:@"_qualityMenu"];
                    if (menu != nil) [menu removeFromSuperview];
                    [live selectQuality:nextQN];
                });
                BOOL qnSwitched = [self waitUntil:^BOOL{ return (live.selectedQN != qnBefore && [[live valueForKey:@"_ready"] boolValue] == YES); } timeout:35.0];
                PPLiveLog(@"LIVE_HOME_QUALITY_SWITCH %ld -> %ld (%@) ready=%d", (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel, qnSwitched ? 1 : 0);
                [runner check:@"live_home_quality_switch_reloads" condition:qnSwitched detail:[NSString stringWithFormat:@"%ld -> %ld (%@)", (long)qnBefore, (long)live.selectedQN, live.displayedQualityLabel]];
                [NSThread sleepForTimeInterval:1.6];
                PPLiveSaveScreen(@"47_live_player_quality_switched");
            }

            // 8. Fullscreen quality menu is upright inside the rotated overlay.
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIButton *fb = [live valueForKey:@"_fullscreenButton"];
                [fb sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            [NSThread sleepForTimeInterval:1.2];
            __block BOOL fsMenuInOverlay = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                [live qualityTapped];
            });
            [NSThread sleepForTimeInterval:0.5];
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIView *overlay = [live valueForKey:@"_fullscreenOverlay"];
                for (UIView *child in overlay.subviews) {
                    if ([child isKindOfClass:[PPQualityMenuView class]]) fsMenuInOverlay = YES;
                }
            });
            PPLiveSaveRotatedLandscapeScreen(@"48_live_quality_menu_fullscreen");
            [runner check:@"live_home_quality_menu_fullscreen" condition:(live.isFullscreenMode && fsMenuInOverlay) detail:[NSString stringWithFormat:@"fullscreen=%d menu_in_overlay=%d", live.isFullscreenMode ? 1 : 0, fsMenuInOverlay ? 1 : 0]];
            dispatch_sync(dispatch_get_main_queue(), ^{
                PPQualityMenuView *menu = [live valueForKey:@"_qualityMenu"];
                if (menu != nil) [menu removeFromSuperview];
                UIButton *fb = [live valueForKey:@"_fullscreenButton"];
                [fb sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            [NSThread sleepForTimeInterval:0.6];
            PPLiveSaveRotatedLandscapeScreen(@"49_live_player_fullscreen");

            // 9. Exit back to the list: every loopback connection must be reclaimed.
            dispatch_sync(dispatch_get_main_queue(), ^{
                [homeNav popToRootViewControllerAnimated:NO];
            });
            BOOL popped = [self waitUntil:^BOOL{ return [homeNav.topViewController isKindOfClass:[PPHomeViewController class]]; } timeout:6.0];
            BOOL reclaimed = [self waitUntil:^BOOL{ return (proxy.activeConnectionCount == 0 && [PPLiveProxyServer ppLiveConnections] == 0 && proxy.currentMapEntryCount == 0); } timeout:10.0];
            PPLiveLog(@"LIVE_HOME_EXIT popped=%d reclaimed=%d active=%lu live=%ld map=%lu", popped ? 1 : 0, reclaimed ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount);
            [runner check:@"live_home_exit_reclaims_zero" condition:(popped && reclaimed) detail:[NSString stringWithFormat:@"popped=%d active=%lu live=%ld map=%lu", popped ? 1 : 0, (unsigned long)proxy.activeConnectionCount, [PPLiveProxyServer ppLiveConnections], (unsigned long)proxy.currentMapEntryCount]];
        }
    }

    dispatch_sync(dispatch_get_main_queue(), ^{
        [home selectChannel:0];
        root.selectedIndex = 0;
    });
    PPLiveLog(@"=== LIVE HOME done ===");
}

- (void)runLiveSettingsModeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPLiveLog(@"=== LIVE SETTINGS start ===");
    __block PPRootTabBarController *root = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
    });
    if (root == nil) {
        [runner check:@"live_settings_root" condition:NO detail:@"no root"];
        return;
    }
    UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
    __block PPSettingsViewController *settings = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        [nav popToRootViewControllerAnimated:NO];
        settings = [[PPSettingsViewController alloc] initWithNibName:nil bundle:nil];
        [nav pushViewController:settings animated:NO];
    });
    BOOL pushed = [self waitUntil:^BOOL{ return [nav.topViewController isKindOfClass:[PPSettingsViewController class]]; } timeout:6.0];
    [runner check:@"live_settings_pushed" condition:pushed detail:@"settings visible"];
    if (!pushed) return;
    [NSThread sleepForTimeInterval:1.6];
    PPLiveSaveScreen(@"50_settings_live_quality_row");
    __block NSString *rowText = @"";
    __block NSString *rowValue = @"";
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [settings valueForKey:@"_tableView"];
        NSIndexPath *path = [NSIndexPath indexPathForRow:5 inSection:0];
        UITableViewCell *cell = [tv cellForRowAtIndexPath:path];
        rowText = [cell.textLabel.text copy] ?: @"";
        rowValue = [cell.detailTextLabel.text copy] ?: @"";
    });
    PPLiveLog(@"LIVE_SETTINGS_ROW text=%@ value=%@", rowText, rowValue);
    [runner check:@"live_settings_live_quality_row" condition:([rowText isEqualToString:@"直播默认画质"] && [rowValue length] > 0) detail:[NSString stringWithFormat:@"%@ = %@", rowText, rowValue]];
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *settingsTable = [settings valueForKey:@"_tableView"];
        [settings tableView:settingsTable didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:5 inSection:0]];
    });
    [NSThread sleepForTimeInterval:1.4];
    PPLiveSaveScreen(@"51_settings_live_quality_sheet");
    __block BOOL sheetVisible = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIActionSheet *sheet = [settings valueForKey:@"_liveQualitySheet"];
        sheetVisible = (sheet != nil && sheet.visible);
    });
    [runner check:@"live_settings_live_quality_sheet" condition:sheetVisible detail:@"action sheet visible"];
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIActionSheet *sheet = [settings valueForKey:@"_liveQualitySheet"];
        if (sheet != nil) [sheet dismissWithClickedButtonIndex:sheet.cancelButtonIndex animated:NO];
        [nav popToRootViewControllerAnimated:NO];
    });
    PPLiveLog(@"=== LIVE SETTINGS done ===");
}

@end

#endif
