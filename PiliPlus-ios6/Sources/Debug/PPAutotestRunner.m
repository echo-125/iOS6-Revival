#ifdef ENABLE_AUTOTEST

#import "PPAutotestRunner.h"
#import "PPAppSigner.h"
#import "PPAuthAPI.h"
#import "PPFeedAPI.h"
#import "PPImageCache.h"
#import "PPReplyAPI.h"
#import "PPCookieStore.h"
#import "PPNetworkClient.h"
#import "PPPlayerController.h"
#import "PPProcessMetrics.h"
#import "PPQueryCodec.h"
#import "PPRiskInit.h"
#import "PPRootTabBarController.h"
#import "PPVideoAPI.h"
#import "PPVideoProxyServer.h"
#import "PPWbiSigner.h"
#import "PPVideoAccelCache.h"
#import "PPPreferences.h"
#import "PPProgressStore.h"
#import "PPVideoDetailViewController.h"
#import "PPSpaceViewController.h"
#import "PPAutotestPhase1A.h"
#import "PPAutotestPhase1B.h"
#import "PPAutotestPhase2.h"
#import "PPAutotestPhase3.h"
#import "PPAutotestBugfix.h"
#import <stdarg.h>

static NSString * const PPATLogPath = @"/var/mobile/PiliPlusIOS6.log";
static NSString * const PPATTriggerPath = @"/var/mobile/piliplus_autotest.trigger";
static const unsigned long long PPATMaxLogBytes = 512 * 1024;

static void PPATAppendLog(NSString *format, ...) {
    va_list arguments;
    va_start(arguments, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:arguments];
    va_end(arguments);
    @synchronized (@"PiliPlusIOS6AutotestLog") {
        NSTimeInterval timestamp = [[NSDate date] timeIntervalSince1970];
        NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", timestamp, message];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        @try {
            NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:PPATLogPath error:NULL];
            unsigned long long size = [[attributes objectForKey:NSFileSize] unsignedLongLongValue];
            if (size >= PPATMaxLogBytes) {
                [data writeToFile:PPATLogPath atomically:YES];
                return;
            }
            NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPATLogPath];
            if (handle == nil) {
                [data writeToFile:PPATLogPath atomically:YES];
            } else {
                @try {
                    [handle seekToEndOfFile];
                    [handle writeData:data];
                } @finally {
                    [handle closeFile];
                }
            }
        } @catch (NSException *exception) {
            (void)exception;
        }
    }
}

static BOOL PPATWaitSemaphore(dispatch_semaphore_t semaphore, NSTimeInterval timeout) {
    long result = dispatch_semaphore_wait(semaphore,
        dispatch_time(DISPATCH_TIME_NOW, (int64_t)(timeout * NSEC_PER_SEC)));
    return result == 0;
}

static NSString *PPATHeaderValue(NSHTTPURLResponse *response, NSString *name) {
    NSDictionary *headers = [response allHeaderFields];
    for (NSString *key in headers) {
        if ([key caseInsensitiveCompare:name] == NSOrderedSame) return [headers objectForKey:key];
    }
    return nil;
}

@interface PPAutotestRunner () {
    NSInteger _checks;
    NSInteger _failures;
    PPPlayerController *_player;
    UIView *_playerTestView;
    BOOL _playerReady;
    BOOL _playerFailed;
    NSString *_playerErrorDetail;
    NSTimeInterval _latestTime;
    NSTimeInterval _latestDuration;
    NSTimeInterval _startupMilliseconds;
    NSTimeInterval _seekDoneMilliseconds;
    double _peakRSSMegabytes;
    double _peakCPUPercent;
}

- (void)check:(NSString *)name condition:(BOOL)condition detail:(NSString *)detail;
- (void)sampleMetrics;
- (void)runOfflineChecks;
- (void)runProtoChecks;
- (PPVideoPlayRouteResult *)runOnlineChecks;
- (NSDictionary *)runRangeProxyCheckForResult:(PPVideoPlayRouteResult *)result;
- (void)runPlayerCheckWithRegistration:(NSDictionary *)registration result:(PPVideoPlayRouteResult *)result;
- (void)runPhase1AChecks;
- (void)runPhase1BChecks;
- (void)runPhase2Checks;
- (void)runPhase3Checks;
- (void)runBugfixChecks;
- (void)runScreensMode;
- (void)runQn80Checks;
- (void)runSwitch5Checks;
- (void)runHotStartChecks;
- (void)runFailoverChecks;
- (void)runP1Checks;

@end

@interface PPVideoDetailViewController (PPAutotestInternal)
- (void)handlePlaybackFailure;
- (void)loadMoreCommentsTapped:(id)sender;
@end

@implementation PPAutotestRunner

+ (instancetype)sharedRunner {
    static PPAutotestRunner *sharedRunner = nil;
    if (sharedRunner == nil) {
        sharedRunner = [[PPAutotestRunner alloc] init];
    }
    return sharedRunner;
}

- (void)check:(NSString *)name condition:(BOOL)condition detail:(NSString *)detail {
    _checks += 1;
    if (!condition) _failures += 1;
    PPATAppendLog(@"%@ %@ %@", condition ? @"PASS" : @"FAIL", name, detail ? detail : @"");
}

- (void)sampleMetrics {
    double rss = [PPProcessMetrics residentMegabytes];
    double cpu = [PPProcessMetrics cpuPercent];
    @synchronized (self) {
        if (rss > _peakRSSMegabytes) _peakRSSMegabytes = rss;
        if (cpu > _peakCPUPercent) _peakCPUPercent = cpu;
    }
}

