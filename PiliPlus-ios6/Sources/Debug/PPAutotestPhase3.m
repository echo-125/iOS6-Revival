#ifdef ENABLE_AUTOTEST

#import "PPAutotestPhase3.h"
#import "PPTheme.h"
#import "PPProcessMetrics.h"
#import "PPImageCache.h"
#import "PPImageView.h"
#import "PPVideoAPI.h"
#import "PPVideoProxyServer.h"
#import "PPPlayerController.h"
#import "PPVideoDetailViewController.h"
#import "PPSpaceViewController.h"
#import "PPSearchViewController.h"
#import "PPRootTabBarController.h"
#import "PPSettingsViewController.h"
#import "PPHomeViewController.h"
#import "PPPreferences.h"
#import <UIKit/UIKit.h>
#import <stdarg.h>

static NSString * const PPAT3LogPath = @"/var/mobile/PiliPlusIOS6.log";

static void PPAT3Log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPAT3LogPath];
    if (handle == nil) {
        [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:PPAT3LogPath atomically:YES];
    } else {
        @try {
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        } @finally {
            [handle closeFile];
        }
    }
}

static NSString *PPAT3PNGSizeCheck(NSString *path, NSUInteger expectedPixels) {
    NSData *data = [path length] > 0 ? [NSData dataWithContentsOfFile:path] : nil;
    if ([data length] < 24) return @"missing";
    const unsigned char *b = (const unsigned char *)[data bytes];
    if (b[0] != 0x89 || b[1] != 0x50 || b[2] != 0x4E || b[3] != 0x47) return @"not-png";
    NSUInteger width = ((NSUInteger)b[16] << 24) | ((NSUInteger)b[17] << 16) | ((NSUInteger)b[18] << 8) | b[19];
    (void)b[20];
    return [NSString stringWithFormat:@"%lu/%lu", (unsigned long)width, (unsigned long)expectedPixels];
}

@interface PPPhase3Tester () {
    PPAutotestRunner *__weak _runner;
    double _peakRSS;
    double _peakCPU;
}
- (void)sample3;
- (BOOL)waitUntil3:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout;
- (BOOL)playRoute:(PPVideoPlayRouteResult *)route name:(NSString *)name seekTargets:(NSArray *)targets;
@end

@implementation PPPhase3Tester

+ (instancetype)sharedTester {
    static PPPhase3Tester *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPhase3Tester alloc] init];
    }
    return shared;
}

- (void)sample3 {
    double rss = [PPProcessMetrics residentMegabytes];
    double cpu = [PPProcessMetrics cpuPercent];
    @synchronized (self) {
        if (rss > _peakRSS) _peakRSS = rss;
        if (cpu > _peakCPU) _peakCPU = cpu;
    }
}

- (BOOL)waitUntil3:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout {
    NSTimeInterval deadline = CFAbsoluteTimeGetCurrent() + timeout;
    while (CFAbsoluteTimeGetCurrent() < deadline) {
        [self sample3];
        if (predicate != nil && predicate()) return YES;
        [NSThread sleepForTimeInterval:0.2];
    }
    return predicate != nil ? predicate() : NO;
}

- (void)stopPlayer:(PPPlayerController *)player view:(UIView *)videoView token:(NSString *)token {
    __block UIWindow *windowToRestore = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        windowToRestore = [[UIApplication sharedApplication] keyWindow];
        [player stop];
        [player detachPlayerLayer];
        player.readyHandler = nil;
        player.timeHandler = nil;
        player.errorHandler = nil;
        player.seekHandler = nil;
        player.completionHandler = nil;
        [videoView removeFromSuperview];
        (void)windowToRestore;
    });
    if ([token length] > 0) [[PPVideoProxyServer sharedServer] invalidateToken:token];
    [NSThread sleepForTimeInterval:0.7];
}

