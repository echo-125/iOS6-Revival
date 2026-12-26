#import "RRSearchViewController.h"
#import "RRTheme.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRRadioBrowserAPI.h"
#import "RRAudioEngine.h"
#import "RRStationCell.h"

static const NSInteger kRRSearchPageSize = 30;

@interface RRSearchViewController () <UISearchBarDelegate, UITableViewDataSource, UITableViewDelegate> {
    UISearchBar *_searchBar;
    UITableView *_tableView;
    UILabel *_stateLabel;
    UIButton *_loadMoreBtn;
    NSMutableArray *_results;
    NSTimer *_debounceTimer;
    NSString *_activeQuery;
    NSInteger _offset;
    BOOL _hasMore;
    BOOL _loading;
    CGFloat _miniInset;
}
@end

@implementation RRSearchViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"搜索";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"搜索" image:[RRTheme tabIconNamed:@"search"] tag:3];
        _results = [NSMutableArray array];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"搜索电台";
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.view.backgroundColor = [RRTheme listBackgroundColor];

    _searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    _searchBar.barStyle = UIBarStyleBlack;
    _searchBar.placeholder = @"台名 / 标签 (jazz/news) / 国家 (CN/US)";
    _searchBar.delegate = self;
    for (UIView *sub in _searchBar.subviews) {
        if ([sub isKindOfClass:[UITextField class]]) {
            ((UITextField *)sub).enablesReturnKeyAutomatically = NO;
        }
    }
    [self.view addSubview:_searchBar];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 44, 320, self.view.bounds.size.height - 44) style:UITableViewStylePlain];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 56.0;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundColor = [RRTheme listBackgroundColor];
    [self.view addSubview:_tableView];

    _stateLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 130, 272, 60)];
    _stateLabel.backgroundColor = [UIColor clearColor];
    _stateLabel.opaque = NO;
    _stateLabel.numberOfLines = 2;
    _stateLabel.textAlignment = NSTextAlignmentCenter;
    _stateLabel.font = [UIFont systemFontOfSize:13.5];
    _stateLabel.textColor = [RRTheme secondaryTextColor];
    _stateLabel.text = @"输入关键词搜索 45,000+ 全球电台\n支持台名、标签或两位国家码（如 CN）";
    [self.view addSubview:_stateLabel];

    _loadMoreBtn = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    _loadMoreBtn.frame = CGRectMake(0, 0, 320, 44);
    [_loadMoreBtn setTitle:@"加载更多" forState:UIControlStateNormal];
    [_loadMoreBtn addTarget:self action:@selector(loadNextPage) forControlEvents:UIControlEventTouchUpInside];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadRows) name:RRAudioEngineStationDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadRows) name:RRAudioEngineStateDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadRows) name:RRStationStoreDidChangeNotification object:nil];

    [self setMiniPlayerInset:_miniInset];
}

- (void)dealloc {
    [_debounceTimer invalidate];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setMiniPlayerInset:(CGFloat)bottomInset {
    _miniInset = bottomInset;
    if (_tableView) {
        _tableView.contentInset = UIEdgeInsetsMake(0, 0, bottomInset, 0);
        _tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, bottomInset, 0);
    }
}

- (void)reloadRows {
    [_tableView reloadData];
}

#pragma mark - SearchBar

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    (void)searchBar; (void)searchText;
    [_debounceTimer invalidate];
    _debounceTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self selector:@selector(onDebounceFire) userInfo:nil repeats:NO];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [_debounceTimer invalidate];
    [searchBar resignFirstResponder];
    [self performSearchQuery:searchBar.text reset:YES];
}

- (void)onDebounceFire {
    [self performSearchQuery:_searchBar.text reset:YES];
}

- (void)loadNextPage {
    if (_hasMore && !_loading) {
        [self performSearchQuery:_activeQuery reset:NO];
    }
}

- (NSArray *)localSearchResultsForQuery:(NSString *)q {
    NSMutableArray *pool = [NSMutableArray array];
    RRStationStore *store = [RRStationStore sharedStore];
    [pool addObjectsFromArray:store.seedStations];
    [pool addObjectsFromArray:store.chineseCatalog];
    NSString *needle = [q lowercaseString];
    NSMutableArray *out = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];
    for (RRStation *s in pool) {
        NSString *hay = [[NSString stringWithFormat:@"%@ %@ %@ %@ %@",
            s.name ?: @"", s.tags ?: @"", s.countryCode ?: @"", s.country ?: @"", s.category ?: @""] lowercaseString];
        if ([hay rangeOfString:needle].location == NSNotFound) continue;
        NSString *key = [s normalizedURLKey];
        if ([seen containsObject:key]) continue;
        [seen addObject:key];
        [out addObject:s];
        if ([out count] >= 30) break;
    }
    return out;
}

