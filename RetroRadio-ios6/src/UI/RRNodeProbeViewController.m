#import "RRNodeProbeViewController.h"
#import "RRTheme.h"
#import "RRRadioBrowserAPI.h"
#import "RRStationStore.h"
#import "RRStation.h"
#import "RRPreferences.h"
#import "RRImageCache.h"
#import "RRLogger.h"

@interface RRNodeCell : UITableViewCell
- (void)configureWithResult:(NSDictionary *)result active:(BOOL)active probing:(BOOL)probing;
@end

@implementation RRNodeCell {
    UIImageView *_ledView;
    UILabel *_hostLabel;
    UILabel *_detailLabel;
    UILabel *_latencyLabel;
    UIView *_barsWrap;
    NSMutableArray *_bars;
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.opaque = YES;
        self.contentView.opaque = YES;
        self.selectionStyle = UITableViewCellSelectionStyleBlue;
        _ledView = [[UIImageView alloc] initWithFrame:CGRectMake(12, 16, 12, 12)];
        [self.contentView addSubview:_ledView];
        _hostLabel = [[UILabel alloc] initWithFrame:CGRectMake(32, 5, 206, 20)];
        _hostLabel.font = [UIFont boldSystemFontOfSize:14.0];
        _hostLabel.textColor = [RRTheme primaryTextColor];
        _hostLabel.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_hostLabel];
        _detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(32, 25, 206, 14)];
        _detailLabel.font = [UIFont systemFontOfSize:10.5];
        _detailLabel.textColor = [RRTheme secondaryTextColor];
        _detailLabel.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_detailLabel];
        _latencyLabel = [[UILabel alloc] initWithFrame:CGRectMake(232, 8, 66, 18)];
        _latencyLabel.font = [RRTheme monoFontOfSize:11.5 bold:YES];
        _latencyLabel.textColor = [RRTheme amberGlowColor];
        _latencyLabel.textAlignment = NSTextAlignmentRight;
        _latencyLabel.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_latencyLabel];
        _barsWrap = [[UIView alloc] initWithFrame:CGRectMake(232, 29, 62, 9)];
        _barsWrap.backgroundColor = [UIColor clearColor];
        [self.contentView addSubview:_barsWrap];
        _bars = [NSMutableArray array];
        for (NSUInteger i = 0; i < 5; i++) {
            UIView *b = [[UIView alloc] initWithFrame:CGRectMake(i * 11.5, 9 - (i + 1) * 1.7, 8, (i + 1) * 1.7)];
            b.opaque = YES;
            b.backgroundColor = [UIColor colorWithRed:0.72 green:0.74 blue:0.78 alpha:1.0];
            [_barsWrap addSubview:b];
            [_bars addObject:b];
        }
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    // iOS 6 grouped UITableViewCell contentView is 300pt wide (not 320pt).
    CGFloat w = self.contentView.bounds.size.width;
    CGFloat rightInset = 12.0;
    CGFloat rightColumnX = w - 68.0 - rightInset;
    _ledView.frame = CGRectMake(12, 16, 12, 12);
    _hostLabel.frame = CGRectMake(32, 5, MAX(40.0, rightColumnX - 38.0), 20);
    _detailLabel.frame = CGRectMake(32, 25, MAX(40.0, w - 32.0 - rightInset), 14);
    _latencyLabel.frame = CGRectMake(rightColumnX, 7, 68.0, 18);
    _barsWrap.frame = CGRectMake(rightColumnX, 29, 68.0, 9);
    for (NSUInteger i = 0; i < [_bars count]; i++) {
        UIView *b = _bars[i];
        CGFloat bh = 3.0 + (CGFloat)i * 1.6;
        b.frame = CGRectMake(i * 12.0, 9.0 - bh, 9.0, bh);
    }
}

- (void)configureWithResult:(NSDictionary *)result active:(BOOL)active probing:(BOOL)probing {
    NSString *url = result[@"url"] ?: @"";
    NSString *host = [[NSURL URLWithString:url] host] ?: url;
    BOOL ok = [result[@"ok"] boolValue];
    long long ms = [result[@"latencyMs"] longLongValue];
    _hostLabel.text = host;
    _hostLabel.textColor = active ? [RRTheme accentBlueColor] : [RRTheme primaryTextColor];
    if (probing) {
        _detailLabel.text = @"正在测速…";
        _latencyLabel.text = @"--";
        _ledView.image = [RRTheme ledImageForState:1];
    } else if (ok) {
        _detailLabel.text = active ? @"✓ 当前活跃节点 · 点击重新测速" : @"点击切换为活跃节点";
        _latencyLabel.text = [NSString stringWithFormat:@"%lldms", ms];
        _latencyLabel.textColor = (ms <= 400) ? [RRTheme amberGlowColor] : [UIColor colorWithRed:0.95 green:0.72 blue:0.30 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:0];
    } else {
        _detailLabel.text = @"不可达 · 自动故障转移备选";
        _latencyLabel.text = @"FAIL";
        _latencyLabel.textColor = [UIColor colorWithRed:0.86 green:0.26 blue:0.22 alpha:1.0];
        _ledView.image = [RRTheme ledImageForState:2];
    }
    NSInteger level = 0;
    if (!probing && ok) {
        if (ms <= 150) level = 5;
        else if (ms <= 350) level = 4;
        else if (ms <= 700) level = 3;
        else if (ms <= 1500) level = 2;
        else level = 1;
    }
    for (NSUInteger i = 0; i < [_bars count]; i++) {
        UIView *b = _bars[i];
        b.backgroundColor = (i < (NSUInteger)level)
            ? [UIColor colorWithRed:0.20 green:0.72 blue:0.35 alpha:1.0]
            : [UIColor colorWithRed:0.72 green:0.74 blue:0.78 alpha:1.0];
    }
    self.accessoryType = UITableViewCellAccessoryNone;
}
@end

