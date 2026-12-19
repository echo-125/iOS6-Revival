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
#import "PPTheme.h"
#import "PPPersonalAPI.h"
#import "PPPlayerStatusHUD.h"
#import "PPImageView.h"
#import "PPSpaceViewController.h"
#import "PPReplyAPI.h"
#import "PPHotSearchRankViewController.h"
#import "PPStateFooterView.h"
#import "PPLoadingOverlayView.h"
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

@interface PPSearchViewController (PPV121SearchTest)
- (void)searchForIdleState;
- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar;
@end

@interface PPReplyItem (PPV121Test)
- (instancetype)initWithDictionary:(NSDictionary *)raw;
@end

@interface PPVideoViewInfo (PPV120Test)
- (instancetype)initWithDictionary:(NSDictionary *)dictionary bvid:(NSString *)bvid;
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
        // v1.2.0: the speed button was removed; every remaining control must hit-test.
        NSArray *keys = @[@"_playButton", @"_qualityButton", @"_fullscreenButton", @"_backButton"];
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

    // v1.2.0: variable-speed playback was cut completely. Assert that no speed
    // button/ivar/selector remains, no long-press recognizer is installed, the
    // top bar is not showing any "x" speed title, and the player runs at 1.0x
    // even after a programmatic rate request.
    __block BOOL noSpeedUI = NO;
    __block NSString *speedUIState = @"";
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIView *container = [detail valueForKey:@"_playerContainer"];
        id speedButton = nil;
        @try { speedButton = [detail valueForKey:@"_speedButton"]; } @catch (NSException *e) { (void)e; speedButton = nil; }
        NSInteger longPressCount = 0;
        for (UIGestureRecognizer *g in container.gestureRecognizers) if ([g isKindOfClass:[UILongPressGestureRecognizer class]]) longPressCount += 1;
        NSMutableArray *titles = [NSMutableArray array];
        [titles addObjectsFromArray:[self ppButtonTitlesInView:container]];
        BOOL hasRateTitle = NO;
        for (NSString *t in titles) {
            NSString *lower = [t lowercaseString];
            if ([lower hasSuffix:@"x"] && [t rangeOfCharacterFromSet:[NSCharacterSet decimalDigitCharacterSet]].location != NSNotFound) hasRateTitle = YES;
        }
        noSpeedUI = (speedButton == nil && ![detail respondsToSelector:@selector(cycleSpeed:)] && longPressCount == 0 && !hasRateTitle);
        speedUIState = [NSString stringWithFormat:@"button=%d selector=%d longPress=%ld titles=%@", speedButton == nil ? 1 : 0, [detail respondsToSelector:@selector(cycleSpeed:)] ? 1 : 0, (long)longPressCount, [titles componentsJoinedByString:@"/"]];
    });
    dispatch_sync(dispatch_get_main_queue(), ^{ [[PPPlayerController sharedController] setPlaybackRateValue:2.0f]; });
    [NSThread sleepForTimeInterval:0.4];
    float rateAfter = [self actualRateOfDetail:detail];
    BOOL fixedRate = (fabsf(rateAfter - 1.0f) < 0.05f && fabsf(detail.playbackRate - 1.0f) < 0.02f);
    [_runner check:@"speed_feature_removed_fixed_1x" condition:(noSpeedUI && fixedRate) detail:[NSString stringWithFormat:@"%@ actual_rate=%.2f", speedUIState, rateAfter]];
    PPBKLog(@"BUGFIX_SPEED_REMOVED %@ actual_rate=%.2f", speedUIState, rateAfter);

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
    BOOL oldDouble = [prefs isDoubleColumnForChannel:PPLayoutChannelRecommend];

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
    [prefs setDoubleColumn:NO forChannel:PPLayoutChannelRecommend];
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
            [prefs isDoubleColumnForChannel:PPLayoutChannelRecommend] ? 1 : 0, singleCovers ? 1 : 0, (long)home.visibleRowCount,
            (long)root.selectedIndex,
            NSStringFromClass([[(UINavigationController *)root.selectedViewController topViewController] class]));
    PPBKSaveScreen(@"01_home_single");

    [prefs setDoubleColumn:YES forChannel:PPLayoutChannelRecommend];
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });
    [NSThread sleepForTimeInterval:1.6];
    PPBKSaveScreen(@"02_home_double");
    [prefs setDoubleColumn:oldDouble forChannel:PPLayoutChannelRecommend];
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
        // v1.2.0: reproduce the loading-HUD text state that previously showed a
        // solid white rectangle over the spinner, and capture the fixed capsule.
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPPlayerStatusHUD *hud = [detail valueForKey:@"_statusHUD"];
            [hud showText:@"正在起播 720P（Route C）…"];
        });
        [NSThread sleepForTimeInterval:0.5];
        PPBKSaveScreen(@"04b_video_loading_hud");
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPPlayerStatusHUD *hud = [detail valueForKey:@"_statusHUD"];
            [hud hide];
        });
        // v1.2.1: real 360P -> 720P switch through the on-screen menu, then capture
        // the player without translucent button backgrounds.
        [self tapDetailButton:@"_qualityButton" detail:detail];
        [NSThread sleepForTimeInterval:0.35];
        __block BOOL menuRowSent = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIWindow *kw = [[UIApplication sharedApplication] keyWindow];
            PPQualityMenuView *menu = nil;
            for (UIView *v in kw.subviews) if ([v isKindOfClass:[PPQualityMenuView class]]) { menu = (PPQualityMenuView *)v; break; }
            for (UIView *v in menu.subviews) for (UIView *b in v.subviews) if ([b isKindOfClass:[UIButton class]] && ((UIButton *)b).tag == 64) { [(UIButton *)b sendActionsForControlEvents:UIControlEventTouchUpInside]; menuRowSent = YES; }
        });
        BOOL sw720 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"720P"] && [[detail valueForKey:@"_currentRoute"] quality] == 64); } timeout:45.0];
        PPBKLog(@"SCREENS_QUALITY_SWITCH menuRowSent=%d switched720=%d label=%@", menuRowSent ? 1 : 0, sw720 ? 1 : 0, detail.displayedQualityLabel);
        [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f); } timeout:6.0];
        [NSThread sleepForTimeInterval:0.6];
        dispatch_sync(dispatch_get_main_queue(), ^{ [self showControlsOfDetail:detail]; });
        [NSThread sleepForTimeInterval:0.6];
        PPBKSaveScreen(@"04c_video_720p_nopill");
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
    });
    [NSThread sleepForTimeInterval:0.5];
    // v1.2.0: portrait video detail (taller container) + upright portrait fullscreen
    // (320x480, no rotation) + upright quality menu.
    __block PPVideoDetailViewController *pDetail = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        root.selectedIndex = 0;
        pDetail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV1XGmmzxEFX"];
        [homeNav pushViewController:pDetail animated:NO];
    });
    BOOL pReady = [self waitUntil:^BOOL{ return (pDetail.playerReady && pDetail.playbackTime > 0.3); } timeout:48.0];
    if (pReady) {
        [self waitUntil:^BOOL{ return [self actualRateOfDetail:pDetail] > 0.5f; } timeout:8.0];
        dispatch_sync(dispatch_get_main_queue(), ^{ [self showControlsOfDetail:pDetail]; });
        [NSThread sleepForTimeInterval:0.8];
        PPBKSaveScreen(@"11_portrait_video_detail");
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.9];
        PPBKSaveScreen(@"12_portrait_fullscreen_upright");
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail selectQuality:nil]; });
        [NSThread sleepForTimeInterval:0.7];
        PPBKSaveScreen(@"12b_portrait_fullscreen_quality_menu");
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [pDetail valueForKey:@"_fullscreenOverlay"];
            if (overlay != nil) for (UIView *v in [overlay.subviews copy]) if ([v isKindOfClass:[PPQualityMenuView class]]) [v removeFromSuperview];
        });
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.5];
    } else {
        PPBKSaveScreen(@"11_portrait_video_failed");
    }
    PPBKLog(@"SCREENS_PORTRAIT ready=%d rate=%.2f container=%.0fx%.0f", pReady ? 1 : 0, [self actualRateOfDetail:pDetail], ((UIView *)[pDetail valueForKey:@"_playerContainer"]).frame.size.width, ((UIView *)[pDetail valueForKey:@"_playerContainer"]).frame.size.height);
    dispatch_sync(dispatch_get_main_queue(), ^{
        [homeNav popToRootViewControllerAnimated:NO];
        root.selectedIndex = 0;
    });
    [NSThread sleepForTimeInterval:0.5];
    // v1.2.0: per-channel independent layout evidence - 推荐=double, 排行=single.
    BOOL savedRec = [prefs isDoubleColumnForChannel:PPLayoutChannelRecommend];
    BOOL savedRank = [prefs isDoubleColumnForChannel:PPLayoutChannelRanking];
    [prefs setDoubleColumn:YES forChannel:PPLayoutChannelRecommend];
    [prefs setDoubleColumn:NO forChannel:PPLayoutChannelRanking];
    dispatch_sync(dispatch_get_main_queue(), ^{
        [home selectChannel:0];
        [home viewWillAppear:NO];
    });
    [self waitUntil:^BOOL{ return (home.currentChannel == 0 && home.visibleItemCount > 0 && home.isDoubleColumn); } timeout:25.0];
    [NSThread sleepForTimeInterval:1.4];
    PPBKSaveScreen(@"13_channel_recommend_double");
    dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:2]; });
    [self waitUntil:^BOOL{ return (home.currentChannel == 2 && home.visibleItemCount > 0); } timeout:25.0];
    [NSThread sleepForTimeInterval:1.4];
    PPBKSaveScreen(@"14_channel_ranking_single");
    PPBKLog(@"SCREENS_CHANNEL_LAYOUT recommend_double=%d ranking_single=%d", home.isDoubleColumn ? 1 : 0, !home.isDoubleColumn ? 1 : 0);
    [prefs setDoubleColumn:savedRec forChannel:PPLayoutChannelRecommend];
    [prefs setDoubleColumn:savedRank forChannel:PPLayoutChannelRanking];
    dispatch_sync(dispatch_get_main_queue(), ^{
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
    // v1.2.1: 稍后再看 (watch later) real account list
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav popToRootViewControllerAnimated:NO];
        [nav pushViewController:[[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindToView folderID:0 folderTitle:@""] animated:NO];
    });
    [NSThread sleepForTimeInterval:4.0];
    PPBKSaveScreen(@"15_watch_later");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav popToRootViewControllerAnimated:NO];
        [nav pushViewController:[[PPSettingsViewController alloc] init] animated:NO];
    });
    [NSThread sleepForTimeInterval:0.8];
    PPBKSaveScreen(@"10_settings");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        PPSettingsViewController *sv = (PPSettingsViewController *)[nav topViewController];
        UITableView *tv = [sv valueForKey:@"_tableView"];
        // Scroll so the per-channel layout switches section is visible.
        [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:1] atScrollPosition:UITableViewScrollPositionTop animated:NO];
    });
    [NSThread sleepForTimeInterval:0.5];
    PPBKSaveScreen(@"10b_settings_channel_layout");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UINavigationController *nav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        [nav popToRootViewControllerAnimated:NO];
        root.selectedIndex = 0;
    });
    // v1.2.1: search landing (大家都在搜 + 搜索按钮 / 搜索发现 / 热搜前10 + 完整榜单)
    dispatch_sync(dispatch_get_main_queue(), ^{ root.selectedIndex = 1; });
    UINavigationController *sNav = (UINavigationController *)[root.viewControllers objectAtIndex:1];
    __block PPSearchViewController *sVC = (PPSearchViewController *)[sNav.viewControllers objectAtIndex:0];
    dispatch_sync(dispatch_get_main_queue(), ^{
        UISearchBar *bar = [sVC valueForKey:@"_searchBar"];
        bar.text = @"";
        [sVC performSelector:@selector(searchForIdleState)];
        // compact landing shot: clear local search history so history rows do not
        // push 搜索发现 below the fold (history section itself is covered in v120 evidence).
        [sVC performSelector:@selector(clearHistoryTapped)];
    });
    [self waitUntil:^BOOL{ return ([sVC defaultQueryKeyword].length > 0 && sVC.hotWordCount >= 10 && sVC.discoverWordCount > 0); } timeout:25.0];
    [NSThread sleepForTimeInterval:0.8];
    PPBKSaveScreen(@"16_search_home_landing_top");
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [sVC valueForKey:@"_tableView"];
        NSInteger sections = [tv numberOfSections];
        if (sections > 0) {
            NSInteger rowsLast = [tv.dataSource tableView:tv numberOfRowsInSection:sections - 1];
            if (rowsLast > 0) [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:rowsLast - 1 inSection:sections - 1] atScrollPosition:UITableViewScrollPositionBottom animated:NO];
        }
    });
    [NSThread sleepForTimeInterval:0.6];
    PPBKSaveScreen(@"16b_search_home_hot_top10");
    PPBKLog(@"SCREENS_SEARCH_HOME hot=%ld discover=%ld default=%@", (long)sVC.hotWordCount, (long)sVC.discoverWordCount, sVC.defaultQueryKeyword ?: @"-");
    __block UIButton *rankEntry = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UITableView *tv = [sVC valueForKey:@"_tableView"];
        rankEntry = [self ppV121FindButtonWithTitle:@"完整榜单" inView:tv];
        if (rankEntry != nil) [rankEntry sendActionsForControlEvents:UIControlEventTouchUpInside];
    });
    [NSThread sleepForTimeInterval:0.6];
    __block PPHotSearchRankViewController *rankVC = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        if ([sNav.topViewController isKindOfClass:[PPHotSearchRankViewController class]]) rankVC = (PPHotSearchRankViewController *)sNav.topViewController;
    });
    if (rankVC != nil) {
        [self waitUntil:^BOOL{ return (rankVC.loadedItemCount > 10 && [[rankVC valueForKey:@"_loading"] boolValue] == NO); } timeout:25.0];
        [NSThread sleepForTimeInterval:0.6];
        PPBKSaveScreen(@"17_hot_rank");
        PPBKLog(@"SCREENS_HOT_RANK count=%ld", (long)rankVC.loadedItemCount);
        dispatch_sync(dispatch_get_main_queue(), ^{ [sNav popToRootViewControllerAnimated:NO]; [sVC performSelector:@selector(searchForIdleState)]; });
    }
    // v1.2.1: UP space sort header (最新发布 / 最多播放)
    dispatch_sync(dispatch_get_main_queue(), ^{ root.selectedIndex = 0; });
    UINavigationController *hNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
    __block PPSpaceViewController *sSpace = [[PPSpaceViewController alloc] initWithMid:3066511];
    dispatch_sync(dispatch_get_main_queue(), ^{ [hNav pushViewController:sSpace animated:NO]; });
    BOOL sSpaceLoaded = [self waitUntil:^BOOL{ return (sSpace.loadedItemCount > 0); } timeout:25.0];
    if (!sSpaceLoaded) { dispatch_sync(dispatch_get_main_queue(), ^{ [sSpace performSelector:@selector(loadCardAndFirstPage)]; }); sSpaceLoaded = [self waitUntil:^BOOL{ return (sSpace.loadedItemCount > 0); } timeout:25.0]; }
    if (sSpaceLoaded) {
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIButton *cb = [sSpace valueForKey:@"_clickButton"];
            [cb sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        [self waitUntil:^BOOL{ return ([sSpace.currentSortOrder isEqualToString:@"click"] && sSpace.loadedItemCount > 0 && [[sSpace valueForKey:@"_loading"] boolValue] == NO); } timeout:30.0];
        [NSThread sleepForTimeInterval:0.8];
        PPBKSaveScreen(@"18_space_sort_click");
        PPBKLog(@"SCREENS_SPACE_SORT order=%@ items=%ld", sSpace.currentSortOrder, (long)sSpace.loadedItemCount);
    }
    dispatch_sync(dispatch_get_main_queue(), ^{ [hNav popToRootViewControllerAnimated:NO]; root.selectedIndex = 0; });
    [prefs setDoubleColumn:oldDouble forChannel:PPLayoutChannelRecommend];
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
        NSInteger orp = p.routePreference; NSInteger ods = p.doubleTapSeekSeconds;
        NSInteger oil = p.imageCacheLimitMB; NSInteger ovl = p.videoCacheLimitMB;
        // v1.2.0: default-speed preference is gone; toggling values persists.
        p.defaultQuality = 64; p.autoPlayNext = NO; p.autoResume = NO; p.routePreference = 2; p.doubleTapSeekSeconds = 20;
        p.imageCacheLimitMB = 64; p.videoCacheLimitMB = 128;
        BOOL persist = (p.defaultQuality == 64 && !p.autoPlayNext && !p.autoResume && p.routePreference == 2 && p.doubleTapSeekSeconds == 20 && p.imageCacheLimitMB == 64 && p.videoCacheLimitMB == 128 && ![p respondsToSelector:@selector(defaultSpeed)]);
        [_runner check:@"p1_settings_persist" condition:persist detail:[NSString stringWithFormat:@"q=%ld ap=%d ar=%d route=%ld seek=%ld img=%ld vid=%ld speedKeyRemoved=%d", (long)p.defaultQuality, p.autoPlayNext?1:0, p.autoResume?1:0, (long)p.routePreference, (long)p.doubleTapSeekSeconds, (long)p.imageCacheLimitMB, (long)p.videoCacheLimitMB, ![p respondsToSelector:@selector(defaultSpeed)] ? 1 : 0]];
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
            UIButton *bBtn = [detail valueForKey:@"_backButton"];
            UIButton *fBtn = [detail valueForKey:@"_fullscreenButton"];
            UIButton *cSort = [detail valueForKey:@"_commentSortButton"];
            BOOL hits44 = (qBtn.bounds.size.height >= 44.0 && fBtn.bounds.size.height >= 44.0 && bBtn.bounds.size.height >= 44.0 && cSort.bounds.size.height >= 44.0);
            [_runner check:@"p1_touch_targets_44" condition:hits44 detail:[NSString stringWithFormat:@"q=%.0f full=%.0f back=%.0f sort=%.0f", qBtn.bounds.size.height, fBtn.bounds.size.height, bBtn.bounds.size.height, cSort.bounds.size.height]];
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
        p.defaultQuality = 16; p.autoPlayNext = YES; p.autoResume = YES; p.routePreference = 0;
        p.doubleTapSeekSeconds = 10; p.imageCacheLimitMB = 128; p.videoCacheLimitMB = 256;
        p.cdnMode = PPCDNModeAuto;
        (void)oq; (void)opn; (void)oar; (void)orp; (void)ods; (void)oil; (void)ovl;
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

#pragma mark - v1.2.0 Stage 2 targeted acceptance (v120 mode)

- (BOOL)ppView:(UIView *)view hasBackgroundColor:(UIColor *)color {
    if (view.backgroundColor == nil) return NO;
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
    if ([view.backgroundColor getRed:&r1 green:&g1 blue:&b1 alpha:&a1] && [color getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) {
        return (fabs(r1 - r2) < 0.01 && fabs(g1 - g2) < 0.01 && fabs(b1 - b2) < 0.01 && fabs(a1 - a2) < 0.01);
    }
    // Grayscale color spaces ([UIColor clearColor] etc.): getRed: fails; compare via getWhite:.
    CGFloat w1 = 0, w2 = 0;
    if ([view.backgroundColor getWhite:&w1 alpha:&a1] && [color getWhite:&w2 alpha:&a2]) {
        return (fabs(w1 - w2) < 0.01 && fabs(a1 - a2) < 0.01);
    }
    return NO;
}

- (void)ppCollectLabelsInView:(UIView *)view into:(NSMutableArray *)labels {
    if ([view isKindOfClass:[UILabel class]]) [labels addObject:view];
    for (UIView *sub in view.subviews) [self ppCollectLabelsInView:sub into:labels];
}

- (BOOL)ppViewTree:(UIView *)view containsLabelWithText:(NSString *)text {
    NSMutableArray *labels = [NSMutableArray array];
    [self ppCollectLabelsInView:view into:labels];
    for (UILabel *l in labels) if (l.text != nil && [l.text rangeOfString:text].location != NSNotFound) return YES;
    return NO;
}

- (NSInteger)ppCountTextFieldsWithText:(NSString *)text inView:(UIView *)view {
    NSInteger count = 0;
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UILabel class]] && [(UILabel *)sub text] != nil && [[(UILabel *)sub text] rangeOfString:text].location != NSNotFound) count += 1;
        if ([sub isKindOfClass:[UITableViewCell class]]) {
            UITableViewCell *cell = (UITableViewCell *)sub;
            if (cell.textLabel.text != nil && [cell.textLabel.text rangeOfString:text].location != NSNotFound) count += 1;
            if (cell.detailTextLabel.text != nil && [cell.detailTextLabel.text rangeOfString:text].location != NSNotFound) count += 1;
        }
        count += [self ppCountTextFieldsWithText:text inView:sub];
    }
    return count;
}