- (void)performSearchQuery:(NSString *)raw reset:(BOOL)reset {
    NSString *q = [(raw ?: @"") stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([q length] == 0) {
        [_results removeAllObjects];
        _hasMore = NO;
        _tableView.tableFooterView = nil;
        _stateLabel.hidden = NO;
        _stateLabel.text = @"输入关键词搜索 45,000+ 全球电台\n支持台名、标签或两位国家码（如 CN）";
        [_tableView reloadData];
        return;
    }
    if (reset) {
        _activeQuery = [q copy];
        _offset = 0;
        [_results removeAllObjects];
        _tableView.tableFooterView = nil;
        [_tableView reloadData];
    }
    _loading = YES;
    // Instant local hits from bundled catalog (zero network latency), then merge online results.
    if ([_results count] == 0) {
        NSArray *localNow = [self localSearchResultsForQuery:q];
        if ([localNow count] > 0) {
            [_results addObjectsFromArray:localNow];
            [_tableView reloadData];
        }
    }
    _stateLabel.hidden = ([_results count] > 0);
    _stateLabel.text = @"正在搜索…";

    NSString *country = nil, *tag = nil, *nameQuery = q;
    if ([q length] == 2 && [[q uppercaseString] isEqualToString:q] &&
        [[NSSet setWithArray:@[@"CN", @"US", @"UK", @"GB", @"JP", @"DE", @"FR", @"IT", @"CH", @"TW", @"HK"]] containsObject:q]) {
        country = q;
        nameQuery = nil;
    } else if ([[NSSet setWithArray:@[@"jazz", @"news", @"classical", @"rock", @"pop", @"ambient", @"lofi", @"oldies"]] containsObject:[q lowercaseString]]) {
        tag = [q lowercaseString];
        nameQuery = nil;
    }

    [[RRRadioBrowserAPI sharedAPI] searchStationsWithQuery:nameQuery
                                                   country:country
                                                       tag:tag
                                                    offset:_offset
                                                     limit:kRRSearchPageSize
                                                completion:^(NSArray *stations, NSError *error) {
        self->_loading = NO;
        if (error) {
            NSArray *local = [self localSearchResultsForQuery:q];
            if ([local count] > 0 && [self->_results count] == 0) {
                [self->_results addObjectsFromArray:local];
                self->_hasMore = NO;
                self->_tableView.tableFooterView = nil;
                self->_stateLabel.hidden = YES;
                [self->_tableView reloadData];
            } else if ([self->_results count] == 0) {
                self->_stateLabel.hidden = NO;
                self->_stateLabel.text = @"搜索失败，请检查网络后重试";
            }
            return;
        }
        if ([stations count] == 0 && [self->_results count] == 0) {
            NSArray *local = [self localSearchResultsForQuery:q];
            if ([local count] > 0) {
                [self->_results addObjectsFromArray:local];
                self->_hasMore = NO;
                self->_tableView.tableFooterView = nil;
                self->_stateLabel.hidden = YES;
                [self->_tableView reloadData];
                return;
            }
        }
        if ([stations count] > 0) {
            NSMutableSet *existing = [NSMutableSet set];
            for (RRStation *r in self->_results) [existing addObject:[r normalizedURLKey]];
            for (RRStation *s in stations) {
                if (![existing containsObject:[s normalizedURLKey]]) {
                    [self->_results addObject:s];
                    [existing addObject:[s normalizedURLKey]];
                }
            }
            self->_offset += (NSInteger)[stations count];
        }
        self->_hasMore = ([stations count] >= kRRSearchPageSize);
        self->_tableView.tableFooterView = self->_hasMore ? self->_loadMoreBtn : nil;
        self->_stateLabel.hidden = ([self->_results count] > 0);
        if ([self->_results count] == 0) {
            self->_stateLabel.text = @"未找到匹配电台";
        }
        [self->_tableView reloadData];
    }];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[_results count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"RRSearchCell";
    RRStationCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[RRStationCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    RRStation *s = _results[(NSUInteger)indexPath.row];
    BOOL fav = [[RRStationStore sharedStore] isFavorite:s];
    BOOL playing = ([RRAudioEngine sharedEngine].currentStation &&
                    [[[RRAudioEngine sharedEngine].currentStation normalizedURLKey] isEqualToString:[s normalizedURLKey]]);
    [cell configureWithStation:s rowIdx:indexPath.row isFavorite:fav isPlaying:playing];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [_searchBar resignFirstResponder];
    RRStation *s = _results[(NSUInteger)indexPath.row];
    [[RRRadioBrowserAPI sharedAPI] reportClickForStationUUID:s.stationUUID];
    [[RRAudioEngine sharedEngine] playStation:s inPlaylist:_results];
    [_tableView reloadData]; // immediate loading spinner on target row
}

@end