@interface RRNodeProbeViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate> {
    UITableView *_tableView;
    NSArray *_results;
    BOOL _probing;
    NSString *_statusText;
}
@end

@implementation RRNodeProbeViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"节点测速";
        self.hidesBottomBarWhenPushed = YES;
        _results = @[];
        _probing = NO;
        _statusText = @"Radio Browser 目录节点 · 并发测速";
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [RRTheme listBackgroundColor];
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"返回"
                                                                           style:UIBarButtonItemStyleBordered
                                                                          target:self
                                                                          action:@selector(onBack)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"测速"
                                                                            style:UIBarButtonItemStyleBordered
                                                                           target:self
                                                                           action:@selector(onProbeAll)];

    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
    header.backgroundColor = [UIColor colorWithRed:0.89 green:0.91 blue:0.94 alpha:1.0];
    header.opaque = YES;
    UIImageView *led = [[UIImageView alloc] initWithFrame:CGRectMake(12, 15, 12, 12)];
    led.image = [RRTheme ledImageForState:1];
    [header addSubview:led];
    UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(30, 10, 280, 22)];
    status.tag = 91;
    status.font = [UIFont systemFontOfSize:11.5];
    status.textColor = [RRTheme secondaryTextColor];
    status.backgroundColor = [UIColor clearColor];
    status.text = _statusText;
    [header addSubview:status];

    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 50.0;
    _tableView.tableHeaderView = header;
    _tableView.contentInset = UIEdgeInsetsMake(0, 0, 46.0, 0);
    _tableView.scrollIndicatorInsets = _tableView.contentInset;
    UIView *pin = [[UIView alloc] initWithFrame:_tableView.bounds];
    pin.backgroundColor = [RRTheme groupedPinstripeBackgroundColor];
    _tableView.backgroundView = pin;
    [self.view addSubview:_tableView];

    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 64)];
    footer.backgroundColor = [UIColor clearColor];
    UIButton *autoBtn = [UIButton buttonWithType:UIButtonTypeRoundedRect];
    autoBtn.frame = CGRectMake(20, 10, 280, 40);
    [autoBtn setTitle:@"自动选择最快节点" forState:UIControlStateNormal];
    [autoBtn addTarget:self action:@selector(onAutoFastest) forControlEvents:UIControlEventTouchUpInside];
    [footer addSubview:autoBtn];
    _tableView.tableFooterView = footer;

    [self startDiscoveryAndProbe];
}

- (BOOL)isProbing { return _probing; }

- (void)onBack {
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)updateStatus:(NSString *)text {
    _statusText = text;
    UILabel *status = (UILabel *)[_tableView.tableHeaderView viewWithTag:91];
    if (status) status.text = text;
}

- (void)startDiscoveryAndProbe {
    _probing = YES;
    NSArray *seed = [[RRRadioBrowserAPI sharedAPI] candidateNodes];
    NSMutableArray *placeholders = [NSMutableArray array];
    for (NSString *n in seed) [placeholders addObject:@{@"url": n, @"ok": @NO, @"latencyMs": @(-1)}];
    _results = [placeholders copy];
    [self updateStatus:@"正在发现 Radio Browser 节点…"];
    [_tableView reloadData];
    __weak RRNodeProbeViewController *weakSelf = self;
    [[RRRadioBrowserAPI sharedAPI] discoverNodesWithCompletion:^(NSArray *nodes) {
        RRNodeProbeViewController *ss = weakSelf;
        if (!ss) return;
        [ss probeWithNodes:nodes];
    }];
}

- (void)onProbeAll {
    [self probeWithNodes:[[RRRadioBrowserAPI sharedAPI] candidateNodes]];
}

