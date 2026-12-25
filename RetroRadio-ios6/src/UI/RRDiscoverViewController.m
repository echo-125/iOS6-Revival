#import "RRDiscoverViewController.h"
#import "RRTheme.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRRadioBrowserAPI.h"
#import "RRAudioEngine.h"
#import "RRStationCell.h"
#import "RRPreferences.h"

@interface RRDiscoverViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate> {
    UISegmentedControl *_segment;
    UITableView *_tableView;
    UIRefreshControl *_refreshControl;
    UILabel *_statusHeader;
    UIView *_categoryBar;
    NSArray *_stations;
    NSString *_selectedTag;
    BOOL _loading;
    CGFloat _miniInset;
}
@end

@implementation RRDiscoverViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"发现";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"发现" image:[RRTheme tabIconNamed:@"discover"] tag:0];
        _selectedTag = @"jazz";
        _stations = @[];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"RetroRadio";
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.view.backgroundColor = [RRTheme listBackgroundColor];

    UIView *segWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 40)];
    segWrap.backgroundColor = [UIColor colorWithRed:0.20 green:0.23 blue:0.27 alpha:1.0];
    segWrap.opaque = YES;

    _segment = [[UISegmentedControl alloc] initWithItems:@[@"精选", @"华语", @"热门", @"标签"]];
    _segment.segmentedControlStyle = UISegmentedControlStyleBar;
    _segment.tintColor = [UIColor colorWithRed:0.32 green:0.36 blue:0.42 alpha:1.0];
    _segment.frame = CGRectMake(10, 5, 300, 30);
    _segment.selectedSegmentIndex = 0;
    [_segment addTarget:self action:@selector(onSegmentChanged) forControlEvents:UIControlEventValueChanged];
    [segWrap addSubview:_segment];
    [self.view addSubview:segWrap];

    _statusHeader = [[UILabel alloc] initWithFrame:CGRectMake(0, 40, 320, 22)];
    _statusHeader.backgroundColor = [UIColor colorWithRed:0.89 green:0.91 blue:0.94 alpha:1.0];
    _statusHeader.opaque = YES;
    _statusHeader.font = [UIFont systemFontOfSize:11.0];
    _statusHeader.textColor = [RRTheme secondaryTextColor];
    _statusHeader.textAlignment = NSTextAlignmentCenter;
    _statusHeader.text = @"内置精选 · 即点即听";
    [self.view addSubview:_statusHeader];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 62, 320, self.view.bounds.size.height - 62) style:UITableViewStylePlain];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 56.0;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundColor = [RRTheme listBackgroundColor];
    _tableView.alwaysBounceVertical = YES;
    [self.view addSubview:_tableView];

    _refreshControl = [[UIRefreshControl alloc] init];
    [_refreshControl addTarget:self action:@selector(reloadCurrentSegment) forControlEvents:UIControlEventValueChanged];
    [_tableView addSubview:_refreshControl];

    UIScrollView *catScroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 40, 320, 28)];
    catScroll.backgroundColor = [UIColor colorWithRed:0.86 green:0.88 blue:0.91 alpha:1.0];
    catScroll.opaque = YES;
    catScroll.showsHorizontalScrollIndicator = NO;
    catScroll.hidden = YES;
    NSArray *cats = [@[@"全部"] arrayByAddingObjectsFromArray:[RRStationStore sharedStore].chineseCategories];
    CGFloat x = 8.0;
    for (NSString *c in cats) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeRoundedRect];
        b.frame = CGRectMake(x, 3, 52, 22);
        b.titleLabel.font = [UIFont boldSystemFontOfSize:11.0];
        [b setTitle:c forState:UIControlStateNormal];
        [b addTarget:self action:@selector(onCategoryTap:) forControlEvents:UIControlEventTouchUpInside];
        [catScroll addSubview:b];
        x += 56.0;
    }
    catScroll.contentSize = CGSizeMake(x + 8.0, 28);
    _categoryBar = catScroll;
    [self.view addSubview:_categoryBar];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStationDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onAudioChanged) name:RRAudioEngineStateDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onAudioChanged) name:RRStationStoreDidChangeNotification object:nil];

    [self setMiniPlayerInset:_miniInset];
    [self reloadCurrentSegment];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setMiniPlayerInset:(CGFloat)bottomInset {
    _miniInset = bottomInset;
    if (_tableView) {
        _tableView.contentInset = UIEdgeInsetsMake(0, 0, bottomInset, 0);
        _tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, bottomInset, 0);
    }
}

- (void)onAudioChanged {
    [_tableView reloadData];
}

- (void)onCategoryTap:(UIButton *)btn {
    NSString *cat = [btn titleForState:UIControlStateNormal];
    [RRPreferences sharedPreferences].chineseCategory = cat;
    [[RRPreferences sharedPreferences] saveToDisk];
    for (UIView *v in _categoryBar.subviews) {
        if ([v isKindOfClass:[UIButton class]]) {
            UIButton *b = (UIButton *)v;
            [b setTitleColor:((b == btn) ? [UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1.0] : [UIColor colorWithRed:0.16 green:0.26 blue:0.44 alpha:1.0]) forState:UIControlStateNormal];
        }
    }
    [self reloadCurrentSegment];
}

