#import "RRMainTabBarController.h"
#import "RRTheme.h"
#import "RRMiniPlayerBar.h"
#import "RRAudioEngine.h"
#import "RRWaveMapViewController.h"
#import "RRCassetteBlindBoxViewController.h"
#import "RRFavoritesViewController.h"
#import "RRSearchViewController.h"
#import "RRNowPlayingViewController.h"

@interface RRMainTabBarController () <UINavigationControllerDelegate, UITabBarControllerDelegate> {
	RRWaveMapViewController *_mapVC;
	RRCassetteBlindBoxViewController *_blindBoxVC;
	RRFavoritesViewController *_favoritesVC;
	RRSearchViewController *_searchVC;
	RRMiniPlayerBar *_miniPlayerBar;
	BOOL _miniVisible;
	BOOL _miniDockedToBottom;
}
@end

@implementation RRMainTabBarController

- (NSUInteger)supportedInterfaceOrientations { return UIInterfaceOrientationMaskPortrait; }

- (RRMiniPlayerBar *)miniPlayerBar { return _miniPlayerBar; }
- (BOOL)isMiniPlayerVisible { return _miniVisible; }
- (BOOL)isMiniDockedToBottom { return _miniDockedToBottom; }
- (RRWaveMapViewController *)mapVC { return _mapVC; }
- (RRCassetteBlindBoxViewController *)blindBoxVC { return _blindBoxVC; }

- (instancetype)init {
	self = [super init];
	if (self) {
		_mapVC = [[RRWaveMapViewController alloc] init];
		_blindBoxVC = [[RRCassetteBlindBoxViewController alloc] init];
		_favoritesVC = [[RRFavoritesViewController alloc] init];
		_searchVC = [[RRSearchViewController alloc] init];

		UINavigationController *n0 = [[UINavigationController alloc] initWithRootViewController:_mapVC];
		UINavigationController *n1 = [[UINavigationController alloc] initWithRootViewController:_blindBoxVC];
		UINavigationController *n2 = [[UINavigationController alloc] initWithRootViewController:_favoritesVC];
		UINavigationController *n3 = [[UINavigationController alloc] initWithRootViewController:_searchVC];
		n0.delegate = self;
		n1.delegate = self;
		n2.delegate = self;
		n3.delegate = self;
		self.delegate = self;
		self.viewControllers = @[n0, n1, n2, n3];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.tabBar.backgroundImage = [RRTheme tabBarBackgroundImage];
	self.tabBar.selectedImageTintColor = [UIColor colorWithRed:0.98 green:0.74 blue:0.24 alpha:1.0];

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

- (CGFloat)targetMiniBarOriginY {
	CGFloat vh = self.view.bounds.size.height;
	if (vh < 200.0) vh = 480.0;
	// Dock tightly to screen bottom (y=434 on 480pt) when TabBar is hidden by a pushed secondary page
	return _miniDockedToBottom ? (vh - 46.0) : (vh - 49.0 - 46.0);
}

- (void)applyMiniBarPositionAnimated:(BOOL)animated {
	CGFloat targetY = [self targetMiniBarOriginY];
	CGRect frame = CGRectMake(0, targetY, self.view.bounds.size.width > 0 ? self.view.bounds.size.width : 320.0, 46.0);
	void (^apply)(void) = ^{
		self->_miniPlayerBar.frame = frame;
		[self.view bringSubviewToFront:self->_miniPlayerBar];
	};
	if (animated) {
		[UIView animateWithDuration:0.25 delay:0 options:UIViewAnimationOptionCurveEaseInOut animations:apply completion:nil];
	} else {
		apply();
	}
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	[self applyMiniBarPositionAnimated:NO];
}

- (void)updateDockingForViewController:(UIViewController *)vc animated:(BOOL)animated {
	BOOL hideTab = (vc != nil && vc.hidesBottomBarWhenPushed);
	_miniDockedToBottom = hideTab;
	[self applyMiniBarPositionAnimated:animated];
	CGFloat inset = _miniVisible ? 46.0 : 0.0;
	if (vc && [vc respondsToSelector:@selector(setMiniPlayerInset:)]) {
		NSMethodSignature *sig = [vc methodSignatureForSelector:@selector(setMiniPlayerInset:)];
		if (sig) {
			NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
			[inv setTarget:vc];
			[inv setSelector:@selector(setMiniPlayerInset:)];
			[inv setArgument:&inset atIndex:2];
			[inv invoke];
		}
	}
}

- (void)navigationController:(UINavigationController *)navigationController willShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
	(void)navigationController;
	[self updateDockingForViewController:viewController animated:animated];
}

- (void)navigationController:(UINavigationController *)navigationController didShowViewController:(UIViewController *)viewController animated:(BOOL)animated {
	(void)navigationController; (void)animated;
	[self updateDockingForViewController:viewController animated:NO];
}

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController {
	(void)tabBarController;
	UIViewController *top = [viewController isKindOfClass:[UINavigationController class]]
		? ((UINavigationController *)viewController).topViewController : viewController;
	[self updateDockingForViewController:top animated:NO];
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
	[_mapVC setMiniPlayerInset:inset];
	[_blindBoxVC setMiniPlayerInset:inset];
	[_favoritesVC setMiniPlayerInset:inset];
	[_searchVC setMiniPlayerInset:inset];
	// Also update currently shown pushed secondary VC (e.g. Settings, StationList, NodeProbe)
	UINavigationController *nav = [self.selectedViewController isKindOfClass:[UINavigationController class]]
		? (UINavigationController *)self.selectedViewController : nil;
	UIViewController *top = nav ? nav.topViewController : nil;
	if (top && top != _mapVC && top != _blindBoxVC && top != _favoritesVC && top != _searchVC &&
		[top respondsToSelector:@selector(setMiniPlayerInset:)]) {
		NSMethodSignature *sig = [top methodSignatureForSelector:@selector(setMiniPlayerInset:)];
		if (sig) {
			NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
			[inv setTarget:top];
			[inv setSelector:@selector(setMiniPlayerInset:)];
			[inv setArgument:&inset atIndex:2];
			[inv invoke];
		}
	}
	[self applyMiniBarPositionAnimated:NO];
}

- (void)presentNowPlayingAnimated:(BOOL)animated {
	if (self.presentedViewController) return;
	RRNowPlayingViewController *np = [[RRNowPlayingViewController alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:np];
	[self presentViewController:nav animated:animated completion:nil];
}

@end
