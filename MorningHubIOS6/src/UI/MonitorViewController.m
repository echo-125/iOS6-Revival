#import "MonitorViewController.h"

#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "MHStateView.h"
#import "MHToast.h"

// Tab 4｜监控（v1.2 原生 iOS 6 打磨）
//
// 结构（全部系统原生控件，单一 Grouped 表格）：
//   Section 0 概览：状态横幅行（● 运行正常 + 右侧计数/时间）+ 可选告警行；
//   Section 1 资源：**单个 cell** 内 2×2 磁贴（十字 1px 分割线 + opaque UILabel +
//                   原生 UIProgressView），60s 轮询只就地改文本与进度，不重建子视图；
//                   footer 显示 Load 与轮询间隔；
//   Section 2 核心服务 / Section 3 Docker 容器 / Section 4 内容服务：
//                   统一分组 Section Header + 系统 Subtitle cell，
//                   右侧状态文案挂在 cell.accessoryView 上自动垂直居中。

static const CGFloat kRowHeight = 52.0;
static const CGFloat kTilesCellHeight = 112.0;
static const CGFloat kSectionHeaderHeight = 26.0;
static const CGFloat kStatusRowHeight = 44.0;
static const CGFloat kTileNameWidth = 44.0;

#pragma mark - 资源磁贴 cell（2x2 扁平化）

@interface MHMonitorTilesCell : UITableViewCell
@property (nonatomic, strong) UILabel *cpuName, *cpuSub, *cpuValue;
@property (nonatomic, strong) UILabel *memName, *memSub, *memValue;
@property (nonatomic, strong) UILabel *swapName, *swapSub, *swapValue;
@property (nonatomic, strong) UILabel *diskName, *diskSub, *diskValue;
@property (nonatomic, strong) UIProgressView *cpuBar, *memBar, *swapBar, *diskBar;
@property (nonatomic, strong) UIView *vRule, *hRule;
- (void)updateCPU:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color;
- (void)updateMem:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color;
- (void)updateSwap:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color;
- (void)updateDisk:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color;
@end

@implementation MHMonitorTilesCell

