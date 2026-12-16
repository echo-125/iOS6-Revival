#import "PPMeViewController.h"
#import "PPTheme.h"
#import "PPSettingsViewController.h"

@interface PPMeViewController () <UITableViewDataSource, UITableViewDelegate> {
    UITableView *_tableView;
}
@end

@implementation PPMeViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"我的";
    self.view.backgroundColor = [PPTheme groupBackground];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"设置" style:UIBarButtonItemStyleBordered target:self action:@selector(openSettings)];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStyleGrouped];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.backgroundColor = [PPTheme groupBackground];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    UILabel *footer = [PPTheme labelWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)
                                         font:[PPTheme fontOfSize:11.5]
                                        color:[PPTheme weakTextColor]];
    footer.textAlignment = NSTextAlignmentCenter;
    footer.text = @"PiliPlus-ios6 · 原生 iOS 6 客户端";
    _tableView.tableFooterView = footer;
}

- (void)openSettings {
    PPSettingsViewController *settings = [[PPSettingsViewController alloc] init];
    [self.navigationController pushViewController:settings animated:YES];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section { return 2; }
- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section { return @"个人中心"; }

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPSimpleMeCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.detailTextLabel.font = [PPTheme fontOfSize:11.0];
    if (indexPath.row == 0) {
        cell.textLabel.text = @"设置";
        cell.detailTextLabel.text = @"单/双列排版 · 视频 CDN 节点 · 临时缓存";
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    } else {
        cell.textLabel.text = @"账号、动态、历史与云端续播";
        cell.detailTextLabel.text = @"在下一阶段提供";
        cell.accessoryType = UITableViewCellAccessoryNone;
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (indexPath.row == 0) [self openSettings];
}

@end
