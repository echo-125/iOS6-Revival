#import "NewsViewController.h"

#import "BriefingDetailViewController.h"
#import "BroadcastScriptViewController.h"
#import "FeedDetailViewController.h"
#import "ArchiveViewController.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHAPI.h"
#import "MHStyle.h"
#import "MHToast.h"

// Tab 2｜资讯（v1.1 原生 iOS 6 重构）
//
// 结构：
//   顶部一条原生风格的源切换栏（UIScrollView + 纯文本按钮，选中蓝字 + 下划线）；
//   下方是系统原生 UITableView（Plain，系统分隔线），行全部用
//   UITableViewCellStyleSubtitle —— 不再自建 cell、不再画分类竖条/自定义 rule。

static const CGFloat kSourceBarHeight = 40.0;

@interface NewsViewController () <UITableViewDataSource, UITableViewDelegate,
	UIAlertViewDelegate, UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *sourceBar;
@property (nonatomic, strong) NSMutableArray *sourceButtons;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@property (nonatomic, assign) BOOL showingBriefing;      // YES=今日早报
@property (nonatomic, copy) NSString *selectedSourceId;  // nil=全部订阅
@property (nonatomic, strong) NSArray *feedSources;      // MHFeedSource
@property (nonatomic, strong) NSArray *displayEpisodes;  // MHFeedEpisode
@property (nonatomic, strong) NSArray *displayBriefingItems;
@end

@implementation NewsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"资讯";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorCardDark;

	_showingBriefing = YES;
	_sourceButtons = [NSMutableArray array];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// 顶部源切换栏：纯文本按钮 + 选中下划线，全部用系统色。
	_sourceBar = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, w, kSourceBarHeight)];
	_sourceBar.showsHorizontalScrollIndicator = NO;
	_sourceBar.backgroundColor = MHColorCardDark;
	_sourceBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_sourceBar.delegate = self;
	[self.view addSubview:_sourceBar];

	UIView *barRule = [[UIView alloc] initWithFrame:CGRectMake(0, kSourceBarHeight - 1, w, 1)];
	barRule.backgroundColor = MHColorBorderDark;
	barRule.opaque = YES;
	barRule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:barRule];

	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, kSourceBarHeight, w, h - kSourceBarHeight) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 64.0;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	_emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, kSourceBarHeight + 60, w - 40, 60)];
	_emptyLabel.font = MHFontRegular(15.0);
	_emptyLabel.textColor = MHColorTextMuted;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.backgroundColor = MHColorCardDark;
	_emptyLabel.opaque = YES;
	_emptyLabel.hidden = YES;
	[self.view addSubview:_emptyLabel];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(didUpdate:)
		name:MHBriefingDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(didUpdate:)
		name:MHFeedsDidUpdateNotification object:nil];

	[self rebuildSourceBar];
	[self render];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self rebuildSourceBar];
	[self render];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (NSString *)currentFilter
{
	return _showingBriefing ? @"今日早报" : (_selectedSourceId ?: @"全部订阅");
}

- (void)didUpdate:(NSNotification *)note
{
	[self rebuildSourceBar];
	[self render];
}

#pragma mark - 源切换栏

- (void)rebuildSourceBar
{
	_feedSources = [MHDataStore shared].feedSources ?: @[];

	for (UIView *v in [_sourceBar subviews]) {
		if ([v isKindOfClass:[UIButton class]] || v.tag == 91)
			[v removeFromSuperview];
	}
	[_sourceButtons removeAllObjects];

	NSMutableArray *names = [NSMutableArray arrayWithObjects:@"今日早报", @"全部订阅", nil];
	for (MHFeedSource *s in _feedSources)
		[names addObject:s.name ?: s.sourceId];

	CGFloat x = 12, gap = 4, chipH = kSourceBarHeight - 1, chipY = 0;
	for (NSInteger i = 0; i < (NSInteger)[names count]; i++) {
		NSString *title = names[i];
		UIFont *f = MHFontBold(13.5);
		CGSize sz = [title sizeWithFont:f];
		CGFloat cw = sz.width + 18;
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(x, chipY, cw, chipH);
		[b setTitle:title forState:UIControlStateNormal];
		b.titleLabel.font = f;
		[b setTitleColor:MHColorTextBody forState:UIControlStateNormal];
		b.tag = i;   // 0=今日早报, 1=全部订阅, >=2=第 (tag-2) 个源
		[b addTarget:self action:@selector(sourceTapped:) forControlEvents:UIControlEventTouchUpInside];
		[_sourceBar addSubview:b];
		[_sourceButtons addObject:b];
		x += cw + gap;
	}
	_sourceBar.contentSize = CGSizeMake(x + 8, kSourceBarHeight);
	[self refreshSourceChips];
}

