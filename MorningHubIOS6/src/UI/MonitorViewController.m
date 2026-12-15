#import "MonitorViewController.h"

#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "MHToast.h"

// Tab 4｜监控（v1.1 原生 iOS 6 重构）
//
// 结构（全部系统原生控件）：
//   * 顶部一条状态横幅（level 色点 + 文案 + 右侧计数/时间）——用系统色小圆点，
//     不再画渐变胶囊/描边底图；
//   * 4 个指标磁贴：仍是 2×2 的轻量 UIView（白底 + 系统 1px 边 + 原生 UIProgressView），
//     进度条用系统 UIProgressView（原生细条 + 系统蓝/橙/红），比自绘烘焙图更省内存；
//   * 下方系统原生 UITableView（Plain）列出 服务 / 容器 / 内容服务 三组。

static const CGFloat kSideMargin = 12.0;
static const CGFloat kTileGap = 8.0;
static const CGFloat kTileHeight = 58.0;
static const CGFloat kRowHeight = 52.0;

#pragma mark - 指标磁贴（原生 UIProgressView）

@interface MHMetricTile : UIView
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UIProgressView *bar;
- (void)configureName:(NSString *)name
              subText:(NSString *)subText
          percentText:(NSString *)percentText
             fraction:(CGFloat)fraction
                color:(UIColor *)color;
@end

@implementation MHMetricTile

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;
		self.layer.borderColor = [MHColorBorderDark CGColor];
		self.layer.borderWidth = 0.5;

		CGFloat w = frame.size.width;

		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 6, 60, 15)];
		_nameLabel.font = MHFontRegular(12.0);
		_nameLabel.textColor = MHColorTextMuted;
		_nameLabel.backgroundColor = MHColorCardDark;
		_nameLabel.opaque = YES;
		[self addSubview:_nameLabel];

		CGFloat subW = w - 10.0 - 58.0;
		if (subW < 56) subW = 56;
		_subLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 10 - subW, 6, subW, 15)];
		_subLabel.font = MHFontRegular(11.0);
		_subLabel.textColor = MHColorTextMuted;
		_subLabel.textAlignment = NSTextAlignmentRight;
		_subLabel.backgroundColor = MHColorCardDark;
		_subLabel.opaque = YES;
		_subLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		_subLabel.adjustsFontSizeToFitWidth = YES;
		_subLabel.minimumScaleFactor = 0.72;
		_subLabel.lineBreakMode = NSLineBreakByClipping;
		[self addSubview:_subLabel];

		_valueLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 20, 120, 24)];
		_valueLabel.font = MHFontBold(19.0);
		_valueLabel.textColor = MHColorTextTitle;
		_valueLabel.backgroundColor = MHColorCardDark;
		_valueLabel.opaque = YES;
		[self addSubview:_valueLabel];

		// 原生 UIProgressView（系统细条 + 轨道色）
		_bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
		_bar.frame = CGRectMake(10, 46, w - 20, 8);
		_bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_bar.progressTintColor = MHColorBlue;
		_bar.trackTintColor = MHColorHex(0xD1D3D9);
		_bar.progress = 0;
		[self addSubview:_bar];
	}
	return self;
}

- (void)configureName:(NSString *)name
              subText:(NSString *)subText
          percentText:(NSString *)percentText
             fraction:(CGFloat)fraction
                color:(UIColor *)color
{
	_nameLabel.text = name;
	_subLabel.text = subText ?: @"";
	_valueLabel.text = percentText;
	_valueLabel.textColor = color ?: MHColorTextTitle;

	if (fraction < 0) fraction = 0;
	if (fraction > 1) fraction = 1;
	_bar.progress = (float)fraction;
	if (color != nil)
		_bar.progressTintColor = color;
}

@end

#pragma mark - 状态徽标（系统色文字，无胶囊底图）

@interface MHBadgeView : UILabel
- (void)configureText:(NSString *)text good:(BOOL)good;
@end

@implementation MHBadgeView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.font = MHFontRegular(12.5);
		self.textAlignment = NSTextAlignmentRight;
		self.backgroundColor = [UIColor clearColor];
		self.opaque = NO;
	}
	return self;
}

- (void)configureText:(NSString *)text good:(BOOL)good
{
	self.text = text;
	self.textColor = good ? MHColorGreenLight : MHColorRed;
}

@end

#pragma mark - 服务 / 容器行（系统 Subtitle cell）

@interface MHTelemetryCell : UITableViewCell
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) MHBadgeView *statusBadge;
@end

