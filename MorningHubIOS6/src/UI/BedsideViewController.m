#import "BedsideViewController.h"

#import "AlarmScheduler.h"
#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"

static const CGFloat kClockFontSize = 88.0;

// Bug 2 的两个常量，注释里写清楚为什么是这个值：
//
// 时钟高度：Courier-Bold 88pt 的 lineHeight 实测约 103pt。旧代码写死
// kClockFontSize + 18 = 106，看着够，但 viewDidLoad 时 self.view.bounds 还是
// 竖屏 320×480，y 按 h*0.26=124.8 算；转横屏后 superview 高度从 480 掉到 320，
// autoresizingMask 的 FlexibleHeight 把这个 label 的高度也压掉了 160pt，
// 直接压成负数被夹到 0 —— 这就是「上下被裁掉」的真正原因。
// 现在改成 >= max(120, ceil(lineHeight) + 16)，并且在 viewDidLayoutSubviews
// 里用真实 bounds 重排，不再依赖 autoresizing 猜。
static const CGFloat kClockMinHeight = 120.0;

// 天气 label：横屏 480pt 宽，左上角放到 300pt，右边留 180pt 给闹钟与退出键。
// 旧代码只有 300 但格式是 "12月10日 星期四  阴 16.2°C  15~23°C"，
// 14pt 下实测约 330pt，右边就被切了。
static const CGFloat kDateWeatherWidth = 300.0;


@interface BedsideViewController () <UIGestureRecognizerDelegate>

@property (nonatomic, strong) UILabel *dateWeatherLabel;
@property (nonatomic, strong) UILabel *alarmLabel;
@property (nonatomic, strong) UIButton *exitButton;

@property (nonatomic, strong) UILabel *clockLabel;
@property (nonatomic, strong) UILabel *secondsLabel;
@property (nonatomic, strong) UILabel *gestureHintLabel;

@property (nonatomic, strong) UIView *statusPill;
@property (nonatomic, strong) UIImageView *statusPillBg;
@property (nonatomic, strong) UILabel *statusLabel;

@property (nonatomic, strong) UILabel *brightnessHUD;

@property (nonatomic, strong) UIView *alarmOverlay;

@property (nonatomic, strong) NSTimer *clockTimer;
@property (nonatomic, strong) NSTimer *snoozeTimer;
@property (nonatomic, assign) CGFloat savedBrightness;
@property (nonatomic, assign) CGFloat panStartBrightness;
@property (nonatomic, assign) BOOL didSaveBrightness;
@property (nonatomic, assign) BOOL amberMode;
@property (nonatomic, assign) BOOL alarmActive;
@property (nonatomic, assign) BOOL viewOnScreen;

@end

