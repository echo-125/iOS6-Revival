#import "BriefingViewController.h"

#import "ArchiveViewController.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHAPI.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "MHToast.h"

// ============================================================================
// 早报首页（终版第二轮减法）：367pt 可视区内只放 2 张舒展的大卡片。
//
// 本轮做了三件事：
//   1. **删掉底部两个按钮**：「阅读完整播报稿」搬到资讯页导航栏，
//      「重生成今日早报」搬到设置页「维护」分组。首页只负责「听」和「看天气」。
//   2. **修掉天气卡文字重叠**：上一版温度 40pt 落在 y=34..72，
//      而穿衣建议在 y=54..94 —— 两块直接叠在一起（真机截图上「19.3°」压在
//      「建议长袖加薄外套」上面）。现在用一条分割线把「温度区」和「建议区」
//      物理隔开，两区纵向完全不交叠。
//   3. **修掉缓存状态截断**：`● 已离线 1.1 MB` 原来是右侧 88pt 小标签，
//      被截成「已离线 1.1...」。现在给它独立的整行（宽 256pt），彻底放得下。
//
// 纵向几何（可用 367pt = 480 - 20 状态栏 - 44 导航 - 49 TabBar）：
//   顶部留白 16
//   天气卡   y=16   h=144  → 16..160
//   卡片间距 16
//   播放器卡 y=176  h=172  → 176..348
//   底部留白 19
//   总底边 348 <= 351（要求 <= 351pt）
// ============================================================================

static const CGFloat kSideMargin = 12.0;

static const CGFloat kWeatherTop = 16.0;
static const CGFloat kWeatherHeight = 144.0;

static const CGFloat kPlayerTop = 176.0;
static const CGFloat kPlayerHeight = 172.0;

// 卡片内边距：所有文字都要留出它。
static const CGFloat kCardInset = 14.0;

#pragma mark - Card 1：天气主卡

// 内部几何（相对卡片，卡高 144）：
//   Row1  y=14  h=20  →  14..34   左：城市·日期      右：天气现象
//   Row2  y=40  h=46  →  40..86   左：40pt 大温度     右：温度区间·降水
//   分割线 y=94  h=1  →  94..95   #293241，左右缩进 14
//   Row3  y=102 h=36  → 102..138  通栏 2 行穿衣/带伞建议
// 四个区块两两不交叠（Row2 结束 86 < 分割线 94；分割线 95 < Row3 开始 102）。
@interface MHWeatherCardView : UIView

@property (nonatomic, strong) UILabel *cityDateLabel;
@property (nonatomic, strong) UILabel *conditionLabel;
@property (nonatomic, strong) UILabel *temperatureLabel;
@property (nonatomic, strong) UILabel *rangeLabel;
@property (nonatomic, strong) UILabel *adviceLabel;

- (void)updateWithBriefing:(MHBriefing *)briefing;
- (void)showPlaceholder:(NSString *)text;

@end

