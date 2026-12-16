#import "PPAppDelegate.h"
#import "PPNetworkClient.h"
#import "PPRootTabBarController.h"

#ifdef ENABLE_AUTOTEST
#import "PPAutotestRunner.h"
#endif

static NSString * const PPAppLogPath = @"/var/mobile/PiliPlusIOS6.log";

static void PPAppendLogLine(NSString *line) {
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

    PPNetworkClient *network = [PPNetworkClient sharedClient];
    [network prepare];
    PPAppendLogLine([network diagnosticSummary]);

    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    PPRootTabBarController *root = [[PPRootTabBarController alloc] init];
    self.window.rootViewController = root;
    [self.window makeKeyAndVisible];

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
        if ([host isEqualToString:@"search"]) root.selectedIndex = 1;
        else if ([host isEqualToString:@"dynamics"]) root.selectedIndex = 2;
        else if ([host isEqualToString:@"me"]) root.selectedIndex = 3;
        else root.selectedIndex = 0;
    }
    PPAppendLogLine([NSString stringWithFormat:@"=== openURL host=%@ ===", host ?: @"-"]);
    return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
    (void)application;
    PPAppendLogLine(@"=== becameActive ===");
}

@end
