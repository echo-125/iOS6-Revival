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
#import "RRMiniPlayerBar.h"
#import <MediaPlayer/MediaPlayer.h>
#import <QuartzCore/QuartzCore.h>

NSString *const RRAutotestTriggerPath = @"/var/mobile/retroradio_autotest.trigger";

@interface RRAutotestRunner ()
@property (nonatomic, copy) NSString *pendingMode;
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
	self.checks = 0;
	self.failures = 0;
	NSString *mode = self.pendingMode ?: @"smoke";
	[[RRLogger sharedLogger] logFormat:@"=== AUTOTEST START mode=%@ rss=%.2fMB ===", mode, RRMegabytesRSS()];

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
	if (runAll || [mode isEqualToString:@"ui"]) {
		[self runUI];
	}
	if (runAll || [mode isEqualToString:@"soak_switch"]) {
		[self runSoakSwitch];
	}
	if ([mode isEqualToString:@"soak_play"]) {
		[self runSoakPlay10Min];
	}
	if (!runAll && ![mode isEqualToString:@"smoke"] && ![mode isEqualToString:@"audio"] &&
		![mode isEqualToString:@"network"] && ![mode isEqualToString:@"ui"] &&
		![mode isEqualToString:@"soak_switch"] && ![mode isEqualToString:@"soak_play"]) {
		[self check:@"unknown_mode" condition:NO detail:mode];
	}

	[self finish];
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
	BOOL playing = [self waitUntil:15.0 condition:^BOOL{
		return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 2.0);
	}];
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
	BOOL resumed = [self waitUntil:8.0 condition:^BOOL{
		return (engine.state == RRAudioStatePlaying);
	}];
	[self check:@"resume_playing" condition:resumed detail:[NSString stringWithFormat:@"state=%@ time=%.2fs", [engine stateDisplayText], engine.currentTimeSeconds]];

	// 5. Switch to next station (measure main-thread switch time)
	CFAbsoluteTime sw0 = CFAbsoluteTimeGetCurrent();
	[engine playNext];
	double switchMainMs = (CFAbsoluteTimeGetCurrent() - sw0) * 1000.0;
	[self check:@"switch_main_thread_fast" condition:(switchMainMs < 50.0)
		detail:[NSString stringWithFormat:@"%.2fms -> %@", switchMainMs, engine.currentStation.name ?: @"-"]];

	BOOL switchedPlaying = [self waitUntil:15.0 condition:^BOOL{
		return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.0);
	}];
	[self check:@"switch_next_playing" condition:switchedPlaying
		detail:[NSString stringWithFormat:@"station=%@ state=%@ time=%.2fs", engine.currentStation.name ?: @"-", [engine stateDisplayText], engine.currentTimeSeconds]];

	// 6. Test YourClassical (metaint=100 ultra-frequent ICY framing!) if present
	RRStation *yc = nil;
	for (RRStation *s in httpSeeds) {
		if ([s.name rangeOfString:@"Classical"].location != NSNotFound) { yc = s; break; }
	}
	if (yc) {
		[relay resetStats];
		[engine playStation:yc inPlaylist:httpSeeds];
		BOOL ycPlaying = [self waitUntil:15.0 condition:^BOOL{
			return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.5);
		}];
		[self check:@"icy_metaint_100_playing" condition:ycPlaying
			detail:[NSString stringWithFormat:@"metaint=%ld fwd=%lldB metaCount=%ld title=%@",
				(long)relay.lastMetaint, relay.totalBytesForwarded, (long)relay.icyMetaCount, relay.lastStreamTitle ?: @"-"]];
	}

	// 7. Stop & check clean teardown
	[engine stop];
	BOOL zeroConn = [self waitUntil:3.0 condition:^BOOL{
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
		[relay resetStats];
		CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
		[engine playStation:httpsStation inPlaylist:seeds];
		BOOL ok = [self waitUntil:20.0 condition:^BOOL{
			return (engine.state == RRAudioStatePlaying && engine.currentTimeSeconds > 1.5);
		}];
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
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

	// Tab 3: Search
	tab.selectedIndex = 2;
	[self waitForSeconds:0.5];
	BOOL shot3 = [self captureScreenshotNamed:@"retroradio_shot_03_search.png"];
	[self check:@"shot_03_search" condition:shot3 detail:@"retroradio_shot_03_search.png"];

	// Tab 4: Settings
	tab.selectedIndex = 3;
	[self waitForSeconds:0.5];
	BOOL shot4 = [self captureScreenshotNamed:@"retroradio_shot_04_settings.png"];
	[self check:@"shot_04_settings" condition:shot4 detail:@"retroradio_shot_04_settings.png"];

	// Back to Discover, start playback so MiniPlayerBar appears
	tab.selectedIndex = 0;
	if ([seeds count] > 0) {
		[engine playStation:seeds[0] inPlaylist:seeds];
		[self waitUntil:12.0 condition:^BOOL{ return engine.state == RRAudioStatePlaying; }];
	}
	[tab refreshMiniPlayerVisibility];
	[self waitForSeconds:0.6];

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
	[[RRLogger sharedLogger] logLine:@"=== SUMMARY ==="];
	[[RRLogger sharedLogger] logFormat:@"summary: checks=%ld failures=%ld rss=%.2fMB",
		(long)self.checks, (long)self.failures, RRMegabytesRSS()];
	[[RRLogger sharedLogger] logLine:@"autotest: DONE"];
}

@end
