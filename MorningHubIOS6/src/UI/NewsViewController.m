#import "NewsViewController.h"

#import "BriefingDetailViewController.h"
#import "BroadcastScriptViewController.h"
#import "FeedDetailViewController.h"
#import "ArchiveViewController.h"
#import "MHDataStore.h"
#import "MHConfig.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHAPI.h"
#import "MHStateView.h"
#import "MHStyle.h"
#import "MHToast.h"

// Tab 2｜资讯（v1.2 原生 iOS 6 打磨）
//
// 结构：
//   * 顶部 36pt 浅蓝灰分段栏（iOS 6 原生分段控件观感）：
//     ≤4 个源用 UISegmentedControlStyleBar；>4 个源用水平 UIScrollView + 右缘 12pt 渐隐；
//   * 下方系统原生 UITableView（Plain）+ UIRefreshControl（「更新于 HH:mm」）；
//   * Cell 高度在构建列表模型时用 sizeWithFont:constrainedToSize: 预计算并缓存，
//     heightForRowAtIndexPath: O(1) 返回，消除单行标题底部的大块留白；
//   * 行尾统一系统 DisclosureIndicator。

static const CGFloat kSourceBarHeight = 36.0;
static const CGFloat kCellHPadding = 15.0;
static const CGFloat kCellHMargin = 12.0;
static const CGFloat kTitleFontSize = 15.5;
static const CGFloat kMetaFontSize = 12.5;

#pragma mark - 行高缓存条目

@interface MHNewsRowMetrics : NSObject
@property (nonatomic, assign) CGFloat height;
@end
@implementation MHNewsRowMetrics
@end

@interface NewsViewController () <UITableViewDataSource, UITableViewDelegate,
	UIAlertViewDelegate, UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *sourceBar;
@property (nonatomic, strong) UISegmentedControl *segmented;
@property (nonatomic, strong) NSMutableArray *sourceButtons;
@property (nonatomic, strong) UIImageView *scrollFade;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) MHStateView *stateView;

@property (nonatomic, assign) BOOL showingBriefing;      // YES=今日早报
@property (nonatomic, copy) NSString *selectedSourceId;  // nil=全部订阅
@property (nonatomic, strong) NSArray *feedSources;      // MHFeedSource
@property (nonatomic, strong) NSArray *displayEpisodes;  // MHFeedEpisode
@property (nonatomic, strong) NSArray *displayBriefingItems;
@property (nonatomic, strong) NSArray *rowMetrics;       // MHNewsRowMetrics（与当前数据一一对应）
@property (nonatomic, strong) NSDate *lastRefreshAt;
@end

@implementation NewsViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"资讯";
	// 返回按钮用短标题「资讯」，避免把「资讯 · 10 条」带进二级页挤爆标题。
	self.navigationItem.backBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"资讯"
		style:UIBarButtonItemStyleBordered target:nil action:nil];
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorCardDark;

	_showingBriefing = YES;
	_sourceButtons = [NSMutableArray array];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// 顶部 36pt 浅蓝灰栏（静态烘焙底图：上亮下暗 + 底部 1px 暗线）。
	UIImageView *barBg = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, w, kSourceBarHeight)];
	barBg.image = [MHStyle segmentedBarBackground];
	barBg.opaque = YES;
	barBg.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:barBg];

	_sourceBar = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, w, kSourceBarHeight)];
	_sourceBar.showsHorizontalScrollIndicator = NO;
	_sourceBar.backgroundColor = [UIColor clearColor];
	_sourceBar.opaque = NO;
	_sourceBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_sourceBar.delegate = self;
	[self.view addSubview:_sourceBar];

	// 右缘 12pt 渐隐（仅在源多到需要横滑时显示）。
	_scrollFade = [[UIImageView alloc] initWithFrame:
		CGRectMake(w - 12, 0, 12, kSourceBarHeight - 1)];
	_scrollFade.image = [MHStyle scrollFadeImageWithSize:CGSizeMake(12, kSourceBarHeight - 1)];
	_scrollFade.opaque = NO;
	_scrollFade.hidden = YES;
	_scrollFade.userInteractionEnabled = NO;
	_scrollFade.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[self.view addSubview:_scrollFade];

	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, kSourceBarHeight, w, h - kSourceBarHeight) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 64.0;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	// 原生 UIRefreshControl（iOS 6.0+）。注意 iOS 6 的 UITableView 没有 refreshControl 属性，
	// 该属性只挂在 UITableViewController 上；这里按 iOS 6 的标准做法直接 addSubview 到表格，
	// 由 UIKit 负责下拉位移与转圈。attributedTitle 里带「更新于 HH:mm」。
	_refreshControl = [MHStyle makeRefreshControlWithTarget:self
		action:@selector(pullToRefresh:) title:@"下拉刷新资讯"];
	[_tableView addSubview:_refreshControl];

	_stateView = [[MHStateView alloc] initWithFrame:
		CGRectMake(0, kSourceBarHeight, w, h - kSourceBarHeight)];
	_stateView.hidden = YES;
	[self.view addSubview:_stateView];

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
	self.lastRefreshAt = [NSDate date];
	[self rebuildSourceBar];
	[self render];
	[self endRefreshingWithTitle];
}

