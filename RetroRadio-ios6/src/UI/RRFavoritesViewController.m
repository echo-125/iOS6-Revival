#import "RRFavoritesViewController.h"
#import "RRTheme.h"
#import "RRStation.h"
#import "RRStationStore.h"
#import "RRHTTPClient.h"
#import "RRM3UParser.h"
#import "RRAudioEngine.h"
#import "RRStationCell.h"

@interface RRFavoritesViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate> {
    UISegmentedControl *_segment;
    UITableView *_tableView;
    UILabel *_emptyLabel;
    CGFloat _miniInset;
    NSInteger _activeAlertTag; // 1=add station, 2=import m3u
}
@end

@implementation RRFavoritesViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"收藏";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"收藏" image:[RRTheme tabIconNamed:@"favorites"] tag:1];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"我的电台";
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.view.backgroundColor = [RRTheme listBackgroundColor];

    self.navigationItem.leftBarButtonItem = self.editButtonItem;
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemAdd
                                                                                           target:self
                                                                                           action:@selector(onAddTapped)];

    UIView *segWrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 40)];
    segWrap.backgroundColor = [UIColor colorWithRed:0.20 green:0.23 blue:0.27 alpha:1.0];
    segWrap.opaque = YES;
    _segment = [[UISegmentedControl alloc] initWithItems:@[@"星标电台", @"最近收听"]];
    _segment.segmentedControlStyle = UISegmentedControlStyleBar;
    _segment.tintColor = [UIColor colorWithRed:0.32 green:0.36 blue:0.42 alpha:1.0];
    _segment.frame = CGRectMake(40, 5, 240, 30);
    _segment.selectedSegmentIndex = 0;
    [_segment addTarget:self action:@selector(reloadData) forControlEvents:UIControlEventValueChanged];
    [segWrap addSubview:_segment];
    [self.view addSubview:segWrap];

    _tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, 40, 320, self.view.bounds.size.height - 40) style:UITableViewStylePlain];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 56.0;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.backgroundColor = [RRTheme listBackgroundColor];
    [self.view addSubview:_tableView];

    _emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 140, 272, 60)];
    _emptyLabel.backgroundColor = [UIColor clearColor];
    _emptyLabel.opaque = NO;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.font = [UIFont systemFontOfSize:14.0];
    _emptyLabel.textColor = [RRTheme secondaryTextColor];
    _emptyLabel.text = @"暂无收藏电台\n点击右上角 + 添加或从播放页标星";
    [self.view addSubview:_emptyLabel];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadData) name:RRStationStoreDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadData) name:RRAudioEngineStationDidChangeNotification object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(reloadData) name:RRAudioEngineStateDidChangeNotification object:nil];

    [self setMiniPlayerInset:_miniInset];
    [self reloadData];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadData];
}

- (void)setMiniPlayerInset:(CGFloat)bottomInset {
    _miniInset = bottomInset;
    if (_tableView) {
        _tableView.contentInset = UIEdgeInsetsMake(0, 0, bottomInset, 0);
        _tableView.scrollIndicatorInsets = UIEdgeInsetsMake(0, 0, bottomInset, 0);
    }
}

- (void)setEditing:(BOOL)editing animated:(BOOL)animated {
    [super setEditing:editing animated:animated];
    [_tableView setEditing:editing animated:animated];
}

- (NSArray *)currentList {
    return (_segment.selectedSegmentIndex == 0)
        ? [RRStationStore sharedStore].favorites
        : [RRStationStore sharedStore].recents;
}

- (void)reloadData {
    NSArray *list = [self currentList];
    _emptyLabel.hidden = ([list count] > 0);
    _emptyLabel.text = (_segment.selectedSegmentIndex == 0)
        ? @"暂无收藏电台\n点击右上角 + 添加或从播放页标星"
        : @"暂无最近收听记录\n去「发现」页点播一个电台吧";
    [_tableView reloadData];
}