@implementation MHWeatherCardView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;

		CGFloat w = frame.size.width;

		UIImageView *bg = [[UIImageView alloc] initWithFrame:self.bounds];
		bg.image = [MHStyle darkCardImageWithSize:frame.size radius:12];
		bg.opaque = YES;
		bg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		[self addSubview:bg];

		// ---- Row 1（y=14, h=20）----
		// 左右两块必须严格分开：左边城市日期占左侧，右边天气现象占右侧，
		// 两者宽度之和不能超过可用宽度（296 - 28 = 268）。
		// 左 150 + 右 112 = 262 < 268，中间留 6pt 空隙。
		CGFloat innerW = w - kCardInset * 2;
		CGFloat leftW = 150.0;
		CGFloat rightW = 112.0;
		if (leftW + rightW > innerW) {
			rightW = innerW - leftW;
			if (rightW < 60)
				rightW = 60;
		}

		_cityDateLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kCardInset, 14, leftW, 20)];
		_cityDateLabel.font = MHFontRegular(15.0);
		_cityDateLabel.textColor = MHColorTextMuted;
		_cityDateLabel.backgroundColor = [UIColor clearColor];
		_cityDateLabel.opaque = NO;
		_cityDateLabel.adjustsFontSizeToFitWidth = YES;
		_cityDateLabel.minimumScaleFactor = 0.8;
		[self addSubview:_cityDateLabel];

		_conditionLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(w - kCardInset - rightW, 14, rightW, 20)];
		_conditionLabel.font = MHFontRegular(15.0);
		_conditionLabel.textColor = MHColorTextTertiaryDark;
		_conditionLabel.textAlignment = NSTextAlignmentRight;
		_conditionLabel.backgroundColor = [UIColor clearColor];
		_conditionLabel.opaque = NO;
		_conditionLabel.adjustsFontSizeToFitWidth = YES;
		_conditionLabel.minimumScaleFactor = 0.8;
		_conditionLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_conditionLabel];

		// ---- Row 2（y=40, h=46）----
		// 大温度占左侧 128pt，右侧文字从 142 起，两块不交叠。
		// 温度 label 高度 46pt 但文字视觉只在中间，右侧说明文字垂直居中于它。
		CGFloat tempW = 128.0;
		_temperatureLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kCardInset, 40, tempW, 46)];
		_temperatureLabel.font = MHFontBold(40.0);
		_temperatureLabel.textColor = MHColorTextPrimaryDark;
		_temperatureLabel.backgroundColor = [UIColor clearColor];
		_temperatureLabel.opaque = NO;
		_temperatureLabel.adjustsFontSizeToFitWidth = YES;
		_temperatureLabel.minimumScaleFactor = 0.7;
		[self addSubview:_temperatureLabel];

		// 右侧：温度区间 · 降水。x 从 tempW 之后开始，绝不与温度 label 交叠。
		CGFloat rangeX = kCardInset + tempW + 6;
		CGFloat rangeW = w - kCardInset - rangeX;
		if (rangeW < 90)
			rangeW = 90;
		_rangeLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(rangeX, 54, rangeW, 20)];
		_rangeLabel.font = MHFontRegular(15.0);
		_rangeLabel.textColor = MHColorTextMuted;
		_rangeLabel.textAlignment = NSTextAlignmentRight;
		_rangeLabel.backgroundColor = [UIColor clearColor];
		_rangeLabel.opaque = NO;
		_rangeLabel.adjustsFontSizeToFitWidth = YES;
		_rangeLabel.minimumScaleFactor = 0.75;
		_rangeLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_rangeLabel];

		// ---- 分割线（y=92, h=1）----
		// 这条线是「温度区」与「建议区」的物理隔离，修复上一版的文字重叠。
		UIView *divider = [[UIView alloc] initWithFrame:
			CGRectMake(kCardInset, 92, w - kCardInset * 2, 1)];
		divider.backgroundColor = MHColorBorderDark;
		divider.opaque = YES;
		divider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:divider];

		// ---- Row 3（y=99, h=36）通栏 2 行建议 ----
		// 底边 99+36=135 < 144-8=136，正好满足「maxY < 卡高-8」的硬断言。
		// 上一版放在 y=102 导致 maxY=138，超出 2pt 被判压线。
		_adviceLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kCardInset, 99, w - kCardInset * 2, 36)];
		_adviceLabel.font = MHFontRegular(14.5);
		_adviceLabel.textColor = MHColorTextBody;
		_adviceLabel.backgroundColor = [UIColor clearColor];
		_adviceLabel.opaque = NO;
		_adviceLabel.numberOfLines = 2;
		_adviceLabel.lineBreakMode = NSLineBreakByWordWrapping;
		_adviceLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_adviceLabel];
	}
	return self;
}

