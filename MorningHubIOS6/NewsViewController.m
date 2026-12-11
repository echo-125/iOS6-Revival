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

static const CGFloat kSourceBarHeight = 38.0;
static const CGFloat kNewsRowHeight = 108.0;
static const CGFloat kCategoryBarWidth = 3.0;

#pragma mark - 早报报纸 Cell

@interface MHNewsCell : UITableViewCell
@property (nonatomic, strong) UIView *categoryBar;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UIView *rule;
@end

@implementation MHNewsCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = MHColorCardDark;

		UIView *sel = [[UIView alloc] initWithFrame:self.bounds];
		sel.opaque = YES;
		sel.backgroundColor = MHColorCardSelected;
		sel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		self.selectedBackgroundView = sel;

		CGFloat w = 320.0;
		_categoryBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kCategoryBarWidth, kNewsRowHeight)];
		_categoryBar.opaque = YES;
		[self.contentView addSubview:_categoryBar];

		_metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 10, w - 23, 15)];
		_metaLabel.font = MHFontRegular(12.0);
		_metaLabel.backgroundColor = MHColorCardDark;
		_metaLabel.opaque = YES;
		[self.contentView addSubview:_metaLabel];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 28, w - 25, 42)];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.numberOfLines = 2;
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_titleLabel];

		_summaryLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 72, w - 25, 26)];
		_summaryLabel.font = MHFontRegular(13.5);
		_summaryLabel.numberOfLines = 2;
		_summaryLabel.textColor = MHColorTextMuted;
		_summaryLabel.backgroundColor = MHColorCardDark;
		_summaryLabel.opaque = YES;
		_summaryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_summaryLabel];

		_rule = [[UIView alloc] initWithFrame:CGRectMake(13, kNewsRowHeight - 1, w - 13, 1)];
		_rule.backgroundColor = MHColorBorderDark;
		_rule.opaque = YES;
		_rule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_rule];
	}
	return self;
}

- (void)configureWithItem:(MHBriefingItem *)item
{
	UIColor *catColor = [MHStyle categoryColor:item.category];
	_categoryBar.backgroundColor = catColor;
	NSString *source = [item sourceHost];
	_metaLabel.text = [source length] > 0 ?
		[NSString stringWithFormat:@"%@ · %@", item.category, source] : item.category;
	_metaLabel.textColor = catColor;
	_titleLabel.text = item.title;
	NSString *summary = item.summary;
	if ([summary length] == 0)
		summary = [item bodyText];
	if ([summary length] > 60)
		summary = [[summary substringToIndex:60] stringByAppendingString:@"…"];
	_summaryLabel.text = summary;
}

@end

#pragma mark - 订阅单集 Cell

@interface MHFeedCell : UITableViewCell
@property (nonatomic, strong) UIView *bar;
@property (nonatomic, strong) UILabel *metaLabel;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UIView *rule;
@end

@implementation MHFeedCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = MHColorCardDark;
		UIView *sel = [[UIView alloc] initWithFrame:self.bounds];
		sel.opaque = YES;
		sel.backgroundColor = MHColorCardSelected;
		sel.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
		self.selectedBackgroundView = sel;

		CGFloat w = 320.0;
		_bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kCategoryBarWidth, kNewsRowHeight)];
		_bar.backgroundColor = MHColorAccent;
		_bar.opaque = YES;
		[self.contentView addSubview:_bar];

		_metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 8, w - 23, 16)];
		_metaLabel.font = MHFontRegular(12.0);
		_metaLabel.textColor = MHColorTextMuted;
		_metaLabel.backgroundColor = MHColorCardDark;
		_metaLabel.opaque = YES;
		[self.contentView addSubview:_metaLabel];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 26, w - 25, 42)];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.numberOfLines = 2;
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_titleLabel];

		_summaryLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 70, w - 25, 28)];
		_summaryLabel.font = MHFontRegular(13.5);
		_summaryLabel.numberOfLines = 2;
		_summaryLabel.textColor = MHColorTextMuted;
		_summaryLabel.backgroundColor = MHColorCardDark;
		_summaryLabel.opaque = YES;
		_summaryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_summaryLabel];

		_rule = [[UIView alloc] initWithFrame:CGRectMake(13, kNewsRowHeight - 1, w - 13, 1)];
		_rule.backgroundColor = MHColorBorderDark;
		_rule.opaque = YES;
		_rule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_rule];
	}
	return self;
}

