#import "AppDelegate.h"

#import "AlarmScheduler.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHAPI.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHAutotest.h"
#import "RootViewController.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application
didFinishLaunchingWithOptions:(NSDictionary *)launchOptions
{
	MHLog(@"=== MorningHubIOS6 start (iOS %@) ===", [[UIDevice currentDevice] systemVersion]);
	MHLog(@"executable: %@", [[NSBundle mainBundle] executablePath]);

	// 配置在这里统一做一次创建/校正：设备上 /var/mobile/Library/Application Support
	// 需要存在，缺少时 App 会静默走默认值，看起来像「设置没生效」。
	MHConfig *cfg = [MHConfig reload];
	if (![[NSFileManager defaultManager] fileExistsAtPath:MHConfigPath]) {
		MHLog(@"config.plist 不存在，写入默认（apiKey 为空）");
		[cfg save];
	}
	MHLog(@"baseURL=%@ apiKey=%@ monitorInterval=%lds",
		cfg.baseURL, [cfg maskedAPIKey], (long)cfg.monitorIntervalSec);

	// LegacyNetworkKit 的事件循环：一次 start，全部请求复用。
	[[LNKClient sharedClient] start];
	NSString *caPath = [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
	[LNKClient sharedClient].caBundlePath = caPath;
	MHLog(@"ca-bundle: %@", caPath ?: @"缺失（HTTPS 会全部失败）");

	// 本地缓存瘦身：只保留最近 2 份日期的音频与早报 JSON。
	// 每次启动清一次，新音频下载完成后 MHAudioCache 会再清一次。
	NSInteger prunedAudio = [[MHAudioCache shared]
		pruneKeepingLatestCount:MHLocalCacheRetentionCount];
	NSInteger prunedJSON = [[MHDataStore shared] pruneBriefingCache];
	if (prunedAudio > 0 || prunedJSON > 0)
		MHLog(@"启动清理过期缓存: audio=%ld json=%ld（策略：仅保留最近 %d 天）",
			(long)prunedAudio, (long)prunedJSON, MHLocalCacheRetentionDays);

	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];

	// 自测模式：先把空窗口挂上并立即返回，让 didFinishLaunching 干净收尾。
	// 绝不能在 didFinishLaunching 里同步跑自测——长时间占住主线程会被看门狗
	// 以 8badf00d（failed to launch in time）直接杀掉，P0 时只跑 4 秒所以没暴露。
	if (MHAutotestRequested()) {
		UIViewController *blank = [[UIViewController alloc] init];
		blank.view.backgroundColor = [UIColor blackColor];
		self.window.rootViewController = blank;
		[self.window makeKeyAndVisible];
		[self performSelector:@selector(runAutotestNow) withObject:nil afterDelay:0.5];
		return YES;
	}

	self.window.rootViewController = [[RootViewController alloc] init];
	[self.window makeKeyAndVisible];

	// 闹钟：注册本地通知（层 3）+ 前台监视器（层 1）+ 预拉取。
	[[AlarmScheduler shared] scheduleNotificationsForConfig:cfg.alarmConfig];
	[[AlarmScheduler shared] startForegroundWatcher];
	[[AlarmScheduler shared] startPreloadWatcher];

	return YES;
}

- (void)runAutotestNow
{
	MHAutotestRun();
}

#pragma mark - 锁屏线控

- (void)applicationDidEnterBackground:(UIApplication *)application
{
	MHLog(@"applicationDidEnterBackground");
	// 退后台停轮询省电；音频播放靠 UIBackgroundModes=audio 继续。
	[[MHDataStore shared] stopMonitorPolling];
}

- (void)applicationWillEnterForeground:(UIApplication *)application
{
	MHLog(@"applicationWillEnterForeground");
}

- (void)applicationDidBecomeActive:(UIApplication *)application
{
	// 每次回到前台都重算一次下一次闹钟（跨天/改配置后要滚动）。
	[[AlarmScheduler shared] scheduleNotificationsForConfig:[MHConfig shared].alarmConfig];
}

#pragma mark - 远程控制

- (void)application:(UIApplication *)application
	handleEventsForBackgroundURLSession:(NSString *)identifier
	completionHandler:(void (^)(void))completionHandler
{
	completionHandler();
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event
{
	// 线控（耳机中键）暂停/播放：iOS 6 只有这条路，不能用 MPRemoteCommandCenter。
	[[MHAudioPlayer shared] handleRemoteControlEvent:event];
}

- (BOOL)application:(UIApplication *)application
	shouldRestoreApplicationState:(NSCoder *)coder
{
	return NO;
}

- (BOOL)application:(UIApplication *)application
	shouldSaveApplicationState:(NSCoder *)coder
{
	return NO;
}

#pragma mark - URL scheme

- (BOOL)application:(UIApplication *)application
	openURL:(NSURL *)url
	sourceApplication:(NSString *)sourceApplication
	annotation:(id)annotation
{
	MHLog(@"openURL: %@", url);

	// 自测模式下 rootViewController 是占位控制器而不是 TabBar，
	// 直接 setSelectedIndex: 会 unrecognized selector → SIGABRT（实测过）。
	UIViewController *root = self.window.rootViewController;
	UITabBarController *tabs = [root isKindOfClass:[UITabBarController class]] ?
		(UITabBarController *)root : nil;

	NSString *host = [url host];
	// morninghub://briefing / news / alarm / monitor / bedside
	// 4-Tab 顺序：0=早报 1=资讯 2=闹钟 3=监控
	if ([host isEqualToString:@"bedside"]) {
		[tabs setSelectedIndex:2];
		[[NSNotificationCenter defaultCenter] postNotificationName:@"MHEnterBedside"
			object:nil];
		return YES;
	}
	if ([host isEqualToString:@"news"]) {
		[tabs setSelectedIndex:1];
		return YES;
	}
	if ([host isEqualToString:@"alarm"]) {
		[tabs setSelectedIndex:2];
		return YES;
	}
	if ([host isEqualToString:@"monitor"]) {
		[tabs setSelectedIndex:3];
		return YES;
	}

	[tabs setSelectedIndex:0];
	[[MHDataStore shared] refreshBriefingForce:YES];
	return YES;
}

@end
