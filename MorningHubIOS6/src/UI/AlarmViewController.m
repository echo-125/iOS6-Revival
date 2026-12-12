#import "AlarmViewController.h"

#import "AlarmScheduler.h"
#import "BedsideViewController.h"
#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHFeedCache.h"
#import "MHPlaylistStore.h"
#import "MHQueueEditorViewController.h"
#import "MHAudioPlayer.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "SettingsViewController.h"

NSString *const MHAlarmConfigDidChangeNotification = @"MHAlarmConfigDidChange";

static const CGFloat kCardX = 12.0;

#pragma mark - 圆角卡片容器（自带烘焙底图）

@interface MHCardView : UIView
@property (nonatomic, strong) UIImageView *bgView;
@property (nonatomic, strong) UIView *divider;
@end

@implementation MHCardView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorCardDark;

		_bgView = [[UIImageView alloc] initWithFrame:self.bounds];
		_bgView.opaque = YES;
		_bgView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		[self addSubview:_bgView];
	}
	return self;
}

- (void)layoutSubviews
{
	[super layoutSubviews];
	// 只在尺寸变化时重烘焙一次，滚动/旋转各一次，不在每帧做。
	if (CGSizeEqualToSize(_bgView.image.size, self.bounds.size))
		return;
	_bgView.image = [MHStyle cardImageWithSize:self.bounds.size radius:10
		topColor:MHColorCardDark bottomColor:MHColorCardDark
		border:MHColorBorderDark borderWidth:1];
}

@end

#pragma mark - 星期按钮

@interface MHWeekdayChip : UIButton
@property (nonatomic, assign) NSInteger weekdayIndex;
@end

@implementation MHWeekdayChip
@end

#pragma mark - 选时弹层

@interface MHTimePickerSheet : UIView
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UIButton *cancelButton;
@property (nonatomic, strong) UIButton *doneButton;
- (void)showInView:(UIView *)host initialDate:(NSDate *)date;
- (void)hide;
@end

@implementation MHTimePickerSheet

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
		self.opaque = NO;

		CGFloat h = 260.0;
		_panel = [[UIView alloc] initWithFrame:
			CGRectMake(0, frame.size.height, frame.size.width, h)];
		_panel.backgroundColor = MHColorCardDark;
		_panel.opaque = YES;
		_panel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin |
			UIViewAutoresizingFlexibleWidth;
		[self addSubview:_panel];

		UIImageView *bg = [[UIImageView alloc] initWithFrame:_panel.bounds];
		bg.image = [MHStyle cardImageWithSize:CGSizeMake(frame.size.width, h) radius:0
			topColor:MHColorCardDark bottomColor:MHColorHeroBottom
			border:nil borderWidth:0];
		bg.opaque = YES;
		bg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		[_panel insertSubview:bg atIndex:0];

		// 顶部工具栏：取消 / 标题 / 确定
		_cancelButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_cancelButton.frame = CGRectMake(8, 6, 60, 34);
		[_cancelButton setTitle:@"取消" forState:UIControlStateNormal];
		[_cancelButton setTitleColor:MHColorTextSecondaryDark forState:UIControlStateNormal];
		_cancelButton.titleLabel.font = MHFontRegular(14.0);
		[_panel addSubview:_cancelButton];

		UILabel *title = [[UILabel alloc] initWithFrame:
			CGRectMake(72, 6, frame.size.width - 144, 34)];
		title.text = @"设定闹钟时间";
		title.textAlignment = NSTextAlignmentCenter;
		title.font = MHFontBold(15.0);
		title.textColor = MHColorTextPrimaryDark;
		title.backgroundColor = MHColorCardDark;
		title.opaque = YES;
		title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_panel addSubview:title];

		_doneButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_doneButton.frame = CGRectMake(frame.size.width - 68, 6, 60, 34);
		[_doneButton setTitle:@"确定" forState:UIControlStateNormal];
		[_doneButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_doneButton.titleLabel.font = MHFontBold(14.0);
		_doneButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[_panel addSubview:_doneButton];

		UIView *rule = [[UIView alloc] initWithFrame:
			CGRectMake(0, 44, frame.size.width, 1)];
		rule.backgroundColor = MHColorBorderDark;
		rule.opaque = YES;
		rule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_panel addSubview:rule];

		// 原生 216pt UIDatePicker
		_picker = [[UIDatePicker alloc] initWithFrame:
			CGRectMake(0, 44, frame.size.width, 216)];
		_picker.datePickerMode = UIDatePickerModeTime;
		_picker.minuteInterval = 5;
		_picker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_panel addSubview:_picker];
	}
	return self;
}