- (void)onSegmentChanged {
    if (_segment.selectedSegmentIndex == 3) {
        UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"选择电台标签"
                                                           delegate:self
                                                  cancelButtonTitle:@"取消"
                                             destructiveButtonTitle:nil
                                                  otherButtonTitles:@"jazz", @"news", @"classical", @"rock", @"pop", @"ambient", nil];
        [sheet showFromTabBar:self.tabBarController.tabBar];
        return;
    }
    [self reloadCurrentSegment];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    NSArray *tags = @[@"jazz", @"news", @"classical", @"rock", @"pop", @"ambient"];
    if (buttonIndex >= 0 && buttonIndex < (NSInteger)[tags count]) {
        _selectedTag = tags[buttonIndex];
    }
    [self reloadCurrentSegment];
}

- (void)reloadCurrentSegment {
    NSInteger idx = _segment.selectedSegmentIndex;
    BOOL chineseTab = (idx == 1);
    _categoryBar.hidden = !chineseTab;
    CGFloat top = chineseTab ? 90.0 : 62.0;
    _statusHeader.frame = CGRectMake(0, top - 22.0, 320, 22);
    _tableView.frame = CGRectMake(0, top, 320, self.view.bounds.size.height - top);
    [_tableView setContentOffset:CGPointZero animated:NO];
    if (chineseTab) {
        NSString *cat = [RRPreferences sharedPreferences].chineseCategory ?: @"全部";
        for (UIView *v in _categoryBar.subviews) {
            if ([v isKindOfClass:[UIButton class]]) {
                UIButton *b = (UIButton *)v;
                [b setTitleColor:([[b titleForState:UIControlStateNormal] isEqualToString:cat]
                    ? [UIColor colorWithRed:0.85 green:0.45 blue:0.05 alpha:1.0] : [UIColor colorWithRed:0.16 green:0.26 blue:0.44 alpha:1.0]) forState:UIControlStateNormal];
            }
        }
        RRStationStore *store = [RRStationStore sharedStore];
        NSMutableArray *list = [NSMutableArray array];
        NSMutableSet *seen = [NSMutableSet set];
        if ([cat isEqualToString:@"全部"]) {
            for (RRStation *s in store.seedStations) {
                if ([s.province length] == 0) continue;
                NSString *k = [s normalizedURLKey];
                if ([seen containsObject:k]) continue;
                [seen addObject:k];
                [list addObject:s];
            }
        }
        for (RRStation *s in [store chineseStationsForCategory:cat]) {
            NSString *k = [s normalizedURLKey];
            if ([seen containsObject:k]) continue;
            [seen addObject:k];
            [list addObject:s];
        }
        _stations = [list copy];
        _statusHeader.text = [NSString stringWithFormat:@"华语电台 · %@ · %lu 个（本地目录）",
            cat, (unsigned long)[_stations count]];
        [_refreshControl endRefreshing];
        [_tableView reloadData];
        return;
    }
    if (idx == 0) {
        _stations = [RRStationStore sharedStore].seedStations;
        _statusHeader.text = [NSString stringWithFormat:@"精选推荐 · %lu 个电台（含 HTTP / HTTPS / HLS）", (unsigned long)[_stations count]];
        [_refreshControl endRefreshing];
        [_tableView reloadData];
        return;
    }
    if (_loading) return;
    _loading = YES;
    _statusHeader.text = @"正在连接 Radio Browser 目录…";

    void (^done)(NSArray *, NSError *) = ^(NSArray *list, NSError *err) {
        self->_loading = NO;
        [self->_refreshControl endRefreshing];
        if (!err && [list count] > 0) {
            self->_stations = list;
            NSString *label = (idx == 1) ? @"华语热门" : ((idx == 2) ? @"全球热门" : [NSString stringWithFormat:@"标签: %@", self->_selectedTag]);
            self->_statusHeader.text = [NSString stringWithFormat:@"%@ · %lu 个电台", label, (unsigned long)[list count]];
        } else {
            self->_stations = [RRStationStore sharedStore].seedStations;
            self->_statusHeader.text = @"目录暂不可达 · 已回退内置精选";
        }
        [self->_tableView reloadData];
    };

    RRRadioBrowserAPI *api = [RRRadioBrowserAPI sharedAPI];
    if (idx == 1) [api fetchChineseStationsWithLimit:30 offset:0 completion:done];
    else if (idx == 2) [api fetchTopStationsWithLimit:30 offset:0 completion:done];
    else [api fetchStationsByTag:_selectedTag limit:30 offset:0 completion:done];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[_stations count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"RRStationCell";
    RRStationCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[RRStationCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    RRStation *s = _stations[(NSUInteger)indexPath.row];
    BOOL fav = [[RRStationStore sharedStore] isFavorite:s];
    BOOL playing = ([RRAudioEngine sharedEngine].currentStation &&
                    [[[RRAudioEngine sharedEngine].currentStation normalizedURLKey] isEqualToString:[s normalizedURLKey]]);
    [cell configureWithStation:s rowIdx:indexPath.row isFavorite:fav isPlaying:playing];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    RRStation *s = _stations[(NSUInteger)indexPath.row];
    [[RRRadioBrowserAPI sharedAPI] reportClickForStationUUID:s.stationUUID];
    [[RRAudioEngine sharedEngine] playStation:s inPlaylist:_stations];
    [_tableView reloadData]; // immediate loading spinner on target row
}

@end
