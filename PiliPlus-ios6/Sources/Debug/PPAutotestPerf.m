#ifdef ENABLE_AUTOTEST

#import "PPAutotestPerf.h"
#import "PPAutotestLog.h"
#import "PPFeedAPI.h"
#import "PPImageCache.h"
#import "PPImageView.h"
#import "PPNetworkClient.h"
#import "LegacyNetworkKit.h"
#import "PPPlayerController.h"
#import "PPPreferences.h"
#import "PPProcessMetrics.h"
#import "PPRootTabBarController.h"
#import "PPHomeViewController.h"
#import "PPVideoAPI.h"
#import "PPVideoAccelCache.h"
#import "PPVideoDetailViewController.h"
#import <QuartzCore/QuartzCore.h>
#import <curl/curl.h>
#import <stdarg.h>
#import <math.h>

static void PPPerfLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    PPATLogAppend([NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message]);
}

static NSLock *PPPerfTraceLock(void) {
    static NSLock *lock = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ lock = [[NSLock alloc] init]; });
    return lock;
}

static CFAbsoluteTime gPPPerfStart = 0.0;
static BOOL gPPPerfActive = NO;
static NSUInteger gPPPerfSequence = 0;
static NSString *gPPPerfLabel = @"";

void PPPerfTraceBegin(NSString *label) {
    NSLock *lock = PPPerfTraceLock();
    [lock lock];
    gPPPerfStart = CFAbsoluteTimeGetCurrent();
    gPPPerfSequence = 0;
    gPPPerfActive = YES;
    gPPPerfLabel = [label copy] ?: @"";
    [lock unlock];
    PPPerfTraceMark(@"begin", label);
}

void PPPerfTraceMark(NSString *stage, NSString *detail) {
    NSLock *lock = PPPerfTraceLock();
    [lock lock];
    if (!gPPPerfActive) { [lock unlock]; return; }
    gPPPerfSequence += 1;
    NSUInteger sequence = gPPPerfSequence;
    double elapsed = (CFAbsoluteTimeGetCurrent() - gPPPerfStart) * 1000.0;
    NSString *label = [gPPPerfLabel copy];
    [lock unlock];
    PPPerfLog(@"PERF_TRACE label=%@ seq=%lu elapsed_ms=%.1f stage=%@ %@", label, (unsigned long)sequence, elapsed, stage ?: @"-", detail ?: @"");
}

void PPPerfTraceEnd(void) {
    PPPerfTraceMark(@"end", nil);
    NSLock *lock = PPPerfTraceLock();
    [lock lock];
    gPPPerfActive = NO;
    [lock unlock];
}

@interface PPVideoDetailViewController (PPPerfPrivate)
- (void)loadVideoWithBVID:(NSString *)bvid aid:(long long)aid cid:(long long)cid;
@end

@interface PPVideoAccelCache (PPPerfRAMCompat)
- (unsigned long long)currentRAMUsageBytes;
@end

@interface PPAutotestPerf () {
    PPAutotestRunner *__weak _runner;
}
@end

@implementation PPAutotestPerf

+ (instancetype)sharedPerf {
    static PPAutotestPerf *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPAutotestPerf alloc] init];
    }
    return shared;
}

- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout {
    NSTimeInterval deadline = CFAbsoluteTimeGetCurrent() + timeout;
    while (CFAbsoluteTimeGetCurrent() < deadline) {
        if (predicate != nil && predicate()) return YES;
        [NSThread sleepForTimeInterval:0.05];
    }
    return predicate != nil ? predicate() : NO;
}

- (double)percentile:(NSArray *)values fraction:(double)fraction {
    if ([values count] == 0) return -1.0;
    NSArray *sorted = [values sortedArrayUsingSelector:@selector(compare:)];
    double position = fraction * (double)([sorted count] - 1);
    NSUInteger index = (NSUInteger)ceil(position);
    if (index >= [sorted count]) index = [sorted count] - 1;
    return [[sorted objectAtIndex:index] doubleValue];
}

