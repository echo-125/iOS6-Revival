#import "WeatherViewController.h"
#import "WeatherService.h"
#import "WeatherStyle.h"
#import "TemperatureChartView.h"
#import "SunArcView.h"
#import "Settings.h"
#import "ModuleDetailViewController.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

#pragma mark - 逐时格

@interface HourCell : UIView
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *tempLabel;
@property (nonatomic, strong) UILabel *popLabel;
@end

@implementation HourCell

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];

		_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 1, frame.size.width, 13)];
		_timeLabel.textAlignment = NSTextAlignmentCenter;
		[WeatherStyle styleCaptionLabel:_timeLabel size:11.0];
		[self addSubview:_timeLabel];

		// 图标放大到 34（原 26）：Meteocons 图标细节多，太小看不清
		_icon = [[UIImageView alloc] initWithFrame:CGRectMake((frame.size.width - 34) / 2.0, 15, 34, 34)];
		_icon.backgroundColor = [UIColor clearColor];
		_icon.contentMode = UIViewContentModeScaleAspectFit;
		[self addSubview:_icon];

		_tempLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 49, frame.size.width, 18)];
		_tempLabel.textAlignment = NSTextAlignmentCenter;
		[WeatherStyle styleSecondaryLabel:_tempLabel size:15.0];
		[self addSubview:_tempLabel];

		_popLabel = [[UILabel alloc] initWithFrame:CGRectMake(0, 65, frame.size.width, 11)];
		_popLabel.textAlignment = NSTextAlignmentCenter;
		[WeatherStyle styleCaptionLabel:_popLabel size:10.0];
		_popLabel.textColor = [UIColor colorWithRed:0.55 green:0.82 blue:1.0 alpha:1.0];
		[self addSubview:_popLabel];

		// 竖向分隔线（iOS 6 逐时条的标志性细节）
		UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(frame.size.width - 0.5, 8, 0.5, frame.size.height - 16)];
		sep.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
		sep.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:sep];
	}
	return self;
}

@end

#pragma mark - 7 日预报行

@interface WeatherDayCell : UITableViewCell
@property (nonatomic, strong) UILabel *dayLabel;
@property (nonatomic, strong) UIImageView *icon;
@property (nonatomic, strong) UILabel *conditionLabel;
@property (nonatomic, strong) UILabel *lowLabel;
@property (nonatomic, strong) UILabel *highLabel;
@property (nonatomic, strong) UIView *barTrack;
@property (nonatomic, strong) UIView *barFill;
@end

@implementation WeatherDayCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = [UIColor clearColor];
		self.contentView.backgroundColor = [UIColor clearColor];
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.opaque = NO;

		// 行高从 40 加到 46，给放大的图标留空间
		_dayLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, 52, 46)];
		[WeatherStyle styleSecondaryLabel:_dayLabel size:15.0];
		_dayLabel.autoresizingMask = UIViewAutoresizingFlexibleHeight;
		[self.contentView addSubview:_dayLabel];

		// 图标 24 -> 32
		_icon = [[UIImageView alloc] initWithFrame:CGRectMake(66, 7, 32, 32)];
		_icon.backgroundColor = [UIColor clearColor];
		_icon.contentMode = UIViewContentModeScaleAspectFit;
		[self.contentView addSubview:_icon];

		_conditionLabel = [[UILabel alloc] initWithFrame:CGRectMake(102, 0, 58, 46)];
		[WeatherStyle styleCaptionLabel:_conditionLabel size:12.0];
		_conditionLabel.autoresizingMask = UIViewAutoresizingFlexibleHeight;
		[self.contentView addSubview:_conditionLabel];

		_lowLabel = [[UILabel alloc] initWithFrame:CGRectMake(158, 0, 30, 46)];
		_lowLabel.textAlignment = NSTextAlignmentRight;
		[WeatherStyle styleCaptionLabel:_lowLabel size:14.0];
		_lowLabel.autoresizingMask = UIViewAutoresizingFlexibleHeight;
		[self.contentView addSubview:_lowLabel];

		// 温度区间条：iOS 6 天气用这个表现每天的温度跨度
		_barTrack = [[UIView alloc] initWithFrame:CGRectMake(194, 21, 62, 4)];
		_barTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.22];
		_barTrack.layer.cornerRadius = 2.0;
		_barTrack.opaque = NO;
		[self.contentView addSubview:_barTrack];

		_barFill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 62, 4)];
		_barFill.layer.cornerRadius = 2.0;
		_barFill.opaque = NO;
		[_barTrack addSubview:_barFill];

		_highLabel = [[UILabel alloc] initWithFrame:CGRectMake(264, 0, 44, 46)];
		_highLabel.textAlignment = NSTextAlignmentRight;
		[WeatherStyle styleSecondaryLabel:_highLabel size:15.0];
		_highLabel.autoresizingMask = UIViewAutoresizingFlexibleHeight;
		[self.contentView addSubview:_highLabel];

		// 行分隔线
		UIView *line = [[UIView alloc] initWithFrame:CGRectMake(12, 45.5, 296, 0.5)];
		line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
		line.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
		[self.contentView addSubview:line];
	}
	return self;
}

