#ifdef ENABLE_AUTOTEST

#import "PPAutotestBugfix.h"
#import "PPDynamicAPI.h"
#import "PPFeedAPI.h"
#import "PPCookieStore.h"
#import "PPVideoDetailViewController.h"
#import "PPRootTabBarController.h"
#import "PPHomeViewController.h"
#import "PPSearchViewController.h"
#import "PPDynamicsViewController.h"
#import "PPMeViewController.h"
#import "PPSettingsViewController.h"
#import "PPUserVideoListViewController.h"
#import "PPPreferences.h"
#import "PPProcessMetrics.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPVideoAPI.h"
#import "PPVideoProxyServer.h"
#import "PPPlayerController.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdarg.h>

@interface PPVideoDetailViewController (P0Test)
- (void)replaceWithVideoBVID:(NSString *)bvid;
- (void)loadVideoWithBVID:(NSString *)bvid;
+ (void)setForceFirstRouteFailure:(BOOL)value;
@end

static NSString * const PPBKLogPath = @"/var/mobile/PiliPlusIOS6.log";
static NSString * const PPShotDirectory = @"/var/mobile/piliplus_shots";

static void PPBKLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPBKLogPath];
    if (handle == nil) {
        [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:PPBKLogPath atomically:YES];
    } else {
        @try {
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        } @finally {
            [handle closeFile];
        }
    }
}

typedef CGImageRef (*PPBKScreenImageFn)(void);

// Capture the real device framebuffer where UIGetScreenImage is exported
// (iOS 2–6). Fall back to a layer render only if the private API is absent.
static BOOL PPBKSaveScreen(NSString *name) {
    if (![NSThread isMainThread]) {
        __block BOOL captured = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ captured = PPBKSaveScreen(name); });
        return captured;
    }
    NSFileManager *fm = [NSFileManager defaultManager];
    (void)[fm createDirectoryAtPath:PPShotDirectory withIntermediateDirectories:YES attributes:nil error:NULL];
    UIImage *image = nil;
    BOOL viaSystem = NO;
    void *symbol = dlsym(RTLD_DEFAULT, "UIGetScreenImage");
    if (symbol != NULL) {
        union { void *ptr; PPBKScreenImageFn fn; } convert;
        convert.ptr = symbol;
        CGImageRef cg = convert.fn();
        if (cg != NULL) {
            image = [UIImage imageWithCGImage:cg scale:[UIScreen mainScreen].scale orientation:UIImageOrientationUp];
            CGImageRelease(cg);
            viaSystem = YES;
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
    if (image == nil) {
        PPBKLog(@"SCREEN_FILE name=%@ ok=0 reason=no-image", name);
        return NO;
    }
    NSData *png = UIImagePNGRepresentation(image);
    NSString *path = [PPShotDirectory stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    BOOL ok = [png writeToFile:path atomically:YES];
    PPBKLog(@"SCREEN_FILE name=%@ ok=%d bytes=%lu pixels=%lu x %lu via=%@",
             name, ok ? 1 : 0, (unsigned long)[png length],
             (unsigned long)CGImageGetWidth(image.CGImage), (unsigned long)CGImageGetHeight(image.CGImage),
             viaSystem ? @"UIGetScreenImage" : @"layer-fallback");
    return ok;
}

@interface PPBugfixTester () {
    PPAutotestRunner *__weak _runner;
}
- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout;
- (void)showControlsOfDetail:(PPVideoDetailViewController *)detail;
- (PPPlayerController *)controllerOfDetail:(PPVideoDetailViewController *)detail;
- (float)actualRateOfDetail:(PPVideoDetailViewController *)detail;
- (void)tapDetailButton:(NSString *)key detail:(PPVideoDetailViewController *)detail;
@end

@implementation PPBugfixTester

+ (instancetype)sharedTester {
    static PPBugfixTester *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPBugfixTester alloc] init];
    }
    return shared;
}

- (BOOL)waitUntil:(BOOL (^)(void))predicate timeout:(NSTimeInterval)timeout {
    NSTimeInterval deadline = CFAbsoluteTimeGetCurrent() + timeout;
    while (CFAbsoluteTimeGetCurrent() < deadline) {
        if (predicate != nil && predicate()) return YES;
        [NSThread sleepForTimeInterval:0.15];
    }
    return predicate != nil ? predicate() : NO;
}

- (void)showControlsOfDetail:(PPVideoDetailViewController *)detail {
    SEL selector = @selector(showControls);
    if ([detail respondsToSelector:selector]) {
        IMP imp = [detail methodForSelector:selector];
        if (imp != NULL) ((void (*)(id, SEL))imp)(detail, selector);
    }
}

- (PPPlayerController *)controllerOfDetail:(PPVideoDetailViewController *)detail {
    id value = [detail valueForKey:@"_player"];
    return [value isKindOfClass:[PPPlayerController class]] ? (PPPlayerController *)value : nil;
}