#pragma mark - 下拉刷新

- (void)pullToRefresh:(id)sender
{
	MHDataStore *store = [MHDataStore shared];
	__block int pending = 2;
	__block BOOL failed = NO;
	__weak NewsViewController *weakSelf = self;
	void (^done)(void) = ^{
		pending--;
		if (pending > 0) return;
		NewsViewController *ss = weakSelf;
		if (ss == nil) return;
		if (!failed) ss.lastRefreshAt = [NSDate date];
		[ss endRefreshingWithTitle];
		[ss render];
	};
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome outcome, NSError *e, MHBriefing *b) {
		if (e != nil) failed = YES;
		done();
	}];
	[store refreshFeedsForce:YES completion:^(NSError *e) {
		if (e != nil) failed = YES;
		done();
	}];
}

- (NSString *)updatedHM
{
	NSDate *d = self.lastRefreshAt;
	if (d == nil)
		return nil;
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"HH:mm"];
	return [df stringFromDate:d];
}

- (void)endRefreshingWithTitle
{
	if (_refreshControl == nil)
		return;
	NSString *hm = [self updatedHM];
	NSString *text = [hm length] > 0 ?
		[NSString stringWithFormat:@"更新于 %@", hm] : @"下拉刷新资讯";
	_refreshControl.attributedTitle = [[NSAttributedString alloc] initWithString:text
		attributes:@{ NSFontAttributeName: MHFontRegular(12.5),
			NSForegroundColorAttributeName: MHColorTextMuted }];
	if (_refreshControl.refreshing)
		[_refreshControl endRefreshing];
}

#pragma mark - 源切换栏（iOS 6 分段栏）

- (void)clearSourceBarControls
{
	for (UIView *v in [_sourceBar subviews])
		[v removeFromSuperview];
	[_sourceButtons removeAllObjects];
	_segmented = nil;
}

- (void)rebuildSourceBar
{
	_feedSources = [MHDataStore shared].feedSources ?: @[];
	[self clearSourceBarControls];

	NSMutableArray *names = [NSMutableArray arrayWithObjects:@"今日早报", @"全部订阅", nil];
	for (MHFeedSource *s in _feedSources)
		[names addObject:s.name ?: s.sourceId];

	CGFloat w = self.view.bounds.size.width;
	BOOL fitsSegmented = ([names count] <= 4);

	if (fitsSegmented) {
		// ≤4 个源：iOS 6 原生分段控件（Bar 样式），直接放在浅蓝灰栏上。
		_segmented = [[UISegmentedControl alloc] initWithItems:names];
		_segmented.segmentedControlStyle = UISegmentedControlStyleBar;
		_segmented.frame = CGRectMake(8, 5, w - 16, kSourceBarHeight - 11);
		_segmented.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_segmented.tintColor = MHColorHex(0x6D84A2);
		_segmented.momentary = NO;
		[_segmented addTarget:self action:@selector(segmentChanged:)
			forControlEvents:UIControlEventValueChanged];
		[_sourceBar addSubview:_segmented];
		_sourceBar.contentSize = CGSizeMake(w, kSourceBarHeight);
		_scrollFade.hidden = YES;
	} else {
		// >4 个源：水平 UIScrollView 胶囊按钮 + 右缘 12pt 渐隐提示可横滑。
		CGFloat x = 8, gap = 5, chipH = kSourceBarHeight - 9, chipY = 4;
		for (NSInteger i = 0; i < (NSInteger)[names count]; i++) {
			NSString *title = names[i];
			UIFont *f = MHFontBold(12.5);
			CGSize sz = [title sizeWithFont:f];
			CGFloat cw = sz.width + 20;
			UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
			b.frame = CGRectMake(x, chipY, cw, chipH);
			[b setTitle:title forState:UIControlStateNormal];
			b.titleLabel.font = f;
			b.tag = i;
			[b addTarget:self action:@selector(sourceTapped:)
				forControlEvents:UIControlEventTouchUpInside];
			[_sourceBar addSubview:b];
			[_sourceButtons addObject:b];
			x += cw + gap;
		}
		_sourceBar.contentSize = CGSizeMake(x + 8, kSourceBarHeight);
		_scrollFade.hidden = NO;
	}
	[self refreshSourceChips];
}