// 一组「名称 / 副标 / 数值 / 进度条」的工厂，四个磁贴共用同一套几何。
// 返回 @[name, sub, value, bar]，由调用方挂到属性上（ARC 下不能对属性取地址）。
- (NSArray *)makeTileInFrame:(CGRect)tileFrame
{
	UILabel *name = [[UILabel alloc] initWithFrame:
		CGRectMake(CGRectGetMinX(tileFrame) + 10, CGRectGetMinY(tileFrame) + 3,
			kTileNameWidth, 15)];
	name.font = MHFontRegular(12.0);
	name.textColor = MHColorTextMuted;
	name.backgroundColor = MHColorCardDark;
	name.opaque = YES;
	[self.contentView addSubview:name];

	CGFloat subW = tileFrame.size.width - 10.0 - 10.0 - kTileNameWidth - 4.0;
	UILabel *sub = [[UILabel alloc] initWithFrame:
		CGRectMake(CGRectGetMaxX(tileFrame) - 10 - subW, CGRectGetMinY(tileFrame) + 3,
			subW, 15)];
	sub.font = MHFontRegular(11.0);
	sub.textColor = MHColorTextMuted;
	sub.textAlignment = NSTextAlignmentRight;
	sub.backgroundColor = MHColorCardDark;
	sub.opaque = YES;
	sub.adjustsFontSizeToFitWidth = YES;
	sub.minimumScaleFactor = 0.72;
	sub.lineBreakMode = NSLineBreakByClipping;
	[self.contentView addSubview:sub];

	UILabel *value = [[UILabel alloc] initWithFrame:
		CGRectMake(CGRectGetMinX(tileFrame) + 10, CGRectGetMinY(tileFrame) + 15,
			tileFrame.size.width - 20, 24)];
	value.font = MHFontBold(19.0);
	value.textColor = MHColorTextTitle;
	value.backgroundColor = MHColorCardDark;
	value.opaque = YES;
	[self.contentView addSubview:value];

	// 原生 UIProgressView（UIProgressViewStyleDefault）
	UIProgressView *bar = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
	bar.frame = CGRectMake(CGRectGetMinX(tileFrame) + 10, CGRectGetMinY(tileFrame) + 41,
		tileFrame.size.width - 20, 8);
	bar.progressTintColor = MHColorBlue;
	bar.trackTintColor = MHColorHex(0xD1D3D9);
	bar.progress = 0;
	[self.contentView addSubview:bar];

	return @[name, sub, value, bar];
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.backgroundColor = MHColorCardDark;
		self.contentView.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;

		// 300×126 的内容区：十字 1px 分割线把 2×2 切成四块（不画卡片外框，
		// 交给系统 grouped cell 的白色圆角卡片本身）。
		CGFloat w = 300.0;
		CGFloat h = kTilesCellHeight;
		CGFloat halfW = (w - 1.0) / 2.0;
		CGFloat halfH = (h - 1.0) / 2.0;

		NSArray *cpu = [self makeTileInFrame:CGRectMake(0, 0, halfW, halfH)];
		_cpuName = cpu[0]; _cpuSub = cpu[1]; _cpuValue = cpu[2]; _cpuBar = cpu[3];
		NSArray *mem = [self makeTileInFrame:CGRectMake(halfW + 1.0, 0, halfW, halfH)];
		_memName = mem[0]; _memSub = mem[1]; _memValue = mem[2]; _memBar = mem[3];
		NSArray *swp = [self makeTileInFrame:CGRectMake(0, halfH + 1.0, halfW, halfH)];
		_swapName = swp[0]; _swapSub = swp[1]; _swapValue = swp[2]; _swapBar = swp[3];
		NSArray *dsk = [self makeTileInFrame:CGRectMake(halfW + 1.0, halfH + 1.0, halfW, halfH)];
		_diskName = dsk[0]; _diskSub = dsk[1]; _diskValue = dsk[2]; _diskBar = dsk[3];

		_vRule = [[UIView alloc] initWithFrame:CGRectMake(halfW, 0, 1, h)];
		_vRule.backgroundColor = MHColorHex(0xE1E4EA);
		_vRule.opaque = YES;
		[self.contentView addSubview:_vRule];

		_hRule = [[UIView alloc] initWithFrame:CGRectMake(0, halfH, w, 1)];
		_hRule.backgroundColor = MHColorHex(0xE1E4EA);
		_hRule.opaque = YES;
		[self.contentView addSubview:_hRule];

		_cpuName.text = @"CPU";
		_memName.text = @"内存";
		_swapName.text = @"Swap";
		_diskName.text = @"系统盘";
	}
	return self;
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	// grouped cell 实际宽度 300（自测里可能 320）：让十字线跟随真实宽度，
	// 磁贴区保持左对齐 2 列即可（右侧多出的部分由 cell 底色兜住）。
	CGFloat w = self.contentView.bounds.size.width;
	if (w <= 0)
		return;
	CGFloat halfW = (w - 1.0) / 2.0;
	_vRule.frame = CGRectMake(halfW, 0, 1, kTilesCellHeight);
	_hRule.frame = CGRectMake(0, (kTilesCellHeight - 1.0) / 2.0, w, 1);
}

- (void)applyBar:(UIProgressView *)bar frac:(CGFloat)frac color:(UIColor *)color
{
	if (frac < 0) frac = 0;
	if (frac > 1) frac = 1;
	bar.progress = (float)frac;
	if (color != nil)
		bar.progressTintColor = color;
}

- (void)updateCPU:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color
{
	_cpuValue.text = pct; _cpuValue.textColor = color ?: MHColorTextTitle;
	_cpuSub.text = sub ?: @"";
	[self applyBar:_cpuBar frac:frac color:color];
}

- (void)updateMem:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color
{
	_memValue.text = pct; _memValue.textColor = color ?: MHColorTextTitle;
	_memSub.text = sub ?: @"";
	[self applyBar:_memBar frac:frac color:color];
}

- (void)updateSwap:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color
{
	_swapValue.text = pct; _swapValue.textColor = color ?: MHColorTextTitle;
	_swapSub.text = sub ?: @"";
	[self applyBar:_swapBar frac:frac color:color];
}

- (void)updateDisk:(NSString *)pct sub:(NSString *)sub frac:(CGFloat)frac color:(UIColor *)color
{
	_diskValue.text = pct; _diskValue.textColor = color ?: MHColorTextTitle;
	_diskSub.text = sub ?: @"";
	[self applyBar:_diskBar frac:frac color:color];
}

@end

#pragma mark - 概览状态行（左状态 + 右计数/时间 同行）

