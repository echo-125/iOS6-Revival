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
#import "PPNetworkClient.h"
#import "LNKMediaStream.h"
#import "PPQualityMenuView.h"
#import "PPVideoCell.h"
#import "PPVideoProxyServer.h"
#import "PPPlayerController.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <QuartzCore/QuartzCore.h>
#import <dlfcn.h>
#import <stdarg.h>
#import "PPAutotestLog.h"

@interface PPVideoDetailViewController (P0Test)
- (void)replaceWithVideoBVID:(NSString *)bvid;
- (void)loadVideoWithBVID:(NSString *)bvid;
- (void)enterFullscreen;
- (void)exitFullscreen;
- (void)selectQuality:(id)sender;
+ (void)setForceFirstRouteFailure:(BOOL)value;
@end

static NSString * const PPShotDirectory = @"/var/mobile/piliplus_shots";

static void PPBKLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    PPATLogAppend(line);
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

// v1.2.0: rotate the portrait framebuffer 90 deg clockwise so a fullscreen
// landscape overlay is saved upright for the contact sheet.
static BOOL PPBKSaveRotatedLandscape(NSString *name) {
    if (![NSThread isMainThread]) {
        __block BOOL captured = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ captured = PPBKSaveRotatedLandscape(name); });
        return captured;
    }
    UIImage *portrait = nil;
    void *symbol = dlsym(RTLD_DEFAULT, "UIGetScreenImage");
    if (symbol != NULL) {
        union { void *ptr; PPBKScreenImageFn fn; } convert;
        convert.ptr = symbol;
        CGImageRef cg = convert.fn();
        if (cg != NULL) {
            portrait = [UIImage imageWithCGImage:cg scale:[UIScreen mainScreen].scale orientation:UIImageOrientationUp];
            CGImageRelease(cg);
        }
    }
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
    NSString *path = [PPShotDirectory stringByAppendingPathComponent:[name stringByAppendingString:@".png"]];
    BOOL ok = [png writeToFile:path atomically:YES];
    PPBKLog(@"SCREEN_FILE name=%@ ok=%d rotated=1 pixels=%lu x %lu", name, ok ? 1 : 0,
            (unsigned long)CGImageGetWidth(landscape.CGImage), (unsigned long)CGImageGetHeight(landscape.CGImage));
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
    // v1.2.0: the detail page is edge-to-edge, so after exiting fullscreen the
    // status bar must be restored while the nav bar STAYS hidden and the player
    // still sits flush at y=0 (no 20 pt upward shift, no bar flash).
    CGFloat exitNavY = detail.navigationController.navigationBar.frame.origin.y;
    CGFloat exitPlayerY = ((UIView *)[detail valueForKey:@"_playerContainer"]).frame.origin.y;
    BOOL exitNavOK = (detail.navigationController.navigationBarHidden &&
                      ![[UIApplication sharedApplication] isStatusBarHidden] &&
                      exitPlayerY == 0.0);
    [_runner check:@"fullscreen_exit_navbar_below_statusbar" condition:exitNavOK detail:[NSString stringWithFormat:@"navHidden=%d navY=%.1f playerY=%.1f statusHidden=%d", detail.navigationController.navigationBarHidden ? 1 : 0, exitNavY, exitPlayerY, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0]];
    PPBKLog(@"BUGFIX_FULLSCREEN_EXIT_NAVY navHidden=%d navY=%.1f playerY=%.1f statusHidden=%d", detail.navigationController.navigationBarHidden ? 1 : 0, exitNavY, exitPlayerY, [[UIApplication sharedApplication] isStatusBarHidden] ? 1 : 0);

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
    // v1.2.0: after popping back to the home root the status bar is restored and
    // the home root keeps its hidden nav bar (edge-to-edge channel bar at y=0).
    CGFloat rootNavY = homeNav.navigationBar.frame.origin.y;
    BOOL rootNavOK = (homeNav.navigationBarHidden && ![[UIApplication sharedApplication] isStatusBarHidden]);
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
    // v1.2.0: 01 MUST be a real single-column screen. Force the preference, let
    // viewWillAppear apply it, then wait until the first row's cover is loaded
    // (no blank placeholder in the evidence shot).
    prefs.doubleColumn = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{
        // v1.2.0: re-assert tab 0 + dismiss any keyboard left by a previous mode so
        // 01/02 are guaranteed to capture the home feed, not the search tab.
        root.selectedIndex = 0;
        [[UIApplication sharedApplication].keyWindow endEditing:YES];
        [home viewWillAppear:NO];
    });
    [NSThread sleepForTimeInterval:0.8];
    BOOL singleCovers = [self waitUntil:^BOOL{
        UITableView *tv = [home valueForKey:@"_tableView"];
        if (tv == nil) return NO;
        NSArray *cells = [tv visibleCells];
        if ([cells count] == 0) return NO;
        NSInteger loaded = 0;
        for (UITableViewCell *c in cells) {
            UIImageView *cover = [c valueForKey:@"_cover"];
            if (cover != nil && cover.image != nil) loaded += 1;
        }
        return (loaded >= 2);
    } timeout:12.0];
    PPBKLog(@"SCREENS_SINGLE double=%d coversLoaded=%d rows=%ld selIdx=%ld selTop=%@",
            prefs.doubleColumn ? 1 : 0, singleCovers ? 1 : 0, (long)home.visibleRowCount,
            (long)root.selectedIndex,
            NSStringFromClass([[(UINavigationController *)root.selectedViewController topViewController] class]));
    PPBKSaveScreen(@"01_home_single");

    prefs.doubleColumn = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });
    [NSThread sleepForTimeInterval:1.6];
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
        // v1.2.0: the device framebuffer is portrait while the overlay is rotated
        // 90 deg; save a rotated (upright landscape) copy so the contact sheet's
        // 06 reads correctly, then also grab the landscape quality menu.
        PPBKSaveRotatedLandscape(@"06_fullscreen_landscape");
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
        [NSThread sleepForTimeInterval:0.7];
        PPBKSaveRotatedLandscape(@"06b_fullscreen_quality_menu");
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [detail valueForKey:@"_fullscreenOverlay"];
            if (overlay != nil) {
                for (UIView *v in [overlay.subviews copy]) if ([v isKindOfClass:[PPQualityMenuView class]]) [v removeFromSuperview];
            }
        });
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


