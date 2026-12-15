#import "MHQueueEditorViewController.h"

#import "MHStyle.h"
#import "MHToast.h"
#import "MHPlaylistStore.h"
#import "MHDataStore.h"

@interface MHQueueEditorViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *items;
@end

@implementation MHQueueEditorViewController

- (instancetype)initWithAlarmMode:(BOOL)alarmMode
{
	self = [super initWithNibName:nil bundle:nil];
	if (self) {
		_alarmMode = alarmMode;
		self.title = alarmMode ? @"闹钟播报清单" : @"播报队列";
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = MHColorPageDark;

	CGRect b = self.view.bounds;
	CGFloat top = 0;
	if (self.alarmMode) {
		// 「同步首页顺序」快捷按钮。
		UIButton *syncBtn = [UIButton buttonWithType:UIButtonTypeCustom];
		syncBtn.frame = CGRectMake(12, 8, b.size.width - 24, 40);
		[syncBtn setTitle:@"同步首页顺序" forState:UIControlStateNormal];
		[syncBtn setTitleColor:MHColorTextTitle forState:UIControlStateNormal];
		syncBtn.titleLabel.font = MHFontBold(15.0);
		[syncBtn setBackgroundImage:[MHStyle darkButtonImageWithSize:syncBtn.bounds.size
			radius:8 border:MHColorBorderStrong] forState:UIControlStateNormal];
		[syncBtn addTarget:self action:@selector(syncFromHome) forControlEvents:UIControlEventTouchUpInside];
		syncBtn.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.view addSubview:syncBtn];
		top = 54;
	}

	self.tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, top, b.size.width, b.size.height - top)
		style:UITableViewStylePlain];
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	self.tableView.rowHeight = 62;
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[MHStyle applyDarkThemeToTableView:self.tableView grouped:NO];
	[self.view addSubview:self.tableView];

	[self reloadItems];
}

- (void)reloadItems
{
	self.items = self.alarmMode ? [[MHPlaylistStore shared] alarmPlaylist]
		: [[MHPlaylistStore shared] homePlaylist];
	[self.tableView reloadData];
}

#pragma mark - 行内操作

- (void)toggleRow:(UIButton *)sender
{
	NSInteger row = sender.tag;
	if (row < 0 || row >= (NSInteger)[_items count])
		return;
	MHQueueItem *it = _items[row];
	BOOL newEnabled = !it.enabled;
	// briefing 恒启用，禁止关闭，避免出现空队列。
	if ([it isBriefing] && !newEnabled) {
		[MHToast show:@"早报为固定首位，不可关闭"];
		return;
	}
	[[MHPlaylistStore shared] setEnabled:newEnabled forSource:it.sourceId alarm:self.alarmMode];
	[self reloadItems];
}

- (void)moveUp:(UIButton *)sender
{
	NSInteger row = sender.tag;
	if (row <= 0)
		return;
	[[MHPlaylistStore shared] moveSourceFrom:row to:row - 1 alarm:self.alarmMode];
	[self reloadItems];
}

- (void)moveDown:(UIButton *)sender
{
	NSInteger row = sender.tag;
	if (row < 0 || row >= (NSInteger)[_items count] - 1)
		return;
	[[MHPlaylistStore shared] moveSourceFrom:row to:row + 1 alarm:self.alarmMode];
	[self reloadItems];
}

- (void)syncFromHome
{
	[[MHPlaylistStore shared] setAlarmOrderFromHome];
	[self reloadItems];
	[MHToast show:@"已同步首页顺序"];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_items count];
}

static NSString *MHQueueDisplayDuration(NSInteger sec)
{
	if (sec <= 0)
		return @"--:--";
	return [NSString stringWithFormat:@"%ld:%02ld", (long)(sec / 60), (long)(sec % 60)];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHQueueCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;

		UIButton *check = [UIButton buttonWithType:UIButtonTypeCustom];
		check.frame = CGRectMake(12, 18, 26, 26);
		check.tag = 100;
		[cell.contentView addSubview:check];

		UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(50, 10, 180, 22)];
		title.tag = 101;
		title.font = MHFontBold(15.0);
		title.textColor = MHColorTextTitle;
		title.backgroundColor = MHColorCardDark;
		title.opaque = YES;
		[cell.contentView addSubview:title];

		UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(50, 33, 180, 18)];
		sub.tag = 102;
		sub.font = MHFontRegular(12.0);
		sub.textColor = MHColorTextMuted;
		sub.backgroundColor = MHColorCardDark;
		sub.opaque = YES;
		[cell.contentView addSubview:sub];

		for (int i = 0; i < 2; i++) {
			UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
			b.frame = CGRectMake(236 + i * 40, 16, 34, 30);
			b.tag = 200 + i;
			b.titleLabel.font = MHFontBold(14.0);
			[b setTitleColor:MHColorTextBody forState:UIControlStateNormal];
			[b setBackgroundImage:[MHStyle darkButtonImageWithSize:b.bounds.size
				radius:6 border:MHColorBorderStrong] forState:UIControlStateNormal];
			[cell.contentView addSubview:b];
		}
	}

	MHQueueItem *it = _items[indexPath.row];

	UIButton *check = (UIButton *)[cell.contentView viewWithTag:100];
	check.tag = indexPath.row;
	[check removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
	[check addTarget:self action:@selector(toggleRow:) forControlEvents:UIControlEventTouchUpInside];
	UIColor *fill = it.enabled ? MHColorBlue : MHColorQuoteDark;
	[check setBackgroundImage:[MHStyle roundedImageWithSize:check.bounds.size radius:6
		fill:fill border:MHColorBorderStrong borderWidth:1] forState:UIControlStateNormal];
	[check setTitle:(it.enabled ? @"✓" : @"") forState:UIControlStateNormal];
	[check setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];

	UILabel *title = (UILabel *)[cell.contentView viewWithTag:101];
	title.text = it.title;
	title.textColor = it.enabled ? MHColorTextTitle : MHColorTextMuted;

	UILabel *sub = (UILabel *)[cell.contentView viewWithTag:102];
	// 统一解析：briefing 取早报音频，feed 取最新单集，避免订阅源显示 --:--。
	NSInteger durSec = [[MHDataStore shared] durationForQueueItem:it];
	if (durSec <= 0)
		durSec = it.durationSec;
	NSString *dur = MHQueueDisplayDuration(durSec);
	sub.text = it.enabled ? [NSString stringWithFormat:@"已启用 · %@", dur] : @"已停用";

	UIButton *up = (UIButton *)[cell.contentView viewWithTag:200];
	up.tag = indexPath.row;
	[up removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
	[up setTitle:@"↑" forState:UIControlStateNormal];
	[up addTarget:self action:@selector(moveUp:) forControlEvents:UIControlEventTouchUpInside];

	UIButton *down = (UIButton *)[cell.contentView viewWithTag:201];
	down.tag = indexPath.row;
	[down removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
	[down setTitle:@"↓" forState:UIControlStateNormal];
	[down addTarget:self action:@selector(moveDown:) forControlEvents:UIControlEventTouchUpInside];

	return cell;
}

@end