- (void)updateWithBriefing:(MHBriefing *)briefing
{
	// 城市 · 日期
	NSString *city = [briefing.weatherCity length] > 0 ? briefing.weatherCity : @"天气";
	NSString *dateText = @"";
	NSString *d = briefing.date;   // yyyy-MM-dd
	if ([d length] >= 10) {
		NSInteger month = [[d substringWithRange:NSMakeRange(5, 2)] integerValue];
		NSInteger day = [[d substringWithRange:NSMakeRange(8, 2)] integerValue];
		dateText = [NSString stringWithFormat:@"%ld月%ld日", (long)month, (long)day];
	}
	_cityDateLabel.text = [dateText length] > 0 ?
		[NSString stringWithFormat:@"%@ · %@", city, dateText] : city;

	_conditionLabel.text = [briefing.weatherText length] > 0 ?
		briefing.weatherText : @"—";

	_temperatureLabel.text = [NSString stringWithFormat:@"%.1f°", briefing.temperatureC];

	// 温度区间 · 降水（合并成一行，放在温度右侧）
	NSMutableArray *parts = [NSMutableArray array];
	if (briefing.temperatureMaxC != 0 || briefing.temperatureMinC != 0) {
		[parts addObject:[NSString stringWithFormat:@"%.0f~%.0f°",
			briefing.temperatureMinC, briefing.temperatureMaxC]];
	}
	[parts addObject:[NSString stringWithFormat:@"降水 %ld%%",
		(long)briefing.precipitationProbability]];
	_rangeLabel.text = [parts componentsJoinedByString:@" · "];

	NSString *advice = briefing.weatherAdvice;
	if ([advice length] == 0)
		advice = briefing.weatherSummary;
	_adviceLabel.text = advice ?: @"";
}

- (void)showPlaceholder:(NSString *)text
{
	_cityDateLabel.text = @"天气";
	_temperatureLabel.text = @"—";
	_conditionLabel.text = text ?: @"";
	_rangeLabel.text = @"";
	_adviceLabel.text = @"";
}

@end

#pragma mark - Card 2：音频主播放器卡

// 内部几何（相对卡片，卡高 172）：
//   Row1  y=18  h=46  →  18..64   左：20pt 标题 + 14pt 副标   右：倍速胶囊
//   Row2  y=76  h=56  →  76..132  左：56pt 圆钮   右：滑块 + 时间
//   Row3  y=140 h=20  → 140..160  整行缓存状态
// 三行两两不交叠，底部留 12pt。
@interface MHPlayerCardView : UIView

@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIButton *rateButton;
@property (nonatomic, strong) UISlider *progressSlider;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIView *offlineDot;
@property (nonatomic, strong) UILabel *offlineLabel;
@property (nonatomic, strong) UIProgressView *downloadProgress;

- (void)updateWithBriefing:(MHBriefing *)briefing;
- (void)updatePlayerState:(MHAudioPlayerState)state
              currentTime:(NSTimeInterval)currentTime
                 duration:(NSTimeInterval)duration
             metaDuration:(NSTimeInterval)metaDuration;
- (void)updateOfflineStatus:(NSString *)text cached:(BOOL)cached downloading:(BOOL)downloading;
- (void)showDownloadProgress:(double)fraction;
- (void)showPlaceholder:(NSString *)text;

@end