- (void)runIfTriggeredWithWindow:(UIWindow *)window rootViewController:(UIViewController *)rootViewController {
    NSString *trigger = [NSString stringWithContentsOfFile:PPATTriggerPath encoding:NSUTF8StringEncoding error:NULL];
    NSString *mode = [trigger stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([mode length] == 0) return;

    _checks = 0;
    _failures = 0;
    _playerReady = NO;
    _playerFailed = NO;
    _latestTime = 0.0;
    _latestDuration = 0.0;
    _peakRSSMegabytes = 0.0;
    _peakCPUPercent = 0.0;

    PPATAppendLog(@"=== autotest mode: %@ ===", mode);
    [self check:@"window_exists" condition:(window != nil) detail:nil];
    [self check:@"rootvc_exists" condition:(rootViewController != nil) detail:nil];
    BOOL isTabBar = [rootViewController isKindOfClass:[PPRootTabBarController class]];
    [self check:@"rootvc_is_tabbar" condition:isTabBar detail:NSStringFromClass([rootViewController class])];
    NSInteger tabCount = isTabBar ? (NSInteger)[[(PPRootTabBarController *)rootViewController viewControllers] count] : 0;
    [self check:@"tab_count_is_4" condition:(tabCount == 4) detail:[NSString stringWithFormat:@"%ld", (long)tabCount]];
    [self check:@"canvas_320x480" condition:CGSizeEqualToSize(window.bounds.size, CGSizeMake(320.0, 480.0)) detail:NSStringFromCGSize(window.bounds.size)];

    __weak PPAutotestRunner *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            @try {
                if ([mode isEqualToString:@"proto"]) {
                    [weakSelf runOfflineChecks];
                    [weakSelf runProtoChecks];
                } else if ([mode isEqualToString:@"poc"]) {
                    [weakSelf runOfflineChecks];
                    PPVideoPlayRouteResult *best = [weakSelf runOnlineChecks];
                    if (best != nil) {
                        NSDictionary *registration = [weakSelf runRangeProxyCheckForResult:best];
                        if (registration != nil) {
                            [weakSelf runPlayerCheckWithRegistration:registration result:best];
                        }
                    } else {
                        [weakSelf check:@"playable_mp4_available" condition:NO detail:@"no MP4 route result"];
                    }
                } else if ([mode isEqualToString:@"phase1a"]) {
                    [weakSelf runPhase1AChecks];
                } else if ([mode isEqualToString:@"phase1b"]) {
                    [weakSelf runPhase1BChecks];
                } else if ([mode isEqualToString:@"phase2"]) {
                    [weakSelf runPhase2Checks];
                } else if ([mode isEqualToString:@"phase3"]) {
                    [weakSelf runPhase3Checks];
                } else if ([mode isEqualToString:@"bugfix"]) {
                    [weakSelf runBugfixChecks];
                } else if ([mode isEqualToString:@"screens"]) {
                    [weakSelf runScreensMode];
                } else if ([mode isEqualToString:@"qn80"]) {
                    [weakSelf runQn80Checks];
                } else if ([mode isEqualToString:@"switch5"]) {
                    [weakSelf runSwitch5Checks];
                } else if ([mode isEqualToString:@"hotstart"]) {
                    [weakSelf runHotStartChecks];
                } else if ([mode isEqualToString:@"failover"]) {
                    [weakSelf runFailoverChecks];
                } else if ([mode isEqualToString:@"p1"]) {
                    [weakSelf runP1Checks];
                } else {
                    [weakSelf check:@"known_mode" condition:NO detail:mode];
                }
            } @catch (NSException *exception) {
                [weakSelf check:@"uncaught_exception" condition:NO detail:[exception name]];
            }
            PPATAppendLog(@"=== SUMMARY === summary: checks=%ld failures=%ld", (long)_checks, (long)_failures);
            PPATAppendLog(@"autotest: DONE");
        }
    });
}

- (void)runOfflineChecks {
    PPATAppendLog(@"=== offline deterministic checks ===");
    NSDictionary *wbiParams = @{
        @"z": @"last",
        @"a": @"hello world!",
        @"m": @"x(y)*'",
        @"n": @"中文"
    };
    NSString *canonical = [PPWbiSigner canonicalQueryStringForParameters:wbiParams];
    NSString *expectedCanonical = @"a=hello%20world&m=xy&n=%E4%B8%AD%E6%96%87&z=last";
    [self check:@"wbi_canonical_filter_sort" condition:[canonical isEqualToString:expectedCanonical] detail:canonical];
    NSDictionary *wbiSigned = [PPWbiSigner signParameters:wbiParams
                                                    mixinKey:@"0123456789abcdef0123456789abcdef"
                                                   timestamp:1700000000];
    NSString *wRid = [wbiSigned objectForKey:@"w_rid"];
    [self check:@"wbi_deterministic_w_rid" condition:[wRid isEqualToString:@"2e5c44d9eca578188ab68a5835f71cb4"] detail:wRid];

    NSDictionary *appParams = @{@"a": @"hello world", @"cid": @123, @"z": @"last"};
    NSDictionary *appSigned = [PPAppSigner signedParametersForParameters:appParams timestamp:1700000000];
    NSString *sign = [appSigned objectForKey:@"sign"];
    [self check:@"appsign_deterministic_sign" condition:[sign isEqualToString:@"210fe07064315e1eee6bd502d7c0d07f"] detail:sign];

    PPCookieStore *store = [PPCookieStore sharedStore];
    NSString *testKey = @"PPPoCRoundTripKey";
    NSString *oldValue = [store valueForKey:testKey];
    [store setValue:@"roundtrip-value" forKey:testKey];
    BOOL immediate = [[store valueForKey:testKey] isEqualToString:@"roundtrip-value"];
    [store save];
    PPCookieStore *reloaded = [[PPCookieStore alloc] init];
    BOOL persisted = [[reloaded valueForKey:testKey] isEqualToString:@"roundtrip-value"];
    [store removeValueForKey:testKey];
    if (oldValue != nil) [store setValue:oldValue forKey:testKey];
    [self check:@"cookie_store_immediate_roundtrip" condition:immediate detail:nil];
    [self check:@"cookie_store_plist_reload" condition:persisted detail:nil];
}

