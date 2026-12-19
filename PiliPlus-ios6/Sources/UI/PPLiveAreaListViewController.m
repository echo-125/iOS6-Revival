#import "PPLiveAreaListViewController.h"
#import "PPLiveAreaDetailViewController.h"
#import "PPLiveAPI.h"
#import "PPLoadingOverlayView.h"
#import "PPImageCache.h"
#import "PPImageView.h"
#import "PPTheme.h"

static const CGFloat PPLiveAreaNavWidth = 84.0;
static const CGFloat PPLiveAreaNavRowHeight = 44.0;
static const CGFloat PPLiveAreaPillHeight = 40.0;

@interface PPLiveAreaListViewController () <UIScrollViewDelegate>
@end

@implementation PPLiveAreaListViewController {
    UIScrollView *_navScrollView;
    UIScrollView *_gridScrollView;
    NSMutableArray *_navButtons;
    NSMutableArray *_pillButtons;
    PPLoadingOverlayView *_loadingOverlay;
    UILabel *_emptyLabel;
    NSArray *_groups;
    NSInteger _selectedGroup;
    NSArray *_visibleTags;
}

- (id)initWithNibName:(NSString *)nibNameOrNil bundle:(NSBundle *)nibBundleOrNil {
    self = [super initWithNibName:nibNameOrNil bundle:nibBundleOrNil];
    if (self) {
        _groups = @[];
        _selectedGroup = 0;
        _visibleTags = @[];
        _navButtons = [NSMutableArray array];
        _pillButtons = [NSMutableArray array];
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"全部直播分类";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    CGFloat width = bounds.size.width > 0.0 ? bounds.size.width : 320.0;
    CGFloat height = bounds.size.height > 0.0 ? bounds.size.height : 420.0;

    _navScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(0.0, 0.0, PPLiveAreaNavWidth, height)];
    _navScrollView.backgroundColor = [PPTheme groupBackground];
    _navScrollView.showsVerticalScrollIndicator = NO;
    _navScrollView.alwaysBounceVertical = YES;
    [self.view addSubview:_navScrollView];

    UIView *divider = [[UIView alloc] initWithFrame:CGRectMake(PPLiveAreaNavWidth, 0.0, 0.5, height)];
    divider.backgroundColor = [PPTheme separatorColor];
    divider.autoresizingMask = UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:divider];

    _gridScrollView = [[UIScrollView alloc] initWithFrame:CGRectMake(PPLiveAreaNavWidth + 0.5, 0.0, width - PPLiveAreaNavWidth - 0.5, height)];
    _gridScrollView.backgroundColor = [UIColor whiteColor];
    _gridScrollView.alwaysBounceVertical = YES;
    _gridScrollView.showsVerticalScrollIndicator = YES;
    _gridScrollView.delegate = self;
    _gridScrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_gridScrollView];

    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(12.0, 60.0, _gridScrollView.bounds.size.width - 24.0, 40.0)
                                     font:[PPTheme fontOfSize:12.5]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.hidden = YES;
    [_gridScrollView addSubview:_emptyLabel];

    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
    [self loadAreaGroups];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self.navigationController setNavigationBarHidden:NO animated:NO];
    [self updateBottomInset];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    [self updateBottomInset];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [self updateBottomInset];
}

// v1.4.1 (review P1-03): on iOS 6 hidesBottomBarWhenPushed is not honoured for
// these secondary pages, so the last pill row was hidden under the tab bar.
- (void)updateBottomInset {
    UITabBar *bar = self.tabBarController.tabBar;
    CGFloat bottom = (bar != nil && !bar.hidden) ? bar.bounds.size.height : 0.0;
    UIEdgeInsets inset = UIEdgeInsetsMake(0.0, 0.0, bottom, 0.0);
    if (UIEdgeInsetsEqualToEdgeInsets(_gridScrollView.contentInset, inset)) return;
    _gridScrollView.contentInset = inset;
    _gridScrollView.scrollIndicatorInsets = inset;
}

- (NSInteger)groupCount { return (NSInteger)[_groups count]; }
- (NSInteger)subTagCount { return (NSInteger)[_visibleTags count]; }
- (NSString *)selectedGroupName {
    if (_selectedGroup < 0 || _selectedGroup >= (NSInteger)[_groups count]) return @"";
    return [(PPLiveAreaGroup *)[_groups objectAtIndex:_selectedGroup] name] ?: @"";
}

- (void)loadAreaGroups {
    [_loadingOverlay showWithText:@"正在加载全部分类..." inView:self.view];
    __weak PPLiveAreaListViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSError *error = nil;
            NSArray *groups = [[PPLiveAPI sharedAPI] areaGroupsWithError:&error];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPLiveAreaListViewController *ss = weakSelf;
                if (ss == nil) return;
                [ss->_loadingOverlay hide];
                ss->_groups = groups ?: @[];
                if ([ss->_groups count] == 0) {
                    ss->_emptyLabel.text = @"分类加载失败\n点击重试";
                    ss->_emptyLabel.hidden = NO;
                    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:ss action:@selector(retryTapped)];
                    [ss->_gridScrollView addGestureRecognizer:tap];
                    return;
                }
                [ss rebuildNavButtons];
                [ss selectGroupAtIndex:0];
            });
        }
    });
}

