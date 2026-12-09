#import "AppDelegate.h"
#import "RootViewController.h"

// 日志落盘路径。所有落盘都在 /var/mobile 下（NSHomeDirectory() 对 App 就是它），
// 文件名带 App 前缀，避免和同机其他 App 互踩。
static NSString *const kLogPath = @"/var/mobile/__APPNAME__.log";
static NSString *const kTriggerPath = @"/var/mobile/__APPNAME___autotest.trigger";

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	// ① 先写启动行：这是判断"App 到底有没有跑起来"的唯一可靠信号（设备上没有 ps）。
	[self log:@"=== launch: iOS %@ on %@ ===",
		[[UIDevice currentDevice] systemVersion], [[UIDevice currentDevice] model]];

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.rootViewController = [[RootViewController alloc] init];
	[self.window makeKeyAndVisible];

	// ② 触发器：宿主写文件决定跑哪个自测模式
	NSString *trigger = [NSString stringWithContentsOfFile:kTriggerPath
	                                              encoding:NSUTF8StringEncoding
	                                                 error:NULL];
	NSString *mode = [trigger stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([mode length] > 0) {
		[self runAutotestMode:mode];
	}

	return YES;
}

- (void)applicationDidBecomeActive:(UIApplication *)application {
	// 真机上手点也可以触发：third* 模式用于人工确认交互。
	[self log:@"=== becameActive ==="];
}

#pragma mark - 日志

- (void)log:(NSString *)format, ... {
	va_list args;
	va_start(args, format);
	NSString *line = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);

	NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
	[fmt setDateFormat:@"HH:mm:ss"];
	NSString *stamped = [NSString stringWithFormat:@"[%@] %@\n", [fmt stringFromDate:[NSDate date]], line];

	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:kLogPath];
	if (fh == nil) {
		[stamped writeToFile:kLogPath atomically:NO encoding:NSUTF8StringEncoding error:NULL];
	} else {
		@try {
			[fh seekToEndOfFile];
			[fh writeData:[stamped dataUsingEncoding:NSUTF8StringEncoding]];
			[fh closeFile];
		} @catch (NSException *e) {
			// 写日志失败不应让 App 崩掉。
		}
	}
}

#pragma mark - 断言与汇总

- (void)check:(NSString *)name condition:(BOOL)ok detail:(NSString *)detail {
	self.checks++;
	if (!ok) {
		self.failures++;
	}
	[self log:@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ?: @""];
}

- (void)finish {
	[self log:@"=== SUMMARY === summary: checks=%ld failures=%ld",
		(long)self.checks, (long)self.failures];
	// 宿主脚本靠这一行判断该停了。
	[self log:@"autotest: DONE"];
}

#pragma mark - 自测模式

- (void)runAutotestMode:(NSString *)mode {
	[self log:@"=== autotest mode: %@ ===", mode];

	if ([mode isEqualToString:@"ui"]) {
		// 最基础的一组：验证 App 已启动、窗口与根视图存在、画布尺寸正确。
		[self check:@"window_exists" condition:(self.window != nil) detail:nil];
		[self check:@"rootvc_exists" condition:(self.window.rootViewController != nil) detail:nil];
		[self check:@"view_loaded"
		    condition:(self.window.rootViewController.view != nil) detail:nil];
		[self check:@"canvas_320x480"
		    condition:(CGSizeEqualToSize(self.window.bounds.size, CGSizeMake(320, 480)))
		    detail:NSStringFromCGSize(self.window.bounds.size)];
	} else {
		[self check:@"known_mode" condition:NO detail:mode];
	}

	[self finish];
}

@end
