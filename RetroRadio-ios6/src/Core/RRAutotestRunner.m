#import "RRAutotestRunner.h"
#import "RRLogger.h"
#import "RRStation.h"
#import "RRM3UParser.h"
#import "RRStreamRelay.h"
#import "RRAudioEngine.h"
#import <MediaPlayer/MediaPlayer.h>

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
	if (!runAll && ![mode isEqualToString:@"smoke"] && ![mode isEqualToString:@"audio"]) {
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

- (void)finish {
	[[RRLogger sharedLogger] logLine:@"=== SUMMARY ==="];
	[[RRLogger sharedLogger] logFormat:@"summary: checks=%ld failures=%ld rss=%.2fMB",
		(long)self.checks, (long)self.failures, RRMegabytesRSS()];
	[[RRLogger sharedLogger] logLine:@"autotest: DONE"];
}

@end