@implementation BedsideViewController

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.view.opaque = YES;
	self.view.backgroundColor = [UIColor blackColor];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// 左上：日期 + 天气（横屏 480pt 时靠左，宽度 300pt 且紧凑格式）
	_dateWeatherLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 14, kDateWeatherWidth, 20)];
	_dateWeatherLabel.font = MHFontRegular(14.0);
	_dateWeatherLabel.textColor = MHColorHex(0x6B7280);
	_dateWeatherLabel.backgroundColor = [UIColor blackColor];
	_dateWeatherLabel.opaque = YES;
	_dateWeatherLabel.text = @"—";
	// 温度必须在右边完整显示：宁可缩字，也不许截断成 "15~2…"。
	_dateWeatherLabel.adjustsFontSizeToFitWidth = YES;
	_dateWeatherLabel.minimumScaleFactor = 0.72;
	_dateWeatherLabel.lineBreakMode = NSLineBreakByClipping;
	[self.view addSubview:_dateWeatherLabel];

	// 右上：闹钟时间 + 退出键
	_alarmLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 20 - 220, 14, 220 - 52, 20)];
	_alarmLabel.font = MHFontRegular(14.0);
	_alarmLabel.textColor = MHColorHex(0x6B7280);
	_alarmLabel.textAlignment = NSTextAlignmentRight;
	_alarmLabel.backgroundColor = [UIColor blackColor];
	_alarmLabel.opaque = YES;
	_alarmLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	_alarmLabel.text = @"闹钟未开启";
	[self.view addSubview:_alarmLabel];

	_exitButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_exitButton.frame = CGRectMake(w - 20 - 46, 8, 46, 32);
	[_exitButton setTitle:@"退出" forState:UIControlStateNormal];
	[_exitButton setTitleColor:MHColorHex(0x4B5563) forState:UIControlStateNormal];
	_exitButton.titleLabel.font = MHFontRegular(12.0);
	[_exitButton addTarget:self action:@selector(exitBedside:)
		forControlEvents:UIControlEventTouchUpInside];
	_exitButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[self.view addSubview:_exitButton];

	// 正中 88pt 大时钟。
	// 初始 frame 只是占位：真正的尺寸在 viewDidLayoutSubviews 里按真实横屏
	// bounds 重算（见该方法的注释）。这里刻意**不给** FlexibleHeight，
	// 否则父视图高度变化时它会被压扁——那正是 Bug 2 的根因。
	CGFloat clockH = MAX(kClockMinHeight,
		ceilf(MHFontMonoBold(kClockFontSize).lineHeight) + 16.0);
	_clockLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(0, (h - clockH) / 2.0, w, clockH)];
	_clockLabel.font = MHFontMonoBold(kClockFontSize);
	_clockLabel.textAlignment = NSTextAlignmentCenter;
	_clockLabel.textColor = [UIColor whiteColor];
	_clockLabel.backgroundColor = [UIColor blackColor];
	_clockLabel.opaque = YES;
	// 不要 adjustsFontSizeToFitWidth：它会缩字号，反而让「高度够」的断言失去意义。
	// 宽度 480 放 "HH:mm" 绰绰有余，需要缩字说明字号选错了。
	_clockLabel.adjustsFontSizeToFitWidth = NO;
	_clockLabel.lineBreakMode = NSLineBreakByClipping;
	_clockLabel.text = @"--:--";
	_clockLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_clockLabel];

	// 弱化秒数
	_secondsLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(0, h * 0.26 + kClockFontSize + 16, w, 16)];
	_secondsLabel.font = MHFontRegular(12.0);
	_secondsLabel.textAlignment = NSTextAlignmentCenter;
	_secondsLabel.textColor = MHColorHex(0x374151);
	_secondsLabel.backgroundColor = [UIColor blackColor];
	_secondsLabel.opaque = YES;
	_secondsLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_secondsLabel];

	// 极淡手势提示：进入后显示 3 秒自动淡出，避免新用户找不到隐藏手势。
	_gestureHintLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, h - 28, w - 40, 18)];
	_gestureHintLabel.font = MHFontRegular(11.5);
	_gestureHintLabel.textAlignment = NSTextAlignmentCenter;
	_gestureHintLabel.textColor = MHColorHex(0x4B5563);
	_gestureHintLabel.backgroundColor = [UIColor blackColor];
	_gestureHintLabel.opaque = YES;
	_gestureHintLabel.text = @"上下滑动调亮度 · 轻点时钟切换配色";
	[self.view addSubview:_gestureHintLabel];

	// 纯净床头模式：不再显示任何服务器监控胶囊条（本轮删除）。

	// 亮度 HUD
	_brightnessHUD = [[UILabel alloc] initWithFrame:
		CGRectMake(w / 2 - 60, h / 2 - 40, 120, 80)];
	_brightnessHUD.font = MHFontBold(40.0);
	_brightnessHUD.textAlignment = NSTextAlignmentCenter;
	_brightnessHUD.textColor = [UIColor whiteColor];
	_brightnessHUD.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
	_brightnessHUD.opaque = NO;
	_brightnessHUD.alpha = 0;
	_brightnessHUD.userInteractionEnabled = NO;
	[self.view addSubview:_brightnessHUD];

	// 手势：垂直连续拖拽调亮度；轻点时钟切配色
	UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc]
		initWithTarget:self action:@selector(handleBrightnessPan:)];
	pan.minimumNumberOfTouches = 1;
	pan.maximumNumberOfTouches = 1;
	[self.view addGestureRecognizer:pan];

	UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
		initWithTarget:self action:@selector(toggleAmber:)];
	tap.numberOfTapsRequired = 1;
	tap.delegate = self;
	[_clockLabel setUserInteractionEnabled:YES];
	[_clockLabel addGestureRecognizer:tap];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(briefingDidUpdate:) name:MHBriefingDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(alarmDidFire:) name:MHAlarmDidFireNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(playerStateChanged:) name:MHAudioPlayerStateChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(appWillResignActive:) name:UIApplicationWillResignActiveNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(appDidEnterBackground:) name:UIApplicationDidEnterBackgroundNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(appDidBecomeActive:) name:UIApplicationDidBecomeActiveNotification object:nil];

	[self refreshClock];
	[self refreshInfo];
	[self startClockTimer];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];

	_viewOnScreen = YES;
	// 常亮
	[UIApplication sharedApplication].idleTimerDisabled = YES;

	_savedBrightness = [[UIScreen mainScreen] brightness];
	_didSaveBrightness = YES;
	[[UIScreen mainScreen] setBrightness:0.30];

	[[UIApplication sharedApplication] setStatusBarHidden:YES withAnimation:NO];

	// 主界面只允许竖屏；床头页需要横屏，这里显式把状态栏方向切到横屏（手动横屏）。
	UIApplication *app = [UIApplication sharedApplication];
	if ([app respondsToSelector:@selector(setStatusBarOrientation:animated:)])
		[app setStatusBarOrientation:UIInterfaceOrientationLandscapeRight animated:NO];

	// 纯净床头模式：进入时暂停监控轮询（监控仅在监控 Tab 可见时轮询）。
	[[MHDataStore shared] stopMonitorPolling];
	[[MHDataStore shared] refreshBriefingForce:NO];

	_gestureHintLabel.alpha = 1.0;
	[NSObject cancelPreviousPerformRequestsWithTarget:self
		selector:@selector(fadeGestureHint) object:nil];
	[self performSelector:@selector(fadeGestureHint) withObject:nil afterDelay:3.0];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];

	_viewOnScreen = NO;
	[UIApplication sharedApplication].idleTimerDisabled = NO;
	if (_didSaveBrightness)
		[[UIScreen mainScreen] setBrightness:_savedBrightness];
	[[UIApplication sharedApplication] setStatusBarHidden:NO withAnimation:NO];

	// 退出床头页恢复竖屏（主界面仅竖屏）。
	UIApplication *app = [UIApplication sharedApplication];
	if ([app respondsToSelector:@selector(setStatusBarOrientation:animated:)])
		[app setStatusBarOrientation:UIInterfaceOrientationPortrait animated:NO];

	[[MHDataStore shared] stopMonitorPolling];
	[self stopClockTimer];
	[self stopSnoozeTimer];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

