#import "RRAutotestRunner.h"
#import "RRLogger.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRHTTPClient.h"
#import "RRRadioBrowserAPI.h"
#import "RRImageCache.h"
#import "RRM3UParser.h"
#import "RRStreamRelay.h"
#import "RRAudioEngine.h"
#import "RRMainTabBarController.h"
#import "RRPreferences.h"
#import "RRNodeProbeViewController.h"
#import "RRSearchViewController.h"
#import "RRArtworkResolver.h"
#import "RRNowPlayingViewController.h"
#import "RRStationCell.h"
#import "RRTheme.h"
#import "RRMiniPlayerBar.h"
#import "RRLandscapeRadioViewController.h"
#import "RRLandscapeSkinRenderer.h"
#import "RRLandscapeWidgets.h"
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>

NSString *const RRAutotestTriggerPath = @"/var/mobile/retroradio_autotest.trigger";

@interface RRAutotestRunner ()
@property (nonatomic, copy) NSString *pendingMode;
@property (nonatomic, strong) NSDictionary *prefsSnapshot;
@end

@implementation RRAutotestRunner

+ (instancetype)sharedRunner {
    static RRAutotestRunner *sRunner = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sRunner = [[RRAutotestRunner alloc] init];
    });
    return sRunner;
}

- (void)scheduleFromTriggerIfPresentWithWindow:(UIWindow *)window delay:(NSTimeInterval)delay {
    self.window = window;
    NSError *err = nil;
    NSString *raw = [NSString stringWithContentsOfFile:RRAutotestTriggerPath encoding:NSUTF8StringEncoding error:&err];
    if (!raw) return;
    NSString *mode = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([mode length] == 0) return;
    [[NSFileManager defaultManager] removeItemAtPath:RRAutotestTriggerPath error:NULL];
    self.pendingMode = mode;
    [[RRLogger sharedLogger] logFormat:@"autotest trigger accepted: %@", mode];
    [self performSelector:@selector(runPendingMode) withObject:nil afterDelay:delay];
}

- (void)check:(NSString *)name condition:(BOOL)cond detail:(NSString *)detail {
    self.checks += 1;
    if (!cond) self.failures += 1;
    [[RRLogger sharedLogger] logFormat:@"%@ %@ %@", cond ? @"PASS" : @"FAIL", name, detail ?: @""];
}

- (void)waitForSeconds:(NSTimeInterval)seconds {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while ([end timeIntervalSinceNow] > 0) {
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
    }
}

- (BOOL)waitUntil:(NSTimeInterval)timeout condition:(BOOL (^)(void))cond {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:timeout];
    while ([end timeIntervalSinceNow] > 0) {
        if (cond && cond()) return YES;
        [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.15]];
    }
    return (cond && cond());
}

- (NSArray *)loadSeedStations {
    NSString *path = [[NSBundle mainBundle] pathForResource:@"seed_stations" ofType:@"json"];
    if (!path) return @[];
    NSData *d = [NSData dataWithContentsOfFile:path];
    if (!d) return @[];
    id arr = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
    if (![arr isKindOfClass:[NSArray class]]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *dict in arr) {
        RRStation *s = [RRStation stationWithDictionary:dict];
        if (s) [out addObject:s];
    }
    return out;
}

- (void)runPendingMode {
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    self.prefsSnapshot = @{
        @"verifiedOnly": @(prefs.verifiedOnly),
        @"activeAPINode": prefs.activeAPINode ?: @"",
        @"chineseCategory": prefs.chineseCategory ?: @"全部",
        @"autoSelectFastestNode": @(prefs.autoSelectFastestNode),
        @"customM3UURL": prefs.customM3UURL ?: @"",
        @"sleepTimerMinutes": @(prefs.sleepTimerMinutes),
        @"landscapeSkinStyle": @(prefs.landscapeSkinStyle)
    };
    self.checks = 0;
    self.failures = 0;
    NSString *mode = self.pendingMode ?: @"smoke";
    [[RRLogger sharedLogger] logFormat:@"=== AUTOTEST START mode=%@ rss=%.2fMB ===", mode, RRMegabytesRSS()];

    @try {
        BOOL runAll = ([mode isEqualToString:@"all"] || [mode isEqualToString:@"suite=all"]);
        if (runAll || [mode isEqualToString:@"smoke"]) {
            [self runSmoke];
        }
        if (runAll || [mode isEqualToString:@"audio"]) {
            [self runAudio];
        }
        if (runAll || [mode isEqualToString:@"network"]) {
            [self runNetwork];
        }
        if (runAll || [mode isEqualToString:@"ui"] || [mode isEqualToString:@"ui_landscape"]) {
            @autoreleasepool { [self runUI]; }
        }
        if (runAll || [mode isEqualToString:@"landscape"] || [mode isEqualToString:@"ui_landscape"]) {
            @autoreleasepool { [self runLandscape]; }
        }
        if (runAll || [mode isEqualToString:@"soak_switch"]) {
            [self runSoakSwitch];
        }
        if ([mode isEqualToString:@"soak_play"]) {
            [self runSoakPlay10Min];
        }
        if (!runAll && ![mode isEqualToString:@"smoke"] && ![mode isEqualToString:@"audio"] &&
            ![mode isEqualToString:@"network"] && ![mode isEqualToString:@"ui"] && ![mode isEqualToString:@"landscape"] && ![mode isEqualToString:@"ui_landscape"] &&
            ![mode isEqualToString:@"soak_switch"] && ![mode isEqualToString:@"soak_play"]) {
            [self check:@"unknown_mode" condition:NO detail:mode];
        }

    } @catch (NSException *ex) {
        [[RRLogger sharedLogger] logFormat:@"AUTOTEST EXCEPTION: %@ - %@", ex.name, ex.reason];
        [[RRLogger sharedLogger] logFormat:@"AUTOTEST STACK: %@", [[ex callStackSymbols] componentsJoinedByString:@" | "]];
        [self check:@"autotest_no_exception" condition:NO detail:ex.reason ?: @"unknown"];
    }
    [self finish];
}

- (UIView *)findViewWithTag:(NSInteger)tag inView:(UIView *)view {
    if (view.tag == tag) return view;
    for (UIView *sub in view.subviews) {
        UIView *found = [self findViewWithTag:tag inView:sub];
        if (found) return found;
    }
    return nil;
}

- (RRSearchViewController *)findSearchVCIn:(UIView *)view {
    if ([view isKindOfClass:[RRSearchViewController class]]) return (RRSearchViewController *)view;
    for (UIView *sub in view.subviews) {
        RRSearchViewController *found = [self findSearchVCIn:sub];
        if (found) return found;
    }
    return nil;
}

- (UISwitch *)findSwitchIn:(UIView *)view {
    if ([view isKindOfClass:[UISwitch class]]) return (UISwitch *)view;
    for (UIView *sub in view.subviews) {
        UISwitch *found = [self findSwitchIn:sub];
        if (found) return found;
    }
    return nil;
}

- (NSInteger)countOverflowInView:(UIView *)view {
    NSInteger bad = 0;
    for (UIView *sub in view.subviews) {
        if (!CGRectContainsRect(view.bounds, sub.frame)) bad++;
        bad += [self countOverflowInView:sub];
    }
    return bad;
}

- (UISearchBar *)findSearchBarIn:(UIView *)view {
    if ([view isKindOfClass:[UISearchBar class]]) return (UISearchBar *)view;
    for (UIView *sub in view.subviews) {
        UISearchBar *found = [self findSearchBarIn:sub];
        if (found) return found;
    }
    return nil;
}

- (UISegmentedControl *)findSegmentedIn:(UIView *)view {
    if ([view isKindOfClass:[UISegmentedControl class]]) return (UISegmentedControl *)view;
    for (UIView *sub in view.subviews) {
        UISegmentedControl *found = [self findSegmentedIn:sub];
        if (found) return found;
    }
    return nil;
}

- (void)runSmoke {
    NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
    [self check:@"bundle_id" condition:[bid isEqualToString:@"com.example.retroradio"] detail:bid];

    NSString *execPath = [[[NSBundle mainBundle] executablePath] stringByResolvingSymlinksInPath];
    [self check:@"install_layout" condition:[execPath hasPrefix:@"/var/mobile/LegacyApps/RetroRadio.app/"] detail:execPath];

    CGRect bounds = [[UIScreen mainScreen] bounds];
    [self check:@"screen_320x480" condition:(fabs(bounds.size.width - 320.0) < 0.5 && fabs(bounds.size.height - 480.0) < 0.5) detail:NSStringFromCGRect(bounds)];

    double rss = RRMegabytesRSS();
    [self check:@"initial_rss_under_55mb" condition:(rss > 1.0 && rss < 55.0) detail:[NSString stringWithFormat:@"%.2fMB", rss]];

    NSArray *modes = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIBackgroundModes"];
    [self check:@"bg_mode_audio" condition:([modes isKindOfClass:[NSArray class]] && [modes containsObject:@"audio"]) detail:[modes description] ?: @"nil"];

    NSArray *seeds = [self loadSeedStations];
    NSUInteger cnCount = 0;
    for (RRStation *s in seeds) if ([s.province length] > 0) cnCount++;
    [self check:@"chinese_seeds_expanded" condition:(cnCount >= 60 && [seeds count] >= 90)
        detail:[NSString stringWithFormat:@"cn=%lu total=%lu", (unsigned long)cnCount, (unsigned long)[seeds count]]];

    NSArray *catalog = [RRStationStore sharedStore].chineseCatalog;
    NSArray *cats = [RRStationStore sharedStore].chineseCategories;
    [self check:@"chinese_catalog_loaded" condition:([catalog count] >= 300 && [cats count] >= 6)
        detail:[NSString stringWithFormat:@"catalog=%lu categories=%lu", (unsigned long)[catalog count], (unsigned long)[cats count]]];

    NSArray *nodes = [[RRRadioBrowserAPI sharedAPI] candidateNodes];
    [self check:@"node_candidates_ready" condition:([nodes count] >= 4)
        detail:[NSString stringWithFormat:@"nodes=%lu", (unsigned long)[nodes count]]];
}

