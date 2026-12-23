#import "PPSettingsViewController.h"
#import "PPTheme.h"
#import "PPPreferences.h"
#import "PPSleepTimer.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"
#import "PPNetworkClient.h"
#import "PPVideoAPI.h"
#import "LNKMediaStream.h"

@interface PPSettingsViewController () <UIActionSheetDelegate> {
    UITableView *_tableView;
    NSMutableDictionary *_layoutSwitches;
    UISwitch *_autoPlayNextSwitch;
    UISwitch *_autoResumeSwitch;
    UISwitch *_liveDoubleSwitch;
    UISwitch *_rememberChannelSwitch;
    UISwitch *_incognitoSwitch;
    UISwitch *_backgroundAudioSwitch;
    UILabel *_footerLabel;
    BOOL _speedTesting;
    BOOL _speedCancelled;
    LNKMediaStream *_speedStream;
    NSInteger _speedModeIndex;
    NSInteger _fastestMode;
    double _fastestTTFB;
    NSString *_speedSampleURL;
    NSMutableString *_speedSummary;
    UIActionSheet *_liveQualitySheet;
}
@end

@implementation PPSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"设置";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStyleGrouped];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    [self.view addSubview:_tableView];

    // v1.2.0: independent pink UISwitch per home sub-page + search results.
    _layoutSwitches = [[NSMutableDictionary alloc] init];
    for (NSInteger ch = PPLayoutChannelRecommend; ch < PPLayoutChannelCount; ch++) {
        UISwitch *sw = [[UISwitch alloc] init];
        sw.tag = ch;
        sw.onTintColor = [PPTheme pinkColor];
        [sw addTarget:self action:@selector(layoutSwitchChanged:) forControlEvents:UIControlEventValueChanged];
        [_layoutSwitches setObject:sw forKey:@(ch)];
    }
    _autoPlayNextSwitch = [[UISwitch alloc] init];
    [_autoPlayNextSwitch addTarget:self action:@selector(autoPlayNextChanged:) forControlEvents:UIControlEventValueChanged];
    _autoResumeSwitch = [[UISwitch alloc] init];
    [_autoResumeSwitch addTarget:self action:@selector(autoResumeChanged:) forControlEvents:UIControlEventValueChanged];
    // v1.4.0: independent live-list layout switch (factory default double column).
    _liveDoubleSwitch = [[UISwitch alloc] init];
    _liveDoubleSwitch.onTintColor = [PPTheme pinkColor];
    [_liveDoubleSwitch addTarget:self action:@selector(liveDoubleColumnChanged:) forControlEvents:UIControlEventValueChanged];
    // v1.2.0: theme-pink switches (iOS 6 native onTintColor) + readable value text.
    _autoPlayNextSwitch.onTintColor = [PPTheme pinkColor];
    _autoResumeSwitch.onTintColor = [PPTheme pinkColor];

    _rememberChannelSwitch = [[UISwitch alloc] init];
    _rememberChannelSwitch.onTintColor = [PPTheme pinkColor];
    [_rememberChannelSwitch addTarget:self action:@selector(rememberChannelChanged:) forControlEvents:UIControlEventValueChanged];
    _incognitoSwitch = [[UISwitch alloc] init];
    _incognitoSwitch.onTintColor = [PPTheme pinkColor];
    [_incognitoSwitch addTarget:self action:@selector(incognitoChanged:) forControlEvents:UIControlEventValueChanged];
    _backgroundAudioSwitch = [[UISwitch alloc] init];
    _backgroundAudioSwitch.onTintColor = [PPTheme pinkColor];
    [_backgroundAudioSwitch addTarget:self action:@selector(backgroundAudioChanged:) forControlEvents:UIControlEventValueChanged];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(sleepTimerChanged:)
                                                 name:PPSleepTimerDidChangeNotification
                                               object:nil];

    _footerLabel = [PPTheme labelWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme weakTextColor]];
    _footerLabel.textAlignment = NSTextAlignmentCenter;
    _footerLabel.text = @"临时缓存会在清空后重新积累；本应用不含离线下载。";
    _tableView.tableFooterView = _footerLabel;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    PPPreferences *p = [PPPreferences sharedPreferences];
    for (NSNumber *key in _layoutSwitches) {
        UISwitch *sw = [_layoutSwitches objectForKey:key];
        sw.on = [p isDoubleColumnForChannel:(PPLayoutChannel)[key integerValue]];
    }
    _autoPlayNextSwitch.on = p.autoPlayNext;
    _autoResumeSwitch.on = p.autoResume;
    _liveDoubleSwitch.on = p.liveDoubleColumn;
    _rememberChannelSwitch.on = p.rememberLastHomeChannel;
    _incognitoSwitch.on = p.incognitoMode;
    _backgroundAudioSwitch.on = p.backgroundAudioOnEnter;
    [_tableView reloadData];
}

