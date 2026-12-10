#import "NewsViewController.h"

#import "BriefingDetailViewController.h"
#import "BroadcastScriptViewController.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "MHToast.h"

static const CGFloat kFilterBarHeight = 36.0;
static const CGFloat kNewsRowHeight = 108.0;
static const CGFloat kCategoryBarWidth = 3.0;

#pragma mark - 分类筛选

// 后端给的 category 是自由字符串（实测有 "AI/大模型" 与 "科技数码/开发工程" 两种），
// 这里把它归一成 4 个筛选桶。匹配顺序即优先级，必须写死：
//   AI/大模型  >  数码硬件  >  工程/行业  >  其它（归到工程/行业）
// 所以 "科技数码/开发工程" 会落进「数码硬件」——这是刻意的，
// 否则同一篇稿子会同时出现在两个桶里，用户点哪个都看到重复内容。
typedef NS_ENUM(NSInteger, MHNewsBucket) {
	MHNewsBucketAll = 0,
	MHNewsBucketAIModel,
	MHNewsBucketHardware,
	MHNewsBucketEngineering
};

static MHNewsBucket MHBucketForCategory(NSString *category)
{
	NSString *c = [category lowercaseString];
	if ([c rangeOfString:@"ai"].location != NSNotFound ||
		[c rangeOfString:@"模型"].location != NSNotFound)
		return MHNewsBucketAIModel;
	if ([c rangeOfString:@"数码"].location != NSNotFound ||
		[c rangeOfString:@"硬件"].location != NSNotFound ||
		[c rangeOfString:@"芯片"].location != NSNotFound)
		return MHNewsBucketHardware;
	return MHNewsBucketEngineering;
}

static NSString *MHBucketTitle(MHNewsBucket bucket)
{
	switch (bucket) {
		case MHNewsBucketAIModel:     return @"AI/大模型";
		case MHNewsBucketHardware:    return @"数码硬件";
		case MHNewsBucketEngineering: return @"工程/行业";
		default:                      return @"全部";
	}
}

#pragma mark - 报纸行 Cell

@interface MHNewsCell : UITableViewCell
@property (nonatomic, strong) UIView *categoryBar;
@property (nonatomic, strong) UILabel *metaLabel;      // 分类 · 来源
@property (nonatomic, strong) UILabel *titleLabel;     // 15pt 粗体，2 行
@property (nonatomic, strong) UILabel *summaryLabel;   // 12pt，2 行
@property (nonatomic, strong) UIView *rule;            // 底部 1px 细线
@end

@implementation MHNewsCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		// 全暗黑：cell / contentView / 所有子 label 统一 #1B212C + opaque，
		// 选中态用 #242D3C（MHStyle 里统一定义），杜绝任何白块。
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = MHColorCardDark;

		UIView *sel = [[UIView alloc] initWithFrame:self.bounds];
		sel.opaque = YES;
		sel.backgroundColor = MHColorCardSelected;
		sel.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		self.selectedBackgroundView = sel;

		CGFloat w = 320.0;

		// 左侧 3pt 分类亮色竖条
		_categoryBar = [[UIView alloc] initWithFrame:
			CGRectMake(0, 0, kCategoryBarWidth, kNewsRowHeight)];
		_categoryBar.opaque = YES;
		[self.contentView addSubview:_categoryBar];

		// 分类 / 来源：12pt
		_metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 10, w - 13 - 10, 15)];
		_metaLabel.font = MHFontRegular(12.0);
		_metaLabel.backgroundColor = MHColorCardDark;
		_metaLabel.opaque = YES;
		[self.contentView addSubview:_metaLabel];

		// 标题：16pt 粗体 #F1F5F9，最多 2 行
		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 28, w - 13 - 12, 42)];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.numberOfLines = 2;
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_titleLabel];

		// 摘要：13.5pt #94A3B8，最多 2 行，底部留 10pt 余白（108 - 72 - 26 = 10）
		_summaryLabel = [[UILabel alloc] initWithFrame:CGRectMake(13, 72, w - 13 - 12, 26)];
		_summaryLabel.font = MHFontRegular(13.5);
		_summaryLabel.numberOfLines = 2;
		_summaryLabel.textColor = MHColorTextMuted;
		_summaryLabel.backgroundColor = MHColorCardDark;
		_summaryLabel.opaque = YES;
		_summaryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_summaryLabel];

		// 底部分割线 #293241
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

	// 摘要优先用 summary（编辑压过的短句）；旧数据只有 detail 时退回它。
	NSString *summary = item.summary;
	if ([summary length] == 0)
		summary = [item bodyText];
	// 摘要显示 2 行，13.5pt 在 295pt 宽下约每行 21 字，两行约 42 字，
	// 截到 60 字留出省略余量（多出的由 label 自己省略，不预先砍断句子）。
	if ([summary length] > 60)
		summary = [[summary substringToIndex:60] stringByAppendingString:@"…"];
	_summaryLabel.text = summary;
}