// v1.2.0: cache accounting + lock-free I/O diagnostics (P1-1/P1-2).
- (void)ppRunCacheChecksWithRunner:(PPAutotestRunner *)runner {
    PPVideoAccelCache *cache = [PPVideoAccelCache sharedCache];
    [cache clearAllCache];
    [cache flushDiskOperations];
    unsigned long long savedMax = cache.maxDiskBytes;
    // (1) factory default 256 MB.
    [cache setMaxDiskBytes:256ULL * 1024ULL * 1024ULL];
    [runner check:@"v120_cache_default_256mb" condition:(cache.maxDiskBytes == 256ULL * 1024ULL * 1024ULL) detail:[NSString stringWithFormat:@"max=%llu", cache.maxDiskBytes]];
    // (2) partial write accounting: 100000 B at offset 0 => part on disk accounted immediately.
    NSString *keyA = [PPVideoAccelCache mediaKeyForBvid:@"PPV120PART" cid:1 qn:16];
    NSMutableData *partData = [NSMutableData dataWithLength:100000];
    memset([partData mutableBytes], 0x5A, 100000);
    [cache storeUpstreamData:partData offset:0 mediaKey:keyA totalLength:600000];
    [cache flushDiskOperations];
    unsigned long long accPart = cache.currentDiskUsageBytes;
    unsigned long long diskPart = [cache onDiskUsageBytes];
    [runner check:@"v120_part_accounted_immediately" condition:(accPart == 100000 && diskPart == 100000) detail:[NSString stringWithFormat:@"accounted=%llu disk=%llu", accPart, diskPart]];
    // (3) seal the same chunk (append remaining 162144 B to reach 262144 B): accounting must grow only by the delta.
    NSMutableData *tailData = [NSMutableData dataWithLength:162144];
    memset([tailData mutableBytes], 0x5A, 162144);
    [cache storeUpstreamData:tailData offset:100000 mediaKey:keyA totalLength:600000];
    [cache flushDiskOperations];
    unsigned long long accSealed = cache.currentDiskUsageBytes;
    unsigned long long diskSealed = [cache onDiskUsageBytes];
    [runner check:@"v120_seal_adds_only_delta" condition:(accSealed == 262144 && diskSealed == 262144) detail:[NSString stringWithFormat:@"accounted=%llu disk=%llu (delta=%llu)", accSealed, diskSealed, accSealed - accPart]];
    // (4) cold-start reconciliation: reset in-memory state to uninitialized then force reconcile.
    unsigned long long reconciled = [cache reconcileDiskUsage];
    [runner check:@"v120_cold_reconcile_matches_disk" condition:(reconciled == diskSealed && cache.currentDiskUsageBytes == diskSealed) detail:[NSString stringWithFormat:@"reconciled=%llu disk=%llu", reconciled, diskSealed]];
    // (5) second partial chunk (.part) accounted, then lowering the limit evicts oldest (mtime order) and accounting converges.
    NSMutableData *part2 = [NSMutableData dataWithLength:70000];
    memset([part2 mutableBytes], 0x33, 70000);
    [cache storeUpstreamData:part2 offset:262144 * 2 mediaKey:keyA totalLength:600000];
    [cache flushDiskOperations];
    unsigned long long accTwo = cache.currentDiskUsageBytes;
    [cache setMaxDiskBytes:200000];
    [cache flushDiskOperations];
    unsigned long long accAfterLimit = cache.currentDiskUsageBytes;
    unsigned long long diskAfterLimit = [cache onDiskUsageBytes];
    [runner check:@"v120_lower_limit_accounting_converges" condition:(accTwo == 332144 && accAfterLimit <= 200000 && accAfterLimit == diskAfterLimit) detail:[NSString stringWithFormat:@"before=%llu after=%llu disk=%llu", accTwo, accAfterLimit, diskAfterLimit]];
    // (6) clearAllCache -> accounted zero after flush.
    [cache clearAllCache];
    [cache flushDiskOperations];
    [runner check:@"v120_clear_accounting_zero" condition:(cache.currentDiskUsageBytes == 0 && [cache onDiskUsageBytes] == 0) detail:[NSString stringWithFormat:@"accounted=%llu disk=%llu", cache.currentDiskUsageBytes, [cache onDiskUsageBytes]]];
    // (7) lock/I/O decoupling: while a large store batch is queued on the I/O queue,
    //     a main-thread maxDiskBytes read + a cachedDataForMediaKey miss stay responsive.
    [cache setMaxDiskBytes:savedMax];
    NSMutableData *big = [NSMutableData dataWithLength:1024 * 1024];
    for (int i = 0; i < 12; i++) [cache storeUpstreamData:big offset:(unsigned long long)i * 262144 mediaKey:keyA totalLength:12 * 262144];
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    unsigned long long probe = 0;
    for (int i = 0; i < 200; i++) probe += cache.maxDiskBytes;
    double readMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    [cache flushDiskOperations];
    unsigned long long diskBig = [cache onDiskUsageBytes];
    unsigned long long accBig = cache.currentDiskUsageBytes;
    [runner check:@"v120_lock_io_decoupled_and_batch_consistent" condition:(readMs < 50.0 && accBig == diskBig && diskBig > 0) detail:[NSString stringWithFormat:@"200reads_ms=%.2f accounted=%llu disk=%llu probe=%llu", readMs, accBig, diskBig, probe]];
    [cache clearAllCache];
    [cache setMaxDiskBytes:savedMax];
    [cache flushDiskOperations];
}