- (void)retryTapped {
    for (UIGestureRecognizer *gesture in [_gridScrollView gestureRecognizers]) [_gridScrollView removeGestureRecognizer:gesture];
    _emptyLabel.hidden = YES;
    [self loadAreaGroups];
}

- (void)rebuildNavButtons {
    for (UIButton *button in _navButtons) [button removeFromSuperview];
    [_navButtons removeAllObjects];
    CGFloat y = 0.0;
    for (NSUInteger i = 0; i < [_groups count]; i++) {
        PPLiveAreaGroup *group = [_groups objectAtIndex:i];
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(0.0, y, PPLiveAreaNavWidth, PPLiveAreaNavRowHeight);
        button.tag = (NSInteger)i;
        button.backgroundColor = [PPTheme groupBackground];
        button.titleLabel.font = [PPTheme fontOfSize:12.5];
        NSString *title = [group.name length] > 0 ? group.name : @"分类";
        [button setTitle:title forState:UIControlStateNormal];
        [button setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
        [button addTarget:self action:@selector(navTapped:) forControlEvents:UIControlEventTouchUpInside];
        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 10.0, 3.0, PPLiveAreaNavRowHeight - 20.0)];
        bar.backgroundColor = [PPTheme pinkColor];
        bar.hidden = YES;
        bar.tag = 991;
        [button addSubview:bar];
        [_navScrollView addSubview:button];
        [_navButtons addObject:button];
        y += PPLiveAreaNavRowHeight;
    }
    _navScrollView.contentSize = CGSizeMake(PPLiveAreaNavWidth, MAX(y, _navScrollView.bounds.size.height));
}

- (void)navTapped:(UIButton *)sender {
    [self selectGroupAtIndex:sender.tag];
}

- (void)selectGroupAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_groups count]) return;
    _selectedGroup = index;
    for (NSUInteger i = 0; i < [_navButtons count]; i++) {
        UIButton *button = [_navButtons objectAtIndex:i];
        BOOL selected = ((NSInteger)i == index);
        button.backgroundColor = selected ? [UIColor whiteColor] : [PPTheme groupBackground];
        button.titleLabel.font = selected ? [PPTheme boldFontOfSize:12.5] : [PPTheme fontOfSize:12.5];
        [button setTitleColor:(selected ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateNormal];
        UIView *bar = [button viewWithTag:991];
        if (bar != nil) bar.hidden = !selected;
    }
    PPLiveAreaGroup *group = [_groups objectAtIndex:index];
    _visibleTags = group.tags ?: @[];
    _emptyLabel.hidden = ([_visibleTags count] > 0);
    _gridScrollView.contentOffset = CGPointZero;
    [self rebuildPills];
}

- (void)rebuildPills {
    for (UIButton *button in _pillButtons) [button removeFromSuperview];
    [_pillButtons removeAllObjects];
    CGFloat availableWidth = _gridScrollView.bounds.size.width;
    CGFloat pillWidth = floor((availableWidth - 8.0 * 3.0) / 2.0);
    if (pillWidth < 88.0) pillWidth = 88.0;
    UIImage *pillImage = nil;
    UIImage *raw = [UIImage imageNamed:@"live_area_pill"];
    if (raw != nil) pillImage = [raw resizableImageWithCapInsets:UIEdgeInsetsMake(10.0, 10.0, 10.0, 10.0)];
    CGFloat y = 10.0;
    for (NSUInteger i = 0; i < [_visibleTags count]; i++) {
        PPLiveTagItem *tag = [_visibleTags objectAtIndex:i];
        CGFloat x = 8.0 + (CGFloat)(i % 2) * (pillWidth + 8.0);
        if (i % 2 == 0 && i > 0) y += PPLiveAreaPillHeight + 8.0;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.frame = CGRectMake(x, y, pillWidth, PPLiveAreaPillHeight);
        button.tag = (NSInteger)i;
        button.titleLabel.font = [PPTheme fontOfSize:12.0];
        [button setTitle:(tag.title ?: @"") forState:UIControlStateNormal];
        [button setTitleColor:[PPTheme textColor] forState:UIControlStateNormal];
        if (pillImage != nil) [button setBackgroundImage:pillImage forState:UIControlStateNormal];
        [button addTarget:self action:@selector(pillTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_gridScrollView addSubview:button];
        [_pillButtons addObject:button];
    }
    CGFloat contentHeight = y + PPLiveAreaPillHeight + 14.0;
    _gridScrollView.contentSize = CGSizeMake(_gridScrollView.bounds.size.width, MAX(contentHeight, _gridScrollView.bounds.size.height));
    [_gridScrollView setContentOffset:CGPointZero animated:NO];
}

- (void)pillTapped:(UIButton *)sender {
    [self openTagAtIndex:sender.tag];
}

- (void)openTagAtIndex:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)[_visibleTags count]) return;
    PPLiveTagItem *tag = [_visibleTags objectAtIndex:index];
    [self openDetailForTag:tag];
}

- (void)openDetailForTag:(PPLiveTagItem *)tag {
    PPLiveAreaDetailViewController *detail = [[PPLiveAreaDetailViewController alloc] initWithParentAreaId:tag.parentAreaId
                                                                                                  areaId:tag.areaId
                                                                                              areaName:tag.title];
    [self.navigationController pushViewController:detail animated:YES];
}

@end
