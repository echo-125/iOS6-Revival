#import "CityListController.h"
#import "CityStore.h"
#import "WeatherService.h"
#import "WeatherStyle.h"

@interface CityListController () <UISearchDisplayDelegate, UISearchBarDelegate> {
	BOOL _searching;
	NSInteger _searchGeneration;  // 搜索结果竞态保护：只接受最后一次输入的结果
}
@property (nonatomic, strong) NSArray *cities;
@property (nonatomic, strong) NSArray *searchResults;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) UISearchDisplayController *searchDisplay;
@property (nonatomic, strong) WeatherService *searchService;
@property (nonatomic, strong) UILabel *emptyLabel;
@end

@implementation CityListController

- (void)viewDidLoad {
	[super viewDidLoad];

	self.title = @"城市";
	self.cities = [[CityStore sharedStore] cities];
	self.searchResults = [NSArray array];

	// 导航栏按钮：完成
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemDone
		                     target:self
		                     action:@selector(close)];

	// 搜索栏（iOS 6 用 UISearchDisplayController，没有 UISearchController）
	_searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
	_searchBar.delegate = self;
	_searchBar.placeholder = @"搜索城市，如 北京 / Tokyo";
	_searchBar.barStyle = UIBarStyleDefault;
	self.tableView.tableHeaderView = _searchBar;

	_searchService = [[WeatherService alloc] init];
	_searchDisplay = [[UISearchDisplayController alloc] initWithSearchBar:_searchBar
	                                                   contentsController:self];
	_searchDisplay.delegate = self;
	_searchDisplay.searchResultsDataSource = self;
	_searchDisplay.searchResultsDelegate = self;

	// 允许在列表里重排与删除
	self.tableView.editing = NO;
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemEdit
		                     target:self
		                     action:@selector(toggleEditing)];

	[self buildEmptyLabel];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	// 使在途搜索回调失效，避免页面关闭后仍 reload results table。
	_searchGeneration++;
	[_searchService cancel];
}

- (void)buildEmptyLabel {
	_emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 80, 280, 60)];
	_emptyLabel.text = @"还没有城市\n点右上角搜索添加";
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.font = [UIFont systemFontOfSize:15.0];
	_emptyLabel.textColor = [UIColor grayColor];
	_emptyLabel.backgroundColor = [UIColor clearColor];
	_emptyLabel.hidden = YES;
	[self.view addSubview:_emptyLabel];
}

- (void)close {
	// 先退出编辑态，否则滑动删除残留会带到主界面
	self.tableView.editing = NO;
	[[CityStore sharedStore] save];
	if (self.onClose) self.onClose();
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)toggleEditing {
	[self.tableView setEditing:!self.tableView.editing animated:YES];
	BOOL editing = self.tableView.editing;
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:(editing ? UIBarButtonSystemItemDone : UIBarButtonSystemItemEdit)
		                     target:self
		                     action:@selector(toggleEditing)];
}

#pragma mark - 数据

- (BOOL)isSearchMode {
	return _searchDisplay.active;
}

