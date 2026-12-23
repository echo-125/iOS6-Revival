#import "RootViewController.h"

#import "AlarmViewController.h"
#import "BriefingViewController.h"
#import "MHAudioPlayer.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHStyle.h"
#import "MonitorViewController.h"
#import "NewsViewController.h"
#import "SettingsViewController.h"

static const CGFloat kGlobalMiniBarHeight = 32.0;
static const CGFloat kTabBarHeight = 49.0;

typedef NS_ENUM(NSUInteger, MHTabIndex) {
	MHTabIndexBriefing = 0,
	MHTabIndexNews,
	MHTabIndexAlarm,
	MHTabIndexMonitor
};

@interface RootViewController () <UITabBarControllerDelegate, UINavigationControllerDelegate>
@property (nonatomic, strong) BriefingViewController *briefingVC;
@property (nonatomic, strong) NewsViewController *newsVC;
@property (nonatomic, strong) AlarmViewController *alarmVC;
@property (nonatomic, strong) MonitorViewController *monitorVC;

// 跨 Tab 轻量迷你播放条（仅非「播报」Tab 根页面且音频活跃时显示）
@property (nonatomic, strong) UIView *miniBar;
@property (nonatomic, strong) UIButton *miniPlayButton;
@property (nonatomic, strong) UIActivityIndicatorView *miniSpinner;
@property (nonatomic, strong) UILabel *miniTitleLabel;
@property (nonatomic, strong) UILabel *miniHintLabel;
@property (nonatomic, strong) NSTimer *miniTimer;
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
		nav.delegate = self;
		[self applyDarkNavigationBar:nav.navigationBar];

		[tabs addObject:nav];
	}
	self.viewControllers = tabs;
	self.selectedIndex = MHTabIndexBriefing;
	self.delegate = self;

	[self applyDarkTabBar:self.tabBar];
	[self setupGlobalMiniBar];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(showBriefingTab:)
		name:@"MHShowBriefingTab" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(showNewsTab:)
		name:@"MHShowNewsTab" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(openSettingsFromNotification:)
		name:@"MHOpenSettings" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(openQRScannerFromNotification:)
		name:@"MHOpenQRScanner" object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(playerStateDidChange:)
		name:MHAudioPlayerStateChangedNotification object:nil];

	[self performSelector:@selector(initialLoad) withObject:nil afterDelay:0.2];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	[self layoutGlobalMiniBar];
}

- (void)selectTab:(NSUInteger)index
{
	if ([self.viewControllers count] == 0)
		return;
	if (index >= [self.viewControllers count])
		index = [self.viewControllers count] - 1;
	self.selectedIndex = index;
	[self updateGlobalMiniBarVisibility];
}

#pragma mark - 跨 Tab 全局迷你播放条

- (void)setupGlobalMiniBar
{
	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	_miniBar = [[UIView alloc] initWithFrame:
		CGRectMake(0, h - kTabBarHeight - kGlobalMiniBarHeight, w, kGlobalMiniBarHeight)];
	_miniBar.backgroundColor = MHColorMiniBar;
	_miniBar.opaque = YES;
	_miniBar.hidden = YES;

	UIView *topRule = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 1.0)];
	topRule.backgroundColor = MHColorMiniBarRule;
	topRule.opaque = YES;
	topRule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_miniBar addSubview:topRule];

	_miniPlayButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_miniPlayButton.frame = CGRectMake(10, 4, 24, 24);
	[_miniPlayButton setBackgroundImage:[MHStyle circleButtonImageWithSize:24
		topColor:MHColorBlueLight bottomColor:MHColorBlueDark] forState:UIControlStateNormal];
	[_miniPlayButton setImage:[MHStyle playIconWithSize:CGSizeMake(10, 10)
		color:[UIColor whiteColor]] forState:UIControlStateNormal];
	[_miniPlayButton addTarget:self action:@selector(miniBarTogglePlay:)
		forControlEvents:UIControlEventTouchUpInside];
	[_miniBar addSubview:_miniPlayButton];

	_miniSpinner = [[UIActivityIndicatorView alloc]
		initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
	_miniSpinner.frame = CGRectMake(2, 2, 20, 20);
	_miniSpinner.hidesWhenStopped = YES;
	_miniSpinner.userInteractionEnabled = NO;
	[_miniPlayButton addSubview:_miniSpinner];

	_miniTitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(42, 0, w - 42 - 68, kGlobalMiniBarHeight)];
	_miniTitleLabel.font = MHFontBold(12.5);
	_miniTitleLabel.textColor = MHColorTextTitle;
	_miniTitleLabel.backgroundColor = MHColorMiniBar;
	_miniTitleLabel.opaque = YES;
	_miniTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	_miniTitleLabel.userInteractionEnabled = YES;
	[_miniBar addSubview:_miniTitleLabel];

	_miniHintLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 64, 0, 54, kGlobalMiniBarHeight)];
	_miniHintLabel.font = MHFontRegular(11.0);
	_miniHintLabel.textColor = MHColorAccent;
	_miniHintLabel.textAlignment = NSTextAlignmentRight;
	_miniHintLabel.backgroundColor = MHColorMiniBar;
	_miniHintLabel.opaque = YES;
	_miniHintLabel.text = @"播报 ›";
	_miniHintLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_miniBar addSubview:_miniHintLabel];

	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
		initWithTarget:self action:@selector(miniBarJumpToBriefing:)];
	[_miniTitleLabel addGestureRecognizer:tap];

	[self.view addSubview:_miniBar];
}