- (BOOL)playRoute:(PPVideoPlayRouteResult *)route name:(NSString *)name seekTargets:(NSArray *)targets {
    if (route == nil || ![[PPVideoAPI class] isPlayableRoute:route]) {
        PPAT3Log(@"PHASE3_ROUTE name=%@ skipped: not a single-file MP4 route", name);
        return NO;
    }
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    BOOL overallOK = NO;
    double finalStartup = 0.0;
    NSTimeInterval finalSeekMs = 0.0;
    for (int attempt = 0; attempt < 2 && !overallOK; attempt++) {
        @autoreleasepool {
            NSDictionary *registration = [proxy registerURLs:route.candidateURLs headers:nil contentType:@"video/mp4" cacheKey:nil];
            NSString *localURL = [registration objectForKey:@"localURL"];
            NSString *token = [[registration objectForKey:@"token"] copy];
            if ([localURL length] == 0) { [NSThread sleepForTimeInterval:0.5]; continue; }
            NSObject *lock = [[NSObject alloc] init];
            __block UIView *videoView = nil;
            __block PPPlayerController *player = nil;
            __block BOOL pReady = NO, pFailed = NO, pSeekDone = NO;
            __block NSTimeInterval pStartup = 0.0, pTime = 0.0, pDuration = 0.0, pSeekMs = 0.0;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIWindow *window = [[UIApplication sharedApplication] keyWindow];
                if (window == nil) window = [[[UIApplication sharedApplication] windows] objectAtIndex:0];
                videoView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 320.0, 180.0)];
                videoView.backgroundColor = [UIColor blackColor];
                [window addSubview:videoView];
                player = [[PPPlayerController alloc] init];
                [player attachToView:videoView];
                player.readyHandler = ^(NSTimeInterval ms) {
                    @synchronized (lock) { pReady = YES; pStartup = ms; }
                };
                player.errorHandler = ^(NSError *e) {
                    (void)e;
                    @synchronized (lock) { pFailed = YES; }
                };
                player.timeHandler = ^(NSTimeInterval current, NSTimeInterval duration, NSTimeInterval loaded) {
                    (void)loaded;
                    @synchronized (lock) { pTime = current; pDuration = duration; }
                };
                [player prepareWithURL:[NSURL URLWithString:localURL] autoplay:YES];
            });
            BOOL finished = [self waitUntil3:^BOOL{
                @synchronized (lock) { return pReady || pFailed; }
            } timeout:34.0];
            BOOL ready = NO;
            @synchronized (lock) { ready = pReady && !pFailed; }
            BOOL progressOK = NO;
            BOOL seeksOK = ready;
            NSUInteger seeksDone = 0;
            if (ready) {
                finalStartup = pStartup;
                progressOK = [self waitUntil3:^BOOL{
                    @synchronized (lock) { return pTime >= 1.5 || pFailed; }
                } timeout:18.0];
                for (NSNumber *number in targets) {
                    NSTimeInterval target = [number doubleValue];
                    NSTimeInterval duration;
                    @synchronized (lock) { duration = pDuration; }
                    if (duration > 0.0 && target > duration - 1.5) target = MAX(1.0, duration - 1.5);
                    @synchronized (lock) { pSeekDone = NO; pSeekMs = 0.0; }
                    dispatch_sync(dispatch_get_main_queue(), ^{
                        [player seekToTime:target completion:^(BOOL ok, NSTimeInterval ms) {
                            (void)ok;
                            @synchronized (lock) { pSeekDone = YES; pSeekMs = ms; }
                        }];
                    });
                    BOOL seekOK = [self waitUntil3:^BOOL{
                        @synchronized (lock) { return (pSeekDone && pTime >= target + 1.0) || pFailed; }
                    } timeout:16.0];
                    if (!seekOK) { seeksOK = NO; break; }
                    @synchronized (lock) { if (pSeekMs > finalSeekMs) finalSeekMs = pSeekMs; }
                    seeksDone += 1;
                }
            }
            overallOK = (finished && ready && progressOK && seeksOK);
            double rssNow = [PPProcessMetrics residentMegabytes];
            double cpuNow = [PPProcessMetrics cpuPercent];
            PPAT3Log(@"PHASE3_ROUTE name=%@ attempt=%d ready=%d startup_ms=%.0f progress=%d seeks=%lu/%lu seek_max_ms=%.0f rss_mb=%.1f cpu_pct=%.0f best_ok=%d",
                     name, attempt + 1, ready ? 1 : 0, finalStartup, progressOK ? 1 : 0, (unsigned long)seeksDone, (unsigned long)[targets count],
                     finalSeekMs, rssNow, cpuNow, overallOK ? 1 : 0);
            [self stopPlayer:player view:videoView token:token];
        }
    }
    NSUInteger active = proxy.activeConnectionCount;
    PPAT3Log(@"PHASE3_ROUTE_RECYCLE name=%@ active_after=%lu", name, (unsigned long)active);
    if (overallOK) { _peakRSS = MAX(_peakRSS, finalStartup > 0.0 ? [PPProcessMetrics residentMegabytes] : _peakRSS); }
    return overallOK;
}