@implementation MHPlayerCardView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;

		CGFloat w = frame.size.width;

		UIImageView *bg = [[UIImageView alloc] initWithFrame:self.bounds];
		bg.image = [MHStyle darkCardImageWithSize:frame.size radius:12];
		bg.opaque = YES;
		bg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		[self addSubview:bg];

		// ---- Row 1（y=18, h=46）----
		CGFloat rateW = 52, rateH = 26;
		_rateButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_rateButton.frame = CGRectMake(w - kCardInset - rateW, 18, rateW, rateH);
		[_rateButton setTitle:@"1.0x" forState:UIControlStateNormal];
		[_rateButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_rateButton.titleLabel.font = MHFontBold(14.0);
		[_rateButton setBackgroundImage:
			[MHStyle roundedImageWithSize:CGSizeMake(rateW, rateH) radius:rateH / 2.0
				fill:MHColorHex(0x1E2A3A) border:MHColorHex(0x2F4257) borderWidth:1]
			forState:UIControlStateNormal];
		_rateButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_rateButton];

		CGFloat titleW = w - kCardInset * 2 - rateW - 8;

		_titleLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kCardInset, 18, titleW, 26)];
		_titleLabel.font = MHFontBold(20.0);
		_titleLabel.textColor = MHColorTextPrimaryDark;
		_titleLabel.text = @"今日科技早报";
		_titleLabel.backgroundColor = [UIColor clearColor];
		_titleLabel.opaque = NO;
		_titleLabel.adjustsFontSizeToFitWidth = YES;
		_titleLabel.minimumScaleFactor = 0.8;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_titleLabel];

		_subtitleLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kCardInset, 46, titleW, 18)];
		_subtitleLabel.font = MHFontRegular(14.0);
		_subtitleLabel.textColor = MHColorTextMuted;
		_subtitleLabel.backgroundColor = [UIColor clearColor];
		_subtitleLabel.opaque = NO;
		_subtitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_subtitleLabel];

		// ---- Row 2（y=76, h=56）----
		CGFloat btnSize = 56.0;
		CGFloat btnY = 76.0;

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(kCardInset, btnY, btnSize, btnSize);
		[_playButton setBackgroundImage:
			[MHStyle circleButtonImageWithSize:btnSize
				topColor:MHColorBlueLight bottomColor:MHColorBlue]
			forState:UIControlStateNormal];
		[_playButton setImage:[MHStyle playIconWithSize:CGSizeMake(22, 22)
			color:[UIColor whiteColor]] forState:UIControlStateNormal];
		[self addSubview:_playButton];

		CGFloat sliderX = kCardInset + btnSize + 12;
		CGFloat sliderW = w - sliderX - kCardInset;

		_progressSlider = [[UISlider alloc] initWithFrame:
			CGRectMake(sliderX, btnY + 2, sliderW, 22)];
		_progressSlider.minimumValue = 0;
		_progressSlider.maximumValue = 1;
		_progressSlider.value = 0;
		_progressSlider.minimumTrackTintColor = MHColorBlueLight;
		_progressSlider.maximumTrackTintColor = MHColorHex(0x2A3546);
		_progressSlider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_progressSlider];

		_timeLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(sliderX, btnY + 30, sliderW, 20)];
		_timeLabel.font = MHFontMonoBold(14.5);
		_timeLabel.textColor = MHColorNavButtonText;
		_timeLabel.backgroundColor = [UIColor clearColor];
		_timeLabel.opaque = NO;
		_timeLabel.text = @"0:00 / —:—";
		_timeLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_timeLabel];

		// ---- Row 3（y=140, h=20）整行缓存状态 ----
		// 上一版这个 label 只有 88pt 宽，真机上被截成「已离线 1.1...」。
		// 现在独立成整行：圆点 + 占满剩余宽度的文字。
		_offlineDot = [[UIView alloc] initWithFrame:
			CGRectMake(kCardInset, 147, 7, 7)];
		_offlineDot.backgroundColor = MHColorGreenLight;
		_offlineDot.opaque = YES;
		_offlineDot.hidden = YES;
		[self addSubview:_offlineDot];

		CGFloat offX = kCardInset + 15;
		_offlineLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(offX, 140, w - offX - kCardInset, 20)];
		_offlineLabel.font = MHFontRegular(13.5);
		_offlineLabel.textColor = MHColorGreenLight;
		_offlineLabel.textAlignment = NSTextAlignmentLeft;
		_offlineLabel.backgroundColor = [UIColor clearColor];
		_offlineLabel.opaque = NO;
		_offlineLabel.lineBreakMode = NSLineBreakByClipping;
		_offlineLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_offlineLabel];

		// 下载进度细条（下载中才显示，贴在 Row3 下方）
		_downloadProgress = [[UIProgressView alloc] initWithProgressViewStyle:
			UIProgressViewStyleDefault];
		_downloadProgress.frame = CGRectMake(kCardInset, 163, w - kCardInset * 2, 2);
		_downloadProgress.hidden = YES;
		_downloadProgress.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_downloadProgress];
	}
	return self;
}

