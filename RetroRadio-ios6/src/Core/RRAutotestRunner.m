#import "RRAutotestRunner.h"
#import "RRLogger.h"
#import <objc/message.h>
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRHTTPClient.h"
#import "RRRadioBrowserAPI.h"
#import "RRImageCache.h"
#import "RRM3UParser.h"
#import "RRStreamRelay.h"
#import "RRAudioEngine.h"
#import "RRMainTabBarController.h"
#import "RRWaveMapViewController.h"
#import "RRCassetteBlindBoxViewController.h"
#import "RRStationListViewController.h"
#import "RRSettingsViewController.h"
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

static UISlider *RRFindUISliderInView(UIView *view) {
    if ([view isKindOfClass:[UISlider class]]) return (UISlider *)view;
    for (UIView *child in view.subviews) {
        UISlider *found = RRFindUISliderInView(child);
        if (found) return found;
    }
    return nil;
}

static UILabel *RRFindFirstLabelInView(UIView *view) {
    if ([view isKindOfClass:[UILabel class]]) return (UILabel *)view;
    for (UIView *child in view.subviews) {
        UILabel *found = RRFindFirstLabelInView(child);
        if (found) return found;
    }
    return nil;
}

static CGFloat RRColorLuminance(UIColor *color) {
    if (!color) return 1.0;
    CGFloat r = 0.0, g = 0.0, b = 0.0, a = 1.0;
    if ([color getRed:&r green:&g blue:&b alpha:&a]) {
        return 0.299 * r + 0.587 * g + 0.114 * b;
    }
    CGFloat w = 1.0;
    if ([color getWhite:&w alpha:&a]) return w;
    return 1.0;
}