@implementation MHTelemetryCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		[MHStyle applyDarkThemeToCell:self];
		self.textLabel.font = MHFontBold(15.0);
		self.detailTextLabel.font = MHFontRegular(12.5);
		self.textLabel.backgroundColor = MHColorCardDark;
		self.detailTextLabel.backgroundColor = MHColorCardDark;

		_statusBadge = [[MHBadgeView alloc] initWithFrame:CGRectMake(0, 0, 86, 20)];
		self.accessoryView = _statusBadge;

		_nameLabel = self.textLabel;
		_detailLabel = self.detailTextLabel;
	}
	return self;
}

@end

#pragma mark - 主控制器

@interface MonitorViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UIView *statusBanner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UILabel *statusRightLabel;
@property (nonatomic, strong) UILabel *alertLabel;
@property (nonatomic, assign) CGFloat bannerHeight;

@property (nonatomic, strong) MHMetricTile *cpuTile;
@property (nonatomic, strong) MHMetricTile *memTile;
@property (nonatomic, strong) MHMetricTile *swapTile;
@property (nonatomic, strong) MHMetricTile *diskTile;

@property (nonatomic, strong) UILabel *loadLabel;
@property (nonatomic, strong) UILabel *refreshLabel;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *services;
@property (nonatomic, strong) NSArray *containers;
@property (nonatomic, strong) NSArray *contentServices;
@property (nonatomic, assign) BOOL pollingSuspendedByParent;

@end

@implementation MonitorViewController

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"监控";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(manualRefresh)];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// --- 顶部状态横幅（白底 + 系统细边） ---
	_bannerHeight = 40.0;
	_statusBanner = [[UIView alloc] initWithFrame:
		CGRectMake(kSideMargin, 10, w - kSideMargin * 2, _bannerHeight)];
	_statusBanner.opaque = YES;
	_statusBanner.backgroundColor = MHColorCardDark;
	_statusBanner.layer.borderColor = [MHColorBorderDark CGColor];
	_statusBanner.layer.borderWidth = 0.5;
	_statusBanner.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_statusBanner];

	_statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, 140, 24)];
	_statusLabel.font = MHFontBold(15.0);
	_statusLabel.textColor = MHColorTextTitle;
	_statusLabel.backgroundColor = MHColorCardDark;
	_statusLabel.opaque = YES;
	_statusLabel.text = @"等待数据…";
	[_statusBanner addSubview:_statusLabel];

	_statusRightLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(_statusBanner.bounds.size.width - 12 - 190, 10, 190, 20)];
	_statusRightLabel.font = MHFontRegular(12.0);
	_statusRightLabel.textColor = MHColorTextMuted;
	_statusRightLabel.textAlignment = NSTextAlignmentRight;
	_statusRightLabel.backgroundColor = MHColorCardDark;
	_statusRightLabel.opaque = YES;
	_statusRightLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_statusBanner addSubview:_statusRightLabel];

	_alertLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kSideMargin + 4, 10 + _bannerHeight + 4, w - kSideMargin * 2 - 8, 16)];
	_alertLabel.font = MHFontRegular(12.0);
	_alertLabel.textColor = MHColorOrange;
	_alertLabel.backgroundColor = MHColorPageDark;
	_alertLabel.opaque = YES;
	_alertLabel.hidden = YES;
	_alertLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_alertLabel];

	// --- 2x2 磁贴 ---
	CGFloat tilesTop = 56.0;
	CGFloat tileW = (w - kSideMargin * 2 - kTileGap) / 2.0;

	_cpuTile = [[MHMetricTile alloc] initWithFrame:
		CGRectMake(kSideMargin, tilesTop, tileW, kTileHeight)];
	[self.view addSubview:_cpuTile];

	_memTile = [[MHMetricTile alloc] initWithFrame:
		CGRectMake(kSideMargin + tileW + kTileGap, tilesTop, tileW, kTileHeight)];
	[self.view addSubview:_memTile];

	_swapTile = [[MHMetricTile alloc] initWithFrame:
		CGRectMake(kSideMargin, tilesTop + kTileHeight + kTileGap, tileW, kTileHeight)];
	[self.view addSubview:_swapTile];

	_diskTile = [[MHMetricTile alloc] initWithFrame:
		CGRectMake(kSideMargin + tileW + kTileGap,
			tilesTop + kTileHeight + kTileGap, tileW, kTileHeight)];
	[self.view addSubview:_diskTile];

	// --- Load / 刷新行 ---
	_loadLabel = [[UILabel alloc] initWithFrame:CGRectMake(kSideMargin, 182, 180, 16)];
	_loadLabel.font = MHFontRegular(12.0);
	_loadLabel.textColor = MHColorTextMuted;
	_loadLabel.backgroundColor = MHColorPageDark;
	_loadLabel.opaque = YES;
	_loadLabel.text = @"Load 0.00 / 0.00 / 0.00";
	[self.view addSubview:_loadLabel];

	_refreshLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(w - kSideMargin - 140, 182, 140, 16)];
	_refreshLabel.font = MHFontRegular(12.0);
	_refreshLabel.textColor = MHColorTextMuted;
	_refreshLabel.textAlignment = NSTextAlignmentRight;
	_refreshLabel.backgroundColor = MHColorPageDark;
	_refreshLabel.opaque = YES;
	_refreshLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	_refreshLabel.text = @"每 60s 自动";
	[self.view addSubview:_refreshLabel];

	// --- 列表 ---
	CGFloat listTop = 204.0;
	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, listTop, w, h - listTop) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = kRowHeight;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:NO];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(monitorDidUpdate:)
		name:MHMonitorDidUpdateNotification object:nil];

	[self render];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];

	if (!_pollingSuspendedByParent) {
		NSInteger interval = [MHConfig shared].monitorIntervalSec;
		[[MHDataStore shared] startMonitorPollingWithInterval:interval];
	}
	[self render];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	if (!_pollingSuspendedByParent)
		[[MHDataStore shared] stopMonitorPolling];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setPollingEnabled:(BOOL)enabled
{
	_pollingSuspendedByParent = !enabled;
	if (!enabled)
		[[MHDataStore shared] stopMonitorPolling];
}

