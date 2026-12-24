#import "RRAutotestRunner.h"
#import "RRLogger.h"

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
	if (!raw) {
		return;
	}
	NSString *mode = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([mode length] == 0) {
		return;
	}
	[[NSFileManager defaultManager] removeItemAtPath:RRAutotestTriggerPath error:NULL];
	self.pendingMode = mode;
	[[RRLogger sharedLogger] logFormat:@"autotest trigger accepted: %@", mode];
	[self performSelector:@selector(runPendingMode) withObject:nil afterDelay:delay];
}

- (void)check:(NSString *)name condition:(BOOL)cond detail:(NSString *)detail {
	self.checks += 1;
	if (!cond) {
		self.failures += 1;
	}
	[[RRLogger sharedLogger] logFormat:@"%@ %@ %@", cond ? @"PASS" : @"FAIL", name, detail ?: @""];
}

- (void)runPendingMode {
	self.checks = 0;
	self.failures = 0;
	NSString *mode = self.pendingMode ?: @"smoke";
	[[RRLogger sharedLogger] logFormat:@"=== AUTOTEST START mode=%@ rss=%.2fMB ===", mode, RRMegabytesRSS()];

	if ([mode isEqualToString:@"smoke"] || [mode isEqualToString:@"all"] || [mode isEqualToString:@"suite=all"]) {
		[self runSmoke];
	} else {
		[self check:@"unknown_mode" condition:NO detail:mode];
	}

	[self finish];
}

- (void)runSmoke {
	NSString *bid = [[NSBundle mainBundle] bundleIdentifier];
	[self check:@"bundle_id" condition:[bid isEqualToString:@"com.example.retroradio"] detail:bid];

	NSString *execPath = [[[NSBundle mainBundle] executablePath] stringByResolvingSymlinksInPath];
	BOOL inLegacy = [execPath hasPrefix:@"/var/mobile/LegacyApps/RetroRadio.app/"];
	[self check:@"install_layout" condition:inLegacy detail:execPath];

	CGRect bounds = [[UIScreen mainScreen] bounds];
	BOOL okSize = (fabs(bounds.size.width - 320.0) < 0.5 && fabs(bounds.size.height - 480.0) < 0.5);
	[self check:@"screen_320x480" condition:okSize detail:NSStringFromCGRect(bounds)];

	double rss = RRMegabytesRSS();
	[self check:@"initial_rss_under_55mb" condition:(rss > 1.0 && rss < 55.0) detail:[NSString stringWithFormat:@"%.2fMB", rss]];

	BOOL bgAudio = NO;
	NSArray *modes = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"UIBackgroundModes"];
	if ([modes isKindOfClass:[NSArray class]]) {
		bgAudio = [modes containsObject:@"audio"];
	}
	[self check:@"bg_mode_audio" condition:bgAudio detail:[modes description] ?: @"nil"];
}

- (void)finish {
	[[RRLogger sharedLogger] logLine:@"=== SUMMARY ==="];
	[[RRLogger sharedLogger] logFormat:@"summary: checks=%ld failures=%ld rss=%.2fMB",
		(long)self.checks, (long)self.failures, RRMegabytesRSS()];
	[[RRLogger sharedLogger] logLine:@"autotest: DONE"];
}

@end