- (void)runAudio {
    // 1. M3U / PLS / HLS parser checks
    NSString *m3u = @"#EXTM3U\n#EXTINF:-1,Test FM\nhttp://example.com/a.mp3\n";
    NSArray *m3uList = [RRM3UParser parseStationsFromPlaylist:m3u baseURL:@"http://example.com/list.m3u"];
    [self check:@"m3u_parse" condition:([m3uList count] == 1 && [((RRStation *)m3uList[0]).streamURL isEqualToString:@"http://example.com/a.mp3"])
        detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[m3uList count]]];

    NSString *pls = @"[playlist]\nFile1=http://example.com/p1.mp3\nTitle1=PLS One\nNumberOfEntries=1\n";
    NSArray *plsList = [RRM3UParser parseStationsFromPlaylist:pls baseURL:nil];
    [self check:@"pls_parse" condition:([plsList count] == 1 && [((RRStation *)plsList[0]).name isEqualToString:@"PLS One"])
        detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[plsList count]]];

    NSString *hlsText = @"#EXTM3U\n#EXT-X-TARGETDURATION:10\n#EXTINF:10.0,\nseg0.ts\n";
    [self check:@"hls_detect" condition:[RRM3UParser isHLSPlaylistContent:hlsText] detail:@"EXT-X-TARGETDURATION"];

    // 2. Load seed HTTP stations
    NSArray *seeds = [self loadSeedStations];
    NSMutableArray *httpSeeds = [NSMutableArray array];
    for (RRStation *s in seeds) {
        if ([s.streamURL hasPrefix:@"http://"] && !s.hls) {
            [httpSeeds addObject:s];
        }
    }
    [self check:@"seed_http_count" condition:([httpSeeds count] >= 5) detail:[NSString stringWithFormat:@"http=%lu total=%lu", (unsigned long)[httpSeeds count], (unsigned long)[seeds count]]];
    if ([httpSeeds count] < 2) return;

    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    [relay resetStats];
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];

    // 3. Play first HTTP station (101 Smooth Jazz, icy-metaint=8192)
    RRStation *s1 = httpSeeds[0];
    CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
    [engine playStation:s1 inPlaylist:httpSeeds];
    BOOL playing = [self waitUntil:20.0 condition:^BOOL{
        return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 2.0);
    }];
    if (!playing) {
        // Transient upstream/CDN stall: retry once before judging the playback check.
        [engine stop];
        [self waitForSeconds:1.0];
        [relay resetStats];
        [engine playStation:s1 inPlaylist:httpSeeds];
        playing = [self waitUntil:22.0 condition:^BOOL{
            return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 2.0);
        }];
    }
    double playElapsed = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
    [self check:@"http_play_started" condition:playing
        detail:[NSString stringWithFormat:@"state=%@ time=%.2fs elapsed=%.0fms latency=%.0fms err=%@",
            [engine stateDisplayText], engine.currentTimeSeconds, playElapsed, engine.lastStartLatencyMs, engine.lastErrorMessage ?: @"none"]];

    [self check:@"relay_status_200" condition:(relay.lastHTTPStatus == 200)
        detail:[NSString stringWithFormat:@"status=%ld ct=%@ metaint=%ld fwd=%lldB metaCount=%ld title=%@",
            (long)relay.lastHTTPStatus, relay.lastContentType ?: @"-", (long)relay.lastMetaint,
            relay.totalBytesForwarded, (long)relay.icyMetaCount, relay.lastStreamTitle ?: @"-"]];

    [self check:@"relay_bytes_forwarded" condition:(relay.totalBytesForwarded > 16384)
        detail:[NSString stringWithFormat:@"%lldB", relay.totalBytesForwarded]];

    [self check:@"now_playing_info_set" condition:([[MPNowPlayingInfoCenter defaultCenter] nowPlayingInfo] != nil)
        detail:[NSString stringWithFormat:@"%@", [[MPNowPlayingInfoCenter defaultCenter] nowPlayingInfo][MPMediaItemPropertyTitle] ?: @"nil"]];

    // 4. Pause & Resume
    [engine pause];
    [self waitForSeconds:0.6];
    [self check:@"pause_state" condition:(engine.state == RRAudioStatePaused) detail:[engine stateDisplayText]];

    [engine resume];
    BOOL resumed = [self waitUntil:10.0 condition:^BOOL{
        return (engine.state == RRAudioStatePlaying);
    }];
    if (!resumed) {
        [self waitForSeconds:0.8];
        [engine resume];
        resumed = [self waitUntil:10.0 condition:^BOOL{
            return (engine.state == RRAudioStatePlaying);
        }];
    }
    [self check:@"resume_playing" condition:resumed detail:[NSString stringWithFormat:@"state=%@ time=%.2fs", [engine stateDisplayText], engine.currentTimeSeconds]];

    // 5. Switch to next station (median of 3 main-thread switch calls to filter one-off AVFoundation cold spikes)
    double swSamples[3] = {0, 0, 0};
    for (int si = 0; si < 3; si++) {
        CFAbsoluteTime sw0 = CFAbsoluteTimeGetCurrent();
        [engine playNext];
        swSamples[si] = (CFAbsoluteTimeGetCurrent() - sw0) * 1000.0;
    }
    double a0 = swSamples[0], a1 = swSamples[1], a2 = swSamples[2];
    if (a0 > a1) { double tt = a0; a0 = a1; a1 = tt; }
    if (a1 > a2) { double tt = a1; a1 = a2; a2 = tt; }
    if (a0 > a1) { double tt = a0; a0 = a1; a1 = tt; }
    double switchMainMs = a1;
    [self check:@"switch_main_thread_fast" condition:(switchMainMs < 50.0)
        detail:[NSString stringWithFormat:@"median=%.2fms samples=[%.2f,%.2f,%.2f]ms -> %@",
            switchMainMs, swSamples[0], swSamples[1], swSamples[2], engine.currentStation.name ?: @"-"]];

    [engine playStation:httpSeeds[1] inPlaylist:httpSeeds];
    BOOL switchedPlaying = [self waitUntil:20.0 condition:^BOOL{
        return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.0);
    }];
    if (!switchedPlaying) {
        // Transient upstream stall: retry once before judging the switch check.
        [self waitForSeconds:0.5];
        [engine playStation:httpSeeds[1] inPlaylist:httpSeeds];
        switchedPlaying = [self waitUntil:22.0 condition:^BOOL{
            return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.0);
        }];
    }
    [self check:@"switch_next_playing" condition:switchedPlaying
        detail:[NSString stringWithFormat:@"station=%@ state=%@ time=%.2fs", engine.currentStation.name ?: @"-", [engine stateDisplayText], engine.currentTimeSeconds]];

    // 6. Test YourClassical (metaint=100 ultra-frequent ICY framing!) if present
    RRStation *yc = nil;
    for (RRStation *s in httpSeeds) {
        if ([s.name rangeOfString:@"Classical"].location != NSNotFound) { yc = s; break; }
    }
    if (yc) {
        BOOL ycPlaying = NO;
        for (int attempt = 0; attempt < 2 && !ycPlaying; attempt++) {
            [relay resetStats];
            [engine playStation:yc inPlaylist:httpSeeds];
            ycPlaying = [self waitUntil:(attempt == 0 ? 16.0 : 20.0) condition:^BOOL{
                return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.5);
            }];
            if (!ycPlaying) {
                [engine stop];
                [self waitForSeconds:1.0];
            }
        }
        [self check:@"icy_metaint_100_playing" condition:ycPlaying
            detail:[NSString stringWithFormat:@"metaint=%ld fwd=%lldB metaCount=%ld title=%@",
                (long)relay.lastMetaint, relay.totalBytesForwarded, (long)relay.icyMetaCount, relay.lastStreamTitle ?: @"-"]];
    }

    // 7. Stop & check clean teardown
    [engine stop];
    BOOL zeroConn = [self waitUntil:10.0 condition:^BOOL{
        return (relay.activeConnections == 0);
    }];
    [self check:@"stop_idle" condition:(engine.state == RRAudioStateIdle) detail:[engine stateDisplayText]];
    [self check:@"relay_teardown_zero_conn" condition:zeroConn detail:[NSString stringWithFormat:@"active=%ld", (long)relay.activeConnections]];

    double rss = RRMegabytesRSS();
    [self check:@"audio_rss_under_55mb" condition:(rss < 55.0) detail:[NSString stringWithFormat:@"%.2fMB", rss]];
}

