#import "PPMeViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPCookieStore.h"
#import "PPProfileAPI.h"
#import "PPPersonalAPI.h"
#import "PPImageView.h"
#import "PPImageCache.h"
#import "PPSettingsViewController.h"
#import "PPAccountManagerViewController.h"
#import "PPTVLoginViewController.h"
#import "PPCookieImportViewController.h"
#import "PPUserVideoListViewController.h"
#import "PPFavFolderViewController.h"

@implementation PPMeViewController {
    UITableView *_tableView;
    PPUserProfile *_profile;
    PPUnreadSummary *_unread;
    BOOL _requestInFlight;
    NSUInteger _profileGeneration;
    BOOL _accountDirty;
    NSString *_accountKey;
}

- (BOOL)showsLoggedOutState { return ![[PPCookieStore sharedStore] isLoggedIn]; }

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"我的";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStyleGrouped];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _tableView.contentInset = UIEdgeInsetsMake(0.0, 0.0, 49.0, 0.0);
    [self.view addSubview:_tableView];
    UILabel *footer = [PPTheme labelWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)
                                         font:[PPTheme fontOfSize:11.5]
                                        color:[PPTheme weakTextColor]];
    footer.textAlignment = NSTextAlignmentCenter;
    footer.text = @"PiliPlus-ios6 · 只读个人生态 · 专职前台看片终端";
    _tableView.tableFooterView = footer;
    [self rebuildProfileHeader];
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(pp_accountChanged:) name:PPAccountChangedNotification object:nil];
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    NSString *key = [[PPCookieStore sharedStore] activeAccountKey];
    if (![key isEqualToString:_accountKey]) { _accountKey = key; _accountDirty = YES; }
    if (_accountDirty) {
        _accountDirty = NO;
        _profile = nil;
        _unread = nil;
        _requestInFlight = NO;
        _profileGeneration += 1;
    }
    [self reloadAccountUI];
    if ([[PPCookieStore sharedStore] isLoggedIn]) [self refreshProfileAndUnread];
}

- (void)reloadAccountUI {
    [self rebuildProfileHeader];
    [_tableView reloadData];
}

- (void)refreshProfileAndUnread {
    if (_requestInFlight || ![[PPCookieStore sharedStore] isLoggedIn]) return;
    _requestInFlight = YES;
    _profileGeneration += 1;
    NSUInteger generation = _profileGeneration;
    __weak PPMeViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            PPUserProfile *profile = [[PPProfileAPI sharedAPI] fetchProfileWithError:NULL];
            PPUnreadSummary *unread = profile.isLogin ? [[PPPersonalAPI sharedAPI] unreadSummaryWithError:NULL] : nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                PPMeViewController *strongSelf = weakSelf;
                if (strongSelf == nil || generation != strongSelf->_profileGeneration) return;
                strongSelf->_requestInFlight = NO;
                strongSelf->_profile = profile;
                strongSelf->_unread = unread;
                if (profile != nil && profile.isLogin) {
                    [[PPCookieStore sharedStore] updateActiveIdentityName:profile.name face:profile.face];
                }
                [strongSelf reloadAccountUI];
            });
        }
    });
}