- (float)actualRateOfDetail:(PPVideoDetailViewController *)detail {
    __block float rate = 0.0f;
    dispatch_sync(dispatch_get_main_queue(), ^{
        PPPlayerController *controller = [self controllerOfDetail:detail];
        if (controller != nil) rate = controller.player.rate;
    });
    return rate;
}

- (void)tapDetailButton:(NSString *)key detail:(PPVideoDetailViewController *)detail {
    dispatch_sync(dispatch_get_main_queue(), ^{
        [self showControlsOfDetail:detail];
        id value = [detail valueForKey:key];
        if ([value isKindOfClass:[UIButton class]]) {
            [(UIButton *)value sendActionsForControlEvents:UIControlEventTouchUpInside];
        }
    });
}

- (void)runWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== Bugfix checks (logged-in real-device diagnostic) ===");
    PPCookieStore *store = [PPCookieStore sharedStore];
    BOOL loggedIn = store.isLoggedIn;
    [_runner check:@"logged_in_session_available" condition:loggedIn detail:[NSString stringWithFormat:@"accounts=%lu", (unsigned long)store.accountCount]];
    PPBKLog(@"BUGFIX_LOGIN logged_in=%d accounts=%lu", loggedIn ? 1 : 0, (unsigned long)store.accountCount);

    // 1. The dynamics feed previously aborted in PPDynamicItem initWithDictionary:.
    PPDynamicFeedResult *feed = [[PPDynamicAPI sharedAPI] fetchFeedWithOffset:@"" error:NULL];
    NSInteger videoItems = 0, imageItems = 0, otherItems = 0;
    for (PPDynamicItem *item in feed.items) {
        if (item.kind == 1) videoItems += 1;
        else if (item.kind == 2) imageItems += 1;
        else otherItems += 1;
    }
    [_runner check:@"logged_dynamics_feed_parsed" condition:(feed.apiCode == 0 && [feed.items count] > 0) detail:[NSString stringWithFormat:@"code=%ld items=%lu video=%ld image=%ld other=%ld", (long)feed.apiCode, (unsigned long)[feed.items count], (long)videoItems, (long)imageItems, (long)otherItems]];
    PPBKLog(@"BUGFIX_DYNAMICS code=%ld items=%lu video=%ld image=%ld other=%ld", (long)feed.apiCode, (unsigned long)[feed.items count], (long)videoItems, (long)imageItems, (long)otherItems);

    // 2. Actual detail page in the real app window/navigation stack, with the
    //    logged-in account (heartbeat + cloud progress active). A separate
    //    temporary window would tear down its navigation stack during cleanup
    //    and is not representative of a user's back/push transitions.
    UIWindow *originalWindow = [[UIApplication sharedApplication] keyWindow];
    __block PPRootTabBarController *root = nil;
    __block UINavigationController *homeNav = nil;
    __block PPHomeViewController *home = nil;
    __block PPVideoDetailViewController *detail = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([originalWindow.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
            root = (PPRootTabBarController *)originalWindow.rootViewController;
            for (UIViewController *controller in root.viewControllers) {
                if ([controller isKindOfClass:[UINavigationController class]]) [(UINavigationController *)controller popToRootViewControllerAnimated:NO];
            }
            root.selectedIndex = 0;
            homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
            id homeObject = [homeNav.viewControllers objectAtIndex:0];
            if ([homeObject isKindOfClass:[PPHomeViewController class]]) home = (PPHomeViewController *)homeObject;
        }
    });
    if (home == nil) {
        [_runner check:@"detail_ready_with_logged_in" condition:NO detail:@"root-tabbar-unavailable"];
        return;
    }
    if (![self waitUntil:^BOOL{ return (home.visibleItemCount > 0); } timeout:20.0]) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home reloadForLayoutChange]; });
        [self waitUntil:^BOOL{ return (home.visibleItemCount > 0); } timeout:20.0];
    }
    __block NSString *chosenBVID = @"BV16EmUz3EH1";
    dispatch_sync(dispatch_get_main_queue(), ^{
        id items = [home valueForKey:@"_items"];
        if ([items isKindOfClass:[NSArray class]] && [items count] > 0) {
            id firstItem = [items objectAtIndex:0];
            if ([firstItem isKindOfClass:[PPFeedVideoItem class]] && [((PPFeedVideoItem *)firstItem).bvid length] > 0) {
                chosenBVID = [((PPFeedVideoItem *)firstItem).bvid copy];
            }
        }
        detail = [[PPVideoDetailViewController alloc] initWithBVID:chosenBVID];
        [homeNav pushViewController:detail animated:NO];
    });
    PPBKLog(@"BUGFIX_VIDEO_BVID %@", chosenBVID);
    BOOL ready = [self waitUntil:^BOOL{ return (detail.playerReady && detail.playbackTime > 0.3); } timeout:48.0];
    [_runner check:@"detail_ready_with_logged_in" condition:ready detail:[NSString stringWithFormat:@"label=%@ route=%@ time=%.1f attempts=%lu", detail.displayedQualityLabel, detail.currentRouteName, detail.playbackTime, (unsigned long)detail.currentRouteAttempts]];
    PPBKLog(@"BUGFIX_DETAIL_READY ready=%d label=%@ route=%@ attempts=%lu time=%.1f rss_mb=%.1f", ready ? 1 : 0, detail.displayedQualityLabel, detail.currentRouteName, (unsigned long)detail.currentRouteAttempts, detail.playbackTime, [PPProcessMetrics residentMegabytes]);
    if (!ready) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; root.selectedIndex = 0; });
        [NSThread sleepForTimeInterval:0.6];
        return;
    }

    // The detail page must start playback on its own after the resume seek.
    // Do not mask a failed autoplay with the following button click.
    BOOL autoStarted = [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f); } timeout:14.0];
    [_runner check:@"detail_autoplay_after_ready" condition:autoStarted detail:[NSString stringWithFormat:@"rate=%.2f time=%.1f", [self actualRateOfDetail:detail], detail.playbackTime]];
    PPBKLog(@"BUGFIX_AUTOPLAY started=%d rate=%.2f time=%.1f", autoStarted ? 1 : 0, [self actualRateOfDetail:detail], detail.playbackTime);

    // Make sure actual playback is running before testing controls.
    if ([self actualRateOfDetail:detail] < 0.5f) {
        [self tapDetailButton:@"_playButton" detail:detail];
        [self waitUntil:^BOOL{ return [self actualRateOfDetail:detail] > 0.5f; } timeout:6.0];
    }
    float startRate = [self actualRateOfDetail:detail];
    BOOL playing = [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime > 1.0); } timeout:12.0];
    [_runner check:@"detail_actual_playing" condition:playing detail:[NSString stringWithFormat:@"rate=%.2f time=%.1f", startRate, detail.playbackTime]];

    // Run the 20 s monitor in the middle of the video, not at a cloud-resume
    // position near the end: otherwise auto-next would legitimately replace
    // this controller while the monitor is still sampling it.
    dispatch_sync(dispatch_get_main_queue(), ^{
        PPPlayerController *controller = [self controllerOfDetail:detail];
        if (controller.duration > 60.0) [controller seekToTime:15.0 completion:nil];
    });
    BOOL seeked = [self waitUntil:^BOOL{ return (detail.playbackTime >= 14.0 && detail.playbackTime < 60.0); } timeout:8.0];
    [self waitUntil:^BOOL{ return [self actualRateOfDetail:detail] > 0.5f; } timeout:6.0];
    PPBKLog(@"BUGFIX_SEEK_SANDBOX seeked=%d time=%.1f rate=%.2f", seeked ? 1 : 0, detail.playbackTime, [self actualRateOfDetail:detail]);

    // 3. Hit-test every interactive control while the overlay is visible. If a
    //    surface/overlay is above the controls this catches it without touch I/O.
    __block NSMutableArray *hitResults = [NSMutableArray array];
    __block BOOL allHittable = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{
        [self showControlsOfDetail:detail];
        NSArray *keys = @[@"_playButton", @"_speedButton", @"_qualityButton", @"_fullscreenButton", @"_backButton"];
        for (NSString *key in keys) {
            id value = [detail valueForKey:key];
            UIButton *button = [value isKindOfClass:[UIButton class]] ? (UIButton *)value : nil;
            BOOL ok = NO;
            NSString *hitClass = @"nil";
            if (button != nil) {
                CGPoint center = [button convertPoint:CGPointMake(button.bounds.size.width / 2.0, button.bounds.size.height / 2.0) toView:detail.view];
                UIView *hit = [detail.view hitTest:center withEvent:nil];
                hitClass = hit != nil ? NSStringFromClass([hit class]) : @"nil";
                ok = (hit == button || [hit isDescendantOfView:button]);
                if (!ok) allHittable = NO;
            } else {
                allHittable = NO;
            }
            [hitResults addObject:[NSString stringWithFormat:@"%@:%d:%@", key, ok ? 1 : 0, hitClass]];
        }
    });
    [_runner check:@"player_buttons_hittable" condition:allHittable detail:[hitResults componentsJoinedByString:@" "]];
    PPBKLog(@"BUGFIX_HITTEST %@", [hitResults componentsJoinedByString:@" "]);

    // 4. Real target/action path through the UIButton (not a direct method call).
    [self tapDetailButton:@"_playButton" detail:detail];
    [NSThread sleepForTimeInterval:0.7];
    float pausedRate = [self actualRateOfDetail:detail];
    BOOL pausedOK = (pausedRate < 0.05f);
    [self tapDetailButton:@"_playButton" detail:detail];
    NSTimeInterval resumeBase = detail.playbackTime;
    BOOL resumed = [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime > resumeBase + 0.3); } timeout:7.0];
    [_runner check:@"play_pause_button_action" condition:(pausedOK && resumed) detail:[NSString stringWithFormat:@"paused_rate=%.2f resumed=%d", pausedRate, resumed ? 1 : 0]];
    PPBKLog(@"BUGFIX_PLAY_BUTTON paused_rate=%.2f resumed=%d rate_now=%.2f", pausedRate, resumed ? 1 : 0, [self actualRateOfDetail:detail]);

    [self tapDetailButton:@"_speedButton" detail:detail];
    [NSThread sleepForTimeInterval:0.5];
    float speedAfter = detail.playbackRate;
    BOOL speedOK = fabsf(speedAfter - 1.25f) < 0.02f;
    for (int i = 0; i < 5; i++) {
        [self tapDetailButton:@"_speedButton" detail:detail];
        [NSThread sleepForTimeInterval:0.2];
    }
    BOOL speedRestored = fabsf(detail.playbackRate - 1.0f) < 0.02f;
    [_runner check:@"speed_button_action" condition:(speedOK && speedRestored) detail:[NSString stringWithFormat:@"after_first=%.2f restored=%.2f", speedAfter, detail.playbackRate]];
    PPBKLog(@"BUGFIX_SPEED_BUTTON after_first=%.2f restored=%.2f", speedAfter, detail.playbackRate);

    [self tapDetailButton:@"_fullscreenButton" detail:detail];
    [NSThread sleepForTimeInterval:0.5];
    BOOL entered = detail.isFullscreenMode;
    BOOL hidden = [[UIApplication sharedApplication] isStatusBarHidden];
    [self tapDetailButton:@"_fullscreenButton" detail:detail];
    [NSThread sleepForTimeInterval:0.4];
    BOOL exited = !detail.isFullscreenMode;
    BOOL restored = ![[UIApplication sharedApplication] isStatusBarHidden];
    [_runner check:@"fullscreen_button_action" condition:(entered && hidden && exited && restored) detail:[NSString stringWithFormat:@"entered=%d hidden=%d exited=%d status_restored=%d", entered ? 1 : 0, hidden ? 1 : 0, exited ? 1 : 0, restored ? 1 : 0]];
    PPBKLog(@"BUGFIX_FULLSCREEN_BUTTON entered=%d hidden=%d exited=%d restored=%d", entered ? 1 : 0, hidden ? 1 : 0, exited ? 1 : 0, restored ? 1 : 0);
    // iOS 6 regression: status bar must be restored BEFORE the nav bar, else the
    // nav bar stays at y=0 and the status bar clips its top (screen looks shifted up).
    CGFloat exitNavY = detail.navigationController.navigationBar.frame.origin.y;
    BOOL exitNavOK = (!detail.navigationController.navigationBarHidden &&
                      ![[UIApplication sharedApplication] isStatusBarHidden] &&
                      exitNavY >= 19.0 && exitNavY <= 21.0);
    [_runner check:@"fullscreen_exit_navbar_below_statusbar" condition:exitNavOK detail:[NSString stringWithFormat:@"navY=%.1f statusHidden=%d", exitNavY, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0]];
    PPBKLog(@"BUGFIX_FULLSCREEN_EXIT_NAVY navY=%.1f statusHidden=%d", exitNavY, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0);

    // 5. Simulate an AVPlayer stall by dropping its rate without calling pause:
    //    the run-loop watchdog must re-arm playback and the UI must not stick.
    NSTimeInterval beforeStall = detail.playbackTime;
    dispatch_sync(dispatch_get_main_queue(), ^{
        PPPlayerController *controller = [self controllerOfDetail:detail];
        controller.player.rate = 0.0f;
    });
    BOOL recovered = [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime > beforeStall + 0.5); } timeout:5.0];
    [_runner check:@"stall_watchdog_recovery" condition:recovered detail:[NSString stringWithFormat:@"rate=%.2f time=%.1f->%.1f", [self actualRateOfDetail:detail], beforeStall, detail.playbackTime]];
    PPBKLog(@"BUGFIX_STALL_RECOVERY recovered=%d rate=%.2f time=%.1f->%.1f", recovered ? 1 : 0, [self actualRateOfDetail:detail], beforeStall, detail.playbackTime);

    // 6. 20 s of normal playback while sampling main-thread latency and rate.
    int samples = 0, drops = 0, unrecovered = 0;
    double maxMainWaitMs = 0.0;
    double peakRSS = 0.0;
    CFAbsoluteTime endTime = CFAbsoluteTimeGetCurrent() + 20.0;
    while (CFAbsoluteTimeGetCurrent() < endTime) {
        @autoreleasepool {
            CFAbsoluteTime before = CFAbsoluteTimeGetCurrent();
            dispatch_sync(dispatch_get_main_queue(), ^{ (void)0; });
            double waitMs = (CFAbsoluteTimeGetCurrent() - before) * 1000.0;
            if (waitMs > maxMainWaitMs) maxMainWaitMs = waitMs;
            float rate = [self actualRateOfDetail:detail];
            samples += 1;
            double rss = [PPProcessMetrics residentMegabytes];
            if (rss > peakRSS) peakRSS = rss;
            if (rate < 0.05f) {
                drops += 1;
                BOOL recoveredDrop = [self waitUntil:^BOOL{ return [self actualRateOfDetail:detail] > 0.5f; } timeout:2.5];
                if (!recoveredDrop) unrecovered += 1;
                PPBKLog(@"BUGFIX_MONITOR_DROP sample=%d recovered=%d rate=%.2f time=%.1f", samples, recoveredDrop ? 1 : 0, [self actualRateOfDetail:detail], detail.playbackTime);
            }
            [NSThread sleepForTimeInterval:0.4];
        }
    }
    [_runner check:@"playback_monitor_stable" condition:(unrecovered == 0 && samples >= 30) detail:[NSString stringWithFormat:@"samples=%d unexplained_drops_recovered=%d unrecovered=%d", samples, drops - unrecovered, unrecovered]];
    [_runner check:@"main_thread_responsive_during_playback" condition:(maxMainWaitMs < 1000.0) detail:[NSString stringWithFormat:@"max_main_wait_ms=%.0f", maxMainWaitMs]];
    PPBKLog(@"BUGFIX_MONITOR samples=%d drops=%d unrecovered=%d max_main_wait_ms=%.0f peak_rss_mb=%.1f", samples, drops, unrecovered, maxMainWaitMs, peakRSS);

    dispatch_sync(dispatch_get_main_queue(), ^{
        [homeNav popToRootViewControllerAnimated:NO];
        root.selectedIndex = 0;
    });
    [NSThread sleepForTimeInterval:0.8];
    // Verify the exact user scenario: after returning to the root list the nav bar
    // must still sit below the status bar (no persistent 20pt upward shift).
    CGFloat rootNavY = homeNav.navigationBar.frame.origin.y;
    BOOL rootNavOK = (!homeNav.navigationBarHidden && ![[UIApplication sharedApplication] isStatusBarHidden] &&
                      rootNavY >= 19.0 && rootNavY <= 21.0);
    [_runner check:@"return_to_root_navbar_below_statusbar" condition:rootNavOK detail:[NSString stringWithFormat:@"navY=%.1f hidden=%d statusHidden=%d", rootNavY, homeNav.navigationBarHidden ? 1 : 0, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0]];
    PPBKLog(@"BUGFIX_RETURN_ROOT_NAVY navY=%.1f hidden=%d statusHidden=%d", rootNavY, homeNav.navigationBarHidden ? 1 : 0, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0);
    [UIApplication sharedApplication].idleTimerDisabled = NO;
}