- (NSArray *)collectHomeItems {
    NSMutableArray *items = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (NSInteger fresh = 1; fresh <= 4 && [items count] < 30; fresh++) {
        PPFeedPageResult *page = [[PPFeedAPI sharedAPI] recommendPageWithFreshIdx:fresh brush:0 error:NULL];
        for (PPFeedVideoItem *item in page.items) {
            if ([item.pic length] == 0 || [seen containsObject:item.pic]) continue;
            [seen addObject:item.pic];
            [items addObject:item];
            if ([items count] >= 30) break;
        }
    }
    if ([items count] < 30) {
        PPFeedPageResult *hot = [[PPFeedAPI sharedAPI] hotPageWithIndex:1 error:NULL];
        for (PPFeedVideoItem *item in hot.items) {
            if ([item.pic length] == 0 || [seen containsObject:item.pic]) continue;
            [seen addObject:item.pic];
            [items addObject:item];
            if ([items count] >= 30) break;
        }
    }
    return [items copy];
}

- (NSArray *)imageTasks {
    NSArray *items = [self collectHomeItems];
    NSMutableArray *tasks = [NSMutableArray array];
    NSMutableSet *usedNormalized = [NSMutableSet set];
    for (NSUInteger i = 0; i < [items count] && [tasks count] < 20; i++) {
        PPFeedVideoItem *item = [items objectAtIndex:i];
        NSString *normalized = [PPImageCache normalizedJPEGURLString:item.pic width:240 height:150];
        if ([normalized length] == 0 || [usedNormalized containsObject:normalized]) continue;
        [usedNormalized addObject:normalized];
        [tasks addObject:@{@"kind": [tasks count] < 10 ? @"single" : @"double", @"url": item.pic,
                           @"width": [tasks count] < 10 ? @240 : @300, @"height": [tasks count] < 10 ? @150 : @188}];
    }
    NSUInteger avatarCount = 0;
    for (PPFeedVideoItem *item in items) {
        if ([item.ownerFace length] == 0) continue;
        NSString *normalized = [PPImageCache normalizedJPEGURLString:item.ownerFace width:96 height:96];
        if ([normalized length] == 0 || [usedNormalized containsObject:normalized]) continue;
        [usedNormalized addObject:normalized];
        [tasks addObject:@{@"kind": @"avatar", @"url": item.ownerFace, @"width": @96, @"height": @96}];
        avatarCount += 1;
        if (avatarCount >= 10) break;
    }
    // Some recommendation variants omit owner.face. Resolve only the missing
    // avatar URLs through /view; this happens before the timed image section.
    for (PPFeedVideoItem *item in items) {
        if (avatarCount >= 10) break;
        PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:item.bvid error:NULL];
        NSString *normalized = [PPImageCache normalizedJPEGURLString:view.ownerFace width:96 height:96];
        if ([normalized length] == 0 || [usedNormalized containsObject:normalized]) continue;
        [usedNormalized addObject:normalized];
        [tasks addObject:@{@"kind": @"avatar", @"url": view.ownerFace, @"width": @96, @"height": @96}];
        avatarCount += 1;
    }
    return [tasks copy];
}
- (NSDictionary *)runImagePass:(NSArray *)tasks label:(NSString *)label {
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    __block UIView *host = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        host = [[UIView alloc] initWithFrame:window.bounds];
        host.backgroundColor = [UIColor clearColor];
        host.userInteractionEnabled = NO;
        [window addSubview:host];
    });
    dispatch_group_t group = dispatch_group_create();
    NSLock *recordsLock = [[NSLock alloc] init];
    NSMutableArray *records = [NSMutableArray array];
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    for (NSUInteger i = 0; i < [tasks count]; i++) {
        NSDictionary *task = [tasks objectAtIndex:i];
        dispatch_group_enter(group);
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
            @autoreleasepool {
                CFAbsoluteTime itemStart = CFAbsoluteTimeGetCurrent();
                NSError *error = nil;
                PPImageFetchResult *result = [[PPImageCache sharedCache]
                    fetchImageFromSourceURL:[task objectForKey:@"url"]
                                      width:[[task objectForKey:@"width"] integerValue]
                                     height:[[task objectForKey:@"height"] integerValue]
                                forceReload:NO error:&error];
                CFAbsoluteTime fetchEnd = CFAbsoluteTimeGetCurrent();
                dispatch_async(dispatch_get_main_queue(), ^{
                    @autoreleasepool {
                        CFAbsoluteTime mainStart = CFAbsoluteTimeGetCurrent();
                        UIImageView *view = [[UIImageView alloc] initWithFrame:CGRectMake((CGFloat)(i % 2) * 160.0, (CGFloat)(i % 6 / 2) * 100.0, 160.0, 100.0)];
                        view.image = result.image;
                        [host addSubview:view];
                        [CATransaction flush];
                        CFAbsoluteTime visible = CFAbsoluteTimeGetCurrent();
                        NSDictionary *record = @{
                            @"index": @(i), @"kind": [task objectForKey:@"kind"],
                            @"ms": @((visible - start) * 1000.0),
                            @"fetchMs": @((fetchEnd - itemStart) * 1000.0),
                            @"decodeMs": @(result.decodeMilliseconds),
                            @"mainMs": @((visible - mainStart) * 1000.0),
                            @"bytes": @(result.byteLength),
                            @"ok": @(result.image != nil),
                            @"disk": @(result.diskCacheHit),
                            @"memory": @(result.memoryCacheHit),
                            @"status": @(result.httpStatus)
                        };
                        [recordsLock lock];
                        [records addObject:record];
                        [recordsLock unlock];
                        (void)error;
                        dispatch_group_leave(group);
                    }
                });
            }
        });
    }
    double peak = [PPProcessMetrics residentMegabytes];
    while (dispatch_group_wait(group, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC))) != 0) {
        double rss = [PPProcessMetrics residentMegabytes];
        if (rss > peak) peak = rss;
    }
    double total = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
    dispatch_sync(dispatch_get_main_queue(), ^{ [host removeFromSuperview]; });

    NSMutableArray *allMs = [NSMutableArray array];
    NSMutableArray *mainMs = [NSMutableArray array];
    double first = -1.0, firstSixSingle = -1.0, bytes = 0.0, decode = 0.0, fetch = 0.0, mainSum = 0.0;
    NSUInteger successes = 0, diskHits = 0;
    for (NSDictionary *record in records) {
        double ms = [[record objectForKey:@"ms"] doubleValue];
        [allMs addObject:@(ms)];
        [mainMs addObject:[record objectForKey:@"mainMs"]];
        if (first < 0.0 || ms < first) first = ms;
        if ([[record objectForKey:@"index"] integerValue] < 6 && ms > firstSixSingle) firstSixSingle = ms;
        bytes += [[record objectForKey:@"bytes"] doubleValue];
        decode += [[record objectForKey:@"decodeMs"] doubleValue];
        fetch += [[record objectForKey:@"fetchMs"] doubleValue];
        mainSum += [[record objectForKey:@"mainMs"] doubleValue];
        if ([[record objectForKey:@"ok"] boolValue]) successes += 1;
        if ([[record objectForKey:@"disk"] boolValue]) diskHits += 1;
        PPPerfLog(@"PERF_IMAGE_ITEM pass=%@ index=%lu kind=%@ total_ms=%.1f fetch_ms=%.1f decode_ms=%.1f main_ms=%.1f bytes=%lu status=%ld disk=%d ok=%d",
                  label, (unsigned long)[[record objectForKey:@"index"] unsignedIntegerValue], [record objectForKey:@"kind"],
                  ms, [[record objectForKey:@"fetchMs"] doubleValue], [[record objectForKey:@"decodeMs"] doubleValue],
                  [[record objectForKey:@"mainMs"] doubleValue], (unsigned long)[[record objectForKey:@"bytes"] unsignedIntegerValue],
                  (long)[[record objectForKey:@"status"] integerValue], [[record objectForKey:@"disk"] boolValue] ? 1 : 0,
                  [[record objectForKey:@"ok"] boolValue] ? 1 : 0);
    }
    NSUInteger count = [records count];
    double divisor = count > 0 ? (double)count : 1.0;
    double p50 = [self percentile:allMs fraction:0.50];
    double p90 = [self percentile:allMs fraction:0.90];
    PPPerfLog(@"PERF_IMAGE_%@ count=%lu ok=%lu disk=%lu first_ms=%.1f first6_ms=%.1f total_ms=%.1f p50_ms=%.1f p90_ms=%.1f avg_bytes=%.0f avg_fetch_ms=%.1f avg_decode_ms=%.1f avg_main_ms=%.2f main_total_ms=%.1f peak_rss_mb=%.1f",
              label, (unsigned long)count, (unsigned long)successes, (unsigned long)diskHits, first, firstSixSingle,
              total, p50, p90, bytes / divisor, fetch / divisor, decode / divisor,
              mainSum / divisor, mainSum, peak);
    return @{@"count": @(count), @"ok": @(successes), @"disk": @(diskHits)};
}