- (void)monitorDidUpdate:(NSNotification *)note
{
	[self render];
}

#pragma mark - 渲染

- (void)render
{
	MHDataStore *store = [MHDataStore shared];
	MHMonitorSnapshot *snap = store.monitor;

	if (snap == nil) {
		BOOL loading = (store.monitorState == MHConnectionStateLoading);
		BOOL failed = (store.monitorState == MHConnectionStateError);

		_statusLabel.text = loading ? @"加载中…" :
			([store.monitorError length] > 0 ? store.monitorError : @"等待数据…");
		_statusLabel.textColor = failed ? MHColorRed : MHColorTextTitle;
		_statusRightLabel.text = @"";
		_alertLabel.hidden = YES;
		[self layoutBannerAlerts:NO];
		[_tableView reloadData];
		return;
	}

	UIColor *levelColor = [MHStyle levelColorForLevelName:snap.level];

	NSString *levelText = @"● 运行正常";
	if ([snap.level isEqualToString:@"warn"])
		levelText = @"● 有告警";
	else if ([snap.level isEqualToString:@"critical"])
		levelText = @"● 严重告警";
	_statusLabel.text = levelText;
	_statusLabel.textColor = levelColor;

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"HH:mm:ss"];
	NSString *timeText = store.monitorLastUpdate != nil ?
		[df stringFromDate:store.monitorLastUpdate] :
		(snap.collectedAt ?: @"");
	_statusRightLabel.text = [NSString stringWithFormat:@"%ld 服务 · %ld 容器 · %@",
		(long)[snap.services count], (long)[snap.containers count], timeText];

	NSMutableArray *alertParts = [NSMutableArray array];
	NSString *alertText = [snap alertSummary];
	if ([alertText length] > 0)
		[alertParts addObject:alertText];
	for (NSDictionary *iss in snap.serviceIssues) {
		if (![iss isKindOfClass:[NSDictionary class]])
			continue;
		NSString *m = iss[@"message"];
		if ([m length] == 0) m = iss[@"code"];
		if ([m length] > 0) [alertParts addObject:m];
	}
	NSString *mergedAlerts = [alertParts componentsJoinedByString:@"；"];
	if ([mergedAlerts length] > 0) {
		_alertLabel.text = [NSString stringWithFormat:@"告警：%@", mergedAlerts];
		_alertLabel.textColor = levelColor;
		_alertLabel.hidden = NO;
		[self layoutBannerAlerts:YES];
	} else {
		_alertLabel.hidden = YES;
		[self layoutBannerAlerts:NO];
	}

	[_cpuTile configureName:@"CPU"
		subText:[NSString stringWithFormat:@"%ld 核", (long)snap.cpuCount]
		percentText:[NSString stringWithFormat:@"%.1f%%", snap.cpuPercent]
		fraction:snap.cpuPercent / 100.0
		color:[MHStyle levelColorForPercent:snap.cpuPercent]];

	[_memTile configureName:@"内存"
		subText:MHFormatBytesPairCompact(snap.memUsed, snap.memTotal)
		percentText:[NSString stringWithFormat:@"%.1f%%", snap.memPercent]
		fraction:snap.memPercent / 100.0
		color:[MHStyle levelColorForPercent:snap.memPercent]];

	[_swapTile configureName:@"Swap"
		subText:MHFormatBytesPairCompact(snap.swapUsed, snap.swapTotal)
		percentText:(snap.swapTotal > 0 ?
			[NSString stringWithFormat:@"%.1f%%", snap.swapPercent] : @"—")
		fraction:snap.swapPercent / 100.0
		color:[MHStyle levelColorForPercent:snap.swapPercent]];

	[_diskTile configureName:@"系统盘"
		subText:MHFormatBytesPairCompact(snap.diskUsed, snap.diskTotal)
		percentText:[NSString stringWithFormat:@"%.1f%%", snap.diskPercent]
		fraction:snap.diskPercent / 100.0
		color:[MHStyle levelColorForPercent:snap.diskPercent]];

	_loadLabel.text = [NSString stringWithFormat:@"Load %.2f / %.2f / %.2f",
		snap.load1, snap.load5, snap.load15];
	_refreshLabel.text = [NSString stringWithFormat:@"每 %lds 自动",
		(long)[MHConfig shared].monitorIntervalSec];

	_services = snap.services;
	_containers = snap.containers;
	_contentServices = store.contentServices ?: snap.contentServices ?: @[];
	[_tableView reloadData];
}