- (void)updateWithBriefing:(MHBriefing *)briefing
{
	_titleLabel.text = @"今日科技早报";

	NSString *date = briefing.date;
	if ([date length] >= 10)
		date = [date substringFromIndex:5];
	NSUInteger chars = [briefing.broadcastScript length];
	if (chars > 0) {
		_subtitleLabel.text = [NSString stringWithFormat:@"%@ · %lu 字",
			date ?: @"", (unsigned long)chars];
	} else {
		_subtitleLabel.text = date ?: @"";
	}
}

- (void)updatePlayerState:(MHAudioPlayerState)state
              currentTime:(NSTimeInterval)currentTime
                 duration:(NSTimeInterval)duration
             metaDuration:(NSTimeInterval)metaDuration
{
	BOOL playing = (state == MHAudioPlayerStatePlaying);
	UIImage *icon = playing ?
		[MHStyle pauseIconWithSize:CGSizeMake(22, 22) color:[UIColor whiteColor]] :
		[MHStyle playIconWithSize:CGSizeMake(22, 22) color:[UIColor whiteColor]];
	[_playButton setImage:icon forState:UIControlStateNormal];
	_playButton.imageEdgeInsets = playing ? UIEdgeInsetsZero :
		UIEdgeInsetsMake(0, 2, 0, 0);

	NSTimeInterval total = duration;
	if (total <= 0)
		total = metaDuration;

	_timeLabel.text = [NSString stringWithFormat:@"%@ / %@",
		MHFormatDuration(currentTime),
		(total > 0 ? MHFormatDuration(total) : @"—:—")];

	if (total > 0) {
		_progressSlider.maximumValue = total;
		_progressSlider.value = currentTime;
	} else {
		_progressSlider.maximumValue = 1;
		_progressSlider.value = 0;
	}
}

- (void)updateOfflineStatus:(NSString *)text cached:(BOOL)cached downloading:(BOOL)downloading
{
	_offlineLabel.text = text ?: @"";
	if (downloading) {
		_offlineLabel.textColor = MHColorAccent;
		_offlineDot.backgroundColor = MHColorAccent;
		_offlineDot.hidden = NO;
	} else if (cached) {
		_offlineLabel.textColor = MHColorGreenLight;
		_offlineDot.backgroundColor = MHColorGreenLight;
		_offlineDot.hidden = NO;
	} else {
		_offlineLabel.textColor = MHColorOrange;
		_offlineDot.backgroundColor = MHColorOrange;
		_offlineDot.hidden = NO;
	}
}

- (void)showDownloadProgress:(double)fraction
{
	_downloadProgress.hidden = NO;
	[_downloadProgress setProgress:(float)fraction animated:NO];
	if (fraction >= 1.0)
		_downloadProgress.hidden = YES;
}

- (void)showPlaceholder:(NSString *)text
{
	_titleLabel.text = text ?: @"今日科技早报";
	_subtitleLabel.text = @"";
	_timeLabel.text = @"0:00 / —:—";
	_offlineLabel.text = @"";
	_offlineDot.hidden = YES;
}

@end

#pragma mark - 主控制器

@interface BriefingViewController ()

@property (nonatomic, strong) MHWeatherCardView *weatherCard;
@property (nonatomic, strong) MHPlayerCardView *playerCard;

@property (nonatomic, strong) NSTimer *playbackTimer;
@property (nonatomic, assign) BOOL userDraggingSlider;
@property (nonatomic, strong) UIActivityIndicatorView *refreshSpinner;
@property (nonatomic, assign) BOOL refreshing;

@end