- (void)configureWithEpisode:(MHFeedEpisode *)ep
{
	_bar.backgroundColor = [MHStyle categoryColor:ep.sourceName];
	_metaLabel.text = [NSString stringWithFormat:@"%@ · %@ · %@ · %@",
		ep.sourceName ?: @"", ep.publishedDay ?: @"", ep.durationLine ?: @"", ep.transcriptBadge ?: @""];
	_titleLabel.text = ep.title;
	NSString *summary = ep.summary;
	if ([summary length] > 60)
		summary = [[summary substringToIndex:60] stringByAppendingString:@"…"];
	_summaryLabel.text = summary;
	_rule.backgroundColor = MHColorBorderDark;
}

@end

#pragma mark - 主控制器

@interface NewsViewController () <UITableViewDataSource, UITableViewDelegate, UIAlertViewDelegate,
	UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *sourceBar;
@property (nonatomic, strong) NSMutableArray *sourceButtons;
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@property (nonatomic, assign) BOOL showingBriefing;     // YES=今日早报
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
	self.view.backgroundColor = MHColorPageDark;

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	_showingBriefing = YES;
	_sourceButtons = [NSMutableArray array];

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
	[_sourceBar addSubview:barRule];

	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, kSourceBarHeight, w, h - kSourceBarHeight) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = kNewsRowHeight;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	_emptyLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, kSourceBarHeight + 60, w - 40, 60)];
	_emptyLabel.font = MHFontRegular(13.5);
	_emptyLabel.textColor = MHColorTextMuted;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.backgroundColor = MHColorPageDark;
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

	for (UIButton *b in _sourceButtons)
		[b removeFromSuperview];
	[_sourceButtons removeAllObjects];

	NSMutableArray *names = [NSMutableArray arrayWithObjects:@"今日早报", @"全部订阅", nil];
	for (MHFeedSource *s in _feedSources)
		[names addObject:s.name ?: s.sourceId];

	CGFloat x = 8, gap = 6, chipH = 26, chipY = (kSourceBarHeight - 1 - chipH) / 2.0;
	for (NSInteger i = 0; i < (NSInteger)[names count]; i++) {
		NSString *title = names[i];
		UIFont *f = MHFontMedium(12.5);
		CGSize sz = [title sizeWithFont:f];
		CGFloat cw = MAX(52, sz.width + 22);
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(x, chipY, cw, chipH);
		[b setTitle:title forState:UIControlStateNormal];
		b.titleLabel.font = f;
		// tag: 0=今日早报, 1=全部订阅, >=2=第 (tag-2) 个源
		b.tag = i;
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
	for (NSInteger i = 0; i < (NSInteger)[_sourceButtons count]; i++) {
		UIButton *b = _sourceButtons[i];
		BOOL on = (i == selectedTag);
		[b setTitleColor:(on ? MHColorHex(0x0F172A) : MHColorHex(0xB6C0CE))
			forState:UIControlStateNormal];
		[b setBackgroundImage:[MHStyle roundedImageWithSize:b.bounds.size
			radius:b.bounds.size.height / 2.0
			fill:(on ? MHColorAccent : MHColorHex(0x27303D))
			border:(on ? nil : MHColorBorderDark) borderWidth:(on ? 0 : 1)]
			forState:UIControlStateNormal];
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

	// 只改 navigationItem.title，底栏标签恒为「资讯」。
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

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return _showingBriefing ? (NSInteger)[_displayBriefingItems count]
		: (NSInteger)[_displayEpisodes count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (_showingBriefing) {
		static NSString *cid = @"MHNewsCell";
		MHNewsCell *cell = (MHNewsCell *)[tableView dequeueReusableCellWithIdentifier:cid];
		if (cell == nil)
			cell = [[MHNewsCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
		if (indexPath.row < (NSInteger)[_displayBriefingItems count])
			[cell configureWithItem:_displayBriefingItems[indexPath.row]];
		return cell;
	}
	static NSString *fid = @"MHFeedCell";
	MHFeedCell *cell = (MHFeedCell *)[tableView dequeueReusableCellWithIdentifier:fid];
	if (cell == nil)
		cell = [[MHFeedCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:fid];
	if (indexPath.row < (NSInteger)[_displayEpisodes count])
		[cell configureWithEpisode:_displayEpisodes[indexPath.row]];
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