- (void)runImageBenchmark {
    NSArray *tasks = [self imageTasks];
    NSUInteger avatars = 0;
    for (NSDictionary *task in tasks) if ([[task objectForKey:@"kind"] isEqualToString:@"avatar"]) avatars += 1;
    [_runner check:@"perf_image_samples" condition:([tasks count] == 30 && avatars == 10)
            detail:[NSString stringWithFormat:@"tasks=%lu avatars=%lu", (unsigned long)[tasks count], (unsigned long)avatars]];
    PPPerfLog(@"PERF_IMAGE_SAMPLE covers=20 avatars=%lu", (unsigned long)avatars);
    if ([tasks count] == 0) return;
    [NSThread sleepForTimeInterval:1.0];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPImageCache sharedCache] clearDiskCache];
    NSDictionary *cold = [self runImagePass:tasks label:@"COLD"];
    [[PPImageCache sharedCache] clearMemoryCache];
    NSDictionary *hot = [self runImagePass:tasks label:@"DISK"];
    [_runner check:@"perf_image_cold_complete" condition:([[cold objectForKey:@"ok"] unsignedIntegerValue] == [tasks count])
            detail:[NSString stringWithFormat:@"%@/%lu", [cold objectForKey:@"ok"], (unsigned long)[tasks count]]];
    [_runner check:@"perf_image_disk_hits" condition:([[hot objectForKey:@"disk"] unsignedIntegerValue] == [tasks count])
            detail:[NSString stringWithFormat:@"%@/%lu", [hot objectForKey:@"disk"], (unsigned long)[tasks count]]];
}

