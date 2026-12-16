#import "PPRootTabBarController.h"
#import "PPHomeViewController.h"
#import "PPSearchViewController.h"
#import "PPDynamicsViewController.h"
#import "PPMeViewController.h"
#import "PPSettingsViewController.h"
#import "PPTheme.h"

@implementation PPRootTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [PPTheme pageBackground];
    self.tabBar.selectedImageTintColor = [PPTheme pinkColor];
    self.tabBar.backgroundColor = [UIColor clearColor];
    self.delegate = self;

    PPHomeViewController *home = [[PPHomeViewController alloc] init];
    UINavigationController *homeNav = [[UINavigationController alloc] initWithRootViewController:home];
    homeNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"首页" image:[UIImage imageNamed:@"tab_home"] tag:0];

    PPSearchViewController *search = [[PPSearchViewController alloc] init];
    UINavigationController *searchNav = [[UINavigationController alloc] initWithRootViewController:search];
    searchNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"搜索" image:[UIImage imageNamed:@"tab_search"] tag:1];

    PPDynamicsViewController *dynamics = [[PPDynamicsViewController alloc] init];
    UINavigationController *dynamicsNav = [[UINavigationController alloc] initWithRootViewController:dynamics];
    dynamicsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"动态" image:[UIImage imageNamed:@"tab_dynamics"] tag:2];

    PPMeViewController *me = [[PPMeViewController alloc] init];
    UINavigationController *meNav = [[UINavigationController alloc] initWithRootViewController:me];
    meNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"我的" image:[UIImage imageNamed:@"tab_me"] tag:3];

    self.viewControllers = @[homeNav, searchNav, dynamicsNav, meNav];
    self.selectedIndex = 0;
    [self applyNavigationStyle];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(openSettingsNotification:)
                                                 name:@"PPOpenSettingsNotification"
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(layoutPreferenceChanged:)
                                                 name:@"PPLayoutPreferenceChangedNotification"
                                               object:nil];
}

- (void)applyNavigationStyle {
    NSDictionary *attributes = @{UITextAttributeTextColor: [UIColor whiteColor],
                                 UITextAttributeTextShadowColor: [UIColor clearColor]};
    for (UIViewController *controller in self.viewControllers) {
        if (![controller isKindOfClass:[UINavigationController class]]) continue;
        UINavigationController *nav = (UINavigationController *)controller;
        nav.navigationBar.tintColor = [PPTheme pinkColor];
        [nav.navigationBar setTitleTextAttributes:attributes];
    }
    if ([self.selectedViewController isKindOfClass:[UINavigationController class]]) {
        UINavigationController *selected = (UINavigationController *)self.selectedViewController;
        selected.navigationBar.tintColor = [PPTheme pinkColor];
        [selected.navigationBar setTitleTextAttributes:attributes];
    }
}

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController {
    (void)tabBarController;
    if ([viewController isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)viewController;
        nav.navigationBar.tintColor = [PPTheme pinkColor];
    }
}

- (void)openSettingsNotification:(NSNotification *)notification {
    (void)notification;
    [self openSettings];
}

- (void)openSettings {
    self.selectedIndex = 3;
    if ([self.viewControllers count] <= 3) return;
    UINavigationController *nav = [self.viewControllers objectAtIndex:3];
    if (![nav isKindOfClass:[UINavigationController class]]) return;
    if ([nav.topViewController isKindOfClass:[PPSettingsViewController class]]) return;
    [nav pushViewController:[[PPSettingsViewController alloc] init] animated:NO];
}

- (void)layoutPreferenceChanged:(NSNotification *)notification {
    (void)notification;
    // Home and Search pick up the layout preference in viewWillAppear. Also
    // refresh the currently visible root table immediately if applicable.
    if ([[self selectedViewController] isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)self.selectedViewController;
        if ([nav.topViewController isKindOfClass:[PPHomeViewController class]]) {
            [(PPHomeViewController *)nav.topViewController reloadForLayoutChange];
        }
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
