#ifdef ENABLE_AUTOTEST

#import "PPAutotestRunner.h"
#import "PPAutotestPhase1A.h"
#import "PPVideoAPI.h"
#import "PPFeedAPI.h"
#import "PPReplyAPI.h"
#import "PPVideoDetailViewController.h"
#import "PPVideoProxyServer.h"
#import "PPVideoAccelCache.h"
#import "PPPreferences.h"
#import "PPProgressStore.h"
#import "PPRiskInit.h"
#import "PPWbiSigner.h"
#import "PPProcessMetrics.h"
#import "PPSpaceViewController.h"
#import "PPTheme.h"
#import <UIKit/UIKit.h>
#import <stdarg.h>

static NSString * const PPAT1ALogPath = @"/var/mobile/PiliPlusIOS6.log";

static void PPAT1ALog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPAT1ALogPath];
    if (handle == nil) {
        [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:PPAT1ALogPath atomically:YES];
    } else {
        @try {
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        } @finally {
            [handle closeFile];
        }
    }
}

@interface PPPhase1ATester () {
    PPAutotestRunner *__weak _runner;
}
- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout;
@end

@interface PPVideoDetailViewController (PPPhase1AInternal)
- (void)handlePlaybackFailure;
@end

@implementation PPPhase1ATester

+ (instancetype)sharedTester {
    static PPPhase1ATester *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPhase1ATester alloc] init];
    }
    return shared;
}

- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout {
    NSTimeInterval deadline = CFAbsoluteTimeGetCurrent() + timeout;
    while (CFAbsoluteTimeGetCurrent() < deadline) {
        [_runner sampleMetrics];
        if (predicate != nil && predicate()) return YES;
        [NSThread sleepForTimeInterval:0.2];
    }
    return predicate != nil ? predicate() : NO;
}