- (void)layoutGlobalMiniBar
{
	if (_miniBar == nil)
		return;
	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	_miniBar.frame = CGRectMake(0, h - kTabBarHeight - kGlobalMiniBarHeight, w, kGlobalMiniBarHeight);
	_miniTitleLabel.frame = CGRectMake(42, 1, MAX(80, w - 42 - 80), kGlobalMiniBarHeight - 1);
	_miniHintLabel.frame = CGRectMake(w - 76, 1, 66, kGlobalMiniBarHeight - 1);
}

- (UITableView *)findRootTableViewInController:(UIViewController *)vc
{
	if (![vc isViewLoaded])
		return nil;
	for (UIView *sub in vc.view.subviews) {
		if ([sub isKindOfClass:[UITableView class]])
			return (UITableView *)sub;
	}
	return nil;
}

- (void)applyMiniBarInsetToRootVC:(UIViewController *)vc active:(BOOL)active
{
	UITableView *tv = [self findRootTableViewInController:vc];
	if (tv == nil)
		return;
	CGFloat baseBottom = (vc == _monitorVC) ? 6.0 : 0.0;
	CGFloat targetBottom = active ? (baseBottom + kGlobalMiniBarHeight) : baseBottom;
	UIEdgeInsets inset = tv.contentInset;
	if (fabsf(inset.bottom - targetBottom) > 0.5) {
		inset.bottom = targetBottom;
		tv.contentInset = inset;
		UIEdgeInsets si = tv.scrollIndicatorInsets;
		si.bottom = targetBottom;
		tv.scrollIndicatorInsets = si;
	}
}

- (void)updateGlobalMiniBarVisibility
{
	if (_miniBar == nil)
		return;
	MHAudioPlayer *p = [MHAudioPlayer shared];
	BOOL audioActive = (p.preparing || p.state == MHAudioPlayerStatePlaying ||
		p.state == MHAudioPlayerStatePaused);
	UINavigationController *nav = [self.selectedViewController isKindOfClass:[UINavigationController class]]
		? (UINavigationController *)self.selectedViewController : nil;
	BOOL atRoot = (nav == nil || [nav.viewControllers count] <= 1);
	BOOL show = (audioActive && self.selectedIndex != MHTabIndexBriefing && atRoot);

	_miniBar.hidden = !show;
	if (show) {
		[self layoutGlobalMiniBar];
		[self.view bringSubviewToFront:_miniBar];
		NSString *title = [p currentTrack].title;
		if ([title length] == 0)
			title = p.nowPlayingTitle;
		_miniTitleLabel.text = [title length] > 0 ? title : @"正在播放早报";
		if (p.preparing) {
			[_miniPlayButton setImage:nil forState:UIControlStateNormal];
			[_miniSpinner startAnimating];
		} else {
			[_miniSpinner stopAnimating];
			BOOL playing = (p.state == MHAudioPlayerStatePlaying);
			[_miniPlayButton setImage:(playing
				? [MHStyle pauseIconWithSize:CGSizeMake(10, 10) color:[UIColor whiteColor]]
				: [MHStyle playIconWithSize:CGSizeMake(10, 10) color:[UIColor whiteColor]])
				forState:UIControlStateNormal];
		}
		if (_miniTimer == nil) {
			_miniTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
				selector:@selector(miniTimerTick) userInfo:nil repeats:YES];
		}
	} else if (_miniTimer != nil && !audioActive) {
		[_miniTimer invalidate];
		_miniTimer = nil;
	}

	[self applyMiniBarInsetToRootVC:_newsVC active:(show && self.selectedIndex == MHTabIndexNews)];
	[self applyMiniBarInsetToRootVC:_alarmVC active:(show && self.selectedIndex == MHTabIndexAlarm)];
	[self applyMiniBarInsetToRootVC:_monitorVC active:(show && self.selectedIndex == MHTabIndexMonitor)];
}

