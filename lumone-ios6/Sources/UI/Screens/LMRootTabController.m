#import "LMRootTabController.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMNavController.h"
#import "LMDiscoverVC.h"
#import "LMSearchVC.h"
#import "LMLocalMusicVC.h"
#import "LMMeVC.h"
#import "LMMiniPlayerBar.h"
#import "LMNowPlayingVC.h"
#import "LMPlaybackCoordinator.h"
#import "LMAlarmManager.h"
#import "LMNowPlayingCenter.h"
#import "LMMediaEngine.h"
#import "LMTrack.h"
#import <objc/message.h>

NSString *const kLMRequestSearchNotification = @"LMRequestSearchNotification";

// NSTimer retains its target, and the repeating clock below lives for the whole
// app lifetime. With `target:self` the root tab controller could never be
// deallocated and its -dealloc (notification unregistration) was dead code.
// A proxy holds the controller weakly and forwards only while it is alive.
@interface LMTimerWeakProxy : NSObject
@property (nonatomic, weak) id target;
@end

@implementation LMTimerWeakProxy
- (void)miniTick {
	id target = self.target;
	if (target == nil) return;
	SEL sel = @selector(miniTick);
	if ([target respondsToSelector:sel]) {
		((void (*)(id, SEL))objc_msgSend)(target, sel);
	}
}
@end

@interface LMRootTabController ()
@property (nonatomic, strong) LMMiniPlayerBar *miniBar;
@property (nonatomic, strong) NSTimer *miniTimer;
@property (nonatomic, strong) LMTimerWeakProxy *timerProxy;
@end

@implementation LMRootTabController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	UIViewController *discover = [[LMDiscoverVC alloc] initWithStyle:UITableViewStylePlain];
	UIViewController *search = [[LMSearchVC alloc] initWithStyle:UITableViewStylePlain];
	UIViewController *local = [[LMLocalMusicVC alloc] initWithStyle:UITableViewStylePlain];
	UIViewController *me = [[LMMeVC alloc] initWithStyle:UITableViewStylePlain];
	NSArray *pages = @[discover, search, local, me];
	NSArray *titles = @[@"发现", @"搜索", @"本地", @"我的"];
	NSArray *icons = @[@(LMIconTabDiscover), @(LMIconTabSearch), @(LMIconTabLocal), @(LMIconTabMe)];

	NSMutableArray *navs = [NSMutableArray array];
	for (NSUInteger i = 0; i < [pages count]; i++) {
		UIViewController *page = [pages objectAtIndex:i];
		page.title = [titles objectAtIndex:i];
		LMNavController *nav = [[LMNavController alloc] initWithRootViewController:page];
		[navs addObject:nav];
	}
	self.viewControllers = navs;

	LMApplyFlatTabBar(self.tabBar);
	for (NSUInteger i = 0; i < [self.tabBar.items count]; i++) {
		UITabBarItem *item = [self.tabBar.items objectAtIndex:i];
		LMIcon icon = (LMIcon)[[icons objectAtIndex:i] integerValue];
		UIImage *selected = [LMIconFactory icon:icon color:LMColorAccent() size:25];
		UIImage *normal = [LMIconFactory icon:icon color:LMColorTabIdle() size:25];
		[item setFinishedSelectedImage:selected withFinishedUnselectedImage:normal];
		item.title = [titles objectAtIndex:i];
		LMApplyTabItemTitles(item);
	}

	self.miniBar = [[LMMiniPlayerBar alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, kLMMiniPlayerHeight)];
	self.miniBar.hidden = YES;
	__weak LMRootTabController *weakSelf = self;
	self.miniBar.onOpenPlayer = ^{
		LMRootTabController *self_ = weakSelf;
		[self_ presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
	};
	self.miniBar.onPlayPause = ^{ [[LMPlaybackCoordinator shared] togglePlayPause]; [weakSelf refreshMini]; };
	self.miniBar.onNext = ^{ [[LMPlaybackCoordinator shared] next]; [weakSelf refreshMini]; };
	[self.view addSubview:self.miniBar];
	[self.view bringSubviewToFront:self.miniBar];

	[LMPlaybackCoordinator shared].onStateChange = ^{ [weakSelf refreshMini]; };
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(handleAlarmPlayback:)
		name:kLMAlarmDidStartPlaybackNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(handleSearchRequest:)
		name:kLMRequestSearchNotification object:nil];
	[self refreshMini];

	// Progress hairline updates at 2 Hz, the same rhythm as the player page.
	self.timerProxy = [[LMTimerWeakProxy alloc] init];
	self.timerProxy.target = self;
	self.miniTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self.timerProxy
		selector:@selector(miniTick) userInfo:nil repeats:YES];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self.miniTimer invalidate];
	self.miniTimer = nil;
	self.timerProxy.target = nil;
}