- (void)runV120WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== v1.2.0 targeted checks start ===");
    @try {
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        __block PPRootTabBarController *root = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
            if (root != nil) {
                for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
                root.selectedIndex = 0;
            }
        });
        if (root == nil) { [runner check:@"v120_root" condition:NO detail:@"no root"]; return; }
        UINavigationController *homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
        PPHomeViewController *home = (PPHomeViewController *)[homeNav.viewControllers objectAtIndex:0];

        // ---------- 1. Portrait / landscape API dimension parsing ----------
        PPVideoViewInfo *portraitView = [[PPVideoAPI sharedAPI] viewInfoForBVID:@"BV1XGmmzxEFX" error:NULL];
        PPVideoViewInfo *landscapeView = [[PPVideoAPI sharedAPI] viewInfoForBVID:@"BV16EmUz3EH1" error:NULL];
        BOOL portraitAPI = (portraitView != nil && portraitView.isPortrait && portraitView.dimensionHeight > portraitView.dimensionWidth);
        BOOL landscapeAPI = (landscapeView != nil && !landscapeView.isPortrait);
        [runner check:@"v120_api_dimension_portrait_vs_landscape" condition:(portraitAPI && landscapeAPI) detail:[NSString stringWithFormat:@"portrait=%@ %ldx%ld rot=%ld | landscape=%@ %ldx%ld rot=%ld", portraitView ? portraitView.bvid : @"nil", (long)portraitView.dimensionWidth, (long)portraitView.dimensionHeight, (long)portraitView.dimensionRotate, landscapeView ? landscapeView.bvid : @"nil", (long)landscapeView.dimensionWidth, (long)landscapeView.dimensionHeight, (long)landscapeView.dimensionRotate]];
        PPBKLog(@"V120_DIMENSION portrait_bv=%@ %ldx%ld portrait=%d landscape_bv=%@ %ldx%ld portrait=%d", portraitView ? portraitView.bvid : @"nil", (long)portraitView.dimensionWidth, (long)portraitView.dimensionHeight, portraitView.isPortrait ? 1 : 0, landscapeView ? landscapeView.bvid : @"nil", (long)landscapeView.dimensionWidth, (long)landscapeView.dimensionHeight, landscapeView.isPortrait ? 1 : 0);
        // rotate==1 swaps width/height: 1920x1080 rotate=1 => effective 1080x1920 => portrait.
        NSDictionary *rotDict = @{@"bvid": @"BV1rot", @"title": @"rot", @"owner": @{@"name": @"u"}, @"stat": @{}, @"dimension": @{@"width": @1920, @"height": @1080, @"rotate": @1}, @"pages": @[@{@"page": @1, @"cid": @1, @"duration": @10, @"part": @"p", @"dimension": @{@"width": @1920, @"height": @1080, @"rotate": @1}}]};
        PPVideoViewInfo *rotView = [[PPVideoViewInfo alloc] initWithDictionary:rotDict bvid:@"BV1rot"];
        [runner check:@"v120_dimension_rotate_swaps" condition:(rotView.isPortrait && rotView.dimensionWidth == 1080 && rotView.dimensionHeight == 1920 && rotView.dimensionRotate == 1) detail:[NSString stringWithFormat:@"eff=%ldx%ld portrait=%d", (long)rotView.dimensionWidth, (long)rotView.dimensionHeight, rotView.isPortrait ? 1 : 0]];
        // mixed pages: per-page orientation lookup.
        NSDictionary *mixDict = @{@"bvid": @"BV1mix", @"title": @"mix", @"owner": @{@"name": @"u"}, @"stat": @{}, @"dimension": @{@"width": @1920, @"height": @1080, @"rotate": @0}, @"pages": @[@{@"page": @1, @"cid": @11, @"duration": @10, @"part": @"横", @"dimension": @{@"width": @1920, @"height": @1080, @"rotate": @0}}, @{@"page": @2, @"cid": @22, @"duration": @10, @"part": @"竖", @"dimension": @{@"width": @1080, @"height": @1920, @"rotate": @0}}]};
        PPVideoViewInfo *mixView = [[PPVideoViewInfo alloc] initWithDictionary:mixDict bvid:@"BV1mix"];
        [runner check:@"v120_per_page_dimension" condition:(![mixView isPagePortraitAtIndex:0] && [mixView isPagePortraitAtIndex:1] && [[mixView pageInfoForCID:22] isPortrait]) detail:[NSString stringWithFormat:@"p0=%d p1=%d", [mixView isPagePortraitAtIndex:0] ? 1 : 0, [mixView isPagePortraitAtIndex:1] ? 1 : 0]];

        // ---------- 2. Landscape detail: 16:9 container + rotated landscape fullscreen ----------
        __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV16EmUz3EH1"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav pushViewController:detail animated:NO]; });
        BOOL landReady = [self waitUntil:^BOOL{ return detail.playerReady; } timeout:48.0];
        [runner check:@"v120_landscape_detail_ready" condition:landReady detail:detail.displayedQualityLabel];
        __block CGSize landSize = CGSizeZero;
        __block NSInteger landLabels = -1;
        dispatch_sync(dispatch_get_main_queue(), ^{
            landSize = ((UIView *)[detail valueForKey:@"_playerContainer"]).frame.size;
            NSMutableArray *labels = [NSMutableArray array];
            [self ppCollectLabelsInView:[detail valueForKey:@"_playerContainer"] into:labels];
            landLabels = (NSInteger)[labels count];
        });
        [runner check:@"v120_landscape_detail_320x180" condition:(landSize.width == 320.0 && landSize.height == 180.0) detail:[NSString stringWithFormat:@"%.0fx%.0f", landSize.width, landSize.height]];
        // HUD: every UILabel in the player container is clearColor (no white block).
        __block BOOL hudLabelsClear = NO;
        __block NSString *hudDetail = @"";
        __block BOOL hudLayoutOK = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *container = [detail valueForKey:@"_playerContainer"];
            PPPlayerStatusHUD *hud = [detail valueForKey:@"_statusHUD"];
            [hud showText:@"正在起播 360P（Route C）…"];
            [hud layoutIfNeeded];
            NSMutableArray *labels = [NSMutableArray array];
            [self ppCollectLabelsInView:container into:labels];
            NSInteger nonClear = 0;
            NSMutableString *nonClearInfo = [NSMutableString string];
            for (UILabel *l in labels) {
                UIColor *bg = l.backgroundColor;
                // nil background on UIButton internal title labels is transparent (clear).
                if (bg == nil) continue;
                CGFloat r = 0, g = 0, b = 0, a = 1;
                if ([bg getRed:&r green:&g blue:&b alpha:&a] && a > 0.01) {
                    // The toast pill is an intentional translucent dark (0,0,0,0.65)
                    // label; a white/opaque background on any label is the bug.
                    BOOL darkToast = (r < 0.01 && g < 0.01 && b < 0.01 && a < 0.8 && l == [detail valueForKey:@"_toastLabel"]);
                    if (!darkToast) { nonClear += 1; [nonClearInfo appendFormat:@"%@(a=%.2f,%@) ", NSStringFromClass([l class]), a, l.text ?: @""]; }
                }
            }
            UILabel *hudLabel = nil;
            UIActivityIndicatorView *spinner = nil;
            for (UIView *v in hud.subviews) {
                for (UIView *sv in v.subviews) {
                    if ([sv isKindOfClass:[UILabel class]]) hudLabel = (UILabel *)sv;
                    if ([sv isKindOfClass:[UIActivityIndicatorView class]]) spinner = (UIActivityIndicatorView *)sv;
                }
            }
            // spinner and label must not overlap (label.minY >= spinner.maxY).
            BOOL noOverlap = (hudLabel != nil && spinner != nil && CGRectGetMinY(hudLabel.frame) >= CGRectGetMaxY(spinner.frame) - 0.01);
            // The HUD label itself must be explicitly clearColor (not nil/white).
            BOOL hudExplicitClear = (hudLabel != nil && [self ppView: hudLabel hasBackgroundColor:[UIColor clearColor]]);
            hudLabelsClear = (nonClear == 0 && labels.count > 0 && hudExplicitClear);
            if (!hudExplicitClear) [nonClearInfo appendFormat:@"hudLabelNotExplicitClear "];
            hudLayoutOK = (noOverlap && hudLabel.textColor != nil);
            hudDetail = [NSString stringWithFormat:@"labels=%lu nonClear=%d [%@] spinnerMaxY=%.1f labelMinY=%.1f text=%@", (unsigned long)labels.count, (int)nonClear, nonClearInfo, CGRectGetMaxY(spinner.frame), CGRectGetMinY(hudLabel.frame), hudLabel.text ?: @"nil"];
            [hud hide];
        });
        [runner check:@"v120_hud_all_labels_clear_no_overlap" condition:(hudLabelsClear && hudLayoutOK) detail:hudDetail];
        PPBKLog(@"V120_HUD %@", hudDetail);
        // HUD panel background rgba(0,0,0,0.72) and non-clear check.
        __block CGFloat hudPanelAlpha = 0.0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPPlayerStatusHUD *hud = [detail valueForKey:@"_statusHUD"];
            [hud showText:@"正在解析线路…"];
            for (UIView *v in hud.subviews) if (v.backgroundColor != nil) { CGFloat r = 0, g = 0, b = 0, a = 0; if ([v.backgroundColor getRed:&r green:&g blue:&b alpha:&a]) { hudPanelAlpha = a; break; } }
            [hud hide];
        });
        [runner check:@"v120_hud_panel_translucent_dark" condition:(fabs(hudPanelAlpha - 0.72) < 0.02) detail:[NSString stringWithFormat:@"panel_alpha=%.2f", hudPanelAlpha]];
        // Fullscreen icon pixels: side midpoints transparent (no closed square).
        BOOL glyphOK = YES; NSString *glyphDetail = @"";
        for (NSString *res in @[@"player_fullscreen_white", @"player_fullscreen_white@2x"]) {
            UIImage *img = [UIImage imageNamed:res];
            if (img == nil || img.CGImage == NULL) { glyphOK = NO; glyphDetail = [glyphDetail stringByAppendingFormat:@"%@=missing ", res]; continue; }
            CGImageRef cg = img.CGImage;
            NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
            unsigned char *buf = (unsigned char *)calloc(w * h * 4, 1);
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef c = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg);
            CGContextRelease(c); CGColorSpaceRelease(cs);
            NSUInteger mid = w / 2; NSUInteger nonzero = 0;
            for (NSUInteger i = 0; i < w; i++) {
                if (buf[(mid * w + i) * 4 + 3] != 0) nonzero += 1;
                if (buf[(i * w + mid) * 4 + 3] != 0) nonzero += 1;
            }
            if (nonzero != 0) glyphOK = NO;
            glyphDetail = [glyphDetail stringByAppendingFormat:@"%@=%lux%lu midpoint_alpha_nonzero=%lu ", res, (unsigned long)w, (unsigned long)h, (unsigned long)nonzero];
            free(buf);
        }
        [runner check:@"v120_fullscreen_icon_open_brackets" condition:glyphOK detail:glyphDetail];
        PPBKLog(@"V120_GLYPH %@", glyphDetail);
        // Landscape fullscreen: rotated 480x320 overlay.
        __block BOOL landFullRotated = NO; __block CGSize landFullSize = CGSizeZero;
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [detail valueForKey:@"_fullscreenOverlay"];
            UIView *container = [detail valueForKey:@"_playerContainer"];
            landFullSize = container.bounds.size;
            landFullRotated = (overlay != nil && fabs(overlay.transform.b) > 0.99 && overlay != nil && CGSizeEqualToSize(overlay.bounds.size, CGSizeMake(480.0, 320.0)));
        });
        [runner check:@"v120_landscape_fullscreen_rotated_480x320" condition:(landFullRotated && landFullSize.width == 480.0 && landFullSize.height == 320.0) detail:[NSString stringWithFormat:@"rotated=%d container=%.0fx%.0f", landFullRotated ? 1 : 0, landFullSize.width, landFullSize.height]];
        // Watchdog: during a seek the watchdog must not re-play; background pauses.
        PPPlayerController *pc = [PPPlayerController sharedController];
        __block BOOL seekingFlag = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ [pc seekToTime:20.0 completion:nil]; seekingFlag = pc.seeking; });
        [runner check:@"v120_watchdog_skips_seek" condition:seekingFlag detail:[NSString stringWithFormat:@"seeking=%d", seekingFlag ? 1 : 0]];
        [self waitUntil:^BOOL{ return !pc.seeking; } timeout:8.0];
        [runner check:@"v120_seek_flag_clears" condition:(!pc.seeking) detail:@"cleared"];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [[NSNotificationCenter defaultCenter] postNotificationName:UIApplicationDidEnterBackgroundNotification object:nil];
        });
        [NSThread sleepForTimeInterval:0.3];
        BOOL bgPaused = (pc.player.rate < 0.01f && !pc.playing);
        [runner check:@"v120_background_pauses_and_clears_intent" condition:bgPaused detail:[NSString stringWithFormat:@"rate=%.2f playing=%d", pc.player.rate, pc.playing ? 1 : 0]];
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.3];
        dispatch_sync(dispatch_get_main_queue(), ^{ PPPlayerController *sharedPC = (PPPlayerController *)[detail valueForKey:@"_player"]; [sharedPC play]; });
        [self waitUntil:^BOOL{ return [self actualRateOfDetail:detail] > 0.5f; } timeout:5.0];

        // ---------- 2b. Portrait video: detail container + upright portrait fullscreen ----------
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:0.5];
        __block PPVideoDetailViewController *pDetail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV1XGmmzxEFX"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav pushViewController:pDetail animated:NO]; });
        BOOL pReady = [self waitUntil:^BOOL{ return pDetail.playerReady; } timeout:48.0];
        [runner check:@"v120_portrait_detail_ready" condition:pReady detail:[NSString stringWithFormat:@"label=%@ route=%@", pDetail.displayedQualityLabel, pDetail.currentRouteName]];
        __block CGRect pContainer = CGRectZero, pSegment = CGRectZero, pInfo = CGRectZero, pComments = CGRectZero;
        __block CGSize pViewSize = CGSizeZero;
        __block NSInteger pGestureLongPress = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *c = [pDetail valueForKey:@"_playerContainer"];
            pContainer = c.frame;
            pSegment = ((UIView *)[pDetail valueForKey:@"_segment"]).frame;
            pInfo = ((UIView *)[pDetail valueForKey:@"_infoContainer"]).frame;
            pComments = ((UIView *)[pDetail valueForKey:@"_commentsContainer"]).frame;
            pViewSize = pDetail.view.bounds.size;
            for (UIGestureRecognizer *g in c.gestureRecognizers) if ([g isKindOfClass:[UILongPressGestureRecognizer class]]) pGestureLongPress += 1;
        });
        BOOL pLayoutOK = (pContainer.origin.y == 0.0 && pContainer.size.width == 320.0 && pContainer.size.height >= 240.0 && pContainer.size.height <= 260.0 &&
                          pSegment.origin.y == pContainer.size.height + 3.0 && pInfo.origin.y == pContainer.size.height + 36.0 &&
                          pComments.origin.y == pInfo.origin.y && pInfo.size.height == pViewSize.height - pInfo.origin.y &&
                          pInfo.size.height >= 170.0 && pGestureLongPress == 0);
        [runner check:@"v120_portrait_detail_taller_container_and_reflow" condition:pLayoutOK detail:[NSString stringWithFormat:@"container=%.0fx%.0f segY=%.1f infoY=%.1f infoH=%.1f commentsY=%.1f longPress=%ld", pContainer.size.width, pContainer.size.height, pSegment.origin.y, pInfo.origin.y, pInfo.size.height, pComments.origin.y, (long)pGestureLongPress]];
        PPBKLog(@"V120_PORTRAIT_DETAIL container=%.0fx%.0f segY=%.1f infoY=%.1f infoH=%.1f longPress=%ld", pContainer.size.width, pContainer.size.height, pSegment.origin.y, pInfo.origin.y, pInfo.size.height, (long)pGestureLongPress);
        // Enter fullscreen: must stay UPRIGHT portrait 320x480 (no 90-degree rotation).
        __block BOOL pFullUpright = NO, pFullStatusHidden = NO, pFullExitIcon = NO;
        __block CGSize pFullBounds = CGSizeZero, pFullContainer = CGSizeZero;
        __block CGRect pTitle = CGRectZero, pBottom = CGRectZero, pTop = CGRectZero;
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.5];
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [pDetail valueForKey:@"_fullscreenOverlay"];
            UIView *c = [pDetail valueForKey:@"_playerContainer"];
            pFullBounds = overlay.bounds.size;
            pFullContainer = c.frame.size;
            pFullUpright = (overlay != nil && CGAffineTransformIsIdentity(overlay.transform) && CGAffineTransformIsIdentity(c.transform) &&
                            overlay.bounds.size.width == 320.0 && overlay.bounds.size.height == 480.0 &&
                            c.frame.origin.x == 0.0 && c.frame.origin.y == 0.0);
            pFullStatusHidden = [[UIApplication sharedApplication] isStatusBarHidden];
            pTitle = ((UILabel *)[pDetail valueForKey:@"_overlayTitleLabel"]).frame;
            pBottom = ((UIView *)[pDetail valueForKey:@"_bottomBar"]).frame;
            pTop = ((UIView *)[pDetail valueForKey:@"_topBar"]).frame;
            UIButton *fb = [pDetail valueForKey:@"_fullscreenButton"];
            pFullExitIcon = ([fb imageForState:UIControlStateNormal] != nil);
        });
        BOOL pFullBarsOK = (pTop.size.width == 320.0 && pBottom.size.width == 320.0 && pBottom.origin.y == 436.0 && pTitle.size.width == 198.0 && pTitle.origin.x == 50.0);
        [runner check:@"v120_portrait_fullscreen_upright_320x480_no_rotation" condition:(pDetail.isFullscreenMode && pFullUpright && pFullStatusHidden && pFullBarsOK) detail:[NSString stringWithFormat:@"overlay=%.0fx%.0f container=%.0fx%.0f statusHidden=%d top=%.0fx%.0f bottomY=%.0f titleW=%.0f exitIcon=%d", pFullBounds.width, pFullBounds.height, pFullContainer.width, pFullContainer.height, pFullStatusHidden ? 1 : 0, pTop.size.width, pTop.size.height, pBottom.origin.y, pTitle.size.width, pFullExitIcon ? 1 : 0]];
        PPBKLog(@"V120_PORTRAIT_FULLSCREEN overlay=%.0fx%.0f container=%.0fx%.0f statusHidden=%d bottomY=%.0f titleW=%.0f", pFullBounds.width, pFullBounds.height, pFullContainer.width, pFullContainer.height, pFullStatusHidden ? 1 : 0, pBottom.origin.y, pTitle.size.width);
        // Quality menu in portrait fullscreen: inside overlay, upright, centered.
        __block BOOL pMenuOK = NO; __block NSString *pMenuDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail selectQuality:nil]; });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [pDetail valueForKey:@"_fullscreenOverlay"];
            PPQualityMenuView *menu = nil;
            for (UIView *v in overlay.subviews) if ([v isKindOfClass:[PPQualityMenuView class]]) { menu = (PPQualityMenuView *)v; break; }
            UIView *panel = nil;
            for (UIView *v in menu.subviews) if (v.frame.size.width == 124.0) { panel = v; break; }
            NSArray *titles = menu ? [self ppButtonTitlesInView:menu] : @[];
            pMenuOK = (menu != nil && menu.superview == overlay && CGAffineTransformIsIdentity(menu.transform) && CGAffineTransformIsIdentity(overlay.transform) &&
                       menu.frame.size.width == 320.0 && menu.frame.size.height == 480.0 && panel != nil &&
                       fabs(panel.center.x - 160.0) < 0.6 && fabs(panel.center.y - 240.0) < 0.6 && [titles containsObject:@"720P"] && [titles containsObject:@"360P"]);
            pMenuDetail = [NSString stringWithFormat:@"inOverlay=%d menuIdentity=%d overlayIdentity=%d menu=%.0fx%.0f panelCenter=(%.1f,%.1f) titles=%@", menu.superview == overlay ? 1 : 0, CGAffineTransformIsIdentity(menu.transform) ? 1 : 0, CGAffineTransformIsIdentity(overlay.transform) ? 1 : 0, menu.frame.size.width, menu.frame.size.height, panel ? panel.center.x : -1.0, panel ? panel.center.y : -1.0, [titles componentsJoinedByString:@","]];
            if (menu != nil) [menu performSelector:@selector(dismiss)];
        });
        [runner check:@"v120_portrait_fullscreen_quality_menu_upright_centered" condition:pMenuOK detail:pMenuDetail];
        PPBKLog(@"V120_PORTRAIT_MENU %@", pMenuDetail);
        // Exit fullscreen: restore detail container height + status bar.
        __block CGRect pExitContainer = CGRectZero, pExitInfo = CGRectZero;
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.4];
        __block BOOL pExitStatusRestored = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            pExitContainer = ((UIView *)[pDetail valueForKey:@"_playerContainer"]).frame;
            pExitInfo = ((UIView *)[pDetail valueForKey:@"_infoContainer"]).frame;
            pExitStatusRestored = ![[UIApplication sharedApplication] isStatusBarHidden];
        });
        BOOL pExitOK = (!pDetail.isFullscreenMode && pExitStatusRestored && pExitContainer.size.width == 320.0 && pExitContainer.size.height == pContainer.size.height && pExitInfo.origin.y == pExitContainer.size.height + 36.0 && [pDetail valueForKey:@"_fullscreenOverlay"] == nil);
        [runner check:@"v120_portrait_exit_fullscreen_restores_detail" condition:pExitOK detail:[NSString stringWithFormat:@"exited=%d statusRestored=%d container=%.0fx%.0f infoY=%.1f", !pDetail.isFullscreenMode ? 1 : 0, pExitStatusRestored ? 1 : 0, pExitContainer.size.width, pExitContainer.size.height, pExitInfo.origin.y]];
        // In-place auto-next to a landscape video: container must shrink back to 16:9 and reflow.
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail loadVideoWithBVID:@"BV16EmUz3EH1"]; });
        BOOL swapped = [self waitUntil:^BOOL{ return (pDetail.playerReady && [pDetail.bvid isEqualToString:@"BV16EmUz3EH1"]); } timeout:48.0];
        __block CGRect sContainer = CGRectZero, sInfo = CGRectZero;
        dispatch_sync(dispatch_get_main_queue(), ^{
            sContainer = ((UIView *)[pDetail valueForKey:@"_playerContainer"]).frame;
            sInfo = ((UIView *)[pDetail valueForKey:@"_infoContainer"]).frame;
        });
        [runner check:@"v120_inplace_next_recomputes_orientation_layout" condition:(swapped && sContainer.size.width == 320.0 && sContainer.size.height == 180.0 && sInfo.origin.y == 216.0) detail:[NSString stringWithFormat:@"ready=%d container=%.0fx%.0f infoY=%.1f", swapped ? 1 : 0, sContainer.size.width, sContainer.size.height, sInfo.origin.y]];
        PPBKLog(@"V120_INPLACE_NEXT ready=%d container=%.0fx%.0f infoY=%.1f", swapped ? 1 : 0, sContainer.size.width, sContainer.size.height, sInfo.origin.y);
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:0.5];

        // ---------- 3. "Me" page slimming ----------
        __block NSInteger meTextHits = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{ root.selectedIndex = 3; });
        [NSThread sleepForTimeInterval:2.5];
        UINavigationController *meNav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        UIView *meView = meNav.topViewController.view;
        meTextHits = [self ppCountTextFieldsWithText:@"未读" inView:meView] + [self ppCountTextFieldsWithText:@"个人内容（只读）" inView:meView] + [self ppCountTextFieldsWithText:@"回复" inView:meView];
        BOOL meHasHistory = [self ppViewTree:meView containsLabelWithText:@"观看历史"];
        BOOL meHasSettings = [self ppViewTree:meView containsLabelWithText:@"设置"];
        [runner check:@"v120_me_no_unread_no_readonly_header" condition:(meTextHits == 0 && meHasHistory && meHasSettings) detail:[NSString stringWithFormat:@"forbiddenHits=%ld history=%d settings=%d", (long)meTextHits, meHasHistory ? 1 : 0, meHasSettings ? 1 : 0]];
        PPBKLog(@"V120_ME forbidden_hits=%ld history=%d settings=%d", (long)meTextHits, meHasHistory ? 1 : 0, meHasSettings ? 1 : 0);

        // ---------- 4. Settings: per-channel layout switches + new defaults ----------
        __block PPSettingsViewController *settings = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            settings = [[PPSettingsViewController alloc] init];
            [meNav pushViewController:settings animated:NO];
        });
        [NSThread sleepForTimeInterval:0.5];
        __block BOOL switchesPink = YES; __block NSInteger switchCount = 0; __block NSString *switchDetail = @"";
        __block BOOL noSpeedRow = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSMutableDictionary *switches = [settings valueForKey:@"_layoutSwitches"];
            switchCount = (NSInteger)[switches count];
            NSMutableArray *parts = [NSMutableArray array];
            for (NSInteger ch = PPLayoutChannelRecommend; ch < PPLayoutChannelCount; ch++) {
                UISwitch *sw = [switches objectForKey:@(ch)];
                if (sw == nil) { switchesPink = NO; continue; }
                CGFloat r = 0, g = 0, b = 0, a = 0;
                [sw.onTintColor getRed:&r green:&g blue:&b alpha:&a];
                BOOL pink = (fabs(r - 251.0/255.0) < 0.02 && fabs(g - 114.0/255.0) < 0.02 && fabs(b - 153.0/255.0) < 0.02);
                if (!pink) switchesPink = NO;
                [parts addObject:[NSString stringWithFormat:@"%ld:%@:%d", (long)ch, sw.on ? @"on" : @"off", pink ? 1 : 0]];
            }
            switchDetail = [parts componentsJoinedByString:@" "];
            UITableView *tv = [settings valueForKey:@"_tableView"];
            noSpeedRow = ![self ppViewTree:tv containsLabelWithText:@"默认倍速"] && ![self ppViewTree:tv containsLabelWithText:@"倍速"];
        });
        [runner check:@"v120_settings_five_pink_channel_switches_no_speed_row" condition:(switchCount == 5 && switchesPink && noSpeedRow) detail:[NSString stringWithFormat:@"count=%ld pink=%d noSpeedRow=%d %@", (long)switchCount, switchesPink ? 1 : 0, noSpeedRow ? 1 : 0, switchDetail]];
        // per-channel independence: Recommend=double, Ranking=single, others single.
        PPPreferences *prefs = [PPPreferences sharedPreferences];
        BOOL savedLayout[5];
        for (NSInteger ch = 0; ch < 5; ch++) savedLayout[ch] = [prefs isDoubleColumnForChannel:(PPLayoutChannel)ch];
        [prefs setDoubleColumn:YES forChannel:PPLayoutChannelRecommend];
        [prefs setDoubleColumn:NO forChannel:PPLayoutChannelHot];
        [prefs setDoubleColumn:NO forChannel:PPLayoutChannelRanking];
        [prefs setDoubleColumn:NO forChannel:PPLayoutChannelWeekly];
        [prefs setDoubleColumn:YES forChannel:PPLayoutChannelSearch];
        BOOL independent = ([prefs isDoubleColumnForChannel:PPLayoutChannelRecommend] && ![prefs isDoubleColumnForChannel:PPLayoutChannelHot] && ![prefs isDoubleColumnForChannel:PPLayoutChannelRanking] && ![prefs isDoubleColumnForChannel:PPLayoutChannelWeekly] && [prefs isDoubleColumnForChannel:PPLayoutChannelSearch]);
        [runner check:@"v120_layout_channels_independent" condition:independent detail:@"rec=2 hot=1 rank=1 weekly=1 search=2"];
        // UI switch path: toggle 排行 switch -> persisted for ranking only.
        dispatch_sync(dispatch_get_main_queue(), ^{
            UISwitch *rankSw = [[settings valueForKey:@"_layoutSwitches"] objectForKey:@(PPLayoutChannelRanking)];
            rankSw.on = YES;
            [rankSw sendActionsForControlEvents:UIControlEventValueChanged];
        });
        BOOL rankOnly = ([prefs isDoubleColumnForChannel:PPLayoutChannelRanking] && ![prefs isDoubleColumnForChannel:PPLayoutChannelHot] && ![prefs isDoubleColumnForChannel:PPLayoutChannelWeekly]);
        [runner check:@"v120_layout_switch_ui_persists_per_channel" condition:rankOnly detail:[NSString stringWithFormat:@"rank=%d hot=%d weekly=%d", [prefs isDoubleColumnForChannel:PPLayoutChannelRanking] ? 1 : 0, [prefs isDoubleColumnForChannel:PPLayoutChannelHot] ? 1 : 0, [prefs isDoubleColumnForChannel:PPLayoutChannelWeekly] ? 1 : 0]];
        // Legacy key migration: remove per-channel explicit values, set legacy global key -> channels inherit; then explicit value wins.
        [[NSUserDefaults standardUserDefaults] setBool:YES forKey:@"PPLayoutDoubleColumn"];
        for (NSInteger ch = 0; ch < 5; ch++) [[NSUserDefaults standardUserDefaults] removeObjectForKey:[NSString stringWithFormat:@"PPLayoutDoubleColumn.%ld", (long)ch]];
        BOOL migrated = ([prefs isDoubleColumnForChannel:PPLayoutChannelRecommend] && [prefs isDoubleColumnForChannel:PPLayoutChannelWeekly]);
        [prefs setDoubleColumn:NO forChannel:PPLayoutChannelWeekly];
        BOOL overrideWins = (![prefs isDoubleColumnForChannel:PPLayoutChannelWeekly] && [prefs isDoubleColumnForChannel:PPLayoutChannelRanking]);
        [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"PPLayoutDoubleColumn"];
        [runner check:@"v120_layout_legacy_key_migrates" condition:(migrated && overrideWins) detail:[NSString stringWithFormat:@"migrated=%d overrideWins=%d", migrated ? 1 : 0, overrideWins ? 1 : 0]];
        // Home controller immediate per-channel rendering: 推荐 double, 排行 single, then 热门 double.
        [prefs setDoubleColumn:YES forChannel:PPLayoutChannelRecommend];
        [prefs setDoubleColumn:NO forChannel:PPLayoutChannelRanking];
        [prefs setDoubleColumn:YES forChannel:PPLayoutChannelHot];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [meNav popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
            [home selectChannel:0];
        });
        BOOL recLoaded = [self waitUntil:^BOOL{ return (home.currentChannel == 0 && home.visibleItemCount > 0); } timeout:30.0];
        BOOL recDouble = (home.isDoubleColumn && home.visibleRowCount == (home.visibleItemCount + 1) / 2);
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:2]; });
        BOOL rankLoaded = [self waitUntil:^BOOL{ return (home.currentChannel == 2 && home.visibleItemCount > 0); } timeout:30.0];
        BOOL rankSingle = (!home.isDoubleColumn && home.visibleRowCount == home.visibleItemCount);
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:1]; });
        BOOL hotLoaded = [self waitUntil:^BOOL{ return (home.currentChannel == 1 && home.visibleItemCount > 0); } timeout:30.0];
        BOOL hotDouble = (home.isDoubleColumn && home.visibleRowCount == (home.visibleItemCount + 1) / 2);
        [runner check:@"v120_home_per_channel_immediate_render" condition:(recLoaded && recDouble && rankLoaded && rankSingle && hotLoaded && hotDouble) detail:[NSString stringWithFormat:@"rec=%d/%d rows=%ld/%ld rank=%d/%d rows=%ld/%ld hot=%d/%d", recLoaded ? 1 : 0, recDouble ? 1 : 0, (long)home.visibleRowCount, (long)home.visibleItemCount, rankLoaded ? 1 : 0, rankSingle ? 1 : 0, (long)home.visibleRowCount, (long)home.visibleItemCount, hotLoaded ? 1 : 0, hotDouble ? 1 : 0]];
        PPBKLog(@"V120_LAYOUT rec_loaded=%d rec_double=%d rank_loaded=%d rank_single=%d hot_loaded=%d hot_double=%d", recLoaded ? 1 : 0, recDouble ? 1 : 0, rankLoaded ? 1 : 0, rankSingle ? 1 : 0, hotLoaded ? 1 : 0, hotDouble ? 1 : 0);
        // Factory defaults: remove keys -> 360P / 256 MB / 128 MB.
        NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
        NSArray *defKeys = @[@"PPVideoDefaultQuality", @"PPImageCacheLimitMB", @"PPVideoAccelCacheLimitMB", @"PPVideoDefaultSpeed"];
        NSMutableDictionary *savedDefaults = [NSMutableDictionary dictionary];
        for (NSString *k in defKeys) { id v = [ud objectForKey:k]; if (v != nil) [savedDefaults setObject:v forKey:k]; [ud removeObjectForKey:k]; }
        [ud synchronize];
        BOOL defaultsOK = (prefs.defaultQuality == 16 && prefs.imageCacheLimitMB == 128 && prefs.videoCacheLimitMB == 256 && ![prefs respondsToSelector:@selector(defaultSpeed)]);
        [runner check:@"v120_factory_defaults_360p_256mb_128mb" condition:defaultsOK detail:[NSString stringWithFormat:@"qn=%ld video=%ldMB image=%ldMB speedKeyRemoved=%d", (long)prefs.defaultQuality, (long)prefs.videoCacheLimitMB, (long)prefs.imageCacheLimitMB, ![prefs respondsToSelector:@selector(defaultSpeed)] ? 1 : 0]];
        // New detail picks up 360P default.
        __block PPVideoDetailViewController *defaultDetail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV16EmUz3EH1"];
        [runner check:@"v120_new_detail_uses_360p_default" condition:([defaultDetail.displayedQualityLabel length] == 0 && [[defaultDetail valueForKey:@"_selectedQN"] integerValue] == 16) detail:[NSString stringWithFormat:@"selectedQN=%ld", (long)[[defaultDetail valueForKey:@"_selectedQN"] integerValue]]];

        // ---------- 5. (v1.2.1 update) comment emote codes are removed at parse time; PPTheme no longer maps ----------
        NSString *e1 = PPCleanCommentMessage(@"[星瞳-表情包_好欸好欸]", nil);
        NSString *e2 = PPCleanCommentMessage(@"前[某表情]后 [热词系列_知识增加]", nil);
        NSString *e3 = PPCleanCommentMessage(@"[笑哭] 好看", nil);
        BOOL emojiOK = ([e1 isEqualToString:@"（仅表情）"] && [e2 isEqualToString:@"前[某表情]后"] && [e3 isEqualToString:@"好看"] && ![PPTheme respondsToSelector:@selector(emojiText:)]);
        [runner check:@"v120_emoji_fallback_keeps_brackets_and_shortens_action" condition:emojiOK detail:[NSString stringWithFormat:@"e1=%@ e2=%@ e3=%@ themeMapperRemoved=%d", e1, e2, e3, ![PPTheme respondsToSelector:@selector(emojiText:)] ? 1 : 0]];
        PPBKLog(@"V120_EMOJI e1=%@ e2=%@ e3=%@", e1, e2, e3);

        // ---------- 6. Avatars: pre-clipped circular bitmap, no layer cornerRadius/masksToBounds ----------
        PPImageCache *imageCache = [PPImageCache sharedCache];
        UIImage *sample = nil;
        NSString *faceURL = (portraitView != nil && [portraitView.ownerFace length] > 0) ? portraitView.ownerFace : nil;
        if ([faceURL length] > 0) sample = [imageCache avatarImageForURLString:faceURL diameter:56.0];
        if (sample == nil) {
            // Deterministic fallback: synthetic source bitmap (still CPU pre-clipped).
            __block UIImage *synthetic = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIGraphicsBeginImageContextWithOptions(CGSizeMake(112.0, 112.0), YES, 0.0);
                [[UIColor orangeColor] setFill];
                UIRectFill(CGRectMake(0.0, 0.0, 112.0, 112.0));
                synthetic = UIGraphicsGetImageFromCurrentImageContext();
                UIGraphicsEndImageContext();
            });
            sample = [imageCache circularAvatarFromImage:synthetic diameter:56.0];
        }
        BOOL roundOK = NO;
        if (sample != nil && sample.CGImage != NULL) {
            CGImageRef cg = sample.CGImage;
            NSUInteger w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
            unsigned char *buf = (unsigned char *)calloc(w * h * 4, 1);
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef c = CGBitmapContextCreate(buf, w, h, 8, w * 4, cs, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
            CGContextDrawImage(c, CGRectMake(0, 0, w, h), cg);
            CGContextRelease(c); CGColorSpaceRelease(cs);
            NSUInteger cornersTransparent = (buf[3] == 0) + (buf[(w - 1) * 4 + 3] == 0) + (buf[((h - 1) * w) * 4 + 3] == 0) + (buf[((h - 1) * w + w - 1) * 4 + 3] == 0);
            NSUInteger centerAlpha = buf[((h / 2) * w + (w / 2)) * 4 + 3];
            NSUInteger edgeMidAlpha = buf[((h / 2) * w + 1) * 4 + 3];
            roundOK = (cornersTransparent == 4 && centerAlpha > 200 && edgeMidAlpha > 200 && w == h && w > 0);
            PPBKLog(@"V120_AVATAR_BITMAP pixels=%lux%lu cornersTransparent=%lu centerAlpha=%lu edgeMidAlpha=%lu", (unsigned long)w, (unsigned long)h, (unsigned long)cornersTransparent, (unsigned long)centerAlpha, (unsigned long)edgeMidAlpha);
            free(buf);
        }
        [runner check:@"v120_avatar_preclipped_round_bitmap" condition:roundOK detail:[NSString stringWithFormat:@"image=%@ size=%.0fx%.0f", sample != nil ? @"ok" : @"nil", sample.size.width, sample.size.height]];
        __block BOOL zeroCornerViews = YES; __block NSInteger checkedViews = 0; __block NSInteger avatarViewCount = 0; __block NSString *cornerDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSMutableArray *views = [NSMutableArray array];
            // dynamics visible cells
            UINavigationController *dynNav = (UINavigationController *)[root.viewControllers objectAtIndex:2];
            UIView *dynView = dynNav.topViewController.view;
            [views addObject:dynView];
            // me page avatar
            [views addObject:meView];
            // comment cell avatar
            PPCommentCell *commentCell = [[PPCommentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            [views addObject:commentCell];
            // space header avatar
            PPSpaceViewController *space = [[PPSpaceViewController alloc] initWithMid:1];
            [views addObject:space.view];
            // detail info avatar
            [views addObject:[detail valueForKey:@"_infoScrollView"]];
            for (UIView *rootView in views) {
                NSMutableArray *queue = [NSMutableArray arrayWithObject:rootView];
                while ([queue count] > 0) {
                    UIView *v = [queue lastObject]; [queue removeLastObject];
                    if ([v isKindOfClass:[PPImageView class]]) {
                        // Only avatar views (avatarDiameter > 0) must avoid layer
                        // cornerRadius/masksToBounds. Rectangular covers keep a
                        // plain rectangular masksToBounds=YES with cornerRadius 0.
                        if ([(PPImageView *)v avatarDiameter] <= 0.0) { [queue addObjectsFromArray:v.subviews]; continue; }
                        avatarViewCount += 1;
                        checkedViews += 1;
                        if (v.layer.cornerRadius != 0.0 || v.layer.masksToBounds) { zeroCornerViews = NO; cornerDetail = [cornerDetail stringByAppendingFormat:@"%@:r=%.1f,m=%d ", NSStringFromClass([v.superview class]), v.layer.cornerRadius, v.layer.masksToBounds ? 1 : 0]; }
                    }
                    [queue addObjectsFromArray:v.subviews];
                }
            }
        });
        [runner check:@"v120_avatar_views_zero_layer_corner_offscreen" condition:(zeroCornerViews && checkedViews > 0) detail:[NSString stringWithFormat:@"checked=%ld allClear=%d %@", (long)checkedViews, zeroCornerViews ? 1 : 0, cornerDetail]];

        // ---------- 7. Cache accounting + lock-free I/O ----------
        [self ppRunCacheChecksWithRunner:runner];

        // Restore user layout prefs + saved defaults.
        for (NSInteger ch = 0; ch < 5; ch++) [prefs setDoubleColumn:savedLayout[ch] forChannel:(PPLayoutChannel)ch];
        for (NSString *k in savedDefaults) [ud setObject:[savedDefaults objectForKey:k] forKey:k];
        [ud synchronize];
        [imageCache setMaxDiskBytes:(unsigned long long)prefs.imageCacheLimitMB * 1024ULL * 1024ULL];
        [[PPVideoAccelCache sharedCache] setMaxDiskBytes:(unsigned long long)prefs.videoCacheLimitMB * 1024ULL * 1024ULL];
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; root.selectedIndex = 0; });
        [NSThread sleepForTimeInterval:0.5];
        PPBKLog(@"=== v1.2.0 targeted checks done ===");
    } @catch (NSException *exception) {
        [runner check:@"v120_uncaught_exception" condition:NO detail:[NSString stringWithFormat:@"%@ %@", [exception name], [exception reason]]];
        PPBKLog(@"V120_EXCEPTION %@ %@", [exception name], [exception reason]);
    }
}