@end

#pragma mark - 主控制器

@interface WeatherViewController () <WeatherServiceDelegate> {
	// 整周温度范围，用来把每天的温度条映射到统一坐标
	double _weekMin;
	double _weekMax;
}

// 每个页面自带一个 service。共享一个 service 会导致快速滑动切换城市时，
// 前一个城市的回调渲染到后一个页面上（service 只持有单个 pendingCity）。
@property (nonatomic, strong) WeatherService *service;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIView *gradientHost;

@property (nonatomic, strong) UILabel *cityLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *tempLabel;
@property (nonatomic, strong) UILabel *conditionLabel;
@property (nonatomic, strong) UILabel *highLowLabel;

@property (nonatomic, strong) UIScrollView *hourlyScroll;
@property (nonatomic, strong) TemperatureChartView *hourlyChart;
@property (nonatomic, strong) SunArcView *sunArc;
@property (nonatomic, strong) UIView *detailsCard;
@property (nonatomic, strong) UILabel *updatedLabel;

@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIView *loadingOverlay;

@property (nonatomic, strong) WeatherReport *report;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
// 当前请求对应的城市名，用于丢弃切页后到达的旧回调
@property (nonatomic, copy) NSString *requestedCityName;

@end

@implementation WeatherViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];

	// 每个页面自己的 service
	self.service = [[WeatherService alloc] init];
	self.service.delegate = self;

	[self buildGradientHost];
	[self buildTableView];
	[self buildHeader];
	[self buildLoadingView];

	// iOS 6.0+ 原生下拉刷新
	_refreshControl = [[UIRefreshControl alloc] init];
	[_refreshControl addTarget:self action:@selector(handleRefresh) forControlEvents:UIControlEventValueChanged];
	[self.tableView addSubview:_refreshControl];

	// 设置变更后重建头部（模块顺序/隐藏/单位都影响渲染）
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(settingsChanged)
	                                             name:kSettingsDidChangeNotification
	                                           object:nil];
}

- (void)settingsChanged {
	// 单位或模块布局变了：重建 header 与列表，用现有数据重绘（不重新请求）
	[self buildHeader];
	if (self.report != nil) {
		[self renderReport:self.report];
	}
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	self.tableView.delegate = nil;
	self.tableView.dataSource = nil;
}

- (void)didReceiveMemoryWarning {
	[super didReceiveMemoryWarning];
	// 最多有 5 个城市页常驻，每页都缓存了 report 与图表位图。
	// 不可见的页面可以安全丢弃数据，切回来时 pager 会按 loadedCityName 重新请求。
	if (self.view.window == nil) {
		self.report = nil;
		self.requestedCityName = nil;
		_tableView.tableHeaderView = nil;
		_tableView.tableFooterView = nil;
		_hourlyChart = nil;
		_sunArc = nil;
		_headerView = nil;
		_detailsCard = nil;
		_hourlyScroll = nil;
	}
}

#pragma mark - 构建视图

- (void)buildGradientHost {
	// 渐变单独一层，放在 table 之下，这样滚动时背景不动（iOS 6 天气就是这样）
	_gradientHost = [[UIView alloc] initWithFrame:self.view.bounds];
	_gradientHost.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_gradientHost.backgroundColor = [UIColor colorWithRed:0.22 green:0.50 blue:0.82 alpha:1.0];
	[self.view addSubview:_gradientHost];
}

- (void)buildTableView {
	CGRect bounds = self.view.bounds;
	_tableView = [[UITableView alloc] initWithFrame:bounds style:UITableViewStylePlain];
	_tableView.backgroundColor = [UIColor clearColor];
	_tableView.backgroundView = nil;
	_tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	_tableView.delegate = self;
	_tableView.dataSource = self;
	_tableView.rowHeight = 46.0;   // 固定行高（放大图标后从 40 加到 46）：这台 A5 设备上不要实现 heightForRow
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	// 底部留出容器浮层的空间（圆点 + 列表按钮），否则滚到底部时
	// 7 日预报最后一行会被压住——这是真机截图里实测到的问题。
	_tableView.contentInset = UIEdgeInsetsMake(0, 0, self.bottomOverlayHeight, 0);
	_tableView.scrollIndicatorInsets = _tableView.contentInset;
	[self.view addSubview:_tableView];
}