- (void)probeWithNodes:(NSArray *)nodes {
    _probing = YES;
    NSMutableArray *placeholders = [NSMutableArray array];
    for (NSString *n in nodes) [placeholders addObject:@{@"url": n, @"ok": @NO, @"latencyMs": @(-1)}];
    _results = [placeholders copy];
    [self updateStatus:[NSString stringWithFormat:@"并发测速 %lu 个节点…", (unsigned long)[nodes count]]];
    [_tableView reloadData];
    __weak RRNodeProbeViewController *weakSelf = self;
    [[RRRadioBrowserAPI sharedAPI] probeNodes:nodes completion:^(NSArray *results) {
        RRNodeProbeViewController *ss = weakSelf;
        if (!ss) return;
        ss->_results = results;
        ss->_probing = NO;
        NSUInteger okCount = 0;
        long long best = -1;
        for (NSDictionary *r in results) {
            if ([r[@"ok"] boolValue]) {
                okCount++;
                long long ms = [r[@"latencyMs"] longLongValue];
                if (best < 0 || ms < best) best = ms;
            }
        }
        [ss updateStatus:[NSString stringWithFormat:@"可用 %lu/%lu · 最快 %lldms",
            (unsigned long)okCount, (unsigned long)[results count], best]];
        [ss->_tableView reloadData];
    }];
}

- (void)onAutoFastest {
    NSString *active = [RRRadioBrowserAPI sharedAPI].activeNode;
    for (NSDictionary *r in _results) {
        if ([r[@"ok"] boolValue]) {
            NSString *node = r[@"url"];
            if (![node isEqualToString:active]) {
                [[RRRadioBrowserAPI sharedAPI] selectNode:node];
                [[RRLogger sharedLogger] logFormat:@"node probe auto-selected %@ (%lldms)", node, [r[@"latencyMs"] longLongValue]];
            }
            [[[UIAlertView alloc] initWithTitle:@"已选择最快节点"
                                        message:[NSString stringWithFormat:@"%@ · %lldms", [[NSURL URLWithString:node] host], [r[@"latencyMs"] longLongValue]]
                                       delegate:nil
                              cancelButtonTitle:@"好"
                              otherButtonTitles:nil] show];
            [_tableView reloadData];
            return;
        }
    }
    [[[UIAlertView alloc] initWithTitle:@"暂无可用节点" message:@"请检查网络后重新测速" delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) return @"Radio Browser 节点";
    if (section == 1) return @"中文内置目录";
    return @"自定义订阅";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) return (NSInteger)[_results count];
    if (section == 1) return 2;
    return 1;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == 0) {
        static NSString *cid = @"RRNodeCell";
        RRNodeCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
        if (!cell) cell = [[RRNodeCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
        NSDictionary *r = _results[(NSUInteger)indexPath.row];
        BOOL active = [r[@"url"] isEqualToString:[RRRadioBrowserAPI sharedAPI].activeNode];
        [cell configureWithResult:r active:active probing:_probing];
        return cell;
    }
    static NSString *cid = @"RRNodeInfoCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
    cell.textLabel.font = [UIFont boldSystemFontOfSize:14.0];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12.5];
    cell.detailTextLabel.textColor = [RRTheme secondaryTextColor];
    RRStationStore *store = [RRStationStore sharedStore];
    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"中文精选电台";
            NSUInteger cn = 0;
            NSMutableSet *provinces = [NSMutableSet set];
            for (RRStation *s in store.seedStations) if ([s.province length] > 0) cn++;
            for (RRStation *s in store.chineseCatalog) if ([s.province length] > 0) [provinces addObject:s.province];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个 · 覆盖 %lu 省市", (unsigned long)cn, (unsigned long)[provinces count]];
        } else {
            cell.textLabel.text = @"中文分类目录";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个 · %lu 分类",
                (unsigned long)[store.chineseCatalog count], (unsigned long)[store.chineseCategories count]];
        }
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = @"M3U 订阅导入";
        cell.detailTextLabel.text = [NSString stringWithFormat:@"%lu 个频道", (unsigned long)[store.importedM3UStations count]];
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (_probing || indexPath.row >= (NSInteger)[_results count]) return;
        NSDictionary *r = _results[(NSUInteger)indexPath.row];
        NSString *node = r[@"url"];
        [[RRRadioBrowserAPI sharedAPI] selectNode:node];
        [[RRLogger sharedLogger] logFormat:@"node probe selected %@ (ok=%@ %lldms)", node, r[@"ok"], [r[@"latencyMs"] longLongValue]];
        [self updateStatus:[NSString stringWithFormat:@"已切换活跃节点 · %@", [[NSURL URLWithString:node] host] ?: node]];
        [_tableView reloadData];
        return;
    }
    if (indexPath.section == 1) {
        [self.navigationController popViewControllerAnimated:YES];
        return;
    }
    UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"自定义 M3U 订阅"
                                                message:@"输入 M3U / M3U8 列表 URL"
                                               delegate:self
                                      cancelButtonTitle:@"取消"
                                      otherButtonTitles:@"导入", nil];
    av.alertViewStyle = UIAlertViewStylePlainTextInput;
    [av textFieldAtIndex:0].text = [RRPreferences sharedPreferences].customM3UURL ?: @"";
    [av show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex != 1) return;
    NSString *txt = [[alertView textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [RRPreferences sharedPreferences].customM3UURL = txt ?: @"";
    [[RRPreferences sharedPreferences] saveToDisk];
    NSInteger count = [[RRStationStore sharedStore] refreshCustomM3UImport];
    [self updateStatus:[NSString stringWithFormat:@"已导入 %ld 个订阅频道", (long)count]];
    [_tableView reloadData];
}

@end