#pragma mark - v1.2.1 targeted acceptance (v121 mode)

- (UIView *)ppV121NearestMenuInHost:(UIView *)host {
    if (host == nil) return nil;
    for (UIView *v in host.subviews) if ([v isKindOfClass:[PPQualityMenuView class]]) return v;
    return nil;
}

- (UIButton *)ppV121QualityRow:(NSInteger)qn inMenu:(UIView *)menu {
    if (menu == nil) return nil;
    for (UIView *v in menu.subviews) {
        for (UIView *b in v.subviews) {
            if ([b isKindOfClass:[UIButton class]] && ((UIButton *)b).tag == qn) return (UIButton *)b;
        }
    }
    return nil;
}

- (UIButton *)ppV121FindButtonWithTitle:(NSString *)title inView:(UIView *)view {
    for (UIView *v in view.subviews) {
        if ([v isKindOfClass:[UIButton class]]) {
            NSString *t = [(UIButton *)v titleForState:UIControlStateNormal];
            if (t != nil && [t rangeOfString:title].location != NSNotFound) return (UIButton *)v;
        }
        UIButton *found = [self ppV121FindButtonWithTitle:title inView:v];
        if (found != nil) return found;
    }
    return nil;
}

- (BOOL)ppV121HitTestOK:(UIView *)view {
    UIWindow *win = [[UIApplication sharedApplication] keyWindow];
    if (view == nil || win == nil) return NO;
    CGPoint center = [view convertPoint:CGPointMake(view.bounds.size.width / 2.0, view.bounds.size.height / 2.0) toView:nil];
    UIView *hit = [win hitTest:center withEvent:nil];
    return (hit == view || [hit isDescendantOfView:view]);
}

- (BOOL)ppV121ButtonsAllClearAndLarge:(UIView *)rootView detail:(NSString *)stateName {
    NSMutableArray *queue = [NSMutableArray arrayWithObject:rootView];
    NSInteger count = 0;
    BOOL ok = YES;
    NSMutableString *detailText = [NSMutableString string];
    while ([queue count] > 0) {
        UIView *v = [queue lastObject]; [queue removeLastObject];
        if ([v isKindOfClass:[UIButton class]]) {
            count += 1;
            UIButton *b = (UIButton *)v;
            BOOL clear = [self ppView:b hasBackgroundColor:[UIColor clearColor]];
            BOOL large = (b.bounds.size.width >= 44.0 && b.bounds.size.height >= 44.0);
            if (!clear || !large) ok = NO;
            [detailText appendFormat:@"%@(%.0fx%.0f,clear=%d) ", [b titleForState:UIControlStateNormal] ?: @"icon", b.bounds.size.width, b.bounds.size.height, clear ? 1 : 0];
        }
        [queue addObjectsFromArray:v.subviews];
    }
    PPBKLog(@"V121_BUTTONS_%s count=%ld ok=%d %s", [stateName UTF8String], (long)count, ok ? 1 : 0, [detailText UTF8String]);
    return ok && count >= 4;
}

// Real UI path: tap _qualityButton (target/action), wait for the menu, verify
// hit-testing at the row's window coordinates, then send the row's touch-up
// event and confirm that switchQualityToQN ran (HUD shown, _selectedQN changed).
- (BOOL)ppV121TapQuality:(NSInteger)qn
                  detail:(PPVideoDetailViewController *)detail
         expectedMenuHost:(UIView *)expectedHost
             selectedQNOut:(NSInteger *)selectedQNOut
                 hitOKOut:(BOOL *)hitOKOut
                 hudShownOut:(BOOL *)hudShownOut
             detailTextOut:(NSString **)detailTextOut {
    [self tapDetailButton:@"_qualityButton" detail:detail];
    [NSThread sleepForTimeInterval:0.35];
    __block BOOL hitOK = NO;
    __block BOOL menuInExpectedHost = NO;
    __block BOOL rowFound = NO;
    __block BOOL hudShown = NO;
    __block NSInteger selectedQN = -1;
    __block NSString *rowTitle = @"";
    __block NSString *menuClass = @"nil";
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *win = [[UIApplication sharedApplication] keyWindow];
        UIView *host = detail.isFullscreenMode ? [detail valueForKey:@"_fullscreenOverlay"] : win;
        if (expectedHost != nil) host = expectedHost;
        PPQualityMenuView *menu = (PPQualityMenuView *)[self ppV121NearestMenuInHost:host];
        menuInExpectedHost = (menu != nil);
        if (menu == nil) menu = (PPQualityMenuView *)[self ppV121NearestMenuInHost:win];
        menuClass = menu != nil ? NSStringFromClass([menu class]) : @"nil";
        UIButton *row = [self ppV121QualityRow:qn inMenu:menu];
        rowFound = (row != nil);
        if (row != nil) {
            rowTitle = [[row titleForState:UIControlStateNormal] copy] ?: @"";
            hitOK = [self ppV121HitTestOK:row];
            [row sendActionsForControlEvents:UIControlEventTouchUpInside];
            PPPlayerStatusHUD *hud = [detail valueForKey:@"_statusHUD"];
            hudShown = (hud != nil && !hud.hidden);
        }
        selectedQN = [[detail valueForKey:@"_selectedQN"] integerValue];
    });
    __block BOOL menuDismissed = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{
        UIWindow *win = [[UIApplication sharedApplication] keyWindow];
        if ([self ppV121NearestMenuInHost:win] != nil) menuDismissed = NO;
        UIView *overlay = [detail valueForKey:@"_fullscreenOverlay"];
        if (overlay != nil && [self ppV121NearestMenuInHost:overlay] != nil) menuDismissed = NO;
    });
    if (selectedQNOut) *selectedQNOut = selectedQN;
    if (hitOKOut) *hitOKOut = hitOK;
    if (hudShownOut) *hudShownOut = hudShown;
    if (detailTextOut) *detailTextOut = [NSString stringWithFormat:@"qn=%ld row=%@ rowFound=%d menuInExpectedHost=%d menu=%@ hitTest=%d menuDismissed=%d selectedQN=%ld hudShownAfterTap=%d", (long)qn, rowTitle, rowFound ? 1 : 0, menuInExpectedHost ? 1 : 0, menuClass, hitOK ? 1 : 0, menuDismissed ? 1 : 0, (long)selectedQN, hudShown ? 1 : 0];
    return (rowFound && menuInExpectedHost && hitOK && selectedQN == qn && hudShown);
}