- (void)rememberChannelChanged:(UISwitch *)sender { [PPPreferences sharedPreferences].rememberLastHomeChannel = sender.on; }
- (void)incognitoChanged:(UISwitch *)sender { [PPPreferences sharedPreferences].incognitoMode = sender.on; }
- (void)backgroundAudioChanged:(UISwitch *)sender { [PPPreferences sharedPreferences].backgroundAudioOnEnter = sender.on; }
- (void)sleepTimerChanged:(NSNotification *)note {
    (void)note;
    if (self.view.window == nil) return;
    NSIndexPath *path = [NSIndexPath indexPathForRow:4 inSection:5];
    UITableViewCell *cell = [_tableView cellForRowAtIndexPath:path];
    if (cell != nil) {
        cell.detailTextLabel.text = [[PPSleepTimer sharedTimer] formattedStatus];
    }
}

- (void)layoutSwitchChanged:(UISwitch *)sender {
    PPLayoutChannel channel = (PPLayoutChannel)sender.tag;
    [[PPPreferences sharedPreferences] setDoubleColumn:sender.on forChannel:channel];
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
}
- (void)autoPlayNextChanged:(UISwitch *)sender { [PPPreferences sharedPreferences].autoPlayNext = sender.on; }
- (void)autoResumeChanged:(UISwitch *)sender { [PPPreferences sharedPreferences].autoResume = sender.on; }
// v1.4.0: iOS 6 native action sheet (no UIAlertController).
- (void)showLiveQualityPicker {
    if (_liveQualitySheet != nil) return;
    PPPreferences *p = [PPPreferences sharedPreferences];
    NSArray *options = [PPPreferences liveQualityOptions];
    UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"直播默认画质\n（起播时若该档位不可用会自动就近降级）"
                                                       delegate:self
                                              cancelButtonTitle:nil
                                         destructiveButtonTitle:nil
                                              otherButtonTitles:nil];
    for (NSNumber *qn in options) {
        NSString *title = [PPPreferences displayNameForLiveQuality:[qn integerValue]];
        if ([qn integerValue] == p.liveDefaultQuality) title = [title stringByAppendingString:@"  ✓"];
        [sheet addButtonWithTitle:title];
    }
    [sheet addButtonWithTitle:@"取消"];
    sheet.cancelButtonIndex = [options count];
    _liveQualitySheet = sheet;
    [sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (actionSheet != _liveQualitySheet) return;
    _liveQualitySheet = nil;
    NSArray *options = [PPPreferences liveQualityOptions];
    if (buttonIndex < 0 || buttonIndex >= (NSInteger)[options count]) return;
    NSInteger qn = [[options objectAtIndex:buttonIndex] integerValue];
    [PPPreferences sharedPreferences].liveDefaultQuality = qn;
    [_tableView reloadData];
}

- (void)actionSheet:(UIActionSheet *)actionSheet didDismissWithButtonIndex:(NSInteger)buttonIndex {
    if (actionSheet == _liveQualitySheet) _liveQualitySheet = nil;
}

- (void)liveDoubleColumnChanged:(UISwitch *)sender {
    [PPPreferences sharedPreferences].liveDoubleColumn = sender.on;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
}

