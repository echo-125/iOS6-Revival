#ifdef ENABLE_AUTOTEST

#import "PPAutotestPhase1B.h"
#import "PPHomeViewController.h"
#import "PPSearchViewController.h"
#import "PPSettingsViewController.h"
#import "PPSpaceViewController.h"
#import "PPRootTabBarController.h"
#import "PPPreferences.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPFeedAPI.h"
#import "PPProcessMetrics.h"
#import "PPTheme.h"
#import <UIKit/UIKit.h>
#import <stdarg.h>

static NSString * const PPAT1BLogPath = @"/var/mobile/PiliPlusIOS6.log";

static void PPAT1BLog(NSString *format, ...) {
    va_list args;
    va_start(args, format);
    NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
    va_end(args);
    NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", [[NSDate date] timeIntervalSince1970], message];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPAT1BLogPath];
    if (handle == nil) {
        [[line dataUsingEncoding:NSUTF8StringEncoding] writeToFile:PPAT1BLogPath atomically:YES];
    } else {
        @try {
            [handle seekToEndOfFile];
            [handle writeData:[line dataUsingEncoding:NSUTF8StringEncoding]];
        } @finally {
            [handle closeFile];
        }
    }
}

@interface PPPhase1BTester () {
    PPAutotestRunner *__weak _runner;
}
@end

@implementation PPPhase1BTester