- (void)runWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPAT1ALog(@"=== Phase 1-A checks ===");
    [_runner sampleMetrics];

    NSString *cdnURL = @"https://upos-sz-mirrorali.bilivideo.com/upgcxcode/a.mp4?x=1";
    NSString *rewritten = [PPPreferences applyCDNPreferenceToURLString:cdnURL mode:PPCDNModeTencent];
    [_runner check:@"cdn_only_upos_host_rewritten" condition:[rewritten isEqualToString:@"https://upos-sz-mirrorcos.bilivideo.com/upgcxcode/a.mp4?x=1"] detail:rewritten];
    NSString *akamaiURL = @"https://upos-hz-mirrorakam.akamaized.net/a.mp4?token=hdnts";
    [_runner check:@"cdn_akamai_host_never_rewritten" condition:[[PPPreferences applyCDNPreferenceToURLString:akamaiURL mode:PPCDNModeAli] isEqualToString:akamaiURL] detail:nil];
    NSString *mcdnURL = @"https://upos-hz-mirrorali.mcdn.bilivideo.cn:8080/a.mp4";
    [_runner check:@"cdn_mcdn_host_never_rewritten" condition:[[PPPreferences applyCDNPreferenceToURLString:mcdnURL mode:PPCDNModeHuawei] isEqualToString:mcdnURL] detail:nil];
    [_runner check:@"cdn_auto_never_rewrites" condition:[[PPPreferences applyCDNPreferenceToURLString:cdnURL mode:PPCDNModeAuto] isEqualToString:cdnURL] detail:nil];
    NSArray *akamaiModeCandidates = [PPPreferences applyCDNPreferenceToCandidates:@[cdnURL, akamaiURL] mode:PPCDNModeAkamai];
    [_runner check:@"cdn_akamai_mode_preserves_candidates" condition:([akamaiModeCandidates containsObject:cdnURL] && [akamaiModeCandidates containsObject:akamaiURL]) detail:nil];

    PPProgressStore *progressStore = [PPProgressStore sharedStore];
    [progressStore removePositionForBvid:@"PPATPROGRESS" cid:999001];
    BOOL stored = [progressStore setPosition:30.0 duration:100.0 bvid:@"PPATPROGRESS" cid:999001];
    NSTimeInterval resumed = [progressStore resumePositionForBvid:@"PPATPROGRESS" cid:999001];
    BOOL atEndRejected = ![progressStore setPosition:99.0 duration:100.0 bvid:@"PPATPROGRESS" cid:999001];
    [_runner check:@"progress_store_roundtrip" condition:(stored && fabs(resumed - 30.0) < 0.01) detail:[NSString stringWithFormat:@"resume=%.1f", resumed]];
    [_runner check:@"progress_near_end_not_resumed" condition:(atEndRejected && [progressStore resumePositionForBvid:@"PPATPROGRESS" cid:999001] == 0.0) detail:nil];
    [progressStore removePositionForBvid:@"PPATPROGRESS" cid:999001];

    NSError *riskError = nil;
    BOOL riskOK = [[PPRiskInit sharedInitializer] initializeIfNeededWithError:&riskError];
    [_runner check:@"phase1a_risk_init" condition:riskOK detail:(riskOK ? [[PPRiskInit sharedInitializer] buvidSource] : [NSString stringWithFormat:@"error=%ld", (long)[riskError code]])];
    NSError *wbiError = nil;
    BOOL wbiOK = [[PPWbiSigner sharedSigner] fetchMixinKeyWithError:&wbiError];
    [_runner check:@"phase1a_wbi_key" condition:wbiOK detail:wbiOK ? @"cached" : [NSString stringWithFormat:@"error=%ld", (long)[wbiError code]]];

    NSString *bvid = @"BV16EmUz3EH1";
    PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
    [_runner check:@"phase1a_view_info" condition:(view != nil) detail:view ? [NSString stringWithFormat:@"aid=%lld cid=%lld pages=%lu", view.aid, view.cid, (unsigned long)[view.pages count]] : @"nil"];
    if (view == nil) {
        PPAT1ALog(@"PHASE1A_ABORT no view info");
        return;
    }
    [_runner check:@"view_detail_fields" condition:([view.title length] > 0 && [view.pic length] > 0 && [view.ownerName length] > 0 && view.ownerMid > 0) detail:[NSString stringWithFormat:@"owner_mid=%lld", view.ownerMid]];
    [_runner check:@"view_readonly_stats" condition:(view.viewCount > 0 && view.replyCount >= 0) detail:[NSString stringWithFormat:@"view=%lld like=%lld coin=%lld fav=%lld reply=%lld", view.viewCount, view.likeCount, view.coinCount, view.favoriteCount, view.replyCount]];
    long long cid = view.cid;
    if ([view.pages count] > 0) {
        PPVideoPageInfo *page = [view.pages objectAtIndex:0];
        if (page.cid > 0) cid = page.cid;
    }
    NSArray *routes = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:bvid cid:cid qn:64 error:NULL];
    for (PPVideoPlayRouteResult *r in routes) PPAT1ALog(@"PHASE1A_ROUTE %@", [r compactSummary]);
    PPVideoPlayRouteResult *routeA = [[PPVideoAPI sharedAPI] playableRouteFromResults:routes preferredOrder:@[@"A", @"C", @"B"] excluding:nil];
    [_runner check:@"single_segment_route_a_selected" condition:([routeA.routeName isEqualToString:@"A"] && routeA.durlCount == 1 && routeA.isMP4) detail:routeA ? [routeA compactSummary] : @"nil"];
    PPVideoPlayRouteResult *routeAfterAFailure = [[PPVideoAPI sharedAPI] playableRouteFromResults:routes preferredOrder:@[@"A", @"C", @"B"] excluding:[NSSet setWithObject:@"A"]];
    [_runner check:@"fallback_order_a_then_c" condition:[routeAfterAFailure.routeName isEqualToString:@"C"] detail:routeAfterAFailure ? [routeAfterAFailure compactSummary] : @"nil"];

    UIWindow *originalWindow = [[UIApplication sharedApplication] keyWindow];
    __block UIWindow *testWindow = nil;
    __block UINavigationController *testNav = nil;
    __block PPVideoDetailViewController *detail = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        testWindow = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
        UIViewController *blank = [[UIViewController alloc] init];
        blank.view.backgroundColor = [UIColor whiteColor];
        testNav = [[UINavigationController alloc] initWithRootViewController:blank];
        testNav.navigationBar.tintColor = [PPTheme pinkColor];
        testWindow.rootViewController = testNav;
        [testWindow makeKeyAndVisible];
        detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
        [testNav pushViewController:detail animated:NO];
    });

    BOOL started = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"720P"]); } timeout:42.0];
    [_runner check:@"phase1a_720p_start" condition:started detail:[NSString stringWithFormat:@"label=%@ route=%@ attempts=%lu", detail.displayedQualityLabel, detail.currentRouteName, (unsigned long)detail.currentRouteAttempts]];
    if (!started) {
        PPAT1ALog(@"PHASE1A_720P_START_FAILED label=%@ route=%@ ready=%d", detail.displayedQualityLabel, detail.currentRouteName, detail.playerReady ? 1 : 0);
        dispatch_sync(dispatch_get_main_queue(), ^{ [testNav popViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:1.0];
        PPVideoProxyServer *failedProxy = [PPVideoProxyServer sharedServer];
        [failedProxy invalidateAll];
        [failedProxy stop];
        dispatch_sync(dispatch_get_main_queue(), ^{
            testWindow.hidden = YES;
            [originalWindow makeKeyAndVisible];
        });
        return;
    }
    PPAT1ALog(@"PHASE1A_720P_START label=%@ route=%@ attempts=%lu", detail.displayedQualityLabel, detail.currentRouteName, (unsigned long)detail.currentRouteAttempts);
    BOOL progressed = [self waitUntil:^BOOL{ return ([detail playbackTime] >= 1.5); } timeout:15.0];
    [_runner check:@"player_progress_playing" condition:progressed detail:[NSString stringWithFormat:@"time=%.2f", detail.playbackTime]];

    // Diagnostic: compare the cached head chunk with a fresh upstream copy.
    PPVideoAccelCache *cacheDiag = [PPVideoAccelCache sharedCache];
    NSString *playCacheKey = [PPVideoAccelCache mediaKeyForBvid:bvid cid:cid qn:64];
    NSUInteger diagLen = 0;
    long long diagTotal = 0;
    NSData *diagCached = nil;
    for (int diagWait = 0; diagWait < 50; diagWait++) {
        diagCached = [cacheDiag cachedDataForMediaKey:playCacheKey offset:0 maxLength:262144 outLength:&diagLen totalLength:&diagTotal];
        if (diagCached != nil) break;
        [NSThread sleepForTimeInterval:0.2];
    }
    PPAT1ALog(@"PHASE1A_CACHE_AFTER_PLAY usage=%llu hits=%lu misses=%lu chunk_len=%lu total=%lld", cacheDiag.currentDiskUsageBytes, (unsigned long)cacheDiag.hitCount, (unsigned long)cacheDiag.missCount, (unsigned long)diagLen, diagTotal);
    if (diagCached != nil) {
        PPVideoProxyServer *diagProxy = [PPVideoProxyServer sharedServer];
        NSDictionary *diagReg = [diagProxy registerURLs:routeA.candidateURLs headers:nil contentType:@"video/mp4" cacheKey:nil];
        NSString *diagLocal = [diagReg objectForKey:@"localURL"];
        if ([diagLocal length] > 0) {
            NSMutableURLRequest *diagReq = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:diagLocal]];
            [diagReq setValue:@"bytes=0-262143" forHTTPHeaderField:@"Range"];
            [diagReq setTimeoutInterval:40.0];
            NSHTTPURLResponse *diagResp = nil;
            NSData *diagRef = [NSURLConnection sendSynchronousRequest:diagReq returningResponse:&diagResp error:NULL];
            BOOL equal = (diagResp.statusCode == 206 && diagRef != nil && [diagRef isEqualToData:diagCached]);
            const unsigned char *rb = (const unsigned char *)[diagRef bytes];
            const unsigned char *cb = (const unsigned char *)[diagCached bytes];
            PPAT1ALog(@"PHASE1A_CACHE_INTEGRITY equal=%d ref_status=%ld ref_len=%lu cached_len=%lu ref_head=%02x%02x%02x%02x cached_head=%02x%02x%02x%02x", equal ? 1 : 0, (long)diagResp.statusCode, (unsigned long)[diagRef length], (unsigned long)[diagCached length], rb ? rb[0] : 0, rb ? rb[1] : 0, rb ? rb[2] : 0, rb ? rb[3] : 0, cb ? cb[0] : 0, cb ? cb[1] : 0, cb ? cb[2] : 0, cb ? cb[3] : 0);
            NSString *diagToken = [diagReg objectForKey:@"token"];
            if ([diagToken length] > 0) [diagProxy invalidateToken:diagToken];
        }
    }

    NSMutableArray *observedRates = [NSMutableArray array];
    for (int i = 0; i < 6; i++) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail cycleSpeed:nil]; });
        [NSThread sleepForTimeInterval:0.2];
        [observedRates addObject:@([detail playbackRate])];
    }
    NSArray *requiredRates = @[@0.5f, @0.75f, @1.0f, @1.25f, @1.5f, @2.0f];
    BOOL allRates = YES;
    for (NSNumber *required in requiredRates) {
        BOOL found = NO;
        for (NSNumber *observed in observedRates) {
            if (fabsf([observed floatValue] - [required floatValue]) < 0.02f) { found = YES; break; }
        }
        if (!found) allRates = NO;
    }
    [_runner check:@"player_speed_0_5_to_2_0" condition:(allRates && fabsf([detail playbackRate] - 1.0f) < 0.02f) detail:[observedRates componentsJoinedByString:@","]];
    PPAT1ALog(@"PHASE1A_SPEED rates=%@ final=%.2f", [observedRates componentsJoinedByString:@","], [detail playbackRate]);

    NSTimeInterval beforeSeek = [detail playbackTime];
    dispatch_sync(dispatch_get_main_queue(), ^{ [detail seekBy:15.0]; });
    BOOL seekOK = [self waitUntil:^BOOL{ return (detail.lastSeekMilliseconds > 0.0 && [detail playbackTime] >= beforeSeek + 12.0); } timeout:22.0];
    [_runner check:@"player_seek_15s_resumes" condition:seekOK detail:[NSString stringWithFormat:@"before=%.1f after=%.1f seek_ms=%.0f", beforeSeek, [detail playbackTime], detail.lastSeekMilliseconds]];
    PPAT1ALog(@"PHASE1A_SEEK before=%.1f after=%.1f completion_ms=%.0f", beforeSeek, [detail playbackTime], detail.lastSeekMilliseconds);
    NSTimeInterval savedLocal = [[PPProgressStore sharedStore] resumePositionForBvid:bvid cid:cid];
    [_runner check:@"local_progress_recorded" condition:(savedLocal >= 3.0) detail:[NSString stringWithFormat:@"saved=%.1f", savedLocal]];

    dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
    [NSThread sleepForTimeInterval:0.25];
    BOOL enteredFullscreen = detail.isFullscreenMode;
    BOOL statusHidden = [[UIApplication sharedApplication] isStatusBarHidden];
    dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
    [NSThread sleepForTimeInterval:0.25];
    BOOL exitedFullscreen = !detail.isFullscreenMode;
    BOOL statusRestored = ![[UIApplication sharedApplication] isStatusBarHidden];
    [_runner check:@"fullscreen_enter_landscape" condition:(enteredFullscreen && statusHidden) detail:[NSString stringWithFormat:@"is_fullscreen=%d status_hidden=%d", enteredFullscreen ? 1 : 0, statusHidden ? 1 : 0]];
    [_runner check:@"fullscreen_exit_restores" condition:(exitedFullscreen && statusRestored) detail:[NSString stringWithFormat:@"exited=%d status_restored=%d", exitedFullscreen ? 1 : 0, statusRestored ? 1 : 0]];
    PPAT1ALog(@"PHASE1A_FULLSCREEN entered=%d exited=%d status_restored=%d", enteredFullscreen ? 1 : 0, exitedFullscreen ? 1 : 0, statusRestored ? 1 : 0);

    NSUInteger attemptsBeforeFailover = detail.currentRouteAttempts;
    BOOL initialRouteWasA = [detail.currentRouteName isEqualToString:@"A"];
    BOOL fallbackVerified = NO;
    if (initialRouteWasA) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail handlePlaybackFailure]; });
        fallbackVerified = [self waitUntil:^BOOL{
            return (detail.currentRouteAttempts > attemptsBeforeFailover && [detail.currentRouteName isEqualToString:@"C"] && detail.playerReady);
        } timeout:38.0];
        [_runner check:@"route_a_failure_auto_switches_to_c" condition:fallbackVerified detail:[NSString stringWithFormat:@"route=%@ attempts=%lu->%lu label=%@", detail.currentRouteName, (unsigned long)attemptsBeforeFailover, (unsigned long)detail.currentRouteAttempts, detail.displayedQualityLabel]];
        PPAT1ALog(@"PHASE1A_FAILOVER forced route=%@ attempts=%lu->%lu ready=%d label=%@", detail.currentRouteName, (unsigned long)attemptsBeforeFailover, (unsigned long)detail.currentRouteAttempts, detail.playerReady ? 1 : 0, detail.displayedQualityLabel);
    } else {
        fallbackVerified = ([detail.currentRouteName isEqualToString:@"C"] && detail.currentRouteAttempts >= 2);
        [_runner check:@"route_a_failure_auto_switches_to_c" condition:fallbackVerified detail:[NSString stringWithFormat:@"observed during initial startup: route=%@ attempts=%lu", detail.currentRouteName, (unsigned long)detail.currentRouteAttempts]];
        PPAT1ALog(@"PHASE1A_FAILOVER observed initial route=%@ attempts=%lu ready=%d label=%@", detail.currentRouteName, (unsigned long)detail.currentRouteAttempts, detail.playerReady ? 1 : 0, detail.displayedQualityLabel);
    }
    NSTimeInterval tcStart = [detail playbackTime];
    BOOL tcProgress = [self waitUntil:^BOOL{ return ([detail playbackTime] >= tcStart + 1.0); } timeout:15.0];
    [_runner check:@"route_c_playback_progress" condition:tcProgress detail:[NSString stringWithFormat:@"after=%.2f", detail.playbackTime]];

    NSTimeInterval beforeQuality = [detail playbackTime];
    dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
    BOOL got360 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"360P"]); } timeout:45.0];
    [_runner check:@"quality_360p_real_server_quality" condition:got360 detail:[NSString stringWithFormat:@"label=%@ route=%@", detail.displayedQualityLabel, detail.currentRouteName]];
    if (got360) {
        [self waitUntil:^BOOL{ return ([detail playbackTime] >= beforeQuality - 6.0); } timeout:12.0];
    }
    NSTimeInterval afterQuality = [detail playbackTime];
    [_runner check:@"quality_switch_keeps_seek_position" condition:(got360 && fabs(afterQuality - beforeQuality) < 8.0) detail:[NSString stringWithFormat:@"before=%.1f after=%.1f", beforeQuality, afterQuality]];
    BOOL back720 = NO;
    if (got360) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
        back720 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"720P"]); } timeout:45.0];
    }
    [_runner check:@"quality_switch_back_720p" condition:back720 detail:[NSString stringWithFormat:@"label=%@ route=%@", detail.displayedQualityLabel, detail.currentRouteName]];
    PPAT1ALog(@"PHASE1A_QUALITY before=%.1f got360=%d after=%.1f back720=%d current=%@", beforeQuality, got360 ? 1 : 0, afterQuality, back720 ? 1 : 0, detail.displayedQualityLabel);

    BOOL gotComments = [self waitUntil:^BOOL{ return (detail.loadedCommentCount > 0); } timeout:25.0];
    if (!gotComments) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail reloadComments]; });
        gotComments = [self waitUntil:^BOOL{ return (detail.loadedCommentCount > 0); } timeout:25.0];
    }
    [_runner check:@"readonly_comments_loaded_in_detail" condition:gotComments detail:[NSString stringWithFormat:@"count=%ld", (long)detail.loadedCommentCount]];
    PPAT1ALog(@"PHASE1A_COMMENTS detail_count=%ld", (long)detail.loadedCommentCount);
    PPReplyResult *hotMain = [[PPReplyAPI sharedAPI] mainCommentsWithAid:view.aid mode:3 nextCursor:@"0" error:NULL];
    [_runner check:@"comment_main_hot_available" condition:(hotMain.apiCode == 0 && [hotMain.items count] > 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)hotMain.apiCode, (unsigned long)[hotMain.items count]]];
    BOOL latestOK = NO;
    NSString *latestPath = @"main-mode2";
    PPReplyResult *latestP1 = [[PPReplyAPI sharedAPI] mainCommentsWithAid:view.aid mode:2 paginationOffset:@"" error:NULL];
    NSString *latestDetail = @"";
    if (latestP1.apiCode == 0 && [latestP1.items count] > 0) {
        NSString *nextOffset = latestP1.nextOffset;
        PPReplyResult *latestP2 = [nextOffset length] > 0
            ? [[PPReplyAPI sharedAPI] mainCommentsWithAid:view.aid mode:2 paginationOffset:nextOffset error:NULL] : nil;
        latestOK = (latestP2 == nil || latestP2.apiCode == 0);
        latestDetail = [NSString stringWithFormat:@"p1=%lu next_offset_len=%lu p2=%lu code2=%ld", (unsigned long)[latestP1.items count], (unsigned long)[nextOffset length], (unsigned long)[latestP2.items count], (long)(latestP2 != nil ? latestP2.apiCode : 0)];
    } else {
        PPReplyResult *legacyPage1 = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:view.aid sort:1 page:1 size:20 error:NULL];
        PPReplyResult *legacyPage2 = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:view.aid sort:1 page:2 size:20 error:NULL];
        latestOK = (legacyPage1.apiCode == 0 && [legacyPage1.items count] > 0 && legacyPage2.apiCode == 0);
        latestDetail = [NSString stringWithFormat:@"main mode2 code=%ld fallback legacy-sort1 p1=%lu p2=%lu code2=%ld", (long)latestP1.apiCode, (unsigned long)[legacyPage1.items count], (unsigned long)[legacyPage2.items count], (long)legacyPage2.apiCode];
        latestPath = @"legacy-sort1";
    }
    [_runner check:@"comment_latest_paging" condition:latestOK detail:latestDetail];
    PPAT1ALog(@"PHASE1A_COMMENT_LATEST path=%@ %@", latestPath, latestDetail);
    PPReplyResult *wbiFallback = [[PPReplyAPI sharedAPI] wbiMainCommentsWithAid:view.aid pagination:@"" error:NULL];
    PPAT1ALog(@"PHASE1A_COMMENT_FALLBACK wbi_code=%ld count=%lu voucher=%d", (long)wbiFallback.apiCode, (unsigned long)[wbiFallback.items count], wbiFallback.vVoucherPresent ? 1 : 0);
    PPReplyResult *chosenMain = (hotMain.apiCode == 0 && [hotMain.items count] > 0)
        ? hotMain : [[PPReplyAPI sharedAPI] legacyCommentsWithAid:view.aid sort:1 page:1 size:20 error:NULL];
    BOOL threadOK = NO;
    for (PPReplyItem *item in chosenMain.items) {
        if (item.replyCount <= 0) continue;
        PPReplyResult *thread1 = [[PPReplyAPI sharedAPI] repliesWithAid:view.aid root:item.rpid page:1 size:20 error:NULL];
        PPReplyResult *thread2 = [[PPReplyAPI sharedAPI] repliesWithAid:view.aid root:item.rpid page:2 size:20 error:NULL];
        if (thread1.apiCode == 0 && [thread1.items count] > 0 && thread2.apiCode == 0) {
            threadOK = YES;
            PPAT1ALog(@"PHASE1A_THREAD root=%lld p1=%lu p2=%lu", item.rpid, (unsigned long)[thread1.items count], (unsigned long)[thread2.items count]);
            break;
        }
    }
    [_runner check:@"comment_reply_thread_paging" condition:threadOK detail:threadOK ? @"p1>0 p2 API ok" : @"no thread response"];

    // Use a different real UP for the space checks. The sample video's owner
    // endpoint is aggressively throttled per-mid by Bilibili's anonymous risk
    // control; the feature itself is the same /x/space/wbi/arc/search path.
    long long spaceMid = 546195;
    NSDictionary *card = [[PPFeedAPI sharedAPI] cardDictionaryForMid:spaceMid error:NULL];
    NSString *cardName = [card objectForKey:@"name"];
    [_runner check:@"up_space_card_loaded" condition:(card != nil && [cardName isKindOfClass:[NSString class]] && [cardName length] > 0) detail:cardName ?: @"nil"];
    PPFeedPageResult *spacePage = nil;
    for (int attempt = 0; attempt < 3; attempt++) {
        spacePage = [[PPFeedAPI sharedAPI] spaceVideosWithMid:spaceMid page:1 error:NULL];
        if (spacePage.apiCode == 0 && [spacePage.items count] > 0) break;
        PPAT1ALog(@"PHASE1A_SPACE_RETRY page1 attempt=%d code=%ld", attempt + 1, (long)spacePage.apiCode);
        if (attempt < 2) [NSThread sleepForTimeInterval:(attempt == 0 ? 30.0 : 60.0)];
    }
    [_runner check:@"up_space_video_page" condition:(spacePage.apiCode == 0 && [spacePage.items count] > 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)spacePage.apiCode, (unsigned long)[spacePage.items count]]];
    // The anonymous space endpoint is token-bucket throttled: two requests
    // after a quiet period are allowed, but a single request in a short window
    // is not enough. Keep page 1 -> page 2 close after the first hit.
    [NSThread sleepForTimeInterval:2.0];
    PPFeedPageResult *spacePage2 = nil;
    for (int attempt = 0; attempt < 2; attempt++) {
        spacePage2 = [[PPFeedAPI sharedAPI] spaceVideosWithMid:spaceMid page:2 error:NULL];
        if (spacePage2.apiCode == 0) break;
        if (attempt == 0) [NSThread sleepForTimeInterval:30.0];
    }
    [_runner check:@"up_space_video_paging" condition:(spacePage2.apiCode == 0) detail:[NSString stringWithFormat:@"p2_code=%ld p2_count=%lu", (long)spacePage2.apiCode, (unsigned long)[spacePage2.items count]]];
    __block PPSpaceViewController *spaceVC = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        spaceVC = [[PPSpaceViewController alloc] initWithMid:spaceMid];
        (void)[spaceVC view];
    });
    [_runner check:@"up_space_view_loads" condition:(spaceVC.view != nil) detail:nil];
    PPAT1ALog(@"PHASE1A_SPACE name=%@ count=%lu", cardName ?: @"-", (unsigned long)[spacePage.items count]);

    // Cache: fill one 256 KB chunk through the proxy, hit it again locally,
    // then clear and confirm usage returns to zero.
    PPVideoAccelCache *cache = [PPVideoAccelCache sharedCache];
    [cache clearAllCache];
    unsigned long long usageBefore = cache.currentDiskUsageBytes;
    NSString *testCacheKey = [PPVideoAccelCache mediaKeyForBvid:@"PPATCACHE" cid:42424242 qn:64];
    PPVideoPlayRouteResult *cacheRoute = routeA != nil ? routeA : routeAfterAFailure;
    NSArray *cacheCandidates = cacheRoute != nil ? cacheRoute.candidateURLs : @[];
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    NSDictionary *cacheReg = [proxy registerURLs:cacheCandidates headers:nil contentType:@"video/mp4" cacheKey:testCacheKey];
    NSString *cacheLocal = [cacheReg objectForKey:@"localURL"];
    [_runner check:@"accel_cache_proxy_session" condition:([cacheLocal length] > 0) detail:nil];
    NSInteger cacheStatus1 = -1;
    NSUInteger cacheBytes1 = 0;
    NSData *firstCacheData = nil;
    if ([cacheLocal length] > 0) {
        NSMutableURLRequest *req1 = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:cacheLocal]];
        [req1 setValue:@"bytes=0-262143" forHTTPHeaderField:@"Range"];
        [req1 setTimeoutInterval:40.0];
        NSHTTPURLResponse *resp1 = nil;
        NSData *data1 = [NSURLConnection sendSynchronousRequest:req1 returningResponse:&resp1 error:NULL];
        firstCacheData = data1;
        cacheStatus1 = resp1.statusCode;
        cacheBytes1 = [data1 length];
        [NSThread sleepForTimeInterval:0.6];
    }
    unsigned long long usageFilled = cache.currentDiskUsageBytes;
    [_runner check:@"accel_cache_chunk_populated" condition:(cacheStatus1 == 206 && cacheBytes1 == 262144 && usageFilled > 0) detail:[NSString stringWithFormat:@"status=%ld bytes=%lu usage=%llu", (long)cacheStatus1, (unsigned long)cacheBytes1, usageFilled]];
    NSUInteger hitsBefore = cache.hitCount;
    NSUInteger missesBefore = cache.missCount;
    unsigned long long servedBefore = cache.bytesServedFromCache;
    NSInteger cacheStatus2 = -1;
    NSUInteger cacheBytes2 = 0;
    NSData *secondCacheData = nil;
    if ([cacheLocal length] > 0) {
        NSMutableURLRequest *req2 = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:cacheLocal]];
        [req2 setValue:@"bytes=0-262143" forHTTPHeaderField:@"Range"];
        [req2 setTimeoutInterval:30.0];
        NSHTTPURLResponse *resp2 = nil;
        NSData *data2 = [NSURLConnection sendSynchronousRequest:req2 returningResponse:&resp2 error:NULL];
        secondCacheData = data2;
        cacheStatus2 = resp2.statusCode;
        cacheBytes2 = [data2 length];
    }
    NSUInteger hitsAfter = cache.hitCount;
    unsigned long long servedAfter = cache.bytesServedFromCache;
    BOOL cacheDataMatches = (firstCacheData != nil && secondCacheData != nil && [firstCacheData isEqualToData:secondCacheData]);
    [_runner check:@"accel_cache_second_request_hits" condition:(cacheStatus2 == 206 && cacheBytes2 == 262144 && hitsAfter > hitsBefore && servedAfter > servedBefore && cacheDataMatches) detail:[NSString stringWithFormat:@"hit %lu->%lu served %llu->%llu bytes_match=%d", (unsigned long)hitsBefore, (unsigned long)hitsAfter, servedBefore, servedAfter, cacheDataMatches ? 1 : 0]];
    PPAT1ALog(@"PHASE1A_CACHE miss_before=%lu hit_before=%lu hit_after=%lu served_before=%llu served_after=%llu usage_before=%llu usage_filled=%llu bytes=%lu", (unsigned long)missesBefore, (unsigned long)hitsBefore, (unsigned long)hitsAfter, servedBefore, servedAfter, usageBefore, usageFilled, (unsigned long)cacheBytes2);
    NSString *cacheToken = [cacheReg objectForKey:@"token"];
    if ([cacheToken length] > 0) [proxy invalidateToken:cacheToken];
    [cache clearAllCache];
    unsigned long long usageCleared = cache.currentDiskUsageBytes;
    [_runner check:@"accel_cache_clear_reports_zero" condition:(usageCleared == 0) detail:[NSString stringWithFormat:@"usage_after_clear=%llu", usageCleared]];
    PPAT1ALog(@"PHASE1A_CACHE_CLEAR usage_before_clear=%llu usage_after_clear=%llu", usageFilled, usageCleared);

    [_runner sampleMetrics];
    dispatch_sync(dispatch_get_main_queue(), ^{ [testNav popViewControllerAnimated:NO]; });
    [NSThread sleepForTimeInterval:0.6];
    [proxy invalidateAll];
    [proxy stop];
    [NSThread sleepForTimeInterval:0.8];
    NSUInteger activeAfter = proxy.activeConnectionCount;
    [_runner check:@"proxy_active_connections_zero_after_detail" condition:(activeAfter == 0 && !proxy.running) detail:[NSString stringWithFormat:@"active=%lu running=%d", (unsigned long)activeAfter, proxy.running ? 1 : 0]];
    dispatch_sync(dispatch_get_main_queue(), ^{
        testWindow.hidden = YES;
        [originalWindow makeKeyAndVisible];
    });
    double rss = [PPProcessMetrics residentMegabytes];
    double cpu = [PPProcessMetrics cpuPercent];
    [_runner check:@"phase1a_rss_sample_safe" condition:(rss < 256.0) detail:[NSString stringWithFormat:@"rss_mb=%.1f cpu_pct=%.0f", rss, cpu]];
    PPAT1ALog(@"PHASE1A_METRICS rss_mb=%.1f cpu_pct=%.0f", rss, cpu);
}

@end

#endif