// 容器可能在 viewDidLoad 之后才设置这个值，需要同步到已有 tableView。
- (void)setBottomOverlayHeight:(CGFloat)h {
	if (_bottomOverlayHeight == h) return;
	_bottomOverlayHeight = h;
	if (_tableView != nil) {
		_tableView.contentInset = UIEdgeInsetsMake(0, 0, h, 0);
		_tableView.scrollIndicatorInsets = _tableView.contentInset;
	}
}

- (UILabel *)makeLabelWithFrame:(CGRect)frame
                           font:(UIFont *)font
                          color:(UIColor *)color
                      alignment:(NSTextAlignment)align {
	UILabel *l = [[UILabel alloc] initWithFrame:frame];
	l.font = font;
	l.textColor = color;
	l.textAlignment = align;
	l.backgroundColor = [UIColor clearColor];
	l.opaque = NO;
	l.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.30];
	l.shadowOffset = CGSizeMake(0.0, -1.0);
	return l;
}

- (void)buildHeader {
	// 设置变更会走到这里。先摘掉旧 header 并断开 tableView 的引用，
	// 让旧的图表/图层被释放，避免在 A5 上反复进出设置时累积视图。
	UIView *oldHeader = _headerView;
	_tableView.tableHeaderView = nil;
	_headerView = nil;
	_hourlyChart = nil;
	_sunArc = nil;
	_detailsCard = nil;
	_hourlyScroll = nil;
	[oldHeader removeFromSuperview];

	CGFloat W = 320.0;
	_headerView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 400)];
	_headerView.backgroundColor = [UIColor clearColor];
	_headerView.opaque = NO;

	// 布局改为「按设置里的模块顺序堆叠」。
	// 每个模块负责返回自己的高度，不做固定坐标——否则每次加模块都要重算所有 y。
	// current 大块永远在最上面（它是主信息，不参与排序）。
	[self buildCurrentBlockAtY:0 width:W];
	CGFloat y = 196.0;

	Settings *st = [Settings shared];
	for (NSString *mod in st.moduleOrder) {
		if ([st isModuleHidden:mod]) continue;
		CGFloat h = 0;
		if ([mod isEqualToString:kModuleHourlyStrip]) {
			h = [self buildHourlyStripAtY:y width:W];
		} else if ([mod isEqualToString:kModuleHourlyChart]) {
			h = [self buildHourlyChartAtY:y width:W];
		} else if ([mod isEqualToString:kModuleSunArc]) {
			h = [self buildSunArcAtY:y width:W];
		} else if ([mod isEqualToString:kModuleDetails]) {
			h = [self buildDetailsAtY:y width:W];
		} else if ([mod isEqualToString:kModuleCurrent]) {
			continue;   // 已在顶部建过
		}
		// kModuleDaily / kModuleDailyChart 由 table 行与 footer 负责
		if (h > 0) y += h + 10.0;
	}

	// 更新时间
	_updatedLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, y + 2, W - 32, 16)];
	[WeatherStyle styleCaptionLabel:_updatedLabel size:11.0];
	_updatedLabel.textAlignment = NSTextAlignmentCenter;
	_updatedLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
	_updatedLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_updatedLabel];

	_headerView.frame = CGRectMake(0, 0, W, y + 24);
	_tableView.tableHeaderView = _headerView;
}

#pragma mark - 各模块构建

// 当前天气大块：城市名 + 大字温度 + 描述 + 高低温
- (void)buildCurrentBlockAtY:(CGFloat)y width:(CGFloat)W {
	_cityLabel = [self makeLabelWithFrame:CGRectMake(16, y + 4, W - 32, 26)
	                                font:[UIFont fontWithName:@"HelveticaNeue-Medium" size:22.0]
	                               color:[UIColor whiteColor]
	                           alignment:NSTextAlignmentCenter];
	_cityLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_cityLabel];

	// 二级标题：显示更精细的行政区划（省/市/区/街道），满足"尽量精细"
	_subtitleLabel = [self makeLabelWithFrame:CGRectMake(16, y + 28, W - 32, 14)
	                                     font:[UIFont fontWithName:@"HelveticaNeue" size:11.0]
	                                    color:[UIColor colorWithWhite:1.0 alpha:0.68]
	                                alignment:NSTextAlignmentCenter];
	_subtitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_subtitleLabel];

	// 大温度：字号 80 配 label 高 100（行高 96 < 100，不裁切）
	_tempLabel = [self makeLabelWithFrame:CGRectMake(16, y + 46, W - 32, 100)
	                                font:[UIFont fontWithName:@"HelveticaNeue-Light" size:80.0]
	                               color:[UIColor whiteColor]
	                           alignment:NSTextAlignmentCenter];
	_tempLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	_tempLabel.adjustsFontSizeToFitWidth = YES;
	_tempLabel.minimumScaleFactor = 0.5;
	[_headerView addSubview:_tempLabel];

	_conditionLabel = [self makeLabelWithFrame:CGRectMake(16, y + 146, W - 32, 24)
	                                     font:[UIFont fontWithName:@"HelveticaNeue" size:17.0]
	                                    color:[UIColor colorWithWhite:1.0 alpha:0.92]
	                                alignment:NSTextAlignmentCenter];
	_conditionLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_conditionLabel];

	_highLowLabel = [self makeLabelWithFrame:CGRectMake(16, y + 168, W - 32, 20)
	                                   font:[UIFont fontWithName:@"HelveticaNeue" size:14.0]
	                                  color:[UIColor colorWithWhite:1.0 alpha:0.80]
	                              alignment:NSTextAlignmentCenter];
	_highLowLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_highLowLabel];
}

