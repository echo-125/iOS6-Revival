#import "RRMainTabBarController.h"
#import "RRTheme.h"
#import "RRMiniPlayerBar.h"
#import "RRAudioEngine.h"
#import "RRDiscoverViewController.h"
#import "RRFavoritesViewController.h"
#import "RRSearchViewController.h"
#import "RRSettingsViewController.h"
#import "RRNowPlayingViewController.h"

@interface RRMainTabBarController () {
	RRDiscoverViewController *_discoverVC;
	RRFavoritesViewController *_favoritesVC;
	RRSearchViewController *_searchVC;
	RRSettingsViewController *_settingsVC;
	RRMiniPlayerBar *_miniPlayerBar;
	BOOL _miniVisible;
}
@end

@implementation RRMainTabBarController

- (NSUInteger)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (RRMiniPlayerBar *)miniPlayerBar { return _miniPlayerBar; }
- (BOOL)isMiniPlayerVisible { return _miniVisible; }

- (instancetype)init {
	self = [super init];
	if (self) {
		_discoverVC = [[RRDiscoverViewController alloc] init];
		_favoritesVC = [[RRFavoritesViewController alloc] init];
		_searchVC = [[RRSearchViewController alloc] init];
		_settingsVC = [[RRSettingsViewController alloc] init];

		UINavigationController *n0 = [[UINavigationController alloc] initWithRootViewController:_discoverVC];
		UINavigationController *n1 = [[UINavigationController alloc] initWithRootViewController:_favoritesVC];
		UINavigationController *n2 = [[UINavigationController alloc] initWithRootViewController:_searchVC];
		UINavigationController *n3 = [[UINavigationController alloc] initWithRootViewController:_settingsVC];
		self.viewControllers = @[n0, n1, n2, n3];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tabBar.backgroundImage = [RRTheme tabBarBackgroundImage];
	self.tabBar.selectedImageTintColor = [UIColor colorWithRed:0.38 green:0.74 blue:1.0 alpha:1.0];

	_miniPlayerBar = [[RRMiniPlayerBar alloc] initWithFrame:CGRectMake(0, self.view.bounds.size.height - 49.0 - 46.0, 320.0, 46.0)];
	_miniPlayerBar.hidden = YES;
	__weak RRMainTabBarController *weakSelf = self;
	_miniPlayerBar.onTapBar = ^{
		[weakSelf presentNowPlayingAnimated:YES];
	};
	[self.view addSubview:_miniPlayerBar];

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(refreshMiniPlayerVisibility) name:RRAudioEngineStateDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshMiniPlayerVisibility) name:RRAudioEngineMetadataDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(refreshMiniPlayerVisibility) name:RRAudioEngineStationDidChangeNotification object:nil];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGRect tbFrame = self.tabBar.frame;
	_miniPlayerBar.frame = CGRectMake(0, tbFrame.origin.y - 46.0, tbFrame.size.width, 46.0);
	[self.view bringSubviewToFront:_miniPlayerBar];
}

- (void)refreshMiniPlayerVisibility {
	RRAudioEngine *e = [RRAudioEngine sharedEngine];
	BOOL shouldShow = (e.currentStation != nil);
	_miniVisible = shouldShow;
	_miniPlayerBar.hidden = !shouldShow;
	if (shouldShow) {
		[_miniPlayerBar refreshFromEngine];
		[self.view bringSubviewToFront:_miniPlayerBar];
	}
	CGFloat inset = shouldShow ? 46.0 : 0.0;
	[_discoverVC setMiniPlayerInset:inset];
	[_favoritesVC setMiniPlayerInset:inset];
	[_searchVC setMiniPlayerInset:inset];
	[_settingsVC setMiniPlayerInset:inset];
}

- (void)presentNowPlayingAnimated:(BOOL)animated {
	if (self.presentedViewController) return;
	RRNowPlayingViewController *np = [[RRNowPlayingViewController alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:np];
	[self presentViewController:nav animated:animated completion:nil];
}

@end