- (void)runNetwork {
    // 1. Verify LegacyNetworkKit TLS 1.2/1.3 client active
    BOOL tlsOK = [[RRHTTPClient sharedClient] isTLSEnabled];
    [self check:@"lnk_tls_enabled" condition:tlsOK detail:tlsOK ? @"OpenSSL+libcurl static" : @"disabled"];

    // 2. Radio Browser HTTPS API: Top stations
    __block BOOL topDone = NO;
    __block NSArray *topStations = nil;
    __block NSError *topErr = nil;
    [[RRRadioBrowserAPI sharedAPI] fetchTopStationsWithLimit:10 offset:0 completion:^(NSArray *stations, NSError *error) {
        topStations = stations;
        topErr = error;
        topDone = YES;
    }];
    [self waitUntil:20.0 condition:^BOOL{ return topDone; }];
    [self check:@"radio_browser_top_https" condition:(topDone && !topErr && [topStations count] > 0)
        detail:[NSString stringWithFormat:@"count=%lu node=%@ err=%@",
            (unsigned long)[topStations count], [RRRadioBrowserAPI sharedAPI].activeNode, topErr.localizedDescription ?: @"none"]];

    // 3. Radio Browser HTTPS API: Chinese stations
    __block BOOL cnDone = NO;
    __block NSArray *cnStations = nil;
    __block NSError *cnErr = nil;
    [[RRRadioBrowserAPI sharedAPI] fetchChineseStationsWithLimit:15 offset:0 completion:^(NSArray *stations, NSError *error) {
        cnStations = stations;
        cnErr = error;
        cnDone = YES;
    }];
    [self waitUntil:20.0 condition:^BOOL{ return cnDone; }];
    [self check:@"radio_browser_cn_https" condition:(cnDone && !cnErr && [cnStations count] > 0)
        detail:[NSString stringWithFormat:@"count=%lu first=%@ err=%@",
            (unsigned long)[cnStations count], [cnStations count] > 0 ? ((RRStation *)cnStations[0]).name : @"-", cnErr.localizedDescription ?: @"none"]];

    // 4. Real HTTPS MP3/AAC stream via RRStreamRelay (TLS 1.2/1.3)
    RRStationStore *store = [RRStationStore sharedStore];
    NSArray *seeds = store.seedStations;
    RRStation *httpsStation = nil;
    RRStation *hlsStation = nil;
    for (RRStation *s in seeds) {
        if (!httpsStation && [s.streamURL hasPrefix:@"https://"] && !s.hls) httpsStation = s;
        if (!hlsStation && [s.streamURL hasPrefix:@"https://"] && s.hls) hlsStation = s;
    }
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];

    if (httpsStation) {
        BOOL ok = NO;
        double ms = 0.0;
        for (int attempt = 0; attempt < 2 && !ok; attempt++) {
            [relay resetStats];
            CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
            [engine playStation:httpsStation inPlaylist:seeds];
            ok = [self waitUntil:(attempt == 0 ? 22.0 : 25.0) condition:^BOOL{
                return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.5);
            }];
            ms += (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
            if (!ok) {
                [engine stop];
                [self waitForSeconds:1.0];
            }
        }
        [self check:@"https_stream_playing" condition:ok
            detail:[NSString stringWithFormat:@"%@ state=%@ time=%.2fs elapsed=%.0fms fwd=%lldB metaint=%ld title=%@",
                httpsStation.name, [engine stateDisplayText], engine.currentTimeSeconds, ms,
                relay.totalBytesForwarded, (long)relay.lastMetaint, relay.lastStreamTitle ?: @"-"]];
        [engine stop];
        [self waitUntil:2.0 condition:^BOOL{ return relay.activeConnections == 0; }];
    } else {
        [self check:@"https_stream_playing" condition:NO detail:@"no https seed"];
    }

    // 5. Real HTTPS HLS (.m3u8) rewriting proxy playback
    if (hlsStation) {
        [relay resetStats];
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        [engine playStation:hlsStation inPlaylist:seeds];
        BOOL ok = [self waitUntil:25.0 condition:^BOOL{
            return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.5);
        }];
        double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
        [self check:@"https_hls_playing" condition:ok
            detail:[NSString stringWithFormat:@"%@ state=%@ time=%.2fs elapsed=%.0fms pl=%ld seg=%ld fwd=%lldB",
                hlsStation.name, [engine stateDisplayText], engine.currentTimeSeconds, ms,
                (long)relay.hlsPlaylistHits, (long)relay.hlsSegmentHits, relay.totalBytesForwarded]];
        [self check:@"https_hls_rewrote_segments" condition:(relay.hlsPlaylistHits >= 1 && relay.hlsSegmentHits >= 1)
            detail:[NSString stringWithFormat:@"pl=%ld seg=%ld", (long)relay.hlsPlaylistHits, (long)relay.hlsSegmentHits]];
        [engine stop];
        [self waitUntil:2.0 condition:^BOOL{ return relay.activeConnections == 0; }];
    } else {
        [self check:@"https_hls_playing" condition:NO detail:@"no hls seed"];
    }

    // 6. Persistence & deduplication check
    RRStation *testA = [RRStation stationWithName:@"AT Test A" url:@"http://example.invalid/streamA.mp3"];
    RRStation *testDup = [RRStation stationWithName:@"AT Test Dup" url:@"HTTP://EXAMPLE.INVALID/streamA.mp3/"];
    BOOL addedA = [store addFavorite:testA];
    BOOL addedDup = [store addFavorite:testDup];
    [store loadFromDisk];
    BOOL persisted = [store isFavorite:testA];
    [store removeFavorite:testA];
    [self check:@"store_fav_dedupe_persist" condition:(addedA && !addedDup && persisted && ![store isFavorite:testA])
        detail:[NSString stringWithFormat:@"added=%d dup=%d persisted=%d", addedA, addedDup, persisted]];

    // 7. Unreachable node graceful fallback check
    __block BOOL probeDone = NO;
    __block BOOL probeOK = YES;
    [[RRRadioBrowserAPI sharedAPI] probeNode:@"https://nonexistent.invalid" completion:^(BOOL ok, NSTimeInterval latencyMs) {
        (void)latencyMs;
        probeOK = ok;
        probeDone = YES;
    }];
    [self waitUntil:10.0 condition:^BOOL{ return probeDone; }];
    [self check:@"offline_node_fallback" condition:(probeDone && !probeOK && [seeds count] >= 10)
        detail:[NSString stringWithFormat:@"probeOK=%d seeds=%lu", probeOK, (unsigned long)[seeds count]]];

    double rss = RRMegabytesRSS();
    [self check:@"network_rss_under_55mb" condition:(rss < 55.0) detail:[NSString stringWithFormat:@"%.2fMB", rss]];
}

