#import "PPSettingsViewController.h"
#import "PPTheme.h"
#import "PPPreferences.h"
#import "PPImageCache.h"
#import "PPVideoAccelCache.h"

@interface PPSettingsViewController () {
    UITableView *_tableView;
    UISwitch *_layoutSwitch;
    UILabel *_footerLabel;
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
    [self.view addSubview:_tableView];
    _layoutSwitch = [[UISwitch alloc] init];
    _layoutSwitch.on = [[PPPreferences sharedPreferences] doubleColumn];
    [_layoutSwitch addTarget:self action:@selector(layoutSwitchChanged:) forControlEvents:UIControlEventValueChanged];
    _footerLabel = [PPTheme labelWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)
                                     font:[PPTheme fontOfSize:11.5]
                                    color:[PPTheme weakTextColor]];
    _footerLabel.textAlignment = NSTextAlignmentCenter;
    _footerLabel.text = @"临时缓存会在清空后重新积累；本应用不含离线下载。";
    _tableView.tableFooterView = _footerLabel;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    _layoutSwitch.on = [[PPPreferences sharedPreferences] doubleColumn];
    [_tableView reloadData];
}

- (void)layoutSwitchChanged:(UISwitch *)sender {
    [PPPreferences sharedPreferences].doubleColumn = sender.on;
    [[NSNotificationCenter defaultCenter] postNotificationName:@"PPLayoutPreferenceChangedNotification" object:nil];
}

- (NSString *)sizeStringForBytes:(unsigned long long)bytes {
    return [NSString stringWithFormat:@"%.2f MB", (double)bytes / (1024.0 * 1024.0)];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 4; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return 1;
    if (section == 1) return (NSInteger)[[PPPreferences orderedCDNModes] count];
    if (section == 2) return 3;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    switch (section) {
        case 0: return @"首页与搜索排版";
        case 1: return @"视频 CDN 节点（手动偏好）";
        case 2: return @"临时缓存";
        default: return @"关于";
    }
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 1) return @"手动节点仅改写 upos-* 主机；Akamai 与 mcdn 始终保持原始 Host。";
    if (section == 2) return @"图片临时缓存上限 32 MB，视频加速缓存上限 64 MB（有界 LRU）。点按对应行可清空。";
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
    cell.detailTextLabel.font = [PPTheme fontOfSize:11.5];
    cell.detailTextLabel.textColor = [PPTheme weakTextColor];
    cell.detailTextLabel.text = @"";
    if (indexPath.section == 0) {
        cell.textLabel.text = @"双列宫格（关闭为单列）";
        cell.accessoryView = _layoutSwitch;
    } else if (indexPath.section == 1) {
        NSInteger mode = [[[PPPreferences orderedCDNModes] objectAtIndex:indexPath.row] integerValue];
        cell.textLabel.text = [PPPreferences displayNameForCDNMode:(PPCDNMode)mode];
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (mode == (NSInteger)[PPPreferences sharedPreferences].cdnMode) {
            cell.accessoryType = UITableViewCellAccessoryCheckmark;
            cell.textLabel.textColor = [PPTheme pinkColor];
        } else {
            cell.textLabel.textColor = [PPTheme textColor];
        }
    } else if (indexPath.section == 2) {
        cell.selectionStyle = UITableViewCellSelectionStyleGray;
        if (indexPath.row == 0) {
            cell.textLabel.text = @"图片临时缓存（点按清空）";
            cell.detailTextLabel.text = [self sizeStringForBytes:[[PPImageCache sharedCache] currentDiskUsageBytes]];
            cell.textLabel.textColor = [PPTheme blueColor];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"视频加速缓存（点按清空）";
            cell.detailTextLabel.text = [self sizeStringForBytes:[[PPVideoAccelCache sharedCache] currentDiskUsageBytes]];
            cell.textLabel.textColor = [PPTheme blueColor];
        } else {
            cell.textLabel.text = @"一键清空全部临时缓存";
            cell.textLabel.textColor = [PPTheme pinkColor];
            cell.textLabel.textAlignment = NSTextAlignmentCenter;
        }
    } else {
        NSString *version = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"-";
        cell.textLabel.text = [NSString stringWithFormat:@"PiliPlus-ios6  v%@", version];
        cell.detailTextLabel.text = @"Objective-C · armv7 · iOS 6.1.3";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 1) {
        NSInteger mode = [[[PPPreferences orderedCDNModes] objectAtIndex:indexPath.row] integerValue];
        [PPPreferences sharedPreferences].cdnMode = (PPCDNMode)mode;
        [tableView reloadData];
        _footerLabel.text = [NSString stringWithFormat:@"CDN 偏好：%@", [PPPreferences displayNameForCDNMode:(PPCDNMode)mode]];
    } else if (indexPath.section == 2) {
        PPImageCache *imageCache = [PPImageCache sharedCache];
        PPVideoAccelCache *videoCache = [PPVideoAccelCache sharedCache];
        if (indexPath.row == 0) {
            [imageCache clearMemoryCache];
            [imageCache clearDiskCache];
            _footerLabel.text = @"图片临时缓存已清空";
        } else if (indexPath.row == 1) {
            [videoCache clearAllCache];
            _footerLabel.text = @"视频加速缓存已清空";
        } else {
            [imageCache clearMemoryCache];
            [imageCache clearDiskCache];
            [videoCache clearAllCache];
            _footerLabel.text = @"图片与视频临时缓存已全部清空";
        }
        [tableView reloadData];
    }
}

@end
