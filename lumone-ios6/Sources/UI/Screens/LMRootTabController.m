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
#import "LMNowPlayingCenter.h"
#import "LMMediaEngine.h"
#import "LMTrack.h"

@interface LMRootTabController ()
@property (nonatomic, strong) LMMiniPlayerBar *miniBar;
@property (nonatomic, strong) NSTimer *miniTimer;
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
		UIImage *normal = [LMIconFactory icon:icon color:LMColorTextSecondary() size:25];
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
	[self refreshMini];

	// Progress hairline updates at 2 Hz, the same rhythm as the player page.
	self.miniTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
		selector:@selector(miniTick) userInfo:nil repeats:YES];
}

- (void)dealloc {
	[self.miniTimer invalidate];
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
		[self.miniBar updateWithTrack:track isPlaying:[[LMPlaybackCoordinator shared] isPlaying]];
		[self miniTick];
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
	[self.miniBar setProgress:(dur > 0.0) ? (CGFloat)(cur / dur) : 0.0];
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