- (void)onAddTapped {
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"添加电台"
                                                       delegate:self
                                              cancelButtonTitle:@"取消"
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:@"手动添加流 URL", @"导入远程 .m3u/.pls 列表", nil];
    [sheet showFromTabBar:self.tabBarController.tabBar];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    if (buttonIndex == 0) {
        _activeAlertTag = 1;
        UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"添加电台 URL"
                                                     message:@"输入 http:// 或 https:// 音频流地址"
                                                    delegate:self
                                           cancelButtonTitle:@"取消"
                                           otherButtonTitles:@"添加", nil];
        av.alertViewStyle = UIAlertViewStylePlainTextInput;
        [av textFieldAtIndex:0].placeholder = @"http://example.com/stream.mp3";
        [av show];
    } else if (buttonIndex == 1) {
        _activeAlertTag = 2;
        UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"导入 M3U / PLS"
                                                     message:@"输入播放列表 URL"
                                                    delegate:self
                                           cancelButtonTitle:@"取消"
                                           otherButtonTitles:@"导入", nil];
        av.alertViewStyle = UIAlertViewStylePlainTextInput;
        [av textFieldAtIndex:0].placeholder = @"https://example.com/radio.m3u";
        [av show];
    }
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex != 1) return;
    NSString *input = [[alertView textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([input length] == 0) return;

    if (_activeAlertTag == 1) {
        RRStation *s = [RRStation stationWithName:@"自定义电台" url:input];
        if (s) [[RRStationStore sharedStore] addFavorite:s];
    } else if (_activeAlertTag == 2) {
        [[RRHTTPClient sharedClient] GETData:input timeout:12.0 completion:^(NSData *data, NSInteger statusCode, NSError *error) {
            if (error || !data || statusCode < 200 || statusCode >= 300) {
                [[[UIAlertView alloc] initWithTitle:@"导入失败" message:error.localizedDescription ?: @"无法获取播放列表" delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
                return;
            }
            NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            if (!text) text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
            NSArray *parsed = [RRM3UParser parseStationsFromPlaylist:text baseURL:input];
            NSInteger added = [[RRStationStore sharedStore] importStations:parsed intoFavorites:YES];
            NSString *msg = [NSString stringWithFormat:@"解析 %lu 条，新增 %ld 条收藏", (unsigned long)[parsed count], (long)added];
            [[[UIAlertView alloc] initWithTitle:@"导入完成" message:msg delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
        }];
    }
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView; (void)section;
    return (NSInteger)[[self currentList] count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"RRFavCell";
    RRStationCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[RRStationCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
    NSArray *list = [self currentList];
    RRStation *s = list[(NSUInteger)indexPath.row];
    BOOL fav = [[RRStationStore sharedStore] isFavorite:s];
    BOOL playing = ([RRAudioEngine sharedEngine].currentStation &&
                    [[[RRAudioEngine sharedEngine].currentStation normalizedURLKey] isEqualToString:[s normalizedURLKey]]);
    [cell configureWithStation:s rowIdx:indexPath.row isFavorite:fav isPlaying:playing];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSArray *list = [self currentList];
    if (indexPath.row < (NSInteger)[list count]) {
        [[RRAudioEngine sharedEngine] playStation:list[(NSUInteger)indexPath.row] inPlaylist:list];
    }
    [_tableView reloadData]; // immediate loading spinner on target row
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView; (void)indexPath;
    return (_segment.selectedSegmentIndex == 0);
}

- (void)tableView:(UITableView *)tableView moveRowAtIndexPath:(NSIndexPath *)src toIndexPath:(NSIndexPath *)dst {
    (void)tableView;
    if (_segment.selectedSegmentIndex == 0) {
        [[RRStationStore sharedStore] moveFavoriteFromIndex:(NSUInteger)src.row toIndex:(NSUInteger)dst.row];
    }
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)style forRowAtIndexPath:(NSIndexPath *)indexPath {
    (void)tableView;
    if (style == UITableViewCellEditingStyleDelete) {
        if (_segment.selectedSegmentIndex == 0) {
            NSArray *favs = [RRStationStore sharedStore].favorites;
            if (indexPath.row < (NSInteger)[favs count]) {
                [[RRStationStore sharedStore] removeFavorite:favs[(NSUInteger)indexPath.row]];
            }
        } else {
            [[RRStationStore sharedStore] removeRecentAtIndex:(NSUInteger)indexPath.row];
        }
    }
}

@end