- (NSArray *)dataSource {
	return [self isSearchMode] ? self.searchResults : self.cities;
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[[self dataSource] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if ([self isSearchMode]) return @"搜索结果";
	return @"我的城市";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"CityCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
		                               reuseIdentifier:ident];
	}

	NSArray *src = [self dataSource];
	NSInteger idx = indexPath.row;
	if (idx < 0 || idx >= (NSInteger)[src count]) return cell;

	City *city = [src objectAtIndex:idx];
	cell.textLabel.text = city.name;

	if ([self isSearchMode]) {
		// 搜索结果显示坐标，让用户能区分同名城市
		cell.detailTextLabel.text = [NSString stringWithFormat:@"%.2f, %.2f",
			city.latitude, city.longitude];
		cell.accessoryType = UITableViewCellAccessoryNone;
	} else {
		BOOL sel = (idx == [[CityStore sharedStore] selectedIndex]);
		cell.detailTextLabel.text = sel ? @"当前显示" : nil;
		cell.accessoryType = sel ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
	}
	cell.detailTextLabel.textColor = [UIColor grayColor];

	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];

	NSArray *src = [self dataSource];
	NSInteger idx = indexPath.row;
	if (idx < 0 || idx >= (NSInteger)[src count]) return;

	City *city = [src objectAtIndex:idx];

	if ([self isSearchMode]) {
		// 从搜索结果加入我的城市
		[[CityStore sharedStore] addCity:city];
		self.cities = [[CityStore sharedStore] cities];

		// 选中新加的城市，并退出搜索
		NSInteger newIndex = [[CityStore sharedStore] selectedIndex];
		NSArray *all = self.cities;
		for (NSInteger i = 0; i < (NSInteger)[all count]; i++) {
			City *c = [all objectAtIndex:i];
			if ([c.name isEqualToString:city.name]) { newIndex = i; break; }
		}
		[[CityStore sharedStore] selectIndex:newIndex];

		[_searchDisplay setActive:NO animated:YES];
		[self.tableView reloadData];

		// 加完直接收起列表，回到天气页看到结果
		if (self.onClose) self.onClose();
		[self dismissViewControllerAnimated:YES completion:nil];
	} else {
		[[CityStore sharedStore] selectIndex:idx];
		[self.tableView reloadData];
		if (self.onClose) self.onClose();
		[self dismissViewControllerAnimated:YES completion:nil];
	}
}

#pragma mark - 编辑

- (BOOL)tableView:(UITableView *)tableView canEditRowAtIndexPath:(NSIndexPath *)indexPath {
	return ![self isSearchMode];
}

- (UITableViewCellEditingStyle)tableView:(UITableView *)tableView
           editingStyleForRowAtIndexPath:(NSIndexPath *)indexPath {
	if ([self isSearchMode]) return UITableViewCellEditingStyleNone;
	return UITableViewCellEditingStyleDelete;
}

- (void)tableView:(UITableView *)tableView
 commitEditingStyle:(UITableViewCellEditingStyle)editingStyle
  forRowAtIndexPath:(NSIndexPath *)indexPath {
	if (editingStyle != UITableViewCellEditingStyleDelete) return;

	NSInteger count = (NSInteger)[self.cities count];
	if (count <= 1) {
		// 至少保留一个城市，给出提示而不是静默失败
		UIAlertView *alert = [[UIAlertView alloc] initWithTitle:nil
		                                                message:@"至少保留一个城市"
		                                               delegate:nil
		                                      cancelButtonTitle:@"好"
		                                      otherButtonTitles:nil];
		[alert show];
		return;
	}

	[[CityStore sharedStore] removeCityAtIndex:indexPath.row];
	self.cities = [[CityStore sharedStore] cities];
	[tableView deleteRowsAtIndexPaths:@[indexPath]
	                 withRowAnimation:UITableViewRowAnimationFade];
}

- (BOOL)tableView:(UITableView *)tableView canMoveRowAtIndexPath:(NSIndexPath *)indexPath {
	return ![self isSearchMode];
}

- (void)tableView:(UITableView *)tableView
 moveRowAtIndexPath:(NSIndexPath *)sourceIndexPath
        toIndexPath:(NSIndexPath *)destinationIndexPath {
	[[CityStore sharedStore] moveCityFrom:sourceIndexPath.row to:destinationIndexPath.row];
	self.cities = [[CityStore sharedStore] cities];
}

#pragma mark - 搜索

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	NSString *kw = [searchText stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];

	if ([kw length] == 0) {
		_searchGeneration++;
		self.searchResults = [NSArray array];
		[_searchDisplay.searchResultsTableView reloadData];
		return;
	}

	NSInteger generation = ++_searchGeneration;
	__weak CityListController *weakSelf = self;
	[_searchService searchCitiesWithKeyword:kw completion:^(NSArray *results, NSError *error) {
		CityListController *strongSelf = weakSelf;
		// 输入已变化、或页面已消失时丢弃这次结果。
		if (strongSelf == nil || generation != strongSelf->_searchGeneration) return;
		if (![strongSelf isSearchMode]) return;
		strongSelf.searchResults = results ?: [NSArray array];
		[strongSelf.searchDisplay.searchResultsTableView reloadData];
	}];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
	_searchGeneration++;
	self.searchResults = [NSArray array];
}

@end
