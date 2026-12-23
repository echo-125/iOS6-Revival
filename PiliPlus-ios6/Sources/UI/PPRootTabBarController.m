#import "PPRootTabBarController.h"
#import "PPHomeViewController.h"
#import "PPSearchViewController.h"
#import "PPDynamicsViewController.h"
#import "PPMeViewController.h"
#import "PPSettingsViewController.h"
#import "PPTheme.h"
#import "PPVideoDetailViewController.h"
#import "PPSpaceViewController.h"
#import "PPLivePlayerViewController.h"
#import "PPPreferences.h"

static NSString *PPDeepLinkDecode(NSString *value) {
    if (![value isKindOfClass:[NSString class]]) return @"";
    NSString *decoded = [value stringByReplacingPercentEscapesUsingEncoding:NSUTF8StringEncoding];
    return decoded ?: value;
}

static NSDictionary *PPDeepLinkQuery(NSURL *url) {
    NSMutableDictionary *result = [NSMutableDictionary dictionary];
    NSString *query = [url query];
    if ([query length] == 0) return [result copy];
    for (NSString *pair in [query componentsSeparatedByString:@"&"]) {
        NSRange equals = [pair rangeOfString:@"="];
        NSString *name = equals.location == NSNotFound ? pair : [pair substringToIndex:equals.location];
        NSString *value = equals.location == NSNotFound ? @"" : [pair substringFromIndex:equals.location + 1];
        name = PPDeepLinkDecode(name);
        value = PPDeepLinkDecode([value stringByReplacingOccurrencesOfString:@"+" withString:@" "]);
        if ([name length] > 0) [result setObject:value ?: @"" forKey:name];
    }
    return [result copy];
}

// v1.2.0: centralized top-bar policy. The 4 tab roots and the video detail
// page are edge-to-edge (no pink navigation bar); every secondary page keeps
// the standard pink bar with a native back button.
static BOOL PPNavBarHiddenForViewController(UIViewController *controller) {
    return [controller isKindOfClass:[PPHomeViewController class]] ||
           [controller isKindOfClass:[PPSearchViewController class]] ||
           [controller isKindOfClass:[PPDynamicsViewController class]] ||
           [controller isKindOfClass:[PPMeViewController class]] ||
           [controller isKindOfClass:[PPVideoDetailViewController class]] ||
           [controller isKindOfClass:[PPLivePlayerViewController class]];
}

@implementation PPRootTabBarController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [PPTheme pageBackground];
    self.tabBar.selectedImageTintColor = [PPTheme pinkColor];
    self.tabBar.backgroundColor = [UIColor clearColor];
    // v1.2.0: light selection indicator (transparent + 2 px pink bottom line)
    // instead of the heavy default rounded grey block.
    UIImage *selectionIndicator = [UIImage imageNamed:@"tab_selection"];
    if (selectionIndicator != nil) self.tabBar.selectionIndicatorImage = selectionIndicator;
    self.delegate = self;

    PPHomeViewController *home = [[PPHomeViewController alloc] init];
    UINavigationController *homeNav = [[UINavigationController alloc] initWithRootViewController:home];
    homeNav.delegate = self;
    homeNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"首页" image:[UIImage imageNamed:@"tab_home"] tag:0];

    PPSearchViewController *search = [[PPSearchViewController alloc] init];
    UINavigationController *searchNav = [[UINavigationController alloc] initWithRootViewController:search];
    searchNav.delegate = self;
    searchNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"搜索" image:[UIImage imageNamed:@"tab_search"] tag:1];

    PPDynamicsViewController *dynamics = [[PPDynamicsViewController alloc] init];
    UINavigationController *dynamicsNav = [[UINavigationController alloc] initWithRootViewController:dynamics];
    dynamicsNav.delegate = self;
    dynamicsNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"动态" image:[UIImage imageNamed:@"tab_dynamics"] tag:2];

    PPMeViewController *me = [[PPMeViewController alloc] init];
    UINavigationController *meNav = [[UINavigationController alloc] initWithRootViewController:me];
    meNav.delegate = self;
    meNav.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"我的" image:[UIImage imageNamed:@"tab_me"] tag:3];

    self.viewControllers = @[homeNav, searchNav, dynamicsNav, meNav];
    NSInteger startTab = 0;
#ifdef ENABLE_AUTOTEST
    if (![[NSFileManager defaultManager] fileExistsAtPath:@"/var/mobile/piliplus_autotest.trigger"]) {
        startTab = [[PPPreferences sharedPreferences] defaultStartupTab];
    }
#else
    startTab = [[PPPreferences sharedPreferences] defaultStartupTab];
#endif
    if (startTab < 0 || startTab >= (NSInteger)[self.viewControllers count]) startTab = 0;
    self.selectedIndex = (NSUInteger)startTab;
    [self applyNavigationStyle];
    for (UIViewController *controller in self.viewControllers) {
        if ([controller isKindOfClass:[UINavigationController class]]) {
            UINavigationController *nav = (UINavigationController *)controller;
            [nav setNavigationBarHidden:PPNavBarHiddenForViewController(nav.topViewController) animated:NO];
        }
    }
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

#pragma mark - UINavigationControllerDelegate (top-bar state machine)

- (void)pp_syncNavBarForController:(UINavigationController *)nav animated:(BOOL)animated {
    if (nav == nil) return;
    BOOL hide = PPNavBarHiddenForViewController(nav.topViewController);
    if (nav.navigationBarHidden != hide) {
        [nav setNavigationBarHidden:hide animated:animated];
    }
}