@interface MHStatusCell : UITableViewCell
@property (nonatomic, strong) UILabel *leftLabel;
@property (nonatomic, strong) UILabel *rightLabel;
@end

@implementation MHStatusCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.backgroundColor = MHColorCardDark;
		self.contentView.backgroundColor = MHColorCardDark;
		self.contentView.opaque = YES;

		_leftLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 11, 132, 22)];
		_leftLabel.font = MHFontBold(15.0);
		_leftLabel.textColor = MHColorTextTitle;
		_leftLabel.backgroundColor = MHColorCardDark;
		_leftLabel.opaque = YES;
		[self.contentView addSubview:_leftLabel];

		_rightLabel = [[UILabel alloc] initWithFrame:CGRectMake(150, 13, 134, 18)];
		_rightLabel.font = MHFontRegular(11.5);
		_rightLabel.textColor = MHColorTextMuted;
		_rightLabel.textAlignment = NSTextAlignmentRight;
		_rightLabel.backgroundColor = MHColorCardDark;
		_rightLabel.opaque = YES;
		_rightLabel.adjustsFontSizeToFitWidth = YES;
		_rightLabel.minimumScaleFactor = 0.8;
		[self.contentView addSubview:_rightLabel];
	}
	return self;
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	CGFloat w = self.contentView.bounds.size.width;
	if (w <= 0) return;
	_leftLabel.frame = CGRectMake(15, 11, w * 0.44, 22);
	_rightLabel.frame = CGRectMake(w * 0.44 + 4, 13, w - (w * 0.44 + 4) - 15, 18);
}

@end

#pragma mark - 状态徽标（挂在 accessoryView 上，自动垂直居中）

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

		_statusBadge = [[MHBadgeView alloc] initWithFrame:CGRectMake(0, 0, 88, 20)];
		self.accessoryView = _statusBadge;

		_nameLabel = self.textLabel;
		_detailLabel = self.detailTextLabel;
	}
	return self;
}

@end

#pragma mark - 主控制器

@interface MonitorViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) MHStateView *stateView;
@property (nonatomic, strong) MHMonitorTilesCell *tilesCell;   // 复用的磁贴 cell 引用
@property (nonatomic, strong) UILabel *alertLabel;             // 可选告警行

@property (nonatomic, strong) NSArray *services;
@property (nonatomic, strong) NSArray *containers;
@property (nonatomic, strong) NSArray *contentServices;
@property (nonatomic, strong) NSString *alertText;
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

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds
		style:UITableViewStyleGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = kRowHeight;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:YES];
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	// 底部留 6pt：最后一行（如 redis-server）滚到底时完整露出、不被 TabBar 切边。
	_tableView.contentInset = UIEdgeInsetsMake(0, 0, 6, 0);
	[self.view addSubview:_tableView];

	_refreshControl = [MHStyle makeRefreshControlWithTarget:self
		action:@selector(pullToRefresh) title:@"下拉刷新监控"];
	[_tableView addSubview:_refreshControl];

	_stateView = [[MHStateView alloc] initWithFrame:self.view.bounds];
	_stateView.hidden = YES;
	[self.view addSubview:_stateView];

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
	MHDataStore *store = [MHDataStore shared];
	NSDate *d = store.monitorLastUpdate;
	NSString *title = @"下拉刷新监控";
	if (d != nil) {
		NSDateFormatter *df = [[NSDateFormatter alloc] init];
		[df setDateFormat:@"HH:mm"];
		title = [NSString stringWithFormat:@"更新于 %@", [df stringFromDate:d]];
	}
	[MHStyle updateRefreshControl:_refreshControl title:title];
	if (_refreshControl.refreshing)
		[_refreshControl endRefreshing];
}

#pragma mark - 渲染（就地更新，不重建子视图）