@implementation BriefingViewController

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"早报";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat contentW = w - kSideMargin * 2;

	// --- Card 1：天气主卡 y=16 h=144 ---
	_weatherCard = [[MHWeatherCardView alloc] initWithFrame:
		CGRectMake(kSideMargin, kWeatherTop, contentW, kWeatherHeight)];
	_weatherCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_weatherCard];

	// --- Card 2：播放器卡 y=176 h=172 ---
	_playerCard = [[MHPlayerCardView alloc] initWithFrame:
		CGRectMake(kSideMargin, kPlayerTop, contentW, kPlayerHeight)];
	_playerCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_playerCard];

	// 注意：底部两个按钮（阅读完整播报稿 / 重生成）已按本轮要求**删除**，
	// 分别迁到「资讯」页导航栏和「设置」页「维护」分组。

	// --- 导航栏按钮：往期 / 刷新 ---
	UIBarButtonItem *archive = [[UIBarButtonItem alloc] initWithTitle:@"往期"
		style:UIBarButtonItemStyleBordered target:self action:@selector(showArchive:)];
	self.navigationItem.leftBarButtonItem = archive;

	UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(refreshTapped:)];
	self.navigationItem.rightBarButtonItem = refresh;

	// --- 交互绑定 ---
	[_playerCard.playButton addTarget:self action:@selector(playTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[_playerCard.rateButton addTarget:self action:@selector(rateTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[_playerCard.progressSlider addTarget:self action:@selector(sliderDown:)
		forControlEvents:UIControlEventTouchDown];
	[_playerCard.progressSlider addTarget:self action:@selector(sliderChanged:)
		forControlEvents:UIControlEventValueChanged];
	[_playerCard.progressSlider addTarget:self action:@selector(sliderUp:)
		forControlEvents:(UIControlEventTouchUpInside | UIControlEventTouchUpOutside)];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(briefingDidUpdate:)
		name:MHBriefingDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(playerStateChanged:)
		name:MHAudioPlayerStateChangedNotification object:nil];

	[self render];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self render];
	if ([MHDataStore shared].briefingState == MHConnectionStateUnknown)
		[[MHDataStore shared] refreshBriefingForce:NO];
}

- (void)viewDidAppear:(BOOL)animated
{
	[super viewDidAppear:animated];
	[self startPlaybackTimer];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self stopPlaybackTimer];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	if (_playbackTimer != nil)
		[_playbackTimer invalidate];
}

#pragma mark - 渲染

- (void)render
{
	MHDataStore *store = [MHDataStore shared];
	MHBriefing *briefing = store.briefing;

	if (briefing != nil) {
		[_weatherCard updateWithBriefing:briefing];
		[_playerCard updateWithBriefing:briefing];
	} else {
		NSString *placeholder = @"—";
		if (store.briefingState == MHConnectionStateLoading)
			placeholder = @"加载中…";
		else if (store.briefingState == MHConnectionStateError)
			placeholder = store.briefingError ?: @"加载失败";
		[_weatherCard showPlaceholder:placeholder];
		[_playerCard showPlaceholder:placeholder];
	}

	[self updatePlayer];
	[self updateOfflineStatus];

	self.title = (store.briefingState == MHConnectionStateError && briefing != nil) ?
		@"早报（离线）" : @"早报";
}

- (void)updatePlayer
{
	MHAudioPlayer *player = [MHAudioPlayer shared];
	MHBriefing *briefing = [MHDataStore shared].briefing;

	NSTimeInterval metaDuration = (briefing != nil) ? briefing.audio.durationSec : 0;

	[_playerCard updatePlayerState:player.state
		currentTime:player.currentTime
		   duration:player.duration
	     metaDuration:metaDuration];
	[_playerCard.rateButton setTitle:[player rateLabel] forState:UIControlStateNormal];
}

- (void)updateOfflineStatus
{
	MHBriefing *briefing = [MHDataStore shared].briefing;
	MHAudioMeta *meta = briefing.audio;
	if (meta == nil || [briefing.date length] == 0) {
		[_playerCard updateOfflineStatus:@"无音频" cached:NO downloading:NO];
		return;
	}

	MHAudioCache *cache = [MHAudioCache shared];
	BOOL downloading = [cache isDownloadingForDate:briefing.date];
	BOOL cached = [cache isCachedForDate:briefing.date];

	NSString *text = [cache statusLabelForDate:briefing.date];
	[_playerCard updateOfflineStatus:text cached:cached downloading:downloading];

	if (downloading)
		[_playerCard showDownloadProgress:[cache progressForDate:briefing.date]];
	else
		_playerCard.downloadProgress.hidden = YES;
}

