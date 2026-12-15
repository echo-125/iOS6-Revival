#import "AppDelegate.h"

#import "AlarmScheduler.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHAPI.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHStyle.h"
#import "MHToast.h"
#import "MHAutotest.h"
#import "RootViewController.h"

@interface AppDelegate ()
// P3：锁屏后台播报进行中时，前台弹出的接管浮层。
@property (nonatomic, strong) UIView *backgroundAlarmOverlay;
@end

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

- (void)applicationDidReceiveMemoryWarning:(UIApplication *)application
{
	MHLog(@"收到内存警告，清理烘焙图元缓存");
	[MHStyle purgeImageCache];
}

- (void)applicationDidBecomeActive:(UIApplication *)application
{
	// 每次回到前台都重算一次下一次闹钟（跨天/改配置后要滚动）。
	[[AlarmScheduler shared] scheduleNotificationsForConfig:[MHConfig shared].alarmConfig];

	// P3：如果锁屏后台播报正在进行，立刻让用户能一键停掉。
	[self checkBackgroundAlarmPlaying];
}

#pragma mark - P3：前台接管后台播报

// 检测 mh_alarmd 是否正在播（读 alarmd.pid + kill(pid,0)）。
// 在播就弹一个暗黑浮层，提供「停止闹钟」与「停止并看文字版」。
//
// 为什么必须在 applicationDidBecomeActive 里做：
//   用户听到声音点亮屏幕解锁进 App，第一件事就是找「怎么关掉」。
//   如果这一步没有入口，用户只能等它自己播完 2 分钟，体验很差。
- (void)checkBackgroundAlarmPlaying
{
	pid_t pid = [[AlarmScheduler shared] runningAlarmdPid];
	if (pid <= 0) {
		// 没有在播：顺手把可能残留的浮层撤掉。
		[self dismissBackgroundAlarmOverlay];
		return;
	}

	// 已经有浮层就不重复弹。
	if (_backgroundAlarmOverlay != nil)
		return;

	MHLog(@"检测到锁屏后台播报进行中 pid=%d，弹出接管浮层", (int)pid);

	UIWindow *window = self.window;
	if (window == nil)
		return;

	CGRect bounds = window.bounds;
	UIView *overlay = [[UIView alloc] initWithFrame:bounds];
	overlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.88];
	overlay.opaque = NO;
	overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[window addSubview:overlay];
	_backgroundAlarmOverlay = overlay;

	// 标题
	UILabel *title = [[UILabel alloc] initWithFrame:
		CGRectMake(20, bounds.size.height * 0.22, bounds.size.width - 40, 30)];
	title.font = MHFontBold(20.0);
	title.textAlignment = NSTextAlignmentCenter;
	title.textColor = [UIColor whiteColor];
	title.backgroundColor = [UIColor clearColor];
	title.opaque = NO;
	title.text = @"早报闹钟播报中";
	[overlay addSubview:title];

	// 副标
	UILabel *sub = [[UILabel alloc] initWithFrame:
		CGRectMake(20, bounds.size.height * 0.22 + 34, bounds.size.width - 40, 20)];
	sub.font = MHFontRegular(13.5);
	sub.textAlignment = NSTextAlignmentCenter;
	sub.textColor = MHColorHex(0xC7C7CC);
	sub.backgroundColor = [UIColor clearColor];
	sub.opaque = NO;
	sub.text = @"正在锁屏播放今日早报";
	[overlay addSubview:sub];

	// 两个按钮
	CGFloat margin = 24, gap = 12;
	CGFloat bw = bounds.size.width - margin * 2;
	CGFloat bh = 48;
	CGFloat by = bounds.size.height * 0.46;

	UIButton *stopBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	stopBtn.frame = CGRectMake(margin, by, bw, bh);
	[stopBtn setTitle:@"停止闹钟" forState:UIControlStateNormal];
	[stopBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	stopBtn.titleLabel.font = MHFontBold(16.0);
	[stopBtn setBackgroundImage:[MHStyle blueButtonImageWithSize:
		CGSizeMake(bw, bh) radius:10] forState:UIControlStateNormal];
	[stopBtn addTarget:self action:@selector(stopAlarmOnly:)
		forControlEvents:UIControlEventTouchUpInside];
	[overlay addSubview:stopBtn];

	UIButton *stopAndReadBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	stopAndReadBtn.frame = CGRectMake(margin, by + bh + gap, bw, bh);
	[stopAndReadBtn setTitle:@"停止并看文字版" forState:UIControlStateNormal];
	[stopAndReadBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	stopAndReadBtn.titleLabel.font = MHFontRegular(15.0);
	[stopAndReadBtn setBackgroundImage:[MHStyle darkButtonImageWithSize:
		CGSizeMake(bw, bh) radius:10 border:MHColorBorderStrong]
		forState:UIControlStateNormal];
	[stopAndReadBtn addTarget:self action:@selector(stopAndRead:)
		forControlEvents:UIControlEventTouchUpInside];
	[overlay addSubview:stopAndReadBtn];
}

- (void)dismissBackgroundAlarmOverlay
{
	if (_backgroundAlarmOverlay != nil) {
		[_backgroundAlarmOverlay removeFromSuperview];
		_backgroundAlarmOverlay = nil;
	}
}

- (void)stopAlarmOnly:(id)sender
{
	BOOL stopped = [[AlarmScheduler shared] stopBackgroundAlarmd];
	MHLog(@"用户在前台停止后台播报: %d", (int)stopped);
	[self dismissBackgroundAlarmOverlay];
	[MHToast show:stopped ? @"闹钟已停止" : @"闹钟已结束"];
}

- (void)stopAndRead:(id)sender
{
	BOOL stopped = [[AlarmScheduler shared] stopBackgroundAlarmd];
	MHLog(@"用户在前台停止后台播报并跳转文字版: %d", (int)stopped);
	[self dismissBackgroundAlarmOverlay];

	// 切到「资讯」Tab（Tab 2）。
	UIViewController *root = self.window.rootViewController;
	if ([root isKindOfClass:[UITabBarController class]]) {
		UITabBarController *tabs = (UITabBarController *)root;
		if ([tabs.viewControllers count] > 1)
			tabs.selectedIndex = 1;
	}
	[MHToast show:stopped ? @"已停止，正在看文字版" : @"已切到文字版"];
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