- (NSInteger)selectedTag
{
	if (_showingBriefing)
		return 0;
	if (_selectedSourceId == nil)
		return 1;
	for (NSInteger i = 0; i < (NSInteger)[_feedSources count]; i++) {
		MHFeedSource *s = _feedSources[i];
		if ([s.sourceId isEqualToString:_selectedSourceId])
			return i + 2;
	}
	return 0;
}

- (void)refreshSourceChips
{
	NSInteger sel = [self selectedTag];

	if (_segmented != nil) {
		if (sel >= 0 && sel < (NSInteger)_segmented.numberOfSegments)
			_segmented.selectedSegmentIndex = sel;
		return;
	}

	for (NSInteger i = 0; i < (NSInteger)[_sourceButtons count]; i++) {
		UIButton *b = _sourceButtons[i];
		BOOL on = (i == sel);
		if (on) {
			[b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
			[b setBackgroundImage:[MHStyle chipImageWithSize:b.bounds.size radius:6
				topFill:MHColorHex(0x5A87B8) bottomFill:MHColorHex(0x3F6690)
				edge:MHColorHex(0x33557A)] forState:UIControlStateNormal];
		} else {
			[b setTitleColor:MHColorTextBody forState:UIControlStateNormal];
			[b setBackgroundImage:[MHStyle chipImageWithSize:b.bounds.size radius:6
				topFill:MHColorHex(0xF7F9FB) bottomFill:MHColorHex(0xEDF0F4)
				edge:MHColorHex(0xB8C0CB)] forState:UIControlStateNormal];
		}
	}
}

- (void)segmentChanged:(UISegmentedControl *)seg
{
	NSInteger tag = seg.selectedSegmentIndex;
	[self applySourceTag:tag];
}

- (void)sourceTapped:(UIButton *)sender
{
	[self applySourceTag:sender.tag];
}

- (void)applySourceTag:(NSInteger)tag
{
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

- (void)scrollViewDidScroll:(UIScrollView *)scrollView
{
	if (scrollView != _sourceBar || _scrollFade.hidden)
		return;
	CGFloat maxX = MAX(0, _sourceBar.contentSize.width - _sourceBar.bounds.size.width);
	CGFloat remain = maxX - _sourceBar.contentOffset.x;
	_scrollFade.alpha = (remain > 8.0) ? 1.0 : 0.0;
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

#pragma mark - 行高预计算（O(1) heightForRow）

- (NSString *)primaryTextForRow:(NSInteger)row
{
	if (_showingBriefing)
		return ((MHBriefingItem *)_displayBriefingItems[row]).title;
	return ((MHFeedEpisode *)_displayEpisodes[row]).title;
}

- (NSString *)secondaryTextForRow:(NSInteger)row
{
	if (_showingBriefing) {
		MHBriefingItem *item = _displayBriefingItems[row];
		NSString *summary = item.summary;
		if ([summary length] == 0)
			summary = [item bodyText];
		NSString *host = [item sourceHost];
		return [host length] > 0 ?
			[NSString stringWithFormat:@"%@ · %@", item.category ?: @"", host] : (item.category ?: @"");
	}
	MHFeedEpisode *ep = _displayEpisodes[row];
	return [NSString stringWithFormat:@"%@ · %@ · %@",
		ep.sourceName ?: @"", ep.publishedDay ?: @"", ep.durationLine ?: @""];
}

// 在模型构建时一次性算好每行高度并缓存：标题 1–2 行 + 副标 1 行 + 上下留白。
// 单行标题（如 "Meet Skydive"）得到 58pt，两行标题得到 76pt，不再统一 64pt 留大块空白。
- (void)recomputeRowMetrics
{
	NSMutableArray *arr = [NSMutableArray array];
	UIFont *titleFont = MHFontBold(kTitleFontSize);
	UIFont *metaFont = MHFontRegular(kMetaFontSize);

	NSInteger count = _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
	// 行内文本可用宽：屏幕 320 - 左右边距 12*2 - 内边距 15*2 - 右侧箭头/间距 24。
	CGFloat textW = 320.0 - kCellHMargin * 2 - kCellHPadding * 2 - 24.0;

	for (NSInteger i = 0; i < count; i++) {
		NSString *title = [self primaryTextForRow:i] ?: @"";
		CGSize ts = [title sizeWithFont:titleFont
			constrainedToSize:CGSizeMake(textW, 40.0)
			lineBreakMode:NSLineBreakByTruncatingTail];
		CGFloat titleH = ceilf(ts.height);
		CGFloat metaH = ceilf(metaFont.lineHeight);

		MHNewsRowMetrics *m = [[MHNewsRowMetrics alloc] init];
		m.height = 9.0 + titleH + 3.0 + metaH + 9.0;
		if (m.height < 56.0)
			m.height = 56.0;
		[arr addObject:m];
	}
	_rowMetrics = arr;
}

#pragma mark - 渲染

- (void)render
{
	MHDataStore *store = [MHDataStore shared];
	if (_showingBriefing) {
		MHBriefing *b = store.briefing;
		_displayBriefingItems = b.items ?: @[];
		_displayEpisodes = @[];
	} else {
		NSMutableArray *eps = [NSMutableArray array];
		for (MHFeedEpisode *ep in store.feedEpisodes) {
			if (_selectedSourceId == nil ||
				[ep.sourceId isEqualToString:_selectedSourceId])
				[eps addObject:ep];
		}
		_displayEpisodes = eps;
		_displayBriefingItems = @[];
	}

	NSInteger count = _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
	self.navigationItem.title = [NSString stringWithFormat:@"资讯 · %ld 条", (long)count];

	[self recomputeRowMetrics];
	[self updateNavItems];
	[_tableView reloadData];

	BOOL empty = (count == 0);
	_stateView.hidden = !empty;
	if (empty) {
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
		} else if (_showingBriefing) {
			if (store.briefingState == MHConnectionStateError) {
				[_stateView configureMode:MHStateViewModeError
					title:@"今日资讯加载失败"
					message:(store.briefingError ?: @"请检查网络或密钥")
					primaryTitle:@"重试"
					primaryTarget:self
					primaryAction:@selector(retryLoad)
					secondaryTitle:@"去设置"
					secondaryTarget:self
					secondaryAction:@selector(openSettingsPage)];
			} else if (store.briefingLoading) {
				[_stateView configureMode:MHStateViewModeLoading
					title:@"正在获取今日资讯…"
					message:nil
					primaryTitle:nil primaryTarget:nil primaryAction:NULL
					secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
			} else {
				[_stateView configureMode:MHStateViewModeEmpty
					title:@"暂无今日资讯"
					message:@"下拉刷新或稍后再试"
					primaryTitle:@"立即刷新"
					primaryTarget:self
					primaryAction:@selector(retryLoad)
					secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
			}
		} else {
			if ([store.feedsError length] > 0) {
				[_stateView configureMode:MHStateViewModeError
					title:@"订阅内容加载失败"
					message:store.feedsError
					primaryTitle:@"重试"
					primaryTarget:self
					primaryAction:@selector(retryLoad)
					secondaryTitle:@"去设置"
					secondaryTarget:self
					secondaryAction:@selector(openSettingsPage)];
			} else if (store.feedsLoading) {
				[_stateView configureMode:MHStateViewModeLoading
					title:@"正在拉取订阅内容…"
					message:nil
					primaryTitle:nil primaryTarget:nil primaryAction:NULL
					secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
			} else {
				[_stateView configureMode:MHStateViewModeEmpty
					title:@"暂无订阅内容"
					message:@"点击下方按钮同步订阅源"
					primaryTitle:@"同步订阅"
					primaryTarget:self
					primaryAction:@selector(doSync:)
					secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
			}
		}
	}
}

- (void)retryLoad
{
	[self pullToRefresh:nil];
}

- (void)openQRImport
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenQRScanner" object:nil];
}

- (void)openSettingsPage
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenSettings" object:nil];
}

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return (NSInteger)[_rowMetrics count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	// O(1)：直接返回预计算缓存值，不在滚动回调里做文本测量。
	if (indexPath.row >= 0 && indexPath.row < (NSInteger)[_rowMetrics count])
		return ((MHNewsRowMetrics *)_rowMetrics[indexPath.row]).height;
	return 64.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHNewsRow";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
		cell.textLabel.font = MHFontBold(kTitleFontSize);
		cell.textLabel.numberOfLines = 2;
		cell.textLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		cell.detailTextLabel.font = MHFontRegular(kMetaFontSize);
		cell.detailTextLabel.numberOfLines = 1;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
	}

	NSInteger count = _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
	if (indexPath.row < 0 || indexPath.row >= count)
		return cell;

	cell.textLabel.text = [self primaryTextForRow:indexPath.row];
	cell.detailTextLabel.text = [self secondaryTextForRow:indexPath.row];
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
			initWithItems:_displayBriefingItems currentIndex:indexPath.row date:briefing.date];
		[self.navigationController pushViewController:vc animated:YES];
	} else {
		if (indexPath.row >= (NSInteger)[_displayEpisodes count])
			return;
		FeedDetailViewController *vc = [[FeedDetailViewController alloc]
			initWithEpisodes:_displayEpisodes currentIndex:indexPath.row];
		[self.navigationController pushViewController:vc animated:YES];
	}
}

@end