- (CGFloat)buildHourlyStripAtY:(CGFloat)y width:(CGFloat)W {
	UIView *card = [WeatherStyle glassCardWithFrame:CGRectMake(10, y, W - 20, 86)];
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:card];

	_hourlyScroll = [[UIScrollView alloc] initWithFrame:
		CGRectMake(2, 6, card.bounds.size.width - 4, 74)];
	_hourlyScroll.showsHorizontalScrollIndicator = NO;
	_hourlyScroll.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	card.clipsToBounds = YES;
	[card addSubview:_hourlyScroll];

	// 整块可点击 -> 展开详情
	[self attachTapToView:card identifier:kModuleHourlyStrip];
	return 86.0;
}

- (CGFloat)buildHourlyChartAtY:(CGFloat)y width:(CGFloat)W {
	UIView *card = [WeatherStyle glassCardWithFrame:CGRectMake(10, y, W - 20, 116)];
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:card];

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 4, 220, 14)];
	[WeatherStyle styleCaptionLabel:title size:11.0];
	title.text = @"未来 24 小时";
	title.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
	[card addSubview:title];

	_hourlyChart = [[TemperatureChartView alloc] initWithFrame:CGRectMake(4, 16, W - 28, 96)];
	_hourlyChart.showsPrecipitation = YES;
	_hourlyChart.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[card addSubview:_hourlyChart];

	[self attachTapToView:card identifier:kModuleHourlyChart];
	return 116.0;
}

- (CGFloat)buildSunArcAtY:(CGFloat)y width:(CGFloat)W {
	UIView *card = [WeatherStyle glassCardWithFrame:CGRectMake(10, y, W - 20, 104)];
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:card];

	_sunArc = [[SunArcView alloc] initWithFrame:CGRectMake(4, 4, W - 28, 96)];
	_sunArc.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[card addSubview:_sunArc];

	[self attachTapToView:card identifier:kModuleSunArc];
	return 104.0;
}

- (CGFloat)buildDetailsAtY:(CGFloat)y width:(CGFloat)W {
	_detailsCard = [WeatherStyle glassCardWithFrame:CGRectMake(10, y, W - 20, 140)];
	_detailsCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_headerView addSubview:_detailsCard];

	[self attachTapToView:_detailsCard identifier:kModuleDetails];
	return 140.0;
}

// 给模块加点击手势，点开后放大看详情
- (void)attachTapToView:(UIView *)view identifier:(NSString *)ident {
	view.userInteractionEnabled = YES;
	UITapGestureRecognizer *tap =
		[[UITapGestureRecognizer alloc] initWithTarget:self
		                                        action:@selector(handleModuleTap:)];
	tap.numberOfTapsRequired = 1;
	[view addGestureRecognizer:tap];
	// 用关联对象记录标识符，避免再加一层自定义 view
	objc_setAssociatedObject(view, "wios6.module", ident, OBJC_ASSOCIATION_RETAIN);
}

- (void)handleModuleTap:(UITapGestureRecognizer *)tap {
	NSString *ident = objc_getAssociatedObject(tap.view, "wios6.module");
	if (ident == nil || self.report == nil) return;
	[self presentDetailForModule:ident];
}