- (UINavigationController *)homeNavigationController {
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    __block UINavigationController *nav = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
            PPRootTabBarController *root = (PPRootTabBarController *)window.rootViewController;
            for (UIViewController *controller in root.viewControllers) {
                if ([controller isKindOfClass:[UINavigationController class]]) [(UINavigationController *)controller popToRootViewControllerAnimated:NO];
            }
            root.selectedIndex = 0;
            nav = [root.viewControllers objectAtIndex:0];
        }
    });
    return nav;
}

- (PPVideoDetailViewController *)startupWithBVID:(NSString *)bvid
                                              aid:(long long)aid
                                              cid:(long long)cid
                                               qn:(NSInteger)qn
                                         cacheCold:(BOOL)cacheCold
                                               nav:(UINavigationController *)nav
                                        totalMsOut:(double *)totalMsOut {
    PPPreferences *preferences = [PPPreferences sharedPreferences];
    preferences.defaultQuality = qn;
    if (cacheCold) {
        [[PPVideoAccelCache sharedCache] clearAllCache];
        [[PPVideoAccelCache sharedCache] flushDiskOperations];
    }
    NSString *label = [NSString stringWithFormat:@"video_qn%ld_%@", (long)qn, cacheCold ? @"cold" : @"hot"];
    PPPerfTraceBegin(label);
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid aid:aid cid:cid];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
    BOOL ready = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:48.0];
    double total = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
    if (totalMsOut != NULL) *totalMsOut = total;
    PPPlayerController *player = [detail valueForKey:@"_player"];
    PPPerfLog(@"PERF_VIDEO qn=%ld cache=%@ ready=%d total_ms=%.1f player_prepare_ready_ms=%.1f route=%@ quality=%@ rss_mb=%.1f",
              (long)qn, cacheCold ? @"cold" : @"hot", ready ? 1 : 0, total, player.lastStartupMilliseconds,
              detail.currentRouteName, detail.displayedQualityLabel, [PPProcessMetrics residentMegabytes]);
    PPPerfTraceEnd();
    return ready ? detail : nil;
}

- (void)popDetail:(UINavigationController *)nav {
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
    [NSThread sleepForTimeInterval:0.8];
}