#pragma mark - 通知

- (void)briefingDidUpdate:(NSNotification *)note
{
	[self render];
}

- (void)playerStateChanged:(NSNotification *)note
{
	[self updatePlayer];
}

#pragma mark - 音频

- (void)playTapped:(id)sender
{
	MHAudioPlayer *player = [MHAudioPlayer shared];

	if (player.state == MHAudioPlayerStatePlaying) {
		[player pause];
		return;
	}

	if ([player isLoaded]) {
		[player play];
		return;
	}

	MHBriefing *briefing = [MHDataStore shared].briefing;
	if (briefing.audio == nil || [briefing.date length] == 0) {
		[MHToast show:@"本期早报没有生成音频"];
		return;
	}

	NSString *date = briefing.date;
	MHAudioMeta *meta = briefing.audio;
	MHAudioCache *cache = [MHAudioCache shared];

	if ([cache isCachedForDate:date]) {
		[self playLocalForDate:date];
		return;
	}

	[_playerCard updateOfflineStatus:@"下载中…" cached:NO downloading:YES];

	[cache ensureAudioForDate:date meta:meta
		progress:^(double fraction, long long received, long long expected) {
			if ([date isEqualToString:[MHDataStore shared].briefing.date]) {
				[_playerCard updateOfflineStatus:
					[NSString stringWithFormat:@"下载中 %.0f%%", fraction * 100]
					cached:NO downloading:YES];
				[_playerCard showDownloadProgress:fraction];
			}
		}
		completion:^(NSString *path, NSError *error) {
			[self updateOfflineStatus];
			if (error != nil) {
				[MHToast show:[NSString stringWithFormat:@"音频下载失败：%@",
					[MHAPI messageForError:error]]];
				return;
			}
			[self playLocalForDate:date];
		}];
}

- (void)playLocalForDate:(NSString *)date
{
	NSString *path = [[MHAudioCache shared] pathForDate:date];
	NSError *error = nil;
	MHAudioPlayer *player = [MHAudioPlayer shared];

	NSString *title = [NSString stringWithFormat:@"%@ 早报", date];
	if (![player loadFileAtPath:path title:title error:&error]) {
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		[self updateOfflineStatus];
		[MHToast show:[NSString stringWithFormat:@"无法播放：%@",
			[MHAPI messageForError:error]]];
		return;
	}

	[player play];
	[self startPlaybackTimer];
	[self updatePlayer];
}

- (void)rateTapped:(id)sender
{
	MHAudioPlayer *player = [MHAudioPlayer shared];
	[player nextRate];
	[_playerCard.rateButton setTitle:[player rateLabel] forState:UIControlStateNormal];
}

- (void)sliderDown:(id)sender
{
	_userDraggingSlider = YES;
}

- (void)sliderChanged:(id)sender
{
	NSTimeInterval value = _playerCard.progressSlider.value;
	MHAudioPlayer *player = [MHAudioPlayer shared];
	MHBriefing *briefing = [MHDataStore shared].briefing;

	NSTimeInterval total = player.duration;
	if (total <= 0)
		total = briefing.audio.durationSec;

	_playerCard.timeLabel.text = [NSString stringWithFormat:@"%@ / %@",
		MHFormatDuration(value),
		(total > 0 ? MHFormatDuration(total) : @"—:—")];
}

- (void)sliderUp:(id)sender
{
	_userDraggingSlider = NO;
	[[MHAudioPlayer shared] seekToTime:_playerCard.progressSlider.value];
	[self updatePlayer];
}

#pragma mark - 播放定时器

- (void)startPlaybackTimer
{
	if (_playbackTimer != nil)
		return;
	_playbackTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
		selector:@selector(playbackTick:) userInfo:nil repeats:YES];
}