- (void)showInView:(UIView *)host initialDate:(NSDate *)date
{
	CGRect bounds = host.bounds;
	self.frame = bounds;
	[host addSubview:self];

	if (date != nil)
		[_picker setDate:date animated:NO];

	_panel.frame = CGRectMake(0, bounds.size.height, bounds.size.width, 260);
	[UIView animateWithDuration:0.25 animations:^{
		_panel.frame = CGRectMake(0, bounds.size.height - 260, bounds.size.width, 260);
	}];
}

- (void)hide
{
	[UIView animateWithDuration:0.22 animations:^{
		_panel.frame = CGRectMake(0, self.bounds.size.height, self.bounds.size.width, 260);
	} completion:^(BOOL finished) {
		[self removeFromSuperview];
	}];
}

// 点遮罩空白处关闭
- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	UITouch *touch = [touches anyObject];
	CGPoint p = [touch locationInView:self];
	if (p.y < CGRectGetMinY(_panel.frame))
		[self hide];
}

@end

#pragma mark - 主控制器

@interface AlarmViewController () <UIActionSheetDelegate>

@property (nonatomic, strong) MHCardView *heroCard;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, strong) UIButton *timeTapButton;

@property (nonatomic, strong) MHCardView *repeatCard;
@property (nonatomic, strong) UIButton *presetButton;
@property (nonatomic, strong) NSMutableArray *weekdayChips;
@property (nonatomic, strong) UISwitch *fadeSwitch;

@property (nonatomic, strong) MHCardView *audioCard;
@property (nonatomic, strong) UIView *statusDot;
@property (nonatomic, strong) UILabel *audioStatusLabel;
@property (nonatomic, strong) UIButton *audioActionButton;
// 「闹钟播报清单」双行卡
@property (nonatomic, strong) UILabel *audioSummaryLabel;
@property (nonatomic, strong) UILabel *audioReadyLabel;
@property (nonatomic, strong) UIButton *queueTapButton;

@property (nonatomic, strong) UIButton *bedsideButton;
@property (nonatomic, strong) MHTimePickerSheet *pickerSheet;

@end

@implementation AlarmViewController

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"闹钟";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	UIBarButtonItem *gear = [[UIBarButtonItem alloc] initWithTitle:@"设置"
		style:UIBarButtonItemStyleBordered target:self action:@selector(showSettings:)];
	self.navigationItem.rightBarButtonItem = gear;

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat cardW = w - kCardX * 2;

	// 可视区 367pt（480 - 44 导航 - 49 TabBar - 20 状态栏 ≈ 367）
	// 布局：hero y=10 h=104 / repeat y=124 h=116 / audio y=250 h=46 / button y=306 h=46
	[self buildHeroCard:CGRectMake(kCardX, 10, cardW, 104)];
	[self buildRepeatCard:CGRectMake(kCardX, 124, cardW, 116)];
	[self buildAudioCard:CGRectMake(kCardX, 250, cardW, 56)];
	[self buildBedsideButton:CGRectMake(kCardX, 314, cardW, 46)];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(configDidChange:)
		name:MHAlarmConfigDidChangeNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(briefingDidUpdate:)
		name:MHBriefingDidUpdateNotification object:nil];

	[self loadFromConfig];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self loadFromConfig];
	[self refreshAudioStatus];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - 卡片构建