- (void)render
{
	MHDataStore *store = [MHDataStore shared];
	MHMonitorSnapshot *snap = store.monitor;

	if (snap == nil) {
		_alertText = nil;
		[_tableView reloadData];
		_stateView.hidden = NO;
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
		} else if (store.monitorState == MHConnectionStateError) {
			[_stateView configureMode:MHStateViewModeError
				title:@"监控数据获取失败"
				message:(store.monitorError ?: @"请检查网络或服务器状态")
				primaryTitle:@"重试"
				primaryTarget:self
				primaryAction:@selector(manualRefresh)
				secondaryTitle:@"去设置"
				secondaryTarget:self
				secondaryAction:@selector(openSettingsPage)];
		} else {
			[_stateView configureMode:MHStateViewModeLoading
				title:@"正在获取监控数据…"
				message:nil
				primaryTitle:nil primaryTarget:nil primaryAction:NULL
				secondaryTitle:nil secondaryTarget:nil secondaryAction:NULL];
		}
		return;
	}
	_stateView.hidden = YES;

	UIColor *levelColor = [MHStyle levelColorForLevelName:snap.level];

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
	BOOL hadAlert = (_alertText != nil);
	_alertText = [mergedAlerts length] > 0 ?
		[NSString stringWithFormat:@"告警：%@", mergedAlerts] : nil;
	if (_alertLabel != nil && _alertText != nil) {
		_alertLabel.text = _alertText;
		_alertLabel.textColor = levelColor;
	}
	(void)hadAlert;

	// 磁贴：只在 cell 已存在时就地改文字与进度（不重建子视图、不 reloadData）。
	if (_tilesCell != nil) {
		[_tilesCell updateCPU:[NSString stringWithFormat:@"%.1f%%", snap.cpuPercent]
			sub:[NSString stringWithFormat:@"%ld 核", (long)snap.cpuCount]
			frac:snap.cpuPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.cpuPercent]];
		[_tilesCell updateMem:[NSString stringWithFormat:@"%.1f%%", snap.memPercent]
			sub:MHFormatBytesPairCompact(snap.memUsed, snap.memTotal)
			frac:snap.memPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.memPercent]];
		[_tilesCell updateSwap:(snap.swapTotal > 0 ?
				[NSString stringWithFormat:@"%.1f%%", snap.swapPercent] : @"—")
			sub:MHFormatBytesPairCompact(snap.swapUsed, snap.swapTotal)
			frac:snap.swapPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.swapPercent]];
		[_tilesCell updateDisk:[NSString stringWithFormat:@"%.1f%%", snap.diskPercent]
			sub:MHFormatBytesPairCompact(snap.diskUsed, snap.diskTotal)
			frac:snap.diskPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.diskPercent]];
	}

	_services = snap.services;
	_containers = snap.containers;
	_contentServices = store.contentServices ?: snap.contentServices ?: @[];

	// 列表数据源变化时 reload；单纯数值变化时仅刷新可见 cell 文本（轻量）。
	[_tableView reloadData];
}

- (void)pullToRefresh
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshMonitor];
	[store refreshServiceStatus];
}

- (void)manualRefresh
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshMonitor];
	[store refreshServiceStatus];
	[self render];
	[MHToast show:@"正在刷新监控…"];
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

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return 5;   // 概览 / 资源 / 核心服务 / 容器 / 内容服务
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0) return (_alertText != nil) ? 2 : 1;   // 概览 + 可选告警
	if (section == 1) return 1;                             // 2x2 磁贴
	if (section == 2) return [_services count];
	if (section == 3) return [_containers count];
	return [_contentServices count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0) return @"概览";
	if (section == 1) return @"资源";
	if (section == 2)
		return [NSString stringWithFormat:@"核心服务 (%lu)", (unsigned long)[_services count]];
	if (section == 3)
		return [_containers count] > 0 ?
			[NSString stringWithFormat:@"Docker 容器 (%lu)", (unsigned long)[_containers count]] :
			@"Docker 容器 (无)";
	return [NSString stringWithFormat:@"内容服务 (%lu)", (unsigned long)[_contentServices count]];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
	if (section == 1) {
		MHMonitorSnapshot *snap = [MHDataStore shared].monitor;
		NSInteger interval = [MHConfig shared].monitorIntervalSec;
		if (snap != nil)
			return [NSString stringWithFormat:@"Load %.2f / %.2f / %.2f · 每 %lds 自动刷新",
				snap.load1, snap.load5, snap.load15, (long)interval];
		return [NSString stringWithFormat:@"每 %lds 自动刷新", (long)interval];
	}
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
	return kSectionHeaderHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
	return (section == 1) ? 24.0 : 4.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0)
		return (indexPath.row == 1) ? 42.0 : kStatusRowHeight;
	if (indexPath.section == 1)
		return kTilesCellHeight;
	return kRowHeight;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view
	forSection:(NSInteger)section
{
	[MHStyle styleGroupedHeaderView:view];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view
	forSection:(NSInteger)section
{
	[MHStyle styleGroupedFooterView:view];
}

- (UITableViewCell *)statusCell
{
	static NSString *cid = @"MHStatusRow";
	MHStatusCell *cell = (MHStatusCell *)[self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil)
		cell = [[MHStatusCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];

	MHMonitorSnapshot *snap = [MHDataStore shared].monitor;
	if (snap == nil) {
		cell.leftLabel.text = @"等待数据…";
		cell.leftLabel.textColor = MHColorTextTitle;
		cell.rightLabel.text = @"";
		return cell;
	}

	NSString *levelText = @"● 运行正常";
	if ([snap.level isEqualToString:@"warn"]) levelText = @"● 有告警";
	else if ([snap.level isEqualToString:@"critical"]) levelText = @"● 严重告警";
	cell.leftLabel.text = levelText;
	cell.leftLabel.textColor = [MHStyle levelColorForLevelName:snap.level];

	MHDataStore *store = [MHDataStore shared];
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"HH:mm:ss"];
	NSString *timeText = store.monitorLastUpdate != nil ?
		[df stringFromDate:store.monitorLastUpdate] : (snap.collectedAt ?: @"");
	cell.rightLabel.text = [NSString stringWithFormat:@"%ld 服务 · %ld 容器 · %@",
		(long)[snap.services count], (long)[snap.containers count], timeText];
	return cell;
}

- (UITableViewCell *)alertCell
{
	static NSString *cid = @"MHAlertRow";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		[MHStyle applyDarkThemeToCell:cell];
		cell.textLabel.font = MHFontRegular(13.0);
		cell.textLabel.numberOfLines = 2;
		_alertLabel = cell.textLabel;
	}
	_alertLabel.text = _alertText ?: @"";
	MHMonitorSnapshot *snap = [MHDataStore shared].monitor;
	_alertLabel.textColor = [MHStyle levelColorForLevelName:snap.level];
	return cell;
}