- (void)runVideoBenchmark {
    UINavigationController *nav = [self homeNavigationController];
    if (nav == nil) { [_runner check:@"perf_video_nav" condition:NO detail:@"no nav"]; return; }
    PPPreferences *preferences = [PPPreferences sharedPreferences];
    NSInteger oldQN = preferences.defaultQuality;
    BOOL oldResume = preferences.autoResume;
    BOOL oldNext = preferences.autoPlayNext;
    preferences.autoResume = NO;
    preferences.autoPlayNext = NO;
    NSString *bvid = @"BV16EmUz3EH1";
    PPVideoViewInfo *seed = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
    long long aid = seed.aid;
    long long cid = seed.cid;
    NSUInteger readyCount = 0;
    NSArray *steps = @[@16, @16, @64, @64];
    PPVideoDetailViewController *detail = nil;
    for (NSUInteger i = 0; i < [steps count]; i++) {
        NSInteger qn = [[steps objectAtIndex:i] integerValue];
        BOOL cold = (i % 2 == 0);
        double total = 0.0;
        detail = [self startupWithBVID:bvid aid:aid cid:cid qn:qn cacheCold:cold nav:nav totalMsOut:&total];
        if (detail != nil) readyCount += 1;
        if (i + 1 < [steps count]) [self popDetail:nav];
    }
    [_runner check:@"perf_video_startups" condition:(readyCount == 4) detail:[NSString stringWithFormat:@"ready=%lu/4", (unsigned long)readyCount]];

    if (detail != nil) {
        PPPlayerController *player = [detail valueForKey:@"_player"];
        NSTimeInterval duration = player.duration;
        NSTimeInterval target = duration > 90.0 ? 37.0 : MAX(1.0, duration * 0.35);
        __block BOOL seekFinished = NO;
        __block BOOL seekOK = NO;
        __block double seekMs = -1.0;
        PPPerfTraceBegin(@"seek_qn64");
        CFAbsoluteTime seekStart = CFAbsoluteTimeGetCurrent();
        dispatch_sync(dispatch_get_main_queue(), ^{
            [player seekToTime:target completion:^(BOOL finished, NSTimeInterval ms) {
                seekOK = finished;
                seekMs = (CFAbsoluteTimeGetCurrent() - seekStart) * 1000.0;
                seekFinished = YES;
            }];
        });
        [self waitUntil:^BOOL{ return seekFinished; } timeout:20.0];
        PPPerfLog(@"PERF_SEEK qn=64 target=%.2f finished=%d callback_ok=%d total_ms=%.1f player_ms=%.1f", target, seekFinished ? 1 : 0, seekOK ? 1 : 0, seekMs, player.lastSeekMilliseconds);
        PPPerfTraceEnd();
        [_runner check:@"perf_seek" condition:(seekFinished && seekOK) detail:[NSString stringWithFormat:@"ms=%.1f", seekMs]];

        NSArray *related = [[PPVideoAPI sharedAPI] relatedVideosForBVID:bvid error:NULL];
        PPFeedVideoItem *nextItem = nil;
        for (PPFeedVideoItem *item in related) {
            if ([item.bvid length] > 0 && ![item.bvid isEqualToString:bvid]) { nextItem = item; break; }
        }
        NSString *next = nextItem.bvid;
        if (next != nil) {
            PPPerfTraceBegin(@"switch_qn64");
            CFAbsoluteTime switchStart = CFAbsoluteTimeGetCurrent();
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail loadVideoWithBVID:next aid:nextItem.aid cid:nextItem.cid]; });
            BOOL switched = [self waitUntil:^BOOL{ return [detail.bvid isEqualToString:next] && detail.playerReady; } timeout:48.0];
            double switchMs = (CFAbsoluteTimeGetCurrent() - switchStart) * 1000.0;
            PPPerfLog(@"PERF_SWITCH qn=64 ready=%d total_ms=%.1f route=%@ quality=%@", switched ? 1 : 0, switchMs, detail.currentRouteName, detail.displayedQualityLabel);
            PPPerfTraceEnd();
            [_runner check:@"perf_switch" condition:switched detail:[NSString stringWithFormat:@"ms=%.1f", switchMs]];
        } else {
            [_runner check:@"perf_switch_sample" condition:NO detail:@"no related video"];
        }
    }
    [self popDetail:nav];
    preferences.defaultQuality = oldQN;
    preferences.autoResume = oldResume;
    preferences.autoPlayNext = oldNext;
}