- (void)refreshSourceChips
{
	NSInteger selectedTag = 0;
	if (!_showingBriefing) {
		if (_selectedSourceId == nil)
			selectedTag = 1;
		else {
			for (NSInteger i = 0; i < (NSInteger)[_feedSources count]; i++) {
				MHFeedSource *s = _feedSources[i];
				if ([s.sourceId isEqualToString:_selectedSourceId]) {
					selectedTag = i + 2;
					break;
				}
			}
		}
	}

	// 先清掉旧下划线
	for (UIView *v in [_sourceBar subviews])
		if (v.tag == 91)
			[v removeFromSuperview];

	for (NSInteger i = 0; i < (NSInteger)[_sourceButtons count]; i++) {
		UIButton *b = _sourceButtons[i];
		BOOL on = (i == selectedTag);
		[b setTitleColor:(on ? MHColorAccent : MHColorTextBody) forState:UIControlStateNormal];
		if (on) {
			UIView *line = [[UIView alloc] initWithFrame:
				CGRectMake(b.frame.origin.x + 4, kSourceBarHeight - 4,
					b.frame.size.width - 8, 3)];
			line.backgroundColor = MHColorAccent;
			line.opaque = YES;
			line.tag = 91;
			[_sourceBar addSubview:line];
		}
	}
}

- (void)sourceTapped:(UIButton *)sender
{
	NSInteger tag = sender.tag;
	if (tag == 0) {
		_showingBriefing = YES;
		_selectedSourceId = nil;
	} else if (tag == 1) {
		_showingBriefing = NO;
		_selectedSourceId = nil;
	} else {
		NSInteger idx = tag - 2;
		if (idx < 0 || idx >= (NSInteger)[_feedSources count])
			return;
		_showingBriefing = NO;
		MHFeedSource *s = _feedSources[idx];
		_selectedSourceId = s.sourceId;
	}
	[self refreshSourceChips];
	[self updateNavItems];
	[self render];
}

#pragma mark - 上下文导航

- (void)updateNavItems
{
	UIBarButtonItem *left = nil;
	UIBarButtonItem *right = nil;
	if (_showingBriefing) {
		left = [[UIBarButtonItem alloc] initWithTitle:@"往期"
			style:UIBarButtonItemStyleBordered target:self action:@selector(openArchive:)];
		right = [[UIBarButtonItem alloc] initWithTitle:@"播报稿"
			style:UIBarButtonItemStyleBordered target:self action:@selector(openBroadcastScript:)];
	} else {
		left = [[UIBarButtonItem alloc] initWithTitle:@"同步"
			style:UIBarButtonItemStyleBordered target:self action:@selector(doSync:)];
		right = [[UIBarButtonItem alloc] initWithTitle:@"投喂"
			style:UIBarButtonItemStyleBordered target:self action:@selector(doIngest:)];
	}
	self.navigationItem.leftBarButtonItem = left;
	self.navigationItem.rightBarButtonItem = right;
}