- (void)appWillResignActive:(NSNotification *)note
{
	(void)note;
	if (_viewOnScreen) {
		[UIApplication sharedApplication].idleTimerDisabled = NO;
	}
}

- (void)appDidEnterBackground:(NSNotification *)note
{
	(void)note;
	if (_viewOnScreen) {
		[UIApplication sharedApplication].idleTimerDisabled = NO;
	}
}

- (void)appDidBecomeActive:(NSNotification *)note
{
	(void)note;
	if (_viewOnScreen) {
		[UIApplication sharedApplication].idleTimerDisabled = YES;
	}
}

- (void)dealloc
{
	if (_viewOnScreen) {
		[UIApplication sharedApplication].idleTimerDisabled = NO;
	}
	_viewOnScreen = NO;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self stopClockTimer];
	[self stopSnoozeTimer];
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
}

// 横屏 480x320。
// iOS 6 起 shouldAutorotateToInterfaceOrientation: 已废弃，
// 正规做法是 supportedInterfaceOrientations（iOS 6+）。
- (NSUInteger)supportedInterfaceOrientations
{
	return (UIInterfaceOrientationMaskLandscapeLeft |
		UIInterfaceOrientationMaskLandscapeRight);
}

- (BOOL)shouldAutorotate
{
	return YES;
}

