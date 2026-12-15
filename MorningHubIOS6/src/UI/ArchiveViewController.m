#import "ArchiveViewController.h"

#import "MHAPI.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"

// 往期早报：全暗黑（#11151B 底 + #1B212C 行 + #293241 分割线），
// 彻底替换 iOS 6 默认的浅色 Plain Table。
@interface ArchiveViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *entries;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UILabel *summaryLabel;
@end

@implementation ArchiveViewController

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"往期早报";
	self.hidesBottomBarWhenPushed = YES;
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	CGRect bounds = self.view.bounds;

	// 顶部计数条，表格从它下面开始。
	const CGFloat summaryHeight = 28.0;
	_summaryLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(14, 0, bounds.size.width - 28, summaryHeight)];
	_summaryLabel.font = [UIFont boldSystemFontOfSize:12.5];
	_summaryLabel.textColor = MHColorTextMuted;
	_summaryLabel.backgroundColor = MHColorPageDark;
	_summaryLabel.opaque = YES;
	_summaryLabel.text = @"加载中…";
	_summaryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_summaryLabel];

	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, summaryHeight, bounds.size.width,
			bounds.size.height - summaryHeight)
		style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 68.0;   // 固定行高
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	_emptyLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(20, bounds.size.height / 2 - 40, bounds.size.width - 40, 60)];
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.font = [UIFont systemFontOfSize:14.0];
	_emptyLabel.textColor = MHColorTextMuted;
	_emptyLabel.backgroundColor = MHColorPageDark;
	_emptyLabel.opaque = YES;
	_emptyLabel.text = @"加载中…";
	_emptyLabel.hidden = YES;
	_emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_emptyLabel];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(archiveDidUpdate:)
		name:MHArchiveDidUpdateNotification object:nil];

	_entries = [MHDataStore shared].archive;
	[self render];

	if ([_entries count] == 0)
		[[MHDataStore shared] refreshArchive];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	// 每次进来都从 store 取，别指望 viewDidLoad 时数据已经到。
	_entries = [MHDataStore shared].archive;
	[self render];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)archiveDidUpdate:(NSNotification *)note
{
	_entries = [MHDataStore shared].archive;
	[self render];
}

- (void)render
{
	[_tableView reloadData];

	if ([_entries count] > 0) {
		_emptyLabel.hidden = YES;
		// 顶部一行小字：既让用户知道一共几期，也让自动化断言有个稳定可见的锚点。
		MHArchiveEntry *first = _entries[0];
		_summaryLabel.text = [NSString stringWithFormat:@"共 %lu 期 · 最新 %@",
			(unsigned long)[_entries count], first.date ?: @"—"];
		_summaryLabel.hidden = NO;
		return;
	}

	_summaryLabel.hidden = YES;
	_emptyLabel.hidden = NO;
	NSString *error = [MHDataStore shared].archiveError;
	_emptyLabel.text = [error length] > 0 ? error : @"暂无往期早报";
}

#pragma mark - table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_entries count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cellId = @"MHArchiveCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cellId];
		// 不用系统 DisclosureIndicator（深色 cell 上是近黑色，几乎看不见），
		// 换成 CoreGraphics 绘制的浅灰箭头。
		UIImageView *arrow = [[UIImageView alloc] initWithImage:
			[MHStyle disclosureArrowImageWithSize:CGSizeMake(12, 18)
				color:MHColorHex(0xC0C3CB)]];
		arrow.opaque = NO;
		arrow.backgroundColor = [UIColor clearColor];
		cell.accessoryView = arrow;
		cell.textLabel.font = [UIFont boldSystemFontOfSize:16.0];
		cell.detailTextLabel.font = [UIFont systemFontOfSize:12.5];
		[MHStyle applyDarkThemeToCell:cell];
	}

	// 往期页色差修复：cell / contentView / 所有子 label 统一 #1B212C 且 opaque，
	// 再压一层同色 backgroundView，彻底消除深色补丁与右侧暗条。
	cell.backgroundColor = MHColorCardDark;
	cell.contentView.backgroundColor = MHColorCardDark;
	cell.contentView.opaque = YES;
	cell.textLabel.backgroundColor = MHColorCardDark;
	cell.textLabel.opaque = YES;
	cell.detailTextLabel.backgroundColor = MHColorCardDark;
	cell.detailTextLabel.opaque = YES;
	UIView *bg = [[UIView alloc] initWithFrame:cell.bounds];
	bg.backgroundColor = MHColorCardDark;
	bg.opaque = YES;
	cell.backgroundView = bg;

	MHArchiveEntry *e = _entries[indexPath.row];
	cell.textLabel.text = [NSString stringWithFormat:@"%@  %@", e.date,
		[e.weatherText length] > 0 ? e.weatherText : @""];

	NSMutableString *detail = [NSMutableString string];
	if ([e.firstTitle length] > 0) {
		NSString *t = e.firstTitle;
		if ([t length] > 22)
			t = [[t substringToIndex:22] stringByAppendingString:@"…"];
		[detail appendString:t];
	}
	[detail appendFormat:@"   %ld 条", (long)e.itemCount];
	if (e.hasAudio)
		[detail appendFormat:@" · %@", MHFormatDuration(e.durationSec)];

	cell.detailTextLabel.text = detail;

	// 无音频的期次不显示箭头（accessoryView 是自定义视图，用 hidden 控制）。
	cell.accessoryView.hidden = !e.hasAudio;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];

	MHArchiveEntry *e = _entries[indexPath.row];
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:e.date
		message:[e.weatherSummary length] > 0 ? e.weatherSummary : @"该期早报"
		delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
	[alert show];
}

@end
