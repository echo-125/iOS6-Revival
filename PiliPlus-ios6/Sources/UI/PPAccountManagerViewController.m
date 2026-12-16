#import "PPAccountManagerViewController.h"
#import <QuartzCore/QuartzCore.h>
#import "PPTheme.h"
#import "PPCookieStore.h"
#import "PPTVLoginViewController.h"
#import "PPCookieImportViewController.h"

@implementation PPAccountManagerViewController {
    UITableView *_tableView;
    NSArray *_summaries;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"账号管理";
    self.view.backgroundColor = [PPTheme groupBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStyleGrouped];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 74.0)];
    header.backgroundColor = [UIColor clearColor];
    CGFloat buttonWidth = (bounds.size.width - 30.0) / 2.0;
    UIButton *qr = [UIButton buttonWithType:UIButtonTypeCustom];
    qr.frame = CGRectMake(10.0, 12.0, buttonWidth, 40.0);
    qr.backgroundColor = [PPTheme pinkColor];
    qr.layer.cornerRadius = 6.0;
    qr.titleLabel.font = [PPTheme fontOfSize:13.0];
    [qr setTitle:@"TV 扫码登录" forState:UIControlStateNormal];
    [qr setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [qr addTarget:self action:@selector(openQRLogin) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:qr];
    UIButton *cookie = [UIButton buttonWithType:UIButtonTypeCustom];
    cookie.frame = CGRectMake(20.0 + buttonWidth, 12.0, buttonWidth, 40.0);
    cookie.backgroundColor = [PPTheme blueColor];
    cookie.layer.cornerRadius = 6.0;
    cookie.titleLabel.font = [PPTheme fontOfSize:13.0];
    [cookie setTitle:@"导入 Cookie 登录" forState:UIControlStateNormal];
    [cookie setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [cookie addTarget:self action:@selector(openCookieLogin) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:cookie];
    _tableView.tableHeaderView = header;
    [self reloadAccounts];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    [self reloadAccounts];
}

- (void)reloadAccounts {
    _summaries = [[PPCookieStore sharedStore] accountSummaries];
    [_tableView reloadData];
}

- (void)openQRLogin {
    [self.navigationController pushViewController:[[PPTVLoginViewController alloc] init] animated:YES];
}

- (void)openCookieLogin {
    [self.navigationController pushViewController:[[PPCookieImportViewController alloc] init] animated:YES];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 2; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 0) return [_summaries count] > 0 ? (NSInteger)[_summaries count] : 1;
    return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == 0 ? @"已保存账号（左滑可删除，点按切换）" : @"匿名态";
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    if (section == 0) return @"每个账号的 Cookie、access_token 与 refresh_token 独立保存；切换账号时图片域名始终不携带 Cookie。";
    return @"匿名模式使用独立访客 Cookie，不会显示或使用任何已登录账号的凭据。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPAccountCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.detailTextLabel.font = [PPTheme fontOfSize:11.0];
    cell.detailTextLabel.textColor = [PPTheme weakTextColor];
    cell.accessoryType = UITableViewCellAccessoryNone;
    cell.selectionStyle = UITableViewCellSelectionStyleGray;
    PPCookieStore *store = [PPCookieStore sharedStore];
    if (indexPath.section == 0) {
        if ([_summaries count] == 0) {
            cell.textLabel.text = @"暂无已保存账号";
            cell.detailTextLabel.text = @"点击上方按钮进行 TV 扫码或导入 Cookie";
            cell.selectionStyle = UITableViewCellSelectionStyleNone;
            return cell;
        }
        NSDictionary *account = [_summaries objectAtIndex:indexPath.row];
        NSString *uid = [account objectForKey:@"uid"];
        NSString *name = [account objectForKey:@"name"];
        cell.textLabel.text = [name length] > 0 ? name : [@"账号 " stringByAppendingString:uid];
        cell.detailTextLabel.text = [@"UID " stringByAppendingString:uid];
        cell.accessoryType = [store.activeUID isEqualToString:uid] ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
        cell.textLabel.textColor = [store.activeUID isEqualToString:uid] ? [PPTheme pinkColor] : [PPTheme textColor];
    } else {
        cell.textLabel.text = @"切换到匿名模式";
        cell.detailTextLabel.text = @"保留已保存账号，仅退出当前登录态";
        cell.accessoryType = store.isLoggedIn ? UITableViewCellAccessoryNone : UITableViewCellAccessoryCheckmark;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.section == 0) {
        if (indexPath.row >= (NSInteger)[_summaries count]) return;
        NSString *uid = [[_summaries objectAtIndex:indexPath.row] objectForKey:@"uid"];
        [[PPCookieStore sharedStore] switchToAccountWithUID:uid];
        [self reloadAccounts];
    } else {
        [[PPCookieStore sharedStore] switchToAnonymous];
        [self reloadAccounts];
    }
}

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
    return (indexPath.section == 0 && indexPath.row < (NSInteger)[_summaries count]);
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
    return UITableViewCellEditingStyleDelete;
}

- (void)tableView:(UITableView *)tableView commitEditingStyle:(UITableViewCellEditingStyle)editingStyle forRowAtIndexPath:(NSIndexPath *)indexPath {
    if (editingStyle != UITableViewCellEditingStyleDelete || indexPath.section != 0) return;
    if (indexPath.row >= (NSInteger)[_summaries count]) return;
    NSString *uid = [[_summaries objectAtIndex:indexPath.row] objectForKey:@"uid"];
    [[PPCookieStore sharedStore] removeAccountWithUID:uid];
    [self reloadAccounts];
}

@end
