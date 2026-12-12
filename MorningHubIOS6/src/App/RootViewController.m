#import "RootViewController.h"

#import "AlarmViewController.h"
#import "BriefingViewController.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHStyle.h"
#import "MonitorViewController.h"
#import "NewsViewController.h"

typedef NS_ENUM(NSUInteger, MHTabIndex) {
	MHTabIndexBriefing = 0,
	MHTabIndexNews,
	MHTabIndexAlarm,
	MHTabIndexMonitor
};

@interface RootViewController () <UITabBarControllerDelegate>
@property (nonatomic, strong) BriefingViewController *briefingVC;
@property (nonatomic, strong) NewsViewController *newsVC;
@property (nonatomic, strong) AlarmViewController *alarmVC;
@property (nonatomic, strong) MonitorViewController *monitorVC;
@end

@implementation RootViewController

+ (NSUInteger)tabIndexBriefing { return MHTabIndexBriefing; }
+ (NSUInteger)tabIndexNews     { return MHTabIndexNews; }
+ (NSUInteger)tabIndexAlarm    { return MHTabIndexAlarm; }
+ (NSUInteger)tabIndexMonitor  { return MHTabIndexMonitor; }

- (void)viewDidLoad
{
	[super viewDidLoad];

	_briefingVC = [[BriefingViewController alloc] init];
	_newsVC = [[NewsViewController alloc] init];
	_alarmVC = [[AlarmViewController alloc] init];
	_monitorVC = [[MonitorViewController alloc] init];

	NSArray *roots = @[_briefingVC, _newsVC, _alarmVC, _monitorVC];
	NSArray *titles = @[@"播报", @"资讯", @"闹钟", @"监控"];

	NSMutableArray *tabs = [NSMutableArray array];
	for (NSInteger i = 0; i < [roots count]; i++) {
		UIViewController *root = roots[i];
		root.title = titles[i];

		UINavigationController *nav = [[UINavigationController alloc]
			initWithRootViewController:root];
		[self applyDarkNavigationBar:nav.navigationBar];

		[tabs addObject:nav];
	}
	self.viewControllers = tabs;
	self.selectedIndex = MHTabIndexBriefing;
	self.delegate = self;

	[self applyDarkTabBar:self.tabBar];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(showBriefingTab:)
		name:@"MHShowBriefingTab" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(showNewsTab:)
		name:@"MHShowNewsTab" object:nil];

	[self performSelector:@selector(initialLoad) withObject:nil afterDelay:0.2];
}

- (void)selectTab:(NSUInteger)index
{
	if ([self.viewControllers count] == 0)
		return;
	if (index >= [self.viewControllers count])
		index = [self.viewControllers count] - 1;
	self.selectedIndex = index;
}

#pragma mark - 主题

// 深炭金属渐变导航栏。
// 关键改动：tintColor 从刺眼的亮天蓝 #38BDF8 换成深岩灰 #273140。
// iOS 6 的 UIBarButtonItem 完全由 tintColor 上色（画出同色渐变胶囊），
// 之前整个导航栏上两颗亮蓝按钮抢走了所有注意力。
// 具体样式统一走 MHStyle，设置页的模态导航栏也复用同一套，保证零色差。
- (void)applyDarkNavigationBar:(UINavigationBar *)bar
{
	[MHStyle applyDarkStyleToNavigationBar:bar];
}

- (void)applyDarkTabBar:(UITabBar *)tabBar
{
	tabBar.tintColor = MHColorAccent;
	tabBar.selectedImageTintColor = MHColorAccent;

	// iOS 6 的 UITabBar 深浅由 barStyle 决定（没有 backgroundColor 生效路径）
	if ([tabBar respondsToSelector:@selector(setBackgroundImage:)]) {
		[tabBar setBackgroundImage:[MHStyle cardImageWithSize:CGSizeMake(1, 49) radius:0
			topColor:MHColorHex(0x1A1F27) bottomColor:MHColorHex(0x0E1218)
			border:nil borderWidth:0]];
	}

	// 图标用 setFinishedSelectedImage:withFinishedUnselectedImage:（iOS 6 API）
	// 顺序必须与 viewControllers 一致：早报 / 资讯 / 闹钟 / 监控。
	NSArray *items = tabBar.items;
	for (NSInteger i = 0; i < [items count]; i++) {
		UITabBarItem *item = items[i];
		UIImage *sel = nil;
		UIImage *unsel = nil;
		if (i == MHTabIndexBriefing) {
			sel = [MHStyle tabIconBriefingSelected:YES];
			unsel = [MHStyle tabIconBriefingSelected:NO];
		} else if (i == MHTabIndexNews) {
			sel = [MHStyle tabIconNewsSelected:YES];
			unsel = [MHStyle tabIconNewsSelected:NO];
		} else if (i == MHTabIndexAlarm) {
			sel = [MHStyle tabIconAlarmSelected:YES];
			unsel = [MHStyle tabIconAlarmSelected:NO];
		} else {
			sel = [MHStyle tabIconMonitorSelected:YES];
			unsel = [MHStyle tabIconMonitorSelected:NO];
		}

		if ([item respondsToSelector:
			@selector(setFinishedSelectedImage:withFinishedUnselectedImage:)]) {
			[item setFinishedSelectedImage:sel withFinishedUnselectedImage:unsel];
		} else {
			item.image = unsel;
		}
	}
}

#pragma mark - 数据

- (void)initialLoad
{
	// v1.0.1：冷启动分两批，降低同时发起的 TLS 握手数。
	// 第一批（首屏必需）：briefing/latest + feeds(sources+episodes)。
	// 第二批（可稍后）：archive + settings。
	MHDataStore *store = [MHDataStore shared];
	__block NSInteger pending = 2;
	__weak RootViewController *weakSelf = self;
	void (^firstBatchDone)(void) = ^{
		pending -= 1;
		if (pending > 0)
			return;
		RootViewController *ss = weakSelf;
		if (ss == nil)
			return;
		// 短延迟让首屏先出，再补次要数据。
		[ss performSelector:@selector(loadSecondaryData) withObject:nil afterDelay:0.3];
	};

	[store refreshBriefingForce:NO completion:^(MHRefreshOutcome outcome, NSError *error, MHBriefing *b) {
		firstBatchDone();
	}];
	[store refreshFeedsForce:NO completion:^(NSError *error) {
		firstBatchDone();
	}];
}

// 第二批：往期 + 云端设置。由 initialLoad 在首批完成后延迟触发。
- (void)loadSecondaryData
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshArchive];
	[store refreshSettingsWithCompletion:nil];
}

- (void)showBriefingTab:(NSNotification *)note
{
	[self selectTab:MHTabIndexBriefing];
}

- (void)showNewsTab:(NSNotification *)note
{
	[self selectTab:MHTabIndexNews];
}

#pragma mark - 轮询

- (void)tabBarController:(UITabBarController *)tabBarController
	didSelectViewController:(UIViewController *)viewController
{
	// 只有监控页可见时才轮询，切走立刻停。
	if (viewController != self.viewControllers[MHTabIndexMonitor])
		[[MHDataStore shared] stopMonitorPolling];
}

#pragma mark - 转屏（关闭自动横屏：主界面仅竖屏；床头页自行横屏）

- (NSUInteger)supportedInterfaceOrientations
{
	return UIInterfaceOrientationMaskPortrait;
}

- (BOOL)shouldAutorotate
{
	return YES;
}

- (BOOL)shouldAutorotateToInterfaceOrientation:(UIInterfaceOrientation)orientation
{
	return (orientation == UIInterfaceOrientationPortrait);
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