// 打开模块详情（需求 3：每个模块能点开看详情）
- (void)presentDetailForModule:(NSString *)ident {
	ModuleDetailViewController *vc =
		[[ModuleDetailViewController alloc] initWithModule:ident report:self.report];
	UINavigationController *nav =
		[[UINavigationController alloc] initWithRootViewController:vc];
	[nav setModalTransitionStyle:UIModalTransitionStyleFlipHorizontal];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)buildLoadingView {
	// 加载遮罩：盖住整个列表，让 spinner 落在干净背景上。
	// 之前 spinner 固定居中在 (160,220)，正好压在逐时卡片里，
	// 状态文字也会骑在卡片边框上——真机截图里很明显。
	_loadingOverlay = [[UIView alloc] initWithFrame:self.view.bounds];
	_loadingOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_loadingOverlay.backgroundColor = [UIColor clearColor];
	_loadingOverlay.userInteractionEnabled = NO;
	[self.view addSubview:_loadingOverlay];

	_spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
	_spinner.center = CGPointMake(self.view.bounds.size.width / 2.0,
	                              self.view.bounds.size.height / 2.0 - 30);
	_spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
	                            UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
	_spinner.hidesWhenStopped = YES;
	[_loadingOverlay addSubview:_spinner];

	_statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(24,
		self.view.bounds.size.height / 2.0 + 4,
		self.view.bounds.size.width - 48, 44)];
	[WeatherStyle styleSecondaryLabel:_statusLabel size:15.0];
	_statusLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.90];
	_statusLabel.textAlignment = NSTextAlignmentCenter;
	_statusLabel.numberOfLines = 0;
	_statusLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth |
	                                UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
	_statusLabel.hidden = YES;
	[_loadingOverlay addSubview:_statusLabel];
}

#pragma mark - 数据加载

- (void)loadForCity:(City *)city {
	// 内存告警时可能丢弃过 header，重新加载前先恢复视图结构。
	if (_headerView == nil && self.view.window != nil) {
		[self buildHeader];
	}
	self.city = city;
	// 记录本次请求针对的城市。服务回调到达时若页面已经切到别的城市，
	// 直接丢弃这份数据，避免串页（同时保持 loadedCityName 语义正确）。
	self.requestedCityName = [city.name copy];
	_cityLabel.text = city.name;

	// 同一城市且已有数据：直接复用，不要清屏重来（否则切回已看过的城市会闪一下）。
	if (self.report != nil && [self.report.cityName isEqualToString:city.name]) {
		return;
	}

	// 切城市时立刻把旧数据清掉，避免看到上一个城市的温度
	[self showPlaceholder];

	_loadingOverlay.hidden = NO;
	[self.spinner startAnimating];
	self.statusLabel.hidden = NO;
	self.statusLabel.text = @"正在获取天气…";

	[self.service cancel];
	[self.service loadWeatherForCity:city];
}

- (BOOL)hasReport {
	return self.report != nil;
}

// 已渲染数据对应的城市名（report.cityName 是服务回调时填的真实值）
- (NSString *)loadedCityName {
	return [self.report cityName];
}

- (void)showPlaceholder {
	_tempLabel.text = @"—";
	_conditionLabel.text = @"";
	_highLowLabel.text = @"";
	_updatedLabel.text = @"";

	// 一件容易忽略的事：占位态也要按"现在是不是白天"给背景色。
	// 否则加载时是白天蓝，拿到夜间数据后突然变深蓝，会闪一下——
	// 真机截图里就抓到了这个中间态。
	BOOL dayNow = [self isDaytimeNowLocally];
	CGFloat top[3], bottom[3];
	[WeatherReport colorsForCondition:WeatherConditionClear isDay:dayNow top:top bottom:bottom];
	UIColor *tc = [UIColor colorWithRed:top[0] green:top[1] blue:top[2] alpha:1.0];
	UIColor *bc = [UIColor colorWithRed:bottom[0] green:bottom[1] blue:bottom[2] alpha:1.0];
	[WeatherStyle applyGradientToView:_gradientHost top:tc bottom:bc];

	[UIView animateWithDuration:0.15 animations:^{
		_detailsCard.alpha = 0.0;
		_hourlyScroll.alpha = 0.0;
	}];
}

// 本地时间判断白天（用固定 6-19 点近似；拿到真实日出日落后会被覆盖）
- (BOOL)isDaytimeNowLocally {
	NSInteger h = [[[NSCalendar currentCalendar]
		components:NSHourCalendarUnit fromDate:[NSDate date]] hour];
	return (h >= 6 && h < 19);
}

- (void)handleRefresh {
	if (self.city) {
		[self.service cancel];
		[self.service loadWeatherForCity:self.city];
	} else {
		[_refreshControl endRefreshing];
	}
}