- (void)runScreensWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== Screens mode start ===");
    NSFileManager *fm = [NSFileManager defaultManager];
    (void)[fm removeItemAtPath:PPShotDirectory error:NULL];
    (void)[fm createDirectoryAtPath:PPShotDirectory withIntermediateDirectories:YES attributes:nil error:NULL];
    PPCookieStore *store = [PPCookieStore sharedStore];
    PPBKLog(@"SCREENS_LOGIN logged_in=%d accounts=%lu", store.isLoggedIn ? 1 : 0, (unsigned long)store.accountCount);
    [_runner check:@"screens_logged_in_session" condition:store.isLoggedIn detail:[NSString stringWithFormat:@"accounts=%lu", (unsigned long)store.accountCount]];
    PPPreferences *prefs = [PPPreferences sharedPreferences];
    BOOL oldDouble = prefs.doubleColumn;

    __block PPRootTabBarController *root = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
        if (root != nil) {
            for (UIViewController *controller in root.viewControllers) {
                if ([controller isKindOfClass:[UINavigationController class]]) [(UINavigationController *)controller popToRootViewControllerAnimated:NO];
            }
            root.selectedIndex = 0;
        }
    });
    if (root == nil) {
        [_runner check:@"screens_root_tabbar" condition:NO detail:nil];
        return;
    }
    UINavigationController *homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
    PPHomeViewController *home = (PPHomeViewController *)[homeNav.viewControllers objectAtIndex:0];
    if (![home isKindOfClass:[PPHomeViewController class]]) {
        [_runner check:@"screens_home_controller" condition:NO detail:NSStringFromClass([home class])];
        return;
    }
    if (![self waitUntil:^BOOL{ return (home.visibleItemCount > 0); } timeout:25.0]) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home reloadForLayoutChange]; });
        [self waitUntil:^BOOL{ return (home.visibleItemCount > 0); } timeout:25.0];
    }
    [NSThread sleepForTimeInterval:2.5];
    PPBKSaveScreen(@"01_home_single");

    prefs.doubleColumn = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });
    [NSThread sleepForTimeInterval:1.2];
    PPBKSaveScreen(@"02_home_double");
    prefs.doubleColumn = oldDouble;
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });

    __block PPSearchViewController *search = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        root.selectedIndex = 1;
        UINavigationController *searchNav = (UINavigationController *)[root.viewControllers objectAtIndex:1];
        search = (PPSearchViewController *)[searchNav.viewControllers objectAtIndex:0];
        if ([search isKindOfClass:[PPSearchViewController class]]) [search searchWithKeyword:@"编程"];
    });
    if ([search isKindOfClass:[PPSearchViewController class]]) {
        if (![self waitUntil:^BOOL{ return (search.resultCount > 0); } timeout:25.0]) {
            dispatch_sync(dispatch_get_main_queue(), ^{ [search searchWithKeyword:@"编程"]; });
            [self waitUntil:^BOOL{ return (search.resultCount > 0); } timeout:25.0];
        }
        [NSThread sleepForTimeInterval:1.0];
        PPBKSaveScreen(@"03_search_results");
        PPBKLog(@"SCREENS_SEARCH results=%ld", (long)search.resultCount);
    }

    NSString *videoBVID = @"BV16EmUz3EH1";
    id homeItems = [home valueForKey:@"_items"];
    if ([homeItems isKindOfClass:[NSArray class]] && [homeItems count] > 0) {
        id firstItem = [homeItems objectAtIndex:0];
        if ([firstItem isKindOfClass:[PPFeedVideoItem class]] && [((PPFeedVideoItem *)firstItem).bvid length] > 0) {
            videoBVID = [((PPFeedVideoItem *)firstItem).bvid copy];
        }
    }
    PPBKLog(@"SCREENS_VIDEO_BVID %@", videoBVID);
    __block PPVideoDetailViewController *detail = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        root.selectedIndex = 0;
        [homeNav popToRootViewControllerAnimated:NO];
        detail = [[PPVideoDetailViewController alloc] initWithBVID:videoBVID];
        [homeNav pushViewController:detail animated:NO];
    });
    BOOL ready = [self waitUntil:^BOOL{ return (detail.playerReady && detail.playbackTime > 0.3); } timeout:48.0];
    BOOL playingNow = NO;
    if (ready) {
        playingNow = [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime > 0.5f); } timeout:15.0];
    }
    PPBKLog(@"SCREENS_VIDEO ready=%d playing=%d rate=%.2f label=%@ route=%@ time=%.1f", ready ? 1 : 0, playingNow ? 1 : 0, [self actualRateOfDetail:detail], detail.displayedQualityLabel, detail.currentRouteName, detail.playbackTime);
    if (ready) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [self showControlsOfDetail:detail]; });
        [NSThread sleepForTimeInterval:0.8];
        PPBKSaveScreen(@"04_video_playing");
        __block UISegmentedControl *commentSegment = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            id segmentObject = [detail valueForKey:@"_segment"];
            if ([segmentObject isKindOfClass:[UISegmentedControl class]]) {
                commentSegment = (UISegmentedControl *)segmentObject;
                commentSegment.selectedSegmentIndex = 1;
                [commentSegment sendActionsForControlEvents:UIControlEventValueChanged];
            }
        });
        if (commentSegment != nil) {
            [self waitUntil:^BOOL{ return (detail.loadedCommentCount > 0); } timeout:25.0];
            dispatch_sync(dispatch_get_main_queue(), ^{ [self showControlsOfDetail:detail]; });
            [NSThread sleepForTimeInterval:0.8];
            PPBKSaveScreen(@"05_video_comments");
            PPBKLog(@"SCREENS_COMMENTS count=%ld", (long)detail.loadedCommentCount);
        }
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.9];
        PPBKSaveScreen(@"06_fullscreen_landscape");
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.4];
    } else {
        PPBKSaveScreen(@"04_video_loading");
    }
    dispatch_sync(dispatch_get_main_queue(), ^{
        [homeNav popToRootViewControllerAnimated:NO];
        root.selectedIndex = 2;
    });
    [NSThread sleepForTimeInterval:0.5];
    __block PPDynamicsViewController *dynamics = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:2];
        dynamics = (PPDynamicsViewController *)[nav.viewControllers objectAtIndex:0];
    });
    if ([dynamics isKindOfClass:[PPDynamicsViewController class]]) {
        [self waitUntil:^BOOL{ return (dynamics.visibleItemCount > 0); } timeout:25.0];
        [NSThread sleepForTimeInterval:1.2];
        PPBKSaveScreen(@"07_dynamics");
        PPBKLog(@"SCREENS_DYNAMICS items=%ld prompt=%d", (long)dynamics.visibleItemCount, dynamics.showsLoginPrompt ? 1 : 0);
    }

    dispatch_sync(dispatch_get_main_queue(), ^{ root.selectedIndex = 3; });
    [NSThread sleepForTimeInterval:3.5];
    PPBKSaveScreen(@"08_me");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav pushViewController:[[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindHistory folderID:0 folderTitle:@""] animated:NO];
    });
    [NSThread sleepForTimeInterval:3.5];
    PPBKSaveScreen(@"09_history");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav popToRootViewControllerAnimated:NO];
        [nav pushViewController:[[PPSettingsViewController alloc] init] animated:NO];
    });
    [NSThread sleepForTimeInterval:0.8];
    PPBKSaveScreen(@"10_settings");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav popToRootViewControllerAnimated:NO];
        root.selectedIndex = 0;
    });
    prefs.doubleColumn = oldDouble;
    [NSThread sleepForTimeInterval:0.5];
    NSArray *files = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:PPShotDirectory error:NULL];
    [_runner check:@"screens_capture_files_present" condition:([files count] >= 8) detail:[NSString stringWithFormat:@"count=%lu files=%@", (unsigned long)[files count], [files componentsJoinedByString:@","]]];
    PPBKLog(@"=== Screens mode complete files=%lu ===", (unsigned long)[files count]);
}