- (void)rebuildProfileHeader {
    PPCookieStore *store = [PPCookieStore sharedStore];
    CGFloat width = self.view.bounds.size.width > 0.0 ? self.view.bounds.size.width : 320.0;
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 104.0)];
    header.backgroundColor = [PPTheme pageBackground];
    // v1.2.0: 2 px theme-pink rule keeps brand identity without a nav bar.
    UIView *topRule = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, width, 2.0)];
    topRule.backgroundColor = [PPTheme pinkColor];
    [header addSubview:topRule];
    if (!store.isLoggedIn) {
        UILabel *title = [PPTheme labelWithFrame:CGRectMake(12.0, 16.0, width - 24.0, 22.0)
                                            font:[PPTheme boldFontOfSize:16.0]
                                           color:[PPTheme textColor]];
        title.text = @"未登录";
        [header addSubview:title];
        UILabel *hint = [PPTheme labelWithFrame:CGRectMake(12.0, 40.0, width - 24.0, 16.0)
                                           font:[PPTheme fontOfSize:11.0]
                                          color:[PPTheme weakTextColor]];
        hint.text = @"登录后可同步关注动态、历史与观看进度";
        [header addSubview:hint];
        UIButton *qr = [UIButton buttonWithType:UIButtonTypeCustom];
        qr.frame = CGRectMake(12.0, 64.0, 142.0, 32.0);
        qr.backgroundColor = [PPTheme pinkColor];
        qr.layer.cornerRadius = 6.0;
        qr.titleLabel.font = [PPTheme fontOfSize:12.5];
        [qr setTitle:@"TV 扫码登录" forState:UIControlStateNormal];
        [qr setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [qr addTarget:self action:@selector(openQRLogin) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:qr];
        UIButton *cookie = [UIButton buttonWithType:UIButtonTypeCustom];
        cookie.frame = CGRectMake(166.0, 64.0, width - 178.0, 32.0);
        cookie.backgroundColor = [PPTheme blueColor];
        cookie.layer.cornerRadius = 6.0;
        cookie.titleLabel.font = [PPTheme fontOfSize:12.5];
        [cookie setTitle:@"导入 Cookie 登录" forState:UIControlStateNormal];
        [cookie setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [cookie addTarget:self action:@selector(openCookieLogin) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:cookie];
    } else {
        PPImageView *avatar = [[PPImageView alloc] initWithFrame:CGRectMake(12.0, 22.0, 56.0, 56.0)];
        avatar.layer.cornerRadius = 28.0;
        avatar.layer.masksToBounds = YES;
        NSString *face = _profile.isLogin ? _profile.face : store.activeFace;
        [avatar setImageURLString:face width:96 height:96];
        [header addSubview:avatar];
        UILabel *name = [PPTheme labelWithFrame:CGRectMake(80.0, 20.0, width - 172.0, 22.0)
                                           font:[PPTheme boldFontOfSize:15.0]
                                          color:[PPTheme textColor]];
        NSString *displayName = _profile.isLogin ? _profile.name : store.activeName;
        if ([displayName length] == 0) displayName = [@"B站账号 " stringByAppendingString:store.activeUID ?: @""];
        name.text = displayName;
        [header addSubview:name];
        UILabel *info = [PPTheme labelWithFrame:CGRectMake(80.0, 46.0, width - 92.0, 32.0)
                                           font:[PPTheme fontOfSize:11.0]
                                          color:[PPTheme weakTextColor]];
        info.numberOfLines = 2;
        if (_profile != nil && _profile.isLogin) {
            info.text = [NSString stringWithFormat:@"等级 L%ld · 硬币 %lld · UID %lld", (long)_profile.level, _profile.coins, _profile.mid];
        } else if (_profile != nil) {
            info.text = [NSString stringWithFormat:@"登录可能已失效 · UID %@", store.activeUID ?: @"-"];
        } else {
            info.text = [NSString stringWithFormat:@"正在获取资料 · UID %@", store.activeUID ?: @"-"];
        }
        [header addSubview:info];
        UIButton *switchButton = [UIButton buttonWithType:UIButtonTypeCustom];
        switchButton.frame = CGRectMake(width - 88.0, 20.0, 76.0, 30.0);
        switchButton.backgroundColor = [PPTheme pinkColor];
        switchButton.layer.cornerRadius = 5.0;
        switchButton.titleLabel.font = [PPTheme fontOfSize:11.5];
        [switchButton setTitle:@"切换账号" forState:UIControlStateNormal];
        [switchButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [switchButton addTarget:self action:@selector(openAccounts) forControlEvents:UIControlEventTouchUpInside];
        [header addSubview:switchButton];
    }
    _tableView.tableHeaderView = header;
}

- (void)openQRLogin {
    [self.navigationController pushViewController:[[PPTVLoginViewController alloc] init] animated:YES];
}

- (void)openCookieLogin {
    [self.navigationController pushViewController:[[PPCookieImportViewController alloc] init] animated:YES];
}

- (void)openAccounts {
    [self.navigationController pushViewController:[[PPAccountManagerViewController alloc] init] animated:YES];
}

- (void)openSettings {
    [self.navigationController pushViewController:[[PPSettingsViewController alloc] init] animated:YES];
}

- (BOOL)loggedIn { return [[PPCookieStore sharedStore] isLoggedIn]; }

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return [self loggedIn] ? 3 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (![self loggedIn]) return 1;
    if (section == 0) return 1;
    if (section == 1) return 3;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    if (![self loggedIn]) return @"设置";
    if (section == 0) return @"未读通知汇总（只读）";
    if (section == 1) return @"个人内容（只读）";
    return @"设置";
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if ([self loggedIn] && indexPath.section == 0) {
        if (_unread == nil) return 36.0;
        if (_unread.replyCount == 0 && _unread.mentionCount == 0 && _unread.likeCount == 0 && _unread.systemCount == 0) return 36.0;
        return 40.0;
    }
    return 44.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPMenuCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.textLabel.textColor = [PPTheme textColor];
    cell.textLabel.numberOfLines = 1;
    cell.detailTextLabel.font = [PPTheme fontOfSize:11.0];
    cell.detailTextLabel.textColor = [PPTheme weakTextColor];
    cell.detailTextLabel.text = @"";
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleBlue;
    if (![self loggedIn]) {
        cell.textLabel.text = @"设置（排版 / CDN / 临时缓存）";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    if (indexPath.section == 0) {
        // v1.2.0: compact unread card - single line when all zero, 2x2 grid with pink
        // highlights when there is anything unread.
        [cell.contentView.subviews makeObjectsPerformSelector:@selector(removeFromSuperview)];
        cell.textLabel.text = @"";
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
        BOOL allZero = (_unread != nil && _unread.replyCount == 0 && _unread.mentionCount == 0 && _unread.likeCount == 0 && _unread.systemCount == 0);
        if (_unread == nil) {
            UILabel *loading = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 260.0, 36.0) font:[PPTheme fontOfSize:12.0] color:[PPTheme weakTextColor]];
            loading.text = @"正在获取未读通知...";
            [cell.contentView addSubview:loading];
            return cell;
        }
        if (allZero) {
            UILabel *none = [PPTheme labelWithFrame:CGRectMake(12.0, 0.0, 260.0, 36.0) font:[PPTheme fontOfSize:12.5] color:[PPTheme weakTextColor]];
            none.text = @"暂无未读通知";
            [cell.contentView addSubview:none];
            return cell;
        }
        NSArray *names = @[@"回复", @"@我", @"赞", @"系统"];
        NSArray *values = @[@(_unread.replyCount), @(_unread.mentionCount), @(_unread.likeCount), @(_unread.systemCount)];
        for (NSInteger i = 0; i < 4; i++) {
            long long v = [[values objectAtIndex:i] longLongValue];
            CGFloat cx = 12.0 + (CGFloat)(i % 2) * 150.0;
            CGFloat cy = (i < 2) ? 2.0 : 19.0;
            UILabel *item = [PPTheme labelWithFrame:CGRectMake(cx, cy, 140.0, 16.0) font:[PPTheme fontOfSize:12.0] color:[PPTheme secondaryTextColor]];
            item.text = [NSString stringWithFormat:@"%@ %lld", [names objectAtIndex:i], v];
            if (v > 0) item.textColor = [PPTheme pinkColor];
            [cell.contentView addSubview:item];
        }
        return cell;
    }
    if (indexPath.section == 1) {
        if (indexPath.row == 0) cell.textLabel.text = @"观看历史";
        else if (indexPath.row == 1) cell.textLabel.text = @"稍后再看";
        else cell.textLabel.text = @"我的收藏夹";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    cell.textLabel.text = @"设置（排版 / CDN / 临时缓存）";
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (![self loggedIn]) {
        [self openSettings];
        return;
    }
    if (indexPath.section == 0) return;
    if (indexPath.section == 1) {
        if (indexPath.row == 0) {
            [self.navigationController pushViewController:[[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindHistory folderID:0 folderTitle:@""] animated:YES];
        } else if (indexPath.row == 1) {
            [self.navigationController pushViewController:[[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindToView folderID:0 folderTitle:@""] animated:YES];
        } else {
            [self.navigationController pushViewController:[[PPFavFolderViewController alloc] init] animated:YES];
        }
        return;
    }
    [self openSettings];
}

- (void)didReceiveMemoryWarning {
    [super didReceiveMemoryWarning];
    [[PPImageCache sharedCache] clearMemoryCache];
}


- (void)pp_accountChanged:(NSNotification *)note {
    (void)note;
    _accountDirty = YES;
    _accountKey = [[PPCookieStore sharedStore] activeAccountKey];
    _profile = nil;
    _unread = nil;
    _requestInFlight = NO;
    _profileGeneration += 1;
    [self reloadAccountUI];
    if (self.view.window != nil) {
        _accountDirty = NO;
        if ([[PPCookieStore sharedStore] isLoggedIn]) [self refreshProfileAndUnread];
    }
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}
@end
