#import "AppDelegate.h"
#import "RRLogger.h"
#import "RRAudioEngine.h"
#import "RRRootViewController.h"

#ifdef ENABLE_AUTOTEST
#import "RRAutotestRunner.h"
#endif

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	(void)launchOptions;
	[application setStatusBarStyle:UIStatusBarStyleBlackOpaque animated:NO];
	[application beginReceivingRemoteControlEvents];

	[[RRAudioEngine sharedEngine] configureAudioSession];

	[[RRLogger sharedLogger] logLine:[NSString stringWithFormat:@"RetroRadio launched bundle=%@ ver=%@ rss=%.2fMB",
		[[NSBundle mainBundle] bundleIdentifier],
		[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
		RRMegabytesRSS()]];

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.backgroundColor = [UIColor blackColor];

	RRRootViewController *root = [[RRRootViewController alloc] init];
	self.window.rootViewController = root;
	[self.window makeKeyAndVisible];

#ifdef ENABLE_AUTOTEST
	// Defer autotest start past launch watchdog window (avoid 8badf00d).
	[[RRAutotestRunner sharedRunner] scheduleFromTriggerIfPresentWithWindow:self.window delay:0.8];
#endif

	return YES;
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
	[[RRAudioEngine sharedEngine] handleRemoteControlEvent:event];
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication annotation:(id)annotation {
	(void)application; (void)sourceApplication; (void)annotation;
	[[RRLogger sharedLogger] logLine:[NSString stringWithFormat:@"openURL: %@", [url absoluteString]]];
	return YES;
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
	(void)application;
	[[RRLogger sharedLogger] logLine:[NSString stringWithFormat:@"memory warning rss=%.2fMB", RRMegabytesRSS()]];
}

- (BOOL)canBecomeFirstResponder {
	return YES;
}

@end
