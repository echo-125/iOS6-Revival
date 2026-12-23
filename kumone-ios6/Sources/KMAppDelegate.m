#import "KMAppDelegate.h"
#import <malloc/malloc.h>
#import "KMAlarmManager.h"
#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#ifdef KM_ENABLE_AUTOTEST
#import "KMM3Autotest.h"
#endif
#import "KMPlayerManager.h"
#import "KMRootTabController.h"
#import "KMSessionStore.h"

#ifdef KM_ENABLE_AUTOTEST
static NSString *const kKMAutotestTriggerPath = @"/var/mobile/km_autotest.trigger";
#endif

static void KMUncaughtExceptionHandler(NSException *exception) {
	NSArray *stack = [exception callStackSymbols];
	NSMutableString *frames = [NSMutableString string];
	for (NSString *frame in stack) {
		[frames appendFormat:@"    %@\n", frame];
	}
	[[KMDiagnostics shared] log:@"EXCEPTION %@: %@\n%@",
		[exception name], [exception reason], frames];
	[[KMDiagnostics shared] flush];
}

@interface KMAppDelegate ()
@property (nonatomic, strong) KMRootTabController *root;
@end

@implementation KMAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	NSSetUncaughtExceptionHandler(&KMUncaughtExceptionHandler);
	// Disable URLCache (zero audio/image disk caching; avoids duplicate HTTP buffers in RAM).
	[NSURLCache setSharedURLCache:[[NSURLCache alloc] initWithMemoryCapacity:0
																diskCapacity:0
																	diskPath:nil]];
	[[KMDiagnostics shared] resetLog];
	[[KMDiagnostics shared] log:@"app: didFinishLaunching (loggedIn=%d)",
		[[KMSessionStore shared] loggedIn] ? 1 : 0];

	// Restore last paused queue before building the root UI so MiniPlayerBar
	// immediately displays the previous track.
	[[KMPlayerManager shared] restoreLastQueueIfNeeded];
	if ([[KMSessionStore shared] loggedIn]) {
		[[KMAPIClient sharedClient] fetchLikedTrackIDs:nil];
	}

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.opaque = YES;
	self.root = [[KMRootTabController alloc] init];
	self.window.rootViewController = self.root;
	[self.window makeKeyAndVisible];

	[[KMAlarmManager shared] handleLaunchOptions:launchOptions];

#ifdef KM_ENABLE_AUTOTEST
	NSArray *arguments = [[NSProcessInfo processInfo] arguments];
	BOOL requested = [arguments containsObject:@"-kmAutotest"];
	NSString *mode = nil;
	if (!requested) {
		NSString *trigger = [NSString stringWithContentsOfFile:kKMAutotestTriggerPath
													 encoding:NSUTF8StringEncoding
														error:NULL];
		mode = [trigger stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		requested = ([mode length] > 0);
	}
	if (requested) {
		[[KMDiagnostics shared] log:@"app: autotest requested (mode=%@)", mode ?: @"argv"];
		if ([mode isEqualToString:@"scroll"]) {
			[[KMM3Autotest shared] startScrollPassWithRootController:self.root];
		} else if ([mode isEqualToString:@"coldrestore"]) {
			[[KMM3Autotest shared] startColdRestorePassWithRootController:self.root];
		} else if ([mode isEqualToString:@"ui101"]) {
			[[KMM3Autotest shared] startUIPolishPassWithRootController:self.root];
		} else if ([mode isEqualToString:@"v110"]) {
			[[KMM3Autotest shared] startV110PassWithRootController:self.root];
		} else if ([mode isEqualToString:@"v120"]) {
			[[KMM3Autotest shared] startV120PassWithRootController:self.root];
		} else if ([mode isEqualToString:@"v130"]) {
			[[KMM3Autotest shared] startV130PassWithRootController:self.root];
		} else if ([mode isEqualToString:@"v131"]) {
			[[KMM3Autotest shared] startV131PassWithRootController:self.root];
		} else if ([mode isEqualToString:@"unblock"]) {
			[[KMM3Autotest shared] startUnblockPassWithRootController:self.root];
		} else {
			[[KMM3Autotest shared] startWithRootController:self.root];
		}
	}
#endif
	return YES;
}

- (BOOL)application:(UIApplication *)application
			openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
		 annotation:(id)annotation {
	if (![[url scheme] isEqualToString:@"kumone"]) {
		return NO;
	}
	if ([[url host] isEqualToString:@"alarm"]) {
		[[KMDiagnostics shared] log:@"app: alarm triggered via kumone://alarm"];
		[[KMAlarmManager shared] triggerAlarmPlayback];
		return YES;
	}
#ifdef KM_ENABLE_AUTOTEST
	if ([[url host] isEqualToString:@"v110"]) {
		[[KMDiagnostics shared] log:@"app: autotest v110 requested via kumone://v110"];
		[[KMM3Autotest shared] startV110PassWithRootController:self.root];
		return YES;
	}
	if ([[url host] isEqualToString:@"v120"]) {
		[[KMDiagnostics shared] log:@"app: autotest v120 requested via kumone://v120"];
		[[KMM3Autotest shared] startV120PassWithRootController:self.root];
		return YES;
	}
	if ([[url host] isEqualToString:@"v130"]) {
		[[KMDiagnostics shared] log:@"app: autotest v130 requested via kumone://v130"];
		[[KMM3Autotest shared] startV130PassWithRootController:self.root];
		return YES;
	}
	if ([[url host] isEqualToString:@"v131"]) {
		[[KMDiagnostics shared] log:@"app: autotest v131 requested via kumone://v131"];
		[[KMM3Autotest shared] startV131PassWithRootController:self.root];
		return YES;
	}
	if ([[url host] isEqualToString:@"unblock"]) {
		[[KMDiagnostics shared] log:@"app: autotest unblock requested via kumone://unblock"];
		[[KMM3Autotest shared] startUnblockPassWithRootController:self.root];
		return YES;
	}
	if ([[url host] isEqualToString:@"armrtc25"]) {
		[[KMAlarmManager shared] scheduleTestNotificationAfterSeconds:25.0];
		[[KMDiagnostics shared] flush];
		return YES;
	}
	if ([[url host] isEqualToString:@"autotest"]) {
		[[KMDiagnostics shared] log:@"app: autotest requested via kumone://autotest"];
		[[KMM3Autotest shared] startWithRootController:self.root];
		return YES;
	}
#endif
	return NO;
}

- (void)application:(UIApplication *)application didReceiveLocalNotification:(UILocalNotification *)notification {
	[[KMAlarmManager shared] handleLocalNotification:notification];
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
	[[KMPlayerManager shared] handleRemoteControlEvent:event];
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
	[[KMDiagnostics shared] log:@"app: didEnterBackground playing=%d",
		[[KMPlayerManager shared] isPlaying] ? 1 : 0];
}

- (void)applicationWillEnterForeground:(UIApplication *)application {
	[[KMDiagnostics shared] log:@"app: willEnterForeground playing=%d",
		[[KMPlayerManager shared] isPlaying] ? 1 : 0];
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
	[[KMDiagnostics shared] logResidentWithLabel:@"memory-warning"];
	[[KMPlayerManager shared] clearMemoryCaches];
	[[KMImageLoader shared] clearMemoryCache];
	[[KMAPIClient sharedClient] clearAudioURLCache];
	malloc_zone_pressure_relief(NULL, 0);
}

@end