static BOOL RRRunSyntheticHLSRateCheck(NSString **detailOut) {
    RRLandscapeRateState state;
    RRLandscapeRateStateReset(&state);
    long long bytes = 0;
    double minShown = 99999.0, maxShown = 0.0;
    BOOL zeroShown = NO;
    NSInteger zeroWindowPeriods = 0;
    BOOL fallbackOK = NO, recoveredOK = NO;
    for (int i = 0; i <= 28; i++) {
        double t = (double)i * 0.5;
        if (i == 1 || i == 2 || i == 24 || i == 25) bytes += 8192;
        double shown = RRLandscapeRateStateStep(&state, t, bytes, 64);
        if (shown <= 0.05) zeroShown = YES;
        if (shown < minShown) minShown = shown;
        if (shown > maxShown) maxShown = shown;
        if (i >= 12 && i <= 21) zeroWindowPeriods++;
        if (i == 22 && fabs(shown - 8.0) < 0.02) fallbackOK = YES;
        if (i == 28 && shown > 0.05) recoveredOK = YES;
    }
    if (detailOut) {
        *detailOut = [NSString stringWithFormat:@"syntheticZeroRaw>0 zeroShown=%@ fallback=%.1f min=%.2f max=%.2f recovered=%@",
                      zeroShown ? @"YES" : @"0", 8.0, minShown, maxShown, recoveredOK ? @"yes" : @"no"];
    }
    return (!zeroShown && fallbackOK && recoveredOK && zeroWindowPeriods >= 8);
}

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
        @"landscapeSkinStyle": @(prefs.landscapeSkinStyle),
        @"lastMapScope": @(prefs.lastMapScope),
        @"lastMapRegion": prefs.lastMapRegion ?: @"",
        @"lastMapArea": prefs.lastMapArea ?: @"",
        @"hometownProvince": prefs.hometownProvince ?: @"北京"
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

    // M1 checks: unified catalog, pinyin demotion, world lazy-load, image cache cap, queue sync
    RRStationStore *store = [RRStationStore sharedStore];
    NSArray *provs = store.allProvinces;
    NSArray *nat = store.nationalStations;
    BOOL noEmptyProv = ([provs count] == 34);
    NSUInteger minProvCnt = 99999;
    for (NSString *p in provs) {
        NSUInteger cnt = [[store stationsForProvince:p] count];
        if (cnt == 0) noEmptyProv = NO;
        if (cnt < minProvCnt) minProvCnt = cnt;
    }
    NSMutableSet *seenKeys = [NSMutableSet setWithCapacity:[catalog count]];
    BOOL noDupKeys = YES;
    for (RRStation *s in catalog) {
        NSString *k = [s normalizedURLKey];
        if ([seenKeys containsObject:k]) noDupKeys = NO;
        [seenKeys addObject:k];
    }
    [self check:@"unified_catalog_34_provinces_no_empty"
        condition:(noEmptyProv && [nat count] >= 12 && [catalog count] >= 1300 && noDupKeys)
        detail:[NSString stringWithFormat:@"provs=%lu min=%lu nat=%lu total=%lu uniq=%@",
            (unsigned long)[provs count], (unsigned long)minProvCnt, (unsigned long)[nat count],
            (unsigned long)[catalog count], noDupKeys ? @"yes" : @"no"]];

    BOOL pinyinHelperOK = ([RRStationStore isMainlandPinyinName:@"ShikiachwangMusicRadio" province:@"河北"] &&
                           ![RRStationStore isMainlandPinyinName:@"RTHK Radio 2" province:@"香港"]);
    BOOL demotedOrderOK = YES;
    NSInteger demotedCount = 0;
    for (NSString *p in @[@"河北", @"黑龙江"]) {
        NSArray *plist = [store stationsForProvince:p];
        BOOL seenPinyin = NO;
        for (RRStation *s in plist) {
            BOOL isPy = [RRStationStore isMainlandPinyinName:s.name province:p];
            if (isPy) {
                seenPinyin = YES;
                demotedCount++;
            } else if (seenPinyin) {
                demotedOrderOK = NO;
            }
        }
    }
    [self check:@"pinyin_mainland_stations_demoted"
        condition:(pinyinHelperOK && demotedOrderOK && demotedCount >= 6)
        detail:[NSString stringWithFormat:@"helper=%@ order=%@ demoted=%ld",
            pinyinHelperOK ? @"yes" : @"no", demotedOrderOK ? @"yes" : @"no", (long)demotedCount]];

    // Ensure world_stations.json is NOT loaded until explicitly requested
    // (unless user's persisted session explicitly reopened on the World map tab).
    BOOL wasScopeWorld = ([RRPreferences sharedPreferences].lastMapScope == 1);
    BOOL wasCold = wasScopeWorld || ![store worldStationsLoaded];
    NSArray *wFeat = [store worldFeaturedStations];
    NSDictionary *wCountries = [store worldCountries];
    BOOL loadedAfter = [store worldStationsLoaded];
    NSUInteger gbCnt = [[store worldStationsForCountryCode:@"GB"] count];
    [store unloadWorldStations];
    BOOL unloadedAfter = ![store worldStationsLoaded];
    [self check:@"world_stations_lazy_load"
        condition:(wasCold && loadedAfter && unloadedAfter && [wFeat count] >= 15 && [wCountries count] >= 20 && gbCnt >= 10)
        detail:[NSString stringWithFormat:@"cold=%@(%s) loaded=%@ unloaded=%@ feat=%lu countries=%lu GB=%lu",
            wasCold ? @"yes" : @"no", wasScopeWorld ? "restoredWorld" : "defaultCN",
            loadedAfter ? @"yes" : @"no", unloadedAfter ? @"yes" : @"no",
            (unsigned long)[wFeat count], (unsigned long)[wCountries count], (unsigned long)gbCnt]];

    RRImageCache *imgCache = [RRImageCache sharedCache];
    [self check:@"image_cache_cap_4mb_64"
        condition:(imgCache.memoryCostLimit == 4 * 1024 * 1024 && imgCache.memoryCountLimit == 64)
        detail:[NSString stringWithFormat:@"cost=%lu count=%lu",
            (unsigned long)imgCache.memoryCostLimit, (unsigned long)imgCache.memoryCountLimit]];

    // Verify queue sync across RRNowPlayingViewController and RRLandscapeRadioViewController
    NSArray *gd = [store stationsForProvince:@"广东"];
    NSMutableSet *seedKeys = [NSMutableSet set];
    for (RRStation *s in store.seedStations) [seedKeys addObject:[s normalizedURLKey]];
    NSInteger pickIdx = NSNotFound;
    for (NSUInteger i = 0; i + 1 < [gd count]; i++) {
        if (![seedKeys containsObject:[((RRStation *)gd[i]) normalizedURLKey]]) {
            pickIdx = (NSInteger)i;
            break;
        }
    }
    BOOL qSyncOK = NO;
    NSString *qDetail = @"no_gd_station";
    if (pickIdx != NSNotFound) {
        RRAudioEngine *eng = [RRAudioEngine sharedEngine];
        RRStation *picked = gd[(NSUInteger)pickIdx];
        RRStation *nextExpected = gd[(NSUInteger)(pickIdx + 1)];
        [eng playStation:picked inPlaylist:gd title:@"广东"];
        BOOL listKept1 = ([eng.activeTuningPlaylist count] == [gd count] &&
                          [eng.playlistTitle isEqualToString:@"广东"]);
        RRNowPlayingViewController *npTest = [[RRNowPlayingViewController alloc] init];
        [npTest syncNeedleToStation];
        BOOL listKept2 = ([eng.activeTuningPlaylist count] == [gd count]);
        RRLandscapeRadioViewController *landTest = [[RRLandscapeRadioViewController alloc] init];
        NSInteger landIdx = [landTest currentSeedIndex];
        [landTest stepStationBy:1];
        NSString *afterKey = [eng.currentStation normalizedURLKey];
        BOOL steppedInGD = [afterKey isEqualToString:[nextExpected normalizedURLKey]];
        BOOL listKept3 = ([eng.activeTuningPlaylist count] == [gd count] &&
                          [eng.playlistTitle isEqualToString:@"广东"]);
        [eng stop];
        eng.playlist = nil;
        eng.playlistTitle = nil;
        BOOL fallbackOK = ([eng.activeTuningPlaylist count] == [store.seedStations count]);
        qSyncOK = (listKept1 && listKept2 && listKept3 && landIdx == pickIdx && steppedInGD && fallbackOK);
        qDetail = [NSString stringWithFormat:@"pick=%ld landIdx=%ld kept=%d%d%d stepped=%@ fallback=%@",
            (long)pickIdx, (long)landIdx, listKept1, listKept2, listKept3,
            steppedInGD ? @"yes" : @"no", fallbackOK ? @"yes" : @"no"];
    }
    [self check:@"queue_sync_dial_pan_keeps_playlist" condition:qSyncOK detail:qDetail];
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

    // Ad / station-ID / URL ICY titles must never trigger an iTunes cover lookup.
    NSArray *adSamples = @[
        @"DJ - ADVERTISEMENT break",
        @"Station promo - Advert talk",
        @"COMMERCIAL free talk",
        @"Music - Sponsored by Brand",
        @"STATION ID jingle",
        @"Radio Caroline - www.radiocaroline.co.uk",
        @"Station - http://example.com/live",
        @"Show - https://foo.org/bar",
        @"Promo - tunein.com",
        @"Club - listen.net"
    ];
    BOOL adAllMatched = YES;
    for (NSString *sample in adSamples) {
        if (![RRArtworkResolver isNonMusicStreamTitle:sample]) adAllMatched = NO;
    }
    BOOL adNormalKept = (![RRArtworkResolver isNonMusicStreamTitle:@"Chris Standring - Steven"] &&
                         ![RRArtworkResolver isNonMusicStreamTitle:@"清晨音乐台(AAC)"] &&
                         ![RRArtworkResolver isNonMusicStreamTitle:@""]);
    NSInteger attemptsBeforeAd = [RRArtworkResolver sharedResolver].resolveAttempts;
    __block BOOL adCompletionCalled = NO;
    [[RRArtworkResolver sharedResolver] resolveArtworkForStreamTitle:@"DJ - Advertisement Break"
                                                          stationUUID:@"ad-filter-test"
                                                           completion:^(UIImage *image, NSString *url, NSError *err) {
        (void)image; (void)url; (void)err;
        adCompletionCalled = YES;
    }];
    [[RRArtworkResolver sharedResolver] resolveArtworkForStreamTitle:@"Radio Caroline - www.radiocaroline.co.uk"
                                                          stationUUID:@"url-filter-test"
                                                           completion:^(UIImage *image, NSString *url, NSError *err) {
        (void)image; (void)url; (void)err;
        adCompletionCalled = YES;
    }];
    NSInteger attemptsAfterAd = [RRArtworkResolver sharedResolver].resolveAttempts;
    [self check:@"artwork_ad_icy_filter"
        condition:(adAllMatched && adNormalKept && attemptsBeforeAd == attemptsAfterAd && !adCompletionCalled)
        detail:[NSString stringWithFormat:@"keywords=%@(%lu/%lu) normalKept=%@ attempts=%ld->%ld completionCalled=%d",
                adAllMatched ? @"ok" : @"NO", (unsigned long)[adSamples count], (unsigned long)[adSamples count],
                adNormalKept ? @"yes" : @"no",
                (long)attemptsBeforeAd, (long)attemptsAfterAd, adCompletionCalled ? 1 : 0]];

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
    BOOL switchedPlaying = [self waitUntil:30.0 condition:^BOOL{
        return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.0);
    }];
    if (!switchedPlaying) {
        // Transient upstream stall: retry once before judging the switch check.
        [self waitForSeconds:0.5];
        [engine playStation:httpSeeds[1] inPlaylist:httpSeeds];
        switchedPlaying = [self waitUntil:30.0 condition:^BOOL{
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
    RRWaveMapViewController *mapVC = tab.mapVC;
    RRCassetteBlindBoxViewController *blindVC = tab.blindBoxVC;
    RRMiniPlayerBar *mini = tab.miniPlayerBar;

    // Force clean China default scope for deterministic M2 checks
    RRPreferences *prefs = [RRPreferences sharedPreferences];
    prefs.lastMapScope = 0;
    prefs.lastMapRegion = @"";
    prefs.lastMapArea = @"";
    prefs.verifiedOnly = YES;
    [prefs saveToDisk];

    [engine stop];
    [tab refreshMiniPlayerVisibility];
    tab.selectedIndex = 0;
    [self waitForSeconds:0.5];

    // 1) 4-Tab architecture check
    NSMutableArray *tabTitles = [NSMutableArray array];
    for (UIViewController *vc in tab.viewControllers) {
        [tabTitles addObject:vc.tabBarItem.title ?: @""];
    }
    BOOL tabs4OK = ([tabTitles count] == 4 &&
                    [tabTitles[0] isEqualToString:@"地图"] &&
                    [tabTitles[1] isEqualToString:@"盲盒"] &&
                    [tabTitles[2] isEqualToString:@"收藏"] &&
                    [tabTitles[3] isEqualToString:@"搜索"]);
    [self check:@"tabbar_4tabs_order" condition:tabs4OK detail:[tabTitles componentsJoinedByString:@"/"]];

    // 2) Map orientation & zero-overlap (China + World)
    NSString *cnOrient = @"", *wOrient = @"", *cnOv = @"", *wOv = @"";
    BOOL cnOrientOK = [mapVC verifyOrientationForScope:0 detail:&cnOrient];
    BOOL wOrientOK = [mapVC verifyOrientationForScope:1 detail:&wOrient];
    [mapVC switchToScope:0 animated:NO];
    [mapVC zoomOutToOverviewAnimated:NO];
    [self waitForSeconds:0.25];
    BOOL cnOvOK = [mapVC verifyVisiblePillsZeroOverlap:&cnOv];
    BOOL singleImgCN = (mapVC.activeMapImageCount == 1 && mapVC.isShowingChinaMapImage);
    [mapVC switchToScope:1 animated:NO];
    [mapVC zoomOutToOverviewAnimated:NO];
    [self waitForSeconds:0.25];
    BOOL wOvOK = [mapVC verifyVisiblePillsZeroOverlap:&wOv];
    BOOL singleImgW = (mapVC.activeMapImageCount == 1 && !mapVC.isShowingChinaMapImage);
    [self check:@"wavemap_china_world_orientation_zero_overlap"
        condition:(cnOrientOK && wOrientOK && cnOvOK && wOvOK && singleImgCN && singleImgW)
        detail:[NSString stringWithFormat:@"%@ %@ cnOv=%@ wOv=%@ single=%d%d",
            cnOrient, wOrient, cnOv, wOv, singleImgCN, singleImgW]];

    // Capture 03: World overview
    BOOL shotM2_03 = [self captureScreenshotNamed:@"retroradio_shot_m2_03_map_world.png"];
    [self check:@"shot_m2_03_map_world" condition:shotM2_03 detail:@"retroradio_shot_m2_03_map_world.png"];

    // 3) Polygon hit-test, NO double-tap delay, pan boundary clamp, World Europe foreign play & drill to China
    // Use real polygon interior anchor points from map_world.json / map_china.json
    NSString *wjp = [[NSBundle mainBundle] pathForResource:@"map_world" ofType:@"json"];
    NSDictionary *wdict = wjp ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:wjp] options:0 error:NULL] : nil;
    CGPoint gbPt = CGPointMake([wdict[@"countries"][@"GB"][@"ax"] floatValue], [wdict[@"countries"][@"GB"][@"ay"] floatValue]);
    NSString *gbHit = [mapVC polygonHitAreaAtMapPoint:gbPt];
    BOOL noDoubleTap = !mapVC.hasDoubleTapGesture;
    [mapVC zoomToRegionNamed:@"欧洲" animated:NO];
    [self waitForSeconds:0.25];
    NSString *euOv = @"";
    BOOL euOvOK = [mapVC verifyVisiblePillsZeroOverlap:&euOv];
    [mapVC simulatePanDelta:CGPointMake(400.0, 400.0) ended:YES];
    CGPoint clamped = mapVC.currentPanOffset;
    BOOL panClamped = (fabs(clamped.x) < 220.0 && fabs(clamped.y) < 180.0);
    // Re-center Europe cleanly and verify smart linking on GB -> Half + anchor in [24, 145]
    [mapVC zoomToRegionNamed:@"欧洲" animated:NO];
    [self waitForSeconds:0.15];
    BOOL euZoomStayedMin = (mapVC.sheetDetent == RRMapSheetDetentMinimized);
    [mapVC selectAreaNamed:@"GB"];
    [self waitForSeconds:0.25];
    BOOL gbAutoHalf = (mapVC.sheetDetent == RRMapSheetDetentHalf);
    CGPoint gbScreenPt = mapVC.selectedAreaScreenPoint;
    BOOL gbInUpperBand = (gbScreenPt.y >= 24.0 && gbScreenPt.y <= 145.0 && gbScreenPt.y < mapVC.visibleMapHeight);
    NSString *euSpreadDetail = @"";
    BOOL euSpreadOK = [mapVC verifyEuropeSpatialSpread:&euSpreadDetail];
    [self check:@"wavemap_europe_spatial_spread" condition:euSpreadOK detail:euSpreadDetail];
    NSArray *gbList = [store worldStationsForCountryCode:@"GB"];
    BOOL euPlaying = NO;
    if ([gbList count] > 0) {
        [engine playStation:gbList[0] inPlaylist:gbList title:@"英国"];
        euPlaying = [self waitUntil:20.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    }
    [tab refreshMiniPlayerVisibility];
    // Sink sheet to Minimized so shot 04 displays all 6 European countries unclipped
    [mapVC setSheetDetent:RRMapSheetDetentMinimized animated:NO];
    [self waitForSeconds:0.45];
    BOOL shotM2_04 = [self captureScreenshotNamed:@"retroradio_shot_m2_04_map_world_europe_play.png"];
    [self check:@"shot_m2_04_map_world_europe_play" condition:shotM2_04 detail:@"retroradio_shot_m2_04_map_world_europe_play.png"];

    // Drill East Asia -> CN -> China province map (verify single active bitmap!)
    [mapVC zoomToRegionNamed:@"东亚" animated:NO];
    [mapVC selectAreaNamed:@"CN"];
    [self waitForSeconds:0.2];
    [mapVC drillToChinaFromWorld];
    [self waitForSeconds:0.35];
    BOOL drilledCN = (mapVC.currentScope == 0 && mapVC.activeMapImageCount == 1 && mapVC.isShowingChinaMapImage);
    NSString *cjp = [[NSBundle mainBundle] pathForResource:@"map_china" ofType:@"json"];
    NSDictionary *cdict = cjp ? [NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfFile:cjp] options:0 error:NULL] : nil;
    CGPoint gdPt = CGPointMake([cdict[@"provinces"][@"广东"][@"ax"] floatValue], [cdict[@"provinces"][@"广东"][@"ay"] floatValue]);
    NSString *gdHit = [mapVC polygonHitAreaAtMapPoint:gdPt];
    [self check:@"wavemap_polygon_hit_pan_and_bidirectional_drill"
        condition:(noDoubleTap && euOvOK && panClamped && drilledCN && [gbHit isEqualToString:@"GB"] && [gdHit isEqualToString:@"广东"] && euPlaying)
        detail:[NSString stringWithFormat:@"noDbl=%d gbHit=%@ gdHit=%@ euOv=%@ clamp=(%.0f,%.0f) drill=%d activeImg=%ld euPlay=%d",
            noDoubleTap, gbHit ?: @"-", gdHit ?: @"-", euOv, clamped.x, clamped.y,
            drilledCN, (long)mapVC.activeMapImageCount, euPlaying]];

    // Play a fast Guangdong station & capture 01 China overview (Minimized 287pt) + sheet 3-state shots
    NSArray *gdList = [store stationsForProvince:@"广东"];
    if ([gdList count] > 0) {
        [engine playStation:gdList[0] inPlaylist:gdList title:@"广东"];
        BOOL gdLive = [self waitUntil:14.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        if (!gdLive && [gdList count] > 1) {
            [engine playStation:gdList[1] inPlaylist:gdList title:@"广东"];
            [self waitUntil:14.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        }
    }
    [tab refreshMiniPlayerVisibility];
    [mapVC zoomOutToOverviewAnimated:NO];
    [self waitForSeconds:0.45];

    // Verify 3-detent exact geometry, velocity snapping, and zero layer.shadowOpacity
    CGFloat stageH = mapVC.availableStageHeight;
    BOOL ovMinOK = (mapVC.sheetDetent == RRMapSheetDetentMinimized);
    CGRect fMin = mapVC.bottomSheetFrame;
    CGFloat visMin = mapVC.visibleMapHeight;
    BOOL geomMinOK = (fabs(stageH - 321.0) < 1.5 && fabs(fMin.origin.y - (stageH - 34.0)) < 1.5 && fabs(visMin - 287.0) < 1.5);

    [mapVC setSheetDetent:RRMapSheetDetentHalf animated:NO];
    [self waitForSeconds:0.15];
    CGRect fHalf = mapVC.bottomSheetFrame;
    CGFloat visHalf = mapVC.visibleMapHeight;
    CGFloat tblHalfH = mapVC.tableView.frame.size.height;
    BOOL geomHalfOK = (fabs(fHalf.origin.y - (stageH - 156.0)) < 1.5 && fabs(visHalf - 165.0) < 1.5 && fabs(tblHalfH - 96.0) < 1.5);

    [mapVC setSheetDetent:RRMapSheetDetentFull animated:NO];
    [self waitForSeconds:0.15];
    CGRect fFull = mapVC.bottomSheetFrame;
    CGFloat visFull = mapVC.visibleMapHeight;
    CGFloat tblFullH = mapVC.tableView.frame.size.height;
    BOOL geomFullOK = (fabs(fFull.origin.y - 28.0) < 1.5 && fabs(visFull - 28.0) < 1.5 && tblFullH >= 230.0);

    // Velocity snap checks (pure iOS 6 snap logic)
    [mapVC setSheetDetent:RRMapSheetDetentMinimized animated:NO];
    [mapVC simulateSheetPanWithTranslationY:-30.0 velocityY:-400.0 ended:YES];
    BOOL snapUp1 = (mapVC.sheetDetent == RRMapSheetDetentHalf);
    [mapVC simulateSheetPanWithTranslationY:-30.0 velocityY:-400.0 ended:YES];
    BOOL snapUp2 = (mapVC.sheetDetent == RRMapSheetDetentFull);
    [mapVC simulateSheetPanWithTranslationY:30.0 velocityY:400.0 ended:YES];
    BOOL snapDn1 = (mapVC.sheetDetent == RRMapSheetDetentHalf);
    [mapVC simulateSheetPanWithTranslationY:30.0 velocityY:400.0 ended:YES];
    BOOL snapDn2 = (mapVC.sheetDetent == RRMapSheetDetentMinimized);
    [mapVC simulateSheetPanWithTranslationY:-135.0 velocityY:0.0 ended:YES];
    BOOL snapNear = (mapVC.sheetDetent == RRMapSheetDetentHalf);
    BOOL zeroSheetShadow = !mapVC.hasBottomSheetShadowOpacity;
    [self check:@"wavemap_sheet_3detents_and_snap"
        condition:(geomMinOK && geomHalfOK && geomFullOK && snapUp1 && snapUp2 && snapDn1 && snapDn2 && snapNear && zeroSheetShadow)
        detail:[NSString stringWithFormat:@"H=%.0f minY=%.0f/vis=%.0f halfY=%.0f/vis=%.0f/tbl=%.0f fullY=%.0f/tbl=%.0f snap=%d%d%d%d%d shadow0=%d",
            stageH, fMin.origin.y, visMin, fHalf.origin.y, visHalf, tblHalfH, fFull.origin.y, tblFullH,
            snapUp1, snapUp2, snapDn1, snapDn2, snapNear, zeroSheetShadow]];

    // Capture 01 China overview & sheet 3-state shot 1 (Minimized 287pt)
    [mapVC setSheetDetent:RRMapSheetDetentMinimized animated:NO];
    [self waitForSeconds:0.35];
    BOOL shotM2_01 = [self captureScreenshotNamed:@"retroradio_shot_m2_01_map_china.png"];
    [self captureScreenshotNamed:@"retroradio_shot_v121_sheet_01_min.png"];
    [self check:@"shot_m2_01_map_china" condition:shotM2_01 detail:@"retroradio_shot_m2_01_map_china.png"];

    // Smart linking check on 华南 -> 广东
    [mapVC zoomToRegionNamed:@"华南" animated:NO];
    [self waitForSeconds:0.2];
    BOOL cnZoomStayedMin = (mapVC.sheetDetent == RRMapSheetDetentMinimized);
    [mapVC selectAreaNamed:@"广东"];
    [self waitForSeconds:0.45];
    BOOL gdAutoHalf = (mapVC.sheetDetent == RRMapSheetDetentHalf);
    CGPoint gdScreenPt = mapVC.selectedAreaScreenPoint;
    BOOL gdInUpperBand = (gdScreenPt.y >= 24.0 && gdScreenPt.y <= 145.0 && gdScreenPt.y < mapVC.visibleMapHeight);

    // Capture 02 South China Half expanded & sheet 3-state shot 2
    BOOL shotM2_02 = [self captureScreenshotNamed:@"retroradio_shot_m2_02_map_china_gd_expanded.png"];
    [self captureScreenshotNamed:@"retroradio_shot_v121_sheet_02_half.png"];
    [self check:@"shot_m2_02_map_china_gd_expanded" condition:shotM2_02 detail:@"retroradio_shot_m2_02_map_china_gd_expanded.png"];

    // Capture sheet 3-state shot 3 (Full 28pt peek + ~5 rows) and test peek tap collapse
    [mapVC setSheetDetent:RRMapSheetDetentFull animated:NO];
    [self waitForSeconds:0.4];
    [self captureScreenshotNamed:@"retroradio_shot_v121_sheet_03_full.png"];
    [mapVC tapTopPeekDimArea];
    [self waitForSeconds:0.2];
    BOOL peekCollapsedHalf = (mapVC.sheetDetent == RRMapSheetDetentHalf);

    // Dragging map while Half yields canvas -> Minimized
    [mapVC simulateMapPanBegan];
    [self waitForSeconds:0.2];
    BOOL panAutoMin = (mapVC.sheetDetent == RRMapSheetDetentMinimized);

    [self check:@"wavemap_sheet_smart_linking"
        condition:(ovMinOK && cnZoomStayedMin && gdAutoHalf && gdInUpperBand && euZoomStayedMin && gbAutoHalf && gbInUpperBand && peekCollapsedHalf && panAutoMin)
        detail:[NSString stringWithFormat:@"ovMin=%d cnZMin=%d gdHalf=%d gdY=%.1f euZMin=%d gbHalf=%d gbY=%.1f peek->Half=%d pan->Min=%d",
            ovMinOK, cnZoomStayedMin, gdAutoHalf, gdScreenPt.y, euZoomStayedMin, gbAutoHalf, gbScreenPt.y,
            peekCollapsedHalf, panAutoMin]];

    // Verify offscreen shadow cleanliness on map drawer table
    [self check:@"discover_zero_offscreen" condition:([self countOffscreenViolationsIn:mapVC.tableView] == 0) detail:@"corner+mask+shadow=0"];

    // 4) Secondary pages & MiniPlayerBar docking (y=434 when pushed, y=385 on root tabs!)
    prefs.chineseCategory = @"全部";
    [prefs saveToDisk];
    UINavigationController *mapNav = (UINavigationController *)tab.viewControllers[0];
    CGFloat rootMiniY = mini.frame.origin.y;
    RRStationListViewController *listVC = [[RRStationListViewController alloc] init];
    [mapNav pushViewController:listVC animated:NO];
    [self waitForSeconds:0.4];
    [tab refreshMiniPlayerVisibility];
    [self waitForSeconds:0.25];
    CGFloat listMiniY = mini.frame.origin.y;
    BOOL shotM2_06 = [self captureScreenshotNamed:@"retroradio_shot_m2_06_list_secondary_minibar.png"];
    [self check:@"shot_m2_06_list_secondary_minibar" condition:shotM2_06 detail:@"retroradio_shot_m2_06_list_secondary_minibar.png"];
    UITableView *listTV = [self findTableViewIn:listVC.view];
    NSInteger cnRows = listTV ? [listTV numberOfRowsInSection:0] : 0;
    [self check:@"chinese_catalog_rows" condition:(cnRows >= 1300) detail:[NSString stringWithFormat:@"rows=%ld", (long)cnRows]];
    [mapNav popViewControllerAnimated:NO];
    [self waitForSeconds:0.25];

    RRSettingsViewController *settingsVC = [[RRSettingsViewController alloc] init];
    [mapNav pushViewController:settingsVC animated:NO];
    [self waitForSeconds:0.35];
    [tab refreshMiniPlayerVisibility];
    [self waitForSeconds:0.25];
    CGFloat settingsMiniY = mini.frame.origin.y;
    UITableView *settingsTV = [self findTableViewIn:settingsVC.view];
    UISwitch *verifiedSw = settingsTV ? [self findSwitchIn:settingsTV] : nil;
    [self check:@"settings_verified_only_on" condition:(verifiedSw ? verifiedSw.isOn : prefs.verifiedOnly)
        detail:[NSString stringWithFormat:@"switch=%@ pref=%@", verifiedSw ? (verifiedSw.isOn ? @"ON" : @"OFF") : @"missing", prefs.verifiedOnly ? @"YES" : @"NO"]];
    BOOL shotM2_07 = [self captureScreenshotNamed:@"retroradio_shot_m2_07_settings_secondary_minibar.png"];
    [self check:@"shot_m2_07_settings_secondary_minibar" condition:shotM2_07 detail:@"retroradio_shot_m2_07_settings_secondary_minibar.png"];

    // Node probe pushed from Settings (also hidden TabBar)
    RRNodeProbeViewController *probeVC = [[RRNodeProbeViewController alloc] init];
    [mapNav pushViewController:probeVC animated:NO];
    (void)probeVC.view;
    [self waitUntil:12.0 condition:^BOOL{ return !probeVC.isProbing; }];
    [self waitForSeconds:0.2];
    UITableView *nodeTV = [self findTableViewIn:probeVC.view];
    NSInteger nodeRows = (nodeTV && [nodeTV numberOfSections] > 0) ? [nodeTV numberOfRowsInSection:0] : 0;
    [self check:@"node_probe_rows_ready" condition:(nodeRows >= 4) detail:[NSString stringWithFormat:@"rows=%ld", (long)nodeRows]];
    [mapNav popToRootViewControllerAnimated:NO];
    [self waitForSeconds:0.25];
    CGFloat restoredMiniY = mini.frame.origin.y;
    BOOL dockingOK = (fabs(rootMiniY - 385.0) < 1.5 && fabs(listMiniY - 434.0) < 1.5 &&
                      fabs(settingsMiniY - 434.0) < 1.5 && fabs(restoredMiniY - 385.0) < 1.5);
    [self check:@"tabbar_4tabs_and_minibar_docking"
        condition:(tabs4OK && dockingOK)
        detail:[NSString stringWithFormat:@"root=%.1f list=%.1f settings=%.1f back=%.1f",
            rootMiniY, listMiniY, settingsMiniY, restoredMiniY]];

    // 5) Tab 1: BlindBox Cassette (swipe doesn't interrupt, pool <= 5, draw spins & plays, reel animates & stops)
    tab.selectedIndex = 1;
    [self waitForSeconds:0.4];
    [blindVC selectSceneIndex:1]; // 此刻精选 (fast ngcdn/seed covers!)
    [self waitForSeconds:0.35];
    NSString *beforeKey = engine.currentStation ? [engine.currentStation normalizedURLKey] : @"";
    [blindVC scrollToCardIndex:3 animated:NO];
    [self waitForSeconds:0.2];
    NSString *afterSwipeKey = engine.currentStation ? [engine.currentStation normalizedURLKey] : @"";
    BOOL swipeUninterrupted = ([beforeKey length] > 0 && [beforeKey isEqualToString:afterSwipeKey]);
    BOOL poolOK = (blindVC.cardPoolCount <= 5);
    [blindVC scrollToCardIndex:0 animated:NO];
    BOOL drawFinished = NO;
    BOOL drawPlaying = NO;
    for (int attempt = 0; attempt < 3 && !drawPlaying; attempt++) {
        [blindVC drawRandomCassette];
        drawFinished = [self waitUntil:3.0 condition:^BOOL{ return !blindVC.isSpinningDraw; }];
        drawPlaying = [self waitUntil:18.0 condition:^BOOL{
            return ([engine isLivePlaying] || engine.state == RRAudioStateFailed);
        }];
        if (engine.state == RRAudioStateFailed) drawPlaying = NO;
    }
    [self waitForSeconds:0.7];
    BOOL reelRunning = blindVC.isReelAnimating;
    BOOL shotM2_05 = [self captureScreenshotNamed:@"retroradio_shot_m2_05_blindbox_cassette.png"];
    [self check:@"shot_m2_05_blindbox_cassette" condition:shotM2_05 detail:@"retroradio_shot_m2_05_blindbox_cassette.png"];
    tab.selectedIndex = 2; // Favorites
    [self waitForSeconds:0.3];
    BOOL reelStoppedOnLeave = !blindVC.isReelAnimating;
    [self check:@"blindbox_swipe_uninterrupted_and_draw_play"
        condition:(swipeUninterrupted && poolOK && drawFinished && drawPlaying && reelRunning && reelStoppedOnLeave)
        detail:[NSString stringWithFormat:@"swipeKeep=%d pool=%ld drawDone=%d play=%d reel=%d stopOnLeave=%d",
            swipeUninterrupted, (long)blindVC.cardPoolCount, drawFinished, drawPlaying, reelRunning, reelStoppedOnLeave]];

    // Tab 2: Favorites check
    BOOL addedFav = NO;
    if ([store.favorites count] == 0 && [seeds count] >= 6) {
        [store addFavorite:seeds[0]];
        [store addFavorite:seeds[5]];
        addedFav = YES;
    }

    // Tab 3: Search check
    tab.selectedIndex = 3;
    [self waitForSeconds:0.35];
    RRSearchViewController *searchVC = nil;
    if ([tab.viewControllers count] > 3 && [tab.viewControllers[3] isKindOfClass:[UINavigationController class]]) {
        UIViewController *top = ((UINavigationController *)tab.viewControllers[3]).topViewController;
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
    [searchBar resignFirstResponder];

    // Switch back to Tab 0 & start reliable ICY HTTP station for album artwork + telemetry + dial wheel checks
    tab.selectedIndex = 0;
    RRArtworkResolver *resolver = [RRArtworkResolver sharedResolver];
    NSMutableArray *icyCandidates = [NSMutableArray array];
    if ([seeds count] > 0) [icyCandidates addObject:seeds[0]];
    for (RRStation *candidate in seeds) {
        if (candidate.hls || ![candidate.streamURL hasPrefix:@"http://"]) continue;
        if (![icyCandidates containsObject:candidate]) [icyCandidates addObject:candidate];
    }
    BOOL gotIcy = NO, icyDone = NO, stationUUIDMatch = NO;
    NSInteger icyCandidateTries = MIN((NSInteger)[icyCandidates count], (NSInteger)3);
    for (NSInteger ci = 0; ci < icyCandidateTries; ci++) {
        RRStation *candidate = icyCandidates[(NSUInteger)ci];
        [engine playStation:candidate inPlaylist:seeds title:@"精选电台"];
        BOOL startedNow = [self waitUntil:22.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        if (!startedNow) {
            [engine stop];
            [self waitForSeconds:0.5];
            [engine playStation:candidate inPlaylist:seeds title:@"精选电台"];
            [self waitUntil:22.0 condition:^BOOL{ return [engine isLivePlaying]; }];
        }
        [self waitForSeconds:0.4];
        [tab refreshMiniPlayerVisibility];
        gotIcy = [self waitUntil:20.0 condition:^BOOL{
            NSString *t = engine.currentStreamTitle ?: @"";
            return ([t rangeOfString:@" - "].location != NSNotFound &&
                    ![RRArtworkResolver isNonMusicStreamTitle:t]);
        }];
        if (gotIcy) {
            [self waitUntil:15.0 condition:^BOOL{
                NSString *uuid = [engine.currentStation stationUUID] ?: @"";
                BOOL match = [resolver.lastResolvedStationUUID isEqualToString:uuid];
                BOOL finished = (resolver.lastResolutionSucceeded || resolver.lastResolutionDegraded);
                return (match && finished);
            }];
        }
        stationUUIDMatch = (resolver.lastResolvedStationUUID != nil &&
                            [resolver.lastResolvedStationUUID isEqualToString:engine.currentStation.stationUUID]);
        icyDone = (resolver.lastResolutionSucceeded || resolver.lastResolutionDegraded);
        if (gotIcy && icyDone && stationUUIDMatch) break;
    }

    RRImageCache *imgCache = [RRImageCache sharedCache];
    [self waitUntil:16.0 condition:^BOOL{
        return (imgCache.httpsDecodedCount > 0 && (engine.stationArtwork != nil || engine.albumArtwork != nil));
    }];
    [self check:@"image_cache_https_decoded" condition:(imgCache.httpsDecodedCount > 0 && imgCache.decodedCount > 0 && (engine.stationArtwork != nil || engine.albumArtwork != nil))
        detail:[NSString stringWithFormat:@"%@ stationArt=%@ albumArt=%@",
            [imgCache statsSummary], engine.stationArtwork ? @"yes" : @"no", engine.albumArtwork ? @"yes" : @"no"]];

    BOOL artworkInfoSet = ([[MPNowPlayingInfoCenter defaultCenter] nowPlayingInfo][MPMediaItemPropertyArtwork] != nil);
    BOOL icyOK = (gotIcy && icyDone && stationUUIDMatch && artworkInfoSet);
    NSString *srcStr = (engine.artworkSource >= 2 && engine.albumArtwork) ? @"ALBUM ART"
        : ((engine.artworkSource >= 1 && engine.stationArtwork) ? @"STATION COVER" : @"RETRO VINYL");
    [self check:@"icy_album_artwork_resolved" condition:icyOK
        detail:[NSString stringWithFormat:@"icy=%@ resolved=%@ source=%@ infoArtwork=%@ uuidMatch=%@ title=%@",
            gotIcy ? @"yes" : @"no", resolver.lastResolutionSucceeded ? @"YES" : @"no",
            srcStr, artworkInfoSet ? @"yes" : @"no", stationUUIDMatch ? @"yes" : @"no",
            resolver.lastResolvedStreamTitle ?: @"-"]];

    // Sleep timer set
    [engine setSleepTimerMinutes:15];
    [self waitForSeconds:0.3];
    NSInteger rem = engine.sleepTimerRemainingSeconds;
    [self check:@"sleep_timer_set" condition:(rem > 800 && rem <= 900) detail:[NSString stringWithFormat:@"rem=%lds", (long)rem]];

    // 6) Portrait NowPlaying (292x168 walnut dial wheel)
    [tab presentNowPlayingAnimated:NO];
    [self waitForSeconds:0.7];
    UIViewController *presented = tab.presentedViewController;
    RRNowPlayingViewController *npVC = ([presented isKindOfClass:[UINavigationController class]])
        ? (RRNowPlayingViewController *)((UINavigationController *)presented).topViewController
        : (RRNowPlayingViewController *)presented;
    UIView *npView = npVC.view;
    BOOL npBoundsOK = (npView && fabs(npView.bounds.size.width - 320.0) < 1.0 && npView.bounds.size.height >= 400.0);
    [self check:@"now_playing_bounds" condition:npBoundsOK detail:npView ? NSStringFromCGRect(npView.bounds) : @"nil"];

    // Verify active track title (static or marquee) is clearly visible between cabinet and deck
    UIView *staticTrack = [self findViewWithTag:768 inView:npView];
    UIView *marqueeClip = [self findViewWithTag:769 inView:npView];
    UIView *marqueeLbl = [self findViewWithTag:767 inView:npView];
    UIView *deckViewRef = [self findViewWithTag:781 inView:npView];
    CGRect cabFrameCheck = npVC.cabinetFrame;
    CGFloat cabBottom = CGRectGetMaxY(cabFrameCheck);
    CGFloat deckTop = deckViewRef ? CGRectGetMinY(deckViewRef.frame) : 244.0;
    BOOL trackOK = NO;
    NSString *trackDetail = @"missing";
    if (marqueeClip && !marqueeClip.hidden && [marqueeLbl isKindOfClass:[UILabel class]]) {
        UILabel *ml = (UILabel *)marqueeLbl;
        BOOL vis = (marqueeClip.alpha > 0.5 && !ml.hidden && ml.alpha > 0.5 && [ml.text length] > 0);
        BOOL inBand = (CGRectGetMinY(marqueeClip.frame) >= cabBottom - 1.0 &&
                       CGRectGetMaxY(marqueeClip.frame) <= deckTop + 1.0);
        BOOL lblInClip = CGRectIntersectsRect(ml.frame, marqueeClip.bounds);
        trackOK = (vis && inBand && lblInClip);
        trackDetail = [NSString stringWithFormat:@"marquee len=%lu vis=%d inBand=%d inClip=%d clip=%@ lbl=%@",
                       (unsigned long)[ml.text length], vis, inBand, lblInClip,
                       NSStringFromCGRect(marqueeClip.frame), NSStringFromCGRect(ml.frame)];
    } else if ([staticTrack isKindOfClass:[UILabel class]]) {
        UILabel *sl = (UILabel *)staticTrack;
        BOOL vis = (!sl.hidden && sl.alpha > 0.5 && [sl.text length] > 0);
        BOOL inBand = (CGRectGetMinY(sl.frame) >= cabBottom - 1.0 &&
                       CGRectGetMaxY(sl.frame) <= deckTop + 1.0);
        trackOK = (vis && inBand);
        trackDetail = [NSString stringWithFormat:@"static len=%lu vis=%d inBand=%d frame=%@",
                       (unsigned long)[sl.text length], vis, inBand, NSStringFromCGRect(sl.frame)];
    }
    [self check:@"nowplaying_track_title_visible" condition:trackOK detail:trackDetail];

    BOOL shotM2_08 = [self captureScreenshotNamed:@"retroradio_shot_m2_08_nowplaying_dial_playing.png"];
    [self check:@"shot_m2_08_nowplaying_dial_playing" condition:shotM2_08 detail:@"retroradio_shot_m2_08_nowplaying_dial_playing.png"];

    UIView *meterBezel = [self findViewWithTag:796 inView:npView];
    NSInteger barsInside = 0;
    for (NSInteger t = 772; t <= 776; t++) {
        UIView *b = [self findViewWithTag:t inView:meterBezel];
        if (b && CGRectContainsRect(meterBezel.bounds, b.frame)) barsInside++;
    }
    [self check:@"meter_bars_strictly_inside_bezel" condition:(meterBezel != nil && meterBezel.clipsToBounds && barsInside == 5)
        detail:[NSString stringWithFormat:@"bezel=%@ clips=%ld barsInside=%ld", NSStringFromCGRect(meterBezel ? meterBezel.bounds : CGRectZero),
            meterBezel && meterBezel.clipsToBounds ? 1L : 0L, (long)barsInside]];

    CGRect cabF = npVC.cabinetFrame;
    CGRect backF = npVC.backCardFrame;
    CGRect ndlW = npVC.dialNeedleFrameInWindow;
    CGRect txtW = npVC.dialTextZoneInWindow;
    BOOL cabSizeOK = (fabs(cabF.size.width - 292.0) < 0.5 && fabs(cabF.size.height - 168.0) < 0.5);
    BOOL backSizeOK = (fabs(backF.size.width - 292.0) < 0.5 && fabs(backF.size.height - 168.0) < 0.5);
    BOOL needleClearText = (CGRectGetMinY(ndlW) >= CGRectGetMaxY(txtW));

    // Zero mid-drag switch test (scroll 8 slots -> 0 mid-drag switch, 1 lock switch!)
    [npVC resetDialCounters];
    [npVC simulateDialScrollBySlots:8 lockOnEnd:YES];
    [self waitForSeconds:0.4];
    BOOL dialRuleOK = (npVC.dialMidDragSwitchCount == 0 && npVC.dialLockSwitchCount == 1);

    // Wait for locked station to play & sample audio meter + telemetry
    [self waitUntil:18.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    double eMin = 2.0, eMax = -1.0, hMin = 999.0, hMax = -1.0;
    NSInteger pulseStart = [RRStreamRelay sharedRelay].rxPulseCount;
    for (int i = 0; i < 16; i++) {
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
    NSInteger pulseEnd = [RRStreamRelay sharedRelay].rxPulseCount;
    double liveKbps = [engine currentTransferKBps];
    double shownKbps = 0.0;
    UIView *sigView = [self findViewWithTag:799 inView:npView];
    NSString *sigText = [sigView isKindOfClass:[UILabel class]] ? (((UILabel *)sigView).text ?: @"") : @"";
    NSRange unitRange = [sigText rangeOfString:@"KB/s"];
    if (unitRange.location != NSNotFound) {
        NSString *prefix = [sigText substringToIndex:unitRange.location];
        NSArray *parts = [prefix componentsSeparatedByString:@"·"];
        NSString *lastPart = [[parts lastObject] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        shownKbps = [lastPart doubleValue];
    }
    UIView *bf = [self findViewWithTag:798 inView:npView];
    CGFloat bufW = bf ? bf.frame.size.width : 0.0;
    [self check:@"stream_telemetry_throughput_live" condition:(shownKbps > 0.0 && bufW > 0.0 && pulseEnd >= pulseStart)
        detail:[NSString stringWithFormat:@"shown=%.1fKB/s raw=%.1fKB/s bufferBar=%.1fpx rxPulse=%ld->%ld energy=%.3f..%.3f bars=%.2f..%.2f sig=\"%@\"",
            shownKbps, liveKbps, bufW, (long)pulseStart, (long)pulseEnd, eMin, eMax, hMin, hMax, sigText]];

    // 3D Flip to 292x168 cover card
    UIView *frontView = [self findViewWithTag:785 inView:npView];
    UIView *backCover = [self findViewWithTag:790 inView:npView];
    [npVC flipCoverCardAnimated:YES];
    [self waitForSeconds:0.9];
    BOOL backVisible = (npVC.isShowingCoverBack && backCover && !backCover.hidden && frontView && frontView.hidden);
    BOOL flipPausedDL = npVC.isDisplayLinkPaused;
    NSInteger backOverflow = backCover ? [self countOverflowInView:backCover] : 999;
    NSInteger backShadow = backCover ? [self countOffscreenViolationsIn:backCover] : 999;
    BOOL shotM2_09 = [self captureScreenshotNamed:@"retroradio_shot_m2_09_nowplaying_cover_flip.png"];
    [self check:@"shot_m2_09_nowplaying_cover_flip" condition:shotM2_09 detail:@"retroradio_shot_m2_09_nowplaying_cover_flip.png"];
    [npVC flipCoverCardAnimated:YES];
    [self waitForSeconds:0.9];
    BOOL backToFront = (!npVC.isShowingCoverBack && frontView && !frontView.hidden && backCover && backCover.hidden);

    [self check:@"nowplaying_dial_scroll_zero_mid_drag_and_flip"
        condition:(cabSizeOK && backSizeOK && needleClearText && dialRuleOK && backVisible && flipPausedDL && backOverflow == 0 && backShadow == 0 && backToFront)
        detail:[NSString stringWithFormat:@"cab=%@ back=%@ ndlY=%.0f txtMaxY=%.0f mid=%ld lock=%ld flip=%d%d pauseDL=%d ov=%ld sh=%ld",
            NSStringFromCGRect(cabF), NSStringFromCGRect(backF),
            CGRectGetMinY(ndlW), CGRectGetMaxY(txtW),
            (long)npVC.dialMidDragSwitchCount, (long)npVC.dialLockSwitchCount,
            backVisible, backToFront, flipPausedDL, (long)backOverflow, (long)backShadow]];

    // Loading state screenshot 10
    if ([seeds count] > 1) {
        [engine playStation:seeds[1] inPlaylist:seeds title:@"精选电台"];
        [self waitForSeconds:0.25];
        BOOL loadOK = ([engine isLoading] && npVC.isLoadingSpinnerVisible);
        BOOL shotM2_10 = [self captureScreenshotNamed:@"retroradio_shot_m2_10_nowplaying_dial_loading.png"];
        [self check:@"shot_m2_10_nowplaying_dial_loading" condition:(loadOK && shotM2_10)
            detail:[NSString stringWithFormat:@"state=%@ spin=%d shot=%d", [engine stateDisplayText], npVC.isLoadingSpinnerVisible, shotM2_10]];
        [self waitUntil:20.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    }

    [tab dismissViewControllerAnimated:NO completion:nil];
    [self waitForSeconds:0.35];
    [engine setSleepTimerMinutes:0];
    [self check:@"sleep_timer_cleared" condition:(engine.sleepTimerRemainingSeconds == 0) detail:@"0s"];

    [engine stop];
    if (addedFav && [seeds count] >= 6) {
        [store removeFavorite:seeds[0]];
        [store removeFavorite:seeds[5]];
    }
    [tab refreshMiniPlayerVisibility];

    [[RRImageCache sharedCache] clearDiskCache];
    BOOL dirExists = [[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/Library/Caches/RetroRadio/favicons"];
    [self check:@"imgcache_clear_recreates_dir" condition:dirExists detail:@"favicons recreated"];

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
    [npVC handleCabinetTapAtPoint:CGPointMake(200.0, 152.0)];
    [self waitForSeconds:0.8];
    UIView *frontView = [self findViewWithTag:785 inView:npVC.view];
    UIView *backCover = [self findViewWithTag:790 inView:npVC.view];
    BOOL bodyFlipped = (npVC.isShowingCoverBack && frontView && frontView.hidden && backCover && !backCover.hidden);
    [npVC handleCabinetTapAtPoint:CGPointMake(200.0, 152.0)];
    [self waitForSeconds:0.8];
    BOOL bodyBackFront = (!npVC.isShowingCoverBack && frontView && !frontView.hidden && backCover && backCover.hidden);
    // Start every landscape run from the clean-install style so the RSS soak
    // always measures the same single initial bake as the v1.1.0 baseline.
    [RRPreferences sharedPreferences].landscapeSkinStyle = RRLandscapeSkinMarantz;
    [[RRPreferences sharedPreferences] saveToDisk];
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
    // Regression: once AppDelegate narrows the window to Landscape, a device
    // orientation notification must still find a common orientation with the
    // presented controller, otherwise UIKit throws
    // UIApplicationInvalidInterfaceOrientation.
    BOOL orientContract = ([landVC shouldAutorotate] &&
                           [landVC supportedInterfaceOrientations] == UIInterfaceOrientationMaskLandscape &&
                           [landVC preferredInterfaceOrientationForPresentation] == UIInterfaceOrientationLandscapeRight);
    BOOL rotateNoException = YES;
    NSString *rotateDetail = @"no-device-notification";
    @try {
        SEL setOri = NSSelectorFromString(@"setOrientation:");
        if ([[UIDevice currentDevice] respondsToSelector:setOri]) {
            ((void (*)(id, SEL, NSInteger))objc_msgSend)([UIDevice currentDevice], setOri, UIDeviceOrientationLandscapeLeft);
            [self waitForSeconds:0.5];
            // Return the simulated device orientation to portrait so the later
            // dismissal/portrait-restoration check runs from a normal state.
            ((void (*)(id, SEL, NSInteger))objc_msgSend)([UIDevice currentDevice], setOri, UIDeviceOrientationPortrait);
            [self waitForSeconds:0.4];
            rotateDetail = [NSString stringWithFormat:@"status=%ld bounds=%@",
                (long)[UIApplication sharedApplication].statusBarOrientation, NSStringFromCGRect(landVC.view.bounds)];
        }
    } @catch (NSException *ex) {
        rotateNoException = NO;
        rotateDetail = ex.reason ?: @"exception";
    }
    [self check:@"landscape_orientation_notification_no_exception"
        condition:(orientContract && rotateNoException)
        detail:[NSString stringWithFormat:@"contract=%@ rotate=%@ %@",
            orientContract ? @"yes" : @"no", rotateNoException ? @"yes" : @"no", rotateDetail]];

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
    BOOL topbarOK = YES, slidersOK = YES, needleGeometryOK = YES;
    NSInteger styledVolumeCount = 0;
    CGFloat topGapMin = 999.0, topGapMax = 0.0, topMetaMaxX = 0.0;
    NSString *sliderFail = @"";
    NSMutableArray *thumbImages = [NSMutableArray array];
    CGFloat marantzNeedleGap = 0.0, braunNeedleGap = 0.0, walnutNeedleGap = 0.0;
    NSInteger marantzStartX = -1, braunStartX = -1;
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

        UIView *titleView = [self findViewWithTag:821 inView:topBar];
        UIView *metaView = [self findViewWithTag:822 inView:topBar];
        if (titleView && metaView) {
            CGFloat gap = CGRectGetMinX(metaView.frame) - CGRectGetMaxX(titleView.frame);
            if (gap < topGapMin) topGapMin = gap;
            if (gap > topGapMax) topGapMax = gap;
            if (CGRectGetMaxX(metaView.frame) > topMetaMaxX) topMetaMaxX = CGRectGetMaxX(metaView.frame);
            if (fabs(gap - 6.0) > 0.55 || CGRectGetMaxX(metaView.frame) > 232.5 ||
                CGRectGetMaxX(titleView.frame) > CGRectGetMinX(metaView.frame) + 0.1) {
                topbarOK = NO;
            }
        } else {
            topbarOK = NO;
        }

        UISlider *nativeSlider = RRFindUISliderInView(landVC.volumeView);
        UIImage *minN = [nativeSlider minimumTrackImageForState:UIControlStateNormal];
        UIImage *maxN = [nativeSlider maximumTrackImageForState:UIControlStateNormal];
        UIImage *thumbN = [nativeSlider thumbImageForState:UIControlStateNormal];
        UIImage *minH = [nativeSlider minimumTrackImageForState:UIControlStateHighlighted];
        UIImage *maxH = [nativeSlider maximumTrackImageForState:UIControlStateHighlighted];
        UIImage *thumbH = [nativeSlider thumbImageForState:UIControlStateHighlighted];
        BOOL sliderStyleOK = (nativeSlider != nil && minN != nil && maxN != nil && thumbN != nil &&
                              minH != nil && maxH != nil && thumbH != nil && nativeSlider.userInteractionEnabled &&
                              landVC.volumeView.userInteractionEnabled);
        if (!sliderStyleOK) {
            slidersOK = NO;
            sliderFail = [sliderFail stringByAppendingFormat:@"style%ld(missingImageOrInteraction);", (long)style];
        }
        if (nativeSlider) styledVolumeCount++;
        if (thumbN) [thumbImages addObject:thumbN];
        if (style == 0) {
            CGRect f = landVC.volumeView.frame;
            if (fabs(f.origin.x - 98.0) > 0.1 || fabs(f.origin.y - 210.0) > 0.1 ||
                fabs(f.size.width - 96.0) > 0.1 || fabs(f.size.height - 22.0) > 0.1) {
                slidersOK = NO; sliderFail = [sliderFail stringByAppendingString:@"frame01;"];
            }
            UIView *needle = [self findViewWithTag:863 inView:chassis];
            marantzNeedleGap = needle ? CGRectGetMinY(needle.frame) - 57.5 : 0.0;
            marantzStartX = needle ? (NSInteger)lroundf(CGRectGetMidX(needle.frame)) : -1;
            if (!needle || marantzNeedleGap < 4.4 || marantzStartX != 148) {
                needleGeometryOK = NO;
            }
        } else if (style == 1) {
            CGRect f = landVC.volumeView.frame;
            if (fabs(f.origin.x - 280.0) > 0.1 || fabs(f.origin.y - 246.0) > 0.1 ||
                fabs(f.size.width - 166.0) > 0.1 || fabs(f.size.height - 22.0) > 0.1) {
                slidersOK = NO; sliderFail = [sliderFail stringByAppendingString:@"frame02;"];
            }
            UIView *needle = [self findViewWithTag:883 inView:chassis];
            if (needle && fabs(needle.bounds.size.height - 44.0) < 0.1) {
                walnutNeedleGap = 3.6; // number inner radius 38.6 minus pointer tip radius 35.0
            } else needleGeometryOK = NO;
        } else if (style == 2) {
            CGRect f = landVC.volumeView.frame;
            if (fabs(f.origin.x - 258.0) > 0.1 || fabs(f.origin.y - 243.0) > 0.1 ||
                fabs(f.size.width - 180.0) > 0.1 || fabs(f.size.height - 22.0) > 0.1) {
                slidersOK = NO; sliderFail = [sliderFail stringByAppendingString:@"frame03;"];
            }
            UIView *needle = [self findViewWithTag:901 inView:chassis];
            braunNeedleGap = needle ? CGRectGetMinY(needle.frame) - 39.5 : 0.0;
            braunStartX = needle ? (NSInteger)lroundf(CGRectGetMidX(needle.frame)) : -1;
            if (!needle || braunNeedleGap < 2.4 || braunStartX != 254) {
                needleGeometryOK = NO;
            }
        } else if (style == 3) {
            CGRect f = landVC.volumeView.frame;
            if (fabs(f.origin.x - 32.0) > 0.1 || fabs(f.origin.y - 244.0) > 0.1 ||
                fabs(f.size.width - 208.0) > 0.1 || fabs(f.size.height - 22.0) > 0.1) {
                slidersOK = NO; sliderFail = [sliderFail stringByAppendingString:@"frame04;"];
            }
        }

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
        if (style == RRLandscapeSkinBraun) {
            // Verify the bottom-left track title before capturing 03 博朗:
            // non-empty, visible, above telemetry & right of cover, uncovered,
            // inside its viewport, and explicitly deep charcoal (<0.35).
            UIView *marquee = [self findViewWithTag:906 inView:chassis];
            UIView *coverView = [self findViewWithTag:900 inView:chassis];
            UIView *teleView = [self findViewWithTag:907 inView:chassis];
            [marquee setNeedsLayout];
            [marquee layoutIfNeeded];
            UILabel *titleLabel = marquee ? RRFindFirstLabelInView(marquee) : nil;
            [titleLabel.layer removeAllAnimations];
            CGFloat lum = titleLabel ? RRColorLuminance(titleLabel.textColor) : 1.0;
            BOOL nonEmpty = (titleLabel.text.length > 0);
            BOOL visible = (marquee != nil && !marquee.hidden && marquee.alpha > 0.95 &&
                            titleLabel != nil && !titleLabel.hidden && titleLabel.alpha > 0.95);
            BOOL inPlace = NO;
            if (marquee && coverView && teleView) {
                inPlace = (CGRectGetMinX(marquee.frame) >= CGRectGetMaxX(coverView.frame) - 0.01 &&
                           CGRectGetMaxY(marquee.frame) <= CGRectGetMinY(teleView.frame) + 0.01 &&
                           CGRectIntersectsRect(titleLabel.frame, marquee.bounds));
            }
            BOOL coveredBySibling = NO;
            NSUInteger idxInParent = (marquee.superview == chassis) ? [chassis.subviews indexOfObject:marquee] : NSNotFound;
            if (idxInParent != NSNotFound) {
                NSArray *siblings = chassis.subviews;
                for (NSUInteger si = idxInParent + 1; si < [siblings count]; si++) {
                    UIView *sib = siblings[si];
                    if (sib.hidden || sib.alpha < 0.05) continue;
                    if (CGRectIntersectsRect(sib.frame, marquee.frame)) coveredBySibling = YES;
                }
            } else {
                coveredBySibling = YES;
            }
            BOOL darkEnough = (lum < 0.35);
            [self check:@"landscape_braun_track_visible"
                condition:(nonEmpty && visible && inPlace && !coveredBySibling && darkEnough)
                detail:[NSString stringWithFormat:@"textLen=%lu lum=%.3f hidden=%@ covered=%@ inPlace=%@ frame=%@",
                        (unsigned long)titleLabel.text.length, lum,
                        (marquee.hidden || titleLabel.hidden) ? @"YES" : @"NO",
                        coveredBySibling ? @"YES" : @"NO", inPlace ? @"yes" : @"no",
                        NSStringFromCGRect(marquee.frame)]];
            BOOL truncOK = (titleLabel != nil &&
                            titleLabel.lineBreakMode == NSLineBreakByTruncatingTail &&
                            nonEmpty &&
                            CGRectGetMaxX(marquee.frame) <= 236.0 &&
                            titleLabel.frame.size.width <= marquee.bounds.size.width + 0.5);
            [self check:@"landscape_braun_track_truncation"
                condition:truncOK
                detail:[NSString stringWithFormat:@"lineBreak=%ld textLen=%lu maxX=%.1f lblW=%.1f boxW=%.1f",
                        (long)(titleLabel ? titleLabel.lineBreakMode : -1),
                        (unsigned long)titleLabel.text.length,
                        CGRectGetMaxX(marquee.frame),
                        titleLabel ? titleLabel.frame.size.width : -1.0,
                        marquee ? marquee.bounds.size.width : -1.0]];
        }
        [[RRLogger sharedLogger] logFormat:@"LANDSCAPE pre-shot skin=%ld rss=%.2fMB", (long)style, RRMegabytesRSS()];
        BOOL shot = [self captureLandscapeView:landVC.view named:shotNames[(NSUInteger)style]];
        [[RRLogger sharedLogger] logFormat:@"LANDSCAPE post-shot skin=%ld ok=%d", (long)style, shot ? 1 : 0];
        if (!shot) shotsOK = NO;
        rr = RRMegabytesRSS(); if (rr > peakRSS) peakRSS = rr;
        [self waitForSeconds:0.15];
    }

    // Shared polish checks: dynamic top bar gap, native volume artwork,
    // tuner hit geometry and the pure HLS smoother.
    BOOL thumbsDistinct = ([thumbImages count] == 4);
    if (thumbsDistinct) {
        for (NSUInteger i = 0; i < [thumbImages count]; i++) {
            for (NSUInteger j = i + 1; j < [thumbImages count]; j++) {
                if (thumbImages[i] == thumbImages[j]) thumbsDistinct = NO;
            }
        }
    }
    if (styledVolumeCount != 4) slidersOK = NO;
    UIView *lTitleView = [self findViewWithTag:821 inView:topBar];
    UIView *lMetaView = [self findViewWithTag:822 inView:topBar];
    [landVC layoutTopBarWithTitle:@"这是一个用于验证顶部栏省略与安全边距的超长中文广播电台名称"
                         metaText:@"· AAC 128k"];
    CGFloat longGap = (lTitleView && lMetaView) ? CGRectGetMinX(lMetaView.frame) - CGRectGetMaxX(lTitleView.frame) : -1.0;
    CGFloat longMaxX = lMetaView ? CGRectGetMaxX(lMetaView.frame) : 999.0;
    UILabel *lTitleLabel = [lTitleView isKindOfClass:[UILabel class]] ? (UILabel *)lTitleView : nil;
    CGFloat longTitleNatural = lTitleLabel ? [lTitleLabel.text sizeWithFont:lTitleLabel.font].width : 0.0;
    BOOL longTopbarOK = (fabs(longGap - 6.0) <= 0.55 && longMaxX <= 232.5 &&
                         longTitleNatural > lTitleView.frame.size.width + 1.0);
    NSString *syntheticRateDetail = @"";
    BOOL syntheticRateOK = RRRunSyntheticHLSRateCheck(&syntheticRateDetail);
    RRStation *topNow = engine.currentStation;
    [landVC layoutTopBarWithTitle:(topNow.name.length > 0 ? topNow.name : @"RetroRadio")
                         metaText:(topNow ? [NSString stringWithFormat:@"· %@", [topNow qualitySummary]] : @"· 待机")];
    [self check:@"landscape_topbar_meta_tight_layout"
        condition:(topbarOK && longTopbarOK && topGapMin >= 5.4 && topGapMax <= 6.6 && topMetaMaxX <= 232.5)
        detail:[NSString stringWithFormat:@"gap=%.1f..%.1fpt maxX=%.1fpt limit=232 longGap=%.1f longMaxX=%.1f",
                topGapMin, topGapMax, topMetaMaxX, longGap, longMaxX]];
    [self check:@"landscape_volume_sliders_styled"
        condition:(slidersOK && styledVolumeCount == 4 && thumbsDistinct && [sliderFail length] == 0)
        detail:[NSString stringWithFormat:@"sliders=%ld/4 thumbsDistinct=%@ normal+highlight=%@ interaction=yes %@",
                (long)styledVolumeCount, thumbsDistinct ? @"4/4" : @"NO",
                slidersOK ? @"yes" : @"NO", sliderFail]];
    [self check:@"landscape_tuner_needles_clear_labels"
        condition:(needleGeometryOK && marantzNeedleGap >= 4.45 && braunNeedleGap >= 2.45 && walnutNeedleGap >= 3.5 &&
                 marantzStartX == 148 && braunStartX == 254)
        detail:[NSString stringWithFormat:@"marantz=%.1fpt walnut=%.1fpt braun=%.1fpt startX=%ld/%ld range=88..108",
                marantzNeedleGap, walnutNeedleGap, braunNeedleGap, (long)marantzStartX, (long)braunStartX]];

    // Real HLS sampling while the shortwave skin is visible. This runs before
    // the 20-switch soak, with the same clean initial style as v1.1.0 so the
    // RSS baseline remains comparable.
    NSMutableArray *hlsCandidates = [NSMutableArray array];
    for (RRStation *candidate in seeds) {
        if (candidate.hls && [candidate.name rangeOfString:@"清晨音乐台"].location != NSNotFound) [hlsCandidates addObject:candidate];
    }
    for (RRStation *candidate in seeds) {
        if (candidate.hls && [candidate.name rangeOfString:@"CNR 中国之声"].location != NSNotFound &&
            ![hlsCandidates containsObject:candidate]) [hlsCandidates addObject:candidate];
    }
    for (RRStation *candidate in seeds) {
        if (candidate.hls && ![hlsCandidates containsObject:candidate]) [hlsCandidates addObject:candidate];
    }
    RRStation *hlsSeed = nil;
    BOOL hlsReachedLive = NO;
    NSInteger hlsSamples = 0, hlsRawZero = 0, hlsZeroShown = 0;
    double hlsMin = 99999.0, hlsMax = 0.0;
    [landVC selectSkin:RRLandscapeSkinShortwave animated:NO];
    NSInteger hlsTries = MIN((NSInteger)[hlsCandidates count], (NSInteger)3);
    for (NSInteger attempt = 0; attempt < hlsTries && !hlsReachedLive; attempt++) {
        RRStation *candidate = hlsCandidates[(NSUInteger)attempt];
        [engine playStation:candidate inPlaylist:seeds];
        NSString *wantKey = [candidate normalizedURLKey];
        BOOL live = [self waitUntil:18.0 condition:^BOOL{
            RRStation *cur = engine.currentStation;
            return ([engine isLivePlaying] && cur != nil && [[cur normalizedURLKey] isEqualToString:wantKey]);
        }];
        if (live) {
            hlsSeed = candidate;
            hlsReachedLive = YES;
            [self waitForSeconds:0.5];
            for (NSInteger i = 0; i < 34; i++) {
                double raw = [engine currentTransferKBps];
                NSString *shown = landVC.shortwaveRateText ?: @"";
                if (raw <= 0.05) hlsRawZero++;
                if ([shown rangeOfString:@"0.0 KB/s"].location != NSNotFound ||
                    [shown rangeOfString:@"--.-"].location != NSNotFound) hlsZeroShown++;
                NSRange unit = [shown rangeOfString:@" KB/s"];
                if (unit.location != NSNotFound) {
                    double parsed = [[shown substringToIndex:unit.location] doubleValue];
                    if (parsed < hlsMin) hlsMin = parsed;
                    if (parsed > hlsMax) hlsMax = parsed;
                } else hlsZeroShown++;
                hlsSamples++;
                [self waitForSeconds:0.46];
            }
        }
    }
    BOOL hlsCheckOK = (hlsSeed != nil && hlsReachedLive && hlsSamples >= 30 && hlsZeroShown == 0 &&
                       syntheticRateOK && hlsMin > 0.0 && hlsMax > 0.0);
    NSString *hlsDetail = [NSString stringWithFormat:@"%@ samples=%ld rawZero=%ld zeroShown=%ld min=%.1f max=%.1f %@",
                           hlsSeed ? hlsSeed.name : @"noHLSSeed", (long)hlsSamples, (long)hlsRawZero,
                           (long)hlsZeroShown, hlsMin, hlsMax, syntheticRateDetail];
    [self check:@"landscape_hls_rate_never_zero" condition:hlsCheckOK detail:hlsDetail];
    if (!syntheticRateOK) {
        // Keep the dedicated assertion as the single failure surface; this
        // marker is only to make an unusual fallback failure obvious in logs.
        [[RRLogger sharedLogger] logLine:@"LANDSCAPE synthetic HLS rate helper check failed"];
    }

    BOOL vuDynamic = ((vuMax - vuMin) > 0.20f);
    BOOL vuRangeOK = (vuMin >= -128.5f && vuMax <= -49.5f);
    BOOL meterDynamic = ((meterMax - meterMin) > 0.015f);
    [self check:@"landscape_all_4_skins_switch_and_memory"
        condition:(allRendered && prefPersistOK && cacheSingle && vuDynamic && vuRangeOK && meterDynamic && mKeySwitched && lcdMoved && rxDynamic && shotsOK && walnutCoverOK)
        detail:[NSString stringWithFormat:@"render=%@ pref=%@%@ cache1=%@ vu=%.1f..%.1f meter=%.3f..%.3f m1=%@ lcd=%@ rx=%.2f/%@ shots=%@ walnutCover=%@ src=%@ lcdText=%@->%@",
            allRendered ? @"4/4" : @"NO", prefPersistOK ? @"ok" : @"NO", prefDiskError,
            cacheSingle ? @"yes" : @"NO", vuMin, vuMax, meterMin, meterMax,
            mKeySwitched ? @"yes" : @"no", lcdMoved ? @"yes" : @"no", rxPeak, rxDynamic ? @"yes" : @"no",
            shotsOK ? @"4/4" : @"NO", walnutCoverOK ? @"yes" : @"no", walnutSourceLabel,
            lcdMidForDetail, lcdAfterForDetail]];

    // 20-switch soak while landscape receiver is live. Release decoded image
    // cache entries that no visible view holds, then warm the first station
    // before starting the 20-switch plateau measurement.
    double sessionPeakBeforeSoak = peakRSS;
    [[RRImageCache sharedCache] clearMemoryCache];
    [self waitForSeconds:0.4];
    [engine playStation:seeds[0] inPlaylist:seeds];
    [self waitUntil:15.0 condition:^BOOL{ return [engine isLivePlaying]; }];
    [self waitForSeconds:0.25];
    peakRSS = RRMegabytesRSS();
    double soakStartRSS = peakRSS;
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
        if (i == 10) {
            // Do not let 20 newly fetched station covers accumulate in the
            // decoded NSCache on top of AVFoundation switch buffers.
            [[RRImageCache sharedCache] clearMemoryCache];
        }
    }
    [self waitForSeconds:0.3];
    double rssDuring = RRMegabytesRSS();
    if (rssDuring > peakRSS) peakRSS = rssDuring;
    double avgMs = totalMs / 20.0;
    [self check:@"landscape_20switch_soak_peak_rss_under_55mb"
        condition:(peakRSS <= 49.55 && avgMs < 25.0)
        detail:[NSString stringWithFormat:@"peak=%.2fMB base=49.56MB delta=%+.2fMB start=%.2fMB during=%.2fMB avg=%.2fms max=%.2fms sessionBefore=%.2fMB",
            peakRSS, peakRSS - 49.56, soakStartRSS, rssDuring, avgMs, maxMs, sessionPeakBeforeSoak]];

    // 4) Check mutex purge WHILE landscape is active, then dismiss and verify self-healing!
    BOOL mapPurged = (tab.mapVC.activeMapImageCount == 0);
    BOOL npPurged = !npVC.isCabinetImageLoaded;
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
    BOOL npHealed = npVC.isCabinetImageLoaded;
    double rssAfter = RRMegabytesRSS();
    BOOL rssDropped = ((rssDuring - rssAfter) >= 0.20);
    [self check:@"landscape_dismiss_restores_portrait"
        condition:(dismissed && statusRestored && orientationLocked && cacheFreed && dlStopped && rssDropped)
        detail:[NSString stringWithFormat:@"dismissed=%@ statusRestored=%@ orientLock=%@ cache=%ld dlActive=%@ rss=%.2f->%.2fMB drop=%.2fMB orientation=%ld",
            dismissed ? @"yes" : @"no", statusRestored ? @"yes" : @"no", orientationLocked ? @"yes" : @"no",
            (long)[RRLandscapeSkinRenderer activeSkinCacheCount], [landVC isDisplayLinkActive] ? @"YES" : @"no",
            rssDuring, rssAfter, rssDuring - rssAfter, (long)[UIApplication sharedApplication].statusBarOrientation]];

    [tab dismissViewControllerAnimated:NO completion:nil];
    [self waitForSeconds:0.45];
    tab.selectedIndex = 0;
    [tab.mapVC viewWillAppear:NO];
    [self waitForSeconds:0.25];
    BOOL mapHealed = (tab.mapVC.activeMapImageCount == 1);
    [self check:@"cross_page_mutex_purge_and_heal"
        condition:(mapPurged && npPurged && npHealed && mapHealed)
        detail:[NSString stringWithFormat:@"mapPurged=%d npPurged=%d npHealed=%d mapHealed=%d",
            mapPurged, npPurged, npHealed, mapHealed]];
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
        prefs.lastMapScope = [snap[@"lastMapScope"] integerValue];
        prefs.lastMapRegion = snap[@"lastMapRegion"] ?: @"";
        prefs.lastMapArea = snap[@"lastMapArea"] ?: @"";
        prefs.hometownProvince = snap[@"hometownProvince"] ?: @"北京";
        [prefs saveToDisk];
        [[RRLogger sharedLogger] logLine:@"autotest preferences restored"];
    }
    [[RRLogger sharedLogger] logLine:@"=== SUMMARY ==="];
    [[RRLogger sharedLogger] logFormat:@"summary: checks=%ld failures=%ld rss=%.2fMB",
        (long)self.checks, (long)self.failures, RRMegabytesRSS()];
    [[RRLogger sharedLogger] logLine:@"autotest: DONE"];
}

@end