- (void)runQn80WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== QN80 probe start (Route C /x/tv/playurl protocol=0 qn=80, read-only) ===");
    NSArray *bvs = @[@"BV16EmUz3EH1", @"BV1UHmmzJETY"];
    for (NSString *bvid in bvs) {
        PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
        if (view == nil) {
            [_runner check:[NSString stringWithFormat:@"qn80_%@", bvid] condition:NO detail:@"viewInfo failed"];
            continue;
        }
        long long firstCid = view.cid;
        if ([view.pages count] > 0) firstCid = [(PPVideoPageInfo *)[view.pages objectAtIndex:0] cid];
        NSArray *routes = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:bvid cid:firstCid qn:80 error:NULL];
        PPVideoPlayRouteResult *c = nil; PPVideoPlayRouteResult *a = nil;
        for (PPVideoPlayRouteResult *r in routes) {
            if ([r.routeName isEqualToString:@"C"]) c = r;
            else if ([r.routeName isEqualToString:@"A"]) a = r;
        }
        BOOL cSingle = (c != nil && c.apiCode == 0 && c.durlCount == 1 && c.isMP4 && [c.candidateURLs count] > 0);
        BOOL c1080 = (cSingle && c.quality == 80 && c.videoCodecid == 7);
        NSString *accept = c ? [[c.acceptQualities valueForKey:@"stringValue"] componentsJoinedByString:@","] : @"-";
        PPBKLog(@"QN80_PROBE bv=%@ cid=%lld routeC=%@", bvid, firstCid, c ? [c compactSummary] : @"nil");
        PPBKLog(@"QN80_PROBE_A bv=%@ routeA=%@", bvid, a ? [a compactSummary] : @"nil");
        PPBKLog(@"QN80_VERDICT bv=%@ singleMP4=%d quality=%ld codecid=%ld durl=%ld fmt=%@ accept=%@", bvid, cSingle?1:0, (long)(c?c.quality:-1), (long)(c?c.videoCodecid:-1), (long)(c?c.durlCount:-1), c?c.format:@"-", accept);
        [_runner check:[NSString stringWithFormat:@"qn80_%@", bvid] condition:c1080 detail:c ? [c compactSummary] : @"nil"];
    }
    PPBKLog(@"=== QN80 probe done ===");
}