- (void)buildHeroCard:(CGRect)frame
{
	_heroCard = [[MHCardView alloc] initWithFrame:frame];
	_heroCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_heroCard];

	CGFloat w = frame.size.width;

	// 左：50pt 粗体数字
	_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 18, 170, 56)];
	_timeLabel.font = MHFontMonoBold(50.0);
	_timeLabel.textColor = MHColorTextPrimaryDark;
	_timeLabel.backgroundColor = MHColorCardDark;
	_timeLabel.opaque = YES;
	_timeLabel.text = @"07:30";
	[_heroCard addSubview:_timeLabel];

	// 副标在 UISwitch 下方，宽度给满 cardW - 28，避免「点击调时间」被省略号截断。
	_subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 76, w - 28, 16)];
	_subtitleLabel.font = MHFontRegular(12.0);
	_subtitleLabel.textColor = MHColorTextSecondaryDark;
	_subtitleLabel.backgroundColor = MHColorCardDark;
	_subtitleLabel.opaque = YES;
	_subtitleLabel.text = @"明天 07:30 响铃 · 点击调时间";
	[_heroCard addSubview:_subtitleLabel];

	// 右：原生 UISwitch —— 必须先 sizeToFit 取 iOS 6 实际宽度（79pt）
	_enableSwitch = [[UISwitch alloc] init];
	[_enableSwitch sizeToFit];
	CGFloat swW = _enableSwitch.bounds.size.width;
	CGFloat swH = _enableSwitch.bounds.size.height;
	// 按 cardW - 14 - swW 定位，保证右侧留 14pt，绝不截断
	_enableSwitch.frame = CGRectMake(w - 14 - swW, (104 - swH) / 2.0, swW, swH);
	_enableSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_enableSwitch addTarget:self action:@selector(toggleEnabled:)
		forControlEvents:UIControlEventValueChanged];
	[_heroCard addSubview:_enableSwitch];

	// 点时间区域弹选时层（覆盖左侧时间+副标，避开右侧开关）
	// 注意层级：背景图属于 MHCardView，label 与按钮都是它的兄弟子视图，
	// 所以这里只在本卡片内部调整顺序即可，不要跨视图操作 bgView。
	_timeTapButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_timeTapButton.frame = CGRectMake(0, 0, w - 14 - swW - 8, 104);
	_timeTapButton.backgroundColor = [UIColor clearColor];
	[_timeTapButton addTarget:self action:@selector(showTimePicker:)
		forControlEvents:UIControlEventTouchUpInside];
	[_heroCard addSubview:_timeTapButton];
	// 透明按钮必须沉到最底，否则会吃掉 timeLabel 的显示与后续命中
	[_heroCard sendSubviewToBack:_timeTapButton];
}

- (void)buildRepeatCard:(CGRect)frame
{
	_repeatCard = [[MHCardView alloc] initWithFrame:frame];
	_repeatCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_repeatCard];

	CGFloat w = frame.size.width;

	UILabel *repeatTitle = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, 60, 18)];
	repeatTitle.text = @"重复";
	repeatTitle.font = MHFontBold(13.5);
	repeatTitle.textColor = MHColorTextPrimaryDark;
	repeatTitle.backgroundColor = MHColorCardDark;
	repeatTitle.opaque = YES;
	[_repeatCard addSubview:repeatTitle];

	// 右：快捷切换胶囊
	CGFloat pillW = 96, pillH = 24;
	_presetButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_presetButton.frame = CGRectMake(w - 14 - pillW, 7, pillW, pillH);
	[_presetButton setTitle:@"工作日" forState:UIControlStateNormal];
	[_presetButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
	_presetButton.titleLabel.font = MHFontBold(11.5);
	[_presetButton setBackgroundImage:[MHStyle roundedImageWithSize:CGSizeMake(pillW, pillH)
		radius:pillH / 2.0 fill:MHColorHex(0x1E2A3A)
		border:MHColorHex(0x2F4257) borderWidth:1] forState:UIControlStateNormal];
	_presetButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_presetButton addTarget:self action:@selector(showPresetMenu:)
		forControlEvents:UIControlEventTouchUpInside];
	[_repeatCard addSubview:_presetButton];

	// 7 颗等距圆角按钮
	_weekdayChips = [NSMutableArray array];
	NSArray *names = @[@"日", @"一", @"二", @"三", @"四", @"五", @"六"];
	CGFloat chipH = 30;
	CGFloat chipY = 38;
	CGFloat sideMargin = 14;
	CGFloat gap = 6;
	CGFloat chipW = (w - sideMargin * 2 - gap * 6) / 7.0;

	for (NSInteger i = 0; i < 7; i++) {
		MHWeekdayChip *chip = [MHWeekdayChip buttonWithType:UIButtonTypeCustom];
		chip.weekdayIndex = i;
		chip.frame = CGRectMake(sideMargin + i * (chipW + gap), chipY, chipW, chipH);
		[chip setTitle:names[i] forState:UIControlStateNormal];
		chip.titleLabel.font = MHFontBold(12.5);
		[chip addTarget:self action:@selector(weekdayTapped:)
			forControlEvents:UIControlEventTouchUpInside];
		[_repeatCard addSubview:chip];
		[_weekdayChips addObject:chip];
	}

	// 中间 1px 分割线
	UIView *divider = [[UIView alloc] initWithFrame:CGRectMake(14, 76, w - 28, 1)];
	divider.backgroundColor = MHColorBorderDark;
	divider.opaque = YES;
	divider.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_repeatCard addSubview:divider];

	// 下半：渐强音量
	UILabel *fadeTitle = [[UILabel alloc] initWithFrame:CGRectMake(14, 87, 180, 18)];
	fadeTitle.text = @"渐强音量（20 秒）";
	fadeTitle.font = MHFontRegular(13.0);
	fadeTitle.textColor = MHColorTextTertiaryDark;
	fadeTitle.backgroundColor = MHColorCardDark;
	fadeTitle.opaque = YES;
	[_repeatCard addSubview:fadeTitle];

	_fadeSwitch = [[UISwitch alloc] init];
	[_fadeSwitch sizeToFit];
	CGFloat fsW = _fadeSwitch.bounds.size.width;
	CGFloat fsH = _fadeSwitch.bounds.size.height;
	_fadeSwitch.frame = CGRectMake(w - 14 - fsW, 82, fsW, fsH);
	_fadeSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_fadeSwitch addTarget:self action:@selector(toggleFade:)
		forControlEvents:UIControlEventValueChanged];
	[_repeatCard addSubview:_fadeSwitch];
}

