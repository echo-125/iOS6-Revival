#import "AppDelegate.h"
#import "RRLogger.h"
#import "RRHTTPClient.h"
#import "RRStreamRelay.h"
#import "RRAudioEngine.h"
#import "RRStationStore.h"
#import "RRImageCache.h"
#import "RRMainTabBarController.h"
#import "RRLandscapeRadioViewController.h"

#ifdef ENABLE_AUTOTEST
#import "RRAutotestRunner.h"
#endif

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	(void)launchOptions;
	[application setStatusBarStyle:UIStatusBarStyleBlackOpaque animated:NO];
	[application beginReceivingRemoteControlEvents];

	// Wire isolated media LNK client into loopback relay for HTTPS streams & HLS
	[[RRStreamRelay sharedRelay] configureTLSClient:[[RRHTTPClient sharedClient] mediaLNKClient]];
	[[RRAudioEngine sharedEngine] configureAudioSession];

	// Record played stations into recent history
	[[NSNotificationCenter defaultCenter] addObserverForName:RRAudioEngineStationDidChangeNotification
													  object:nil
													   queue:[NSOperationQueue mainQueue]
												  usingBlock:^(NSNotification *note) {
		(void)note;
		RRStation *st = [RRAudioEngine sharedEngine].currentStation;
		if (st) [[RRStationStore sharedStore] recordRecent:st];
	}];

	[[RRLogger sharedLogger] logLine:[NSString stringWithFormat:@"RetroRadio launched bundle=%@ ver=%@ rss=%.2fMB",
		[[NSBundle mainBundle] bundleIdentifier],
		[[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
		RRMegabytesRSS()]];

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.backgroundColor = [UIColor blackColor];

	RRMainTabBarController *root = [[RRMainTabBarController alloc] init];
	self.window.rootViewController = root;
	[self.window makeKeyAndVisible];

#ifdef ENABLE_AUTOTEST
	// Defer autotest start past launch watchdog window (avoid 8badf00d).
	[[RRAutotestRunner sharedRunner] scheduleFromTriggerIfPresentWithWindow:self.window delay:0.8];
#endif

	return YES;
}


- (NSUInteger)application:(UIApplication *)application supportedInterfaceOrientationsForWindow:(UIWindow *)window {
	(void)application; (void)window;
	// Strict iOS 6 orientation isolation is enforced by each view controller's
	// supportedInterfaceOrientations: root/tab/NowPlaying declare Portrait,
	// RRLandscapeRadioViewController declares Landscape. The application-level
	// mask must include both so that every controller in the presented hierarchy
	// keeps a non-empty intersection with the application mask; returning a
	// Landscape-only mask here while the portrait controllers are still in the
	// hierarchy triggers UIApplicationInvalidInterfaceOrientation on device
	// orientation notifications (~2-6s after entering landscape).
	return UIInterfaceOrientationMaskAllButUpsideDown;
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
	[[RRImageCache sharedCache] clearMemoryCache];
	[[RRLogger sharedLogger] logLine:[NSString stringWithFormat:@"memory warning (cache cleared) rss=%.2fMB", RRMegabytesRSS()]];
}

- (BOOL)canBecomeFirstResponder {
	return YES;
}

@end