- (void)runSwitch5WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== Switch5 (in-place loadVideoWithBVID) start ===");
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    __block PPRootTabBarController *root = nil; __block UINavigationController *nav = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
            root = (PPRootTabBarController *)window.rootViewController;
            for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
            nav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
        }
    });
    if (nav == nil) { [_runner check:@"switch5_root" condition:NO detail:@"no nav"]; return; }
    NSString *bvid = @"BV16EmUz3EH1";
    NSMutableArray *used = [NSMutableArray arrayWithObject:bvid];
    __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
    [self waitUntil:^BOOL{ return (detail.playerReady); } timeout:48.0];
    NSTimeInterval rss0 = [PPProcessMetrics residentMegabytes];
    NSUInteger depth0 = nav.viewControllers.count;
    PPBKLog(@"SWITCH5_STEP index=0 bvid=%@ rss=%.1f img=%.2f vcache=%.1f active=%lu depth=%lu", bvid, rss0,
            (double)[[PPImageCache sharedCache] currentMemoryUsageBytes]/(1024.0*1024.0),
            (double)[[PPVideoAccelCache sharedCache] currentDiskUsageBytes]/(1024.0*1024.0),
            (unsigned long)[[PPVideoProxyServer sharedServer] activeConnectionCount], (unsigned long)depth0);
    NSTimeInterval rss2 = rss0; NSTimeInterval peak = rss0;
    for (NSInteger i = 1; i < 5; i++) {
        NSArray *rel = [[PPVideoAPI sharedAPI] relatedVideosForBVID:detail.bvid error:NULL];
        NSString *next = nil;
        for (PPFeedVideoItem *it in rel) { if ([it.bvid length] > 0 && ![used containsObject:it.bvid]) { next = it.bvid; break; } }
        if (next == nil) { PPBKLog(@"SWITCH5_NO_NEXT index=%ld", (long)i); break; }
        [used addObject:next];
        NSTimeInterval before = [PPProcessMetrics residentMegabytes];
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail loadVideoWithBVID:next]; });
        [self waitUntil:^BOOL{ return (detail.playerReady); } timeout:48.0];
        NSTimeInterval rss = [PPProcessMetrics residentMegabytes];
        if (rss > peak) peak = rss;
        if (i == 2) rss2 = rss;
        NSUInteger depth = nav.viewControllers.count;
        PPBKLog(@"SWITCH5_STEP index=%ld bvid=%@ before=%.1f rss=%.1f img=%.2f vcache=%.1f active=%lu depth=%lu",
                (long)i, next, before, rss,
                (double)[[PPImageCache sharedCache] currentMemoryUsageBytes]/(1024.0*1024.0),
                (double)[[PPVideoAccelCache sharedCache] currentDiskUsageBytes]/(1024.0*1024.0),
                (unsigned long)[[PPVideoProxyServer sharedServer] activeConnectionCount], (unsigned long)depth);
    }
    NSTimeInterval rssLast = [PPProcessMetrics residentMegabytes];
    NSUInteger depthLast = nav.viewControllers.count;
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
    [NSThread sleepForTimeInterval:1.0];
    NSUInteger active = [PPVideoProxyServer sharedServer].activeConnectionCount;
    NSUInteger depthAfter = nav.viewControllers.count;
    PPBKLog(@"SWITCH5_FINAL first=%.1f second=%.1f last=%.1f peak=%.1f delta2to5=%.1f depth_last=%lu depth_after=%lu active=%lu",
            rss0, rss2, rssLast, peak, (rssLast - rss2), (unsigned long)depthLast, (unsigned long)depthAfter, (unsigned long)active);
    [_runner check:@"switch5_nav_stack_bounded" condition:(depth0 <= 2 && depthLast <= 2 && depthAfter == 1) detail:[NSString stringWithFormat:@"d0=%lu dl=%lu da=%lu", (unsigned long)depth0, (unsigned long)depthLast, (unsigned long)depthAfter]];
    [_runner check:@"switch5_peak_rss_le_130mb" condition:(peak <= 130.0) detail:[NSString stringWithFormat:@"peak=%.1f", peak]];
    [_runner check:@"switch5_rss_delta_2to5_le_15mb" condition:((rssLast - rss2) <= 15.0) detail:[NSString stringWithFormat:@"rss2=%.1f rss5=%.1f delta=%.1f", rss2, rssLast, rssLast - rss2]];
    [_runner check:@"switch5_proxy_active_zero_after_pop" condition:(active == 0) detail:[NSString stringWithFormat:@"active=%lu", (unsigned long)active]];
    PPBKLog(@"=== Switch5 done ===");
}