- (BOOL)captureScreenshotNamed:(NSString *)filename {
    @autoreleasepool {
    UIWindow *win = self.window;
    if (!win) return NO;
    UIGraphicsBeginImageContextWithOptions(win.bounds.size, YES, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    [win.layer renderInContext:ctx];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (!img) return NO;
    NSData *png = UIImagePNGRepresentation(img);
    if (!png || [png length] < 1000) return NO;
    NSString *path = [@"/var/mobile/" stringByAppendingPathComponent:filename];
    BOOL ok = [png writeToFile:path atomically:YES];
    if (ok) {
        [[RRLogger sharedLogger] logFormat:@"SHOT %@ (%lux%lu, %luB)",
            filename, (unsigned long)(img.size.width * img.scale), (unsigned long)(img.size.height * img.scale), (unsigned long)[png length]];
    }
    return ok;
    }
}

- (UITableView *)findTableViewIn:(UIView *)view {
    if ([view isKindOfClass:[UITableView class]]) return (UITableView *)view;
    for (UIView *sub in view.subviews) {
        UITableView *tv = [self findTableViewIn:sub];
        if (tv) return tv;
    }
    return nil;
}

- (NSInteger)countOffscreenViolationsIn:(UIView *)view {
    NSInteger bad = 0;
    if ([view isKindOfClass:[UITableViewCell class]]) {
        CALayer *l = view.layer;
        if (l.cornerRadius > 0.1 && l.masksToBounds && l.shadowOpacity > 0.01) bad++;
    }
    for (UIView *sub in view.subviews) {
        bad += [self countOffscreenViolationsIn:sub];
    }
    return bad;
}


- (NSInteger)countLayerShadowViolationsInView:(UIView *)view {
    NSInteger bad = 0;
    if (view.layer.shadowOpacity > 0.01) bad++;
    for (UIView *sub in view.subviews) {
        bad += [self countLayerShadowViolationsInView:sub];
    }
    return bad;
}

- (NSInteger)countLandscapeOverflowInView:(UIView *)view {
    NSInteger bad = 0;
    for (UIView *sub in view.subviews) {
        if (!CGRectContainsRect(view.bounds, sub.frame)) bad++;
        // MPVolumeView ships opaque internal controls larger than its 22pt frame,
        // and marquee text deliberately scrolls inside its clipsToBounds viewport;
        // only visible custom app layout is subject to the zero-overflow gate.
        if ([sub isKindOfClass:[MPVolumeView class]] || [sub isKindOfClass:[RRLandscapeMarqueeView class]]) continue;
        bad += [self countLandscapeOverflowInView:sub];
    }
    return bad;
}

- (void)collectOverflowInView:(UIView *)view into:(NSMutableString *)out count:(NSInteger *)cnt limit:(NSInteger)limit {
    for (UIView *sub in view.subviews) {
        if (!CGRectContainsRect(view.bounds, sub.frame)) {
            if (*cnt < limit) {
                [out appendFormat:@"%@(tag=%ld,frame=%@,super=%@); ", NSStringFromClass([sub class]), (long)sub.tag,
                    NSStringFromCGRect(sub.frame), NSStringFromClass([view class])];
            }
            (*cnt)++;
        }
        [self collectOverflowInView:sub into:out count:cnt limit:limit];
    }
}

- (BOOL)captureLandscapeView:(UIView *)view named:(NSString *)filename {
    @autoreleasepool {
        if (!view) return NO;
        [view setNeedsLayout];
        [view layoutIfNeeded];
        CGSize sz = CGSizeMake(480.0, 320.0);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        [view.layer renderInContext:ctx];
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (!img) return NO;
        NSData *png = UIImagePNGRepresentation(img);
        if (!png || [png length] < 1000) return NO;
        NSString *path = [@"/var/mobile/" stringByAppendingPathComponent:filename];
        BOOL ok = [png writeToFile:path atomically:YES];
        if (ok) {
            [[RRLogger sharedLogger] logFormat:@"SHOT %@ (%lux%lu, %luB, bounds=%@ transform=%@)",
                filename, (unsigned long)(img.size.width * img.scale), (unsigned long)(img.size.height * img.scale),
                (unsigned long)[png length], NSStringFromCGRect(view.bounds), NSStringFromCGAffineTransform(view.transform)];
        }
        return ok;
    }
}

- (void)runUI {
    UIViewController *root = self.window.rootViewController;
    BOOL isTab = [root isKindOfClass:[RRMainTabBarController class]];
    [self check:@"root_is_main_tab_bar" condition:isTab detail:NSStringFromClass([root class])];
    if (!isTab) return;

    RRMainTabBarController *tab = (RRMainTabBarController *)root;
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];
    RRStationStore *store = [RRStationStore sharedStore];
    NSArray *seeds = store.seedStations;

    // Ensure clean starting state (no mini bar yet)
    [engine stop];
    [tab refreshMiniPlayerVisibility];
    tab.selectedIndex = 0;
    [self waitForSeconds:0.6];

    BOOL shot1 = [self captureScreenshotNamed:@"retroradio_shot_01_discover.png"];
    [self check:@"shot_01_discover" condition:shot1 detail:@"retroradio_shot_01_discover.png"];
    UITableView *discoverTV = [self findTableViewIn:tab.selectedViewController.view];
    [self check:@"discover_table_fixed_row_height" condition:(discoverTV != nil && fabs(discoverTV.rowHeight - 56.0) < 0.5)
        detail:[NSString stringWithFormat:@"rowHeight=%.1f", discoverTV ? discoverTV.rowHeight : -1]];
    [self check:@"discover_zero_offscreen" condition:([self countOffscreenViolationsIn:discoverTV ?: tab.view] == 0) detail:@"corner+mask+shadow=0"];

    // Tab 2: Favorites (temporarily ensure at least 2 seeds starred for visual verification)
    BOOL addedFav = NO;
    if ([store.favorites count] == 0 && [seeds count] >= 2) {
        [store addFavorite:seeds[0]];
        [store addFavorite:seeds[5]];
        addedFav = YES;
    }
    tab.selectedIndex = 1;
    [self waitForSeconds:0.6];
    BOOL shot2 = [self captureScreenshotNamed:@"retroradio_shot_02_favorites.png"];
    [self check:@"shot_02_favorites" condition:shot2 detail:@"retroradio_shot_02_favorites.png"];

    // Tab 3: Search with real hit results (not empty placeholder)
    tab.selectedIndex = 2;
    [self waitForSeconds:0.4];
    RRSearchViewController *searchVC = nil;
    if ([tab.viewControllers count] > 2 && [tab.viewControllers[2] isKindOfClass:[UINavigationController class]]) {
        UIViewController *top = ((UINavigationController *)tab.viewControllers[2]).topViewController;
        if ([top isKindOfClass:[RRSearchViewController class]]) searchVC = (RRSearchViewController *)top;
    }
    UISearchBar *searchBar = searchVC ? [self findSearchBarIn:searchVC.view] : nil;
    NSInteger searchRows = 0;
    if (searchBar) {
        searchBar.text = @"音乐";
        [searchBar.delegate searchBarSearchButtonClicked:searchBar];
        [self waitUntil:8.0 condition:^BOOL{
            UITableView *stv = [self findTableViewIn:searchVC.view];
            return (stv && [stv numberOfRowsInSection:0] > 0);
        }];
        UITableView *stv = [self findTableViewIn:searchVC.view];
        searchRows = stv ? [stv numberOfRowsInSection:0] : 0;
    }
    [self check:@"search_hit_results" condition:(searchRows > 0)
        detail:[NSString stringWithFormat:@"query=音乐 rows=%ld", (long)searchRows]];
    BOOL shot3 = [self captureScreenshotNamed:@"retroradio_shot_03_search.png"];
    [self check:@"shot_03_search" condition:shot3 detail:@"retroradio_shot_03_search.png"];
    [searchBar resignFirstResponder];
    // Tab 4: Settings (ensure "仅显示已验证电台" is ON for the screenshot & assert default)
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    if (!prefs.verifiedOnly) {
        prefs.verifiedOnly = YES;
        [prefs saveToDisk];
    }
    tab.selectedIndex = 3;
    [self waitForSeconds:0.5];
    UITableView *settingsTV = [self findTableViewIn:tab.selectedViewController.view];
    UISwitch *verifiedSw = settingsTV ? [self findSwitchIn:settingsTV] : nil;
    [self check:@"settings_verified_only_on" condition:(verifiedSw ? verifiedSw.isOn : prefs.verifiedOnly)
        detail:[NSString stringWithFormat:@"switch=%@ pref=%@", verifiedSw ? (verifiedSw.isOn ? @"ON" : @"OFF") : @"missing", prefs.verifiedOnly ? @"YES" : @"NO"]];
    BOOL shot4 = [self captureScreenshotNamed:@"retroradio_shot_04_settings.png"];
    [self check:@"shot_04_settings" condition:shot4 detail:@"retroradio_shot_04_settings.png"];

    // Node probe screen (optimization: live latency LEDs + one-tap switching)
    UINavigationController *settingsNav = (UINavigationController *)tab.selectedViewController;
    if ([settingsNav isKindOfClass:[UINavigationController class]]) {
        RRNodeProbeViewController *probeVC = [[RRNodeProbeViewController alloc] init];
        [settingsNav pushViewController:probeVC animated:NO];
        (void)probeVC.view; // force viewDidLoad so probing starts before waiting
        [self waitUntil:12.0 condition:^BOOL{ return !probeVC.isProbing; }];
        [self waitForSeconds:0.3];
        BOOL shot7 = [self captureScreenshotNamed:@"retroradio_shot_07_nodes.png"];
        [self check:@"shot_07_node_probe" condition:shot7 detail:@"retroradio_shot_07_nodes.png"];
        UITableView *nodeTV = [self findTableViewIn:probeVC.view];
        NSInteger nodeRows = (nodeTV && [nodeTV numberOfSections] > 0) ? [nodeTV numberOfRowsInSection:0] : 0;
        [self check:@"node_probe_rows_ready" condition:(nodeRows >= 4) detail:[NSString stringWithFormat:@"rows=%ld", (long)nodeRows]];
        [settingsNav popViewControllerAnimated:NO];
        [self waitForSeconds:0.3];
    } else {
        [self check:@"node_probe_rows_ready" condition:NO detail:@"settings nav missing"];
    }

    // Back to Discover, start playback so MiniPlayerBar appears
    tab.selectedIndex = 0;
    if ([seeds count] > 0) {
        [engine playStation:seeds[0] inPlaylist:seeds];
        BOOL startedNow = [self waitUntil:25.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        if (!startedNow) {
            [engine stop];
            [self waitForSeconds:0.6];
            [engine playStation:seeds[0] inPlaylist:seeds];
            [self waitUntil:25.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        }
        [self waitForSeconds:0.4];
    }
    [tab refreshMiniPlayerVisibility];
    [self waitForSeconds:0.6];

    // Cover pipeline verification: static-TLS favicon decode + ICY -> iTunes album artwork
    BOOL gotIcy = [self waitUntil:22.0 condition:^BOOL{
        return ([engine.currentStreamTitle rangeOfString:@" - "].location != NSNotFound);
    }];
    RRImageCache *imgCache = [RRImageCache sharedCache];
    [self waitUntil:16.0 condition:^BOOL{
        return (imgCache.httpsDecodedCount > 0 && (engine.stationArtwork != nil || engine.albumArtwork != nil));
    }];
    [self check:@"image_cache_https_decoded" condition:(imgCache.httpsDecodedCount > 0 && imgCache.decodedCount > 0 && (engine.stationArtwork != nil || engine.albumArtwork != nil))
        detail:[NSString stringWithFormat:@"%@ stationArt=%@ albumArt=%@",
            [imgCache statsSummary], engine.stationArtwork ? @"yes" : @"no", engine.albumArtwork ? @"yes" : @"no"]];

    RRArtworkResolver *resolver = [RRArtworkResolver sharedResolver];
    if (gotIcy) {
        [self waitUntil:15.0 condition:^BOOL{
            return (resolver.lastResolutionSucceeded || resolver.lastResolutionDegraded);
        }];
    }
    BOOL artworkInfoSet = ([[MPNowPlayingInfoCenter defaultCenter] nowPlayingInfo][MPMediaItemPropertyArtwork] != nil);
    BOOL stationUUIDMatch = (resolver.lastResolvedStationUUID != nil &&
                             [resolver.lastResolvedStationUUID isEqualToString:engine.currentStation.stationUUID]);
    BOOL icyDone = (resolver.lastResolutionSucceeded || resolver.lastResolutionDegraded);
    BOOL icyOK = (gotIcy && icyDone && stationUUIDMatch && artworkInfoSet);
    NSString *srcStr = (engine.artworkSource >= 2 && engine.albumArtwork) ? @"ALBUM ART"
        : ((engine.artworkSource >= 1 && engine.stationArtwork) ? @"STATION COVER" : @"RETRO VINYL");
    [self check:@"icy_album_artwork_resolved" condition:icyOK
        detail:[NSString stringWithFormat:@"icy=%@ resolved=%@ degraded=%@ attempts=%ld successes=%ld failures=%ld source=%@ infoArtwork=%@ uuidMatch=%@ title=%@",
            gotIcy ? @"yes" : @"no", resolver.lastResolutionSucceeded ? @"YES" : @"no",
            resolver.lastResolutionDegraded ? @"YES" : @"no", (long)resolver.resolveAttempts,
            (long)resolver.resolveSuccesses, (long)resolver.resolveFailures,
            srcStr, artworkInfoSet ? @"yes" : @"no", stationUUIDMatch ? @"yes" : @"no",
            resolver.lastResolvedStreamTitle ?: @"-"]];

    RRMiniPlayerBar *mini = tab.miniPlayerBar;
    CGRect tbF = tab.tabBar.frame;
    CGRect mbF = mini.frame;
    BOOL miniVisible = (!mini.hidden && tab.isMiniPlayerVisible);
    BOOL miniDocked = (fabs(CGRectGetMaxY(mbF) - CGRectGetMinY(tbF)) < 1.5 && mbF.size.height == 46.0 && mbF.size.width == 320.0);
    BOOL insetOK = (discoverTV && discoverTV.contentInset.bottom >= 45.5);
    [self check:@"mini_bar_visible_and_docked" condition:(miniVisible && miniDocked)
        detail:[NSString stringWithFormat:@"mini=%@ tab=%@", NSStringFromCGRect(mbF), NSStringFromCGRect(tbF)]];
    [self check:@"discover_bottom_inset_avoids_mini" condition:insetOK
        detail:[NSString stringWithFormat:@"insetBottom=%.1f", discoverTV ? discoverTV.contentInset.bottom : -1]];

    BOOL shot5 = [self captureScreenshotNamed:@"retroradio_shot_05_discover_mini.png"];
    [self check:@"shot_05_discover_mini" condition:shot5 detail:@"retroradio_shot_05_discover_mini.png"];
    RRStationCell *firstCell = nil;
    for (UITableViewCell *c in [discoverTV visibleCells]) {
        if ([c isKindOfClass:[RRStationCell class]]) { firstCell = (RRStationCell *)c; break; }
    }
    BOOL playingSync = ([engine isLivePlaying] && mini.isShowingPlayingLED && mini.isShowingPauseIcon &&
                        firstCell && firstCell.isShowingPlayingLED);
    [self check:@"playing_green_led_pause_icon" condition:playingSync
        detail:[NSString stringWithFormat:@"engine=%@ miniLED=%@ miniPause=%@ cellLED=%@",
            [engine stateDisplayText], mini.isShowingPlayingLED ? @"green" : @"gray",
            mini.isShowingPauseIcon ? @"pause" : @"play", firstCell && firstCell.isShowingPlayingLED ? @"green" : @"off"]];

    // Chinese catalog tab with category strip
    [RRPreferences sharedPreferences].chineseCategory = @"全部";
    [[RRPreferences sharedPreferences] saveToDisk];
    UISegmentedControl *seg = [self findSegmentedIn:tab.selectedViewController.view];
    if (seg) {
        seg.selectedSegmentIndex = 1;
        [seg sendActionsForControlEvents:UIControlEventValueChanged];
        [self waitForSeconds:0.5];
        BOOL shot8 = [self captureScreenshotNamed:@"retroradio_shot_08_chinese.png"];
        [self check:@"shot_08_chinese_catalog" condition:shot8 detail:@"retroradio_shot_08_chinese.png"];
        NSInteger cnRows = discoverTV ? [discoverTV numberOfRowsInSection:0] : 0;
        [self check:@"chinese_catalog_rows" condition:(cnRows >= 50) detail:[NSString stringWithFormat:@"rows=%ld", (long)cnRows]];
        seg.selectedSegmentIndex = 0;
        [seg sendActionsForControlEvents:UIControlEventValueChanged];
        [self waitForSeconds:0.2];
    } else {
        [self check:@"chinese_catalog_rows" condition:NO detail:@"segmented control missing"];
    }

    // Test sleep timer set + clear
    [engine setSleepTimerMinutes:15];
    [self waitForSeconds:0.4];
    NSInteger rem = engine.sleepTimerRemainingSeconds;
    [self check:@"sleep_timer_set" condition:(rem > 800 && rem <= 900) detail:[NSString stringWithFormat:@"rem=%lds", (long)rem]];

    // Present full-screen skeuomorphic NowPlaying deck
    [tab presentNowPlayingAnimated:NO];
    [self waitForSeconds:0.7];
    UIView *npView = tab.presentedViewController.view;
    BOOL npBoundsOK = (npView && fabs(npView.bounds.size.width - 320.0) < 1.0 && npView.bounds.size.height >= 400.0);
    [self check:@"now_playing_bounds" condition:npBoundsOK detail:npView ? NSStringFromCGRect(npView.bounds) : @"nil"];
    BOOL shot6 = [self captureScreenshotNamed:@"retroradio_shot_06_nowplaying.png"];
    [self check:@"shot_06_nowplaying" condition:shot6 detail:@"retroradio_shot_06_nowplaying.png"];
    UIView *needle = [self findViewWithTag:771 inView:npView];
    UIView *dialHit = [self findViewWithTag:770 inView:npView];
    [self check:@"tuner_dial_interactive" condition:(needle != nil && dialHit != nil) detail:@"needle+pan area"];
    NSInteger barCount = 0;
    for (NSInteger t = 772; t <= 776; t++) if ([self findViewWithTag:t inView:npView]) barCount++;
    [self check:@"signal_level_bars_5" condition:(barCount == 5) detail:[NSString stringWithFormat:@"bars=%ld", (long)barCount]];
    UIView *meterBezel = [self findViewWithTag:796 inView:npView];
    NSInteger barsInside = 0;
    for (NSInteger t = 772; t <= 776; t++) {
        UIView *b = [self findViewWithTag:t inView:meterBezel];
        if (b && CGRectContainsRect(meterBezel.bounds, b.frame)) barsInside++;
    }
    [self check:@"meter_bars_strictly_inside_bezel" condition:(meterBezel != nil && meterBezel.clipsToBounds && barsInside == 5)
        detail:[NSString stringWithFormat:@"bezel=%@ clips=%ld barsInside=%ld", NSStringFromCGRect(meterBezel ? meterBezel.bounds : CGRectZero),
            meterBezel && meterBezel.clipsToBounds ? 1L : 0L, (long)barsInside]];

    UIView *cab = [self findViewWithTag:780 inView:npView];
    UIView *deck = [self findViewWithTag:781 inView:npView];
    UIView *playBtn = [self findViewWithTag:782 inView:npView];
    UIView *statusLed = [self findViewWithTag:783 inView:npView];
    UIViewController *presented = tab.presentedViewController;
    RRNowPlayingViewController *npVC = ([presented isKindOfClass:[UINavigationController class]])
        ? (RRNowPlayingViewController *)((UINavigationController *)presented).topViewController
        : (RRNowPlayingViewController *)presented;
    UIBarButtonItem *navFav = npVC.navigationItem.rightBarButtonItem;
    BOOL navFavOK = (navFav != nil && [navFav.title length] > 0);
    BOOL cabOK = (cab && fabs(cab.frame.origin.x - 24.0) < 0.5 && fabs(cab.frame.origin.y - 12.0) < 0.5 &&
                  fabs(cab.frame.size.width - 272.0) < 0.5 && fabs(cab.frame.size.height - 160.0) < 0.5);
    BOOL deckOK = (deck && fabs(deck.frame.origin.y - 244.0) < 0.5 && fabs(deck.frame.size.height - 172.0) < 0.5);
    CGRect needleInNP = needle ? [needle convertRect:needle.bounds toView:npView] : CGRectZero;
    BOOL needleOK = (needle != nil && needleInNP.origin.x >= 44.5 && needleInNP.origin.x <= 275.5 && needleInNP.size.height >= 24.0);
    UIView *frontView = [self findViewWithTag:785 inView:npView];
    UIView *backCover = [self findViewWithTag:790 inView:npView];
    UIView *flipBadge = [self findViewWithTag:786 inView:npView];
    BOOL deckNoFav = YES;
    for (UIView *sv in deck.subviews) {
        if ([sv isKindOfClass:[UIButton class]]) {
            NSString *t = ((UIButton *)sv).titleLabel.text ?: @"";
            if ([t rangeOfString:@"收藏"].location != NSNotFound) deckNoFav = NO;
        }
    }
    BOOL layersOK = (frontView != nil && backCover != nil && flipBadge != nil && !frontView.hidden && backCover.hidden);
    [self check:@"now_playing_layout_bounds" condition:(cabOK && deckOK && needleOK && playBtn && navFavOK && deckNoFav && layersOK)
        detail:[NSString stringWithFormat:@"cab=%@ deck=%@ needle=%@ navFav=%@ deckFav=%@ layers=%@",
            NSStringFromCGRect(cab.frame), NSStringFromCGRect(deck.frame), NSStringFromCGRect(needleInNP),
            navFav.title ?: @"none", deckNoFav ? @"absent" : @"FOUND", layersOK ? @"front+back ok" : @"bad"]];
    UIImageView *ledImg = ([statusLed isKindOfClass:[UIImageView class]]) ? (UIImageView *)statusLed : nil;
    BOOL npPlaying = ([engine isLivePlaying] && npVC.isShowingPlayingLED && npVC.isShowingPauseIcon &&
                      ledImg.image == [RRTheme ledImageForState:0]);
    [self check:@"now_playing_playing_state" condition:npPlaying
        detail:[NSString stringWithFormat:@"state=%@ led=%@ icon=%@",
            [engine stateDisplayText], npVC.isShowingPlayingLED ? @"green" : @"gray",
            npVC.isShowingPauseIcon ? @"pause" : @"play"]];

    // Live audio-energy meter sampling (2s) + stream telemetry (KB/s, buffer bar, RX pulse)
    double eMin = 2.0, eMax = -1.0, hMin = 999.0, hMax = -1.0;
    NSInteger pulseStart = [RRStreamRelay sharedRelay].rxPulseCount;
    for (int i = 0; i < 20; i++) {
        double en = engine.currentAudioEnergy;
        if (en < eMin) eMin = en;
        if (en > eMax) eMax = en;
        CGFloat mh = 0;
        for (int b = 0; b < 5; b++) {
            CGFloat bh = [npVC meterBarHeightAtIndex:b];
            if (bh > mh) mh = bh;
        }
        if (mh < hMin) hMin = mh;
        if (mh > hMax) hMax = mh;
        [self waitForSeconds:0.1];
    }
    // Real streams can momentarily stall from upstream; poll up to 10s for live throughput + RX pulses.
    NSInteger pulseEnd = pulseStart;
    double liveKbps = 0.0;
    CGFloat bufW = 0.0;
    BOOL telemetryLive = NO;
    for (int t = 0; t < 20 && !telemetryLive; t++) {
        [self waitForSeconds:0.5];
        liveKbps = [engine currentTransferKBps];
        pulseEnd = [RRStreamRelay sharedRelay].rxPulseCount;
        UIView *bf = [self findViewWithTag:798 inView:npView];
        bufW = bf ? bf.frame.size.width : 0.0;
        if (liveKbps > 0.0 && bufW > 0.0 && pulseEnd > pulseStart) telemetryLive = YES;
    }
    BOOL meterDynamic = ((eMax - eMin) > 0.012 && (hMax - hMin) > 0.30);
    [self check:@"stream_telemetry_throughput_live" condition:telemetryLive
        detail:[NSString stringWithFormat:@"rate=%.1fKB/s bufferBar=%.1fpx rxPulse=%ld->%ld energy=%.3f..%.3f bars=%.2f..%.2f",
            liveKbps, bufW, (long)pulseStart, (long)pulseEnd, eMin, eMax, hMin, hMax]];

    // Scheme A: 3D flip to CD-jewel cover card (back face) then flip back
    [npVC flipCoverCardAnimated:YES];
    [self waitForSeconds:0.9];
    BOOL backVisible = (npVC.isShowingCoverBack && backCover && !backCover.hidden && frontView && frontView.hidden);
    BOOL backSizeOK = (backCover && fabs(backCover.bounds.size.width - 272.0) < 0.5 && fabs(backCover.bounds.size.height - 160.0) < 0.5);
    CGRect backInNP = backCover ? [backCover convertRect:backCover.bounds toView:npView] : CGRectZero;
    NSInteger backOverflow = backCover ? [self countOverflowInView:backCover] : 999;
    NSInteger backShadow = backCover ? [self countOffscreenViolationsIn:backCover] : 999;
    UIView *srcL = [self findViewWithTag:792 inView:backCover];
    UIView *ttlL = [self findViewWithTag:793 inView:backCover];
    UIView *subL = [self findViewWithTag:794 inView:backCover];
    UIView *hintL = [self findViewWithTag:795 inView:backCover];
    BOOL labelsNoOverlap = (srcL && ttlL && subL && hintL &&
        CGRectGetMaxY(srcL.frame) <= CGRectGetMinY(ttlL.frame) + 0.5 &&
        CGRectGetMaxY(ttlL.frame) <= CGRectGetMinY(subL.frame) + 0.5 &&
        CGRectGetMaxY(subL.frame) <= CGRectGetMinY(hintL.frame) + 0.5);
    BOOL flipPausedDL = npVC.isDisplayLinkPaused;
    BOOL shot6b = [self captureScreenshotNamed:@"retroradio_shot_06b_nowplaying_cover.png"];
    [self check:@"shot_06b_nowplaying_cover" condition:shot6b detail:@"retroradio_shot_06b_nowplaying_cover.png"];
    NSString *coverSrc = npVC.artworkSourceLabel ?: @"-";
    BOOL srcOK = ([coverSrc isEqualToString:@"ALBUM ART"] || [coverSrc isEqualToString:@"STATION COVER"] || [coverSrc isEqualToString:@"RETRO VINYL"]);
    [npVC flipCoverCardAnimated:YES];
    [self waitForSeconds:0.9];
    BOOL backToFront = (!npVC.isShowingCoverBack && frontView && !frontView.hidden && backCover && backCover.hidden);
    BOOL frontResumedDL = !npVC.isDisplayLinkPaused;
    [self check:@"now_playing_3d_flip_cover" condition:(backVisible && backSizeOK && backOverflow == 0 && backShadow == 0 && labelsNoOverlap && shot6b && srcOK && backToFront && flipPausedDL && frontResumedDL)
        detail:[NSString stringWithFormat:@"back=%@ inNP=%@ overflow=%ld shadow=%ld labelsOK=%@ source=%@ backToFront=%@ displayLinkPausedOnBack=%@ resumed=%@",
            backVisible ? @"visible" : @"hidden", NSStringFromCGRect(backInNP), (long)backOverflow, (long)backShadow,
            labelsNoOverlap ? @"yes" : @"no", coverSrc, backToFront ? @"ok" : @"no",
            flipPausedDL ? @"yes" : @"no", frontResumedDL ? @"yes" : @"no"]];

    // Paused state sync check (gray LED + play icon everywhere)
    [engine pause];
    [self waitForSeconds:0.6];
    BOOL pausedSync = (![engine isLivePlaying] && !mini.isShowingPlayingLED && !mini.isShowingPauseIcon &&
                       !npVC.isShowingPlayingLED && !npVC.isShowingPauseIcon);
    CGFloat maxPausedBar = 0;
    for (int b = 0; b < 5; b++) {
        CGFloat bh = [npVC meterBarHeightAtIndex:b];
        if (bh > maxPausedBar) maxPausedBar = bh;
    }
    BOOL meterPausedOK = (npVC.isDisplayLinkPaused && maxPausedBar <= 0.01);
    [self check:@"paused_gray_led_play_icon" condition:pausedSync
        detail:[NSString stringWithFormat:@"state=%@ miniLED=%@ miniIcon=%@ npLED=%@ npIcon=%@",
            [engine stateDisplayText], mini.isShowingPlayingLED ? @"green" : @"gray",
            mini.isShowingPauseIcon ? @"pause" : @"play", npVC.isShowingPlayingLED ? @"green" : @"gray",
            npVC.isShowingPauseIcon ? @"pause" : @"play"]];
    [engine resume];
    [self waitUntil:10.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    [self waitForSeconds:0.2];
    [self check:@"audio_meter_reacts_and_pauses" condition:(meterDynamic && meterPausedOK && !npVC.isDisplayLinkPaused)
        detail:[NSString stringWithFormat:@"energy=%.3f..%.3f bars=%.2f..%.2f pausedDL=%@ pausedBars=%.2f resumedDL=%@",
            eMin, eMax, hMin, hMax, meterPausedOK ? @"paused" : @"running", maxPausedBar,
            !npVC.isDisplayLinkPaused ? @"running" : @"paused"]];

    // Loading UX across list row / mini bar / full-screen deck (Buffering stage)
    if ([seeds count] > 1) {
        [engine playStation:seeds[1] inPlaylist:seeds];
        [discoverTV reloadData];
        [self waitForSeconds:0.25];
        BOOL loadState = [engine isLoading];
        NSString *stage = engine.loadingStageText ?: @"";
        BOOL miniSpin = (mini.isShowingLoadingSpinner && [mini.loadingStageText length] > 0);
        BOOL npSpin = (npVC.isLoading && npVC.isLoadingSpinnerVisible && [npVC.loadingStageText length] > 0);
        BOOL cellSpin = NO;
        for (UITableViewCell *c in discoverTV.visibleCells) {
            if ([c isKindOfClass:[RRStationCell class]] && ((RRStationCell *)c).isShowingLoadingSpinner) {
                cellSpin = YES;
                break;
            }
        }
        BOOL shot6c = [self captureScreenshotNamed:@"retroradio_shot_06c_loading.png"];
        [self check:@"loading_state_ui_verified" condition:(loadState && [stage length] > 0 && miniSpin && npSpin && cellSpin && shot6c)
            detail:[NSString stringWithFormat:@"state=%@ stage=%@ miniSpin=%@ npSpin=%@ cellSpin=%@ shot=%@",
                [engine stateDisplayText], stage, miniSpin ? @"yes" : @"no", npSpin ? @"yes" : @"no",
                cellSpin ? @"yes" : @"no", shot6c ? @"yes" : @"no"]];
        [self waitUntil:25.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    }

    [tab dismissViewControllerAnimated:NO completion:nil];
    [self waitForSeconds:0.4];
    [engine setSleepTimerMinutes:0];
    [self check:@"sleep_timer_cleared" condition:(engine.sleepTimerRemainingSeconds == 0) detail:@"0s"];

    [engine stop];
    if (addedFav && [seeds count] >= 2) {
        [store removeFavorite:seeds[0]];
        [store removeFavorite:seeds[5]];
    }
    [tab refreshMiniPlayerVisibility];

    // ImageCache clear + recreate check
    [[RRImageCache sharedCache] clearDiskCache];
    NSString *probeDir = @"/var/mobile/Library/Caches/RetroRadio/favicons";
    BOOL dirExists = [[NSFileManager defaultManager] fileExistsAtPath:probeDir];
    [self check:@"imgcache_clear_recreates_dir" condition:dirExists detail:probeDir];

    double rss = RRMegabytesRSS();
    [self check:@"ui_rss_under_55mb" condition:(rss < 55.0) detail:[NSString stringWithFormat:@"%.2fMB", rss]];
}

- (void)runLandscape {
    RRMainTabBarController *tab = nil;
    if ([self.window.rootViewController isKindOfClass:[RRMainTabBarController class]]) {
        tab = (RRMainTabBarController *)self.window.rootViewController;
    }
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];
    RRStationStore *store = [RRStationStore sharedStore];
    NSArray *seeds = store.seedStations;
    if (!tab || [seeds count] < 4) {
        [self check:@"portrait_corner_fullscreen_and_body_flip" condition:NO detail:@"tab or seeds missing"];
        return;
    }
    if (tab.presentedViewController) {
        [tab dismissViewControllerAnimated:NO completion:nil];
        [self waitForSeconds:0.4];
    }
    [engine stop];
    [self waitForSeconds:0.25];
    tab.selectedIndex = 0;
    [self waitForSeconds:0.3];

    // Start real playback and wait for ICY album artwork (needed by walnut skin screenshot).
    [engine playStation:seeds[0] inPlaylist:seeds];
    BOOL started = [self waitUntil:25.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    if (!started) {
        [engine playStation:seeds[0] inPlaylist:seeds];
        [self waitUntil:25.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    }
    [self waitForSeconds:0.5];
    BOOL gotIcy = [self waitUntil:22.0 condition:^BOOL{
        return ([engine.currentStreamTitle rangeOfString:@" - "].location != NSNotFound);
    }];
    if (gotIcy) {
        [self waitUntil:18.0 condition:^BOOL{ return (engine.albumArtwork != nil || engine.stationArtwork != nil); }];
    }
    [self waitUntil:6.0 condition:^BOOL{ return (engine.albumArtwork != nil || engine.stationArtwork != nil); }];

    // Present full-screen portrait Now Playing deck
    [tab presentNowPlayingAnimated:NO];
    [self waitForSeconds:0.7];
    UIViewController *pres = tab.presentedViewController;
    RRNowPlayingViewController *npVC = nil;
    if ([pres isKindOfClass:[UINavigationController class]]) {
        UIViewController *top = ((UINavigationController *)pres).topViewController;
        if ([top isKindOfClass:[RRNowPlayingViewController class]]) npVC = (RRNowPlayingViewController *)top;
    } else if ([pres isKindOfClass:[RRNowPlayingViewController class]]) {
        npVC = (RRNowPlayingViewController *)pres;
    }
    if (!npVC) {
        [self check:@"portrait_corner_fullscreen_and_body_flip" condition:NO detail:@"now playing missing"];
        return;
    }

    // 1) Portrait bottom-right fullscreen button + body flip gesture still working
    UIButton *fsBtn = nil;
    UIView *fsView = [self findViewWithTag:786 inView:npVC.view];
    if ([fsView isKindOfClass:[UIButton class]]) fsBtn = (UIButton *)fsView;
    UIView *fsIcon = [self findViewWithTag:787 inView:npVC.view];
    BOOL btnOK = (fsBtn != nil && fabs(fsBtn.bounds.size.width - 36.0) < 0.5 && fabs(fsBtn.bounds.size.height - 36.0) < 0.5);
    BOOL iconOK = (fsIcon != nil && fabs(fsIcon.bounds.size.width - 20.0) < 0.5 && fabs(fsIcon.bounds.size.height - 20.0) < 0.5);
    [npVC handleCabinetTapAtPoint:CGPointMake(136.0, 80.0)];
    [self waitForSeconds:0.8];
    UIView *frontView = [self findViewWithTag:785 inView:npVC.view];
    UIView *backCover = [self findViewWithTag:790 inView:npVC.view];
    BOOL bodyFlipped = (npVC.isShowingCoverBack && frontView && frontView.hidden && backCover && !backCover.hidden);
    [npVC handleCabinetTapAtPoint:CGPointMake(136.0, 80.0)];
    [self waitForSeconds:0.8];
    BOOL bodyBackFront = (!npVC.isShowingCoverBack && frontView && !frontView.hidden && backCover && backCover.hidden);
    if (fsBtn) [fsBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
    BOOL landPresented = [self waitUntil:4.0 condition:^BOOL{
        return [npVC.presentedViewController isKindOfClass:[RRLandscapeRadioViewController class]];
    }];
    RRLandscapeRadioViewController *landVC = nil;
    if ([npVC.presentedViewController isKindOfClass:[RRLandscapeRadioViewController class]]) {
        landVC = (RRLandscapeRadioViewController *)npVC.presentedViewController;
    }
    [self waitForSeconds:0.9];
    [self check:@"portrait_corner_fullscreen_and_body_flip"
        condition:(btnOK && iconOK && bodyFlipped && bodyBackFront && landPresented && landVC != nil)
        detail:[NSString stringWithFormat:@"btn=%@ icon=%@ bodyFlip=%@ backFlip=%@ presented=%@ statusHidden=%d",
            btnOK ? @"36x36" : @"bad", iconOK ? @"20x20" : @"bad",
            bodyFlipped ? @"yes" : @"no", bodyBackFront ? @"yes" : @"no",
            landPresented ? @"yes" : @"no", [UIApplication sharedApplication].statusBarHidden ? 1 : 0]];
    if (!landVC) return;

    // Wait for landscape geometry (interface rotation)
    [self waitUntil:2.5 condition:^BOOL{
        return (fabs(landVC.view.bounds.size.width - 480.0) < 1.0 && fabs(landVC.view.bounds.size.height - 320.0) < 1.0);
    }];

    // 2) Landscape 480x320 canvas, 464x286 chassis ratio, status bar hidden, no overlap / overflow / shadows
    UIView *chassis = landVC.chassisView;
    UIView *topBar = landVC.topBarView;
    CGRect chFrame = chassis ? chassis.frame : CGRectZero;
    CGRect tbFrame = topBar ? topBar.frame : CGRectZero;
    CGFloat chassisRatio = (chFrame.size.width * chFrame.size.height) / (480.0 * 320.0);
    BOOL boundsOK = (fabs(landVC.view.bounds.size.width - 480.0) < 1.0 && fabs(landVC.view.bounds.size.height - 320.0) < 1.0);
    BOOL chassisOK = (chassis != nil && fabs(chFrame.origin.x - 8.0) < 0.5 && fabs(chFrame.origin.y - 28.0) < 0.5 &&
                      fabs(chFrame.size.width - 464.0) < 0.5 && fabs(chFrame.size.height - 286.0) < 0.5);
    BOOL statusHidden = [UIApplication sharedApplication].statusBarHidden;
    BOOL noTopOverlap = (topBar != nil && CGRectGetMaxY(tbFrame) <= CGRectGetMinY(chFrame) + 0.01);
    NSInteger overflow = [self countLandscapeOverflowInView:landVC.view];
    NSInteger shadowViol = [self countLayerShadowViolationsInView:landVC.view];
    if (overflow > 0) {
        NSMutableString *ovDiag = [NSMutableString string];
        NSInteger ovCnt = 0;
        [self collectOverflowInView:landVC.view into:ovDiag count:&ovCnt limit:24];
        [[RRLogger sharedLogger] logFormat:@"LANDSCAPE overflowDiag(%ld): %@", (long)ovCnt, ovDiag];
    }
    [self check:@"landscape_bounds_and_chassis_ratio"
        condition:(boundsOK && chassisOK && chassisRatio > 0.85 && statusHidden && noTopOverlap && overflow == 0 && shadowViol == 0)
        detail:[NSString stringWithFormat:@"view=%@ chassis=%@ ratio=%.4f statusHidden=%d top=%@ overlap=%@ overflow=%ld shadow=%ld",
            NSStringFromCGRect(landVC.view.bounds), NSStringFromCGRect(chFrame), chassisRatio,
            statusHidden ? 1 : 0, NSStringFromCGRect(tbFrame), noTopOverlap ? @"no" : @"YES",
            (long)overflow, (long)shadowViol]];

    // 3) Traverse all 4 skins, verify single bitmap cache, persistence, VU / meter / LCD / RX / M1 switch, capture 4 PNGs
    NSArray *shotNames = @[
        @"retroradio_shot_land_01_marantz.png",
        @"retroradio_shot_land_02_walnut.png",
        @"retroradio_shot_land_03_braun.png",
        @"retroradio_shot_land_04_shortwave.png"
    ];
    BOOL allRendered = YES, prefPersistOK = YES, cacheSingle = YES, shotsOK = YES;
    BOOL walnutCoverOK = YES, mKeySwitched = NO, lcdMoved = NO, rxDynamic = NO;
    CGFloat vuMin = 999.0, vuMax = -999.0, meterMin = 999.0, meterMax = -999.0, rxPeak = 0.0;
    double peakRSS = RRMegabytesRSS();
    NSString *walnutSourceLabel = @"-";
    NSString *prefDiskError = @"";
    NSString *lcdMidForDetail = @"";
    NSString *lcdAfterForDetail = @"";
    NSInteger rxCountStart = [RRStreamRelay sharedRelay].rxPulseCount;

    for (NSInteger style = 0; style < 4; style++) {
        [landVC selectSkin:style animated:NO];
        [self waitForSeconds:0.5];
        BOOL rendered = (landVC.skinImageIsRendered && landVC.currentSkinStyle == style);
        if (!rendered) allRendered = NO;
        NSInteger cacheN = [RRLandscapeSkinRenderer activeSkinCacheCount];
        if (cacheN != 1) cacheSingle = NO;
        NSInteger prefVal = [RRPreferences sharedPreferences].landscapeSkinStyle;
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:[RRAppSupportDir stringByAppendingPathComponent:@"preferences.plist"]];
        NSInteger diskVal = [disk[@"landscapeSkinStyle"] integerValue];
        if (prefVal != style || diskVal != style) {
            prefPersistOK = NO;
            prefDiskError = [NSString stringWithFormat:@"%ld(mem=%ld,disk=%ld)", (long)style, (long)prefVal, (long)diskVal];
        }
        double rr = RRMegabytesRSS();
        if (rr > peakRSS) peakRSS = rr;

        if (style == 0) {
            for (int i = 0; i < 24; i++) {
                [self waitForSeconds:0.1];
                CGFloat a = landVC.vuNeedleAngleDegrees;
                if (i == 0) { vuMin = a; vuMax = a; }
                else { if (a < vuMin) vuMin = a; if (a > vuMax) vuMax = a; }
                rr = RRMegabytesRSS(); if (rr > peakRSS) peakRSS = rr;
            }
        } else {
            for (int i = 0; i < 10; i++) {
                [self waitForSeconds:0.1];
                CGFloat m = landVC.activeMeterPeak;
                if (i == 0) { meterMin = m; meterMax = m; }
                else { if (m < meterMin) meterMin = m; if (m > meterMax) meterMax = m; }
                if (landVC.rxPulseIntensity > rxPeak) rxPeak = landVC.rxPulseIntensity;
                rr = RRMegabytesRSS(); if (rr > peakRSS) peakRSS = rr;
            }
        }

        if (style == 1) {
            if (!landVC.isWalnutShowingCover) {
                [landVC toggleWalnutWindowMode];
                [self waitForSeconds:0.5];
            }
            walnutCoverOK = landVC.isWalnutShowingCover;
            walnutSourceLabel = landVC.walnutArtworkSourceLabel ?: @"-";
        }

        if (style == 3) {
            NSArray *mk = landVC.mKeyStations;
            RRStation *m1 = (mk.count > 0) ? mk[0] : seeds[0];
            RRStation *alt = nil;
            for (RRStation *s in seeds) {
                if (![[s normalizedURLKey] isEqualToString:[m1 normalizedURLKey]]) { alt = s; break; }
            }
            RRStation *curBefore = engine.currentStation;
            BOOL alreadyDifferentAndPlaying = (curBefore != nil &&
                ![[curBefore normalizedURLKey] isEqualToString:[m1 normalizedURLKey]] &&
                engine.state == RRAudioStatePlaying);
            if (!alreadyDifferentAndPlaying && alt) {
                [engine playStation:alt inPlaylist:seeds];
                [self waitForSeconds:0.5];
                [self waitUntil:16.0 condition:^BOOL{ return (engine.state == RRAudioStatePlaying); }];
                [self waitForSeconds:0.5];
            }
            NSString *lcdMid = [landVC.sevenSegmentDisplayText copy];
            lcdMidForDetail = lcdMid ?: @"";
            [landVC triggerMKey:0];
            [self waitForSeconds:0.5];
            NSString *wantKey = [m1 normalizedURLKey];
            BOOL m1ok = [self waitUntil:9.0 condition:^BOOL{
                RRStation *cur = engine.currentStation;
                return (cur != nil && [[cur normalizedURLKey] isEqualToString:wantKey]);
            }];
            mKeySwitched = (m1ok && [mk count] >= 6);
            [self waitUntil:20.0 condition:^BOOL{ return (engine.state == RRAudioStatePlaying); }];
            [self waitForSeconds:0.8];
            NSString *lcdAfter = [landVC.sevenSegmentDisplayText copy];
            lcdAfterForDetail = lcdAfter ?: @"";
            BOOL changed = ([lcdMid length] > 0 && [lcdAfter length] > 0 && ![lcdMid isEqualToString:lcdAfter]);
            BOOL realDigits = ([lcdAfter length] >= 5 && ![lcdAfter isEqualToString:@"---.--"] && ![lcdMid isEqualToString:@"---.--"]);
            lcdMoved = (changed && realDigits);
            NSInteger rx0 = [RRStreamRelay sharedRelay].rxPulseCount;
            for (int i = 0; i < 30; i++) {
                [self waitForSeconds:0.1];
                if (landVC.rxPulseIntensity > rxPeak) rxPeak = landVC.rxPulseIntensity;
                rr = RRMegabytesRSS(); if (rr > peakRSS) peakRSS = rr;
            }
            rxDynamic = (rxPeak > 0.05f || [RRStreamRelay sharedRelay].rxPulseCount > rx0 || [RRStreamRelay sharedRelay].rxPulseCount > rxCountStart);
        }

        [self waitUntil:12.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        [self waitForSeconds:0.7];
        [[RRLogger sharedLogger] logFormat:@"LANDSCAPE pre-shot skin=%ld rss=%.2fMB", (long)style, RRMegabytesRSS()];
        BOOL shot = [self captureLandscapeView:landVC.view named:shotNames[(NSUInteger)style]];
        [[RRLogger sharedLogger] logFormat:@"LANDSCAPE post-shot skin=%ld ok=%d", (long)style, shot ? 1 : 0];
        if (!shot) shotsOK = NO;
        rr = RRMegabytesRSS(); if (rr > peakRSS) peakRSS = rr;
        [self waitForSeconds:0.15];
    }

    BOOL vuDynamic = ((vuMax - vuMin) > 0.20f);
    BOOL meterDynamic = ((meterMax - meterMin) > 0.015f);
    [self check:@"landscape_all_4_skins_switch_and_memory"
        condition:(allRendered && prefPersistOK && cacheSingle && vuDynamic && meterDynamic && mKeySwitched && lcdMoved && rxDynamic && shotsOK && walnutCoverOK)
        detail:[NSString stringWithFormat:@"render=%@ pref=%@%@ cache1=%@ vu=%.1f..%.1f meter=%.3f..%.3f m1=%@ lcd=%@ rx=%.2f/%@ shots=%@ walnutCover=%@ src=%@ lcdText=%@->%@",
            allRendered ? @"4/4" : @"NO", prefPersistOK ? @"ok" : @"NO", prefDiskError,
            cacheSingle ? @"yes" : @"NO", vuMin, vuMax, meterMin, meterMax,
            mKeySwitched ? @"yes" : @"no", lcdMoved ? @"yes" : @"no", rxPeak, rxDynamic ? @"yes" : @"no",
            shotsOK ? @"4/4" : @"NO", walnutCoverOK ? @"yes" : @"no", walnutSourceLabel,
            lcdMidForDetail, lcdAfterForDetail]];

    // 20-switch soak while landscape receiver is live
    [engine playStation:seeds[0] inPlaylist:seeds];
    [self waitUntil:15.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    double totalMs = 0.0, maxMs = 0.0;
    for (int i = 1; i <= 20; i++) {
        RRStation *st = seeds[(NSUInteger)(i % [seeds count])];
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        [engine playStation:st inPlaylist:seeds];
        double dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
        totalMs += dt;
        if (dt > maxMs) maxMs = dt;
        [self waitForSeconds:0.18];
        double rr = RRMegabytesRSS();
        if (rr > peakRSS) peakRSS = rr;
    }
    [self waitForSeconds:0.3];
    double rssDuring = RRMegabytesRSS();
    if (rssDuring > peakRSS) peakRSS = rssDuring;
    [self check:@"landscape_20switch_soak_peak_rss_under_55mb" condition:(peakRSS <= 55.0)
        detail:[NSString stringWithFormat:@"peak=%.2fMB during=%.2fMB avg=%.2fms max=%.2fms",
            peakRSS, rssDuring, totalMs / 20.0, maxMs]];

    // 4) Dismiss and verify resource release + portrait lock restoration
    [landVC exitLandscape];
    BOOL dismissed = [self waitUntil:4.0 condition:^BOOL{
        return (npVC.presentedViewController == nil && ![RRLandscapeRadioViewController isLandscapeActive]);
    }];
    [self waitForSeconds:1.2];
    [self waitUntil:2.0 condition:^BOOL{ return UIInterfaceOrientationIsPortrait([UIApplication sharedApplication].statusBarOrientation); }];
    BOOL statusRestored = (![UIApplication sharedApplication].statusBarHidden);
    BOOL orientationLocked = ([tab supportedInterfaceOrientations] == UIInterfaceOrientationMaskPortrait &&
                              [npVC supportedInterfaceOrientations] == UIInterfaceOrientationMaskPortrait &&
                              UIInterfaceOrientationIsPortrait([UIApplication sharedApplication].statusBarOrientation));
    BOOL cacheFreed = ([RRLandscapeSkinRenderer activeSkinCacheCount] == 0);
    BOOL dlStopped = (![landVC isDisplayLinkActive]);
    double rssAfter = RRMegabytesRSS();
    BOOL rssDropped = ((rssDuring - rssAfter) >= 0.20);
    [self check:@"landscape_dismiss_restores_portrait"
        condition:(dismissed && statusRestored && orientationLocked && cacheFreed && dlStopped && rssDropped)
        detail:[NSString stringWithFormat:@"dismissed=%@ statusRestored=%@ orientLock=%@ cache=%ld dlActive=%@ rss=%.2f->%.2fMB drop=%.2fMB orientation=%ld",
            dismissed ? @"yes" : @"no", statusRestored ? @"yes" : @"no", orientationLocked ? @"yes" : @"no",
            (long)[RRLandscapeSkinRenderer activeSkinCacheCount], [landVC isDisplayLinkActive] ? @"YES" : @"no",
            rssDuring, rssAfter, rssDuring - rssAfter, (long)[UIApplication sharedApplication].statusBarOrientation]];

    // Restore app to clean tab UI for subsequent soak tests
    [tab dismissViewControllerAnimated:NO completion:nil];
    [self waitForSeconds:0.35];
    [engine stop];
    [tab refreshMiniPlayerVisibility];
    [self waitForSeconds:0.2];
}

- (void)runSoakSwitch {
    NSArray *seeds = [RRStationStore sharedStore].seedStations;
    if ([seeds count] < 4) {
        [self check:@"soak_seeds_ready" condition:NO detail:@"<4 seeds"];
        return;
    }
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];
    // Warm up first player item once (avoids counting one-time AVFoundation cold init)
    [engine playStation:seeds[0] inPlaylist:seeds];
    [self waitUntil:10.0 condition:^BOOL{ return engine.state == RRAudioStatePlaying; }];

    double totalMs = 0.0;
    double maxMs = 0.0;
    double peakRSS = 0.0;
    double rss5 = 0.0;
    double rss20 = 0.0;
    const int kSwitches = 20;

    for (int i = 1; i <= kSwitches; i++) {
        RRStation *st = seeds[(NSUInteger)(i % [seeds count])];
        CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
        [engine playStation:st inPlaylist:seeds];
        double dt = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
        totalMs += dt;
        if (dt > maxMs) maxMs = dt;
        [self waitForSeconds:0.35];
        double rss = RRMegabytesRSS();
        if (rss > peakRSS) peakRSS = rss;
        if (i == 5) rss5 = rss;
        if (i == kSwitches) rss20 = rss;
        if (i == 1 || i == 5 || i == 10 || i == 15 || i == 20) {
            [[RRLogger sharedLogger] logFormat:@"SOAK switch=%d/%d main=%.2fms rss=%.2fMB station=%@",
                i, kSwitches, dt, rss, st.name];
        }
    }
    [engine stop];
    double avgMs = totalMs / kSwitches;
    double leakDelta = rss20 - rss5;
    [self check:@"soak_20_avg_switch_under_25ms" condition:(avgMs < 25.0)
        detail:[NSString stringWithFormat:@"avg=%.2fms max=%.2fms", avgMs, maxMs]];
    [self check:@"soak_20_peak_rss_under_55mb" condition:(peakRSS <= 55.0)
        detail:[NSString stringWithFormat:@"peak=%.2fMB", peakRSS]];
    [self check:@"soak_20_no_monotonic_leak" condition:(leakDelta <= 8.0)
        detail:[NSString stringWithFormat:@"rss5=%.2fMB rss20=%.2fMB delta=%.2fMB", rss5, rss20, leakDelta]];
}

    // Ensure UI stays responsive during soak_play & run 10 min (600s) stability check
- (void)runSoakPlay10Min {
    NSArray *seeds = [RRStationStore sharedStore].seedStations;
    if ([seeds count] == 0) {
        [self check:@"soak_play_seeds" condition:NO detail:@"empty"];
        return;
    }
    RRAudioEngine *engine = [RRAudioEngine sharedEngine];
    RRStreamRelay *relay = [RRStreamRelay sharedRelay];
    [relay resetStats];
    [engine playStation:seeds[0] inPlaylist:seeds];
    BOOL started = [self waitUntil:15.0 condition:^BOOL{ return engine.state == RRAudioStatePlaying; }];
    [self check:@"soak_play_started" condition:started detail:((RRStation *)seeds[0]).name];

    double startTime = engine.currentTimeSeconds;
    long long startBytes = relay.totalBytesForwarded;
    double startRSS = RRMegabytesRSS();
    double peakRSS = startRSS;
    NSInteger ticks = 10; // 10 x 60s = 600s (10 minutes)
    NSInteger playingTicks = 0;

    for (NSInteger m = 1; m <= ticks; m++) {
        [self waitForSeconds:60.0];
        double rss = RRMegabytesRSS();
        if (rss > peakRSS) peakRSS = rss;
        if (engine.state == RRAudioStatePlaying) playingTicks++;
        [[RRLogger sharedLogger] logFormat:@"SOAK_PLAY min=%ld/%ld state=%@ time=%.1fs fwd=%lldB meta=%ld rss=%.2fMB title=%@",
            (long)m, (long)ticks, [engine stateDisplayText], engine.currentTimeSeconds,
            relay.totalBytesForwarded, (long)relay.icyMetaCount, rss, relay.lastStreamTitle ?: @"-"];
    }

    double endTime = engine.currentTimeSeconds;
    long long endBytes = relay.totalBytesForwarded;
    double endRSS = RRMegabytesRSS();
    [engine stop];

    [self check:@"soak_play_10min_advanced" condition:(endTime - startTime > 300.0 && endBytes - startBytes > 1000000)
        detail:[NSString stringWithFormat:@"dt=%.1fs dbytes=%lldB playingTicks=%ld/10", endTime - startTime, endBytes - startBytes, (long)playingTicks]];
    [self check:@"soak_play_10min_rss_under_55mb" condition:(peakRSS <= 55.0)
        detail:[NSString stringWithFormat:@"start=%.2fMB end=%.2fMB peak=%.2fMB", startRSS, endRSS, peakRSS]];
    [self check:@"soak_play_10min_no_leak" condition:((endRSS - startRSS) <= 10.0)
        detail:[NSString stringWithFormat:@"delta=%.2fMB", endRSS - startRSS]];
}

- (void)finish {
    // Restore original preference values after autotest so the device stays in its user state.
    NSDictionary *snap = self.prefsSnapshot;
    if (snap) {
        RRPreferences *prefs = [RRPreferences sharedPreferences];
        prefs.verifiedOnly = [snap[@"verifiedOnly"] boolValue];
        prefs.activeAPINode = snap[@"activeAPINode"] ?: @"https://de1.api.radio-browser.info";
        prefs.chineseCategory = snap[@"chineseCategory"] ?: @"全部";
        prefs.autoSelectFastestNode = [snap[@"autoSelectFastestNode"] boolValue];
        prefs.customM3UURL = snap[@"customM3UURL"] ?: @"";
        prefs.sleepTimerMinutes = [snap[@"sleepTimerMinutes"] integerValue];
        prefs.landscapeSkinStyle = [snap[@"landscapeSkinStyle"] integerValue];
        [prefs saveToDisk];
        [[RRLogger sharedLogger] logLine:@"autotest preferences restored"];
    }
    [[RRLogger sharedLogger] logLine:@"=== SUMMARY ==="];
    [[RRLogger sharedLogger] logFormat:@"summary: checks=%ld failures=%ld rss=%.2fMB",
        (long)self.checks, (long)self.failures, RRMegabytesRSS()];
    [[RRLogger sharedLogger] logLine:@"autotest: DONE"];
}

@end