#pragma mark - 布局（Bug 2 的修复主体）

// 为什么必须有这个方法：
//
// viewDidLoad 里拿到的 self.view.bounds 是**竖屏** 320×480（控制器还没转屏），
// 所有 y 都是按 480 高算的。一旦转成横屏 480×320，靠 autoresizingMask 去「自动
// 调整」只会把子视图压扁——旧代码的 clockLabel 就是这么被压成 0 高度的，
// 于是 88pt 大字上下各被切掉一截，只剩中间一条。
//
// 正确做法：在这个回调里用**真实**的 self.view.bounds（横屏 480×320）重排一次，
// 并且时钟高度显式取 max(120, ceilf(font.lineHeight) + 16)。
- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat h = bounds.size.height;

	// 极端情况：bounds 还没拿到真实尺寸时不要乱排，等下一次回调。
	if (w <= 0 || h <= 0)
		return;

	// ---------- 顶部一行：日期天气 / 闹钟 / 退出 ----------
	const CGFloat topY = 12.0;
	const CGFloat topH = 20.0;
	const CGFloat exitW = 46.0;
	const CGFloat exitH = 32.0;

	CGFloat exitX = w - 16.0 - exitW;
	_exitButton.frame = CGRectMake(exitX, topY - 4.0, exitW, exitH);

	// 闹钟文字右对齐，右边界对齐到退出键左边 8pt。
	// 放宽至 116pt 以容纳「今天 / 明天 / 周X HH:mm」上下文，避免半夜看不清是否今晚响。
	CGFloat alarmRight = exitX - 8.0;
	CGFloat alarmW = 116.0;
	_alarmLabel.frame = CGRectMake(alarmRight - alarmW, topY, alarmW, topH);

	// 日期天气：从左边 20pt 一直排到闹钟左边 8pt。
	CGFloat weatherW = (alarmRight - alarmW - 8.0) - 20.0;
	if (weatherW > kDateWeatherWidth)
		weatherW = kDateWeatherWidth;
	if (weatherW < 220.0)
		weatherW = 220.0;
	_dateWeatherLabel.frame = CGRectMake(20.0, topY, weatherW, topH);

	// ---------- 正中大时钟 ----------
	// 高度硬约束：>= max(120, ceil(lineHeight) + 16)。
	// 88pt Courier-Bold 的 lineHeight 约 103，所以实际会取 120。
	CGFloat lineHeight = _clockLabel.font.lineHeight;
	CGFloat clockH = ceilf(lineHeight) + 16.0;
	if (clockH < kClockMinHeight)
		clockH = kClockMinHeight;

	// 垂直居中：屏幕正中，上下留白完全对称。
	CGFloat clockY = (h - clockH) / 2.0;
	_clockLabel.frame = CGRectMake(0, clockY, w, clockH);

	// 秒数：贴在时钟下沿 2pt 处，不侵占时钟高度。
	_secondsLabel.frame = CGRectMake(0, CGRectGetMaxY(_clockLabel.frame) + 2.0, w, 16.0);

	// 底部手势提示
	_gestureHintLabel.frame = CGRectMake(20.0, h - 30.0, w - 40.0, 18.0);

	// ---------- 亮度 HUD ----------
	_brightnessHUD.frame = CGRectMake(w / 2.0 - 60.0, h / 2.0 - 40.0, 120.0, 80.0);
}

#pragma mark - 时钟

- (void)startClockTimer
{
	[self stopClockTimer];
	_clockTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 target:self
		selector:@selector(clockTick:) userInfo:nil repeats:YES];
}

- (void)stopClockTimer
{
	if (_clockTimer != nil) {
		[_clockTimer invalidate];
		_clockTimer = nil;
	}
}