- (void)renderReport:(WeatherReport *)report {
	self.report = report;

	CGFloat top[3], bottom[3];
	[WeatherReport colorsForCondition:report.condition
	                            isDay:report.isDay
	                              top:top
	                           bottom:bottom];

	UIColor *tc = [UIColor colorWithRed:top[0] green:top[1] blue:top[2] alpha:1.0];
	UIColor *bc = [UIColor colorWithRed:bottom[0] green:bottom[1] blue:bottom[2] alpha:1.0];
	[WeatherStyle applyGradientToView:_gradientHost top:tc bottom:bc];

	// 状态栏样式由 AppDelegate 启动时统一设置；这里不再每个缓存页重复设置。
	_cityLabel.text = report.cityName;

	// 二级标题：优先用城市对象里的精细行政区划；定位城市则用反查得到的名字
	NSString *sub = [self.city detailSubtitle];
	if ([sub length] == 0 && [self.city.cityName length] > 0 &&
	    ![self.city.cityName isEqualToString:report.cityName]) {
		sub = self.city.cityName;
	}
	if ([self.city isCurrentLocation]) {
		// 定位城市：name 本身就是"广州市 · 天河区"这类精细名，cityLabel 已展示
		sub = nil;
	}
	_subtitleLabel.text = sub ?: @"";

	// 温度取整显示，和 iOS 6 一致（不显示小数）
	_tempLabel.text = [[Settings shared] formatTemperature:report.temperature];

	NSString *cond = report.conditionText;
	if ([cond length] == 0) cond = [WeatherReport textForCondition:report.condition];
	_conditionLabel.text = cond;

	if ([report.daily count] > 0) {
		WeatherDay *today = [report.daily objectAtIndex:0];
		Settings *st = [Settings shared];
		_highLowLabel.text = [NSString stringWithFormat:@"最高 %@   最低 %@",
			[st formatTemperature:today.tempMax],
			[st formatTemperature:today.tempMin]];
	} else {
		_highLowLabel.text = @"";
	}

	NSString *src = report.sourceName ?: @"";
	_updatedLabel.text = [report.updateTime length] > 0
		? [NSString stringWithFormat:@"更新于 %@   ·   %@", report.updateTime, src]
		: src;

	[self rebuildHourly];
	[self rebuildDetails];

	// 图表与日出弧线
	[_hourlyChart setHourlyData:report.hourly];
	[_sunArc updateWithReport:report];

	[UIView animateWithDuration:0.2 animations:^{
		_detailsCard.alpha = 1.0;
		_hourlyScroll.alpha = 1.0;
		_hourlyChart.alpha = 1.0;
		_sunArc.alpha = 1.0;
	}];

	[self computeWeekRange];
	[_tableView reloadData];

	// 7 日趋势图：放在列表末尾，作为"一眼看趋势"的收尾
	[self rebuildDailyChartFooter];

	[self.spinner stopAnimating];
	self.statusLabel.hidden = YES;
	_loadingOverlay.hidden = YES;
	[_refreshControl endRefreshing];
}

- (void)showError:(NSError *)error {
	[self.spinner stopAnimating];
	[_refreshControl endRefreshing];
	_loadingOverlay.hidden = NO;
	self.statusLabel.hidden = NO;

	NSString *msg = [error localizedDescription];
	if ([msg length] == 0) msg = @"未知错误";
	// 给出可操作的提示，而不是只显示错误码
	self.statusLabel.text = [NSString stringWithFormat:
		@"获取天气失败\n%@\n\n下拉可重试", msg];
	_tempLabel.text = @"—";
}

#pragma mark - 逐时条

- (void)rebuildHourly {
	// 清空旧的
	for (UIView *v in [_hourlyScroll subviews]) {
		[v removeFromSuperview];
	}

	NSArray *hours = self.report.hourly;
	if ([hours count] == 0) {
		UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(0, 26, _hourlyScroll.bounds.size.width, 20)];
		[WeatherStyle styleCaptionLabel:l size:12.0];
		l.text = @"暂无逐时数据";
		l.textAlignment = NSTextAlignmentCenter;
		[_hourlyScroll addSubview:l];
		_hourlyScroll.contentSize = _hourlyScroll.bounds.size;
		return;
	}

	const CGFloat cellW = 58.0;
	CGFloat h = _hourlyScroll.bounds.size.height;
	for (NSInteger i = 0; i < (NSInteger)[hours count]; i++) {
		WeatherHour *wh = [hours objectAtIndex:i];
		HourCell *cell = [[HourCell alloc] initWithFrame:
			CGRectMake(i * cellW, 0, cellW, h)];

		cell.timeLabel.text = (i == 0) ? @"现在" : wh.timeLabel;
		cell.icon.image = [WeatherStyle iconForCondition:wh.condition
		                                          isDay:wh.isDay
		                                           size:34.0];
		cell.tempLabel.text = [[Settings shared] formatTemperature:wh.temperature];
		// 降水概率只在有意义的阈值上显示，避免满屏蓝色小字
		if (wh.precipChance >= 20) {
			cell.popLabel.text = [NSString stringWithFormat:@"%ld%%", (long)wh.precipChance];
		} else {
			cell.popLabel.text = @"";
		}
		[_hourlyScroll addSubview:cell];
	}
	_hourlyScroll.contentSize = CGSizeMake([hours count] * cellW, h);
}

