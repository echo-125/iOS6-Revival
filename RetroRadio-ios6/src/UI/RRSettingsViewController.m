#import "RRSettingsViewController.h"
#import "RRTheme.h"
#import "RRPreferences.h"
#import "RRRadioBrowserAPI.h"
#import "RRHTTPClient.h"
#import "RRImageCache.h"
#import "RRAudioEngine.h"
#import "RRLogger.h"
#import "RRNodeProbeViewController.h"
#import "RRStationStore.h"

@interface RRSettingsViewController () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate, UIAlertViewDelegate> {
    UITableView *_tableView;
    CGFloat _miniInset;
    NSString *_probeSummary;
}
@end

@implementation RRSettingsViewController

- (instancetype)init {
    self = [super init];
    if (self) {
        self.title = @"设置";
        self.tabBarItem = [[UITabBarItem alloc] initWithTitle:@"设置" image:[RRTheme tabIconNamed:@"settings"] tag:3];
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"设置";
    [self.navigationController.navigationBar setBackgroundImage:[RRTheme navBarBackgroundImage] forBarMetrics:UIBarMetricsDefault];
    self.navigationController.navigationBar.barStyle = UIBarStyleBlack;

    _tableView = [[UITableView alloc] initWithFrame:self.view.bounds style:UITableViewStyleGrouped];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 44.0;
    UIView *pinstripe = [[UIView alloc] initWithFrame:self.view.bounds];
    pinstripe.backgroundColor = [RRTheme groupedPinstripeBackgroundColor];
    _tableView.backgroundView = pinstripe;
    [self.view addSubview:_tableView];

    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refreshTable) name:RRAudioEngineSleepTimerDidChangeNotification object:nil];
    [self setMiniPlayerInset:_miniInset];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [_tableView reloadData];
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

- (void)refreshTable {
    [_tableView reloadData];
}

#pragma mark - Table DataSource

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    (void)tableView;
    return 3;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) return @"定时停播";
    if (section == 1) return @"数据源与网络";
    return @"缓存与诊断";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    (void)tableView;
    if (section == 0) return 1;
    if (section == 1) return 4;
    return 3;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *cid = @"RRSettingsCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:cid];
    cell.accessoryView = nil;
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleBlue;
    cell.detailTextLabel.textColor = [RRTheme secondaryTextColor];
    cell.textLabel.font = [UIFont boldSystemFontOfSize:14.0];
    cell.detailTextLabel.font = [UIFont systemFontOfSize:13.0];

    if (indexPath.section == 0) {
        cell.textLabel.text = @"定时停播";
        NSInteger rem = [RRAudioEngine sharedEngine].sleepTimerRemainingSeconds;
        cell.detailTextLabel.text = (rem > 0)
            ? [NSString stringWithFormat:@"%ld:%02ld", (long)(rem / 60), (long)(rem % 60)]
            : @"关闭";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else if (indexPath.section == 1) {
        RRPreferences *prefs = [RRPreferences sharedPreferences];
        if (indexPath.row == 0) {
            cell.textLabel.text = @"活跃节点";
            NSString *host = [[NSURL URLWithString:[RRRadioBrowserAPI sharedAPI].activeNode] host] ?: @"de1";
            cell.detailTextLabel.text = _probeSummary ? [NSString stringWithFormat:@"%@ (%@)", host, _probeSummary] : host;
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"仅显示已验证电台";
            cell.detailTextLabel.text = nil;
            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
            sw.on = prefs.verifiedOnly;
            [sw addTarget:self action:@selector(onVerifiedSwitch:) forControlEvents:UIControlEventValueChanged];
            cell.accessoryView = sw;
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else if (indexPath.row == 2) {
            cell.textLabel.text = @"HTTPS 中继";
            cell.detailTextLabel.text = [[RRHTTPClient sharedClient] isTLSEnabled] ? @"OpenSSL 3.5 静态" : @"未启用";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.textLabel.text = @"自定义 M3U URL";
            cell.detailTextLabel.text = ([prefs.customM3UURL length] > 0)
                ? [NSString stringWithFormat:@"已导入 %lu 个", (unsigned long)[RRStationStore sharedStore].importedM3UStations.count]
                : @"未设置";
            cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        }
    } else {
        if (indexPath.row == 0) {
            cell.textLabel.text = @"清理台标缓存";
            unsigned long long bytes = [[RRImageCache sharedCache] diskCacheBytes];
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.1f KB", (double)bytes / 1024.0];
        } else if (indexPath.row == 1) {
            cell.textLabel.text = @"当前内存 RSS";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"%.2f MB", RRMegabytesRSS()];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        } else {
            cell.textLabel.text = @"版本";
            NSString *ver = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"] ?: @"0.4.0";
            cell.detailTextLabel.text = [NSString stringWithFormat:@"v%@ (iOS 6 armv7)", ver];
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
        }
    }
    return cell;
}

- (void)onVerifiedSwitch:(UISwitch *)sw {
    [RRPreferences sharedPreferences].verifiedOnly = sw.on;
    [[RRPreferences sharedPreferences] saveToDisk];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"定时停播"
                                                           delegate:self
                                                  cancelButtonTitle:@"取消"
                                             destructiveButtonTitle:@"关闭定时"
                                                  otherButtonTitles:@"15 分钟", @"30 分钟", @"45 分钟", @"60 分钟", nil];
        [sheet showFromTabBar:self.tabBarController.tabBar];
    } else if (indexPath.section == 1 && indexPath.row == 0) {
        RRNodeProbeViewController *probe = [[RRNodeProbeViewController alloc] init];
        [self.navigationController pushViewController:probe animated:YES];
    } else if (indexPath.section == 1 && indexPath.row == 3) {
        UIAlertView *av = [[UIAlertView alloc] initWithTitle:@"自定义 M3U 订阅"
                                                     message:@"保存常用 M3U URL"
                                                    delegate:self
                                           cancelButtonTitle:@"取消"
                                           otherButtonTitles:@"保存", nil];
        av.alertViewStyle = UIAlertViewStylePlainTextInput;
        [av textFieldAtIndex:0].text = [RRPreferences sharedPreferences].customM3UURL ?: @"";
        [av show];
    } else if (indexPath.section == 2 && indexPath.row == 0) {
        [[RRImageCache sharedCache] clearDiskCache];
        [_tableView reloadData];
        [[[UIAlertView alloc] initWithTitle:@"已清理" message:@"台标内存与磁盘缓存已清空" delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil] show];
    }
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
    (void)actionSheet;
    if (buttonIndex == 0) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:0];
    else if (buttonIndex == 1) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:15];
    else if (buttonIndex == 2) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:30];
    else if (buttonIndex == 3) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:45];
    else if (buttonIndex == 4) [[RRAudioEngine sharedEngine] setSleepTimerMinutes:60];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex {
    if (buttonIndex == 1) {
        NSString *txt = [[alertView textFieldAtIndex:0].text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        [RRPreferences sharedPreferences].customM3UURL = txt ?: @"";
        [[RRPreferences sharedPreferences] saveToDisk];
        NSInteger n = [[RRStationStore sharedStore] refreshCustomM3UImport];
        [[RRLogger sharedLogger] logFormat:@"custom M3U URL saved, imported %ld stations", (long)n];
        [_tableView reloadData];
    }
}

@end