- (NSString *)sizeStringForBytes:(unsigned long long)bytes {
    return [NSString stringWithFormat:@"%.2f MB", (double)bytes / (1024.0 * 1024.0)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 7; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 6;   // 分辨率/连播/续播/取流路线/双击快进/直播默认画质
    if (section == 1) return (NSInteger)PPLayoutChannelCount + 1;   // 推荐/热门/排行/每周必看/搜索结果 + 直播
    if (section == 2) return (NSInteger)[[PPPreferences orderedCDNModes] count];
    if (section == 3) return 2;
    if (section == 4) return 6;
    if (section == 5) return 5;   // 启动页/记住频道/无痕/后台听视频/定时关闭
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"播放";
        case 1: return @"首页与搜索排版";
        case 2: return @"视频 CDN 节点（手动偏好）";
        case 3: return @"缓存上限（修改后立即淘汰）";
        case 4: return @"临时缓存与历史";
        case 5: return @"通用与隐私";
        default: return @"关于";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 2) return @"手动节点仅改写 upos-* 主机；Akamai 与 mcdn 始终保持原始 Host。";
    if (section == 1) return @"每个子页面独立设置：开启为双列宫格，关闭为单列列表。";
    if (section == 3) return @"出厂默认：图片 128 MB、视频 256 MB；超限按 LRU 自动淘汰。";
    if (section == 5) return @"后台听视频仅对点播生效，直播切后台仍会自动停流；无痕模式仅跳过服务端心跳与历史记录上报。";
    return nil;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPSettingsCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:identifier];
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.accessoryView = nil;
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.textLabel.textColor = [PPTheme textColor];
    cell.detailTextLabel.font = [PPTheme fontOfSize:13.0];
    cell.detailTextLabel.textColor = [PPTheme valueTextColor];
    cell.detailTextLabel.text = @"";
    PPPreferences *p = [PPPreferences sharedPreferences];
    if (indexPath.section == 0) {
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"视频默认分辨率";
            cell.detailTextLabel.text = (p.defaultQuality == 16) ? @"360P" : @"720P";
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"开启自动连播";
            cell.accessoryView = _autoPlayNextSwitch;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"开启自动续播";
            cell.accessoryView = _autoResumeSwitch;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"首选取流路线";
            cell.detailTextLabel.text = (p.routePreference == 2) ? @"Web 优先" : (p.routePreference == 1 ? @"TV 优先" : @"自动（TV 优先）");
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"双击快进/快退";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld s", (long)p.doubleTapSeekSeconds];
        } else {
            // v1.4.0: live default quality (0 = lowest available, recommended).
            cell.textLabel.text = @"直播默认画质";
            cell.detailTextLabel.text = [PPPreferences displayNameForLiveQuality:p.liveDefaultQuality];
        }
    } else if (indexPath.section == 1) {
        if (indexPath.row >= (NSInteger)PPLayoutChannelCount) {
            cell.textLabel.text = @"直播 双列宫格";
            _liveDoubleSwitch.on = p.liveDoubleColumn;
            cell.accessoryView = _liveDoubleSwitch;
        } else {
            PPLayoutChannel channel = (PPLayoutChannel)indexPath.row;
            cell.textLabel.text = [NSString stringWithFormat:@"%@ 双列宫格", [PPPreferences displayNameForLayoutChannel:channel]];
            UISwitch *sw = [_layoutSwitches objectForKey:@(channel)];
            if (sw != nil) {
                sw.on = [p isDoubleColumnForChannel:channel];
                sw.onTintColor = [PPTheme pinkColor];
                cell.accessoryView = sw;
            }
        }
    } else if (indexPath.section == 2) {
        NSInteger mode = [[[PPPreferences orderedCDNModes] objectAtIndex:indexPath.row] integerValue];
        cell.textLabel.text = [PPPreferences displayNameForCDNMode:(PPCDNMode)mode];
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (mode == (NSInteger)p.cdnMode) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
            cell.textLabel.textColor = [PPTheme pinkColor];
        }
    } else if (indexPath.section == 3) {
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"图片磁盘缓存上限";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld MB（现 %.1f MB）", (long)p.imageCacheLimitMB, (double)[[PPImageCache sharedCache] currentDiskUsageBytes] / (1024.0 * 1024.0)];
        } else {
            cell.textLabel.text = @"视频加速缓存上限";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld MB（现 %.1f MB）", (long)p.videoCacheLimitMB, (double)[[PPVideoAccelCache sharedCache] currentDiskUsageBytes] / (1024.0 * 1024.0)];
        }
    } else if (indexPath.section == 4) {
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"图片临时缓存（点按清空）";
            cell.detailTextLabel.text = [self sizeStringForBytes:[[PPImageCache sharedCache] currentDiskUsageBytes]];
            cell.textLabel.textColor = [PPTheme blueColor];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"视频加速缓存（点按清空）";
            cell.detailTextLabel.text = [self sizeStringForBytes:[[PPVideoAccelCache sharedCache] currentDiskUsageBytes]];
            cell.textLabel.textColor = [PPTheme blueColor];
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"一键清空全部临时缓存";
            cell.textLabel.textColor = [PPTheme pinkColor];
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"清空搜索历史";
            cell.textLabel.textColor = [PPTheme blueColor];
        } else if (indexPath.row == 4) {
            cell.textLabel.text = @"CDN 节点测速（1MB/节点，顺序）";
            cell.detailTextLabel.text = _speedTesting ? @"测速中…（点按取消）" : @"点按开始";
            cell.textLabel.textColor = [PPTheme blueColor];
        } else {
            cell.textLabel.text = @"应用最快节点";
            cell.textLabel.textColor = [PPTheme blueColor];
            cell.detailTextLabel.text = (_fastestMode >= 0) ? [PPPreferences displayNameForCDNMode:(PPCDNMode)_fastestMode] : @"请先测速";
        }
    } else if (indexPath.section == 5) {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"默认启动页";
            cell.detailTextLabel.text = [PPPreferences displayNameForStartupTab:p.defaultStartupTab];
            cell.selectionStyle = UITableViewCellSelectionStyleGray;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"记住首页上次频道";
            _rememberChannelSwitch.on = p.rememberLastHomeChannel;
            cell.accessoryView = _rememberChannelSwitch;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"无痕观看（不上报历史）";
            _incognitoSwitch.on = p.incognitoMode;
            cell.accessoryView = _incognitoSwitch;
        } else if (indexPath.row == 3) {
            cell.textLabel.text = @"后台自动听视频（点播）";
            _backgroundAudioSwitch.on = p.backgroundAudioOnEnter;
            cell.accessoryView = _backgroundAudioSwitch;
        } else {
            cell.textLabel.text = @"定时关闭 App";
            cell.detailTextLabel.text = [[PPSleepTimer sharedTimer] formattedStatus];
            cell.textLabel.textColor = [[PPSleepTimer sharedTimer] isActive] ? [PPTheme pinkColor] : [PPTheme textColor];
            cell.selectionStyle = UITableViewCellSelectionStyleGray;
        }
    } else {
        NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"-";
        cell.textLabel.text = [NSString stringWithFormat:@"PiliPlus-ios6  v%@", version];
        cell.detailTextLabel.text = @"Objective-C · armv7 · iOS 6.1.3";
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PPPreferences *p = [PPPreferences sharedPreferences];
    if (indexPath.section == 0) {
        if (indexPath.row == 0) {
            p.defaultQuality = (p.defaultQuality == 64) ? 16 : 64;
        } else if (indexPath.row == 3) {
            p.routePreference = (p.routePreference + 1) % 3;
        } else if (indexPath.row == 4) {
            NSArray *secs = @[@5, @10, @15, @20];
            NSUInteger idx = 1;
            for (NSUInteger i = 0; i < [secs count]; i++) if (p.doubleTapSeekSeconds == [[secs objectAtIndex:i] integerValue]) { idx = i; break; }
            p.doubleTapSeekSeconds = [[secs objectAtIndex:(idx + 1) % [secs count]] integerValue];
        } else if (indexPath.row == 5) {
            [self showLiveQualityPicker];
        }
    } else if (indexPath.section == 2) {
        NSInteger mode = [[[PPPreferences orderedCDNModes] objectAtIndex:indexPath.row] integerValue];
        p.cdnMode = (PPCDNMode)mode;
    } else if (indexPath.section == 3) {
        if (indexPath.row == 0) {
            NSArray *limits = @[@32, @64, @128, @256];
            NSUInteger idx = 2;
            for (NSUInteger i = 0; i < [limits count]; i++) if (p.imageCacheLimitMB == [[limits objectAtIndex:i] integerValue]) { idx = i; break; }
            NSInteger next = [[limits objectAtIndex:(idx + 1) % [limits count]] integerValue];
            p.imageCacheLimitMB = next;
            [[PPImageCache sharedCache] setMaxDiskBytes:(unsigned long long)next * 1024ULL * 1024ULL];
            _footerLabel.text = [NSString stringWithFormat:@"图片缓存上限已设为 %ld MB", (long)next];
        } else {
            NSArray *limits = @[@64, @128, @256, @512];
            NSUInteger idx = 2;
            for (NSUInteger i = 0; i < [limits count]; i++) if (p.videoCacheLimitMB == [[limits objectAtIndex:i] integerValue]) { idx = i; break; }
            NSInteger next = [[limits objectAtIndex:(idx + 1) % [limits count]] integerValue];
            p.videoCacheLimitMB = next;
            [[PPVideoAccelCache sharedCache] setMaxDiskBytes:(unsigned long long)next * 1024ULL * 1024ULL];
            _footerLabel.text = [NSString stringWithFormat:@"视频缓存上限已设为 %ld MB", (long)next];
        }
    } else if (indexPath.section == 4) {
        PPImageCache *imageCache = [PPImageCache sharedCache];
        PPVideoAccelCache *videoCache = [PPVideoAccelCache sharedCache];
        if (indexPath.row == 0) {
            [imageCache clearMemoryCache];
            [imageCache clearDiskCache];
            _footerLabel.text = @"图片临时缓存已清空";
        } else if (indexPath.row == 1) {
            [videoCache clearAllCache];
            _footerLabel.text = @"视频加速缓存已清空";
        } else if (indexPath.row == 2) {
            [imageCache clearMemoryCache];
            [imageCache clearDiskCache];
            [videoCache clearAllCache];
            _footerLabel.text = @"图片与视频临时缓存已全部清空";
        } else if (indexPath.row == 3) {
            [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"PPSearchHistory"];
            [[NSUserDefaults standardUserDefaults] synchronize];
            _footerLabel.text = @"搜索历史已清空";
        } else if (indexPath.row == 4) {
            [self startOrCancelCDNSpeedTest];
        } else {
            [self applyFastestCDN];
        }
    } else if (indexPath.section == 5) {
        if (indexPath.row == 0) {
            p.defaultStartupTab = (p.defaultStartupTab + 1) % 4;
            _footerLabel.text = [NSString stringWithFormat:@"下次启动默认进入：%@", [PPPreferences displayNameForStartupTab:p.defaultStartupTab]];
        } else if (indexPath.row == 4) {
            [[PPSleepTimer sharedTimer] presentPickerFromView:self.view allowEndOfVideo:YES];
        }
    }
    [tableView reloadData];
}


