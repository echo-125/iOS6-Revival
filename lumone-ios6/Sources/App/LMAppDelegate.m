#import "LMAppDelegate.h"
#import "LMRootTabController.h"
#import "LMRouter.h"
#import "LMStoragePaths.h"
#import "LMDiagnostics.h"
#import "LMSessionStore.h"
#import "LMNetworkClient.h"
#import "LMProviderRegistry.h"
#import "LMNetEaseProvider.h"
#import "LMUnblockAggregator.h"
#import "LMSourceBodian.h"
#import "LMSourceMigu.h"
#import "LMSourcePyNcmd.h"
#import "LMSourceKuwo.h"
#import "LMSourceKugou.h"
#import "LMAudioProxy.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingCenter.h"
#import "LMAlarmManager.h"
#import "LMTheme.h"
#import "LMDefines.h"
#ifdef LM_ENABLE_AUTOTEST
#import "LMAutotest.h"
#import "LMTestSuite.h"
#endif

#ifdef LM_ENABLE_AUTOTEST
@interface LMAppDelegate ()
@property (nonatomic, copy) NSString *pendingAutotestMode;
- (void)lm_runPendingAutotest;
@end
#endif

@implementation LMAppDelegate

- (BOOL)application:(UIApplication *)application
		didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	[[LMDiagnostics shared] resetLog];
	LMLog(@"=== launch: %@ %@ on iOS %@ ===", LM_APP_NAME,
		[[UIDevice currentDevice] model], [[UIDevice currentDevice] systemVersion]);

	NSError *dirError = nil;
	BOOL dirsOK = [[LMStoragePaths shared] ensureDirectories:&dirError];
	LMLog(@"storage: dirsOK=%d err=%@", dirsOK, dirError);
	LMLog(@"storage: isolation=%d", [[LMStoragePaths shared] verifyIsolation]);
	LMLog(@"storage: paths\n%@", [[LMStoragePaths shared] isolationReport]);
	LMLog(@"session: loggedIn=%d", [[LMSessionStore shared] loggedIn] ? 1 : 0);

	[[LMProviderRegistry shared] registerProvider:[LMNetEaseProvider shared]];
	// Unlock sources (P5): enabled/priority read from NSUserDefaults.
	[[LMUnblockAggregator shared] registerSource:[[LMSourceBodian alloc] init]];
	[[LMUnblockAggregator shared] registerSource:[[LMSourceMigu alloc] init]];
	[[LMUnblockAggregator shared] registerSource:[[LMSourceKuwo alloc] init]];
	[[LMUnblockAggregator shared] registerSource:[[LMSourceKugou alloc] init]];
	[[LMUnblockAggregator shared] registerSource:[[LMSourcePyNcmd alloc] init]];
	// Two independent network clients (control + media) are started here; their
	// coexistence is the R06 check at runtime and in the self-test.
	[[LMNetworkClient controlClient] start];
	[[LMNetworkClient mediaClient] start];
	LMLog(@"network: control+media clients started");
	if ([[LMSessionStore shared] loggedIn]) {
		[[LMNetEaseProvider shared] refreshLikedTrackIDsIfNeeded];
		[[LMNetEaseProvider shared] fetchAccountWithCompletion:^(NSDictionary *json, NSError *error) {
			(void)json;
			(void)error;
		}];
	}

	// P3: bring up the loopback media proxy and restore the last queue.
	[[LMAudioProxy sharedProxy] ensureRunning];
	[[LMPlaybackCoordinator shared] restoreQueueIfNeeded];
	[[LMNowPlayingCenter shared] startRemoteControl];
	LMNowPlayingCenter *np = [LMNowPlayingCenter shared];
	np.onPlayPause = ^{ [[LMPlaybackCoordinator shared] togglePlayPause]; };
	np.onNext = ^{ [[LMPlaybackCoordinator shared] next]; };
	np.onPrev = ^{ [[LMPlaybackCoordinator shared] previous]; };

	UILocalNotification *launchNote =
		[launchOptions objectForKey:UIApplicationLaunchOptionsLocalNotificationKey];
	if (launchNote != nil) {
		[[LMAlarmManager shared] handleAlarmTrigger];
	}

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.backgroundColor = LMColorBase();
	self.window.opaque = YES;
	self.rootController = [[LMRootTabController alloc] init];
	self.window.rootViewController = self.rootController;
	[self.window makeKeyAndVisible];
	[[UIApplication sharedApplication] setStatusBarStyle:UIStatusBarStyleBlackOpaque];
	LMLog(@"ui: root ready rss=%.1f MB", [[LMDiagnostics shared] residentMegabytes]);

	[self maybeStartAutotestWithOptions:launchOptions];
	return YES;
}