- (void)runHotStartWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== HotStart start ===");
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    __block UINavigationController *nav = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
            PPRootTabBarController *root = (PPRootTabBarController *)window.rootViewController;
            for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
            nav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
        }
    });
    if (nav == nil) { [_runner check:@"hotstart_nav" condition:NO detail:@"no nav"]; return; }
    NSString *bvid = @"BV16EmUz3EH1";
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
    BOOL firstReady = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:48.0];
    double coldMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    PPBKLog(@"HOTSTART_FIRST ready=%d ms=%.0f", firstReady?1:0, coldMs);
    [NSThread sleepForTimeInterval:3.0];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
    [NSThread sleepForTimeInterval:1.0];
    t0 = CFAbsoluteTimeGetCurrent();
    detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
    BOOL hotReady = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:20.0];
    double hotMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    PPBKLog(@"HOTSTART_SECOND ready=%d ms=%.0f", hotReady?1:0, hotMs);
    [_runner check:@"hotstart_ready" condition:(firstReady && hotReady) detail:[NSString stringWithFormat:@"cold=%.0f hot=%.0f", coldMs, hotMs]];
    [_runner check:@"hotstart_le_2s" condition:(hotMs <= 2000.0) detail:[NSString stringWithFormat:@"hot=%.0fms", hotMs]];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
    PPBKLog(@"=== HotStart done ===");
}

- (void)runFailoverWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== Failover start (inject first route failure) ===");
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    __block UINavigationController *nav = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
            PPRootTabBarController *root = (PPRootTabBarController *)window.rootViewController;
            for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
            nav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
        }
    });
    if (nav == nil) { [_runner check:@"failover_nav" condition:NO detail:@"no nav"]; return; }
    [PPVideoDetailViewController setForceFirstRouteFailure:YES];
    NSString *bvid = @"BV16EmUz3EH1";
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
    dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
    BOOL ready = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:20.0];
    double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    PPBKLog(@"FAILOVER_READY ready=%d ms=%.0f route=%@ attempts=%lu", ready?1:0, ms, detail.currentRouteName, (unsigned long)detail.currentRouteAttempts);
    [_runner check:@"failover_ready_le_8s" condition:(ready && ms <= 8000.0) detail:[NSString stringWithFormat:@"ready=%d ms=%.0f route=%@ attempts=%lu", ready?1:0, ms, detail.currentRouteName, (unsigned long)detail.currentRouteAttempts]];
    dispatch_async(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
    PPBKLog(@"=== Failover done ===");
}

@end

#endif