- (void)stopSnoozeTimer
{
	if (_snoozeTimer != nil) {
		[_snoozeTimer invalidate];
		_snoozeTimer = nil;
	}
}

- (void)clockTick:(NSTimer *)timer
{
	[self refreshClock];

	NSDateComponents *c = [[NSCalendar currentCalendar] components:NSSecondCalendarUnit
		fromDate:[NSDate date]];
	if (c.second == 0)
		[self refreshInfo];
}

- (void)refreshClock
{
	NSDate *now = [NSDate date];

	NSDateFormatter *tf = [[NSDateFormatter alloc] init];
	[tf setDateFormat:@"HH:mm"];
	_clockLabel.text = [tf stringFromDate:now];

	NSDateFormatter *sf = [[NSDateFormatter alloc] init];
	[sf setDateFormat:@"ss"];
	_secondsLabel.text = [NSString stringWithFormat:@"%@ 秒",
		[sf stringFromDate:now]];
}

- (void)toggleAmber:(UITapGestureRecognizer *)g
{
	_amberMode = !_amberMode;
	_clockLabel.textColor = _amberMode ? MHColorOrange : [UIColor whiteColor];
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)g
	shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other
{
	return YES;
}

#pragma mark - 信息

- (void)refreshInfo
{
	NSDate *now = [NSDate date];

	MHBriefing *b = [MHDataStore shared].briefing;

	// 紧凑格式：12月10日 周四 · 阴 16.2° (15~23°)
	// 旧格式用 "M月d日 EEEE"（"星期四"）+ "  " 分隔 + 完整的 "16.2°C" 与 "15~23°C"，
	// 14pt 下实测约 330pt，300pt 的 label 装不下，右边温度就被切了。
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"M月d日 EEE"];      // EEE = 周四（EEE 在 zh_CN 下就是"周四"）
	[df setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"]];

	NSMutableString *line = [NSMutableString stringWithString:[df stringFromDate:now]];

	if (b != nil && [b.date length] > 0) {
		NSString *text = [b.weatherText length] > 0 ? b.weatherText : @"";
		// 温度保留一位小数，单位只写 "°"（省 1 个字符，视觉上也不啰嗦）。
		[line appendFormat:@" · %@ %.1f°", text, b.temperatureC];
		if (b.temperatureMaxC != 0 || b.temperatureMinC != 0) {
			[line appendFormat:@" (%.0f~%.0f°)",
				b.temperatureMinC, b.temperatureMaxC];
		}
	}
	_dateWeatherLabel.text = line;

	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	if (!a.enabled) {
		_alarmLabel.text = @"闹钟未开启";
	} else {
		NSDate *next = [a nextFireDateFrom:now];
		if (next == nil) {
			_alarmLabel.text = @"闹钟无匹配日";
		} else {
			NSCalendar *cal = [NSCalendar currentCalendar];
			NSDateComponents *nowDay = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit)
				fromDate:now];
			NSDateComponents *nextDay = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit)
				fromDate:next];
			NSDate *d0 = [cal dateFromComponents:nowDay];
			NSDate *d1 = [cal dateFromComponents:nextDay];
			NSInteger dayDiff = [[cal components:NSDayCalendarUnit fromDate:d0 toDate:d1 options:0] day];

			NSDateFormatter *af = [[NSDateFormatter alloc] init];
			[af setDateFormat:@"HH:mm"];
			NSString *hm = [af stringFromDate:next];

			NSString *prefix = nil;
			if (dayDiff == 0) {
				prefix = @"今天";
			} else if (dayDiff == 1) {
				prefix = @"明天";
			} else {
				NSDateFormatter *wf = [[NSDateFormatter alloc] init];
				[wf setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"]];
				[wf setDateFormat:@"EEE"];
				prefix = [wf stringFromDate:next];
			}
			_alarmLabel.text = [NSString stringWithFormat:@"%@ %@", prefix, hm];
		}
	}

	// 纯净床头模式：不再刷新服务器状态条。
}

