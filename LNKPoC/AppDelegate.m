#import "AppDelegate.h"
#import "RootViewController.h"
#import "lnk_smoke.h"
#import "lnk_tests.h"

/* The device has no ps and no screencapture, so a log file is the only reliable
 * proof that the app started and what it did. */
static void LNKLog(NSString *fmt, ...)
{
	va_list args;
	va_start(args, fmt);
	NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);

	NSString *full = [NSString stringWithFormat:@"%@ %@\n", [[NSDate date] description], line];
	NSData *data = [full dataUsingEncoding:NSUTF8StringEncoding];
	NSString *path = @"/var/mobile/LNKPoC.log";
	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
	if (fh == nil) {
		[[NSFileManager defaultManager] createFileAtPath:path contents:data attributes:nil];
	} else {
		[fh seekToEndOfFile];
		[fh writeData:data];
		[fh closeFile];
	}
}

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	LNKLog(@"=== LNKPoC start ===");

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.rootViewController = [[RootViewController alloc] init];
	[self.window makeKeyAndVisible];

	// The suite talks to the network, so it runs once the window is up. A
	// trigger file decides whether to run it, which keeps a normal launch
	// instant while the host can still drive a full pass.
	NSString *trigger = [NSString stringWithContentsOfFile:@"/var/mobile/lnkpoc_autotest.trigger"
		encoding:NSUTF8StringEncoding error:NULL];
	NSString *mode = trigger ? [trigger stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]] : nil;

	if ([mode isEqualToString:@"all"]) {
		LNKLog(@"autotest trigger accepted");
		// iOS 6 has no block-based timer API; a delayed selector is the same
		// thing without it.
		[self performSelector:@selector(runSuite) withObject:nil afterDelay:0.3];
	} else if ([mode isEqualToString:@"smoke"] || mode == nil) {
		LNKLog(@"smoke: %s", lnk_smoke_run());
	}

	return YES;
}

- (void)runSuite
{
	lnk_tests_run_all();
}

@end