- (void)startOrCancelCDNSpeedTest {
    if (_speedTesting) {
        _speedCancelled = YES;
        _speedTesting = NO;
        [_speedStream cancel];
        _speedStream = nil;
        _footerLabel.text = @"CDN 测速已取消";
        [_tableView reloadData];
        return;
    }
    _speedTesting = YES; _speedCancelled = NO; _speedModeIndex = 0; _fastestMode = -1; _fastestTTFB = 1.0e9;
    _speedSummary = [NSMutableString string];
    _footerLabel.text = @"正在获取测速样本…";
    __weak PPSettingsViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSString *bvid = @"BV16EmUz3EH1";
            PPVideoViewInfo *view = [[PPVideoAPI sharedAPI] viewInfoForBVID:bvid error:NULL];
            PPVideoPlayRouteResult *pick = nil;
            if (view != nil) {
                long long cid = view.cid;
                if ([view.pages count] > 0) cid = [(PPVideoPageInfo *)[view.pages objectAtIndex:0] cid];
                NSArray *routes = [[PPVideoAPI sharedAPI] probePlayUrlsWithAid:view.aid bvid:bvid cid:cid qn:64 error:NULL];
                for (PPVideoPlayRouteResult *r in routes) if ([r.routeName isEqualToString:@"C"] && [[PPVideoAPI class] isPlayableRoute:r]) { pick = r; break; }
                if (pick == nil) for (PPVideoPlayRouteResult *r in routes) if ([[PPVideoAPI class] isPlayableRoute:r]) { pick = r; break; }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                PPSettingsViewController *ss = weakSelf; if (ss == nil) return;
                if (!ss->_speedTesting || ss->_speedCancelled) return;
                if (pick == nil || [pick.candidateURLs count] == 0) {
                    ss->_speedTesting = NO; ss->_footerLabel.text = @"无法获取 CDN 测速样本"; [ss->_tableView reloadData]; return;
                }
                ss->_speedSampleURL = [pick.candidateURLs objectAtIndex:0];
                [ss runNextCDNSpeedMode];
            });
        }
    });
}