- (void)runSwitchAfterWatch4sBenchmark {
    UINavigationController *nav = [self homeNavigationController];
    if (nav == nil) return;
    PPPreferences *prefs = [PPPreferences sharedPreferences];
    BOOL oldResume = prefs.autoResume;
    BOOL oldNext = prefs.autoPlayNext;
    prefs.autoResume = NO;
    prefs.autoPlayNext = YES;
    NSString *bvid = @"BV16EmUz3EH1";
    PPVideoViewInfo *seed = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
    double firstTotal = 0.0;
    PPVideoDetailViewController *detail = [self startupWithBVID:bvid aid:seed.aid cid:seed.cid qn:64 cacheCold:NO nav:nav totalMsOut:&firstTotal];
    if (detail != nil) {
        PPPlayerController *player = [detail valueForKey:@"_player"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [player play]; });
        [NSThread sleepForTimeInterval:4.0];
        NSArray *related = [[PPVideoAPI sharedAPI] relatedVideosForBVID:bvid error:NULL];
        PPFeedVideoItem *nextItem = nil;
        for (PPFeedVideoItem *item in related) {
            if ([item.bvid length] > 0 && ![item.bvid isEqualToString:bvid]) { nextItem = item; break; }
        }
        if (nextItem != nil) {
            PPPerfTraceBegin(@"switch_watch4s_qn64");
            CFAbsoluteTime st = CFAbsoluteTimeGetCurrent();
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail loadVideoWithBVID:nextItem.bvid aid:nextItem.aid cid:nextItem.cid]; });
            BOOL ok = [self waitUntil:^BOOL{ return [detail.bvid isEqualToString:nextItem.bvid] && detail.playerReady; } timeout:48.0];
            double ms = (CFAbsoluteTimeGetCurrent() - st) * 1000.0;
            PPPerfLog(@"PERF_SWITCH_WATCH4 qn=64 ready=%d total_ms=%.1f route=%@ quality=%@ rss_mb=%.1f", ok?1:0, ms, detail.currentRouteName, detail.displayedQualityLabel, [PPProcessMetrics residentMegabytes]);
            PPPerfTraceEnd();
            [_runner check:@"perf_switch_watch4" condition:ok detail:[NSString stringWithFormat:@"ms=%.1f", ms]];
        }
    }
    [self popDetail:nav];
    prefs.autoResume = oldResume;
    prefs.autoPlayNext = oldNext;
}

- (void)runHomeFirstScreenBenchmark {
    UINavigationController *nav = [self homeNavigationController];
    if (nav == nil) return;
    PPHomeViewController *home = [nav.viewControllers objectAtIndex:0];
    PPPreferences *prefs = [PPPreferences sharedPreferences];
    BOOL oldDouble = [prefs isDoubleColumnForChannel:PPLayoutChannelRecommend];
    [prefs setDoubleColumn:YES forChannel:PPLayoutChannelRecommend];
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPImageCache sharedCache] clearDiskCache];
    [NSThread sleepForTimeInterval:0.8];
    PPPerfTraceBegin(@"home_firstscreen");
    CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
    dispatch_sync(dispatch_get_main_queue(), ^{
        [home selectChannel:0];
        [home reloadForLayoutChange];
    });
    __block NSInteger loaded = 0;
    BOOL done = [self waitUntil:^BOOL{
        __block NSInteger count = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *table = [home valueForKey:@"_tableView"];
            [table layoutIfNeeded];
            NSArray *cells = [table visibleCells];
            for (UITableViewCell *cell in cells) {
                if ([cell isKindOfClass:NSClassFromString(@"PPVideoGridCell")]) {
                    PPImageView *left = [cell valueForKey:@"_leftCover"];
                    PPImageView *right = [cell valueForKey:@"_rightCover"];
                    if (left.image != nil) count += 1;
                    if (right.image != nil) count += 1;
                    if (count >= 6) break;
                }
            }
        });
        loaded = count;
        return count >= 6;
    } timeout:20.0];
    double ms = (CFAbsoluteTimeGetCurrent() - start) * 1000.0;
    PPPerfLog(@"PERF_HOME_FIRSTSCREEN ready=%d loaded=%ld total_ms=%.1f rss_mb=%.1f", done?1:0, (long)loaded, ms, [PPProcessMetrics residentMegabytes]);
    PPPerfTraceEnd();
    [_runner check:@"perf_home_firstscreen" condition:done detail:[NSString stringWithFormat:@"ms=%.1f loaded=%ld", ms, (long)loaded]];
    // Scroll away and back: with a larger RAM pool, returning to the top should be instant.
    __block double backMs = -1.0;
    __block BOOL backOK = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *table = [home valueForKey:@"_tableView"];
        [table setContentOffset:CGPointMake(0.0, 900.0) animated:NO];
        [table layoutIfNeeded];
    });
    [NSThread sleepForTimeInterval:0.2];
    CFAbsoluteTime backStart = CFAbsoluteTimeGetCurrent();
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *table = [home valueForKey:@"_tableView"];
        [table setContentOffset:CGPointZero animated:NO];
        [table layoutIfNeeded];
    });
    backOK = [self waitUntil:^BOOL{
        __block NSInteger count = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *table = [home valueForKey:@"_tableView"];
            for (UITableViewCell *cell in [table visibleCells]) {
                if ([cell isKindOfClass:NSClassFromString(@"PPVideoGridCell")]) {
                    PPImageView *left = [cell valueForKey:@"_leftCover"];
                    PPImageView *right = [cell valueForKey:@"_rightCover"];
                    if (left.image != nil) count += 1;
                    if (right.image != nil) count += 1;
                }
            }
        });
        return count >= 6;
    } timeout:10.0];
    backMs = (CFAbsoluteTimeGetCurrent() - backStart) * 1000.0;
    PPPerfLog(@"PERF_HOME_SCROLLBACK ready=%d ms=%.1f rss_mb=%.1f", backOK?1:0, backMs, [PPProcessMetrics residentMegabytes]);
    [_runner check:@"perf_home_scrollback" condition:backOK detail:[NSString stringWithFormat:@"ms=%.1f", backMs]];
    [prefs setDoubleColumn:oldDouble forChannel:PPLayoutChannelRecommend];
}