- (void)navigationController:(UINavigationController *)navigationController
      willShowViewController:(UIViewController *)viewController
                    animated:(BOOL)animated {
    BOOL hide = PPNavBarHiddenForViewController(viewController);
    [navigationController setNavigationBarHidden:hide animated:animated];
    navigationController.navigationBar.tintColor = [PPTheme pinkColor];
}

- (void)navigationController:(UINavigationController *)navigationController
       didShowViewController:(UIViewController *)viewController
                    animated:(BOOL)animated {
    (void)animated;
    // Re-assert after the transition: iOS 6 can restore the bar on pop.
    BOOL hide = PPNavBarHiddenForViewController(viewController);
    if (navigationController.navigationBarHidden != hide) {
        [navigationController setNavigationBarHidden:hide animated:NO];
    }
}

- (void)tabBarController:(UITabBarController *)tabBarController didSelectViewController:(UIViewController *)viewController {
    (void)tabBarController;
    if ([viewController isKindOfClass:[UINavigationController class]]) {
        UINavigationController *nav = (UINavigationController *)viewController;
        nav.navigationBar.tintColor = [PPTheme pinkColor];
        [self pp_syncNavBarForController:nav animated:NO];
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
    // v1.2.0: per-channel layout switches. Home and Search re-read their own
    // channel preference immediately (also picked up in viewWillAppear when
    // returning from Settings).
    for (UIViewController *controller in self.viewControllers) {
        if (![controller isKindOfClass:[UINavigationController class]]) continue;
        UINavigationController *nav = (UINavigationController *)controller;
        for (UIViewController *vc in nav.viewControllers) {
            if ([vc isKindOfClass:[PPHomeViewController class]]) {
                [(PPHomeViewController *)vc syncLayoutFromPreferences];
            }
        }
    }
    UINavigationController *searchNav = [self navigationControllerAtIndex:1];
    if ([searchNav.topViewController isKindOfClass:[PPSearchViewController class]]) {
        [(PPSearchViewController *)searchNav.topViewController applyLayoutPreference];
    }
}

- (UINavigationController *)navigationControllerAtIndex:(NSUInteger)index {
    if (index >= [self.viewControllers count]) return nil;
    UIViewController *controller = [self.viewControllers objectAtIndex:index];
    return [controller isKindOfClass:[UINavigationController class]] ? (UINavigationController *)controller : nil;
}

- (BOOL)handleDeepLinkURL:(NSURL *)url {
    if (url == nil) return NO;
    NSString *scheme = [[url scheme] lowercaseString];
    if (![scheme isEqualToString:@"piliplus"]) return NO;
    NSString *host = [[url host] lowercaseString];
    NSArray *pathComponents = [url pathComponents];
    NSString *firstPath = @"";
    for (NSString *component in pathComponents) {
        if ([component length] > 0 && ![component isEqualToString:@"/"]) {
            firstPath = PPDeepLinkDecode(component);
            break;
        }
    }
    NSDictionary *query = PPDeepLinkQuery(url);
    UINavigationController *homeNav = [self navigationControllerAtIndex:0];
    UINavigationController *searchNav = [self navigationControllerAtIndex:1];

    if ([host isEqualToString:@"video"]) {
        NSString *bvid = [firstPath length] > 0 ? firstPath : [query objectForKey:@"bvid"];
        if ([bvid length] == 0) return NO;
        self.selectedIndex = 0;
        [homeNav popToRootViewControllerAnimated:NO];
        PPVideoDetailViewController *detail = [[PPVideoDetailViewController alloc] initWithBVID:bvid];
        [homeNav pushViewController:detail animated:NO];
        return YES;
    }
    if ([host isEqualToString:@"search"]) {
        self.selectedIndex = 1;
        [searchNav popToRootViewControllerAnimated:NO];
        NSString *keyword = [query objectForKey:@"q"];
        if ([keyword length] == 0) keyword = [query objectForKey:@"keyword"];
        if ([keyword length] > 0 && [[searchNav.viewControllers lastObject] isKindOfClass:[PPSearchViewController class]]) {
            [(PPSearchViewController *)[searchNav.viewControllers lastObject] searchWithKeyword:keyword];
        }
        return YES;
    }
    if ([host isEqualToString:@"space"] || [host isEqualToString:@"uid"]) {
        NSString *midString = [firstPath length] > 0 ? firstPath : [query objectForKey:@"mid"];
        if ([midString length] == 0) midString = [query objectForKey:@"uid"];
        long long mid = [midString longLongValue];
        if (mid <= 0) return NO;
        self.selectedIndex = 0;
        [homeNav popToRootViewControllerAnimated:NO];
        [homeNav pushViewController:[[PPSpaceViewController alloc] initWithMid:mid] animated:NO];
        return YES;
    }
    if ([host isEqualToString:@"settings"]) {
        [self openSettings];
        return YES;
    }
    if ([host isEqualToString:@"live"]) {
        NSString *roomString = [firstPath length] > 0 ? firstPath : [query objectForKey:@"room_id"];
        long long roomId = [roomString longLongValue];
        if (roomId <= 0) return NO;
        self.selectedIndex = 0;
        [homeNav popToRootViewControllerAnimated:NO];
        PPLivePlayerViewController *live = [[PPLivePlayerViewController alloc] initWithRoomId:roomId];
        [homeNav pushViewController:live animated:NO];
        return YES;
    }
    if ([host isEqualToString:@"dynamics"] || [host isEqualToString:@"feed"]) {
        self.selectedIndex = 2;
        return YES;
    }
    if ([host isEqualToString:@"me"]) {
        self.selectedIndex = 3;
        return YES;
    }
    if ([host isEqualToString:@"home"] || [host length] == 0) {
        self.selectedIndex = 0;
        return YES;
    }
    return NO;
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

@end