- (void)handleAlarmPlayback:(NSNotification *)note {
	(void)note;
	[self refreshMini];
	if ([UIApplication sharedApplication].applicationState == UIApplicationStateActive &&
		self.presentedViewController == nil) {
		[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
	}
}

- (void)handleSearchRequest:(NSNotification *)note {
	NSDictionary *info = [note userInfo];
	NSString *keyword = [info objectForKey:@"keyword"];
	if (![keyword isKindOfClass:[NSString class]] || [keyword length] == 0) return;
	NSInteger typeIndex = [[info objectForKey:@"typeIndex"] integerValue];
	if (self.presentedViewController != nil) {
		[self dismissViewControllerAnimated:NO completion:nil];
	}
	if ([self.viewControllers count] > 1) {
		self.selectedIndex = 1;
		UIViewController *navObj = [self.viewControllers objectAtIndex:1];
		if ([navObj isKindOfClass:[UINavigationController class]]) {
			UINavigationController *nav = (UINavigationController *)navObj;
			[nav popToRootViewControllerAnimated:NO];
			UIViewController *root = ([nav.viewControllers count] > 0)
				? [nav.viewControllers objectAtIndex:0] : nil;
			if ([root isKindOfClass:[LMSearchVC class]]) {
				[(LMSearchVC *)root searchForKeyword:keyword typeIndex:typeIndex];
			}
		}
	}
}

- (void)viewWillLayoutSubviews {
	[super viewWillLayoutSubviews];
	CGFloat h = self.view.bounds.size.height;
	self.miniBar.frame = CGRectMake(0, h - kLMTabBarHeight - kLMMiniPlayerHeight,
		kLMScreenWidth, kLMMiniPlayerHeight);
	[self.view bringSubviewToFront:self.miniBar];
}

- (void)refreshMini {
	LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
	if (track == nil) {
		self.miniBar.hidden = YES;
	} else {
		self.miniBar.hidden = NO;
		BOOL playing = [[LMPlaybackCoordinator shared] isPlaying];
		[self.miniBar updateWithTrack:track isPlaying:playing];
		if (playing) {
			[self miniTick];
		} else {
			double dur = [[LMMediaEngine shared] duration];
			double cur = [[LMMediaEngine shared] currentTime];
			if (dur <= 0.0 && track.durationMs > 0) dur = track.durationMs / 1000.0;
			[self.miniBar setCurrentTime:cur duration:dur];
		}
	}
}

- (void)miniTick {
	if (self.miniBar.hidden) return;
	// Only poll AVFoundation while audio is actually advancing. Paused strips
	// must not touch AVPlayer/AVPlayerItem every 500ms: those property reads
	// contend with the media engine's player-swap path.
	if (![[LMPlaybackCoordinator shared] isPlaying]) return;
	double dur = [[LMMediaEngine shared] duration];
	double cur = [[LMMediaEngine shared] currentTime];
	if (dur <= 0.0) {
		LMTrack *track = [[LMPlaybackCoordinator shared] currentTrack];
		if (track.durationMs > 0) dur = track.durationMs / 1000.0;
	}
	[self.miniBar setCurrentTime:cur duration:dur];
}

- (BOOL)canBecomeFirstResponder { return YES; }

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self becomeFirstResponder];
	[self refreshMini];
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
	[[LMNowPlayingCenter shared] handleRemoteControlEvent:event];
}

@end