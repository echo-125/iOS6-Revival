#import "PPFavFolderViewController.h"
#import "PPTheme.h"
#import "PPLoadingOverlayView.h"
#import "PPStateFooterView.h"
#import "PPPersonalAPI.h"
#import "PPCookieStore.h"
#import "PPUserVideoListViewController.h"

@implementation PPFavFolderViewController {
    UITableView *_tableView;
    UILabel *_emptyLabel;
    PPLoadingOverlayView *_loadingOverlay;
    PPStateFooterView *_stateFooter;
    NSMutableArray *_folders;
    BOOL _loading;
    BOOL _didAppear;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"我的收藏夹";
    self.hidesBottomBarWhenPushed = YES;
    self.view.backgroundColor = [PPTheme pageBackground];
    CGRect bounds = self.view.bounds;
    _tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
    _tableView.dataSource = self;
    _tableView.delegate = self;
    _tableView.rowHeight = 60.0;
    _tableView.backgroundColor = [PPTheme pageBackground];
    _tableView.separatorColor = [PPTheme separatorColor];
    _tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    [self.view addSubview:_tableView];
    _folders = [[NSMutableArray alloc] init];
    _emptyLabel = [PPTheme labelWithFrame:CGRectMake(16.0, 70.0, bounds.size.width - 32.0, 44.0)
                                     font:[PPTheme fontOfSize:13.0]
                                    color:[PPTheme weakTextColor]];
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.numberOfLines = 2;
    _emptyLabel.text = @"正在加载...";
    [self.view addSubview:_emptyLabel];
    _stateFooter = [[PPStateFooterView alloc] initWithFrame:CGRectMake(0.0, 0.0, bounds.size.width, 44.0)];
    __weak PPFavFolderViewController *footerSelf = self;
    _stateFooter.onRetry = ^{ [footerSelf loadFolders]; };
    _tableView.tableFooterView = _stateFooter;
    _loadingOverlay = [[PPLoadingOverlayView alloc] initWithFrame:CGRectZero];
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (!_didAppear) {
        _didAppear = YES;
        [self loadFolders];
    }
}

- (void)loadFolders {
    if (_loading) return;
    PPCookieStore *store = [PPCookieStore sharedStore];
    if (!store.isLoggedIn) {
        _emptyLabel.text = @"请先登录账号后查看收藏夹";
        _emptyLabel.hidden = NO;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        return;
    }
    NSString *uid = store.activeUID;
    long long mid = [uid longLongValue];
    if (mid <= 0) {
        _emptyLabel.text = @"当前账号缺少 UID，无法读取收藏夹";
        _emptyLabel.hidden = NO;
        [_loadingOverlay hide];
        [_stateFooter setState:PPStateFooterIdle text:@""];
        return;
    }
    _loading = YES;
    _emptyLabel.hidden = YES;
    [_loadingOverlay showWithText:@"正在加载收藏夹..." inView:self.view];
    [_stateFooter setState:PPStateFooterIdle text:@""];
    __weak PPFavFolderViewController *weakSelf = self;
    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
        @autoreleasepool {
            NSArray *folders = [[PPPersonalAPI sharedAPI] favFoldersWithMid:mid error:NULL];
            dispatch_async(dispatch_get_main_queue(), ^{
                PPFavFolderViewController *strongSelf = weakSelf;
                if (strongSelf == nil) return;
                strongSelf->_loading = NO;
                [strongSelf->_folders setArray:folders ?: @[]];
                strongSelf->_emptyLabel.hidden = ([strongSelf->_folders count] > 0);
                [strongSelf->_loadingOverlay hide];
                if ([strongSelf->_folders count] == 0) {
                    strongSelf->_emptyLabel.text = @"暂无收藏夹或加载失败";
                    [strongSelf->_stateFooter setState:PPStateFooterFailed text:@"暂无收藏夹或加载失败，点击重试"];
                } else {
                    [strongSelf->_stateFooter setState:PPStateFooterNoMore text:@"没有更多了"];
                }
                [strongSelf->_tableView reloadData];
            });
        }
    });
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)[_folders count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"PPFavFolderCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (cell == nil) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    PPFavFolderItem *folder = [_folders objectAtIndex:indexPath.row];
    cell.textLabel.text = folder.title;
    cell.textLabel.font = [PPTheme fontOfSize:13.5];
    cell.detailTextLabel.text = [NSString stringWithFormat:@"%ld 个视频 · 只读", (long)folder.mediaCount];
    cell.detailTextLabel.font = [PPTheme fontOfSize:11.0];
    cell.detailTextLabel.textColor = [PPTheme weakTextColor];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    PPFavFolderItem *folder = [_folders objectAtIndex:indexPath.row];
    PPUserVideoListViewController *list = [[PPUserVideoListViewController alloc] initWithKind:PPUserVideoListKindFav folderID:folder.folderID folderTitle:folder.title];
    [self.navigationController pushViewController:list animated:YES];
}

@end