- (void)runNextCDNSpeedMode {
    if (!_speedTesting || _speedCancelled) return;
    NSArray *modes = [PPPreferences orderedCDNModes];
    if (_speedModeIndex >= (NSInteger)[modes count]) {
        _speedTesting = NO;
        if (_fastestMode >= 0) {
            _footerLabel.text = [NSString stringWithFormat:@"测速完成，最快：%@ (TTFB %.0fms)", [PPPreferences displayNameForCDNMode:(PPCDNMode)_fastestMode], _fastestTTFB];
        } else {
            _footerLabel.text = @"测速完成：全部节点失败";
        }
        [_tableView reloadData];
        return;
    }
    NSInteger mode = [[modes objectAtIndex:_speedModeIndex] integerValue];
    NSString *name = [PPPreferences displayNameForCDNMode:(PPCDNMode)mode];
    NSString *url = [PPPreferences applyCDNPreferenceToURLString:_speedSampleURL mode:(PPCDNMode)mode];
    _footerLabel.text = [NSString stringWithFormat:@"测速中：%@ …", name];
    __weak PPSettingsViewController *weakSelf = self;
    _speedStream = [[PPNetworkClient sharedClient] speedTestURL:url
                                                        maxBytes:1024 * 1024
                                                  connectTimeout:3.0
                                                         timeout:7.0
                                                      completion:^(NSInteger status, double ttfb, double mbps, long long bytes, NSError *error) {
        // Runs on the LNK consumer (background) thread: hop to main before UIKit.
        dispatch_async(dispatch_get_main_queue(), ^{
            PPSettingsViewController *strongSelf = weakSelf;
            if (strongSelf == nil) return;
            if (!strongSelf->_speedTesting || strongSelf->_speedCancelled) return;
            if (error == nil && bytes > 0 && ttfb >= 0.0) {
                [strongSelf->_speedSummary appendFormat:@"%@ TTFB %.0fms %.2fMB/s\n", name, ttfb, mbps];
                if (ttfb < strongSelf->_fastestTTFB) { strongSelf->_fastestTTFB = ttfb; strongSelf->_fastestMode = mode; }
            } else {
                [strongSelf->_speedSummary appendFormat:@"%@ 失败\n", name];
            }
            strongSelf->_speedModeIndex += 1;
            strongSelf->_footerLabel.text = [strongSelf->_speedSummary copy];
            [strongSelf->_tableView reloadData];
            [strongSelf runNextCDNSpeedMode];
        });
                                                      }];
}

- (void)applyFastestCDN {
    if (_fastestMode < 0) { _footerLabel.text = @"请先完成 CDN 测速"; return; }
    [PPPreferences sharedPreferences].cdnMode = (PPCDNMode)_fastestMode;
    _footerLabel.text = [NSString stringWithFormat:@"已应用最快节点：%@", [PPPreferences displayNameForCDNMode:(PPCDNMode)_fastestMode]];
    [_tableView reloadData];
}


- (void)cancelCDNSpeedTestIfNeeded {
    _speedCancelled = YES;
    _speedTesting = NO;
    LNKMediaStream *s = _speedStream;
    _speedStream = nil;
    [s cancel];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    BOOL popping = self.isMovingFromParentViewController ||
                   ![self.navigationController.viewControllers containsObject:self];
    if (popping) {
        [self cancelCDNSpeedTestIfNeeded];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    [self cancelCDNSpeedTestIfNeeded];
}
@end
