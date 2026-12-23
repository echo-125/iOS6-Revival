#import "PPAppDelegate.h"
#import "PPNetworkClient.h"
#import "PPRootTabBarController.h"
#import "PPImageCache.h"
#import "PPPreferences.h"
#import "PPVideoAccelCache.h"
#import "PPPlayerController.h"
#include <malloc/malloc.h>

#ifdef ENABLE_AUTOTEST
#import "PPAutotestRunner.h"
#endif

static NSString * const PPAppLogPath = @"/var/mobile/PiliPlusIOS6.log";

static const unsigned long long PPAppLogMaxBytes = 1024ULL * 1024ULL;

static void PPAppendLogLine(NSString *line) {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:PPAppLogPath error:NULL];
    if (attributes != nil && [attributes fileSize] > PPAppLogMaxBytes) {
        [[NSFileManager defaultManager] removeItemAtPath:PPAppLogPath error:NULL];
    }
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"HH:mm:ss"];
    NSString *stamped = [NSString stringWithFormat:@"[%@] %@\n", [formatter stringFromDate:[NSDate date]], line];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:PPAppLogPath];
    if (handle == nil) {
        [stamped writeToFile:PPAppLogPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
        return;
    }
    @try {
        [handle seekToEndOfFile];
        [handle writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
        [handle closeFile];
    } @catch (NSException *exception) {
        (void)exception;
    }
}

@implementation PPAppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    (void)application;
    (void)launchOptions;

    PPAppendLogLine([NSString stringWithFormat:@"=== launch: iOS %@ on %@ ===",
        [[UIDevice currentDevice] systemVersion], [[UIDevice currentDevice] model]]);

    PPPreferences *prefs = [PPPreferences sharedPreferences];
    [[PPImageCache sharedCache] setMaxDiskBytes:(unsigned long long)prefs.imageCacheLimitMB * 1024ULL * 1024ULL];
    [[PPVideoAccelCache sharedCache] setMaxDiskBytes:(unsigned long long)prefs.videoCacheLimitMB * 1024ULL * 1024ULL];

    PPNetworkClient *network = [PPNetworkClient sharedClient];
    [network prepare];
    PPAppendLogLine([network diagnosticSummary]);

    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    PPRootTabBarController *root = [[PPRootTabBarController alloc] init];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];
    [[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
    NSURL *launchURL = [launchOptions isKindOfClass:[NSDictionary class]] ? [launchOptions objectForKey:UIApplicationLaunchOptionsURLKey] : nil;
    if ([launchURL isKindOfClass:[NSURL class]]) {
        (void)[root handleDeepLinkURL:launchURL];
    }

#ifdef ENABLE_AUTOTEST
    [[PPAutotestRunner sharedRunner] runIfTriggeredWithWindow:self.window rootViewController:root];
#endif

    return YES;
}

- (BOOL)application:(UIApplication *)application openURL:(NSURL *)url sourceApplication:(NSString *)sourceApplication annotation:(id)annotation {
    (void)application;
    (void)sourceApplication;
    (void)annotation;
    NSString *host = [[url host] lowercaseString];
    PPRootTabBarController *root = (PPRootTabBarController *)self.window.rootViewController;
    if ([root isKindOfClass:[PPRootTabBarController class]]) {
        (void)[root handleDeepLinkURL:url];
    }
    PPAppendLogLine([NSString stringWithFormat:@"=== openURL host=%@ ===", host ?: @"-"]);
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    PPAppendLogLine(@"=== becameActive ===");
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
    [[PPPlayerController sharedController] handleRemoteControlEvent:event];
}

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application {
    (void)application;
    [[PPImageCache sharedCache] clearMemoryCache];
    [[PPVideoAccelCache sharedCache] clearRAMCache];
    [[PPVideoAccelCache sharedCache] cancelPrefetches];
    malloc_zone_pressure_relief(malloc_default_zone(), 0);
}

@end