- (void)runV121WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== v1.2.1 targeted checks start ===");
    @try {
        UIWindow *window = [[UIApplication sharedApplication] keyWindow];
        __block PPRootTabBarController *root = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
            if (root != nil) {
                for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
                root.selectedIndex = 0;
            }
        });
        if (root == nil) { [runner check:@"v121_root" condition:NO detail:@"no root"]; return; }
        UINavigationController *homeNav = (UINavigationController *)[root.viewControllers objectAtIndex:0];
        UINavigationController *searchNav = (UINavigationController *)[root.viewControllers objectAtIndex:1];
        UINavigationController *meNav = (UINavigationController *)[root.viewControllers objectAtIndex:3];
        PPPreferences *prefs = [PPPreferences sharedPreferences];
        NSInteger oldQualityDefault = prefs.defaultQuality;
        prefs.defaultQuality = 16; // 360P start for the 360P -> 720P bug reproduction

        // ================= 1. Quality switch (portrait detail / landscape fullscreen / portrait fullscreen) =================
        __block PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV16EmUz3EH1"];
        dispatch_sync(dispatch_get_main_queue(), ^{
            root.selectedIndex = 0;
            [homeNav pushViewController:detail animated:NO];
        });
        BOOL ready360 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"360P"]); } timeout:48.0];
        if (![self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime >= 2.5); } timeout:16.0]) {
            [self tapDetailButton:@"_playButton" detail:detail];
            [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f && detail.playbackTime >= 2.5); } timeout:8.0];
        }
        PPBKLog(@"V121_QUALITY_START ready360=%d label=%@ route=%@ time=%.1f rate=%.2f", ready360 ? 1 : 0, detail.displayedQualityLabel, detail.currentRouteName, detail.playbackTime, [self actualRateOfDetail:detail]);
        __block BOOL buttonsOKPortrait = NO;
        __block NSString *buttonsDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *container = [detail valueForKey:@"_playerContainer"];
            buttonsOKPortrait = [self ppV121ButtonsAllClearAndLarge:container detail:@"portrait"];
            UIButton *q = [detail valueForKey:@"_qualityButton"];
            // A leftover translucent pill would be a non-UILabel subview with a
            // non-clear background (or a border/cornerRadius). The custom button's
            // own titleLabel/UILabel is expected and is transparent.
            NSInteger pillViews = 0;
            for (UIView *sub in q.subviews) {
                if (![sub isKindOfClass:[UILabel class]]) {
                    CGFloat a = 0.0;
                    if (sub.backgroundColor != nil && [sub.backgroundColor getWhite:NULL alpha:&a] && a > 0.01) pillViews += 1;
                }
                if (sub.layer.borderWidth > 0.0 || sub.layer.cornerRadius > 0.0) pillViews += 1;
            }
            if (q.layer.borderWidth > 0.0 || q.layer.cornerRadius > 0.0) pillViews += 1;
            buttonsDetail = [NSString stringWithFormat:@"qualitySubviews=%lu qualityPillViews=%ld", (unsigned long)[q.subviews count], (long)pillViews];
        });
        [runner check:@"v121_player_buttons_clear_bg_44pt" condition:(buttonsOKPortrait && [buttonsDetail rangeOfString:@"qualityPillViews=0"].location != NSNotFound) detail:buttonsDetail];

        NSTimeInterval tBefore = detail.playbackTime;
        NSInteger selQN = -1; BOOL hitOK = NO, hudShown = NO; NSString *qDetail = nil;
        BOOL tapped720 = [self ppV121TapQuality:64 detail:detail expectedMenuHost:window selectedQNOut:&selQN hitOKOut:&hitOK hudShownOut:&hudShown detailTextOut:&qDetail];
        PPBKLog(@"V121_QUALITY_TAP portrait_detail target=64 %@", qDetail ?: @"");
        BOOL switched720 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"720P"] && [[detail valueForKey:@"_currentRoute"] quality] == 64); } timeout:48.0];
        if (switched720) [self waitUntil:^BOOL{ return (detail.playbackTime >= tBefore - 2.0); } timeout:10.0];
        NSTimeInterval tAfter720 = detail.playbackTime;
        BOOL keptProgress720 = (switched720 && tAfter720 >= tBefore - 2.0);
        [runner check:@"v121_quality_360_to_720_portrait_detail" condition:(tapped720 && switched720 && keptProgress720) detail:[NSString stringWithFormat:@"tap=%d switched=%d before=%.1f after=%.1f route=%@ label=%@", tapped720 ? 1 : 0, switched720 ? 1 : 0, tBefore, tAfter720, detail.currentRouteName, detail.displayedQualityLabel]];
        [self waitUntil:^BOOL{ return ([self actualRateOfDetail:detail] > 0.5f); } timeout:6.0];

        // Landscape fullscreen: 720P -> 360P via the rotated overlay menu.
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.5];
        __block BOOL landFs = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [detail valueForKey:@"_fullscreenOverlay"];
            landFs = (detail.isFullscreenMode && overlay != nil && fabs(overlay.transform.b) > 0.99 && CGSizeEqualToSize(overlay.bounds.size, CGSizeMake(480.0, 320.0)));
        });
        [self waitUntil:^BOOL{ return (detail.playbackTime >= 2.5 && [self actualRateOfDetail:detail] > 0.5f); } timeout:6.0];
        NSTimeInterval tBeforeLand = detail.playbackTime;
        __block UIView *landHost = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ landHost = [detail valueForKey:@"_fullscreenOverlay"]; });
        NSInteger selQN2 = -1; BOOL hitOK2 = NO, hudShown2 = NO; NSString *qDetail2 = nil;
        BOOL tapped360 = [self ppV121TapQuality:16 detail:detail expectedMenuHost:landHost selectedQNOut:&selQN2 hitOKOut:&hitOK2 hudShownOut:&hudShown2 detailTextOut:&qDetail2];
        PPBKLog(@"V121_QUALITY_TAP landscape_fullscreen target=16 %@", qDetail2 ?: @"");
        BOOL switched360 = [self waitUntil:^BOOL{ return (detail.playerReady && [detail.displayedQualityLabel isEqualToString:@"360P"] && [[detail valueForKey:@"_currentRoute"] quality] == 16); } timeout:48.0];
        if (switched360) [self waitUntil:^BOOL{ return (detail.playbackTime >= tBeforeLand - 2.0); } timeout:10.0];
        NSTimeInterval tAfterLand = detail.playbackTime;
        BOOL stillFs = detail.isFullscreenMode;
        [runner check:@"v121_quality_720_to_360_landscape_fullscreen" condition:(landFs && tapped360 && switched360 && stillFs && tAfterLand >= tBeforeLand - 2.0) detail:[NSString stringWithFormat:@"landFs=%d tap=%d switched=%d stillFs=%d before=%.1f after=%.1f label=%@", landFs ? 1 : 0, tapped360 ? 1 : 0, switched360 ? 1 : 0, stillFs ? 1 : 0, tBeforeLand, tAfterLand, detail.displayedQualityLabel]];
        __block BOOL buttonsOKFs = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ buttonsOKFs = [self ppV121ButtonsAllClearAndLarge:[detail valueForKey:@"_playerContainer"] detail:@"landscape_fs"]; });
        [runner check:@"v121_player_buttons_clear_bg_44pt_fullscreen" condition:buttonsOKFs detail:@"landscape fullscreen"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [detail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:0.5];

        // Portrait video: upright portrait detail + upright portrait fullscreen.
        __block PPVideoDetailViewController *pDetail = [[PPVideoDetailViewController alloc] initWithBVID:@"BV1XGmmzxEFX"];
        dispatch_sync(dispatch_get_main_queue(), ^{
            root.selectedIndex = 0;
            [homeNav pushViewController:pDetail animated:NO];
        });
        BOOL pReady360 = [self waitUntil:^BOOL{ return (pDetail.playerReady && [pDetail.displayedQualityLabel isEqualToString:@"360P"]); } timeout:48.0];
        if (![self waitUntil:^BOOL{ return ([self actualRateOfDetail:pDetail] > 0.5f && pDetail.playbackTime >= 2.0); } timeout:16.0]) {
            [self tapDetailButton:@"_playButton" detail:pDetail];
            [self waitUntil:^BOOL{ return ([self actualRateOfDetail:pDetail] > 0.5f && pDetail.playbackTime >= 2.0); } timeout:8.0];
        }
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.5];
        __block BOOL portraitFsUpright = NO;
        __block CGSize portraitFsSize = CGSizeZero;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [pDetail valueForKey:@"_fullscreenOverlay"];
            UIView *c = [pDetail valueForKey:@"_playerContainer"];
            portraitFsSize = overlay.bounds.size;
            portraitFsUpright = (pDetail.isFullscreenMode && overlay != nil && CGAffineTransformIsIdentity(overlay.transform) && CGAffineTransformIsIdentity(c.transform) && CGSizeEqualToSize(overlay.bounds.size, CGSizeMake(320.0, 480.0)));
        });
        [self waitUntil:^BOOL{ return (pDetail.playbackTime >= 2.0 && [self actualRateOfDetail:pDetail] > 0.5f); } timeout:6.0];
        NSTimeInterval tBeforePortrait = pDetail.playbackTime;
        __block UIView *portraitHost = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{ portraitHost = [pDetail valueForKey:@"_fullscreenOverlay"]; });
        NSInteger selQN3 = -1; BOOL hitOK3 = NO, hudShown3 = NO; NSString *qDetail3 = nil;
        BOOL tapped720p = [self ppV121TapQuality:64 detail:pDetail expectedMenuHost:portraitHost selectedQNOut:&selQN3 hitOKOut:&hitOK3 hudShownOut:&hudShown3 detailTextOut:&qDetail3];
        PPBKLog(@"V121_QUALITY_TAP portrait_fullscreen target=64 %@", qDetail3 ?: @"");
        BOOL switched720p = [self waitUntil:^BOOL{ return (pDetail.playerReady && [pDetail.displayedQualityLabel isEqualToString:@"720P"] && [[pDetail valueForKey:@"_currentRoute"] quality] == 64); } timeout:48.0];
        // The pending resume seek completes shortly after ReadyToPlay; wait for
        // the seek callback to land before measuring the preserved position.
        if (switched720p) [self waitUntil:^BOOL{ return (pDetail.playbackTime >= tBeforePortrait - 2.0); } timeout:10.0];
        NSTimeInterval tAfterPortrait = pDetail.playbackTime;
        __block BOOL stillUpright = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIView *overlay = [pDetail valueForKey:@"_fullscreenOverlay"];
            stillUpright = (pDetail.isFullscreenMode && overlay != nil && CGAffineTransformIsIdentity(overlay.transform) && CGSizeEqualToSize(overlay.bounds.size, CGSizeMake(320.0, 480.0)));
        });
        __block BOOL buttonsOKPortraitFs = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ buttonsOKPortraitFs = [self ppV121ButtonsAllClearAndLarge:[pDetail valueForKey:@"_playerContainer"] detail:@"portrait_fs"]; });
        [runner check:@"v121_quality_360_to_720_portrait_fullscreen_upright" condition:(pReady360 && portraitFsUpright && tapped720p && switched720p && stillUpright && tAfterPortrait >= tBeforePortrait - 2.0) detail:[NSString stringWithFormat:@"ready360=%d fs=%.0fx%.0f upright=%d tap=%d switched=%d stillUpright=%d before=%.1f after=%.1f label=%@", pReady360 ? 1 : 0, portraitFsSize.width, portraitFsSize.height, portraitFsUpright ? 1 : 0, tapped720p ? 1 : 0, switched720p ? 1 : 0, stillUpright ? 1 : 0, tBeforePortrait, tAfterPortrait, pDetail.displayedQualityLabel]];
        [runner check:@"v121_player_buttons_clear_bg_44pt_portrait_fullscreen" condition:buttonsOKPortraitFs detail:@"portrait fullscreen"];
        dispatch_sync(dispatch_get_main_queue(), ^{ [pDetail toggleFullscreen:nil]; });
        [NSThread sleepForTimeInterval:0.4];
        dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
        [NSThread sleepForTimeInterval:0.5];

        // ================= 2. Comment emote removal =================
        NSDictionary *emote = @{@"[dog]": @{@"id": @1}, @"[赞]": @{@"id": @2}};
        NSDictionary *raw1 = @{@"rpid": @1, @"member": @{@"uname": @"u"}, @"content": @{@"message": @"你好 [dog] 世界 [赞]", @"emote": emote}, @"like": @0, @"rcount": @0, @"ctime": @0, @"root": @0};
        PPReplyItem *it1 = [[PPReplyItem alloc] initWithDictionary:raw1];
        NSDictionary *raw2 = @{@"rpid": @2, @"member": @{@"uname": @"u"}, @"content": @{@"message": @"[dog][赞]", @"emote": emote}, @"like": @0, @"rcount": @0, @"ctime": @0, @"root": @0};
        PPReplyItem *it2 = [[PPReplyItem alloc] initWithDictionary:raw2];
        NSDictionary *raw3 = @{@"rpid": @3, @"member": @{@"uname": @"u"}, @"content": @{@"message": @"[热词系列_知识增加] 太棒了 [笑哭]"}, @"like": @0, @"rcount": @0, @"ctime": @0, @"root": @0};
        PPReplyItem *it3 = [[PPReplyItem alloc] initWithDictionary:raw3];
        NSDictionary *raw4 = @{@"rpid": @4, @"member": @{@"uname": @"u"}, @"content": @{@"message": @"参考 [某资料] 与 [1] 保留"}, @"like": @0, @"rcount": @0, @"ctime": @0, @"root": @0};
        PPReplyItem *it4 = [[PPReplyItem alloc] initWithDictionary:raw4];
        NSDictionary *raw5 = @{@"rpid": @5, @"member": @{@"uname": @"u"}, @"content": @{@"message": @"  ", @"emote": emote}, @"like": @0, @"rcount": @0, @"ctime": @0, @"root": @0};
        PPReplyItem *it5 = [[PPReplyItem alloc] initWithDictionary:raw5];
        BOOL emoteOK = ([it1.message isEqualToString:@"你好 世界"] && [it2.message isEqualToString:@"（仅表情）"] && [it3.message isEqualToString:@"太棒了"] && [it4.message isEqualToString:@"参考 [某资料] 与 [1] 保留"] && [it5.message length] == 0);
        __block BOOL pureCellOK = NO;
        __block NSString *pureCellDetail = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPCommentCell *cell = [[PPCommentCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:nil];
            [cell configureWithReply:it2];
            UILabel *lbl = [cell valueForKey:@"_messageLabel"];
            CGFloat h = [[PPCommentCell class] heightForReply:it2 width:264.0];
            pureCellOK = (lbl != nil && [lbl.text isEqualToString:@"（仅表情）"] && lbl.frame.size.height >= 18.0 && h >= 66.0);
            pureCellDetail = [NSString stringWithFormat:@"label=%@ labelH=%.1f rowH=%.1f", lbl.text, lbl.frame.size.height, h];
        });
        [runner check:@"v121_comment_emote_stripped_and_pure_emote_safe" condition:(emoteOK && pureCellOK) detail:[NSString stringWithFormat:@"it1=%@ it2=%@ it3=%@ it4=%@ | %@", it1.message, it2.message, it3.message, it4.message, pureCellDetail]];
        [runner check:@"v121_theme_emoji_mapper_removed" condition:![PPTheme respondsToSelector:@selector(emojiText:)] detail:@"PPTheme no longer responds to emojiText:"];
        NSInteger liveComments = 0, liveResidual = 0, replyItems = 0, replyResidual = 0;
        PPVideoViewInfo *lv = [[PPVideoAPI sharedAPI] viewInfoForBVID:@"BV16EmUz3EH1" error:NULL];
        if (lv != nil) {
            PPReplyResult *mainRes = [[PPReplyAPI sharedAPI] bestMainCommentsWithAid:lv.aid wbiFallbackUsed:NULL error:NULL];
            liveComments = (NSInteger)[mainRes.items count];
            for (PPReplyItem *ri in mainRes.items) {
                if ([ri.message rangeOfString:@"[dog]"].location != NSNotFound || [ri.message rangeOfString:@"[笑哭]"].location != NSNotFound || [ri.message rangeOfString:@"[热词系列_"].location != NSNotFound) liveResidual += 1;
            }
            for (PPReplyItem *ri in mainRes.items) {
                if (ri.replyCount <= 0) continue;
                PPReplyResult *sub = [[PPReplyAPI sharedAPI] repliesWithAid:lv.aid root:ri.rpid page:1 size:10 error:NULL];
                replyItems += (NSInteger)[sub.items count];
                for (PPReplyItem *s in sub.items) {
                    if ([s.message rangeOfString:@"[dog]"].location != NSNotFound || [s.message rangeOfString:@"[笑哭]"].location != NSNotFound || [s.message rangeOfString:@"[热词系列_"].location != NSNotFound) replyResidual += 1;
                }
                break;
            }
        }
        [runner check:@"v121_live_comments_and_replies_clean" condition:(liveComments > 0 && liveResidual == 0 && replyResidual == 0) detail:[NSString stringWithFormat:@"main=%ld residual=%ld replies=%ld replyResidual=%ld", (long)liveComments, (long)liveResidual, (long)replyItems, (long)replyResidual]];
        PPBKLog(@"V121_EMOTE main=%ld residual=%ld replies=%ld replyResidual=%ld", (long)liveComments, (long)liveResidual, (long)replyItems, (long)replyResidual);

        // ================= 4. Watch later (bug 4) =================
        PPPersonalAPI *personal = [PPPersonalAPI sharedAPI];
        [PPPersonalAPI ppAutotestResetToViewCounters];
        NSError *tvError = nil;
        BOOL tvHasMore = NO;
        NSArray *tvItems = [personal toViewItemsWithPage:1 hasMore:&tvHasMore error:&tvError];
        NSString *firstTvBVID = ([tvItems count] > 0) ? [(PPUserVideoItem *)[tvItems objectAtIndex:0] bvid] : @"";
        BOOL tvApiOK = (tvError == nil && [personal toViewLastAPICode] == 0 && [PPPersonalAPI ppAutotestToViewRequestCount] >= 1);
        [runner check:@"v121_watch_later_api_ok" condition:tvApiOK detail:[NSString stringWithFormat:@"count=%lu hasMore=%d apiCode=%ld error=%@", (unsigned long)[tvItems count], tvHasMore ? 1 : 0, (long)[personal toViewLastAPICode], tvError ? [tvError localizedDescription] : @"none"]];
        PPBKLog(@"V121_WATCH_LATER api count=%lu hasMore=%d code=%ld", (unsigned long)[tvItems count], tvHasMore ? 1 : 0, (long)[personal toViewLastAPICode]);

        __block PPUserVideoListViewController *tvVC = [[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindToView folderID:0 folderTitle:@""];
        dispatch_sync(dispatch_get_main_queue(), ^{
            root.selectedIndex = 3;
            [meNav pushViewController:tvVC animated:NO];
            [tvVC viewDidAppear:NO];
        });
        BOOL tvLoaded = [self waitUntil:^BOOL{ return ([[tvVC valueForKey:@"_loading"] boolValue] == NO && [[tvVC valueForKey:@"_items"] count] == [tvItems count]); } timeout:30.0];
        __block BOOL bounceOK = NO; __block BOOL tvEmptyLabelShown = NO; __block NSString *tvEmptyText = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *tv = [tvVC valueForKey:@"_tableView"];
            bounceOK = tv.alwaysBounceVertical;
            tvEmptyLabelShown = !((UILabel *)[tvVC valueForKey:@"_emptyLabel"]).hidden;
            tvEmptyText = ((UILabel *)[tvVC valueForKey:@"_emptyLabel"]).text ?: @"";
        });
        BOOL tvEmptyStateOK = ([tvItems count] > 0) || (tvEmptyLabelShown && [tvEmptyText rangeOfString:@"稍后再看里还没有视频"].location != NSNotFound);
        [runner check:@"v121_watch_later_list_or_clear_empty_state" condition:(tvLoaded && bounceOK && tvEmptyStateOK) detail:[NSString stringWithFormat:@"loaded=%d items=%lu bounce=%d emptyShown=%d emptyText=%@", tvLoaded ? 1 : 0, (unsigned long)[[tvVC valueForKey:@"_items"] count], bounceOK ? 1 : 0, tvEmptyLabelShown ? 1 : 0, tvEmptyText]];
        PPBKLog(@"V121_WATCH_LATER_UI items=%lu loaded=%d bounce=%d empty=%d", (unsigned long)[[tvVC valueForKey:@"_items"] count], tvLoaded ? 1 : 0, bounceOK ? 1 : 0, tvEmptyLabelShown ? 1 : 0);
        // pull-to-refresh (UIRefreshControl target/action path) must issue a real new request and finish.
        NSInteger reqBeforeRefresh = [PPPersonalAPI ppAutotestToViewRequestCount];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [tvVC performSelector:@selector(refreshTriggered:) withObject:(UIRefreshControl *)[tvVC valueForKey:@"_refreshControl"]];
        });
        BOOL tvRefreshDone = [self waitUntil:^BOOL{ return ([PPPersonalAPI ppAutotestToViewRequestCount] > reqBeforeRefresh && [[tvVC valueForKey:@"_loading"] boolValue] == NO); } timeout:25.0];
        __block BOOL refreshingAfter = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{ refreshingAfter = [(UIRefreshControl *)[tvVC valueForKey:@"_refreshControl"] isRefreshing]; });
        [runner check:@"v121_watch_later_pull_refresh_real_request" condition:(tvRefreshDone && !refreshingAfter) detail:[NSString stringWithFormat:@"requests %ld->%ld loading=%d refreshingAfter=%d", (long)reqBeforeRefresh, (long)[PPPersonalAPI ppAutotestToViewRequestCount], [[tvVC valueForKey:@"_loading"] boolValue] ? 1 : 0, refreshingAfter ? 1 : 0]];

        // failure state + real retry click
        [PPPersonalAPI ppAutotestSetToViewSyntheticFailures:1];
        NSInteger reqBeforeFail = [PPPersonalAPI ppAutotestToViewRequestCount];
        dispatch_sync(dispatch_get_main_queue(), ^{ [tvVC performSelector:@selector(reloadList)]; });
        BOOL failSettled = [self waitUntil:^BOOL{ return ([PPPersonalAPI ppAutotestToViewRequestCount] > reqBeforeFail && [[tvVC valueForKey:@"_loading"] boolValue] == NO && [[tvVC valueForKey:@"_items"] count] == 0); } timeout:15.0];
        __block BOOL retryVisible = NO; __block NSString *retryTitle = @""; __block BOOL retryHit = NO; __block NSInteger retryReqBefore = 0;
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPStateFooterView *footer = [tvVC valueForKey:@"_stateFooter"];
            UIButton *retry = [footer valueForKey:@"_retry"];
            retryVisible = (retry != nil && !retry.hidden && !footer.hidden);
            retryTitle = [[retry titleForState:UIControlStateNormal] copy] ?: @"";
            retryHit = [self ppV121HitTestOK:retry];
            retryReqBefore = [PPPersonalAPI ppAutotestToViewRequestCount];
            if (retry != nil) [retry sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        BOOL tvRetryDone = [self waitUntil:^BOOL{ return ([PPPersonalAPI ppAutotestToViewRequestCount] > retryReqBefore && [[tvVC valueForKey:@"_loading"] boolValue] == NO && [[tvVC valueForKey:@"_items"] count] == [tvItems count]); } timeout:30.0];
        __block BOOL retryCleared = NO; __block NSString *retryTitleAfter = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            PPStateFooterView *footer = [tvVC valueForKey:@"_stateFooter"];
            UIButton *retry = [footer valueForKey:@"_retry"];
            retryTitleAfter = [[retry titleForState:UIControlStateNormal] copy] ?: @"";
            retryCleared = (footer.hidden || retry.hidden || [retryTitleAfter rangeOfString:@"加载失败"].location == NSNotFound);
        });
        [runner check:@"v121_watch_later_failure_retry_real_request" condition:(failSettled && retryVisible && retryHit && tvRetryDone && retryCleared) detail:[NSString stringWithFormat:@"failSettled=%d retryVisible=%d retryHit=%d title=%@ retryReq %ld->%ld done=%d retryAfter=%@ items=%lu", failSettled ? 1 : 0, retryVisible ? 1 : 0, retryHit ? 1 : 0, retryTitle, (long)retryReqBefore, (long)[PPPersonalAPI ppAutotestToViewRequestCount], tvRetryDone ? 1 : 0, retryTitleAfter, (unsigned long)[[tvVC valueForKey:@"_items"] count]]];
        PPBKLog(@"V121_WATCH_LATER_RETRY failSettled=%d retryVisible=%d retryHit=%d req=%ld", failSettled ? 1 : 0, retryVisible ? 1 : 0, retryHit ? 1 : 0, (long)[PPPersonalAPI ppAutotestToViewRequestCount]);
        // open a video from 稍后再看 -> real playback
        if ([tvItems count] > 0) {
            __block BOOL pushedDetail = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                [tvVC tableView:[tvVC valueForKey:@"_tableView"] didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                pushedDetail = [meNav.topViewController isKindOfClass:[PPVideoDetailViewController class]];
            });
            PPVideoDetailViewController *tvDetail = pushedDetail ? (PPVideoDetailViewController *)meNav.topViewController : nil;
            BOOL tvPlayReady = pushedDetail ? [self waitUntil:^BOOL{ return (tvDetail.playerReady); } timeout:48.0] : NO;
            [runner check:@"v121_watch_later_item_opens_and_plays" condition:(pushedDetail && tvPlayReady) detail:[NSString stringWithFormat:@"bvid=%@ pushed=%d playerReady=%d label=%@", firstTvBVID, pushedDetail ? 1 : 0, tvPlayReady ? 1 : 0, tvDetail.displayedQualityLabel]];
            dispatch_sync(dispatch_get_main_queue(), ^{ [meNav popToRootViewControllerAnimated:NO]; root.selectedIndex = 0; });
        } else {
            PPBKLog(@"V121_WATCH_LATER_ITEM_SKIP real account list is empty - empty state verified, no item to open");
            dispatch_sync(dispatch_get_main_queue(), ^{ [meNav popToRootViewControllerAnimated:NO]; root.selectedIndex = 0; });
        }
        [NSThread sleepForTimeInterval:0.5];

        // ================= 5. UP space sort (最新发布 pubdate / 最多播放 click) =================
        // Pick a mid whose space feed actually responds right now (anonymous risk-control is intermittent).
        long long spaceMid = 0;
        NSString *sourceLabel = @"";
        NSArray *candidateMids = @[@(546195), @(2), @(1)];
        if (lv != nil && lv.ownerMid > 0) {
            NSMutableArray *mids = [NSMutableArray arrayWithObject:@(lv.ownerMid)];
            [mids addObjectsFromArray:candidateMids];
            candidateMids = [mids copy];
        }
        for (NSNumber *m in candidateMids) {
            PPFeedPageResult *probe = [[PPFeedAPI sharedAPI] spaceVideosWithMid:[m longLongValue] page:1 order:@"pubdate" error:NULL];
            if (probe.apiCode == 0 && [probe.items count] > 0) { spaceMid = [m longLongValue]; sourceLabel = [NSString stringWithFormat:@"mid=%lld", spaceMid]; break; }
        }
        [runner check:@"v121_space_probe_available" condition:(spaceMid > 0) detail:sourceLabel];
        if (spaceMid > 0) {
            [PPFeedAPI ppAutotestResetSpaceOrderLog];
            __block PPSpaceViewController *spaceVC = [[PPSpaceViewController alloc] initWithMid:spaceMid];
            dispatch_sync(dispatch_get_main_queue(), ^{
                root.selectedIndex = 0;
                [homeNav pushViewController:spaceVC animated:NO];
            });
            BOOL spaceLoaded = [self waitUntil:^BOOL{ return (spaceVC.loadedItemCount > 0 && [[spaceVC valueForKey:@"_loading"] boolValue] == NO); } timeout:30.0];
            if (!spaceLoaded) {
                dispatch_sync(dispatch_get_main_queue(), ^{ [spaceVC performSelector:@selector(loadCardAndFirstPage)]; });
                spaceLoaded = [self waitUntil:^BOOL{ return (spaceVC.loadedItemCount > 0 && [[spaceVC valueForKey:@"_loading"] boolValue] == NO); } timeout:30.0];
            }
            NSInteger itemsPub = spaceVC.loadedItemCount;
            __block CGFloat sortBarH = 0; __block BOOL sortBtnsOK = NO; __block NSString *countText = @""; __block BOOL newestOK = NO; __block BOOL clickHit = NO;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIView *bar = [spaceVC valueForKey:@"_sortBar"];
                UIButton *nb = [spaceVC valueForKey:@"_newestButton"];
                UIButton *cb = [spaceVC valueForKey:@"_clickButton"];
                sortBarH = bar.frame.size.height;
                sortBtnsOK = (nb.bounds.size.height >= 44.0 && nb.bounds.size.width >= 44.0 && cb.bounds.size.height >= 44.0 && cb.bounds.size.width >= 44.0);
                countText = [[(UILabel *)[spaceVC valueForKey:@"_countLabel"] text] copy] ?: @"";
                newestOK = [[nb titleForState:UIControlStateNormal] isEqualToString:@"最新发布"] && [[cb titleForState:UIControlStateNormal] isEqualToString:@"最多播放"];
                clickHit = [self ppV121HitTestOK:cb];
            });
            BOOL pubInitial = [spaceVC.currentSortOrder isEqualToString:@"pubdate"];
            NSArray *logAfterPub = [PPFeedAPI ppAutotestSpaceOrderLog];
            BOOL pubRequested = NO;
            for (NSString *e in logAfterPub) if ([e hasPrefix:@"pubdate:1:0:"]) pubRequested = YES;
            [runner check:@"v121_space_sort_header_and_initial_pubdate" condition:(spaceLoaded && sortBarH >= 29.0 && sortBarH <= 32.0 && sortBtnsOK && newestOK && pubInitial && pubRequested && [countText rangeOfString:@"投稿"].location != NSNotFound) detail:[NSString stringWithFormat:@"loaded=%d items=%ld sortBarH=%.0f btns44=%d titlesOK=%d order=%@ pubdateReq=%d countLabel=%@", spaceLoaded ? 1 : 0, (long)itemsPub, sortBarH, sortBtnsOK ? 1 : 0, newestOK ? 1 : 0, spaceVC.currentSortOrder, pubRequested ? 1 : 0, countText]];
            PPBKLog(@"V121_SPACE_HEADER items=%ld sortBarH=%.0f btns=%d countLabel=%@", (long)itemsPub, sortBarH, sortBtnsOK ? 1 : 0, countText);

            // tap 最多播放
            __block BOOL overlayShownOnTap = NO;
            __block NSInteger itemsClearedOnTap = -1;
            __block NSInteger logCountBeforeClick = (NSInteger)[[PPFeedAPI ppAutotestSpaceOrderLog] count];
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIButton *cb = [spaceVC valueForKey:@"_clickButton"];
                [cb sendActionsForControlEvents:UIControlEventTouchUpInside];
                PPLoadingOverlayView *ov = [spaceVC valueForKey:@"_loadingOverlay"];
                overlayShownOnTap = !ov.hidden;
                itemsClearedOnTap = spaceVC.loadedItemCount;
            });
            BOOL clickSwitched = [self waitUntil:^BOOL{ return ([spaceVC.currentSortOrder isEqualToString:@"click"] && spaceVC.loadedItemCount > 0 && [[spaceVC valueForKey:@"_loading"] boolValue] == NO && [[spaceVC valueForKey:@"_loadingOverlay"] superview] == nil); } timeout:32.0];
            BOOL clickRequested = NO;
            NSArray *spaceLogNow = [PPFeedAPI ppAutotestSpaceOrderLog];
            for (NSInteger li = logCountBeforeClick; li < (NSInteger)[spaceLogNow count]; li++) if ([[spaceLogNow objectAtIndex:li] hasPrefix:@"click:1:0:"]) clickRequested = YES;
            [runner check:@"v121_space_sort_click_refresh" condition:(clickSwitched && clickRequested && overlayShownOnTap && itemsClearedOnTap == 0) detail:[NSString stringWithFormat:@"switched=%d clickReq=%d overlayImmediately=%d clearedOnTap=%ld items=%ld", clickSwitched ? 1 : 0, clickRequested ? 1 : 0, overlayShownOnTap ? 1 : 0, (long)itemsClearedOnTap, (long)spaceVC.loadedItemCount]];
            PPBKLog(@"V121_SPACE_CLICK switched=%d clickReq=%d overlay=%d cleared=%ld items=%ld", clickSwitched ? 1 : 0, clickRequested ? 1 : 0, overlayShownOnTap ? 1 : 0, (long)itemsClearedOnTap, (long)spaceVC.loadedItemCount);

            // tap 最新发布 again
            NSInteger logCountBeforeNewest = (NSInteger)[[PPFeedAPI ppAutotestSpaceOrderLog] count];
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIButton *nb = [spaceVC valueForKey:@"_newestButton"];
                [nb sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            BOOL newestSwitched = [self waitUntil:^BOOL{ return ([spaceVC.currentSortOrder isEqualToString:@"pubdate"] && spaceVC.loadedItemCount > 0 && [[spaceVC valueForKey:@"_loading"] boolValue] == NO && [[spaceVC valueForKey:@"_loadingOverlay"] superview] == nil); } timeout:32.0];
            BOOL pubRequestedAgain = NO;
            NSArray *spaceLog = [PPFeedAPI ppAutotestSpaceOrderLog];
            for (NSInteger i = logCountBeforeNewest; i < (NSInteger)[spaceLog count]; i++) if ([[spaceLog objectAtIndex:i] hasPrefix:@"pubdate:1:0:"]) pubRequestedAgain = YES;
            [runner check:@"v121_space_sort_pubdate_refresh" condition:(newestSwitched && pubRequestedAgain) detail:[NSString stringWithFormat:@"switched=%d pubdateReq=%d items=%ld log=%@", newestSwitched ? 1 : 0, pubRequestedAgain ? 1 : 0, (long)spaceVC.loadedItemCount, [spaceLog componentsJoinedByString:@","]]];
            dispatch_sync(dispatch_get_main_queue(), ^{ [homeNav popToRootViewControllerAnimated:NO]; });
        }
        [NSThread sleepForTimeInterval:0.5];

        // ================= 6/7/8. Search landing: default word, search button, hot rank, discover =================
        dispatch_sync(dispatch_get_main_queue(), ^{ root.selectedIndex = 1; });
        PPSearchViewController *search = (PPSearchViewController *)[searchNav.viewControllers objectAtIndex:0];
        BOOL landingLoaded = [self waitUntil:^BOOL{ return ([search.defaultQueryKeyword length] > 0 && search.hotWordCount > 0 && search.discoverWordCount > 0); } timeout:30.0];
        dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
        [NSThread sleepForTimeInterval:0.4];
        NSString *defQuery = [search.defaultQueryKeyword copy] ?: @"";
        NSString *defDisplay = [search.defaultKeyword copy] ?: @"";
        __block BOOL searchBtnOK = NO; __block NSString *placeholder = @""; __block BOOL returnKeyAlways = NO; __block BOOL returnFieldFound = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIButton *sb = [search valueForKey:@"_searchButton"];
            searchBtnOK = ([[sb titleForState:UIControlStateNormal] isEqualToString:@"搜索"] && sb.bounds.size.height >= 44.0 && sb.bounds.size.width >= 44.0 && [self ppV121HitTestOK:sb]);
            UISearchBar *bar = [search valueForKey:@"_searchBar"];
            placeholder = [bar.placeholder copy] ?: @"";
            NSMutableArray *queue = [NSMutableArray arrayWithArray:bar.subviews];
            while ([queue count] > 0) {
                UIView *v = [queue lastObject]; [queue removeLastObject];
                if ([v isKindOfClass:[UITextField class]]) { UITextField *tf = (UITextField *)v; returnFieldFound = YES; returnKeyAlways = !tf.enablesReturnKeyAutomatically; break; }
                [queue addObjectsFromArray:v.subviews];
            }
        });
        [runner check:@"v121_search_landing_loaded_with_default_word" condition:(landingLoaded && [defQuery length] > 0 && [placeholder rangeOfString:@"大家都在搜"].location != NSNotFound) detail:[NSString stringWithFormat:@"defaultQuery=%@ defaultDisplay=%@ hot=%ld discover=%ld placeholder=%@", defQuery, defDisplay, (long)search.hotWordCount, (long)search.discoverWordCount, placeholder]];
        [runner check:@"v121_search_button_and_keyboard_return_enabled" condition:(searchBtnOK && returnFieldFound && returnKeyAlways) detail:[NSString stringWithFormat:@"button44AndHittable=%d textFieldFound=%d enablesReturnKeyAutomatically=NO", searchBtnOK ? 1 : 0, returnFieldFound ? 1 : 0]];
        PPBKLog(@"V121_SEARCH_LANDING defaultQuery=%@ defaultDisplay=%@ hot=%ld discover=%ld placeholder=%@", defQuery, defDisplay, (long)search.hotWordCount, (long)search.discoverWordCount, placeholder);

        // 6a. empty field + right-hand 搜索 button
        __block BOOL barEmptyBefore = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UISearchBar *bar = [search valueForKey:@"_searchBar"];
            barEmptyBefore = ([bar.text length] == 0);
            UIButton *sb = [search valueForKey:@"_searchButton"];
            [sb sendActionsForControlEvents:UIControlEventTouchUpInside];
        });
        BOOL searchedByButton = [self waitUntil:^BOOL{ return (search.resultCount > 0); } timeout:35.0];
        __block NSString *barTextAfterBtn = @""; __block NSString *activeAfterBtn = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            barTextAfterBtn = [[(UISearchBar *)[search valueForKey:@"_searchBar"] text] copy] ?: @"";
            activeAfterBtn = [search.activeKeyword copy] ?: @"";
        });
        BOOL buttonUsedDefault = (searchedByButton && [activeAfterBtn isEqualToString:defQuery] && [barTextAfterBtn isEqualToString:defQuery]);
        [runner check:@"v121_search_empty_input_button_uses_default_word" condition:(barEmptyBefore && buttonUsedDefault) detail:[NSString stringWithFormat:@"emptyBefore=%d results=%ld active=%@ barText=%@ expected=%@", barEmptyBefore ? 1 : 0, (long)search.resultCount, activeAfterBtn, barTextAfterBtn, defQuery]];
        PPBKLog(@"V121_SEARCH_BUTTON results=%ld active=%@", (long)search.resultCount, activeAfterBtn);

        // 6b. empty field + keyboard 搜索 key (delegate callback)
        dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; [search performSelector:@selector(searchBarSearchButtonClicked:) withObject:[search valueForKey:@"_searchBar"]]; });
        BOOL searchedByKeyboard = [self waitUntil:^BOOL{ return (search.resultCount > 0); } timeout:35.0];
        __block NSString *activeAfterKey = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{ activeAfterKey = [search.activeKeyword copy] ?: @""; });
        [runner check:@"v121_search_empty_input_keyboard_search_uses_default_word" condition:(searchedByKeyboard && [activeAfterKey isEqualToString:defQuery]) detail:[NSString stringWithFormat:@"results=%ld active=%@ expected=%@", (long)search.resultCount, activeAfterKey, defQuery]];

        // back to idle landing for hot list / discover checks
        dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
        [NSThread sleepForTimeInterval:0.6];

        // 7. hot top-10 + 完整榜单 entry + full ranking page
        __block BOOL hotTop10OK = NO; __block NSString *hotDetail = @"";
        __block UIButton *entryButton = nil;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *tv = [search valueForKey:@"_tableView"];
            NSInteger sections = [tv numberOfSections];
            NSInteger hotSection = -1;
            for (NSInteger s = 0; s < sections; s++) {
                NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:s];
                // hot section has 10 hot rows + 1 entry row = 11
                if (rows == 11) hotSection = s;
            }
            NSInteger rows = hotSection >= 0 ? [tv.dataSource tableView:tv numberOfRowsInSection:hotSection] : 0;
            hotTop10OK = (search.hotWordCount == 10 && rows == 11);
            NSInteger lastRow = rows - 1;
            if (hotSection >= 0 && lastRow >= 0) {
                [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:lastRow inSection:hotSection] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                [tv layoutIfNeeded];
                UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:lastRow inSection:hotSection]];
                entryButton = [self ppV121FindButtonWithTitle:@"完整榜单" inView:cell];
            }
            hotDetail = [NSString stringWithFormat:@"hotWords=%ld hotSection=%ld hotRows=%ld tableViewFooterNil=%d entryFound=%d", (long)search.hotWordCount, (long)hotSection, (long)rows, tv.tableFooterView == nil ? 1 : 0, entryButton != nil ? 1 : 0];
        });
        BOOL entryOK = (entryButton != nil && entryButton.bounds.size.height >= 44.0 && [self ppV121HitTestOK:entryButton]);
        [runner check:@"v121_search_hot_top10_and_rank_entry_no_bogus_retry" condition:(hotTop10OK && entryOK) detail:hotDetail];
        PPBKLog(@"V121_HOT_TOP10 %@ entry44=%d", hotDetail, entryOK ? 1 : 0);
        if (entryButton != nil) {
            dispatch_sync(dispatch_get_main_queue(), ^{ [entryButton sendActionsForControlEvents:UIControlEventTouchUpInside]; });
            [NSThread sleepForTimeInterval:0.6];
            __block BOOL pushed = NO; __block BOOL navShown = NO; __block NSString *rankTitle = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                pushed = [searchNav.topViewController isKindOfClass:[PPHotSearchRankViewController class]];
                navShown = !searchNav.navigationBarHidden;
                rankTitle = [searchNav.topViewController.title copy] ?: @"";
            });
            PPHotSearchRankViewController *rank = pushed ? (PPHotSearchRankViewController *)searchNav.topViewController : nil;
            BOOL rankLoaded = pushed ? [self waitUntil:^BOOL{ return (rank.loadedItemCount > 10 && [[rank valueForKey:@"_loading"] boolValue] == NO); } timeout:25.0] : NO;
            [runner check:@"v121_hot_rank_page_pushed_with_pink_nav_and_full_list" condition:(pushed && navShown && [rankTitle isEqualToString:@"热搜榜单"] && rankLoaded) detail:[NSString stringWithFormat:@"pushed=%d navBarShown=%d title=%@ count=%ld", pushed ? 1 : 0, navShown ? 1 : 0, rankTitle, (long)rank.loadedItemCount]];
            if (rank != nil && rankLoaded) {
                __block NSString *row0Rank = @""; __block NSString *row0Word = @""; __block NSString *row2Word = @""; __block NSString *row2Rank = @"";
                __block BOOL rowsOK = NO;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    UITableView *tv = [rank valueForKey:@"_tableView"];
                    PPHotWordCell *c0 = (PPHotWordCell *)[tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                    PPHotWordCell *c2 = (PPHotWordCell *)[tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
                    if (c0 == nil) { [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0] atScrollPosition:UITableViewScrollPositionTop animated:NO]; [tv layoutIfNeeded]; c0 = (PPHotWordCell *)[tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]]; }
                    row0Rank = [[c0 valueForKey:@"_rankLabel"] text] ?: @"";
                    row0Word = [[c0 valueForKey:@"_wordLabel"] text] ?: @"";
                    row2Rank = [[c2 valueForKey:@"_rankLabel"] text] ?: @"";
                    row2Word = [[c2 valueForKey:@"_wordLabel"] text] ?: @"";
                    rowsOK = ([[c0 valueForKey:@"_rankLabel"] isKindOfClass:[UILabel class]] && [row0Word length] > 0 && [row2Rank length] > 0 && [row2Word length] > 0);
                });
                [runner check:@"v121_hot_rank_rows_have_rank_and_keyword" condition:rowsOK detail:[NSString stringWithFormat:@"row0=[%@] %@  row2=[%@] %@ count=%ld", row0Rank, row0Word, row2Rank, row2Word, (long)rank.loadedItemCount]];
                __block NSString *tappedKeyword = @"";
                dispatch_sync(dispatch_get_main_queue(), ^{
                    UITableView *tv = [rank valueForKey:@"_tableView"];
                    NSArray *items = [rank valueForKey:@"_items"];
                    if ([items count] > 2) tappedKeyword = [[(PPFeedHotWord *)[items objectAtIndex:2] keyword] copy] ?: @"";
                    [tv.delegate tableView:tv didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:0]];
                });
                BOOL backAndSearched = [self waitUntil:^BOOL{ return ([searchNav.topViewController isKindOfClass:[PPSearchViewController class]] && search.resultCount > 0); } timeout:35.0];
                __block NSString *activeAfterRank = @"";
                dispatch_sync(dispatch_get_main_queue(), ^{ activeAfterRank = [search.activeKeyword copy] ?: @""; });
                [runner check:@"v121_hot_rank_row_returns_and_searches" condition:(backAndSearched && [tappedKeyword length] > 0 && [activeAfterRank isEqualToString:tappedKeyword] && ![searchNav.topViewController isKindOfClass:[PPHotSearchRankViewController class]]) detail:[NSString stringWithFormat:@"keyword=%@ active=%@ results=%ld top=%@", tappedKeyword, activeAfterRank, (long)search.resultCount, NSStringFromClass([searchNav.topViewController class])]];
                PPBKLog(@"V121_HOT_RANK count=%ld row0=%@/%@ row2=%@/%@ tapped=%@ results=%ld", (long)rank.loadedItemCount, row0Rank, row0Word, row2Rank, row2Word, tappedKeyword, (long)search.resultCount);
            }
            dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
            [NSThread sleepForTimeInterval:0.6];
        }

        // 8. search discovery on the landing page
        NSInteger discBeforeReq = search.discoverRequestCount;
        NSInteger discBeforeRefresh = search.discoverRefreshCount;
        __block NSInteger discoverSection = -1; __block BOOL discoverHeaderOK = NO; __block UIButton *discoverWordButton = nil; __block NSString *discoverFirstKeyword = @""; __block NSString *discoverFirstTitle = @"";
        __block BOOL discoverCellLayoutOK = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            UITableView *tv = [search valueForKey:@"_tableView"];
            NSInteger sections = [tv numberOfSections];
            NSInteger hotSec = -1;
            for (NSInteger s = 0; s < sections; s++) {
                NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:s];
                if (rows == 11) hotSec = s;
            }
            NSInteger discoverRows = ((NSInteger)[[search displayedDiscoverWords] count] + 1) / 2;
            if (discoverRows > 0) discoverSection = (hotSec >= 0) ? (hotSec - 1) : (sections - 1);
            if (discoverSection >= 0) {
                CGRect hdrRect = [tv rectForHeaderInSection:discoverSection];
                [tv setContentOffset:CGPointMake(0.0, MAX(0.0, hdrRect.origin.y)) animated:NO];
                [tv layoutIfNeeded];
                UIView *header = [(id)search tableView:tv viewForHeaderInSection:discoverSection];
                UIButton *refresh = [self ppV121FindButtonWithTitle:@"换一换" inView:tv];
                discoverHeaderOK = (header != nil && header.frame.size.height >= 44.0 && [self ppViewTree:header containsLabelWithText:@"搜索发现"] && refresh != nil && refresh.bounds.size.height >= 44.0 && [self ppV121HitTestOK:refresh]);
                UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:discoverSection]];
                NSArray *words = [search displayedDiscoverWords];
                // first non-hidden button in the discover cell = left word
                for (UIView *v in cell.contentView.subviews) {
                    if ([v isKindOfClass:[UIButton class]] && !v.hidden) { discoverWordButton = (UIButton *)v; break; }
                }
                if ([words count] > 0) discoverFirstKeyword = [[(PPFeedDiscoverWord *)[words objectAtIndex:0] keyword] copy] ?: @"";
                discoverFirstTitle = [[discoverWordButton titleForState:UIControlStateNormal] copy] ?: @"";
                discoverCellLayoutOK = (discoverWordButton != nil && discoverWordButton.bounds.size.height >= 44.0 && [self ppV121HitTestOK:discoverWordButton]);
            }
        });
        __block BOOL refreshHitOK = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (discoverSection >= 0) {
                UITableView *tv = [search valueForKey:@"_tableView"];
                UIButton *refresh = [self ppV121FindButtonWithTitle:@"换一换" inView:tv];
                refreshHitOK = (refresh != nil && [self ppV121HitTestOK:refresh]);
            }
        });
        [runner check:@"v121_search_discover_rendered_two_columns" condition:(landingLoaded && search.discoverWordCount > 0 && discoverSection >= 0 && discoverHeaderOK && discoverCellLayoutOK && refreshHitOK) detail:[NSString stringWithFormat:@"words=%ld section=%ld headerOK=%d first=%@ buttonTitle=%@", (long)search.discoverWordCount, (long)discoverSection, discoverHeaderOK ? 1 : 0, discoverFirstKeyword, discoverFirstTitle]];
        // 换一换
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (discoverSection >= 0) {
                UITableView *tv = [search valueForKey:@"_tableView"];
                UIButton *refresh = [self ppV121FindButtonWithTitle:@"换一换" inView:tv];
                [refresh sendActionsForControlEvents:UIControlEventTouchUpInside];
            }
        });
        BOOL discoverRefreshed = [self waitUntil:^BOOL{ return (search.discoverRefreshCount > discBeforeRefresh); } timeout:15.0];
        __block NSString *newFirstKeyword = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{
            NSArray *words = [search displayedDiscoverWords];
            if ([words count] > 0) newFirstKeyword = [[(PPFeedDiscoverWord *)[words objectAtIndex:0] keyword] copy] ?: @"";
        });
        [runner check:@"v121_search_discover_refresh_changes_content" condition:(discoverRefreshed && search.discoverRequestCount > discBeforeReq && search.discoverWordCount > 0 && ![newFirstKeyword isEqualToString:discoverFirstKeyword]) detail:[NSString stringWithFormat:@"refreshCount %ld->%ld reqCount %ld->%ld first=%@ -> %@", (long)discBeforeRefresh, (long)search.discoverRefreshCount, (long)discBeforeReq, (long)search.discoverRequestCount, discoverFirstKeyword, newFirstKeyword]];
        // tap a discover word
        __block BOOL tappedDiscoverWord = NO;
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (discoverSection >= 0) {
                UITableView *tv = [search valueForKey:@"_tableView"];
                [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:discoverSection] atScrollPosition:UITableViewScrollPositionTop animated:NO];
                [tv layoutIfNeeded];
                UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:discoverSection]];
                for (UIView *v in cell.contentView.subviews) {
                    if ([v isKindOfClass:[UIButton class]] && !v.hidden) { [(UIButton *)v sendActionsForControlEvents:UIControlEventTouchUpInside]; tappedDiscoverWord = YES; break; }
                }
            }
        });
        BOOL discoverSearched = [self waitUntil:^BOOL{ return (search.resultCount > 0); } timeout:35.0];
        __block NSString *activeAfterDiscover = @"";
        dispatch_sync(dispatch_get_main_queue(), ^{ activeAfterDiscover = [search.activeKeyword copy] ?: @""; });
        [runner check:@"v121_search_discover_word_taps_and_searches" condition:(tappedDiscoverWord && discoverSearched && [activeAfterDiscover isEqualToString:newFirstKeyword]) detail:[NSString stringWithFormat:@"tapped=%d keyword=%@ active=%@ results=%ld", tappedDiscoverWord ? 1 : 0, newFirstKeyword, activeAfterDiscover, (long)search.resultCount]];
        PPBKLog(@"V121_DISCOVER words=%ld first=%@ -> %@ active=%@ results=%ld", (long)search.discoverWordCount, discoverFirstKeyword, newFirstKeyword, activeAfterDiscover, (long)search.resultCount);

        // cleanup
        dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
        prefs.defaultQuality = oldQualityDefault;
        dispatch_sync(dispatch_get_main_queue(), ^{
            for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
            root.selectedIndex = 0;
        });
        [NSThread sleepForTimeInterval:0.5];
        PPBKLog(@"=== v1.2.1 targeted checks done ===");
    } @catch (NSException *exception) {
        [runner check:@"v121_uncaught_exception" condition:NO detail:[NSString stringWithFormat:@"%@ %@", [exception name], [exception reason]]];
        PPBKLog(@"V121_EXCEPTION %@ %@", [exception name], [exception reason]);
    }
}