- (void)buildAudioCard:(CGRect)frame
{
	_audioCard = [[MHCardView alloc] initWithFrame:frame];
	_audioCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:_audioCard];

	CGFloat w = frame.size.width;

	// 顶行：已选摘要（点击进入队列编辑页）
	_audioSummaryLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 9, w - 60, 20)];
	_audioSummaryLabel.font = MHFontBold(13.5);
	_audioSummaryLabel.textColor = MHColorTextPrimaryDark;
	_audioSummaryLabel.backgroundColor = MHColorCardDark;
	_audioSummaryLabel.opaque = YES;
	_audioSummaryLabel.text = @"闹钟播报清单";
	[_audioCard addSubview:_audioSummaryLabel];

	UILabel *arrow = [[UILabel alloc] initWithFrame:CGRectMake(w - 40, 9, 28, 20)];
	arrow.text = @"›";
	arrow.font = MHFontBold(18.0);
	arrow.textColor = MHColorTextMuted;
	arrow.textAlignment = NSTextAlignmentRight;
	arrow.backgroundColor = MHColorCardDark;
	arrow.opaque = YES;
	arrow.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_audioCard addSubview:arrow];

	// 底行：整体离线就绪度 + 一键预缓存
	_statusDot = [[UIView alloc] initWithFrame:CGRectMake(14, 40, 8, 8)];
	_statusDot.backgroundColor = MHColorOrange;
	_statusDot.opaque = YES;
	[_audioCard addSubview:_statusDot];

	_audioReadyLabel = [[UILabel alloc] initWithFrame:CGRectMake(28, 32, w - 28 - 78, 18)];
	_audioReadyLabel.font = MHFontRegular(12.0);
	_audioReadyLabel.textColor = MHColorTextSecondaryDark;
	_audioReadyLabel.backgroundColor = MHColorCardDark;
	_audioReadyLabel.opaque = YES;
	_audioReadyLabel.text = @"检查中…";
	[_audioCard addSubview:_audioReadyLabel];

	// 复用旧的按钮引用名，作为「预缓存」按钮
	_audioActionButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_audioActionButton.frame = CGRectMake(w - 14 - 66, 30, 66, 22);
	[_audioActionButton setTitle:@"预缓存" forState:UIControlStateNormal];
	[_audioActionButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
	_audioActionButton.titleLabel.font = MHFontBold(11.0);
	[_audioActionButton setBackgroundImage:[MHStyle roundedImageWithSize:_audioActionButton.bounds.size
		radius:11 fill:MHColorHex(0x1E2A3A) border:MHColorHex(0x2F4257) borderWidth:1]
		forState:UIControlStateNormal];
	_audioActionButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
	[_audioActionButton addTarget:self action:@selector(audioActionTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[_audioCard addSubview:_audioActionButton];

	// 整卡上半区点击 → 队列编辑页
	_queueTapButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_queueTapButton.frame = CGRectMake(0, 0, w, 30);
	_queueTapButton.backgroundColor = [UIColor clearColor];
	[_queueTapButton addTarget:self action:@selector(openQueueEditor:)
		forControlEvents:UIControlEventTouchUpInside];
	[_audioCard addSubview:_queueTapButton];
}

- (void)openQueueEditor:(id)sender
{
	MHQueueEditorViewController *vc = [[MHQueueEditorViewController alloc] initWithAlarmMode:YES];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)buildBedsideButton:(CGRect)frame
{
	_bedsideButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_bedsideButton.frame = frame;
	[_bedsideButton setTitle:@"进入床头桌面模式" forState:UIControlStateNormal];
	[_bedsideButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	_bedsideButton.titleLabel.font = MHFontBold(15.5);
	[_bedsideButton setBackgroundImage:[MHStyle cardImageWithSize:frame.size radius:10
		topColor:MHColorBlue bottomColor:MHColorBlueDark border:nil borderWidth:0]
		forState:UIControlStateNormal];
	_bedsideButton.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_bedsideButton addTarget:self action:@selector(enterBedside:)
		forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_bedsideButton];
}

#pragma mark - 配置

- (void)loadFromConfig
{
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;

	[_enableSwitch setOn:a.enabled animated:NO];
	[_fadeSwitch setOn:a.fadeIn animated:NO];

	_timeLabel.text = [NSString stringWithFormat:@"%02ld:%02ld", (long)a.hour, (long)a.minute];

	NSDate *next = a.enabled ? [a nextFireDateFrom:[NSDate date]] : nil;
	if (!a.enabled) {
		_subtitleLabel.text = @"闹钟未开启 · 点击调时间";
	} else if (next != nil) {
		NSDateFormatter *df = [[NSDateFormatter alloc] init];
		[df setDateFormat:@"M月d日 HH:mm"];
		[df setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"zh_CN"]];
		_subtitleLabel.text = [NSString stringWithFormat:@"%@ 响铃 · 点击调时间",
			[df stringFromDate:next]];
	} else {
		_subtitleLabel.text = @"没有匹配的重复日";
	}

	for (MHWeekdayChip *chip in _weekdayChips) {
		BOOL on = [a.weekdays containsObject:@(chip.weekdayIndex)];
		[self styleChip:chip selected:on];
	}

	[self updatePresetTitle];
	[self refreshAudioStatus];
}

- (void)styleChip:(MHWeekdayChip *)chip selected:(BOOL)selected
{
	UIColor *fill = selected ? MHColorBlue : MHColorHex(0x262E3D);
	UIColor *text = selected ? [UIColor whiteColor] : MHColorHex(0x8A94A6);

	[chip setTitleColor:text forState:UIControlStateNormal];
	[chip setBackgroundImage:[MHStyle roundedImageWithSize:chip.bounds.size radius:7
		fill:fill border:(selected ? nil : MHColorHex(0x323C4D)) borderWidth:(selected ? 0 : 1)]
		forState:UIControlStateNormal];
}

- (void)updatePresetTitle
{
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	NSArray *weekdays = a.weekdays;
	NSString *text = @"自定义";
	if ([weekdays isEqualToArray:@[@1, @2, @3, @4, @5]])
		text = @"工作日";
	else if ([weekdays count] == 7)
		text = @"每天";
	else if ([weekdays isEqualToArray:@[@0, @6]])
		text = @"周末";
	else if ([weekdays count] == 1)
		text = @"单次";
	[_presetButton setTitle:text forState:UIControlStateNormal];
}

- (void)saveAndNotify
{
	[[MHConfig shared] save];
	[[AlarmScheduler shared] scheduleNotificationsForConfig:[MHConfig shared].alarmConfig];
	[self loadFromConfig];
	[[NSNotificationCenter defaultCenter] postNotificationName:MHAlarmConfigDidChangeNotification
		object:nil];
}

#pragma mark - 动作

- (void)toggleEnabled:(id)sender
{
	[MHConfig shared].alarmConfig.enabled = _enableSwitch.on;
	[self saveAndNotify];

	if (_enableSwitch.on && ![self todayAudioCached])
		[self promptPrefetch];
}

- (void)toggleFade:(id)sender
{
	[MHConfig shared].alarmConfig.fadeIn = _fadeSwitch.on;
	[self saveAndNotify];
}

- (void)weekdayTapped:(id)sender
{
	MHWeekdayChip *chip = (MHWeekdayChip *)sender;
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;

	NSMutableArray *weekdays = [a.weekdays mutableCopy] ?: [NSMutableArray array];
	NSNumber *key = @(chip.weekdayIndex);
	if ([weekdays containsObject:key])
		[weekdays removeObject:key];
	else
		[weekdays addObject:key];

	a.weekdays = weekdays;
	[self saveAndNotify];
}

- (void)showPresetMenu:(id)sender
{
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:@"重复方式"
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:@"工作日（一~五）", @"每天", @"周末", @"单次（今天）", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex
{
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	NSDateComponents *c = [[NSCalendar currentCalendar] components:NSWeekdayCalendarUnit
		fromDate:[NSDate date]];
	NSInteger todayIndex = c.weekday - 1;

	if (buttonIndex == 0)
		a.weekdays = @[@1, @2, @3, @4, @5];
	else if (buttonIndex == 1)
		a.weekdays = @[@0, @1, @2, @3, @4, @5, @6];
	else if (buttonIndex == 2)
		a.weekdays = @[@0, @6];
	else if (buttonIndex == 3)
		a.weekdays = @[@(todayIndex)];
	else
		return;

	[self saveAndNotify];
}

#pragma mark - 选时弹层

- (void)showTimePicker:(id)sender
{
	if (_pickerSheet != nil)
		return;

	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	NSDateComponents *c = [[NSDateComponents alloc] init];
	c.hour = a.hour;
	c.minute = a.minute;
	NSDate *initial = [[[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar]
		dateFromComponents:c];

	_pickerSheet = [[MHTimePickerSheet alloc] initWithFrame:self.view.bounds];
	[_pickerSheet.cancelButton addTarget:self action:@selector(pickerCancel:)
		forControlEvents:UIControlEventTouchUpInside];
	[_pickerSheet.doneButton addTarget:self action:@selector(pickerDone:)
		forControlEvents:UIControlEventTouchUpInside];
	[_pickerSheet showInView:self.view initialDate:initial];
}

- (void)pickerCancel:(id)sender
{
	[_pickerSheet hide];
	_pickerSheet = nil;
}

- (void)pickerDone:(id)sender
{
	UIDatePicker *picker = _pickerSheet.picker;
	NSDateComponents *c = [[NSCalendar currentCalendar]
		components:(NSHourCalendarUnit | NSMinuteCalendarUnit) fromDate:picker.date];

	[MHConfig shared].alarmConfig.hour = c.hour;
	[MHConfig shared].alarmConfig.minute = c.minute;

	[_pickerSheet hide];
	_pickerSheet = nil;
	[self saveAndNotify];
	MHLog(@"闹钟时间已设定: %02ld:%02ld", (long)c.hour, (long)c.minute);
}

#pragma mark - 音频状态

- (BOOL)todayAudioCached
{
	MHBriefing *b = [MHDataStore shared].briefing;
	if ([b.date length] == 0)
		return NO;
	return [[MHAudioCache shared] isCachedForDate:b.date];
}

- (void)refreshAudioStatus
{
	MHDataStore *store = [MHDataStore shared];
	NSArray *items = [[MHPlaylistStore shared] enabledItemsAlarm:YES];
	NSInteger total = (NSInteger)[items count];
	NSInteger ready = 0;
	NSMutableArray *names = [NSMutableArray array];

	for (MHQueueItem *it in items) {
		[names addObject:it.title ?: @""];
		BOOL cached = NO;
		if ([it isBriefing]) {
			MHBriefing *b = store.briefing;
			if (b != nil && [b.date length] > 0)
				cached = [[MHAudioCache shared] isCachedForDate:b.date];
		} else {
			NSString *sid = [it.sourceId hasPrefix:@"feed:"]
				? [it.sourceId substringFromIndex:5] : it.sourceId;
			MHFeedEpisode *ep = [store latestEpisodeForSourceId:sid];
			if (ep != nil)
				cached = [[MHFeedCache shared] isCachedForEpisode:ep.episodeId];
		}
		if (cached)
			ready++;
	}

	NSString *summary;
	if (total == 0) {
		summary = @"未选择播报源 · 点击配置";
	} else {
		summary = [NSString stringWithFormat:@"%ld 项 · %@", (long)total,
			[names componentsJoinedByString:@" → "]];
	}
	if ([summary length] > 26)
		summary = [[summary substringToIndex:26] stringByAppendingString:@"…"];
	_audioSummaryLabel.text = summary;

	BOOL allReady = (total > 0 && ready == total);
	_audioReadyLabel.text = [NSString stringWithFormat:@"%ld/%ld 音频已离线%s",
		(long)ready, (long)total, allReady ? "" : "（点预缓存下载缺口）"];
	_audioReadyLabel.textColor = allReady ? MHColorGreen : MHColorOrange;
	_statusDot.backgroundColor = allReady ? MHColorGreen : MHColorOrange;
	_audioActionButton.hidden = (total == 0 || allReady);
}

- (void)audioActionTapped:(id)sender
{
	// 一键预缓存：把闹钟队列里所有缺失音频逐条下载（复用 trackPreparer 的下载逻辑）。
	NSArray *tracks = [[MHDataStore shared] buildAudioQueueAlarm:YES];
	if ([tracks count] == 0) {
		[self alert:@"暂无音频" message:@"闹钟播报清单为空，请先选择播报源。"];
		return;
	}
	_audioReadyLabel.text = @"正在预缓存…";
	_audioReadyLabel.textColor = MHColorAccent;
	_statusDot.backgroundColor = MHColorAccent;
	_audioActionButton.hidden = YES;

	__block NSInteger remaining = (NSInteger)[tracks count];
	__block NSInteger failed = 0;
	for (MHAudioTrack *t in tracks) {
		if ([t.localPath length] > 0) {
			remaining--;
			if (remaining == 0) [self finishPrefetchFailed:failed];
			continue;
		}
		MHAudioTrackPreparer preparer = [MHAudioPlayer shared].trackPreparer;
		if (preparer == nil) {
			remaining--; failed++;
			if (remaining == 0) [self finishPrefetchFailed:failed];
			continue;
		}
		preparer(t, ^(NSString *path, NSError *error) {
			remaining--;
			if (error != nil || [path length] == 0) failed++;
			if (remaining == 0)
				[self finishPrefetchFailed:failed];
		});
	}
}

- (void)finishPrefetchFailed:(NSInteger)failed
{
	[self refreshAudioStatus];
	if (failed > 0)
		[self alert:@"部分缓存失败" message:@"有音频未能离线，闹钟到点可能降级播放。"];
}

- (void)promptPrefetch
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"提示"
		message:@"今日音频尚未缓存。建议现在离线，闹钟到点可直接本地播报。"
		delegate:self cancelButtonTitle:@"稍后" otherButtonTitles:@"立即缓存", nil];
	[alert show];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (buttonIndex == 1)
		[self audioActionTapped:nil];
}

#pragma mark - 通知

- (void)configDidChange:(NSNotification *)note
{
	dispatch_async(dispatch_get_main_queue(), ^{
		[self refreshAudioStatus];
	});
}

- (void)briefingDidUpdate:(NSNotification *)note
{
	dispatch_async(dispatch_get_main_queue(), ^{
		[self refreshAudioStatus];
	});
}

#pragma mark - 跳转

- (void)enterBedside:(id)sender
{
	BedsideViewController *vc = [[BedsideViewController alloc] init];
	vc.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
	[self presentViewController:vc animated:YES completion:nil];
}

- (void)showSettings:(id)sender
{
	SettingsViewController *vc = [[SettingsViewController alloc] init];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
	nav.navigationBar.barStyle = UIBarStyleBlack;
	[self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 提示

- (void)alert:(NSString *)title message:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title message:message
		delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
	[alert show];
}

@end