- (void)runProtoChecks {
    PPATAppendLog(@"=== Phase 0-C protocol smoke ===");
    [self sampleMetrics];
    NSError *riskError = nil;
    BOOL riskOK = [[PPRiskInit sharedInitializer] initializeIfNeededWithError:&riskError];
    [self check:@"proto_risk_init" condition:riskOK detail:riskOK ? [[PPRiskInit sharedInitializer] buvidSource] : [NSString stringWithFormat:@"error=%ld", (long)[riskError code]]];
    NSError *wbiError = nil;
    BOOL wbiOK = [[PPWbiSigner sharedSigner] fetchMixinKeyWithError:&wbiError];
    [self check:@"proto_wbi_key" condition:wbiOK detail:wbiOK ? @"cached" : [NSString stringWithFormat:@"error=%ld", (long)[wbiError code]]];

    PPFeedPageResult *recommend1 = [[PPFeedAPI sharedAPI] recommendPageWithFreshIdx:1 brush:0 error:NULL];
    PPFeedPageResult *recommend2 = [[PPFeedAPI sharedAPI] recommendPageWithFreshIdx:2 brush:12 error:NULL];
    [self check:@"recommend_page1_code0" condition:(recommend1.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%ld voucher=%d", (long)recommend1.apiCode, (long)recommend1.itemCount, recommend1.vVoucherPresent ? 1 : 0]];
    [self check:@"recommend_page1_items" condition:(recommend1.itemCount > 0) detail:[NSString stringWithFormat:@"count=%ld", (long)recommend1.itemCount]];
    [self check:@"recommend_page1_no_risk" condition:(!recommend1.riskBlocked && !recommend1.vVoucherPresent) detail:nil];
    [self check:@"recommend_page2_code0" condition:(recommend2.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%ld voucher=%d", (long)recommend2.apiCode, (long)recommend2.itemCount, recommend2.vVoucherPresent ? 1 : 0]];
    [self check:@"recommend_page2_items" condition:(recommend2.itemCount > 0) detail:[NSString stringWithFormat:@"count=%ld", (long)recommend2.itemCount]];
    [self check:@"recommend_page2_no_risk" condition:(!recommend2.riskBlocked && !recommend2.vVoucherPresent) detail:nil];
    PPATAppendLog(@"FEED_RECOMMEND page=1 code=%ld count=%ld voucher=%d", (long)recommend1.apiCode, (long)recommend1.itemCount, recommend1.vVoucherPresent ? 1 : 0);
    PPATAppendLog(@"FEED_RECOMMEND page=2 code=%ld count=%ld voucher=%d", (long)recommend2.apiCode, (long)recommend2.itemCount, recommend2.vVoucherPresent ? 1 : 0);
    NSArray *recommendItems = [[recommend1.items arrayByAddingObjectsFromArray:recommend2.items] copy];
    for (NSUInteger index = 0; index < MIN((NSUInteger)3, [recommendItems count]); index++) {
        PPFeedVideoItem *item = [recommendItems objectAtIndex:index];
        PPATAppendLog(@"FEED_ITEM bvid=%@ aid=%lld cid=%lld view=%lld title=%@", item.bvid, item.aid, item.cid, item.viewCount, item.title);
    }

    NSArray *keywords = @[@"iPhone 4s", @"编程"];
    for (NSString *keyword in keywords) {
        PPSearchResult *search = [[PPFeedAPI sharedAPI] searchVideosWithKeyword:keyword page:1 error:NULL];
        [self check:[NSString stringWithFormat:@"search_type_%@_code0", keyword] condition:(search.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%ld voucher=%d", (long)search.apiCode, (long)search.itemCount, search.vVoucherPresent ? 1 : 0]];
        [self check:[NSString stringWithFormat:@"search_type_%@_items", keyword] condition:(search.itemCount > 0) detail:[NSString stringWithFormat:@"count=%ld", (long)search.itemCount]];
        [self check:[NSString stringWithFormat:@"search_type_%@_no_risk", keyword] condition:(!search.riskBlocked && !search.vVoucherPresent) detail:nil];
        PPATAppendLog(@"SEARCH_TYPE keyword=%@ code=%ld count=%ld voucher=%d", keyword, (long)search.apiCode, (long)search.itemCount, search.vVoucherPresent ? 1 : 0);
    }
    PPSearchResult *searchAll = [[PPFeedAPI sharedAPI] searchAllWithKeyword:@"编程" page:1 error:NULL];
    [self check:@"search_all_code0" condition:(searchAll.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%ld voucher=%d groups=%@", (long)searchAll.apiCode, (long)searchAll.itemCount, searchAll.vVoucherPresent ? 1 : 0, searchAll.groupSummary]];
    [self check:@"search_all_video_items" condition:(searchAll.videoItemCount > 0) detail:[NSString stringWithFormat:@"video_count=%ld", (long)searchAll.videoItemCount]];
    [self check:@"search_all_no_risk" condition:(!searchAll.riskBlocked && !searchAll.vVoucherPresent) detail:nil];
    PPATAppendLog(@"SEARCH_ALL code=%ld count=%ld video=%ld voucher=%d groups=%@", (long)searchAll.apiCode, (long)searchAll.itemCount, (long)searchAll.videoItemCount, searchAll.vVoucherPresent ? 1 : 0, searchAll.groupSummary);

    NSError *viewError = nil;
    PPVideoViewInfo *knownView = [[PPVideoAPI sharedAPI] viewInfoForBVID:@"BV16EmUz3EH1" error:&viewError];
    NSMutableArray *candidateAids = [NSMutableArray array];
    if (knownView != nil) [candidateAids addObject:@(knownView.aid)];
    for (NSUInteger index = 0; index < MIN((NSUInteger)4, [recommendItems count]); index++) {
        PPFeedVideoItem *item = [recommendItems objectAtIndex:index];
        if (item.aid > 0 && ![candidateAids containsObject:@(item.aid)]) [candidateAids addObject:@(item.aid)];
    }
    BOOL anyMainCommentPath = NO;
    BOOL anyReplyThread = NO;
    for (NSNumber *aidNumber in candidateAids) {
        long long aid = [aidNumber longLongValue];
        PPReplyResult *mainResult = [[PPReplyAPI sharedAPI] mainCommentsWithAid:aid error:NULL];
        PPReplyResult *legacyResult = [[PPReplyAPI sharedAPI] legacyCommentsWithAid:aid error:NULL];
        BOOL mainOK = (mainResult.apiCode == 0 && [mainResult.items count] > 0);
        BOOL legacyOK = (legacyResult.apiCode == 0 && [legacyResult.items count] > 0);
        PPReplyResult *wbiResult = nil;
        if (!mainOK || !legacyOK) {
            wbiResult = [[PPReplyAPI sharedAPI] wbiMainCommentsWithAid:aid error:NULL];
        }
        NSInteger wbiCode = wbiResult != nil ? wbiResult.apiCode : -1;
        NSUInteger wbiCount = wbiResult != nil ? (NSUInteger)[wbiResult.items count] : 0;
        BOOL wbiVoucher = wbiResult != nil ? wbiResult.vVoucherPresent : NO;
        PPATAppendLog(@"REPLY_MAIN aid=%lld main(code=%ld,count=%lu,voucher=%d) legacy(code=%ld,count=%lu,voucher=%d) wbi(code=%ld,count=%lu,voucher=%d)",
            aid, (long)mainResult.apiCode, (unsigned long)[mainResult.items count], mainResult.vVoucherPresent ? 1 : 0,
            (long)legacyResult.apiCode, (unsigned long)[legacyResult.items count], legacyResult.vVoucherPresent ? 1 : 0,
            (long)wbiCode, (unsigned long)wbiCount, wbiVoucher ? 1 : 0);
        PPReplyResult *chosen = nil;
        if (mainOK) chosen = mainResult;
        else if (legacyOK) chosen = legacyResult;
        else if (wbiResult.apiCode == 0 && [wbiResult.items count] > 0) chosen = wbiResult;
        if (chosen != nil) {
            anyMainCommentPath = YES;
            PPReplyItem *first = [chosen.items objectAtIndex:0];
            NSString *snippet = [first.message length] > 40 ? [first.message substringToIndex:40] : first.message;
            PPATAppendLog(@"REPLY_FIRST endpoint=%@ rpid=%lld user=%@ like=%lld replies=%ld cursor=%@ text=%@",
                chosen.endpointLabel, first.rpid, first.userName, first.likeCount, (long)first.replyCount, chosen.nextCursor ?: @"-", snippet);
            PPReplyItem *withReplies = nil;
            for (PPReplyItem *item in chosen.items) {
                if (item.replyCount > 0) { withReplies = item; break; }
            }
            if (withReplies != nil) {
                PPReplyResult *thread = [[PPReplyAPI sharedAPI] repliesWithAid:aid root:withReplies.rpid error:NULL];
                BOOL threadOK = (thread.apiCode == 0 && [thread.items count] > 0);
                [self check:@"reply_thread_available" condition:threadOK detail:[NSString stringWithFormat:@"aid=%lld root=%lld code=%ld count=%lu", aid, withReplies.rpid, (long)thread.apiCode, (unsigned long)[thread.items count]]];
                if (threadOK) {
                    anyReplyThread = YES;
                    PPReplyItem *child = [thread.items objectAtIndex:0];
                    PPATAppendLog(@"REPLY_THREAD root=%lld code=%ld count=%lu child_user=%@ child_like=%lld child_text_len=%lu",
                        withReplies.rpid, (long)thread.apiCode, (unsigned long)[thread.items count], child.userName, child.likeCount, (unsigned long)[child.message length]);
                    break;
                }
            }
        }
    }
    [self check:@"comment_http_main_available" condition:anyMainCommentPath detail:nil];
    [self check:@"comment_http_thread_available" condition:anyReplyThread detail:nil];

    PPAuthQRCodeResult *qr = [[PPAuthAPI sharedAPI] requestTVQRCodeWithError:NULL];
    [self check:@"auth_qr_code0" condition:(qr.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld http=%ld", (long)qr.apiCode, (long)qr.httpStatus]];
    [self check:@"auth_qr_auth_code" condition:([qr.authCode length] > 0) detail:[NSString stringWithFormat:@"prefix=%@", qr.authCodePrefix]];
    [self check:@"auth_qr_https_url" condition:[qr.qrURL hasPrefix:@"https://"] detail:[NSString stringWithFormat:@"host=%@ len=%ld", qr.qrURLHost, (long)qr.qrURLLength]];
    PPATAppendLog(@"AUTH_QR code=%ld http=%ld auth_prefix=%@ url_host=%@ url_len=%ld", (long)qr.apiCode, (long)qr.httpStatus, qr.authCodePrefix, qr.qrURLHost, (long)qr.qrURLLength);
    PPAuthPollResult *poll = nil;
    if ([qr.authCode length] > 0) poll = [[PPAuthAPI sharedAPI] pollTVQRCode:qr.authCode error:NULL];
    [self check:@"auth_qr_poll_pending_86039" condition:(poll.apiCode == 86039) detail:[NSString stringWithFormat:@"code=%ld http=%ld msg=%@", (long)poll.apiCode, (long)poll.httpStatus, poll.message]];
    PPATAppendLog(@"AUTH_POLL code=%ld http=%ld message=%@", (long)poll.apiCode, (long)poll.httpStatus, poll.message);

    NSMutableArray *imageSources = [NSMutableArray array];
    for (PPFeedVideoItem *item in recommendItems) {
        if ([item.pic length] > 0 && ![imageSources containsObject:item.pic]) [imageSources addObject:item.pic];
        if ([item.ownerFace length] > 0 && ![imageSources containsObject:item.ownerFace]) [imageSources addObject:item.ownerFace];
        if ([imageSources count] >= 3) break;
    }
    [self check:@"image_sources_available" condition:([imageSources count] >= 3) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[imageSources count]]];
    PPImageCache *imageCache = [PPImageCache sharedCache];
    NSUInteger totalImageBytes = 0;
    NSMutableArray *normalizedURLs = [NSMutableArray array];
    for (NSUInteger index = 0; index < MIN((NSUInteger)3, [imageSources count]); index++) {
        NSString *source = [imageSources objectAtIndex:index];
        NSError *imageError = nil;
        PPImageFetchResult *fetch = [imageCache fetchImageFromSourceURL:source width:320 height:200 forceReload:YES error:&imageError];
        BOOL statusOK = (fetch.httpStatus == 200);
        BOOL sizeOK = (fetch.image.size.width > 0.0 && fetch.image.size.height > 0.0);
        [self check:[NSString stringWithFormat:@"image_%lu_http200", (unsigned long)(index + 1)] condition:statusOK detail:[NSString stringWithFormat:@"status=%ld bytes=%lu ctype=%@", (long)fetch.httpStatus, (unsigned long)fetch.byteLength, fetch.contentType]];
        [self check:[NSString stringWithFormat:@"image_%lu_jpeg_magic", (unsigned long)(index + 1)] condition:fetch.jpegMagicOK detail:fetch.jpegMagicOK ? @"FFD8" : @"not-jpeg"];
        [self check:[NSString stringWithFormat:@"image_%lu_uiimage_decode", (unsigned long)(index + 1)] condition:(fetch.image != nil && sizeOK) detail:fetch.image ? NSStringFromCGSize(fetch.image.size) : @"nil"];
        if (fetch.byteLength > 0) totalImageBytes += fetch.byteLength;
        if ([fetch.normalizedURL length] > 0) [normalizedURLs addObject:fetch.normalizedURL];
        PPATAppendLog(@"IMAGE index=%lu status=%ld bytes=%lu magic=%d size=%@ decode_ms=%.2f host=%@",
            (unsigned long)(index + 1), (long)fetch.httpStatus, (unsigned long)fetch.byteLength, fetch.jpegMagicOK ? 1 : 0,
            fetch.image ? NSStringFromCGSize(fetch.image.size) : @"nil", fetch.decodeMilliseconds, [[NSURL URLWithString:fetch.normalizedURL] host] ?: @"-");
    }
    if ([normalizedURLs count] > 0) {
        NSString *firstURL = [normalizedURLs objectAtIndex:0];
        PPImageFetchResult *memoryHit = [imageCache fetchImageFromSourceURL:firstURL width:320 height:200 forceReload:NO error:NULL];
        [self check:@"image_memory_cache_hit" condition:memoryHit.memoryCacheHit detail:nil];
        [imageCache clearMemoryCache];
        PPImageFetchResult *diskHit = [imageCache fetchImageFromSourceURL:firstURL width:320 height:200 forceReload:NO error:NULL];
        [self check:@"image_disk_cache_hit" condition:diskHit.diskCacheHit detail:nil];
    }
    PPATAppendLog(@"IMAGE_SUMMARY count=%lu avg_bytes=%.0f", (unsigned long)[normalizedURLs count], [normalizedURLs count] > 0 ? (double)totalImageBytes / (double)([imageSources count] < 3 ? [imageSources count] : 3) : 0.0);

    [NSThread sleepForTimeInterval:0.3];
    [self sampleMetrics];
    [self check:@"proto_peak_rss_under_256mb" condition:(_peakRSSMegabytes < 256.0) detail:[NSString stringWithFormat:@"peak_rss_mb=%.1f", _peakRSSMegabytes]];
    PPATAppendLog(@"PROTO_METRICS peak_rss_mb=%.1f peak_cpu_pct=%.0f", _peakRSSMegabytes, _peakCPUPercent);
}

- (PPVideoPlayRouteResult *)runOnlineChecks {
    PPATAppendLog(@"=== online risk/WBI/view/playurl probe ===");
    NSError *riskError = nil;
    BOOL riskOK = [[PPRiskInit sharedInitializer] initializeIfNeededWithError:&riskError];
    [self check:@"risk_init_chain" condition:riskOK detail:riskOK ? [[PPRiskInit sharedInitializer] buvidSource] : [NSString stringWithFormat:@"error=%ld", (long)[riskError code]]];
    PPATAppendLog(@"RISK activated=%d buvid_source=%@ auth_mode=%@", riskOK ? 1 : 0, [[PPRiskInit sharedInitializer] buvidSource], [[[PPCookieStore sharedStore] accessKey] length] > 0 ? @"login" : @"anonymous");

    NSError *wbiError = nil;
    BOOL wbiOK = [[PPWbiSigner sharedSigner] fetchMixinKeyWithError:&wbiError];
    [self check:@"wbi_nav_key_fetch" condition:wbiOK detail:wbiOK ? @"cached" : [NSString stringWithFormat:@"error=%ld", (long)[wbiError code]]];

    NSArray *testBVIDs = @[@"BV16EmUz3EH1", @"BV151yPzPEEB"];
    NSArray *testQNs = @[@16, @32, @64];
    NSMutableArray *allResults = [NSMutableArray array];
    NSMutableDictionary *routeSuccess = [NSMutableDictionary dictionaryWithObjectsAndKeys:@NO, @"A", @NO, @"B", @NO, @"C", nil];

    for (NSString *bvid in testBVIDs) {
        NSError *viewError = nil;
        PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:&viewError];
        [self check:[NSString stringWithFormat:@"view_%@", bvid] condition:(view != nil) detail:view ? [NSString stringWithFormat:@"aid=%lld cid=%lld pages=%lu", view.aid, view.cid, (unsigned long)[view.pages count]] : [NSString stringWithFormat:@"error=%ld", (long)[viewError code]]];
        if (view == nil) continue;
        PPATAppendLog(@"VIEW bvid=%@ aid=%lld cid=%lld duration=%.0f title=%@", bvid, view.aid, view.cid, view.duration, view.title);
        long long cid = view.cid;
        if ([view.pages count] > 0) {
            PPVideoPageInfo *page = [view.pages objectAtIndex:0];
            if (page.cid > 0) cid = page.cid;
        }
        for (NSNumber *qnNumber in testQNs) {
            NSInteger qn = [qnNumber integerValue];
            NSArray *results = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:bvid cid:cid qn:qn error:NULL];
            for (PPVideoPlayRouteResult *result in results) {
                [allResults addObject:result];
                PPATAppendLog(@"PROBE bvid=%@ %@", bvid, [result compactSummary]);
                BOOL httpOK = (result.httpStatus >= 200 && result.httpStatus < 300);
                [self check:[NSString stringWithFormat:@"probe_http_%@_qn_%ld", result.routeName, (long)qn] condition:httpOK detail:[NSString stringWithFormat:@"http=%ld code=%ld", (long)result.httpStatus, (long)result.apiCode]];
                if (result.apiCode == 0) {
                    [routeSuccess setObject:@YES forKey:result.routeName];
                }
            }
        }
    }

    for (NSString *route in @[@"A", @"B", @"C"]) {
        BOOL success = [[routeSuccess objectForKey:route] boolValue];
        [self check:[NSString stringWithFormat:@"route_%@_has_success", route] condition:success detail:success ? @"api_code=0" : @"no successful response"];
    }

    PPVideoPlayRouteResult *best = nil;
    NSInteger bestScore = -1;
    for (PPVideoPlayRouteResult *result in allResults) {
        if (!result.isMP4 || result.apiCode != 0 || [result.candidateURLs count] == 0) continue;
        NSInteger routeBonus = [result.routeName isEqualToString:@"A"] ? 3 : ([result.routeName isEqualToString:@"B"] ? 2 : 1);
        NSInteger score = result.requestedQN * 100 + routeBonus;
        if (score > bestScore) {
            bestScore = score;
            best = result;
        }
    }
    [self check:@"playable_mp4_available" condition:(best != nil) detail:best ? [best compactSummary] : @"none"];
    if (best != nil) PPATAppendLog(@"BEST route=%@ qn=%ld durl=%ld candidates=%lu", best.routeName, (long)best.requestedQN, (long)best.durlCount, (unsigned long)[best.candidateURLs count]);
    return best;
}

- (NSDictionary *)runRangeProxyCheckForResult:(PPVideoPlayRouteResult *)result {
    PPATAppendLog(@"=== proxy Range check ===");
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    [proxy stop];
    NSError *startError = nil;
    [self check:@"proxy_start" condition:[proxy startWithError:&startError] detail:startError ? [NSString stringWithFormat:@"error=%ld", (long)[startError code]] : nil];
    NSUInteger switchesBefore = proxy.upstreamSwitchCount;
    NSMutableArray *failoverCandidates = [NSMutableArray arrayWithObject:@"http://127.0.0.1:1/unreachable.mp4"];
    [failoverCandidates addObjectsFromArray:result.candidateURLs];
    NSDictionary *failoverRegistration = [proxy registerURLs:failoverCandidates headers:nil contentType:@"video/mp4"];
    NSString *failoverURL = [failoverRegistration objectForKey:@"localURL"];
    NSHTTPURLResponse *failoverResponse = nil;
    NSError *failoverError = nil;
    NSData *failoverData = nil;
    NSUInteger switchesAfter = switchesBefore;
    BOOL failoverOK = NO;
    if ([failoverURL length] > 0) {
        NSMutableURLRequest *failoverRequest = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:failoverURL]];
        [failoverRequest setValue:@"bytes=0-1" forHTTPHeaderField:@"Range"];
        [failoverRequest setTimeoutInterval:30.0];
        failoverData = [NSURLConnection sendSynchronousRequest:failoverRequest returningResponse:&failoverResponse error:&failoverError];
        switchesAfter = proxy.upstreamSwitchCount;
        failoverOK = (failoverResponse.statusCode == 206 && switchesAfter > switchesBefore);
    }
    [self check:@"proxy_upstream_failover" condition:failoverOK detail:[NSString stringWithFormat:@"status=%ld switches=%lu->%lu bytes=%lu err=%ld", (long)failoverResponse.statusCode, (unsigned long)switchesBefore, (unsigned long)switchesAfter, (unsigned long)[failoverData length], (long)[failoverError code]]];
    PPATAppendLog(@"PROXY_FAILOVER status=%ld switches=%lu->%lu bytes=%lu", (long)failoverResponse.statusCode, (unsigned long)switchesBefore, (unsigned long)switchesAfter, (unsigned long)[failoverData length]);
    NSString *failoverToken = [failoverRegistration objectForKey:@"token"];
    if ([failoverToken length] > 0) [proxy invalidateToken:failoverToken];

    NSDictionary *registration = [proxy registerURLs:result.candidateURLs headers:nil contentType:@"video/mp4"];
    NSString *localURL = [registration objectForKey:@"localURL"];
    [self check:@"proxy_session_registered" condition:([localURL length] > 0) detail:nil];
    if ([localURL length] == 0) return nil;

    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:localURL]];
    [request setHTTPMethod:@"GET"];
    [request setValue:@"bytes=0-1" forHTTPHeaderField:@"Range"];
    [request setTimeoutInterval:25.0];
    NSHTTPURLResponse *response = nil;
    NSError *requestError = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:request returningResponse:&response error:&requestError];
    NSString *contentRange = PPATHeaderValue(response, @"Content-Range");
    NSString *contentType = PPATHeaderValue(response, @"Content-Type");
    BOOL status206 = (response.statusCode == 206);
    BOOL contentTypeOK = ([contentType rangeOfString:@"video/mp4" options:NSCaseInsensitiveSearch].location != NSNotFound);
    [self check:@"proxy_range_http_206" condition:status206 detail:[NSString stringWithFormat:@"status=%ld error=%ld", (long)response.statusCode, (long)[requestError code]]];
    [self check:@"proxy_range_content_range" condition:([contentRange length] > 0) detail:contentRange ?: @"missing"];
    [self check:@"proxy_range_video_mp4_type" condition:contentTypeOK detail:contentType ?: @"missing"];
    [self check:@"proxy_range_body_two_bytes" condition:([data length] == 2) detail:[NSString stringWithFormat:@"bytes=%lu", (unsigned long)[data length]]];
    PPATAppendLog(@"PROXY_RANGE status=%ld bytes=%lu content_range=%@ content_type=%@", (long)response.statusCode, (unsigned long)[data length], contentRange ?: @"-", contentType ?: @"-");
    return registration;
}

- (void)runPlayerCheckWithRegistration:(NSDictionary *)registration result:(PPVideoPlayRouteResult *)result {
    PPATAppendLog(@"=== AVPlayer hard decode check ===");
    NSString *localURL = [registration objectForKey:@"localURL"];
    NSString *token = [registration objectForKey:@"token"];
    if ([localURL length] == 0) {
        [self check:@"player_local_url" condition:NO detail:@"missing"];
        return;
    }

    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    UIViewController *root = window.rootViewController;
    __block UIView *videoView = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        videoView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 180.0)];
        videoView.backgroundColor = [UIColor blackColor];
        [root.view addSubview:videoView];
        _playerTestView = videoView;
    });

    dispatch_semaphore_t readySemaphore = dispatch_semaphore_create(0);
    dispatch_semaphore_t seekSemaphore = dispatch_semaphore_create(0);
    __weak PPAutotestRunner *weakSelf = self;
    dispatch_sync(dispatch_get_main_queue(), ^{
        _player = [[PPPlayerController alloc] init];
        [_player attachToView:videoView];
        _player.readyHandler = ^(NSTimeInterval startupMilliseconds) {
            @synchronized (weakSelf) {
                _playerReady = YES;
                _startupMilliseconds = startupMilliseconds;
            }
            dispatch_semaphore_signal(readySemaphore);
        };
        _player.errorHandler = ^(NSError *error) {
            @synchronized (weakSelf) {
                _playerFailed = YES;
                _playerErrorDetail = [NSString stringWithFormat:@"code=%ld", (long)[error code]];
            }
            dispatch_semaphore_signal(readySemaphore);
            dispatch_semaphore_signal(seekSemaphore);
        };
        _player.timeHandler = ^(NSTimeInterval current, NSTimeInterval duration, NSTimeInterval loaded) {
            (void)loaded;
            @synchronized (weakSelf) {
                _latestTime = current;
                _latestDuration = duration;
            }
        };
        [_player prepareWithURL:[NSURL URLWithString:localURL] autoplay:YES];
    });

    BOOL ready = PPATWaitSemaphore(readySemaphore, 20.0);
    [self sampleMetrics];
    [self check:@"player_ready_within_20s" condition:(ready && _playerReady) detail:_playerFailed ? _playerErrorDetail : [NSString stringWithFormat:@"startup_ms=%.0f", _startupMilliseconds]];

    BOOL progressOK = NO;
    NSTimeInterval progressDeadline = CFAbsoluteTimeGetCurrent() + 18.0;
    while (CFAbsoluteTimeGetCurrent() < progressDeadline) {
        [self sampleMetrics];
        if (_playerFailed) break;
        if (_latestTime >= 2.0) {
            progressOK = YES;
            break;
        }
        [NSThread sleepForTimeInterval:0.2];
    }
    [self check:@"player_progress_ge_2s" condition:progressOK detail:[NSString stringWithFormat:@"current=%.2f", _latestTime]];

    BOOL seekCompleted = NO;
    BOOL seekProgressed = NO;
    NSTimeInterval seekCompletionMs = 0.0;
    NSTimeInterval seekResumeMs = 0.0;
    NSTimeInterval total = _latestDuration > 0.0 ? _latestDuration : 60.0;
    NSTimeInterval target = MIN(30.0, total * 0.3);
    NSTimeInterval seekStart = CFAbsoluteTimeGetCurrent();
    dispatch_sync(dispatch_get_main_queue(), ^{
        [_player seekToTime:target completion:^(BOOL finished, NSTimeInterval seekMilliseconds) {
            (void)finished;
            @synchronized (weakSelf) {
                _seekDoneMilliseconds = seekMilliseconds;
            }
            dispatch_semaphore_signal(seekSemaphore);
        }];
    });
    seekCompleted = (!_playerFailed && PPATWaitSemaphore(seekSemaphore, 12.0));
    seekCompletionMs = _seekDoneMilliseconds;
    NSTimeInterval seekDeadline = CFAbsoluteTimeGetCurrent() + 20.0;
    while (CFAbsoluteTimeGetCurrent() < seekDeadline) {
        [self sampleMetrics];
        if (_playerFailed) break;
        if (_latestTime >= target + 1.5) {
            seekProgressed = YES;
            break;
        }
        [NSThread sleepForTimeInterval:0.2];
    }
    seekResumeMs = (CFAbsoluteTimeGetCurrent() - seekStart) * 1000.0;
    [self check:@"player_seek_completed" condition:seekCompleted detail:[NSString stringWithFormat:@"seek_ms=%.0f target=%.1f", seekCompletionMs, target]];
    [self check:@"player_seek_resume_ge_1.5s" condition:seekProgressed detail:[NSString stringWithFormat:@"current=%.2f target=%.1f", _latestTime, target]];

    dispatch_sync(dispatch_get_main_queue(), ^{
        [_player stop];
        [_player detachPlayerLayer];
        [videoView removeFromSuperview];
        _playerTestView = nil;
        _player = nil;
    });
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    if ([token length] > 0) [proxy invalidateToken:token];
    [proxy invalidateAll];
    [proxy stop];
    [NSThread sleepForTimeInterval:1.0];
    NSUInteger activeAfterStop = proxy.activeConnectionCount;
    [self check:@"proxy_connections_recycled" condition:(activeAfterStop == 0) detail:[NSString stringWithFormat:@"active=%lu", (unsigned long)activeAfterStop]];
    [self check:@"proxy_stopped" condition:(!proxy.running) detail:nil];
    PPATAppendLog(@"PLAYER route=%@ qn=%ld startup_ms=%.0f seek_completion_ms=%.0f seek_resume_ms=%.0f peak_rss_mb=%.1f peak_cpu_pct=%.0f active_after_stop=%lu peak_proxy_connections=%lu",
        result.routeName, (long)result.requestedQN, _startupMilliseconds, seekCompletionMs, seekResumeMs,
        _peakRSSMegabytes, _peakCPUPercent, (unsigned long)activeAfterStop, (unsigned long)proxy.peakConcurrentConnectionCount);
}

- (void)runPhase1AChecks {
    [[PPPhase1ATester sharedTester] runWithRunner:self];
}

- (void)runPhase1BChecks {
    [[PPPhase1BTester sharedTester] runWithRunner:self];
}

- (void)runPhase2Checks {
    [[PPPhase2Tester sharedTester] runWithRunner:self];
}

- (void)runPhase3Checks {
    [[PPPhase3Tester sharedTester] runWithRunner:self];
}

- (void)runBugfixChecks {
    [[PPBugfixTester sharedTester] runWithRunner:self];
}

- (void)runScreensMode {
    [[PPBugfixTester sharedTester] runScreensWithRunner:self];
}

- (void)runQn80Checks {
    [[PPBugfixTester sharedTester] runQn80WithRunner:self];
}

- (void)runSwitch5Checks {
    [[PPBugfixTester sharedTester] runSwitch5WithRunner:self];
}

- (void)runHotStartChecks {
    [[PPBugfixTester sharedTester] runHotStartWithRunner:self];
}

- (void)runFailoverChecks {
    [[PPBugfixTester sharedTester] runFailoverWithRunner:self];
}

- (void)runP1Checks {
    [[PPBugfixTester sharedTester] runP1WithRunner:self];
}

@end

#endif
