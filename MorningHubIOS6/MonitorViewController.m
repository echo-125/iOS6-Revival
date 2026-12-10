#import "MonitorViewController.h"

#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHModels.h"
#import <QuartzCore/QuartzCore.h>
#import "MHStyle.h"
#import "MHToast.h"

static const CGFloat kSideMargin = 12.0;
static const CGFloat kTileGap = 8.0;
static const CGFloat kTileHeight = 56.0;
static const CGFloat kStatusBannerHeight = 34.0;
static const CGFloat kRowHeight = 52.0;
static const CGFloat kSectionHeaderHeight = 26.0;

#pragma mark - 指标磁贴

@interface MHMetricTile : UIView
@property (nonatomic, strong) UIImageView *bgView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *subLabel;      // 右上副值 788M/1.7G
@property (nonatomic, strong) UILabel *valueLabel;    // 大号百分比
@property (nonatomic, strong) UIImageView *trackView;
@property (nonatomic, strong) UIImageView *fillView;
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

		_bgView = [[UIImageView alloc] initWithFrame:self.bounds];
		_bgView.image = [MHStyle cardImageWithSize:frame.size radius:9
			topColor:MHColorCardDark bottomColor:MHColorCardDark
			border:MHColorBorderDark borderWidth:1];
		_bgView.opaque = YES;
		_bgView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		[self addSubview:_bgView];

		CGFloat w = frame.size.width;

		// 名称只占 44pt（"内存"/"Swap"/"系统盘" 在 11.5pt 下最宽约 35pt），
		// 把剩下的横向空间全让给容量副标。
		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 7, 44, 14)];
		_nameLabel.font = MHFontMedium(11.5);
		_nameLabel.textColor = MHColorTextSecondaryDark;
		_nameLabel.backgroundColor = MHColorCardDark;
		_nameLabel.opaque = YES;
		_nameLabel.lineBreakMode = NSLineBreakByClipping;
		[self addSubview:_nameLabel];

		// 磁贴宽 144pt（320 屏 2 列），右侧 10pt 边距后可用 134pt。
		// 名称占 44pt + 2pt 间隙，副标拿到 88pt —— 实测最长的 "10.3G/39.3G"
		// 在 10.5pt 下需要 61pt，88pt 有充足余量，再也不会出现省略号。
		CGFloat subW = w - 10.0 - 46.0;
		if (subW > 88.0)
			subW = 88.0;
		if (subW < 60.0)
			subW = 60.0;
		_subLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(w - 10.0 - subW, 7, subW, 14)];
		_subLabel.font = MHFontRegular(10.5);
		_subLabel.textColor = MHColorHex(0x64748B);
		_subLabel.textAlignment = NSTextAlignmentRight;
		_subLabel.backgroundColor = MHColorCardDark;
		_subLabel.opaque = YES;
		_subLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		// 容量副标必须完整显示，绝不能出现 "787.0 MB/1...."。
		// 三道保险：
		//   1. 文本本身用 MHFormatBytesPairCompact 压成 "787M/1.7G"（≤11 字符）
		//   2. 允许缩字到 0.72
		//   3. lineBreakMode 用 Clipping 而不是默认的 TruncatingTail —— 即使
		//      万一还是长了一点，也不会画出省略号，避免「一眼就是被截断」的观感
		_subLabel.adjustsFontSizeToFitWidth = YES;
		_subLabel.minimumScaleFactor = 0.72;
		_subLabel.lineBreakMode = NSLineBreakByClipping;
		[self addSubview:_subLabel];

		_valueLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 20, 110, 24)];
		_valueLabel.font = MHFontBold(19.0);
		_valueLabel.textColor = MHColorTextPrimaryDark;
		_valueLabel.backgroundColor = MHColorCardDark;
		_valueLabel.opaque = YES;
		[self addSubview:_valueLabel];

		// 底部 4pt 烘焙圆角进度条
		CGFloat barW = w - 20;
		_trackView = [[UIImageView alloc] initWithFrame:CGRectMake(10, 46, barW, 4)];
		_trackView.image = [MHStyle progressTrackWithSize:CGSizeMake(barW, 4)
			color:MHColorHex(0x2A3546)];
		_trackView.opaque = YES;
		[self addSubview:_trackView];

		_fillView = [[UIImageView alloc] initWithFrame:CGRectMake(10, 46, 0, 4)];
		_fillView.opaque = YES;
		[self addSubview:_fillView];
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

	if (fraction < 0)
		fraction = 0;
	if (fraction > 1)
		fraction = 1;

	CGFloat barW = self.bounds.size.width - 20;
	CGFloat fillW = barW * fraction;
	if (fillW < 4 && fraction > 0)
		fillW = 4;

	_fillView.frame = CGRectMake(10, 46, fillW, 4);
	if (fraction <= 0) {
		_fillView.image = nil;
	} else {
		_fillView.image = [MHStyle progressFillWithSize:CGSizeMake(barW, 4)
			fraction:fraction color:color];
	}
}

