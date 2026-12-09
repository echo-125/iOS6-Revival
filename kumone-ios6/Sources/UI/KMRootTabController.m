#import "KMRootTabController.h"

#import "KMAlarmManager.h"
#import "KMDiagnostics.h"
#import "KMMiniPlayerBar.h"
#import "KMNowPlayingVC.h"
#import "KMPlayerManager.h"
#import "KMPlaylistsVC.h"
#import "KMSearchVC.h"
#import "KMSettingsVC.h"
#import "KMTrack.h"
#import "KMUITheme.h"

static const CGFloat kKMTabBarHeight = 49.0;

// Creates a 24x24 pt (48x48 px at Retina 2x) transparent-background monochrome
// alpha mask so iOS 6 UITabBarItem renders classic metallic/glow styling.
static UIImage *KMCreatePlaylistsTabIcon(void) {
	CGSize size = CGSizeMake(24.0, 24.0);
	UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
		// Three playlist rows on the left.
		CGContextFillRect(ctx, CGRectMake(2.0, 5.0, 9.0, 2.2));
		CGContextFillRect(ctx, CGRectMake(2.0, 10.8, 9.0, 2.2));
		CGContextFillRect(ctx, CGRectMake(2.0, 16.6, 6.5, 2.2));

		// Eighth note on the right: head + stem + flag.
		CGContextFillEllipseInRect(ctx, CGRectMake(10.8, 15.0, 6.2, 4.6));
		CGContextFillRect(ctx, CGRectMake(15.0, 4.5, 2.0, 12.8));

		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 15.0, 4.5);
		CGContextAddCurveToPoint(ctx, 18.8, 5.2, 21.6, 7.2, 21.6, 10.6);
		CGContextAddLineToPoint(ctx, 19.6, 11.2);
		CGContextAddCurveToPoint(ctx, 19.4, 8.8, 17.8, 7.8, 15.0, 7.4);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static UIImage *KMCreateSettingsTabIcon(void) {
	CGSize size = CGSizeMake(24.0, 24.0);
	UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		CGFloat cx = 12.0;
		CGFloat cy = 12.0;
		CGFloat rOuter = 9.8;
		CGFloat rRoot = 7.2;
		CGFloat rHole = 3.2;
		const NSInteger teeth = 8;
		const CGFloat step = (CGFloat)(M_PI * 2.0 / (double)teeth);

		CGContextBeginPath(ctx);
		for (NSInteger i = 0; i < teeth; i++) {
			CGFloat center = (CGFloat)i * step;
			CGFloat a0 = center - 0.16f;
			CGFloat a1 = center + 0.16f;
			CGFloat a2 = center + 0.24f;
			CGFloat a3 = center + step - 0.24f;

			CGFloat x0 = cx + rOuter * cosf((float)a0);
			CGFloat y0 = cy + rOuter * sinf((float)a0);
			if (i == 0) {
				CGContextMoveToPoint(ctx, x0, y0);
			} else {
				CGContextAddLineToPoint(ctx, x0, y0);
			}
			CGContextAddLineToPoint(ctx, cx + rOuter * cosf((float)a1), cy + rOuter * sinf((float)a1));
			CGContextAddLineToPoint(ctx, cx + rRoot * cosf((float)a2), cy + rRoot * sinf((float)a2));
			CGContextAddLineToPoint(ctx, cx + rRoot * cosf((float)a3), cy + rRoot * sinf((float)a3));
		}
		CGContextClosePath(ctx);
		CGContextAddEllipseInRect(ctx, CGRectMake(cx - rHole, cy - rHole, rHole * 2.0, rHole * 2.0));
		CGContextSetFillColorWithColor(ctx, [UIColor whiteColor].CGColor);
		CGContextEOFillPath(ctx);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface KMRootTabController ()
@property (nonatomic, strong) KMMiniPlayerBar *miniPlayer;
@property (nonatomic, strong) UITapGestureRecognizer *barTap;
@end

@implementation KMRootTabController

- (UIView *)miniPlayerBar {
	return self.miniPlayer;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	self.view.opaque = YES;
	self.view.backgroundColor = KMColorBackground();

	KMPlaylistsVC *playlists = [[KMPlaylistsVC alloc] initWithStyle:UITableViewStylePlain];
	KMSearchVC *search = [[KMSearchVC alloc] initWithStyle:UITableViewStylePlain];
	KMSettingsVC *settings = [[KMSettingsVC alloc] initWithStyle:UITableViewStyleGrouped];

	playlists.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"歌单"
														 image:KMCreatePlaylistsTabIcon()
														   tag:0];
	search.tabBarItem = [[UITabBarItem alloc] initWithTabBarSystemItem:UITabBarSystemItemSearch tag:1];
	settings.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"设置"
														image:KMCreateSettingsTabIcon()
														  tag:2];

	NSArray *controllers = @[
		[self wrap:playlists],
		[self wrap:search],
		[self wrap:settings],
	];
	self.viewControllers = controllers;
	self.selectedIndex = 0;

	// Native iOS 6 tab bar (opaque black glossy style, no custom tint override).
	self.tabBar.opaque = YES;

	[self installMiniPlayer];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handlePlayerChange:)
												 name:kKMPlayerTrackDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handlePlayerChange:)
												 name:kKMPlayerStateDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handlePlayerChange:)
												 name:kKMPlayerItemDidBecomeReadyNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleAlarmShowNowPlaying:)
												 name:kKMAlarmShouldShowNowPlayingNotification
											   object:nil];

	[self refreshMiniPlayer];
	[[KMDiagnostics shared] logResidentWithLabel:@"ui-launch"];
}