- (void)miniTimerTick
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.duration > 0 && !_miniBar.hidden) {
		NSInteger cur = (NSInteger)p.currentTime;
		NSInteger dur = (NSInteger)p.duration;
		_miniHintLabel.text = [NSString stringWithFormat:@"%ld:%02ld/%ld:%02ld",
			(long)(cur / 60), (long)(cur % 60), (long)(dur / 60), (long)(dur % 60)];
	} else {
		_miniHintLabel.text = @"播报 ›";
	}
}

- (void)miniBarTogglePlay:(id)sender
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.state == MHAudioPlayerStatePlaying)
		[p pause];
	else if ([p isLoaded])
		[p play];
	[self updateGlobalMiniBarVisibility];
}

- (void)miniBarJumpToBriefing:(id)sender
{
	[self selectTab:MHTabIndexBriefing];
}

- (void)playerStateDidChange:(NSNotification *)note
{
	[self updateGlobalMiniBarVisibility];
}

- (void)navigationController:(UINavigationController *)navigationController
	willShowViewController:(UIViewController *)viewController
	animated:(BOOL)animated
{
	[self updateGlobalMiniBarVisibility];
}

- (void)navigationController:(UINavigationController *)navigationController
	didShowViewController:(UIViewController *)viewController
	animated:(BOOL)animated
{
	[self updateGlobalMiniBarVisibility];
}

- (void)presentSettingsModalAutoScan:(BOOL)autoScan
{
	UIViewController *presenter = self;
	while (presenter.presentedViewController != nil)
		presenter = presenter.presentedViewController;
	if ([presenter isKindOfClass:[UINavigationController class]] &&
		[((UINavigationController *)presenter).topViewController isKindOfClass:[SettingsViewController class]]) {
		if (autoScan)
			[(SettingsViewController *)((UINavigationController *)presenter).topViewController openQRScanner];
		return;
	}
	SettingsViewController *settings = [[SettingsViewController alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:settings];
	[MHStyle applyDarkStyleToNavigationBar:nav.navigationBar];
	[presenter presentViewController:nav animated:YES completion:^{
		if (autoScan)
			[settings openQRScanner];
	}];
}

- (void)openSettingsFromNotification:(NSNotification *)note
{
	[self presentSettingsModalAutoScan:NO];
}

- (void)openQRScannerFromNotification:(NSNotification *)note
{
	[self presentSettingsModalAutoScan:YES];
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
	// iOS 6 原生 TabBar（v1.2 修复）：**绝不能设 tabBar.tintColor** ——
	// iOS 6 下 tintColor 会把整条底栏连同未选中项一起染成亮蓝，四个 Tab 糊成一片。
	// 保持 nil = 系统默认深炭黑高光渐变底栏，只把选中态图标/文字染成系统蓝 #2890FF。
	tabBar.tintColor = nil;
	tabBar.selectedImageTintColor = MHColorTabSelected;
	tabBar.backgroundImage = nil;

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
	[self updateGlobalMiniBarVisibility];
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
	if (_miniTimer != nil) {
		[_miniTimer invalidate];
		_miniTimer = nil;
	}
}

@end
