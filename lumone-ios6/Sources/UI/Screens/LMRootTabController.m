#import "LMRootTabController.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMDiscoverVC.h"
#import "LMSearchVC.h"
#import "LMLocalMusicVC.h"
#import "LMMeVC.h"
#import "LMMiniPlayerBar.h"
#import "LMNowPlayingVC.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingCenter.h"
#import "LMTrack.h"

@interface LMRootTabController ()
@property (nonatomic, strong) LMMiniPlayerBar *miniBar;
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
		UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
		nav.navigationBar.barStyle = UIBarStyleBlackOpaque;
		nav.navigationBar.tintColor = nil;
		NSDictionary *attrs = @{UITextAttributeTextColor: LMColorTextPrimary(),
			UITextAttributeTextShadowColor: [UIColor clearColor],
			UITextAttributeFont: LMFontSection()};
		[nav.navigationBar setTitleTextAttributes:attrs];
		UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, kLMNavBarHeight - 0.5,
			kLMScreenWidth, 0.5)];
		line.backgroundColor = LMColorLine();
		line.opaque = YES;
		[nav.navigationBar addSubview:line];
		[navs addObject:nav];
	}
	self.viewControllers = navs;

	self.tabBar.opaque = YES;
	self.tabBar.backgroundColor = LMColorRaised();
	self.tabBar.tintColor = nil;
	for (NSUInteger i = 0; i < [self.tabBar.items count]; i++) {
		UITabBarItem *item = [self.tabBar.items objectAtIndex:i];
		LMIcon icon = (LMIcon)[[icons objectAtIndex:i] integerValue];
		UIImage *selected = [LMIconFactory icon:icon color:LMColorAccent() size:24];
		UIImage *normal = [LMIconFactory icon:icon color:LMColorTextSecondary() size:24];
		[item setFinishedSelectedImage:selected withFinishedUnselectedImage:normal];
		item.title = [titles objectAtIndex:i];
	}

	self.miniBar = [[LMMiniPlayerBar alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, kLMMiniPlayerHeight)];
	self.miniBar.hidden = YES;
	__weak LMRootTabController *weakSelf = self;
	self.miniBar.onOpenPlayer = ^{
		[weakSelf presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
	};
	self.miniBar.onPlayPause = ^{ [[LMPlaybackCoordinator shared] togglePlayPause]; [weakSelf refreshMini]; };
	self.miniBar.onNext = ^{ [[LMPlaybackCoordinator shared] next]; [weakSelf refreshMini]; };
	[self.view addSubview:self.miniBar];
	[self.view bringSubviewToFront:self.miniBar];

	[LMPlaybackCoordinator shared].onStateChange = ^{ [weakSelf refreshMini]; };
	[self refreshMini];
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
	}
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
