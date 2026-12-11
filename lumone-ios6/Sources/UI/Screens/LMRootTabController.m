#import "LMRootTabController.h"
#import "LMTheme.h"
#import "LMQRLoginVC.h"
#import "LMNowPlayingCenter.h"

// Minimal opaque dark placeholder used by every tab in P1.
@interface LMDarkPlaceholderVC : UIViewController
@property (nonatomic, copy) NSString *heading;
@end

@implementation LMDarkPlaceholderVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 20.0, 288.0, 30.0)];
	title.backgroundColor = LMColorBase();
	title.opaque = YES;
	title.textColor = LMColorTextPrimary();
	title.font = LMFontTitle();
	title.text = self.heading;
	[self.view addSubview:title];

	UILabel *hint = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 54.0, 288.0, 20.0)];
	hint.backgroundColor = LMColorBase();
	hint.opaque = YES;
	hint.textColor = LMColorTextSecondary();
	hint.font = LMFontSub();
	hint.text = @"P1 skeleton";
	[self.view addSubview:hint];

	// The 3pt Lumen light band: the app's single decorative motif.
	UIView *band = [[UIView alloc] initWithFrame:CGRectMake(16.0, 80.0, 40.0, 3.0)];
	band.backgroundColor = LMColorAccent();
	band.opaque = YES;
	[self.view addSubview:band];
}

@end

@implementation LMRootTabController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	NSArray *titles = @[@"发现", @"搜索", @"本地", @"我的"];
	NSMutableArray *controllers = [NSMutableArray arrayWithCapacity:[titles count]];
	NSInteger tag = 0;
	for (NSString *title in titles) {
		UIViewController *page = nil;
		if ([title isEqualToString:@"我的"]) {
			page = [[LMQRLoginVC alloc] init];
		} else {
			LMDarkPlaceholderVC *placeholder = [[LMDarkPlaceholderVC alloc] init];
			placeholder.heading = title;
			page = placeholder;
		}
		page.title = title;
		UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:page];
		nav.navigationBar.barStyle = UIBarStyleBlackOpaque;
		nav.navigationBar.tintColor = LMColorAccent();
		nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:nil tag:tag++];
		[controllers addObject:nav];
	}
	self.viewControllers = controllers;

	self.tabBar.opaque = YES;
	self.tabBar.backgroundColor = LMColorRaised();
	self.tabBar.tintColor = LMColorAccent();
}

- (BOOL)canBecomeFirstResponder {
	return YES;
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self becomeFirstResponder];
}

- (void)remoteControlReceivedWithEvent:(UIEvent *)event {
	[[LMNowPlayingCenter shared] handleRemoteControlEvent:event];
}

@end