- (void)manualRefresh
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshMonitor];
	[store refreshServiceStatus];
	[self render];
	[MHToast show:@"正在刷新监控…"];
}

- (void)layoutBannerAlerts:(BOOL)show
{
	CGFloat shift = show ? 18.0 : 0.0;
	CGFloat h = self.view.bounds.size.height;
	CGFloat w = self.view.bounds.size.width;
	CGFloat tileW = (w - kSideMargin * 2 - kTileGap) / 2.0;
	CGFloat tilesTop = 56.0 + shift;

	_cpuTile.frame = CGRectMake(kSideMargin, tilesTop, tileW, kTileHeight);
	_memTile.frame = CGRectMake(kSideMargin + tileW + kTileGap, tilesTop, tileW, kTileHeight);
	_swapTile.frame = CGRectMake(kSideMargin, tilesTop + kTileHeight + kTileGap,
		tileW, kTileHeight);
	_diskTile.frame = CGRectMake(kSideMargin + tileW + kTileGap,
		tilesTop + kTileHeight + kTileGap, tileW, kTileHeight);

	CGFloat loadY = tilesTop + kTileHeight * 2 + kTileGap + 4;
	_loadLabel.frame = CGRectMake(kSideMargin, loadY, 180, 16);
	_refreshLabel.frame = CGRectMake(w - kSideMargin - 140, loadY, 140, 16);

	CGFloat listTop = loadY + 22;
	_tableView.frame = CGRectMake(0, listTop, w, h - listTop);
}

#pragma mark - 表格

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0) return [_services count];
	if (section == 1) return [_containers count];
	return [_contentServices count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0)
		return [NSString stringWithFormat:@"核心服务 (%lu)", (unsigned long)[_services count]];
	if (section == 1)
		return [_containers count] > 0 ?
			[NSString stringWithFormat:@"Docker 容器 (%lu)", (unsigned long)[_containers count]] :
			@"Docker 容器 (无)";
	return [NSString stringWithFormat:@"内容服务 (%lu)", (unsigned long)[_contentServices count]];
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cellId = @"MHTelemetryCell";
	MHTelemetryCell *cell = (MHTelemetryCell *)[tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil)
		cell = [[MHTelemetryCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cellId];

	if (indexPath.section == 0) {
		MHServiceStatus *s = _services[indexPath.row];
		BOOL healthy = [s isHealthy];
		cell.nameLabel.text = s.name;
		cell.detailLabel.text = (s.memoryBytes > 0) ?
			[NSString stringWithFormat:@"内存 %@", MHFormatBytes(s.memoryBytes)] : @"内存 —";
		[cell.statusBadge configureText:[s statusText] good:healthy];
	} else if (indexPath.section == 1) {
		MHContainerStatus *c = _containers[indexPath.row];
		BOOL healthy = [c isHealthy];
		cell.nameLabel.text = c.name;

		NSMutableArray *parts = [NSMutableArray array];
		if (c.memoryMB > 0)
			[parts addObject:[NSString stringWithFormat:@"%.1f MB", c.memoryMB]];
		if ([c.image length] > 0) {
			NSString *img = c.image;
			if ([img length] > 22)
				img = [[img substringToIndex:22] stringByAppendingString:@"…"];
			[parts addObject:img];
		}
		cell.detailLabel.text = [parts componentsJoinedByString:@"  ·  "];
		[cell.statusBadge configureText:[c healthLabel] good:healthy];
	} else {
		MHContentService *cs = _contentServices[indexPath.row];
		BOOL ok = [cs isHealthy];
		cell.nameLabel.text = cs.displayName;
		cell.detailLabel.text = cs.detail ?: @"";
		[cell.statusBadge configureText:cs.status good:ok];
	}

	return cell;
}

@end