- (void)openArchive:(id)sender
{
	ArchiveViewController *vc = [[ArchiveViewController alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)openBroadcastScript:(id)sender
{
	MHBriefing *briefing = [MHDataStore shared].briefing;
	if ([briefing.broadcastScript length] == 0) {
		[MHToast show:@"播报稿尚未生成"];
		return;
	}
	BroadcastScriptViewController *vc = [[BroadcastScriptViewController alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)doSync:(id)sender
{
	[MHToast show:@"正在触发订阅同步…"];
	[[MHDataStore shared] syncFeedsWithCompletion:^(NSString *message, NSError *error) {
		[MHToast show:error ? [MHAPI messageForError:error] : (message ?: @"同步完成")];
	}];
}

- (void)doIngest:(id)sender
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"投喂新视频"
		message:@"输入 B 站 BV 号或视频链接" delegate:self
		cancelButtonTitle:@"取消" otherButtonTitles:@"投喂", nil];
	alert.alertViewStyle = UIAlertViewStylePlainTextInput;
	[alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (buttonIndex == alertView.cancelButtonIndex)
		return;
	if (alertView.alertViewStyle != UIAlertViewStylePlainTextInput)
		return;
	NSString *text = [[alertView textFieldAtIndex:0].text
		stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([text length] == 0) {
		[MHToast show:@"请输入 BV 号或链接"];
		return;
	}
	__weak NewsViewController *weakSelf = self;
	[[MHDataStore shared] ingestFeed:text completion:^(NSString *message, NSError *error) {
		[MHToast show:error ? message : (message ?: @"已接受投喂")];
		if (!error)
			[weakSelf performSelector:@selector(reloadAfterIngest) withObject:nil afterDelay:2.0];
	}];
}

- (void)reloadAfterIngest
{
	[[MHDataStore shared] refreshFeedsForce:YES completion:nil];
}

#pragma mark - 渲染

- (void)render
{
	MHDataStore *store = [MHDataStore shared];
	if (_showingBriefing) {
		MHBriefing *b = store.briefing;
		_displayBriefingItems = b.items ?: @[];
	} else {
		NSMutableArray *eps = [NSMutableArray array];
		for (MHFeedEpisode *ep in store.feedEpisodes) {
			if (_selectedSourceId == nil ||
				[ep.sourceId isEqualToString:_selectedSourceId])
				[eps addObject:ep];
		}
		_displayEpisodes = eps;
	}

	NSInteger count = _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
	self.navigationItem.title = [NSString stringWithFormat:@"资讯 · %ld 条", (long)count];

	[self updateNavItems];
	[_tableView reloadData];

	BOOL empty = (count == 0);
	_emptyLabel.hidden = !empty;
	if (empty) {
		if (!_showingBriefing)
			_emptyLabel.text = @"暂无订阅内容，点右上角「同步」拉取";
		else
			_emptyLabel.text = @"正在获取今日资讯…";
	}
}

#pragma mark - 表格（全部系统原生 Subtitle cell）

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHNewsRow";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
		cell.textLabel.font = MHFontBold(15.5);
		cell.textLabel.numberOfLines = 2;
		cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		cell.detailTextLabel.font = MHFontRegular(13.0);
		cell.detailTextLabel.numberOfLines = 1;
		cell.accessoryType = UITableViewCellAccessoryNone;
	}

	if (_showingBriefing) {
		if (indexPath.row >= (NSInteger)[_displayBriefingItems count])
			return cell;
		MHBriefingItem *item = _displayBriefingItems[indexPath.row];
		cell.textLabel.text = item.title;
		NSString *summary = item.summary;
		if ([summary length] == 0)
			summary = [item bodyText];
		NSString *host = [item sourceHost];
		cell.detailTextLabel.text = [host length] > 0 ?
			[NSString stringWithFormat:@"%@ · %@", item.category ?: @"", host] : (item.category ?: @"");
	} else {
		if (indexPath.row >= (NSInteger)[_displayEpisodes count])
			return cell;
		MHFeedEpisode *ep = _displayEpisodes[indexPath.row];
		cell.textLabel.text = ep.title;
		cell.detailTextLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@",
			ep.sourceName ?: @"", ep.publishedDay ?: @"", ep.durationLine ?: @""];
	}
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (_showingBriefing) {
		if (indexPath.row >= (NSInteger)[_displayBriefingItems count])
			return;
		MHBriefing *briefing = [MHDataStore shared].briefing;
		BriefingDetailViewController *vc = [[BriefingDetailViewController alloc]
			initWithItem:_displayBriefingItems[indexPath.row] date:briefing.date];
		[self.navigationController pushViewController:vc animated:YES];
	} else {
		if (indexPath.row >= (NSInteger)[_displayEpisodes count])
			return;
		FeedDetailViewController *vc = [[FeedDetailViewController alloc]
			initWithEpisode:_displayEpisodes[indexPath.row]];
		[self.navigationController pushViewController:vc animated:YES];
	}
}

@end