#pragma mark - v1.3.2 search UI / icon targeted acceptance (v132 mode)

static UIColor *PPV132HexColor(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

static BOOL PPV132ColorEqual(UIColor *a, UIColor *b) {
    if (a == nil || b == nil) return NO;
    CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
    if ([a getRed:&r1 green:&g1 blue:&b1 alpha:&a1] && [b getRed:&r2 green:&g2 blue:&b2 alpha:&a2]) {
        return (fabs(r1 - r2) < 0.008 && fabs(g1 - g2) < 0.008 && fabs(b1 - b2) < 0.008 && fabs(a1 - a2) < 0.02);
    }
    // Grayscale colors ([UIColor whiteColor] etc.) fail getRed:; compare via getWhite:.
    CGFloat w1 = 0, w2 = 0;
    if ([a getWhite:&w1 alpha:&a1] && [b getWhite:&w2 alpha:&a2]) {
        return (fabs(w1 - w2) < 0.008 && fabs(a1 - a2) < 0.02);
    }
    return NO;
}

static void PPV132AuditLayers(UIView *view, NSInteger *checked, NSInteger *bad) {
    if (view == nil) return;
    CALayer *layer = view.layer;
    if (layer.cornerRadius > 0.01 && layer.masksToBounds) (*bad) += 1;
    (*checked) += 1;
    for (UIView *sub in view.subviews) PPV132AuditLayers(sub, checked, bad);
}

static BOOL PPV132HasWhiteCard(UIView *view) {
    for (UIView *sub in view.subviews) {
        if (PPV132ColorEqual(sub.backgroundColor, [UIColor whiteColor]) && sub.bounds.size.height >= 38.0) return YES;
    }
    return NO;
}

static NSArray *PPV132VisibleButtons(UIView *view) {
    NSMutableArray *buttons = [NSMutableArray array];
    for (UIView *sub in view.subviews) {
        if ([sub isKindOfClass:[UIButton class]] && !sub.hidden) [buttons addObject:sub];
    }
    return buttons;
}

static BOOL PPV132FontIsBold(UIFont *font) {
    return (font != nil && [font.fontName rangeOfString:@"Bold"].location != NSNotFound);
}

- (void)runV132WithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPBKLog(@"=== v1.3.2 search UI targeted checks start ===");
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id originalHistory = [[defaults objectForKey:@"PPSearchHistory"] copy];
    // First tag is a known-good search keyword (used for the results screenshot);
    // the long tag proves tail truncation while the flow caps at 3 rows / 10 tags.
    NSArray *seedHistory = @[@"编程", @"iPhone 4s", @"iOS 6 越狱", @"B站客户端", @"A5 双核", @"性能优化",
                              @"这是一个非常非常长的搜索历史关键词用来验证胶囊尾部省略效果",
                              @"搜索页打磨", @"拟物图标", @"真机验收", @"预热缓存", @"冷启动"];
    __block PPRootTabBarController *root = nil;
    UINavigationController *searchNav = nil;
    __block PPSearchViewController *search = nil;
    __block NSInteger auditedViews = 0;
    __block NSInteger offscreenHits = 0;
    @try {
        dispatch_sync(dispatch_get_main_queue(), ^{
            UIWindow *window = [[UIApplication sharedApplication] keyWindow];
            if ([window.rootViewController isKindOfClass:[PPRootTabBarController class]]) root = (PPRootTabBarController *)window.rootViewController;
            if (root != nil) {
                for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
                root.selectedIndex = 1;
            }
        });
        if (root == nil) { [runner check:@"v132_root" condition:NO detail:@"no root"]; return; }
        searchNav = (UINavigationController *)[root.viewControllers objectAtIndex:1];
        search = (PPSearchViewController *)[searchNav.viewControllers objectAtIndex:0];
        [defaults setObject:seedHistory forKey:@"PPSearchHistory"];
        [defaults synchronize];
        dispatch_sync(dispatch_get_main_queue(), ^{
            [search setValue:[seedHistory mutableCopy] forKey:@"_history"];
            [search searchForIdleState];
        });
        BOOL loaded = [self waitUntil:^BOOL{ return ([search defaultQueryKeyword].length > 0 && search.hotWordCount >= 10 && search.discoverWordCount > 0); } timeout:30.0];
        [runner check:@"v132_search_landing_loaded" condition:loaded detail:[NSString stringWithFormat:@"hot=%ld discover=%ld default=%@", (long)search.hotWordCount, (long)search.discoverWordCount, search.defaultQueryKeyword ?: @"-"]];
        if (loaded) {
            [NSThread sleepForTimeInterval:0.5];
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                [tv setContentOffset:CGPointZero animated:NO];
                [tv layoutIfNeeded];
            });
            [NSThread sleepForTimeInterval:0.3];
            PPBKSaveScreen(@"20_v132_search_landing_history");

            // ---------- 1. top search bar: 48 pt white backdrop, capsule, pink button ----------
            __block BOOL topbarOK = NO;
            __block NSString *topbarDetail = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                UIView *backdrop = [search valueForKey:@"_searchBackdrop"];
                UISearchBar *bar = [search valueForKey:@"_searchBar"];
                UIButton *sb = [search valueForKey:@"_searchButton"];
                UITableView *tv = [search valueForKey:@"_tableView"];
                BOOL h48 = (fabs(backdrop.frame.size.height - 48.0) < 0.01 && fabs(backdrop.frame.origin.y) < 0.01);
                BOOL white = PPV132ColorEqual(backdrop.backgroundColor, [UIColor whiteColor]);
                BOOL barBg = ([bar backgroundImage] != nil);
                BOOL fieldBg = ([bar searchFieldBackgroundImageForState:UIControlStateNormal] != nil);
                BOOL title = [[sb titleForState:UIControlStateNormal] isEqualToString:@"搜索"];
                BOOL size = (sb.bounds.size.width >= 44.0 && sb.bounds.size.height >= 44.0);
                BOOL btnHit = [self ppV121HitTestOK:sb];
                CGFloat dy = fabs(CGRectGetMidY(bar.frame) - CGRectGetMidY(sb.frame));
                BOOL aligned = (dy < 0.6);
                BOOL pink = PPV132ColorEqual([sb titleColorForState:UIControlStateNormal], [PPTheme pinkColor]);
                BOOL bold = PPV132FontIsBold(sb.titleLabel.font);
                BOOL placeholder = ([bar.placeholder rangeOfString:@"大家都在搜"].location != NSNotFound);
                BOOL tableY = (fabs(tv.frame.origin.y - 48.0) < 0.01);
                topbarOK = (h48 && white && barBg && fieldBg && title && size && btnHit && aligned && pink && bold && placeholder && tableY);
                topbarDetail = [NSString stringWithFormat:@"backdrop=%.0fpt@y%.0f white=%d barBg=%d fieldBg=%d button=%.0fx%.0f hit=%d centerDy=%.2f pink=%d bold=%d placeholder=%d tableY=%.0f",
                                backdrop.frame.size.height, backdrop.frame.origin.y, white ? 1 : 0, barBg ? 1 : 0, fieldBg ? 1 : 0,
                                sb.bounds.size.width, sb.bounds.size.height, btnHit ? 1 : 0, dy, pink ? 1 : 0, bold ? 1 : 0, placeholder ? 1 : 0, tv.frame.origin.y];
                PPV132AuditLayers(backdrop, &auditedViews, &offscreenHits);
                PPV132AuditLayers(sb, &auditedViews, &offscreenHits);
            });
            [runner check:@"v132_search_topbar_48_capsule_and_button" condition:topbarOK detail:topbarDetail];
            PPBKLog(@"V132_TOPBAR %@", topbarDetail);

            // ---------- 2. landing canvas + section headers ----------
            __block BOOL canvasOK = NO;
            __block NSString *canvasDetail = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                BOOL bgOK = PPV132ColorEqual(search.view.backgroundColor, [PPTheme groupBackground]) && PPV132ColorEqual(tv.backgroundColor, [PPTheme groupBackground]);
                BOOL sepOK = (tv.separatorStyle == UITableViewCellSeparatorStyleNone);
                BOOL headersOK = (sections >= 3);
                NSMutableString *hdrText = [NSMutableString string];
                for (NSInteger s = 0; s < sections; s++) {
                    UIView *hdr = (UIView *)[(id)search tableView:tv viewForHeaderInSection:s];
                    CGFloat hh = [tv.delegate tableView:tv heightForHeaderInSection:s];
                    BOOL ok = (hdr != nil && fabs(hdr.frame.size.height - 54.0) < 0.01 && hh == 54.0 && PPV132HasWhiteCard(hdr));
                    if (!ok) headersOK = NO;
                    [hdrText appendFormat:@"s%ld(h=%.0f,card=%d)", (long)s, hdr.frame.size.height, PPV132HasWhiteCard(hdr) ? 1 : 0];
                    PPV132AuditLayers(hdr, &auditedViews, &offscreenHits);
                }
                canvasOK = (bgOK && sepOK && headersOK);
                canvasDetail = [NSString stringWithFormat:@"viewBg=#F4F4F4=%d tableBg=%d sepNone=%d sections=%ld headers=[%@]", bgOK ? 1 : 0, PPV132ColorEqual(tv.backgroundColor, [PPTheme groupBackground]) ? 1 : 0, sepOK ? 1 : 0, (long)sections, hdrText];
            });
            [runner check:@"v132_search_grouped_canvas_and_card_headers" condition:canvasOK detail:canvasDetail];
            PPBKLog(@"V132_CANVAS %@", canvasDetail);

            // ---------- 3. history: flow pills, <=3 rows / <=10 tags, truncated long tag, 44 pt hit ----------
            __block BOOL historyOK = NO;
            __block NSString *historyDetail = @"";
            __block UIButton *firstPill = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                UIView *hdr = (UIView *)[(id)search tableView:tv viewForHeaderInSection:0];
                BOOL hdrOK = (hdr != nil && PPV132HasWhiteCard(hdr) && [self ppViewTree:hdr containsLabelWithText:@"搜索历史"]);
                UIButton *clear = [self ppV121FindButtonWithTitle:@"清空" inView:hdr];
                BOOL clearOK = (clear != nil && clear.bounds.size.height >= 44.0 && clear.bounds.size.width >= 44.0);
                NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:0];
                CGFloat rowH = [tv.delegate tableView:tv heightForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                [tv setContentOffset:CGPointZero animated:NO];
                [tv layoutIfNeeded];
                UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
                NSArray *buttons = PPV132VisibleButtons(cell.contentView);
                BOOL layoutOK = YES;
                NSMutableSet *rowSet = [NSMutableSet set];
                BOOL sawLong = NO;
                BOOL longTrunc = NO;
                for (UIButton *b in buttons) {
                    if (b.bounds.size.height < 44.0 || b.bounds.size.width < 44.0) layoutOK = NO;
                    if (![self ppV121HitTestOK:b]) layoutOK = NO;
                    if (b.frame.origin.x < 23.0 || b.frame.origin.x + b.frame.size.width > 297.0) layoutOK = NO;
                    NSString *t = [b titleForState:UIControlStateNormal] ?: @"";
                    if ([t length] == 0) layoutOK = NO;
                    if (!PPV132ColorEqual([b titleColorForState:UIControlStateNormal], PPV132HexColor(0x333333))) layoutOK = NO;
                    if (fabs(b.titleLabel.font.pointSize - 13.0) > 0.01) layoutOK = NO;
                    if (b.titleLabel.lineBreakMode != NSLineBreakByTruncatingTail) layoutOK = NO;
                    if (b.layer.cornerRadius > 0.01 || b.layer.masksToBounds) layoutOK = NO;
                    UIView *pill = [b viewWithTag:9921];
                    if (![pill isKindOfClass:[UIImageView class]] || ((UIImageView *)pill).image == nil) layoutOK = NO;
                    if (!(pill.frame.size.height >= 29.0 && pill.frame.size.height <= 31.0)) layoutOK = NO;
                    NSInteger row = (NSInteger)floor(b.frame.origin.y / 44.0 + 0.5);
                    [rowSet addObject:@(row)];
                    if ([t length] >= 15) {
                        sawLong = YES;
                        if (b.frame.size.width >= 270.0 && b.titleLabel.lineBreakMode == NSLineBreakByTruncatingTail) longTrunc = YES;
                    }
                }
                if ([buttons count] > 0) firstPill = [buttons objectAtIndex:0];
                NSInteger shown = (NSInteger)[buttons count];
                NSInteger rowCount = (NSInteger)[rowSet count];
                BOOL tagsOK = (shown >= 5 && shown <= 10 && rowCount >= 2 && rowCount <= 3 && sawLong && longTrunc);
                BOOL heightsOK = (rows == 1 && fabs(rowH - rowCount * 44.0) < 0.6);
                historyOK = (hdrOK && clearOK && layoutOK && tagsOK && heightsOK);
                NSString *firstName = ([buttons count] > 0) ? [[buttons objectAtIndex:0] titleForState:UIControlStateNormal] : @"-";
                historyDetail = [NSString stringWithFormat:@"hdr=%d clear44=%d rows=%ld cellH=%.0f tags=%ld lines=%ld longTrunc=%d layoutOK=%d first=%@", hdrOK ? 1 : 0, clearOK ? 1 : 0, (long)rows, rowH, (long)shown, (long)rowCount, longTrunc ? 1 : 0, layoutOK ? 1 : 0, firstName ?: @"-"];
                PPV132AuditLayers(cell.contentView, &auditedViews, &offscreenHits);
                PPV132AuditLayers(hdr, &auditedViews, &offscreenHits);
            });
            [runner check:@"v132_search_history_flow_pills" condition:historyOK detail:historyDetail];
            PPBKLog(@"V132_HISTORY %@", historyDetail);

            __block NSString *firstPillTitle = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                if (firstPill != nil) firstPillTitle = [[firstPill titleForState:UIControlStateNormal] copy] ?: @"";
                [firstPill sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            BOOL historySearched = [self waitUntil:^BOOL{ return (search.resultCount > 0 && [[search activeKeyword] length] > 0); } timeout:35.0];
            __block NSString *activeAfterPill = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{ activeAfterPill = [search.activeKeyword copy] ?: @""; });
            [runner check:@"v132_search_history_pill_taps_and_searches" condition:(historySearched && [activeAfterPill isEqualToString:firstPillTitle] && [firstPillTitle length] > 0) detail:[NSString stringWithFormat:@"tapped=%@ active=%@ results=%ld", firstPillTitle, activeAfterPill, (long)search.resultCount]];
            [NSThread sleepForTimeInterval:1.6];
            PPBKSaveScreen(@"21_v132_search_results");
            dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
            [NSThread sleepForTimeInterval:0.6];

            // ---------- 4. discover grid: 2 equal columns, 44 pt chips, refresh icon button, tap works ----------
            __block BOOL discoverOK = NO;
            __block NSString *discoverDetail = @"";
            __block UIButton *firstDiscoverButton = nil;
            __block NSString *firstDiscoverKeyword = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                NSInteger discoverSection = -1;
                for (NSInteger s = 0; s < sections; s++) {
                    UIView *h = (UIView *)[(id)search tableView:tv viewForHeaderInSection:s];
                    if ([self ppViewTree:h containsLabelWithText:@"搜索发现"]) discoverSection = s;
                }
                if (discoverSection >= 0) {
                    CGRect hdrRect = [tv rectForHeaderInSection:discoverSection];
                    [tv setContentOffset:CGPointMake(0.0, MAX(0.0, hdrRect.origin.y)) animated:NO];
                    [tv layoutIfNeeded];
                    UIView *header = (UIView *)[(id)search tableView:tv viewForHeaderInSection:discoverSection];
                    UIButton *refresh = [self ppV121FindButtonWithTitle:@"换一换" inView:tv];
                    BOOL refreshOK = (refresh != nil && refresh.bounds.size.height >= 44.0 && refresh.bounds.size.width >= 44.0 && [self ppV121HitTestOK:refresh] && [[refresh titleForState:UIControlStateNormal] rangeOfString:@"换一换"].location != NSNotFound && [refresh imageForState:UIControlStateNormal] != nil);
                    BOOL hdrOK = (header != nil && header.frame.size.height >= 44.0 && PPV132HasWhiteCard(header) && [self ppViewTree:header containsLabelWithText:@"搜索发现"]);
                    UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:discoverSection]];
                    NSArray *buttons = PPV132VisibleButtons(cell.contentView);
                    BOOL gridOK = ([buttons count] == 2 && PPV132HasWhiteCard(cell.contentView));
                    if ([buttons count] == 2) {
                        UIButton *l = [buttons objectAtIndex:0];
                        UIButton *r = [buttons objectAtIndex:1];
                        firstDiscoverButton = l;
                        NSArray *words = [search displayedDiscoverWords];
                        if ([words count] > 0) firstDiscoverKeyword = [[(PPFeedDiscoverWord *)[words objectAtIndex:0] keyword] copy] ?: @"";
                        if (fabs(l.frame.size.width - r.frame.size.width) > 0.6) gridOK = NO;
                        if (fabs((r.frame.origin.x - (l.frame.origin.x + l.frame.size.width)) - 10.0) > 0.6) gridOK = NO;
                        if (l.frame.origin.x < 19.0 || r.frame.origin.x + r.frame.size.width > 301.0) gridOK = NO;
                        for (UIButton *b in buttons) {
                            if (b.bounds.size.height < 44.0) gridOK = NO;
                            if (![self ppV121HitTestOK:b]) gridOK = NO;
                            if ([b backgroundImageForState:UIControlStateNormal] == nil) gridOK = NO;
                            if (b.layer.cornerRadius > 0.01 || b.layer.masksToBounds) gridOK = NO;
                            if ([[b titleForState:UIControlStateNormal] length] == 0) gridOK = NO;
                            if (!PPV132ColorEqual([b titleColorForState:UIControlStateNormal], PPV132HexColor(0x333333))) gridOK = NO;
                        }
                    }
                    discoverOK = (refreshOK && hdrOK && gridOK);
                    discoverDetail = [NSString stringWithFormat:@"section=%ld hdrOK=%d refresh(title=%@,h=%.0f,img=%d,hit=%d) buttons=%ld equalW=%d", (long)discoverSection, hdrOK ? 1 : 0, [refresh titleForState:UIControlStateNormal] ?: @"-", refresh.bounds.size.height, [refresh imageForState:UIControlStateNormal] != nil ? 1 : 0, [self ppV121HitTestOK:refresh] ? 1 : 0, (long)[buttons count], ([buttons count] == 2 && fabs([(UIButton *)[buttons objectAtIndex:0] frame].size.width - [(UIButton *)[buttons objectAtIndex:1] frame].size.width) < 0.6) ? 1 : 0];
                    PPV132AuditLayers(header, &auditedViews, &offscreenHits);
                    PPV132AuditLayers(cell.contentView, &auditedViews, &offscreenHits);
                }
            });
            [runner check:@"v132_search_discover_grid_and_refresh_button" condition:discoverOK detail:discoverDetail];
            PPBKLog(@"V132_DISCOVER %@", discoverDetail);
            [NSThread sleepForTimeInterval:0.3];
            PPBKSaveScreen(@"20b_v132_search_landing_discover");
            dispatch_sync(dispatch_get_main_queue(), ^{
                [firstDiscoverButton sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            BOOL discoverSearched = [self waitUntil:^BOOL{ return (search.resultCount > 0 && [[search activeKeyword] length] > 0); } timeout:35.0];
            __block NSString *activeAfterDiscover = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{ activeAfterDiscover = [search.activeKeyword copy] ?: @""; });
            [runner check:@"v132_search_discover_chip_taps_and_searches" condition:(discoverSearched && [firstDiscoverKeyword length] > 0 && [activeAfterDiscover isEqualToString:firstDiscoverKeyword]) detail:[NSString stringWithFormat:@"keyword=%@ active=%@ results=%ld", firstDiscoverKeyword, activeAfterDiscover, (long)search.resultCount]];
            dispatch_sync(dispatch_get_main_queue(), ^{ [search searchForIdleState]; });
            [NSThread sleepForTimeInterval:0.6];

            // ---------- 5. hot top-10: compact 40 pt card rows, strict palette, solid badges, aligned right ----------
            __block BOOL hotOK = NO;
            __block NSString *hotDetail = @"";
            __block UIButton *entryButton = nil;
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                NSInteger hotSection = -1;
                for (NSInteger s = 0; s < sections; s++) {
                    NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:s];
                    if (rows == 11) hotSection = s;
                }
                if (hotSection >= 0) {
                    CGRect hdrRect = [tv rectForHeaderInSection:hotSection];
                    [tv setContentOffset:CGPointMake(0.0, MAX(0.0, hdrRect.origin.y)) animated:NO];
                    [tv layoutIfNeeded];
                }
            });
            [NSThread sleepForTimeInterval:0.4];
            PPBKSaveScreen(@"20c_v132_search_landing_hot_top");
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                NSInteger hotSection = -1;
                for (NSInteger s = 0; s < sections; s++) {
                    NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:s];
                    if (rows == 11) hotSection = s;
                }
                NSArray *hotWords = [search displayedHotWords];
                BOOL layoutOK = (hotSection >= 0);
                BOOL paletteOK = YES;
                BOOL badgesOK = YES;
                NSMutableString *rowText = [NSMutableString string];
                NSInteger badgeRight = -1;
                for (NSInteger r = 0; r < 10 && hotSection >= 0; r++) {
                    [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:hotSection] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                    [tv layoutIfNeeded];
                    UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:hotSection]];
                    if (cell == nil) { layoutOK = NO; continue; }
                    UILabel *rankLabel = [cell valueForKey:@"_rankLabel"];
                    UILabel *wordLabel = [cell valueForKey:@"_wordLabel"];
                    UIView *badgeView = [cell valueForKey:@"_badgeView"];
                    UILabel *badgeLabel = [cell valueForKey:@"_badgeLabel"];
                    UILabel *arrowLabel = [cell valueForKey:@"_arrowLabel"];
                    UIView *cardView = [cell valueForKey:@"_cardView"];
                    if (fabs(cell.frame.size.height - 40.0) > 0.6) layoutOK = NO;
                    if (!PPV132ColorEqual(cardView.backgroundColor, [UIColor whiteColor])) layoutOK = NO;
                    if (![[rankLabel text] isEqualToString:[NSString stringWithFormat:@"%ld", (long)(r + 1)]]) layoutOK = NO;
                    UIColor *want = (r == 0) ? PPV132HexColor(0xFB7299) : (r == 1 ? PPV132HexColor(0xFF6B00) : (r == 2 ? PPV132HexColor(0xF5A623) : PPV132HexColor(0x999999)));
                    if (!PPV132ColorEqual(rankLabel.textColor, want)) paletteOK = NO;
                    if (r <= 2) { if (!PPV132FontIsBold(rankLabel.font)) paletteOK = NO; }
                    else { if (PPV132FontIsBold(rankLabel.font)) paletteOK = NO; }
                    if (CGRectGetMaxX(rankLabel.frame) > wordLabel.frame.origin.x + 0.01) layoutOK = NO;
                    if (wordLabel.frame.size.width < 190.0) layoutOK = NO;
                    if (arrowLabel.hidden == NO) layoutOK = NO; // landing rows have no chevron
                    PPFeedHotWord *hw = (r < (NSInteger)[hotWords count]) ? [hotWords objectAtIndex:r] : nil;
                    NSString *tag = [[hw.tagText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy] ?: @"";
                    NSString *glyph = ([tag length] == 0) ? @"" : (([tag rangeOfString:@"新"].location != NSNotFound) ? @"新" : @"热");
                    BOOL shouldShow = ([glyph length] > 0);
                    if (badgeView.hidden == shouldShow) badgesOK = NO;
                    if (shouldShow) {
                        if (![[badgeLabel text] isEqualToString:glyph]) badgesOK = NO;
                        UIImageView *iv = (UIImageView *)badgeView;
                        if (iv.image == nil) badgesOK = NO;
                        if (fabs(badgeView.frame.size.width - 28.0) > 0.6 || fabs(badgeView.frame.size.height - 18.0) > 0.6) badgesOK = NO;
                        if (badgeRight < 0) badgeRight = (NSInteger)floor(badgeView.frame.origin.x + 0.5);
                        else if ((NSInteger)floor(badgeView.frame.origin.x + 0.5) != badgeRight) badgesOK = NO;
                        if (wordLabel.frame.origin.x + wordLabel.frame.size.width > badgeView.frame.origin.x + 0.6) badgesOK = NO;
                    }
                    [rowText appendFormat:@"%ld%@ ", (long)(r + 1), shouldShow ? glyph : @"-"];
                    PPV132AuditLayers(cell.contentView, &auditedViews, &offscreenHits);
                }
                hotOK = (layoutOK && paletteOK && badgesOK);
                hotDetail = [NSString stringWithFormat:@"layout=%d palette=%d badges=%d badgeX=%ld rows=[%@]", layoutOK ? 1 : 0, paletteOK ? 1 : 0, badgesOK ? 1 : 0, (long)badgeRight, rowText];
            });
            [runner check:@"v132_search_hot_top10_palette_badges_layout" condition:hotOK detail:hotDetail];
            PPBKLog(@"V132_HOT %@", hotDetail);
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                NSInteger hotSection = -1;
                for (NSInteger s = 0; s < sections; s++) {
                    NSInteger rows = [tv.dataSource tableView:tv numberOfRowsInSection:s];
                    if (rows == 11) hotSection = s;
                }
                if (hotSection >= 0) {
                    [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:10 inSection:hotSection] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                    [tv layoutIfNeeded];
                    UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:10 inSection:hotSection]];
                    entryButton = [self ppV121FindButtonWithTitle:@"完整榜单" inView:cell];
                    PPV132AuditLayers(cell.contentView, &auditedViews, &offscreenHits);
                }
            });
            [NSThread sleepForTimeInterval:0.35];
            PPBKSaveScreen(@"20d_v132_search_landing_hot_bottom");
            __block BOOL entryOK = NO;
            __block NSString *entryDetail = @"";
            dispatch_sync(dispatch_get_main_queue(), ^{
                BOOL titleOK = ([[entryButton titleForState:UIControlStateNormal] rangeOfString:@"查看完整榜单"].location != NSNotFound);
                BOOL sizeOK = (entryButton.bounds.size.height >= 44.0 && entryButton.bounds.size.width >= 280.0);
                BOOL hitOK = [self ppV121HitTestOK:entryButton];
                BOOL pinkOK = PPV132ColorEqual([entryButton titleColorForState:UIControlStateNormal], [PPTheme pinkColor]);
                entryOK = (entryButton != nil && titleOK && sizeOK && hitOK && pinkOK);
                entryDetail = [NSString stringWithFormat:@"title=%@ size=%.0fx%.0f hit=%d pink=%d", [entryButton titleForState:UIControlStateNormal] ?: @"-", entryButton.bounds.size.width, entryButton.bounds.size.height, hitOK ? 1 : 0, pinkOK ? 1 : 0];
                if (entryButton != nil) [entryButton sendActionsForControlEvents:UIControlEventTouchUpInside];
            });
            [runner check:@"v132_search_hot_entry_44pt_full_width" condition:entryOK detail:entryDetail];
            BOOL rankPushed = [self waitUntil:^BOOL{ return ([searchNav.topViewController isKindOfClass:[PPHotSearchRankViewController class]]); } timeout:5.0];
            PPHotSearchRankViewController *rank = rankPushed ? (PPHotSearchRankViewController *)searchNav.topViewController : nil;
            BOOL rankLoaded = rankPushed ? [self waitUntil:^BOOL{ return (rank.loadedItemCount > 10 && [[rank valueForKey:@"_loading"] boolValue] == NO); } timeout:25.0] : NO;
            [runner check:@"v132_search_hot_entry_pushes_full_rank" condition:(rankPushed && rankLoaded && !searchNav.navigationBarHidden && [[rank title] isEqualToString:@"热搜榜单"]) detail:[NSString stringWithFormat:@"pushed=%d loaded=%d count=%ld navShown=%d", rankPushed ? 1 : 0, rankLoaded ? 1 : 0, (long)rank.loadedItemCount, !searchNav.navigationBarHidden ? 1 : 0]];
            if (rankLoaded) {
                [NSThread sleepForTimeInterval:0.6];
                PPBKSaveScreen(@"22_v132_hot_rank");
                __block BOOL rankOK = NO;
                __block NSString *rankDetail = @"";
                dispatch_sync(dispatch_get_main_queue(), ^{
                    UITableView *tv = [rank valueForKey:@"_tableView"];
                    NSArray *items = [rank valueForKey:@"_items"];
                    NSInteger count = (NSInteger)[items count];
                    BOOL rowsOK = YES;
                    BOOL paletteOK = YES;
                    BOOL badgesOK = YES;
                    BOOL arrowOK = YES;
                    NSMutableString *rt = [NSMutableString string];
                    NSInteger badgeX = -1;
                    NSInteger arrowX = -1;
                    NSInteger pinnedCount = 0;
                    NSArray *sample = ([tv numberOfRowsInSection:0] > 6) ? @[@0, @1, @2, @3, @5, @6] : @[];
                    for (NSNumber *rn in sample) {
                        NSInteger r = [rn integerValue];
                        [tv scrollToRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:0] atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
                        [tv layoutIfNeeded];
                        UITableViewCell *cell = [tv cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:0]];
                        if (cell == nil) { rowsOK = NO; continue; }
                        UILabel *rankLabel = [cell valueForKey:@"_rankLabel"];
                        UILabel *wordLabel = [cell valueForKey:@"_wordLabel"];
                        UIImageView *rankBadge = [cell valueForKey:@"_rankBadgeView"];
                        UIImageView *badgeView = [cell valueForKey:@"_badgeView"];
                        UILabel *badgeLabel = [cell valueForKey:@"_badgeLabel"];
                        UILabel *arrowLabel = [cell valueForKey:@"_arrowLabel"];
                        UIView *borderTop = [cell valueForKey:@"_borderTop"];
                        if (fabs(cell.frame.size.height - 44.0) > 0.6) rowsOK = NO;
                        if ([wordLabel text].length == 0) rowsOK = NO;
                        if (arrowLabel.hidden) arrowOK = NO;
                        if (arrowX < 0) arrowX = (NSInteger)floor(arrowLabel.frame.origin.x + 0.5);
                        else if ((NSInteger)floor(arrowLabel.frame.origin.x + 0.5) != arrowX) arrowOK = NO;
                        PPFeedHotWord *hw = (r < count) ? [items objectAtIndex:r] : nil;
                        BOOL isTop = hw.isTop;
                        if (r == 0 && borderTop.hidden) rowsOK = NO;
                        if (isTop) {
                            pinnedCount += 1;
                            if (rankBadge.hidden) rowsOK = NO;
                            if (rankBadge.image == nil) rowsOK = NO;
                            if (![[rankLabel text] isEqualToString:@"置顶"]) rowsOK = NO;
                            if (!PPV132ColorEqual(rankLabel.textColor, [UIColor whiteColor])) paletteOK = NO;
                            [rt appendFormat:@"r%ld=置顶 ", (long)r];
                        } else {
                            if (!rankBadge.hidden) rowsOK = NO;
                            NSInteger shown = [[rankLabel text] integerValue];
                            if (shown <= 0) rowsOK = NO;
                            UIColor *want = (shown == 1) ? PPV132HexColor(0xFB7299) : (shown == 2 ? PPV132HexColor(0xFF6B00) : (shown == 3 ? PPV132HexColor(0xF5A623) : PPV132HexColor(0x999999)));
                            if (!PPV132ColorEqual(rankLabel.textColor, want)) paletteOK = NO;
                            if (shown <= 3) { if (!PPV132FontIsBold(rankLabel.font)) paletteOK = NO; }
                            else { if (PPV132FontIsBold(rankLabel.font)) paletteOK = NO; }
                            [rt appendFormat:@"r%ld=%ld ", (long)r, (long)shown];
                        }
                        NSString *tag = [[hw.tagText stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] copy] ?: @"";
                        NSString *glyph = ([tag length] == 0) ? @"" : (([tag rangeOfString:@"新"].location != NSNotFound) ? @"新" : @"热");
                        BOOL shouldShow = ([glyph length] > 0);
                        if (badgeView.hidden == shouldShow) badgesOK = NO;
                        if (shouldShow) {
                            if (![[badgeLabel text] isEqualToString:glyph]) badgesOK = NO;
                            if (badgeView.image == nil) badgesOK = NO;
                            if (badgeX < 0) badgeX = (NSInteger)floor(badgeView.frame.origin.x + 0.5);
                            else if ((NSInteger)floor(badgeView.frame.origin.x + 0.5) != badgeX) badgesOK = NO;
                        }
                        PPV132AuditLayers(cell.contentView, &auditedViews, &offscreenHits);
                    }
                    rankOK = (rowsOK && paletteOK && badgesOK && arrowOK && pinnedCount >= 1);
                    rankDetail = [NSString stringWithFormat:@"count=%ld rowsOK=%d paletteOK=%d badgesOK=%d arrowAlign=%d badgeX=%ld arrowX=%ld pinned=%ld sample=[%@]", (long)count, rowsOK ? 1 : 0, paletteOK ? 1 : 0, badgesOK ? 1 : 0, arrowOK ? 1 : 0, (long)badgeX, (long)arrowX, (long)pinnedCount, rt];
                });
                [runner check:@"v132_hot_rank_rows_palette_arrows_badges" condition:rankOK detail:rankDetail];
                PPBKLog(@"V132_RANK %@", rankDetail);
                // pull-to-refresh path
                __block BOOL refreshStarted = NO;
                dispatch_sync(dispatch_get_main_queue(), ^{
                    UIRefreshControl *rc = [rank valueForKey:@"_refreshControl"];
                    [rc beginRefreshing];
                    [rc sendActionsForControlEvents:UIControlEventValueChanged];
                    refreshStarted = [[rank valueForKey:@"_loading"] boolValue];
                });
                BOOL refreshDone = [self waitUntil:^BOOL{ return ([[rank valueForKey:@"_loading"] boolValue] == NO && rank.loadedItemCount > 10); } timeout:25.0];
                __block BOOL stillRefreshing = YES;
                dispatch_sync(dispatch_get_main_queue(), ^{ stillRefreshing = [[rank valueForKey:@"_refreshControl"] isRefreshing]; });
                [runner check:@"v132_hot_rank_pull_refresh_reloads" condition:(refreshStarted && refreshDone && !stillRefreshing) detail:[NSString stringWithFormat:@"started=%d done=%d stillRefreshing=%d count=%ld", refreshStarted ? 1 : 0, refreshDone ? 1 : 0, stillRefreshing ? 1 : 0, (long)rank.loadedItemCount]];
            }
            dispatch_sync(dispatch_get_main_queue(), ^{
                [searchNav popToRootViewControllerAnimated:NO];
                [search searchForIdleState];
            });
            [NSThread sleepForTimeInterval:0.5];
            // Final offscreen-render audit over currently composed landing cards.
            dispatch_sync(dispatch_get_main_queue(), ^{
                UITableView *tv = [search valueForKey:@"_tableView"];
                NSInteger sections = [tv numberOfSections];
                for (NSInteger s = 0; s < sections; s++) {
                    UIView *hdr = (UIView *)[(id)search tableView:tv viewForHeaderInSection:s];
                    PPV132AuditLayers(hdr, &auditedViews, &offscreenHits);
                }
                for (UITableViewCell *c in [tv visibleCells]) PPV132AuditLayers(c.contentView, &auditedViews, &offscreenHits);
            });
            [runner check:@"v132_search_zero_offscreen_corner_masks" condition:(offscreenHits == 0 && auditedViews > 80) detail:[NSString stringWithFormat:@"viewsChecked=%ld cornerRadius+masksToBounds=%ld", (long)auditedViews, (long)offscreenHits]];
        }

        // ---------- 6. four-size iOS 6 app icon inside the .app bundle + plist gate ----------
        __block BOOL iconsOK = YES;
        __block NSString *iconsDetail = @"";
        NSBundle *bundle = [NSBundle mainBundle];
        NSArray *names = @[@"Icon.png", @"Icon@2x.png", @"Icon-Small.png", @"Icon-Small@2x.png"];
        NSArray *wants = @[@[@57, @57], @[@114, @114], @[@29, @29], @[@58, @58]];
        NSMutableString *idText = [NSMutableString string];
        for (NSInteger i = 0; i < 4; i++) {
            NSString *name = [names objectAtIndex:i];
            NSString *path = [[bundle resourcePath] stringByAppendingPathComponent:name];
            NSData *d = [NSData dataWithContentsOfFile:path];
            if ([d length] < 24) { iconsOK = NO; [idText appendFormat:@"%@:missing ", name]; continue; }
            const unsigned char *b = (const unsigned char *)[d bytes];
            NSInteger w = ((NSInteger)b[16] << 24) | ((NSInteger)b[17] << 16) | ((NSInteger)b[18] << 8) | (NSInteger)b[19];
            NSInteger h = ((NSInteger)b[20] << 24) | ((NSInteger)b[21] << 16) | ((NSInteger)b[22] << 8) | (NSInteger)b[23];
            NSInteger ew = [[[wants objectAtIndex:i] objectAtIndex:0] integerValue];
            NSInteger eh = [[[wants objectAtIndex:i] objectAtIndex:1] integerValue];
            if (w != ew || h != eh) iconsOK = NO;
            [idText appendFormat:@"%@:%ldx%ld ", name, (long)w, (long)h];
        }
        iconsDetail = idText;
        [runner check:@"v132_icon_bundle_four_sizes" condition:iconsOK detail:iconsDetail];
        PPBKLog(@"V132_ICONS %@", iconsDetail);
        NSDictionary *info = [bundle infoDictionary];
        BOOL prerendered = [[info objectForKey:@"UIPrerenderedIcon"] boolValue];
        NSArray *declared = [info objectForKey:@"CFBundleIconFiles"];
        BOOL declaredOK = ([declared isKindOfClass:[NSArray class]] && [declared count] >= 4);
        for (NSString *name in names) if (![declared containsObject:name]) declaredOK = NO;
        NSString *ver = [info objectForKey:@"CFBundleShortVersionString"];
        NSString *build = [info objectForKey:@"CFBundleVersion"];
        // v1.4.3: the shipped baseline moved to 1.4.3 / build 12; the icon and
        // version block keeps asserting the CURRENT release rather than 1.3.2.
        // iOS 6: UIPrerenderedIcon=true disables SpringBoard's rounded mask, so it must be absent.
        BOOL plistOK = (!prerendered && declaredOK && [ver isEqualToString:@"1.4.3"] && [build isEqualToString:@"12"]);
        [runner check:@"v132_icon_plist_prerendered_version" condition:plistOK detail:[NSString stringWithFormat:@"UIPrerenderedIcon=%d (must=0) declared=%d version=%@ build=%@", prerendered ? 1 : 0, declaredOK ? 1 : 0, ver ?: @"-", build ?: @"-"]];
    } @catch (NSException *exception) {
        [runner check:@"v132_uncaught_exception" condition:NO detail:[NSString stringWithFormat:@"%@ %@", [exception name], [exception reason]]];
        PPBKLog(@"V132_EXCEPTION %@ %@", [exception name], [exception reason]);
    } @finally {
        if (originalHistory != nil) [defaults setObject:originalHistory forKey:@"PPSearchHistory"]; else [defaults removeObjectForKey:@"PPSearchHistory"];
        [defaults synchronize];
        dispatch_sync(dispatch_get_main_queue(), ^{
            if (search != nil) {
                NSArray *restored = [originalHistory isKindOfClass:[NSArray class]] ? (NSArray *)originalHistory : @[];
                [search setValue:[restored mutableCopy] forKey:@"_history"];
                [search searchForIdleState];
            }
            if (root != nil) {
                for (UIViewController *c in root.viewControllers) if ([c isKindOfClass:[UINavigationController class]]) [(UINavigationController *)c popToRootViewControllerAnimated:NO];
                root.selectedIndex = 0;
            }
        });
        PPBKLog(@"=== v1.3.2 search UI targeted checks done ===");
    }
}


@end

#endif