@end

#pragma mark - 主控制器

@interface NewsViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UIView *filterBar;
@property (nonatomic, strong) NSMutableArray *filterButtons;   // UIButton
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;

@property (nonatomic, assign) MHNewsBucket bucket;
@property (nonatomic, strong) NSArray *filteredItems;          // MHBriefingItem

@end

@implementation NewsViewController

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"资讯";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	_bucket = MHNewsBucketAll;
	_filterButtons = [NSMutableArray array];

	// --- 顶部紧凑分类筛选栏 ---
	_filterBar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, kFilterBarHeight)];
	_filterBar.opaque = YES;
	_filterBar.backgroundColor = MHColorHex(0x1B212C);
	_filterBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_filterBar];

	// 底部 1px 分割线，把筛选栏和列表分开（用 #293241，与全 App 一致）。
	UIView *barRule = [[UIView alloc] initWithFrame:
		CGRectMake(0, kFilterBarHeight - 1, w, 1)];
	barRule.backgroundColor = MHColorBorderDark;
	barRule.opaque = YES;
	barRule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_filterBar addSubview:barRule];

	NSArray *titles = @[MHBucketTitle(MHNewsBucketAll),
		MHBucketTitle(MHNewsBucketAIModel),
		MHBucketTitle(MHNewsBucketHardware),
		MHBucketTitle(MHNewsBucketEngineering)];

	CGFloat pad = 10.0, gap = 6.0;
	CGFloat chipH = 24.0;
	CGFloat chipY = (kFilterBarHeight - 1 - chipH) / 2.0;

	// 四个胶囊按内容宽度排布；剩余宽度平均分配，不做滚动视图（320pt 放得下）。
	NSMutableArray *widths = [NSMutableArray array];
	CGFloat total = pad * 2 + gap * ([titles count] - 1);
	for (NSString *t in titles) {
		UIFont *f = MHFontMedium(12.0);
		CGSize s = [t sizeWithFont:f];
		CGFloat cw = s.width + 20.0;
		if (cw < 52)
			cw = 52;
		[widths addObject:@(cw)];
		total += cw;
	}
	CGFloat slack = (w - total);
	if (slack < 0)
		slack = 0;
	CGFloat extra = ([titles count] > 0) ? slack / [titles count] : 0;

	CGFloat x = pad;
	for (NSInteger i = 0; i < [titles count]; i++) {
		CGFloat cw = [widths[i] doubleValue] + extra;
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(x, chipY, cw, chipH);
		[b setTitle:titles[i] forState:UIControlStateNormal];
		b.titleLabel.font = MHFontMedium(12.0);
		b.tag = i;
		[b addTarget:self action:@selector(filterTapped:)
			forControlEvents:UIControlEventTouchUpInside];
		[_filterBar addSubview:b];
		[_filterButtons addObject:b];
		x += cw + gap;
	}

	// --- 列表（占满剩余高度） ---
	CGFloat tableTop = kFilterBarHeight;
	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, tableTop, w, h - tableTop) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = kNewsRowHeight;      // 固定行高，不实现 heightForRow
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	// 空态 / 加载态提示（居中，不参与「有内容」断言——断言会跳过 hidden 视图）。
	_emptyLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(20, tableTop + 60, w - 40, 60)];
	_emptyLabel.font = MHFontRegular(13.5);
	_emptyLabel.textColor = MHColorTextMuted;
	_emptyLabel.textAlignment = NSTextAlignmentCenter;
	_emptyLabel.numberOfLines = 0;
	_emptyLabel.backgroundColor = MHColorPageDark;
	_emptyLabel.opaque = YES;
	_emptyLabel.hidden = YES;
	_emptyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_emptyLabel];

	// --- 导航栏右上角：「播报稿」入口 ---
	// 「阅读完整播报稿」本轮从早报首页搬到这里——资讯页是文字阅读场景，
	// 逐字稿放这儿比放在首页更合理，首页因此可以只留 2 张卡片。
	// 用深岩灰 tintColor（继承自 RootViewController 的导航栏配置）。
	UIBarButtonItem *scriptItem = [[UIBarButtonItem alloc] initWithTitle:@"播报稿"
		style:UIBarButtonItemStyleBordered target:self
		action:@selector(openBroadcastScript:)];
	self.navigationItem.rightBarButtonItem = scriptItem;

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(briefingDidUpdate:)
		name:MHBriefingDidUpdateNotification object:nil];

	[self refreshFilterChips];
	[self render];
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

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	// 每次都从 store 拉：别的页可能刚刷新过数据。
	[self render];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 筛选