- (UITableViewCell *)tilesCellForTable
{
	static NSString *tid = @"MHMonitorTiles";
	MHMonitorTilesCell *cell = (MHMonitorTilesCell *)[self.tableView dequeueReusableCellWithIdentifier:tid];
	if (cell == nil)
		cell = [[MHMonitorTilesCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:tid];
	self.tilesCell = cell;

	MHMonitorSnapshot *snap = [MHDataStore shared].monitor;
	if (snap != nil) {
		[cell updateCPU:[NSString stringWithFormat:@"%.1f%%", snap.cpuPercent]
			sub:[NSString stringWithFormat:@"%ld 核", (long)snap.cpuCount]
			frac:snap.cpuPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.cpuPercent]];
		[cell updateMem:[NSString stringWithFormat:@"%.1f%%", snap.memPercent]
			sub:MHFormatBytesPairCompact(snap.memUsed, snap.memTotal)
			frac:snap.memPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.memPercent]];
		[cell updateSwap:(snap.swapTotal > 0 ?
				[NSString stringWithFormat:@"%.1f%%", snap.swapPercent] : @"—")
			sub:MHFormatBytesPairCompact(snap.swapUsed, snap.swapTotal)
			frac:snap.swapPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.swapPercent]];
		[cell updateDisk:[NSString stringWithFormat:@"%.1f%%", snap.diskPercent]
			sub:MHFormatBytesPairCompact(snap.diskUsed, snap.diskTotal)
			frac:snap.diskPercent / 100.0
			color:[MHStyle levelColorForPercent:snap.diskPercent]];
	}
	return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView
	cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0)
		return indexPath.row == 0 ? [self statusCell] : [self alertCell];
	if (indexPath.section == 1)
		return [self tilesCellForTable];

	static NSString *cellId = @"MHTelemetryCell";
	MHTelemetryCell *cell = (MHTelemetryCell *)[tableView dequeueReusableCellWithIdentifier:cellId];
	if (cell == nil)
		cell = [[MHTelemetryCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cellId];

	if (indexPath.section == 2) {
		MHServiceStatus *s = _services[indexPath.row];
		BOOL healthy = [s isHealthy];
		cell.nameLabel.text = s.name;
		cell.detailLabel.text = (s.memoryBytes > 0) ?
			[NSString stringWithFormat:@"内存 %@", MHFormatBytes(s.memoryBytes)] : @"内存 —";
		[cell.statusBadge configureText:[s statusText] good:healthy];
	} else if (indexPath.section == 3) {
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