@end

#pragma mark - 状态胶囊

@interface MHBadgeView : UIImageView
@property (nonatomic, strong) UILabel *label;
- (void)configureText:(NSString *)text good:(BOOL)good;
@end

@implementation MHBadgeView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;

		_label = [[UILabel alloc] initWithFrame:
			CGRectMake(0, 0, frame.size.width, frame.size.height)];
		_label.font = MHFontBold(10.5);
		_label.textAlignment = NSTextAlignmentCenter;
		_label.backgroundColor = [UIColor clearColor];
		_label.opaque = NO;
		[self addSubview:_label];
	}
	return self;
}

- (void)configureText:(NSString *)text good:(BOOL)good
{
	_label.text = text;
	_label.textColor = good ? MHColorGreenLight : MHColorRedLight;

	// 用 UIImageView.image 做胶囊底，避免直接写 CALayer 属性。
	self.image = [MHStyle roundedImageWithSize:self.bounds.size
		radius:self.bounds.size.height / 2.0
		fill:(good ? MHColorGreenBg : MHColorRedBg) border:nil borderWidth:0];
}

@end

#pragma mark - 服务 / 容器行

@interface MHTelemetryCell : UITableViewCell
@property (nonatomic, strong) UIView *dot;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) MHBadgeView *statusBadge;
@property (nonatomic, strong) UIView *rule;
@end

@implementation MHTelemetryCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		// cell / contentView / 所有子 label 强制 #1B212C + opaque，零白块
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = MHColorCardDark;

		CGFloat w = 320.0;

		_dot = [[UIView alloc] initWithFrame:CGRectMake(14, 21, 8, 8)];
		_dot.opaque = YES;
		[self.contentView addSubview:_dot];

		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(30, 9, 150, 18)];
		_nameLabel.font = MHFontBold(14.5);
		_nameLabel.textColor = MHColorTextPrimaryDark;
		_nameLabel.backgroundColor = MHColorCardDark;
		_nameLabel.opaque = YES;
		[self.contentView addSubview:_nameLabel];

		_detailLabel = [[UILabel alloc] initWithFrame:CGRectMake(30, 27, w - 30 - 96, 14)];
		_detailLabel.font = MHFontRegular(11.5);
		_detailLabel.textColor = MHColorTextSecondaryDark;
		_detailLabel.backgroundColor = MHColorCardDark;
		_detailLabel.opaque = YES;
		[self.contentView addSubview:_detailLabel];

		// 右上状态胶囊
		_statusBadge = [[MHBadgeView alloc] initWithFrame:CGRectMake(w - 12 - 86, 15, 86, 20)];
		_statusBadge.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self.contentView addSubview:_statusBadge];

		_rule = [[UIView alloc] initWithFrame:CGRectMake(14, kRowHeight - 1, w - 14, 1)];
		_rule.backgroundColor = MHColorHex(0x232B38);
		_rule.opaque = YES;
		_rule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_rule];
	}
	return self;
}

@end

#pragma mark - 深色分组头

@interface MHDarkSectionHeader : UITableViewHeaderFooterView
@property (nonatomic, strong) UILabel *label;
@end

@implementation MHDarkSectionHeader

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = MHColorSectionDark;
		self.backgroundColor = MHColorSectionDark;

		_label = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, frame.size.width - 28, frame.size.height)];
		_label.font = MHFontMedium(11.5);
		_label.textColor = MHColorTextSecondaryDark;
		_label.backgroundColor = MHColorSectionDark;
		_label.opaque = YES;
		_label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_label];
	}
	return self;
}

@end

#pragma mark - 主控制器

@interface MonitorViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UIView *statusBanner;
@property (nonatomic, strong) UIImageView *statusBannerBg;
@property (nonatomic, strong) UIView *statusDot;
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
@property (nonatomic, strong) NSArray *contentServices;   // MHContentService（内容服务 5 项）
@property (nonatomic, assign) BOOL pollingSuspendedByParent;

@end