- (PPQualityMenuView *)ppFindQualityMenuInWindow:(UIWindow *)window {
    for (UIView *v in window.subviews) if ([v isKindOfClass:[PPQualityMenuView class]]) return (PPQualityMenuView *)v;
    return nil;
}
- (NSArray *)ppButtonTitlesInView:(UIView *)view {
    NSMutableArray *titles = [NSMutableArray array];
    for (UIView *v in view.subviews) {
        if ([v isKindOfClass:[UIButton class]]) { NSString *t = [(UIButton *)v titleForState:UIControlStateNormal]; if ([t length]) [titles addObject:t]; }
        [titles addObjectsFromArray:[self ppButtonTitlesInView:v]];
    }
    return titles;
}

- (void)runP1WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== P1 checks start ===");
    @try {
        PPPreferences *p = [PPPreferences sharedPreferences];
        NSInteger oq = p.defaultQuality; BOOL opn = p.autoPlayNext; BOOL oar = p.autoResume;
        NSInteger orp = p.routePreference; float osp = p.defaultSpeed; NSInteger ods = p.doubleTapSeekSeconds;
        p.defaultQuality = 16; p.autoPlayNext = NO; p.autoResume = NO; p.routePreference = 2; p.defaultSpeed = 1.5f; p.doubleTapSeekSeconds = 20;
        BOOL persist = (p.defaultQuality == 16 && !p.autoPlayNext && !p.autoResume && p.routePreference == 2 && fabsf(p.defaultSpeed - 1.5f) < 0.01f && p.doubleTapSeekSeconds == 20);
        [_runner check:@"p1_settings_persist" condition:persist detail:[NSString stringWithFormat:@"q=%ld ap=%d ar=%d route=%ld speed=%.2f seek=%ld", (long)p.defaultQuality, p.autoPlayNext?1:0, p.autoResume?1:0, (long)p.routePreference, p.defaultSpeed, (long)p.doubleTapSeekSeconds]];
        [[PPVideoAccelCache sharedCache] setMaxDiskBytes:64ULL * 1024ULL * 1024ULL];
        unsigned long long vused = [[PPVideoAccelCache sharedCache] currentDiskUsageBytes];
        [_runner check:@"p1_video_cache_limit_evict" condition:(vused <= 64ULL * 1024ULL * 1024ULL) detail:[NSString stringWithFormat:@"%.1fMB", (double)vused/(1024.0*1024.0)]];
        [[PPImageCache sharedCache] setMaxDiskBytes:32ULL * 1024ULL * 1024ULL];
        unsigned long long iused = [[PPImageCache sharedCache] currentDiskUsageBytes];
        [_runner check:@"p1_image_cache_limit_evict" condition:(iused <= 32ULL * 1024ULL * 1024ULL) detail:[NSString stringWithFormat:@"%.1fMB", (double)iused/(1024.0*1024.0)]];
        NSDictionary *dict = @{@"bvid":@"BV1test", @"title":@"标题", @"owner":@{@"name":@"UP主"}, @"stat":@{@"view":@12345}};
        PPFeedVideoItem *item = [[PPFeedVideoItem alloc] initWithDictionary:dict searchShape:NO];
        PPVideoRowCell *cell = [[PPVideoRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
        [cell configureWithItem:item];
        UILabel *meta = [cell valueForKey:@"_metaLabel"];
        UILabel *ownerLbl = [cell valueForKey:@"_ownerLabel"];
        BOOL metaOK = ([meta.text rangeOfString:@"BV1test"].location == NSNotFound
                       && [meta.text rangeOfString:@"UP主"].location == NSNotFound
                       && [meta.text rangeOfString:@"播放"].location != NSNotFound
                       && [ownerLbl.text rangeOfString:@"UP主"].location != NSNotFound);
        [_runner check:@"p1_card_meta_no_bvid" condition:metaOK detail:[NSString stringWithFormat:@"owner=%@ meta=%@", ownerLbl.text, meta.text]];
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        __block UINavigationController *nav = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) {
                PPRootTabBarController *rt = (PPRootTabBarController *)window.rootViewController;
                for (UIViewController *c in rt.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
                rt.selectedIndex = 0; nav = (UINavigationController *)[rt.viewControllers objectAtIndex:0];
            }
        });
        if (nav == nil) { [_runner check:@"p1_nav" condition:NO detail:@"no nav"]; return; }
        // v1.2.0: tab roots hide the pink bar; secondary pages keep it.
        __block PPRootTabBarController *rtCheck = (PPRootTabBarController *)window.rootViewController;
        __block BOOL tabsHidden = YES;
        __block NSString *tabStates = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSMutableArray *parts = [NSMutableArray array];
            for (UIViewController *c in rtCheck.viewControllers) {
                if ([c isKindOfClass:[UINavigationController class]]) {
                    UINavigationController *n = (UINavigationController *)c;
                    if (!n.navigationBarHidden) tabsHidden = NO;
                    [parts addObject:[NSString stringWithFormat:@"%@:%d", NSStringFromClass([n.topViewController class]), n.navigationBarHidden ? 1 : 0]];
                }
            }
            tabStates = [parts componentsJoinedByString:@" "];
        });
        [_runner check:@"p1_tabs_navbar_hidden" condition:tabsHidden detail:tabStates];
        __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV16EmUz3EH1"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [nav pushViewController:detail animated:NO]; });
        [NSThread sleepForTimeInterval:0.5];
        __block BOOL detailHidden = YES;
        __block BOOL detailAtTop = NO;
        __block CGFloat playerY = -1.0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            detailHidden = nav.navigationBarHidden;
            playerY = ((UIView *)[detail valueForKey:@"_playerContainer"]).frame.origin.y;
            detailAtTop = (playerY == 0.0);
        });
        [_runner check:@"p1_detail_navbar_hidden_player_top" condition:(detailHidden && detailAtTop) detail:[NSString stringWithFormat:@"hidden=%d playerY=%.1f", detailHidden ? 1 : 0, playerY]];
        BOOL ready = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:48.0];
        [_runner check:@"p1_detail_ready" condition:ready detail:detail.displayedQualityLabel];
        if (ready) {
            UIScrollView *info = [detail valueForKey:@"_infoScrollView"];
            UILabel *dateLabel = nil;
            for (UIView *v in info.subviews) if ([v isKindOfClass:[UILabel class]] && [((UILabel *)v).text rangeOfString:@"发布"].location != NSNotFound && [((UILabel *)v).text rangeOfString:@"时长"].location != NSNotFound) { dateLabel = (UILabel *)v; break; }
            [_runner check:@"p1_upload_date_line" condition:(dateLabel != nil) detail:dateLabel.text ?: @"nil"];
            UILabel *header = [detail valueForKey:@"_commentsHeaderLabel"];
            UIButton *sortBtn = [detail valueForKey:@"_commentSortButton"];
            BOOL headerOK = (header != nil && sortBtn != nil && [header.text rangeOfString:@"全部评论"].location != NSNotFound);
            [_runner check:@"p1_compact_comment_header" condition:headerOK detail:[NSString stringWithFormat:@"h=%@ btn=%@", header.text, [sortBtn titleForState:UIControlStateNormal]]];
            if (sortBtn != nil) {
                [sortBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
                [sortBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
                NSTimer *deb = [detail valueForKey:@"_commentSortDebounce"];
                [_runner check:@"p1_comment_sort_debounce" condition:(deb != nil) detail:(deb ? @"timer-active" : @"no-timer")];
            }
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
            PPQualityMenuView *menu = [self ppFindQualityMenuInWindow:window];
            NSArray *titles = menu ? [self ppButtonTitlesInView:menu] : @[];
            BOOL only = ([titles containsObject:@"720P"] && [titles containsObject:@"360P"] && ![titles containsObject:@"1080P"] && ![titles containsObject:@"480P"]);
            [_runner check:@"p1_quality_menu_portrait" condition:(menu != nil && only) detail:[titles componentsJoinedByString:@","]];
            if (menu != nil) [menu performSelector:@selector(dismiss)];
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail enterFullscreen]; });
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
            UIView *overlay = [detail valueForKey:@"_fullscreenOverlay"];
            PPQualityMenuView *menu2 = nil;
            if (overlay != nil) {
                for (UIView *v in overlay.subviews) if ([v isKindOfClass:[PPQualityMenuView class]]) { menu2 = (PPQualityMenuView *)v; break; }
            }
            NSArray *titles2 = menu2 ? [self ppButtonTitlesInView:menu2] : @[];
            // v1.2.0: the menu lives inside the rotated overlay, so it inherits the
            // same 90-degree transform as the player and renders upright for the user.
            BOOL inOverlay = (menu2 != nil && menu2.superview == overlay);
            // A subview inherits the superview's coordinate transform; its OWN transform
            // must stay identity (otherwise it would be double-rotated). The overlay
            // itself carries the 90-degree rotation that makes the menu read upright.
            BOOL overlayRotated = (overlay != nil && !CGAffineTransformIsIdentity(overlay.transform));
            BOOL menuNotDoubleRotated = (inOverlay && CGAffineTransformIsIdentity(menu2.transform));
            BOOL upright = (overlayRotated && menuNotDoubleRotated && [titles2 containsObject:@"720P"] && [titles2 containsObject:@"360P"]);
            [_runner check:@"p1_quality_menu_fullscreen_upright" condition:upright detail:[NSString stringWithFormat:@"inOverlay=%d overlayRotated=%d menuIdentity=%d titles=%@", inOverlay ? 1 : 0, overlayRotated ? 1 : 0, menuNotDoubleRotated ? 1 : 0, [titles2 componentsJoinedByString:@","]]];
            if (menu2 != nil) [menu2 performSelector:@selector(dismiss)];
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail exitFullscreen]; });

            // v1.2.0 (P1-8): tapping the already-active quality must not restart playback.
            NSInteger attemptsBefore = (NSInteger)detail.currentRouteAttempts;
            NSInteger actualQ = [detail valueForKey:@"_currentRoute"] ? [[detail valueForKey:@"_currentRoute"] quality] : 0;
            dispatch_sync(dispatch_get_main_queue(), ^{ [detail selectQuality:nil]; });
            PPQualityMenuView *menu3 = [self ppFindQualityMenuInWindow:window];
            NSInteger attemptsAfterSelect = attemptsBefore;
            if (menu3 != nil) {
                for (UIView *v in menu3.subviews) {
                    if ([v isKindOfClass:[UIView class]]) {
                        for (UIView *b in v.subviews) {
                            if ([b isKindOfClass:[UIButton class]] && ((UIButton *)b).tag == actualQ) {
                                [(UIButton *)b sendActionsForControlEvents:UIControlEventTouchUpInside];
                                break;
                            }
                        }
                    }
                }
            }
            [NSThread sleepForTimeInterval:0.8];
            attemptsAfterSelect = (NSInteger)detail.currentRouteAttempts;
            [_runner check:@"p1_select_current_quality_no_reload" condition:(attemptsAfterSelect == attemptsBefore) detail:[NSString stringWithFormat:@"q=%ld attempts %ld->%ld", (long)actualQ, (long)attemptsBefore, (long)attemptsAfterSelect]];

            // v1.2.0: 44 pt minimum hit areas on the compact player/comment controls.
            UIButton *qBtn = [detail valueForKey:@"_qualityButton"];
            UIButton *sBtn = [detail valueForKey:@"_speedButton"];
            UIButton *bBtn = [detail valueForKey:@"_backButton"];
            UIButton *cSort = [detail valueForKey:@"_commentSortButton"];
            BOOL hits44 = (qBtn.bounds.size.height >= 44.0 && sBtn.bounds.size.height >= 44.0 && bBtn.bounds.size.height >= 44.0 && cSort.bounds.size.height >= 44.0);
            [_runner check:@"p1_touch_targets_44" condition:hits44 detail:[NSString stringWithFormat:@"q=%.0f s=%.0f back=%.0f sort=%.0f", qBtn.bounds.size.height, sBtn.bounds.size.height, bBtn.bounds.size.height, cSort.bounds.size.height]];
        }
        // CDN speed test: one node + cancel
        PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:@"BV16EmUz3EH1" error:NULL];
        PPVideoPlayRouteResult *pick = nil;
        if (view != nil) {
            long long cid = view.cid; if ([view.pages count] > 0) cid = [(PPVideoPageInfo *)[view.pages objectAtIndex:0] cid];
            NSArray *routes = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:@"BV16EmUz3EH1" cid:cid qn:64 error:NULL];
            for (PPVideoPlayRouteResult *r in routes) if ([[PPVideoAPI class] isPlayableRoute:r]) { pick = r; break; }
        }
        if (pick != nil && [pick.candidateURLs count] > 0) {
            NSString *u = [PPPreferences applyCDNPreferenceToURLString:[pick.candidateURLs objectAtIndex:0] mode:PPCDNModeAli];
            __block BOOL done = NO; __block double ttfb = -1, mbps = 0; __block long long bytes = 0; __block NSInteger st = -1;
            [[PPNetworkClient sharedClient] speedTestURL:u maxBytes:1024*1024 connectTimeout:3.0 timeout:7.0 completion:^(NSInteger status, double t, double m, long long b, NSError *e) {
                st = status; ttfb = t; mbps = m; bytes = b; done = YES; (void)e;
            }];
            [self waitUntil:^BOOL{ return done; } timeout:12.0];
            BOOL cdnOK = (done && bytes > 0 && ttfb >= 0);
            NSString *cdnURLUsed = @"ali";
            if (!cdnOK) {
                // v1.2.0: CDN mirrors are third-party and can be flaky; walk every raw
                // candidate (up to 3) so the check measures our path, not CDN weather.
                NSUInteger candCount = MIN([pick.candidateURLs count], (NSUInteger)3);
                for (NSUInteger ci = 0; ci < candCount && !cdnOK; ci++) {
                    NSString *raw = [pick.candidateURLs objectAtIndex:ci];
                    __block BOOL done2 = NO; __block double ttfb2 = -1, mbps2 = 0; __block long long bytes2 = 0; __block NSInteger st2 = -1;
                    [[PPNetworkClient sharedClient] speedTestURL:raw maxBytes:1024*1024 connectTimeout:3.0 timeout:7.0 completion:^(NSInteger status, double t, double m, long long b, NSError *e) {
                        st2 = status; ttfb2 = t; mbps2 = m; bytes2 = b; done2 = YES; (void)e;
                    }];
                    [self waitUntil:^BOOL{ return done2; } timeout:12.0];
                    if (done2 && bytes2 > 0 && ttfb2 >= 0) {
                        st = st2; ttfb = ttfb2; mbps = mbps2; bytes = bytes2; cdnOK = YES;
                        cdnURLUsed = [NSString stringWithFormat:@"raw#%lu", (unsigned long)ci];
                    }
                }
            }
            [_runner check:@"p1_cdn_speedtest_one_node" condition:cdnOK detail:[NSString stringWithFormat:@"url=%@ status=%ld ttfb=%.0fms %.2fMB/s bytes=%lld", cdnURLUsed, (long)st, ttfb, mbps, bytes]];
            PPBKLog(@"P1_CDN_SPEED url=%@ status=%ld ttfb=%.0fms mbps=%.2f bytes=%lld", cdnURLUsed, (long)st, ttfb, mbps, bytes);
            __block BOOL cancelDone = NO;
            LNKMediaStream *cancelStream = [[PPNetworkClient sharedClient] speedTestURL:u maxBytes:1024*1024 connectTimeout:3.0 timeout:7.0 completion:^(NSInteger status, double t, double m, long long b, NSError *e) { (void)status;(void)t;(void)m;(void)b;(void)e; cancelDone = YES; }];
            [NSThread sleepForTimeInterval:0.3];
            [cancelStream cancel];
            PPBKLog(@"P1_CDN_CANCEL requested=1");
        } else {
            [_runner check:@"p1_cdn_speedtest_one_node" condition:NO detail:@"no sample url"];
        }
        // Leave the device on clean defaults for the release screenshots.
        p.defaultQuality = 64; p.autoPlayNext = YES; p.autoResume = YES; p.routePreference = 0;
        p.defaultSpeed = 1.0f; p.doubleTapSeekSeconds = 10; p.imageCacheLimitMB = 64; p.videoCacheLimitMB = 128;
        p.cdnMode = PPCDNModeAuto;
        (void)oq; (void)opn; (void)oar; (void)orp; (void)osp; (void)ods;
        // v1.2.0: pushing a secondary page shows the pink bar, popping hides it again.
        __block BOOL secondaryBarShown = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            [nav pushViewController:[[PPSettingsViewController alloc] init] animated:NO];
        });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{
            secondaryBarShown = !nav.navigationBarHidden;
            [nav popViewControllerAnimated:NO];
        });
        [NSThread sleepForTimeInterval:0.4];
        __block BOOL rootBarHiddenAgain = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            rootBarHiddenAgain = nav.navigationBarHidden;
        });
        [_runner check:@"p1_secondary_navbar_shown_and_restored" condition:(secondaryBarShown && rootBarHiddenAgain) detail:[NSString stringWithFormat:@"shown=%d hiddenAgain=%d", secondaryBarShown ? 1 : 0, rootBarHiddenAgain ? 1 : 0]];
        dispatch_sync(dispatch_get_main_queue(), ^{ [nav popToRootViewControllerAnimated:NO]; });
        PPBKLog(@"=== P1 checks done ===");
    } @catch (NSException *exception) {
        [_runner check:@"p1_uncaught_exception" condition:NO detail:[exception name]];
        PPBKLog(@"P1_EXCEPTION %@", [exception name]);
    }
}

@end

#endif