- (void)stopPlaybackTimer
{
	if (_playbackTimer != nil) {
		[_playbackTimer invalidate];
		_playbackTimer = nil;
	}
}

- (void)playbackTick:(NSTimer *)timer
{
	if (_userDraggingSlider)
		return;
	[self updatePlayer];
}

#pragma mark - 刷新（Bug 1）

// 这是 Bug 1 的修复主体。原来的实现有三个问题：
//   1. 只在 viewDidLoad 里 init 一次 UIBarButtonItem，没有可点的视觉反馈；
//   2. refreshTapped: 里同步调了两个 refresh，但 store 在 _briefingLoading 时
//      直接 return，用户连点或第一次没生效时完全无感；
//   3. 请求结束无论成功失败都没有任何 UI 反馈 —— 这就是「点击无反应」。
//
// 现在：
//   * 点下去立刻把右栏按钮换成 UIActivityIndicatorView 并禁用，看得见在转；
//   * force = YES 绕过 ETag（store 里显式传 nil 的 If-None-Match）；
//   * 同时刷早报 + 归档，两个都回来才算完；
//   * 结束**必定**弹 MHToast：早报已更新 / 已是最新早报 / 具体失败原因。
- (void)refreshTapped:(id)sender
{
	if (_refreshing) {
		[MHToast show:@"正在刷新，请稍候"];
		return;
	}
	_refreshing = YES;

	[self beginRefreshSpinner];
	MHLog(@"手动刷新触发：强制绕过 ETag，同时刷新早报与归档");

	__block BOOL briefingDone = NO;
	__block BOOL archiveDone = NO;
	__block MHRefreshOutcome briefingOutcome = MHRefreshOutcomeFailed;
	__block NSError *briefingError = nil;

	void (^maybeFinish)(void) = ^{
		if (!briefingDone || !archiveDone)
			return;

		[self endRefreshSpinner];
		_refreshing = NO;

		NSString *message = nil;
		switch (briefingOutcome) {
			case MHRefreshOutcomeUpdated:
				message = @"早报已更新";
				break;
			case MHRefreshOutcomeNotModified:
				message = @"已是最新早报";
				break;
			case MHRefreshOutcomeBusy:
				message = @"刷新请求进行中";
				break;
			case MHRefreshOutcomeFailed:
			default:
				message = [NSString stringWithFormat:@"刷新失败：%@",
					[MHAPI messageForError:briefingError] ?: @"未知错误"];
				break;
		}
		MHLog(@"手动刷新结束：outcome=%ld toast=%@", (long)briefingOutcome, message);
		[MHToast show:message];
	};

	[[MHDataStore shared] refreshBriefingForce:YES
		completion:^(MHRefreshOutcome outcome, NSError *error, MHBriefing *briefing) {
			briefingOutcome = outcome;
			briefingError = error;
			briefingDone = YES;
			maybeFinish();
		}];

	[[MHDataStore shared] refreshArchiveWithCompletion:^(NSError *error) {
		archiveDone = YES;
		maybeFinish();
	}];
}

- (void)beginRefreshSpinner
{
	if (_refreshSpinner == nil) {
		_refreshSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:
			UIActivityIndicatorViewStyleWhite];
		_refreshSpinner.hidesWhenStopped = YES;
		_refreshSpinner.frame = CGRectMake(0, 0, 24, 24);
	}
	UIBarButtonItem *item = [[UIBarButtonItem alloc]
		initWithCustomView:_refreshSpinner];
	self.navigationItem.rightBarButtonItem = item;
	[_refreshSpinner startAnimating];
}

- (void)endRefreshSpinner
{
	[_refreshSpinner stopAnimating];
	UIBarButtonItem *refresh = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(refreshTapped:)];
	self.navigationItem.rightBarButtonItem = refresh;
}

#pragma mark - 导航

- (void)showArchive:(id)sender
{
	ArchiveViewController *vc = [[ArchiveViewController alloc] init];
	[self.navigationController pushViewController:vc animated:YES];
}

@end