@implementation MonitorViewController

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"监控";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	// 右上角「刷新」：并发刷新 monitor + service 状态。
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(manualRefresh)];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// --- 顶部状态横幅 ---
	_bannerHeight = kStatusBannerHeight;
	_statusBanner = [[UIView alloc] initWithFrame:
		CGRectMake(kSideMargin, 10, w - kSideMargin * 2, _bannerHeight)];
	_statusBanner.opaque = YES;
	_statusBanner.backgroundColor = MHColorCardDark;
	_statusBanner.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_statusBanner];

	_statusBannerBg = [[UIImageView alloc] initWithFrame:_statusBanner.bounds];
	_statusBannerBg.opaque = YES;
	_statusBannerBg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[_statusBanner addSubview:_statusBannerBg];

	_statusDot = [[UIView alloc] initWithFrame:CGRectMake(10, 13, 8, 8)];
	_statusDot.opaque = YES;
	_statusDot.backgroundColor = MHColorHex(0x64748B);
	[_statusBanner addSubview:_statusDot];

	_statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24, 7, 110, 20)];
	_statusLabel.font = MHFontBold(14.0);
	_statusLabel.textColor = MHColorTextPrimaryDark;
	_statusLabel.backgroundColor = MHColorCardDark;
	_statusLabel.opaque = YES;
	_statusLabel.text = @"等待数据…";
	[_statusBanner addSubview:_statusLabel];

	_statusRightLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(_statusBanner.bounds.size.width - 10 - 170, 7, 170, 20)];
	_statusRightLabel.font = MHFontRegular(11.0);
	_statusRightLabel.textColor = MHColorTextSecondaryDark;
	_statusRightLabel.textAlignment = NSTextAlignmentRight;
	_statusRightLabel.backgroundColor = MHColorCardDark;
	_statusRightLabel.opaque = YES;
	_statusRightLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_statusBanner addSubview:_statusRightLabel];

	// alerts 自动下扩的一行
	_alertLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kSideMargin + 10, 10 + kStatusBannerHeight + 4,
			w - kSideMargin * 2 - 20, 16)];
	_alertLabel.font = MHFontRegular(11.0);
	_alertLabel.textColor = MHColorOrange;
	_alertLabel.backgroundColor = MHColorPageDark;
	_alertLabel.opaque = YES;
	_alertLabel.hidden = YES;
	_alertLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_alertLabel];

	// --- 2x2 磁贴 ---
	CGFloat tilesTop = 52.0;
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

	// 自适应：磁贴随宽度变化
	for (UIView *tile in @[_cpuTile, _memTile, _swapTile, _diskTile])
		tile.autoresizingMask = UIViewAutoresizingFlexibleWidth;

	// --- Load / 刷新行 ---
	_loadLabel = [[UILabel alloc] initWithFrame:CGRectMake(kSideMargin, 172, 180, 16)];
	_loadLabel.font = MHFontRegular(11.0);
	_loadLabel.textColor = MHColorTextSecondaryDark;
	_loadLabel.backgroundColor = MHColorPageDark;
	_loadLabel.opaque = YES;
	_loadLabel.text = @"Load 0.00 / 0.00 / 0.00";
	[self.view addSubview:_loadLabel];

	_refreshLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(w - kSideMargin - 140, 172, 140, 16)];
	_refreshLabel.font = MHFontRegular(11.0);
	_refreshLabel.textColor = MHColorTextSecondaryDark;
	_refreshLabel.textAlignment = NSTextAlignmentRight;
	_refreshLabel.backgroundColor = MHColorPageDark;
	_refreshLabel.opaque = YES;
	_refreshLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	_refreshLabel.text = @"每 60s 自动";
	[self.view addSubview:_refreshLabel];

	// --- 列表 ---
	CGFloat listTop = 194.0;
	_tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0, listTop, w, h - listTop) style:UITableViewStylePlain];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = kRowHeight;                    // 固定行高
	_tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	_tableView.backgroundColor = MHColorPageDark;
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

