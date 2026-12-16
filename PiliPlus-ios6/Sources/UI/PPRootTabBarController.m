#import "PPRootTabBarController.h"
#import "PPHomeViewController.h"
#import "PPSearchViewController.h"
#import "PPDynamicsViewController.h"
#import "PPMeViewController.h"
#import "PPSettingsViewController.h"
#import "PPTheme.h"
#import "PPVideoDetailViewController.h"
#import "PPSpaceViewController.h"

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