- (UINavigationController *)wrap:(UIViewController *)controller {
	UINavigationController *navigation =
		[[UINavigationController alloc] initWithRootViewController:controller];
	// Classic iOS 6 native UINavigationBar appearance.
	navigation.navigationBar.opaque = YES;
	navigation.navigationBar.barStyle = UIBarStyleDefault;
	return navigation;
}

- (void)installMiniPlayer {
	CGRect bounds = self.view.bounds;
	self.miniPlayer = [[KMMiniPlayerBar alloc] initWithFrame:
		CGRectMake(0.0, bounds.size.height - kKMTabBarHeight - kKMMiniPlayerHeight,
				   bounds.size.width, kKMMiniPlayerHeight)];
	self.miniPlayer.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
	[self.view addSubview:self.miniPlayer];

	self.barTap = [[UITapGestureRecognizer alloc] initWithTarget:self
														  action:@selector(showNowPlaying)];
	[self.miniPlayer addGestureRecognizer:self.barTap];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGRect bounds = self.view.bounds;
	self.miniPlayer.frame = CGRectMake(0.0,
									   bounds.size.height - kKMTabBarHeight - kKMMiniPlayerHeight,
									   bounds.size.width, kKMMiniPlayerHeight);
}

#pragma mark - Player state

- (void)handlePlayerChange:(NSNotification *)notification {
	[self refreshMiniPlayer];
}

- (void)handleAlarmShowNowPlaying:(NSNotification *)notification {
	(void)notification;
	[self showNowPlaying];
}

- (void)refreshMiniPlayer {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];
	if (track == nil) {
		[self.miniPlayer updateWithTrackName:nil artist:nil playing:NO];
		return;
	}
	[self.miniPlayer updateWithTrackName:track.name
								  artist:track.artist
								 playing:[player isPlaying]];
}

#pragma mark - Player page

- (void)showNowPlaying {
	if ([[KMPlayerManager shared] currentTrack] == nil) {
		return;
	}
	if (self.presentedViewController != nil) {
		return;
	}
	KMNowPlayingVC *player = [[KMNowPlayingVC alloc] init];
	UINavigationController *navigation =
		[[UINavigationController alloc] initWithRootViewController:player];
	navigation.navigationBar.opaque = YES;
	navigation.navigationBar.barStyle = UIBarStyleDefault;
	navigation.modalPresentationStyle = UIModalPresentationFullScreen;
	[self presentViewController:navigation animated:YES completion:nil];
}

@end