#pragma mark - 通知

- (void)briefingDidUpdate:(NSNotification *)note
{
	[self refreshInfo];
}

- (void)playerStateChanged:(NSNotification *)note
{
	if ([MHAudioPlayer shared].state == MHAudioPlayerStateIdle && _alarmActive) {
		_alarmActive = NO;
		[self hideAlarmOverlay];
	}
}

#pragma mark - 亮度手势（连续拖拽）

- (void)fadeGestureHint
{
	[UIView animateWithDuration:0.6 animations:^{
		_gestureHintLabel.alpha = 0.0;
	}];
}

- (void)handleBrightnessPan:(UIPanGestureRecognizer *)pan
{
	if (pan.state == UIGestureRecognizerStateBegan) {
		_panStartBrightness = [[UIScreen mainScreen] brightness];
		[NSObject cancelPreviousPerformRequestsWithTarget:self
			selector:@selector(fadeBrightnessHUD) object:nil];
		[self showBrightnessHUDImmediate];
	} else if (pan.state == UIGestureRecognizerStateChanged) {
		CGPoint trans = [pan translationInView:self.view];
		CGFloat delta = -trans.y / 220.0;
		CGFloat target = MIN(1.0, MAX(0.02, _panStartBrightness + delta));
		[[UIScreen mainScreen] setBrightness:target];
		[self showBrightnessHUDImmediate];
	} else if (pan.state == UIGestureRecognizerStateEnded ||
		pan.state == UIGestureRecognizerStateCancelled ||
		pan.state == UIGestureRecognizerStateFailed) {
		[NSObject cancelPreviousPerformRequestsWithTarget:self
			selector:@selector(fadeBrightnessHUD) object:nil];
		[self performSelector:@selector(fadeBrightnessHUD) withObject:nil afterDelay:0.9];
	}
}

- (void)showBrightnessHUDImmediate
{
	CGFloat b = [[UIScreen mainScreen] brightness];
	_brightnessHUD.text = [NSString stringWithFormat:@"%.0f%%", b * 100];
	_brightnessHUD.alpha = 1.0;
}

- (void)fadeBrightnessHUD
{
	[UIView animateWithDuration:0.35 animations:^{
		_brightnessHUD.alpha = 0;
	}];
}

#pragma mark - 闹钟

- (void)alarmDidFire:(NSNotification *)note
{
	MHLog(@"床头模式收到闹钟触发");
	_alarmActive = YES;
	[self playAlarmAudio];
	[self showAlarmOverlay];
}

- (void)playAlarmAudio
{
	// v1.1 修复：闹钟在前台/床头模式触发时，也必须按「闹钟播报清单」顺序连播
	// 全部已启用源（早报 + 订阅源），不能只播早报单文件。
	// 走 MHAudioPlayer 的队列播放器：首轨缺失时它会通过 trackPreparer 现场下载，
	// 后续轨依次接播 —— 与后台 mh_alarmd 的行为保持一致。
	MHAudioPlayer *player = [MHAudioPlayer shared];
	BOOL fade = [MHConfig shared].alarmConfig.fadeIn;

	NSArray *queue = [[MHDataStore shared] buildAudioQueueAlarm:YES];
	if ([queue count] == 0) {
		// 极端兜底：清单为空时退回早报单文件
		MHBriefing *b = [MHDataStore shared].briefing;
		if (b != nil && [b.date length] > 0 &&
			[[MHAudioCache shared] isCachedForDate:b.date]) {
			NSString *path = [[MHAudioCache shared] pathForDate:b.date];
			if ([player loadFileAtPath:path title:b.date error:NULL]) {
				[player play];
				if (fade) [player startFadeInFrom:0.05 duration:20.0];
			}
		}
		return;
	}

	[player playQueue:queue startIndex:0 fadeIn:fade];
}