- (void)runNetworkProbeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    NSArray *items = [self collectHomeItems];
    NSString *imageURL = nil;
    for (PPFeedVideoItem *item in items) {
        if ([item.pic length] > 0) { imageURL = [PPImageCache normalizedJPEGURLString:item.pic width:320 height:200]; break; }
    }
    NSArray *urls = @[@"https://api.bilibili.com/x/web-interface/nav", imageURL ?: @""];
    for (NSUInteger kind = 0; kind < [urls count]; kind++) {
        NSString *base = [urls objectAtIndex:kind];
        if ([base length] == 0) continue;
        NSMutableArray *tlsValues = [NSMutableArray array];
        NSMutableArray *firstValues = [NSMutableArray array];
        NSUInteger successes = 0;
        for (NSUInteger i = 0; i < 10; i++) {
            NSString *url = [base stringByAppendingFormat:@"%@pp_perf_tls=%lu", [base rangeOfString:@"?"].location == NSNotFound ? @"?" : @"&", (unsigned long)i];
            LNKRequest *request = [LNKRequest requestWithURL:url];
            request.timeout = 20.0;
            request.connectTimeout = 10.0;
            [request setHeader:@"close" forName:@"Connection"];
            [request setHeader:@"gzip" forName:@"Accept-Encoding"];
            dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
            __block LNKResponse *response = nil;
            [[PPNetworkClient sharedClient].controlClient sendRequest:request completion:^(LNKResponse *r, NSData *d, NSError *e) {
                (void)d; (void)e; response = r; dispatch_semaphore_signal(semaphore);
            }];
            dispatch_semaphore_wait(semaphore, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(25.0 * NSEC_PER_SEC)));
            if (response.statusCode == 200) {
                successes += 1;
                double handshake = MAX(0.0, response.metrics.tls - response.metrics.connect) * 1000.0;
                [tlsValues addObject:@(handshake)];
                [firstValues addObject:@(response.metrics.firstByte * 1000.0)];
                PPPerfLog(@"PERF_TLS_PROBE kind=%@ index=%lu handshake_ms=%.1f tls_total_ms=%.1f first_ms=%.1f", kind == 0 ? @"api" : @"image", (unsigned long)i, handshake, response.metrics.tls * 1000.0, response.metrics.firstByte * 1000.0);
            }
        }
        PPPerfLog(@"PERF_TLS_SUMMARY kind=%@ ok=%lu/10 handshake_p50_ms=%.1f handshake_p90_ms=%.1f first_p50_ms=%.1f", kind == 0 ? @"api" : @"image", (unsigned long)successes, [self percentile:tlsValues fraction:0.50], [self percentile:tlsValues fraction:0.90], [self percentile:firstValues fraction:0.50]);
        [_runner check:[NSString stringWithFormat:@"perf_tls_%@", kind == 0 ? @"api" : @"image"] condition:(successes >= 8) detail:[NSString stringWithFormat:@"ok=%lu", (unsigned long)successes]];
    }
}
- (void)runHostProbeWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    NSArray *items = [self collectHomeItems];
    NSArray *hosts = @[@"i0.hdslb.com", @"i1.hdslb.com", @"i2.hdslb.com"];
    NSUInteger attempts = 0, successes = 0, identical = 0;
    for (NSUInteger i = 0; i < [items count] && i < 10; i++) {
        PPFeedVideoItem *item = [items objectAtIndex:i];
        NSString *normalized = [PPImageCache normalizedJPEGURLString:item.pic width:240 height:150];
        NSURL *source = [NSURL URLWithString:normalized];
        if (source == nil) continue;
        NSData *reference = nil;
        for (NSString *host in hosts) {
            NSString *url = [NSString stringWithFormat:@"https://%@%@", host, source.path ?: @"/"];
            NSInteger status = -1;
            NSError *error = nil;
            NSData *data = [[PPNetworkClient sharedClient] GETDataSynchronousURL:url headers:@{@"Accept-Encoding": @"identity", @"User-Agent": @"Mozilla/5.0"} timeout:20.0 statusCode:&status responseHeaders:NULL error:&error];
            attempts += 1;
            if (error == nil && status == 200 && [data length] > 2) successes += 1;
            if ([host isEqualToString:@"i0.hdslb.com"]) reference = data;
            else if (reference != nil && [reference isEqualToData:data]) identical += 1;
            PPPerfLog(@"PERF_HOST_PROBE index=%lu host=%@ status=%ld bytes=%lu", (unsigned long)i, host, (long)status, (unsigned long)[data length]);
        }
    }
    PPPerfLog(@"PERF_HOST_SUMMARY ok=%lu/%lu identical_pairs=%lu/20", (unsigned long)successes, (unsigned long)attempts, (unsigned long)identical);
    [_runner check:@"perf_image_host_equivalence" condition:(attempts == 30 && successes == 30 && identical == 20) detail:[NSString stringWithFormat:@"ok=%lu/%lu same=%lu", (unsigned long)successes, (unsigned long)attempts, (unsigned long)identical]];
}
- (void)runMemoryWarningBenchmark {
    UIApplication *app = [UIApplication sharedApplication];
    id<UIApplicationDelegate> delegate = app.delegate;
    NSUInteger imageBefore = [[PPImageCache sharedCache] currentMemoryUsageBytes];
    PPVideoAccelCache *vcache = [PPVideoAccelCache sharedCache];
    unsigned long long videoBefore = [vcache respondsToSelector:@selector(currentRAMUsageBytes)] ? [vcache currentRAMUsageBytes] : 0;
    double rssBefore = [PPProcessMetrics residentMegabytes];
    if ([delegate respondsToSelector:@selector(applicationDidReceiveMemoryWarning:)]) {
        [delegate applicationDidReceiveMemoryWarning:app];
    }
    [NSThread sleepForTimeInterval:0.15];
    double rssAfter = [PPProcessMetrics residentMegabytes];
    NSUInteger imageAfter = [[PPImageCache sharedCache] currentMemoryUsageBytes];
    unsigned long long videoAfter = [vcache respondsToSelector:@selector(currentRAMUsageBytes)] ? [vcache currentRAMUsageBytes] : 0;
    PPPerfLog(@"PERF_MEMWARN image_before=%lu video_before=%llu rss_before=%.1f image_after=%lu video_after=%llu rss_after=%.1f rss_drop=%.1f",
              (unsigned long)imageBefore, videoBefore, rssBefore, (unsigned long)imageAfter, videoAfter, rssAfter, rssBefore - rssAfter);
    [_runner check:@"perf_memwarn_image_cleared" condition:(imageAfter == 0) detail:[NSString stringWithFormat:@"%lu->%lu", (unsigned long)imageBefore, (unsigned long)imageAfter]];
    [_runner check:@"perf_memwarn_video_ram_cleared" condition:(videoAfter == 0) detail:[NSString stringWithFormat:@"%llu->%llu", videoBefore, videoAfter]];
    [_runner check:@"perf_memwarn_rss_no_growth" condition:(rssAfter <= rssBefore + 0.5) detail:[NSString stringWithFormat:@"%.1f->%.1f", rssBefore, rssAfter]];
}

- (void)runWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    curl_version_info_data *version = curl_version_info(CURLVERSION_NOW);
    unsigned long features = version != NULL ? (unsigned long)version->features : 0UL;
    PPPerfLog(@"PERF_RUNTIME curl=%@ http2=%d features=0x%lx", version && version->version ? [NSString stringWithUTF8String:version->version] : @"?",
              (features & CURL_VERSION_HTTP2) ? 1 : 0, features);
    [self runImageBenchmark];
    [self runHomeFirstScreenBenchmark];
    [self runVideoBenchmark];
    [self runSwitchAfterWatch4sBenchmark];
    [self runMemoryWarningBenchmark];
}

@end
#endif