#pragma mark - 详情卡片

- (UIView *)detailItemAtX:(CGFloat)x
                       y:(CGFloat)y
                     top:(NSString *)top
                  bottom:(NSString *)bottom {
	UIView *box = [[UIView alloc] initWithFrame:CGRectMake(x, y, 96, 40)];

	UILabel *t = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 96, 16)];
	[WeatherStyle styleCaptionLabel:t size:11.0];
	t.text = top;
	t.textAlignment = NSTextAlignmentCenter;
	t.textColor = [UIColor colorWithWhite:1.0 alpha:0.70];
	[box addSubview:t];

	UILabel *b = [[UILabel alloc] initWithFrame:CGRectMake(0, 15, 96, 24)];
	b.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:15.0];
	if (b.font == nil) b.font = [UIFont boldSystemFontOfSize:15.0];
	b.textColor = [UIColor whiteColor];
	b.text = bottom;
	b.textAlignment = NSTextAlignmentCenter;
	b.backgroundColor = [UIColor clearColor];
	b.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.3];
	b.shadowOffset = CGSizeMake(0, -1);
	[box addSubview:b];

	return box;
}

- (void)rebuildDetails {
	for (UIView *v in [_detailsCard subviews]) {
		[v removeFromSuperview];
	}

	WeatherReport *r = self.report;

	// 3 行 × 3 列。数值缺失时显示 "—"，不要留空白显得像渲染失败。
	NSString *humi = r.humidity >= 0
		? [NSString stringWithFormat:@"%ld%%", (long)r.humidity] : @"—";
	NSString *wind = r.windSpeed > 0
		? [NSString stringWithFormat:@"%.0f km/h", r.windSpeed] : @"—";
	NSString *feels = [[Settings shared] formatTemperature:r.apparentTemperature];
	NSString *press = r.pressure > 0
		? [NSString stringWithFormat:@"%.0f hPa", r.pressure] : @"—";
	NSString *air = [r.airQualityText length] > 0 ? r.airQualityText : @"—";
	if (r.aqi >= 0 && [r.airQualityText length] == 0) {
		air = [NSString stringWithFormat:@"%ld", (long)r.aqi];
	}
	// 能见度：Open-Meteo 给的是米，转成公里
	NSString *vis = r.visibility >= 0
		? [NSString stringWithFormat:@"%.1f km", r.visibility / 1000.0] : @"—";
	// 露点：差距越大越干爽
	NSString *dew = r.dewPoint > -900
		? [[Settings shared] formatTemperature:r.dewPoint] : @"—";
	// 紫外线：指数 + 强度描述
	NSString *uv = r.uvIndex >= 0
		? [NSString stringWithFormat:@"%.0f %@", r.uvIndex, [self uvLevelText:r.uvIndex]] : @"—";
	// 阵风
	NSString *gust = r.windGusts > 0
		? [NSString stringWithFormat:@"%.0f km/h", r.windGusts] : @"—";

	NSString *windTop = [r.windDirection length] > 0 ? r.windDirection : @"风速";

	NSArray *labels = @[@"体感", @"湿度", windTop,
	                    @"紫外线", @"能见度", @"露点",
	                    @"气压", @"阵风", @"空气质量"];
	NSArray *vals   = @[feels, humi, wind,
	                    uv, vis, dew,
	                    press, gust, air];

	for (NSInteger i = 0; i < 9; i++) {
		CGFloat col = (CGFloat)(i % 3);
		CGFloat row = (CGFloat)(i / 3);
		CGFloat x = 4 + col * 96;
		CGFloat y = 8 + row * 44;
		UIView *item = [self detailItemAtX:x y:y
		                               top:[labels objectAtIndex:i]
		                            bottom:[vals objectAtIndex:i]];
		item.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin;
		[_detailsCard addSubview:item];
	}

	// 行间细分隔线
	for (NSInteger row = 1; row < 3; row++) {
		UIView *line = [[UIView alloc] initWithFrame:
			CGRectMake(12, 8 + row * 44 - 4, _detailsCard.bounds.size.width - 24, 0.5)];
		line.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
		line.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_detailsCard addSubview:line];
	}
}