- (NSString *)currentFilter
{
	return MHBucketTitle(_bucket);
}

- (void)refreshFilterChips
{
	for (NSInteger i = 0; i < [_filterButtons count]; i++) {
		UIButton *b = _filterButtons[i];
		BOOL on = ((MHNewsBucket)i == _bucket);
		[b setTitleColor:(on ? MHColorHex(0x0F172A) : MHColorHex(0xB6C0CE))
			forState:UIControlStateNormal];
		[b setBackgroundImage:[MHStyle roundedImageWithSize:b.bounds.size
			radius:b.bounds.size.height / 2.0
			fill:(on ? MHColorAccent : MHColorHex(0x27303D))
			border:(on ? nil : MHColorBorderDark)
			borderWidth:(on ? 0 : 1)] forState:UIControlStateNormal];
	}
}

- (void)filterTapped:(id)sender
{
	UIButton *b = (UIButton *)sender;
	MHNewsBucket bucket = (MHNewsBucket)b.tag;
	if (bucket == _bucket)
		return;
	_bucket = bucket;
	[self refreshFilterChips];
	[self render];
	MHLog(@"资讯 筛选切换: %@", MHBucketTitle(_bucket));
}

#pragma mark - 渲染

- (void)render
{
	MHBriefing *briefing = [MHDataStore shared].briefing;
	NSArray *all = briefing.items ?: @[];

	if (_bucket == MHNewsBucketAll) {
		_filteredItems = all;
	} else {
		NSMutableArray *picked = [NSMutableArray array];
		for (MHBriefingItem *item in all) {
			if (MHBucketForCategory(item.category) == _bucket)
				[picked addObject:item];
		}
		_filteredItems = picked;
	}

	// **关键**：只改 navigationItem.title，绝不改 self.title。
	// UIViewController.title 同时被 UITabBarItem 和 UINavigationItem 用作标题来源，
	// 一旦写成 "资讯 · 10 条"，底栏标签也会变成 "资讯 · 10 条"（上一轮真机就是
	// 底栏被撑成 "资讯 · 10 条" 覆盖掉了简洁的 "资讯"）。
	// navigationItem.title 只影响导航栏，底栏仍取 self.title = @"资讯"。
	self.navigationItem.title = [NSString stringWithFormat:@"资讯 · %lu 条",
		(unsigned long)[_filteredItems count]];

	[_tableView reloadData];

	if ([_filteredItems count] > 0) {
		_emptyLabel.hidden = YES;
		return;
	}

	// 空态：区分「还没数据」和「这个分类确实没有」。
	MHDataStore *store = [MHDataStore shared];
	NSString *text = nil;
	if (briefing == nil) {
		if (store.briefingState == MHConnectionStateLoading)
			text = @"正在获取今日资讯…";
		else if ([store.briefingError length] > 0)
			text = store.briefingError;
		else
			text = @"暂无资讯";
	} else {
		text = [NSString stringWithFormat:@"「%@」分类下暂无资讯\n试试左上角的「全部」",
			MHBucketTitle(_bucket)];
	}
	_emptyLabel.text = text;
	_emptyLabel.hidden = NO;
}

- (void)briefingDidUpdate:(NSNotification *)note
{
	[self render];
}

#pragma mark - 表格

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_filteredItems count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cellId = @"MHNewsCell";
	MHNewsCell *cell = (MHNewsCell *)[tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil)
		cell = [[MHNewsCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cellId];

	if (indexPath.row < (NSInteger)[_filteredItems count])
		[cell configureWithItem:_filteredItems[indexPath.row]];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];

	if (indexPath.row >= (NSInteger)[_filteredItems count])
		return;

	MHBriefing *briefing = [MHDataStore shared].briefing;
	BriefingDetailViewController *vc = [[BriefingDetailViewController alloc]
		initWithItem:_filteredItems[indexPath.row] date:briefing.date];
	[self.navigationController pushViewController:vc animated:YES];
}

@end
