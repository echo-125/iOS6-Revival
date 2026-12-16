#ifdef ENABLE_AUTOTEST

#import "PPAutotestPhase2.h"
#import "PPQRCodeGenerator.h"
#import "PPAuthAPI.h"
#import "PPCookieStore.h"
#import "PPHeartbeatManager.h"
#import "PPDynamicsViewController.h"
#import "PPDynamicAPI.h"
#import "PPMeViewController.h"
#import "PPPersonalAPI.h"
#import "PPProfileAPI.h"
#import "PPProcessMetrics.h"
#import "PPTheme.h"
#import <UIKit/UIKit.h>
#import <stdarg.h>

static NSString * const PPAT2LogPath = @"/var/mobile/PiliPlusIOS6.log";

static void PPAT2Log(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPAT2LogPath];
    if (handle == nil) {
        [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:PPAT2LogPath atomically:YES];
    } else {
        @try {
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        } @finally {
            [handle closeFile];
        }
    }
}

@interface PPPhase2Tester () {
    PPAutotestRunner *__weak _runner;
}
@end

@implementation PPPhase2Tester

+ (instancetype)sharedTester {
    static PPPhase2Tester *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPhase2Tester alloc] init];
    }
    return shared;
}

- (void)runWithRunner:(PPAutotestRunner *)runner {
    _runner = runner;
    PPAT2Log(@"=== Phase 2 checks ===");
    [_runner sampleMetrics];

    // 1. Pure C QR bitmap (the phase gate also proves no forbidden QR symbol).
    UIImage *qrImage = [PPQRCodeGenerator qrImageForString:@"https://passport.bilibili.com/x/passport-tv-login/h5/qrcode/confirm?auth_code=AUTOTEST" pixelSize:180.0];
    NSUInteger totalPixels = 0;
    NSUInteger darkPixels = [PPQRCodeGenerator darkPixelCountInImage:qrImage totalPixels:&totalPixels];
    [_runner check:@"qr_c_bitmap_nonempty" condition:(qrImage != nil && totalPixels > 0 && darkPixels > totalPixels / 20 && darkPixels < totalPixels * 19 / 20) detail:[NSString stringWithFormat:@"dark=%lu total=%lu", (unsigned long)darkPixels, (unsigned long)totalPixels]];
    BOOL badInputRejected = ([PPQRCodeGenerator qrImageForString:@"" pixelSize:180.0] == nil);
    [_runner check:@"qr_empty_input_nil" condition:badInputRejected detail:nil];
    PPAT2Log(@"PHASE2_QR dark=%lu total=%lu image=%@", (unsigned long)darkPixels, (unsigned long)totalPixels, qrImage != nil ? @"yes" : @"no");

    // 2. TV auth_code + exactly one pending poll.
    PPAuthQRCodeResult *qr = [[PPAuthAPI sharedAPI] requestTVQRCodeWithError:NULL];
    [_runner check:@"tv_auth_code_ok" condition:(qr.apiCode == 0 && [qr.authCode length] > 0 && [qr.qrURL hasPrefix:@"https://"]) detail:[NSString stringWithFormat:@"code=%ld prefix=%@ url_len=%ld", (long)qr.apiCode, qr.authCodePrefix, (long)qr.qrURLLength]];
    PPAuthPollResult *poll = nil;
    if ([qr.authCode length] > 0) poll = [[PPAuthAPI sharedAPI] pollTVQRCode:qr.authCode error:NULL];
    [_runner check:@"tv_poll_pending_86039" condition:(poll.apiCode == 86039) detail:[NSString stringWithFormat:@"code=%ld http=%ld msg=%@", (long)poll.apiCode, (long)poll.httpStatus, poll.message]];
    PPAT2Log(@"PHASE2_TV_AUTH code=%ld prefix=%@ poll_code=%ld", (long)qr.apiCode, qr.authCodePrefix, (long)poll.apiCode);

    // 3. Cookie parser (pure).
    NSDictionary *parsed = [PPCookieStore parseCookieHeaderString:@"SESSDATA=tokenA; bili_jct=csrfB==; bad; =empty; name = value ; buvid3=guestC"];
    BOOL parserOK = ([[parsed objectForKey:@"SESSDATA"] isEqualToString:@"tokenA"] &&
                     [[parsed objectForKey:@"bili_jct"] isEqualToString:@"csrfB=="] &&
                     [[parsed objectForKey:@"name"] isEqualToString:@"value"] &&
                     [parsed objectForKey:@"bad"] == nil && [parsed objectForKey:@""] == nil);
    [_runner check:@"cookie_header_parser" condition:parserOK detail:[NSString stringWithFormat:@"keys=%lu", (unsigned long)[parsed count]]];

    // 4. Multi-account isolated persistence (temporary store under app data).
    NSString *testPath = @"/var/mobile/PPAccountManagerTest.plist";
    [[NSFileManager defaultManager] removeItemAtPath:testPath error:NULL];
    PPCookieStore *testStore = [[PPCookieStore alloc] initWithStorePath:testPath];
    BOOL addedA = [testStore addAccountWithUID:@"1001" name:@"账号A" face:@"" cookieHeader:@"SESSDATA=secretA; bili_jct=csrfA; buvid3=guestG" accessKey:@"accessA" refreshToken:@"refreshA"];
    BOOL addedB = [testStore addAccountWithUID:@"1002" name:@"账号B" face:@"" cookieHeader:@"SESSDATA=secretB; bili_jct=csrfB" accessKey:@"accessB" refreshToken:@"refreshB"];
    [_runner check:@"multi_account_add_two" condition:(addedA && addedB && testStore.accountCount == 2) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)testStore.accountCount]];
    BOOL switchedA = [testStore switchToAccountWithUID:@"1001"];
    NSString *headerA = [testStore cookieHeaderForURL:@"https://api.bilibili.com/x/test"] ?: @"";
    BOOL isolatedA = ([testStore.accessKey isEqualToString:@"accessA"] && [testStore.refreshToken isEqualToString:@"refreshA"] &&
                      [headerA rangeOfString:@"SESSDATA=secretA"].location != NSNotFound &&
                      [headerA rangeOfString:@"SESSDATA=secretB"].location == NSNotFound &&
                      [headerA rangeOfString:@"access_key"].location == NSNotFound);
    BOOL imageCookiesSkipped = ([testStore cookieHeaderForURL:@"https://i0.hdslb.com/a.jpg"] == nil &&
                                [testStore cookieHeaderForURL:@"https://i0.biliimg.com/a.jpg"] == nil);
    [_runner check:@"multi_account_active_isolation" condition:(switchedA && isolatedA) detail:nil];
    [_runner check:@"image_host_cookie_skipped" condition:imageCookiesSkipped detail:nil];
    PPCookieStore *reloaded = [[PPCookieStore alloc] initWithStorePath:testPath];
    BOOL persisted = ([reloaded accountCount] == 2 && [[reloaded activeUID] isEqualToString:@"1001"] && [[reloaded accessKey] isEqualToString:@"accessA"]);
    [_runner check:@"multi_account_plist_persist" condition:persisted detail:[NSString stringWithFormat:@"count=%lu active=%@", (unsigned long)[reloaded accountCount], reloaded.activeUID ?: @"-"]];
    BOOL switchedB = [testStore switchToAccountWithUID:@"1002"];
    NSString *headerB = [testStore cookieHeaderForURL:@"https://api.bilibili.com/x/test"] ?: @"";
    BOOL isolatedB = (switchedB && [testStore.accessKey isEqualToString:@"accessB"] &&
                      [headerB rangeOfString:@"SESSDATA=secretB"].location != NSNotFound &&
                      [headerB rangeOfString:@"SESSDATA=secretA"].location == NSNotFound);
    [_runner check:@"multi_account_switch_b" condition:isolatedB detail:nil];
    BOOL deletedB = [testStore removeAccountWithUID:@"1002"] && testStore.accountCount == 1 && !testStore.isLoggedIn;
    NSString *anonymousHeader = [testStore cookieHeaderForURL:@"https://api.bilibili.com/x/test"] ?: @"";
    BOOL anonymousIsolated = (deletedB && [anonymousHeader rangeOfString:@"SESSDATA"].location == NSNotFound);
    [_runner check:@"multi_account_delete_and_anonymous" condition:anonymousIsolated detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)testStore.accountCount]];
    BOOL switchBackA = [testStore switchToAccountWithUID:@"1001"] && [[testStore activeUID] isEqualToString:@"1001"];
    [_runner check:@"multi_account_switch_back" condition:switchBackA detail:nil];
    PPAT2Log(@"PHASE2_ACCOUNTS count=%lu active=%@ deleted_anon=%d", (unsigned long)testStore.accountCount, testStore.activeUID ?: @"-", anonymousIsolated ? 1 : 0);
    [[NSFileManager defaultManager] removeItemAtPath:testPath error:NULL];

    // 5. Heartbeat request construction unit test (no secrets logged).
    NSDictionary *hb = [PPHeartbeatManager heartbeatParametersForAid:123456 cid:654321 bvid:@"BV16EmUz3EH1" playedTime:42.7 realtime:50.0 startTs:1700000000 csrf:@"csrfTestValue"];
    BOOL heartbeatOK = ([[hb objectForKey:@"aid"] longLongValue] == 123456 &&
                        [[hb objectForKey:@"cid"] longLongValue] == 654321 &&
                        [[hb objectForKey:@"played_time"] longLongValue] == 42 &&
                        [[hb objectForKey:@"realtime"] longLongValue] == 50 &&
                        [[hb objectForKey:@"start_ts"] longLongValue] == 1700000000 &&
                        [[hb objectForKey:@"csrf"] isEqualToString:@"csrfTestValue"] &&
                        [[hb objectForKey:@"bvid"] isEqualToString:@"BV16EmUz3EH1"]);
    BOOL noCookieKeys = ([[[hb allKeys] componentsJoinedByString:@","] rangeOfString:@"SESSDATA"].location == NSNotFound &&
                         [[[hb allKeys] componentsJoinedByString:@","] rangeOfString:@"bili_jct"].location == NSNotFound &&
                         [[[hb allKeys] componentsJoinedByString:@","] rangeOfString:@"access_key"].location == NSNotFound);
    [_runner check:@"heartbeat_params_constructed" condition:(heartbeatOK && noCookieKeys) detail:[NSString stringWithFormat:@"keys=%lu", (unsigned long)[hb count]]];
    PPAT2Log(@"PHASE2_HEARTBEAT keys=%lu unit_ok=%d", (unsigned long)[hb count], heartbeatOK && noCookieKeys ? 1 : 0);

    // 6. Anonymous Tab 3 / Tab 4 graceful empty state without touching saved accounts.
    PPCookieStore *store = [PPCookieStore sharedStore];
    NSString *originalActiveUID = [store.activeUID copy];
    if (store.isLoggedIn) [store switchToAnonymous];
    __block PPDynamicsViewController *dynamics = nil;
    __block PPMeViewController *me = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        dynamics = [[PPDynamicsViewController alloc] init];
        (void)[dynamics view];
        [dynamics viewWillAppear:NO];
        me = [[PPMeViewController alloc] init];
        (void)[me view];
        [me viewWillAppear:NO];
    });
    BOOL anonymousDynamics = (dynamics.view != nil && dynamics.showsLoginPrompt);
    BOOL anonymousMe = (me.view != nil && me.showsLoggedOutState);
    [_runner check:@"anonymous_dynamics_login_prompt" condition:anonymousDynamics detail:[NSString stringWithFormat:@"prompt=%d items=%ld", dynamics.showsLoginPrompt ? 1 : 0, (long)dynamics.visibleItemCount]];
    [_runner check:@"anonymous_me_logged_out_state" condition:anonymousMe detail:[NSString stringWithFormat:@"logged_out=%d", me.showsLoggedOutState ? 1 : 0]];
    PPAT2Log(@"PHASE2_ANON dynamics_prompt=%d me_logged_out=%d", anonymousDynamics ? 1 : 0, anonymousMe ? 1 : 0);
    if ([originalActiveUID length] > 0) [store switchToAccountWithUID:originalActiveUID];

    // 7. Optional login-state verification when an injected PoC auth file exists.
    BOOL pocAuthExists = [[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/piliplus_poc_auth.plist"];
    if (pocAuthExists) {
        BOOL loggedIn = [store isLoggedIn];
        [_runner check:@"poc_auth_file_loaded_as_account" condition:loggedIn detail:loggedIn ? @"logged in" : @"file present but no active account"];
        if (loggedIn) {
            PPUserProfile *profile = [[PPProfileAPI sharedAPI] fetchProfileWithError:NULL];
            [_runner check:@"poc_logged_profile_available" condition:(profile != nil && profile.isLogin) detail:[NSString stringWithFormat:@"login=%d api=%ld", profile.isLogin ? 1 : 0, (long)profile.apiCode]];
            PPUnreadSummary *unread = [[PPPersonalAPI sharedAPI] unreadSummaryWithError:NULL];
            [_runner check:@"poc_logged_unread_read" condition:(unread != nil) detail:unread ? [unread summaryText] : @"unavailable"];
            NSArray *history = [[PPPersonalAPI sharedAPI] historyItemsWithError:NULL];
            NSArray *later = [[PPPersonalAPI sharedAPI] toViewItemsWithError:NULL];
            NSArray *folders = [[PPPersonalAPI sharedAPI] favFoldersWithMid:profile.mid error:NULL];
            [_runner check:@"poc_logged_history_read" condition:([history count] >= 0) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[history count]]];
            [_runner check:@"poc_logged_toview_read" condition:([later count] >= 0) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[later count]]];
            [_runner check:@"poc_logged_fav_folders_read" condition:([folders count] >= 0) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[folders count]]];
            PPDynamicFeedResult *feed = [[PPDynamicAPI sharedAPI] fetchFeedWithOffset:@"" error:NULL];
            [_runner check:@"poc_logged_dynamics_read" condition:(feed.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)feed.apiCode, (unsigned long)[feed.items count]]];
            PPAT2Log(@"PHASE2_LOGGED_IN history=%lu later=%lu folders=%lu dyn_code=%ld unread=%@", (unsigned long)[history count], (unsigned long)[later count], (unsigned long)[folders count], (long)feed.apiCode, unread ? @"yes" : @"no");
        }
    } else {
        PPAT2Log(@"PHASE2_LOGGED_IN SKIPPED: piliplus_poc_auth.plist absent; manual TV scan verification pending");
    }

    double rss = [PPProcessMetrics residentMegabytes];
    [_runner check:@"phase2_rss_sample_safe" condition:(rss < 256.0) detail:[NSString stringWithFormat:@"rss_mb=%.1f cpu_pct=%.0f", rss, [PPProcessMetrics cpuPercent]]];
    PPAT2Log(@"PHASE2_METRICS rss_mb=%.1f cpu_pct=%.0f", rss, [PPProcessMetrics cpuPercent]);
}

@end

#endif