- (void)runWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    _peakRSS = 0.0;
    _peakCPU = 0.0;
    PPAT3Log(@"=== Phase 3 checks ===");
    [UIApplication sharedApplication].idleTimerDisabled = YES;
    [self sample3];

    // 1. 2x icon completeness.
    NSBundle *bundle = [NSBundle mainBundle];
    NSString *resources = [bundle resourcePath];
    NSString *icon1Path = [resources stringByAppendingPathComponent:@"Icon.png"];
    NSString *icon2Path = [resources stringByAppendingPathComponent:@"Icon@2x.png"];
    NSString *small1Path = [resources stringByAppendingPathComponent:@"Icon-Small.png"];
    NSString *small2Path = [resources stringByAppendingPathComponent:@"Icon-Small@2x.png"];
    // Parse the PNG IHDR directly so UIKit's Retina asset preference cannot
    // hide a wrong 1x file behind the @2x variant.
    NSString *icon1 = PPAT3PNGSizeCheck(icon1Path, 57);
    NSString *icon2 = PPAT3PNGSizeCheck(icon2Path, 114);
    NSString *small1 = PPAT3PNGSizeCheck(small1Path, 29);
    NSString *small2 = PPAT3PNGSizeCheck(small2Path, 58);
    BOOL iconsOK = ([icon1 isEqualToString:@"57/57"] && [icon2 isEqualToString:@"114/114"] &&
                    [small1 isEqualToString:@"29/29"] && [small2 isEqualToString:@"58/58"]);
    [_runner check:@"app_icons_1x_2x_sizes" condition:iconsOK detail:[NSString stringWithFormat:@"%@ %@ %@ %@", icon1, icon2, small1, small2]];
    NSString *tabHomePath = [resources stringByAppendingPathComponent:@"tab_home@2x.png"];
    UIImage *tabHome = tabHomePath ? [UIImage imageWithContentsOfFile:tabHomePath] : nil;
    size_t tabPixels = (tabHome != nil && tabHome.CGImage != NULL) ? CGImageGetWidth(tabHome.CGImage) : 0;
    [_runner check:@"tab_icon_2x_available" condition:(tabPixels == 60) detail:[NSString stringWithFormat:@"%zu", tabPixels]];

    // 2. URL-scheme deep links.
    __block PPRootTabBarController *root = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        root = (PPRootTabBarController *)[[UIApplication sharedApplication] keyWindow].rootViewController;
    });
    BOOL rootIsTab = [root isKindOfClass:[PPRootTabBarController class]];
    [_runner check:@"phase3_root_tabbar" condition:rootIsTab detail:nil];
    __block BOOL videoLinkOK = NO;
    __block NSString *videoLinkBVID = @"";
    if (rootIsTab) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            [root handleDeepLinkURL:[NSURL URLWithString:@"piliplus://video/BV16EmUz3EH1"]];
            UINavigationController *nav = [root.viewControllers objectAtIndex:0];
            UIViewController *top = nav.topViewController;
            videoLinkOK = ([top isKindOfClass:[PPVideoDetailViewController class]] && root.selectedIndex == 0);
            if (videoLinkOK) videoLinkBVID = [((PPVideoDetailViewController *)top).bvid copy];
        });
        [_runner check:@"url_scheme_video_bvid" condition:(videoLinkOK && [videoLinkBVID isEqualToString:@"BV16EmUz3EH1"]) detail:[NSString stringWithFormat:@"ok=%d bvid=%@", videoLinkOK ? 1 : 0, videoLinkBVID ?: @"-"]];
        dispatch_sync(dispatch_get_main_queue(), ^{ [[root.viewControllers objectAtIndex:0] popToRootViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:0.5];
        __block BOOL searchLinkOK = NO;
        __block NSString *searchLinkKeyword = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            [root handleDeepLinkURL:[NSURL URLWithString:@"piliplus://search?q=%E7%BC%96%E7%A8%8B"]];
            UINavigationController *nav = [root.viewControllers objectAtIndex:1];
            UIViewController *top = nav.topViewController;
            searchLinkOK = ([top isKindOfClass:[PPSearchViewController class]] && root.selectedIndex == 1);
            if (searchLinkOK) searchLinkKeyword = [((PPSearchViewController *)top).activeKeyword copy];
        });
        [_runner check:@"url_scheme_search_q" condition:(searchLinkOK && [searchLinkKeyword isEqualToString:@"编程"]) detail:[NSString stringWithFormat:@"ok=%d keyword=%@", searchLinkOK ? 1 : 0, searchLinkKeyword ?: @"-"]];
        __block BOOL spaceLinkOK = NO;
        __block long long spaceMid = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            [root handleDeepLinkURL:[NSURL URLWithString:@"piliplus://space/3066511"]];
            UINavigationController *nav = [root.viewControllers objectAtIndex:0];
            UIViewController *top = nav.topViewController;
            spaceLinkOK = ([top isKindOfClass:[PPSpaceViewController class]] && root.selectedIndex == 0);
            if (spaceLinkOK) spaceMid = ((PPSpaceViewController *)top).mid;
        });
        [_runner check:@"url_scheme_space_uid" condition:(spaceLinkOK && spaceMid == 3066511) detail:[NSString stringWithFormat:@"ok=%d mid=%lld", spaceLinkOK ? 1 : 0, spaceMid]];
        dispatch_sync(dispatch_get_main_queue(), ^{ [[root.viewControllers objectAtIndex:0] popToRootViewControllerAnimated:NO]; });
        __block BOOL settingsLinkOK = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            [root handleDeepLinkURL:[NSURL URLWithString:@"piliplus://settings"]];
            UINavigationController *nav = [root.viewControllers objectAtIndex:3];
            settingsLinkOK = ([nav.topViewController isKindOfClass:[PPSettingsViewController class]] && root.selectedIndex == 3);
        });
        [_runner check:@"url_scheme_settings" condition:settingsLinkOK detail:nil];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[root.viewControllers objectAtIndex:3] popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
        });
        PPAT3Log(@"PHASE3_LINKS video=%d search=%d space=%d settings=%d", videoLinkOK ? 1 : 0, searchLinkOK ? 1 : 0, spaceLinkOK ? 1 : 0, settingsLinkOK ? 1 : 0);
    }

    // 3. Memory-warning callback releases image memory.
    PPImageCache *imageCache = [PPImageCache sharedCache];
    [imageCache clearMemoryCache];
    NSString *memImageURL = @"https://i0.hdslb.com/bfs/archive/5d5cfa8e04c7001f0929fe26032d8a3cc15b8f22.jpg";
    PPImageFetchResult *memFetch = [imageCache fetchImageFromSourceURL:memImageURL width:320 height:200 forceReload:YES error:NULL];
    BOOL hadMemory = (memFetch.image != nil && imageCache.currentMemoryUsageBytes > 0);
    dispatch_sync(dispatch_get_main_queue(), ^{
        id<UIApplicationDelegate> delegate = [[UIApplication sharedApplication] delegate];
        if ([delegate respondsToSelector:@selector(applicationDidReceiveMemoryWarning:)]) {
            [delegate applicationDidReceiveMemoryWarning:[UIApplication sharedApplication]];
        }
    });
    BOOL releasedMemory = (imageCache.currentMemoryUsageBytes == 0);
    [_runner check:@"memory_warning_releases_image_memory" condition:(hadMemory && releasedMemory) detail:[NSString stringWithFormat:@"had=%d mem_after=%u", hadMemory ? 1 : 0, imageCache.currentMemoryUsageBytes]];

    // 4. Route A/B/C real playback regression + repeated seeks.
    NSString *bvid = @"BV16EmUz3EH1";
    PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
    [_runner check:@"route_regression_view_info" condition:(view != nil) detail:view ? [NSString stringWithFormat:@"aid=%lld cid=%lld", view.aid, view.cid] : @"nil"];
    if (view != nil) {
        long long cid = view.cid;
        if ([view.pages count] > 0) cid = [(PPVideoPageInfo *)[view.pages objectAtIndex:0] cid];
        NSArray *routes = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:bvid cid:cid qn:64 error:NULL];
        PPVideoPlayRouteResult *routeA = nil, *routeB = nil, *routeC = nil;
        for (PPVideoPlayRouteResult *r in routes) {
            if (![[PPVideoAPI class] isPlayableRoute:r]) continue;
            if ([r.routeName isEqualToString:@"A"]) routeA = r;
            else if ([r.routeName isEqualToString:@"B"]) routeB = r;
            else if ([r.routeName isEqualToString:@"C"]) routeC = r;
        }
        NSArray *repeatedTargets = @[@10, @25, @15, @35, @20, @30];
        BOOL okA = [self playRoute:routeA name:@"A" seekTargets:repeatedTargets];
        [_runner check:@"route_a_long_playback_repeated_seeks" condition:okA detail:routeA ? [routeA compactSummary] : @"route A unavailable"];
        BOOL okB = [self playRoute:routeB name:@"B" seekTargets:@[@15]];
        [_runner check:@"route_b_real_playback" condition:okB detail:routeB ? [routeB compactSummary] : @"route B unavailable"];
        BOOL okC = [self playRoute:routeC name:@"C" seekTargets:@[@15]];
        [_runner check:@"route_c_tv_protocol0_playback" condition:(okC && [routeC.endpointPath isEqualToString:@"/x/tv/playurl"]) detail:routeC ? [routeC compactSummary] : @"route C unavailable"];
        PPAT3Log(@"PHASE3_ROUTE_SUMMARY A=%d B=%d C=%d cid=%lld", okA ? 1 : 0, okB ? 1 : 0, okC ? 1 : 0, cid);
    }
    PPVideoProxyServer *proxy = [PPVideoProxyServer sharedServer];
    [proxy invalidateAll];
    [proxy stop];
    [NSThread sleepForTimeInterval:0.8];
    [_runner check:@"phase3_proxy_handles_recycled" condition:(proxy.activeConnectionCount == 0 && !proxy.running) detail:[NSString stringWithFormat:@"active=%lu running=%d", (unsigned long)proxy.activeConnectionCount, proxy.running ? 1 : 0]];

    // 5. Home list rapid scroll / allocation regression in an isolated window.
    UIWindow *originalWindow = [[UIApplication sharedApplication] keyWindow];
    __block UIWindow *scrollWindow = nil;
    __block PPHomeViewController *scrollHome = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        scrollWindow = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
        UIViewController *blank = [[UIViewController alloc] init];
        blank.view.backgroundColor = [UIColor whiteColor];
        UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:blank];
        scrollWindow.rootViewController = nav;
        [scrollWindow makeKeyAndVisible];
        scrollHome = [[PPHomeViewController alloc] init];
        [nav pushViewController:scrollHome animated:NO];
    });
    BOOL homeLoaded = [self waitUntil3:^BOOL{ return (scrollHome.visibleItemCount > 0); } timeout:30.0];
    if (homeLoaded) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [scrollHome selectChannel:1]; });
        homeLoaded = [self waitUntil3:^BOOL{ return (scrollHome.currentChannel == 1 && scrollHome.visibleItemCount > 0); } timeout:30.0];
        if (!homeLoaded) {
            dispatch_sync(dispatch_get_main_queue(), ^{ [scrollHome selectChannel:0]; });
            homeLoaded = [self waitUntil3:^BOOL{ return (scrollHome.currentChannel == 0 && scrollHome.visibleItemCount > 0); } timeout:30.0];
        }
    }
    __block UITableView *table = nil;
    if (homeLoaded) {
        dispatch_sync(dispatch_get_main_queue(), ^{ table = (UITableView *)[scrollHome valueForKey:@"_tableView"]; });
    }
    BOOL scrolled = NO;
    if (table != nil) {
        for (int i = 0; i < 28; i++) {
            dispatch_sync(dispatch_get_main_queue(), ^{
                CGFloat maxY = MAX(0.0, table.contentSize.height - table.bounds.size.height);
                table.contentOffset = CGPointMake(0.0, (i % 2 == 0) ? maxY : MIN(maxY, 140.0));
            });
            [NSThread sleepForTimeInterval:0.1];
            [self sample3];
        }
        scrolled = (table.contentSize.height > 0.0);
    }
    [_runner check:@"home_fast_scroll_no_crash" condition:(homeLoaded && scrolled) detail:[NSString stringWithFormat:@"loaded=%d rows=%ld content_h=%.0f", homeLoaded ? 1 : 0, (long)scrollHome.visibleRowCount, table != nil ? table.contentSize.height : 0.0]];
    dispatch_sync(dispatch_get_main_queue(), ^{
        scrollWindow.hidden = YES;
        [originalWindow makeKeyAndVisible];
    });
    {
        id<UIApplicationDelegate> delegate = [[UIApplication sharedApplication] delegate];
        if ([delegate respondsToSelector:@selector(applicationDidReceiveMemoryWarning:)]) {
            [delegate applicationDidReceiveMemoryWarning:[UIApplication sharedApplication]];
        }
    }
    PPAT3Log(@"PHASE3_HOME_SCROLL loaded=%d items=%ld max_rss_mb=%.1f peak_cpu_pct=%.0f memory_after_warning=%u",
             homeLoaded ? 1 : 0, (long)scrollHome.visibleItemCount, _peakRSS, _peakCPU, imageCache.currentMemoryUsageBytes);

    // 6. Final stress metrics.
    [self sample3];
    [_runner check:@"phase3_peak_rss_safe" condition:(_peakRSS < 256.0) detail:[NSString stringWithFormat:@"peak_rss_mb=%.1f peak_cpu_pct=%.0f", _peakRSS, _peakCPU]];
    PPAT3Log(@"PHASE3_METRICS peak_rss_mb=%.1f peak_cpu_pct=%.0f proxy_peak_connections=%lu", _peakRSS, _peakCPU, (unsigned long)proxy.peakConcurrentConnectionCount);
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

@end

#endif
