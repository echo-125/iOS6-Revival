#import "HomeCityPickerController.h"
#import "Settings.h"
#import "RegionIndex.h"
#import "CityStore.h"

@interface HomeCityPickerController ()
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSArray *results;   // NSArray<City *>
@property (nonatomic, strong) NSString *keyword;
@end

@implementation HomeCityPickerController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"首页城市";
	self.tableView.backgroundColor = [UIColor whiteColor];
	self.results = @[];
	self.keyword = @"";

	_searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
	_searchBar.delegate = self;
	_searchBar.placeholder = @"搜索城市或区县，如 宝安 / 南山";
	_searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
	_searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	self.tableView.tableHeaderView = _searchBar;
}

#pragma mark - 数据

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return 2;   // 0: 自动定位  1: 搜索结果
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	if (section == 0) return nil;
	if ([self.keyword length] == 0) return @"搜索结果（输入关键字）";
	return [NSString stringWithFormat:@"搜索结果（%lu）", (unsigned long)[self.results count]];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if (section == 0) return 1;
	return (NSInteger)[self.results count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"HomeCityCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
		                               reuseIdentifier:ident];
	}
	cell.accessoryType = UITableViewCellAccessoryNone;
	cell.detailTextLabel.textColor = [UIColor grayColor];

	Settings *s = [Settings shared];

	if (indexPath.section == 0) {
		cell.textLabel.text = @"自动定位";
		cell.detailTextLabel.text = s.useManualHomeCity ? nil : @"当前使用";
		cell.accessoryType = s.useManualHomeCity ? UITableViewCellAccessoryNone
		                                         : UITableViewCellAccessoryCheckmark;
		return cell;
	}

	if (indexPath.row >= (NSInteger)[self.results count]) return cell;
	City *c = [self.results objectAtIndex:indexPath.row];
	cell.textLabel.text = c.name;
	cell.detailTextLabel.text = [NSString stringWithFormat:@"%.2f, %.2f",
		c.latitude, c.longitude];

	BOOL selected = (s.useManualHomeCity &&
	                 [s.manualHomeCityName isEqualToString:c.name]);
	cell.accessoryType = selected ? UITableViewCellAccessoryCheckmark
	                              : UITableViewCellAccessoryNone;
	return cell;
}

#pragma mark - 选择

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	Settings *s = [Settings shared];

	if (indexPath.section == 0) {
		// 恢复自动定位
		s.useManualHomeCity = NO;
		[s save];
		if (self.onPicked) self.onPicked();
		[self.tableView reloadData];
		return;
	}

	if (indexPath.row >= (NSInteger)[self.results count]) return;
	City *c = [self.results objectAtIndex:indexPath.row];

	s.useManualHomeCity = YES;
	s.manualHomeCityName = c.name;
	s.manualHomeCityLat = c.latitude;
	s.manualHomeCityLon = c.longitude;
	// 手动指定首页城市时，定位页会让位给指定城市；这里不再强行改写
	// showCurrentLocationFirst——用户此前明确关掉该开关的意图应被尊重。
	[s save];

	if (self.onPicked) self.onPicked();
	[self.tableView reloadData];
}

#pragma mark - 搜索

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
	NSString *kw = [searchText stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	self.keyword = kw;

	if ([kw length] == 0) {
		self.results = @[];
		[self.tableView reloadData];
		return;
	}

	self.results = [[RegionIndex shared] search:kw limit:30];
	[self.tableView reloadData];
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

@end