#pragma mark - 通知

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
		_statusLabel.textColor = failed ? MHColorRed : MHColorTextPrimaryDark;
		_statusDot.backgroundColor = failed ? MHColorRed : MHColorHex(0x64748B);
		_statusRightLabel.text = @"";
		_alertLabel.hidden = YES;
		[self layoutBannerAlerts:NO];
		[_tableView reloadData];
		return;
	}

	UIColor *levelColor = [MHStyle levelColorForLevelName:snap.level];
	_statusDot.backgroundColor = levelColor;
	_statusLabel.textColor = levelColor;

	NSString *levelText = @"运行正常";
	if ([snap.level isEqualToString:@"warn"])
		levelText = @"有告警";
	else if ([snap.level isEqualToString:@"critical"])
		levelText = @"严重告警";
	_statusLabel.text = levelText;

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"HH:mm:ss"];
	NSString *timeText = store.monitorLastUpdate != nil ?
		[df stringFromDate:store.monitorLastUpdate] :
		(snap.collectedAt ?: @"");

	_statusRightLabel.text = [NSString stringWithFormat:@"%ld 服务 · %ld 容器 · %@",
		(long)[snap.services count], (long)[snap.containers count], timeText];

	// 状态横幅底图（按 level 描边）
	_statusBannerBg.image = [MHStyle cardImageWithSize:_statusBanner.bounds.size radius:9
		topColor:MHColorCardDark bottomColor:MHColorCardDark
		border:([snap.level isEqualToString:@"ok"] ? MHColorBorderDark : levelColor)
		borderWidth:([snap.level isEqualToString:@"ok"] ? 1 : 1.5)];

	// alerts：融合 monitor.alerts 与 service.issues（bili_cookie_expired / daily_job_stale / llm_fallback_used）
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

	// 2x2 磁贴
	[_cpuTile configureName:@"CPU"
		subText:[NSString stringWithFormat:@"%ld 核", (long)snap.cpuCount]
		percentText:[NSString stringWithFormat:@"%.1f%%", snap.cpuPercent]
		fraction:snap.cpuPercent / 100.0
		color:[MHStyle levelColorForPercent:snap.cpuPercent]];

	// 容量副标统一走 MHFormatBytesPairCompact：787M/1.7G、941M/2.0G、10.3G/39.3G。
	// 旧的 "%@/%@" 用 MHFormatBytes 会得到 "787.0 MB/1.73 GB"（18 字符），
	// 72pt 宽的 label 一定截成 "787.0 MB/1...."，这是本轮验收指出的截断问题。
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

// 有 alerts 时把磁贴整体下移，保证告警不被磁贴盖住。
- (void)layoutBannerAlerts:(BOOL)show
{
	CGFloat shift = show ? 18.0 : 0.0;
	CGFloat h = self.view.bounds.size.height;
	CGFloat w = self.view.bounds.size.width;
	CGFloat tileW = (w - kSideMargin * 2 - kTileGap) / 2.0;
	CGFloat tilesTop = 52.0 + shift;

	CGRect f = _cpuTile.frame;
	_cpuTile.frame = CGRectMake(kSideMargin, tilesTop, tileW, kTileHeight);
	_memTile.frame = CGRectMake(kSideMargin + tileW + kTileGap, tilesTop, tileW, kTileHeight);
	_swapTile.frame = CGRectMake(kSideMargin, tilesTop + kTileHeight + kTileGap,
		tileW, kTileHeight);
	_diskTile.frame = CGRectMake(kSideMargin + tileW + kTileGap,
		tilesTop + kTileHeight + kTileGap, tileW, kTileHeight);
	(void)f;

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

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
	return kSectionHeaderHeight;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section
{
	MHDarkSectionHeader *header = [[MHDarkSectionHeader alloc] initWithFrame:
		CGRectMake(0, 0, tableView.bounds.size.width, kSectionHeaderHeight)];

	if (section == 0) {
		header.label.text = [NSString stringWithFormat:@"核心服务 (%lu)",
			(unsigned long)[_services count]];
	} else if (section == 1) {
		header.label.text = [_containers count] > 0 ?
			[NSString stringWithFormat:@"Docker 容器 (%lu)", (unsigned long)[_containers count]] :
			@"Docker 容器 (无)";
	} else {
		header.label.text = [NSString stringWithFormat:@"内容服务 (%lu)",
			(unsigned long)[_contentServices count]];
	}
	return header;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cellId = @"MHTelemetryCell";
	MHTelemetryCell *cell = (MHTelemetryCell *)[tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil)
		cell = [[MHTelemetryCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cellId];

	if (indexPath.section == 0) {
		MHServiceStatus *s = _services[indexPath.row];
		BOOL healthy = [s isHealthy];
		cell.dot.backgroundColor = healthy ? MHColorGreen : MHColorRed;
		cell.nameLabel.text = s.name;
		cell.detailLabel.text = (s.memoryBytes > 0) ?
			[NSString stringWithFormat:@"内存 %@", MHFormatBytes(s.memoryBytes)] : @"内存 —";
		[cell.statusBadge configureText:[s statusText] good:healthy];
	} else if (indexPath.section == 1) {
		MHContainerStatus *c = _containers[indexPath.row];
		BOOL healthy = [c isHealthy];
		cell.dot.backgroundColor = healthy ? MHColorGreen : MHColorOrange;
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
		cell.dot.backgroundColor = ok ? MHColorGreen : MHColorRed;
		cell.nameLabel.text = cs.displayName;
		cell.detailLabel.text = cs.detail ?: @"";
		[cell.statusBadge configureText:cs.status good:ok];
	}

	return cell;
}

@end