- (void)showAlarmOverlay
{
	if (_alarmOverlay != nil)
		return;

	CGRect bounds = self.view.bounds;
	_alarmOverlay = [[UIView alloc] initWithFrame:bounds];
	_alarmOverlay.backgroundColor = [UIColor colorWithWhite:0 alpha:0.90];
	_alarmOverlay.opaque = NO;
	_alarmOverlay.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_alarmOverlay];

	UILabel *title = [[UILabel alloc] initWithFrame:
		CGRectMake(0, bounds.size.height * 0.16, bounds.size.width, 34)];
	title.font = MHFontBold(22.0);
	title.textAlignment = NSTextAlignmentCenter;
	title.textColor = [UIColor whiteColor];
	title.backgroundColor = [UIColor clearColor];
	title.opaque = NO;
	title.text = @"早上好，今天的早报来了";
	[_alarmOverlay addSubview:title];

	// 3 颗大号触控按钮
	CGFloat margin = 24, gap = 12;
	CGFloat bw = (bounds.size.width - margin * 2 - gap * 2) / 3.0;
	CGFloat bh = 68;
	CGFloat by = bounds.size.height * 0.52;

	NSArray *titles = @[@"停止", @"稍后 5 分钟", @"看文字版"];
	NSArray *fills = @[MHColorGreen, MHColorOrange, MHColorBlue];
	SEL actions[3] = {@selector(alarmStop:), @selector(alarmSnooze:), @selector(alarmShowText:)};

	for (NSInteger i = 0; i < 3; i++) {
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(margin + i * (bw + gap), by, bw, bh);
		[b setTitle:titles[i] forState:UIControlStateNormal];
		[b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
		b.titleLabel.font = MHFontBold(15.0);
		b.titleLabel.numberOfLines = 2;
		b.titleLabel.textAlignment = NSTextAlignmentCenter;
		[b setBackgroundImage:[MHStyle cardImageWithSize:CGSizeMake(bw, bh) radius:12
			topColor:fills[i] bottomColor:fills[i] border:nil borderWidth:0]
			forState:UIControlStateNormal];
		[b addTarget:self action:actions[i] forControlEvents:UIControlEventTouchUpInside];
		[_alarmOverlay addSubview:b];
	}
}

- (void)hideAlarmOverlay
{
	if (_alarmOverlay != nil) {
		[_alarmOverlay removeFromSuperview];
		_alarmOverlay = nil;
	}
}

- (void)alarmStop:(id)sender
{
	[self stopSnoozeTimer];
	MHAudioPlayer *player = [MHAudioPlayer shared];
	[player stopFadeIn];
	[player stop];
	_alarmActive = NO;
	[self hideAlarmOverlay];
	MHLog(@"床头闹钟：停止");
}

- (void)alarmSnooze:(id)sender
{
	[self stopSnoozeTimer];
	MHAudioPlayer *player = [MHAudioPlayer shared];
	[player stopFadeIn];
	[player stop];
	_alarmActive = NO;
	[self hideAlarmOverlay];

	_snoozeTimer = [NSTimer scheduledTimerWithTimeInterval:300.0 target:self
		selector:@selector(snoozeFired:) userInfo:nil repeats:NO];
	MHLog(@"床头闹钟：稍后 5 分钟");
}

- (void)snoozeFired:(NSTimer *)timer
{
	_snoozeTimer = nil;
	if (![self isViewLoaded] || self.view.window == nil)
		return;
	_alarmActive = YES;
	[self playAlarmAudio];
	[self showAlarmOverlay];
}

- (void)alarmShowText:(id)sender
{
	[self stopSnoozeTimer];
	MHAudioPlayer *player = [MHAudioPlayer shared];
	[player stopFadeIn];
	[player pause];
	_alarmActive = NO;
	[self hideAlarmOverlay];

	[self dismissViewControllerAnimated:YES completion:^{
		[[NSNotificationCenter defaultCenter] postNotificationName:@"MHShowBriefingTab"
			object:nil];
	}];
}

#pragma mark - 退出

- (void)exitBedside:(id)sender
{
	[self dismissViewControllerAnimated:YES completion:nil];
}

@end