- (void)maybeStartAutotestWithOptions:(NSDictionary *)launchOptions {
#ifdef LM_ENABLE_AUTOTEST
	NSString *mode = nil;
	NSURL *url = [launchOptions objectForKey:UIApplicationLaunchOptionsURLKey];
	if (url != nil && [LMRouter isLumoneURL:url]) {
		NSString *route = [LMRouter routeForURL:url];
		if ([route isEqualToString:@"autotest"]) {
			NSString *suite = nil;
			for (NSString *pair in [[url query] componentsSeparatedByString:@"&"]) {
				if ([pair hasPrefix:@"suite="]) suite = [pair substringFromIndex:6];
			}
			mode = ([suite length] > 0) ? suite : @"all";
		} else if ([route length] > 0) {
			mode = route;
		} else {
			mode = @"all";
		}
	}
	if ([mode length] == 0) {
		NSString *trigger = [NSString stringWithContentsOfFile:LM_TRIGGER_PATH
			encoding:NSUTF8StringEncoding error:NULL];
		trigger = [trigger stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([trigger length] > 0)
			mode = trigger;
	}
	if ([mode length] > 0) {
		LMLog(@"autotest: requested mode=%@", mode);
		self.pendingAutotestMode = mode;
		// Run as a run-loop callback (not a dispatch_async on the main queue):
		// otherwise LNK's main-queue completions cannot be delivered while the
		// suite pumps the run loop, and every network check times out.
		[self performSelector:@selector(lm_runPendingAutotest) withObject:nil afterDelay:0.3];
	}
#else
	(void)launchOptions;
#endif
}

#ifdef LM_ENABLE_AUTOTEST
- (void)lm_runPendingAutotest {
	NSString *mode = self.pendingAutotestMode;
	self.pendingAutotestMode = nil;
	if ([mode length] == 0)
		return;
	[[LMTestSuite shared] runMode:mode root:self.rootController];
}
#endif

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
         annotation:(id)annotation {
	(void)sourceApplication;
	(void)annotation;
	if (![LMRouter isLumoneURL:url])
		return NO;
	NSString *route = [LMRouter routeForURL:url];
	LMLog(@"openURL: route=%@ url=%@", route, url);
#ifdef LM_ENABLE_AUTOTEST
	if ([route isEqualToString:@"autotest"] || [route isEqualToString:@"p1"] ||
	    [route isEqualToString:@"ui"] || [route isEqualToString:@"p2"] ||
	    [route isEqualToString:@"p2tls"] || [route isEqualToString:@"p3"] ||
	    [route isEqualToString:@"p3play"] || [route isEqualToString:@"p3long"] ||
	    [route isEqualToString:@"p4"] || [route isEqualToString:@"p5"] ||
	    [route isEqualToString:@"p5probe"] || [route isEqualToString:@"all"] ||
	    [route isEqualToString:@"p1"] || [route isEqualToString:@"p6"]) {
		self.pendingAutotestMode = ([route isEqualToString:@"autotest"]) ? @"all" : route;
		[self performSelector:@selector(lm_runPendingAutotest) withObject:nil afterDelay:0.3];
		return YES;
	}
#endif
	if ([route isEqualToString:@"alarm"]) {
		LMLog(@"route: alarm -> LMAlarmManager");
		[[LMAlarmManager shared] handleAlarmTrigger];
		return YES;
	}
	if ([route isEqualToString:@"ping"]) {
		LMLog(@"route: ping ok");
		return YES;
	}
	LMLog(@"route: unhandled host=%@", route);
	return YES;
}

- (void)application:(UIApplication *)application
	didReceiveLocalNotification:(UILocalNotification *)notification {
	(void)application;
	id flag = [notification.userInfo objectForKey:@"lumone_alarm"];
	if ([flag respondsToSelector:@selector(boolValue)] && [flag boolValue]) {
		LMLog(@"local notification: lumone_alarm");
		[[LMAlarmManager shared] handleAlarmTrigger];
	}
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
	LMLog(@"=== becameActive ===");
	[[LMAudioProxy sharedProxy] ensureRunning];
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
	(void)application;
	[[LMAudioProxy sharedProxy] ensureRunning];
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
	LMLog(@"memory warning; rss=%.2f MB", [[LMDiagnostics shared] residentMegabytes]);
}

@end