// 紫外线指数分档（WHO 标准）
- (NSString *)uvLevelText:(double)uv {
	if (uv < 3)  return @"弱";
	if (uv < 6)  return @"中等";
	if (uv < 8)  return @"强";
	if (uv < 11) return @"很强";
	return @"极强";
}

#pragma mark - 7 日趋势图页脚

- (void)rebuildDailyChartFooter {
	if ([self.report.daily count] < 2) {
		_tableView.tableFooterView = nil;
		return;
	}

	CGFloat W = 320.0;
	UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 168)];
	footer.backgroundColor = [UIColor clearColor];
	footer.opaque = NO;

	UIView *card = [WeatherStyle glassCardWithFrame:CGRectMake(10, 8, W - 20, 150)];
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[footer addSubview:card];

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(12, 6, 220, 14)];
	[WeatherStyle styleCaptionLabel:title size:11.0];
	title.text = @"7 日温度趋势";
	title.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
	[card addSubview:title];

	TemperatureChartView *chart = [[TemperatureChartView alloc] initWithFrame:
		CGRectMake(4, 20, W - 28, 124)];
	chart.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[card addSubview:chart];
	[chart setDailyData:self.report.daily];

	_tableView.tableFooterView = footer;
}

#pragma mark - 温度条坐标

- (void)computeWeekRange {
	_weekMin = 999;
	_weekMax = -999;
	for (WeatherDay *d in self.report.daily) {
		if (d.tempMin < _weekMin) _weekMin = d.tempMin;
		if (d.tempMax > _weekMax) _weekMax = d.tempMax;
	}
	if (_weekMax <= _weekMin) {
		_weekMin = _weekMin - 1;
		_weekMax = _weekMax + 1;
	}
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self.report.daily count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"WeatherDayCell";
	WeatherDayCell *cell = (WeatherDayCell *)[tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[WeatherDayCell alloc] initWithStyle:UITableViewCellStyleDefault
		                             reuseIdentifier:ident];
	}

	NSArray *daily = self.report.daily;
	NSInteger idx = indexPath.row;
	if (idx < 0 || idx >= (NSInteger)[daily count]) return cell;

	WeatherDay *d = [daily objectAtIndex:idx];
	cell.dayLabel.text = d.dayLabel;
	cell.conditionLabel.text = d.conditionText;
	cell.lowLabel.text = [[Settings shared] formatTemperature:d.tempMin];
	cell.highLabel.text = [[Settings shared] formatTemperature:d.tempMax];
	cell.icon.image = [WeatherStyle iconForCondition:d.condition
	                                          isDay:self.report.isDay
	                                           size:32.0];

	// 温度条：把 [weekMin, weekMax] 映射到 62pt 宽度
	CGFloat W = 62.0;
	double span = _weekMax - _weekMin;
	if (span <= 0.1) span = 1.0;
	CGFloat x0 = (CGFloat)((d.tempMin - _weekMin) / span) * W;
	CGFloat x1 = (CGFloat)((d.tempMax - _weekMin) / span) * W;
	// 保证至少 3pt 可见，否则极窄区间会看不见
	if (x1 - x0 < 3.0) x1 = x0 + 3.0;
	if (x1 > W) x1 = W;

	cell.barFill.frame = CGRectMake(x0, 0, x1 - x0, 4);
	// 颜色按温度冷暖插值：冷蓝 -> 暖橙
	CGFloat t = (CGFloat)((d.tempMax - _weekMin) / span);
	cell.barFill.backgroundColor = [UIColor colorWithRed:0.45 + 0.53 * t
	                                               green:0.72 - 0.20 * t
	                                                blue:0.98 - 0.62 * t
	                                               alpha:0.95];

	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
}

#pragma mark - WeatherServiceDelegate

- (void)weatherService:(WeatherService *)service
         didLoadReport:(WeatherReport *)report
               forCity:(City *)city {
	if (![self isDataForCurrentCity:city]) return;
	[self renderReport:report];
}

- (void)weatherService:(WeatherService *)service
        didFailForCity:(City *)city
                 error:(NSError *)error {
	if (![self isDataForCurrentCity:city]) return;
	[self showError:error];
}

// 页面可能已切到别的城市，而旧请求的回调才排到主队列。丢弃这类回调，
// 否则会串页并污染 loadedCityName（pager 据此判断是否需要重新请求）。
- (BOOL)isDataForCurrentCity:(City *)city {
	return city != nil && self.requestedCityName != nil &&
	       [city.name isEqualToString:self.requestedCityName];
}

- (void)weatherService:(WeatherService *)service
  didUpdateAirQuality:(WeatherReport *)report
              forCity:(City *)city {
	// AQI 是晚到的补充数据，只刷新详情卡，不整页重绘。
	if (self.report != report) return;
	[self rebuildDetails];
}

@end