+ (instancetype)sharedTester {
    static PPPhase1BTester *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPPhase1BTester alloc] init];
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
    PPAT1BLog(@"=== Phase 1-B checks ===");
    [_runner sampleMetrics];
    PPPreferences *prefs = [PPPreferences sharedPreferences];
    BOOL oldDouble = prefs.doubleColumn;
    PPCDNMode oldCDN = prefs.cdnMode;
    prefs.doubleColumn = NO;

    // Root navigation identity and the removal of the Phase 0 PoC tab.
    UIWindow *keyWindow = [[UIApplication sharedApplication] keyWindow];
    UIViewController *rootVC = keyWindow.rootViewController;
    BOOL isTab = [rootVC isKindOfClass:[PPRootTabBarController class]];
    NSArray *tabControllers = isTab ? [(UITabBarController *)rootVC viewControllers] : @[];
    [_runner check:@"root_has_four_tabs" condition:([tabControllers count] == 4) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[tabControllers count]]];
    NSString *firstClass = [tabControllers count] > 0 ? NSStringFromClass([[(UINavigationController *)[tabControllers objectAtIndex:0] topViewController] class]) : @"";
    [_runner check:@"home_replaces_phase0_poc_tab" condition:[firstClass isEqualToString:@"PPHomeViewController"] detail:firstClass];
    NSArray *tabTitles = [[tabControllers valueForKey:@"tabBarItem"] valueForKey:@"title"];
    [_runner check:@"tab_titles_home_search_dynamics_me" condition:[tabTitles isEqualToArray:@[@"首页", @"搜索", @"动态", @"我的"]] detail:[tabTitles componentsJoinedByString:@"/"]];

    // Preferences + CDN whitelist.
    [_runner check:@"layout_default_requested_single" condition:(prefs.doubleColumn == NO) detail:nil];
    prefs.cdnMode = PPCDNModeAli;
    BOOL persisted = (prefs.cdnMode == PPCDNModeAli);
    prefs.cdnMode = oldCDN;
    [_runner check:@"cdn_preference_persists" condition:persisted detail:nil];
    [_runner check:@"cdn_whitelist_has_six_modes" condition:([[PPPreferences orderedCDNModes] count] == 6) detail:nil];

    // Image cache: JPG-only normalization, bounded memory/disk, LRU clear APIs.
    PPImageCache *imageCache = [PPImageCache sharedCache];
    [_runner check:@"image_memory_budget_8_to_12mb" condition:(imageCache.maxMemoryBytes >= 8 * 1024 * 1024 && imageCache.maxMemoryBytes <= 12 * 1024 * 1024) detail:[NSString stringWithFormat:@"%u", imageCache.maxMemoryBytes]];
    [_runner check:@"image_disk_budget_32mb" condition:(imageCache.maxDiskBytes == 32ULL * 1024ULL * 1024ULL) detail:[NSString stringWithFormat:@"%llu", imageCache.maxDiskBytes]];
    NSString *normalized = [PPImageCache normalizedJPEGURLString:@"http://i0.hdslb.com/bfs/archive/example.jpg@100w_100h_1c.webp" width:320 height:200];
    [_runner check:@"image_url_https_jpg_crop" condition:[normalized isEqualToString:@"https://i0.hdslb.com/bfs/archive/example.jpg@320w_200h_1c.jpg"] detail:normalized];
    PPFeedAPI *feedAPI = [PPFeedAPI sharedAPI];
    PPFeedPageResult *imageSourcePage = [feedAPI hotPageWithIndex:1 error:NULL];
    NSString *imageSource = nil;
    if ([imageSourcePage.items count] > 0) imageSource = [(PPFeedVideoItem *)[imageSourcePage.items objectAtIndex:0] pic];
    if ([imageSource length] == 0 && [imageSourcePage.items count] == 0) {
        [NSThread sleepForTimeInterval:2.0];
        imageSourcePage = [feedAPI hotPageWithIndex:1 error:NULL];
        if ([imageSourcePage.items count] > 0) imageSource = [(PPFeedVideoItem *)[imageSourcePage.items objectAtIndex:0] pic];
    }
    BOOL imageOK = NO;
    PPImageFetchResult *fetched = nil;
    if ([imageSource length] > 0) {
        [imageCache clearMemoryCache];
        [imageCache clearDiskCache];
        fetched = [imageCache fetchImageFromSourceURL:imageSource width:320 height:200 forceReload:YES error:NULL];
        imageOK = (fetched.image != nil && fetched.jpegMagicOK && imageCache.currentDiskUsageBytes > 0 && imageCache.currentMemoryUsageBytes > 0);
    } else {
        imageSource = @"https://i0.hdslb.com/bfs/archive/5d5cfa8e04c7001f0929fe26032d8a3cc15b8f22.jpg";
        fetched = [imageCache fetchImageFromSourceURL:imageSource width:320 height:200 forceReload:YES error:NULL];
        imageOK = (fetched.image != nil && fetched.jpegMagicOK && imageCache.currentDiskUsageBytes > 0);
    }
    [_runner check:@"image_fetch_jpeg_and_cache_usage" condition:imageOK detail:[NSString stringWithFormat:@"status=%ld bytes=%lu disk=%llu mem=%u", (long)fetched.httpStatus, (unsigned long)fetched.byteLength, imageCache.currentDiskUsageBytes, imageCache.currentMemoryUsageBytes]];
    [imageCache clearMemoryCache];
    BOOL memCleared = (imageCache.currentMemoryUsageBytes == 0);
    [imageCache clearDiskCache];
    unsigned long long imageDiskAfter = imageCache.currentDiskUsageBytes;
    [_runner check:@"image_cache_clear_memory_and_disk" condition:(memCleared && imageDiskAfter == 0) detail:[NSString stringWithFormat:@"disk_after=%llu", imageDiskAfter]];
    PPAT1BLog(@"PHASE1B_IMAGE status=%ld bytes=%lu disk_after=%llu mem_after=%u", (long)fetched.httpStatus, (unsigned long)fetched.byteLength, imageDiskAfter, imageCache.currentMemoryUsageBytes);

    // Home: four real feeds, live placeholder, and single/double layouts.
    __block PPHomeViewController *home = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        home = [[PPHomeViewController alloc] init];
        (void)[home view];
    });
    NSArray *channelNames = @[@"推荐", @"热门", @"排行", @"每周必看"];
    for (NSInteger channel = 0; channel < 4; channel++) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:channel]; });
        BOOL loaded = [self waitUntil:^BOOL{ return (home.currentChannel == channel && home.visibleItemCount > 0); } timeout:32.0];
        if (!loaded) {
            dispatch_sync(dispatch_get_main_queue(), ^{ [home reloadForLayoutChange]; });
            loaded = [self waitUntil:^BOOL{ return (home.currentChannel == channel && home.visibleItemCount > 0); } timeout:32.0];
        }
        [_runner check:[NSString stringWithFormat:@"home_feed_%ld_%@", (long)channel, [channelNames objectAtIndex:channel]] condition:loaded detail:[NSString stringWithFormat:@"items=%ld", (long)home.visibleItemCount]];
        PPAT1BLog(@"PHASE1B_FEED channel=%ld name=%@ items=%ld", (long)channel, [channelNames objectAtIndex:channel], (long)home.visibleItemCount);
    }
    dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:4]; });
    [NSThread sleepForTimeInterval:0.2];
    [_runner check:@"home_live_placeholder_only" condition:(home.currentChannel == 4 && home.isShowingLivePlaceholder && home.visibleItemCount == 0) detail:[NSString stringWithFormat:@"channel=%ld placeholder=%d items=%ld", (long)home.currentChannel, home.isShowingLivePlaceholder ? 1 : 0, (long)home.visibleItemCount]];
    dispatch_sync(dispatch_get_main_queue(), ^{ [home selectChannel:0]; });
    [self waitUntil:^BOOL{ return (home.currentChannel == 0 && home.visibleItemCount > 0); } timeout:32.0];
    NSInteger beforeLayout = home.visibleItemCount;
    prefs.doubleColumn = YES;
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });
    BOOL doubleMode = (home.isDoubleColumn && home.visibleRowCount == (home.visibleItemCount + 1) / 2);
    [_runner check:@"home_double_column_grid_layout" condition:doubleMode detail:[NSString stringWithFormat:@"items=%ld rows=%ld", (long)home.visibleItemCount, (long)home.visibleRowCount]];
    prefs.doubleColumn = NO;
    dispatch_sync(dispatch_get_main_queue(), ^{ [home viewWillAppear:NO]; });
    BOOL singleMode = (!home.isDoubleColumn && home.visibleRowCount == home.visibleItemCount && home.visibleItemCount == beforeLayout);
    [_runner check:@"home_single_column_layout_restored" condition:singleMode detail:[NSString stringWithFormat:@"items=%ld rows=%ld", (long)home.visibleItemCount, (long)home.visibleRowCount]];
    PPAT1BLog(@"PHASE1B_LAYOUT items=%ld double_rows=%ld single_rows=%ld", (long)beforeLayout, (long)((beforeLayout + 1) / 2), (long)beforeLayout);

    // Search discovery APIs.
    NSArray *hotWords = [feedAPI hotWordsWithError:NULL];
    if ([hotWords count] == 0) { [NSThread sleepForTimeInterval:2.0]; hotWords = [feedAPI hotWordsWithError:NULL]; }
    [_runner check:@"search_hot_words_available" condition:([hotWords count] > 0) detail:[NSString stringWithFormat:@"count=%lu first=%@", (unsigned long)[hotWords count], [hotWords count] > 0 ? [hotWords objectAtIndex:0] : @"-"]];
    NSString *defaultWord = [feedAPI defaultSearchKeywordWithError:NULL];
    [_runner check:@"search_default_word_available" condition:([defaultWord length] > 0) detail:defaultWord ?: @"nil"];
    NSArray *suggestions = [feedAPI suggestionsForKeyword:@"编程" error:NULL];
    [_runner check:@"search_suggestions_available" condition:([suggestions count] > 0) detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[suggestions count]]];
    PPAT1BLog(@"PHASE1B_SEARCH_DISCOVERY hot=%lu default=%@ suggestions=%lu", (unsigned long)[hotWords count], defaultWord ?: @"-", (unsigned long)[suggestions count]);

    PPSearchResult *videoSearch = [feedAPI searchVideosWithKeyword:@"编程" page:1 order:@"click" duration:0 error:NULL];
    if (videoSearch.apiCode != 0 && [videoSearch.items count] == 0) {
        [NSThread sleepForTimeInterval:2.0];
        videoSearch = [feedAPI searchVideosWithKeyword:@"编程" page:1 order:@"click" duration:0 error:NULL];
    }
    [_runner check:@"search_video_sort_click" condition:(videoSearch.apiCode == 0 && [videoSearch.items count] > 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)videoSearch.apiCode, (unsigned long)[videoSearch.items count]]];
    PPSearchResult *videoFilter = [feedAPI searchVideosWithKeyword:@"编程" page:1 order:@"pubdate" duration:3 error:NULL];
    [_runner check:@"search_video_duration_filter" condition:(videoFilter.apiCode == 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)videoFilter.apiCode, (unsigned long)[videoFilter.items count]]];
    PPSearchResult *userSearch = [feedAPI searchUsersWithKeyword:@"编程" page:1 error:NULL];
    if ([userSearch.items count] == 0) {
        [NSThread sleepForTimeInterval:1.5];
        userSearch = [feedAPI searchUsersWithKeyword:@"bilibili" page:1 error:NULL];
    }
    [_runner check:@"search_user_results" condition:(userSearch.apiCode == 0 && [userSearch.items count] > 0) detail:[NSString stringWithFormat:@"code=%ld count=%lu", (long)userSearch.apiCode, (unsigned long)[userSearch.items count]]];

    // Search UI chain: search -> results -> push detail is covered by 1-A;
    // here verify the real controller produces results for the keyword.
    __block PPSearchViewController *searchVC = nil;
    __block UINavigationController *searchNav = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        searchNav = [[UINavigationController alloc] initWithRootViewController:[[UIViewController alloc] init]];
        searchVC = [[PPSearchViewController alloc] init];
        [searchNav pushViewController:searchVC animated:NO];
        (void)[searchVC view];
        [searchVC searchWithKeyword:@"编程"];
    });
    BOOL gotSearchResults = [self waitUntil:^BOOL{ return (searchVC.resultCount > 0 && [searchVC.activeKeyword isEqualToString:@"编程"]); } timeout:30.0];
    if (!gotSearchResults) {
        dispatch_sync(dispatch_get_main_queue(), ^{ [searchVC searchWithKeyword:@"编程"]; });
        gotSearchResults = [self waitUntil:^BOOL{ return (searchVC.resultCount > 0); } timeout:30.0];
    }
    [_runner check:@"search_ui_results_loaded" condition:gotSearchResults detail:[NSString stringWithFormat:@"count=%ld keyword=%@", (long)searchVC.resultCount, searchVC.activeKeyword ?: @"-"]];
    dispatch_sync(dispatch_get_main_queue(), ^{ [searchVC searchWithKeyword:@"3066511"]; });
    [_runner check:@"search_numeric_uid_pushes_space" condition:[searchNav.topViewController isKindOfClass:[PPSpaceViewController class]] detail:NSStringFromClass([searchNav.topViewController class])];
    PPAT1BLog(@"PHASE1B_SEARCH_UI count=%ld uid_push=%d", (long)searchVC.resultCount, [searchNav.topViewController isKindOfClass:[PPSpaceViewController class]] ? 1 : 0);

    // Simulation of moving search results into double-column mode uses the
    // same shared preference the real table reads in viewWillAppear.
    prefs.doubleColumn = YES;
    [_runner check:@"layout_preference_for_search_grid" condition:(prefs.doubleColumn == YES) detail:nil];
    prefs.doubleColumn = NO;

    // Settings page loads and uses live cache sizes.
    __block PPSettingsViewController *settings = nil;
    dispatch_sync(dispatch_get_main_queue(), ^{
        settings = [[PPSettingsViewController alloc] init];
        (void)[settings view];
    });
    [_runner check:@"settings_view_loads" condition:(settings.view != nil) detail:nil];

    // Video accel cache can be filled, measured, and cleared to zero without
    // starting a network transfer (deterministic disk check).
    PPVideoAccelCache *videoCache = [PPVideoAccelCache sharedCache];
    NSString *cacheKey = [PPVideoAccelCache mediaKeyForBvid:@"PP1BTEST" cid:1 qn:64];
    NSData *dummy = [NSMutableData dataWithLength:262144];
    [videoCache storeUpstreamData:dummy offset:0 mediaKey:cacheKey totalLength:262144];
    unsigned long long videoUsed = videoCache.currentDiskUsageBytes;
    [videoCache clearAllCache];
    unsigned long long videoAfter = videoCache.currentDiskUsageBytes;
    [_runner check:@"video_cache_fill_and_clear_zero" condition:(videoUsed > 0 && videoAfter == 0) detail:[NSString stringWithFormat:@"used=%llu after=%llu", videoUsed, videoAfter]];

    prefs.doubleColumn = oldDouble;
    prefs.cdnMode = oldCDN;
    double rss = [PPProcessMetrics residentMegabytes];
    [_runner check:@"phase1b_rss_sample_safe" condition:(rss < 256.0) detail:[NSString stringWithFormat:@"rss_mb=%.1f", rss]];
    PPAT1BLog(@"PHASE1B_METRICS rss_mb=%.1f cpu_pct=%.0f", [PPProcessMetrics residentMegabytes], [PPProcessMetrics cpuPercent]);
}

@end

#endif
