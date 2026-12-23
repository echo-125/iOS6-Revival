#import "ArchiveViewController.h"

#import "MHAPI.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHConfig.h"
#import "MHModels.h"
#import "MHStateView.h"
#import "MHStyle.h"

// 往期早报：全暗黑（#11151B 底 + #1B212C 行 + #293241 分割线），
// 彻底替换 iOS 6 默认的浅色 Plain Table。
@interface ArchiveViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *entries;
@property (nonatomic, strong) MHStateView *stateView;
@property (nonatomic, strong) UILabel *summaryLabel;
@end

@implementation ArchiveViewController

- (id)init
{
	self = [super init];
	if (self) {
		// 必须在 init 里设：UIKit 在 push 那一刻就读取该属性，
		// 放进 viewDidLoad 已经晚了（view 还没加载）。
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"往期早报";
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

	_stateView = [[MHStateView alloc] initWithFrame:bounds];
	_stateView.hidden = YES;
	[self.view addSubview:_stateView];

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
		_stateView.hidden = YES;
		// 顶部一行小字：既让用户知道一共几期，也让自动化断言有个稳定可见的锚点。
		MHArchiveEntry *first = _entries[0];
		_summaryLabel.text = [NSString stringWithFormat:@"共 %lu 期 · 最新 %@",
			(unsigned long)[_entries count], first.date ?: @"—"];
		_summaryLabel.hidden = NO;
		return;
	}

	_summaryLabel.hidden = YES;
	_stateView.hidden = NO;
	NSString *error = [MHDataStore shared].archiveError;
	if (![[MHConfig shared] isConfigured]) {
		[_stateView configureMode:MHStateViewModeUnconfigured
			title:@"尚未配置服务器或 API Key"
			message:@"请先扫码导入 API Key 或前往设置填写服务器地址。"
			primaryTitle:@"扫码导入"
			primaryTarget:self
			primaryAction:@selector(openQRImport)
			secondaryTitle:@"去设置"
			secondaryTarget:self
			secondaryAction:@selector(openSettingsPage)];
	} else if ([error length] > 0) {
		[_stateView configureMode:MHStateViewModeError
			title:@"往期加载失败"
			message:error
			primaryTitle:@"重试"
			primaryTarget:self
			primaryAction:@selector(retryLoad)
			secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
	} else {
		[_stateView configureMode:MHStateViewModeEmpty
			title:@"暂无往期早报"
			message:@"点击下方按钮重新拉取"
			primaryTitle:@"刷新"
			primaryTarget:self
			primaryAction:@selector(retryLoad)
			secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
	}
}

- (void)retryLoad
{
	[_stateView configureMode:MHStateViewModeLoading
		title:@"正在加载往期早报…"
		message:nil
		primaryTitle:nil primaryTarget:nil primaryAction:NULL
		secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
	[[MHDataStore shared] refreshArchive];
}

- (void)openQRImport
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenQRScanner" object:nil];
}

- (void)openSettingsPage
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenSettings" object:nil];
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
		// v1.2：浅色原生主题下直接用系统 DisclosureIndicator（不再自绘灰箭头）。
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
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

	// 无音频的期次不显示箭头。
	cell.accessoryType = e.hasAudio ? UITableViewCellAccessoryDisclosureIndicator
		: UITableViewCellAccessoryNone;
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
