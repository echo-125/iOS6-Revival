#import "LMAlarmSettingsVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMAlarmManager.h"
#import "LMBackButton.h"
#import "LMIconFactory.h"

enum {
	LMTagAlarmEnable = 5601,
	LMTagAlarmStatus = 5602,
	LMTagAlarmDaily = 5603,
	LMTagAlarmOnce = 5604,
	LMTagAlarmHour = 6105,
	LMTagAlarmMinute = 6106,
	LMTagAlarmStepHourUp = 6101,
	LMTagAlarmStepHourDown = 6102,
	LMTagAlarmStepMinuteUp = 6103,
	LMTagAlarmStepMinuteDown = 6104,
};

@interface LMAlarmSettingsVC ()
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIButton *enableSwitch;
@property (nonatomic, strong) UIButton *dailyButton;
@property (nonatomic, strong) UIButton *onceButton;
@property (nonatomic, strong) UILabel *hourLabel;
@property (nonatomic, strong) UILabel *minuteLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) NSArray *quickButtons;
@property (nonatomic, assign) BOOL enabled;
@property (nonatomic, assign) BOOL repeatDaily;
@property (nonatomic, assign) NSInteger hour;
@property (nonatomic, assign) NSInteger minute;
@property (nonatomic, assign) NSInteger repeatTag;
@property (nonatomic, strong) NSTimer *repeatTimer;
@end

@implementation LMAlarmSettingsVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"闹钟设置";
	[LMBackButton installBackOn:self];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	self.scrollView.backgroundColor = LMColorBase();
	self.scrollView.opaque = YES;
	self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	self.scrollView.showsVerticalScrollIndicator = NO;
	self.scrollView.alwaysBounceVertical = NO;
	self.scrollView.contentSize = CGSizeMake(kLMScreenWidth, 390.0);
	self.scrollView.contentInset = UIEdgeInsetsMake(0, 0, 60.0, 0);
	[self.view addSubview:self.scrollView];

	[self buildEnableCard];
	[self buildRepeatRow];
	[self buildClockCard];
	[self buildStatusAndPreview];
	[self loadConfig];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self stopRepeatTimer];
	[self scheduleAlarm];
}

#pragma mark - layout

- (void)buildEnableCard {
	UIImageView *card = [[UIImageView alloc] initWithFrame:CGRectMake(12, 6, 296, 50)];
	card.image = LMImageCard(10.0);
	card.backgroundColor = LMColorBase();
	card.opaque = YES;
	[self.scrollView addSubview:card];

	UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(24, 21, 160, 20)];
	label.backgroundColor = LMColorSurface();
	label.opaque = YES;
	label.text = @"启用闹钟";
	label.textColor = LMColorTextPrimary();
	label.font = LMFontBody();
	[self.scrollView addSubview:label];

	self.enableSwitch = [UIButton buttonWithType:UIButtonTypeCustom];
	self.enableSwitch.frame = CGRectMake(245, 15, 51, 31);
	self.enableSwitch.tag = LMTagAlarmEnable;
	self.enableSwitch.backgroundColor = LMColorSurface();
	self.enableSwitch.opaque = YES;
	[self.enableSwitch addTarget:self action:@selector(toggleEnabled)
		forControlEvents:UIControlEventTouchUpInside];
	[self.scrollView addSubview:self.enableSwitch];
}

- (void)buildRepeatRow {
	self.dailyButton = [self capsuleButtonWithFrame:CGRectMake(12, 62, 146, 28)
		title:@"每日" tag:LMTagAlarmDaily action:@selector(chooseDaily)];
	self.onceButton = [self capsuleButtonWithFrame:CGRectMake(162, 62, 146, 28)
		title:@"仅一次" tag:LMTagAlarmOnce action:@selector(chooseOnce)];
	[self.scrollView addSubview:self.dailyButton];
	[self.scrollView addSubview:self.onceButton];
}

- (void)buildClockCard {
	UIImageView *card = [[UIImageView alloc] initWithFrame:CGRectMake(12, 96, 296, 168)];
	card.image = LMImageCard(10.0);
	card.backgroundColor = LMColorBase();
	card.opaque = YES;
	[self.scrollView addSubview:card];

	self.hourLabel = [[UILabel alloc] initWithFrame:CGRectMake(56, 136, 84, 50)];
	self.hourLabel.tag = LMTagAlarmHour;
	self.hourLabel.backgroundColor = LMColorSurface();
	self.hourLabel.opaque = YES;
	self.hourLabel.font = [UIFont fontWithName:@"Menlo-Regular" size:42.0];
	self.hourLabel.textColor = LMColorTextPrimary();
	self.hourLabel.textAlignment = NSTextAlignmentCenter;
	[self.scrollView addSubview:self.hourLabel];

	UILabel *colon = [[UILabel alloc] initWithFrame:CGRectMake(140, 136, 40, 50)];
	colon.backgroundColor = LMColorSurface();
	colon.opaque = YES;
	colon.font = [UIFont fontWithName:@"Menlo-Regular" size:34.0];
	colon.textColor = LMColorTextMuted();
	colon.textAlignment = NSTextAlignmentCenter;
	colon.text = @":";
	[self.scrollView addSubview:colon];

	self.minuteLabel = [[UILabel alloc] initWithFrame:CGRectMake(180, 136, 84, 50)];
	self.minuteLabel.tag = LMTagAlarmMinute;
	self.minuteLabel.backgroundColor = LMColorSurface();
	self.minuteLabel.opaque = YES;
	self.minuteLabel.font = [UIFont fontWithName:@"Menlo-Regular" size:42.0];
	self.minuteLabel.textColor = LMColorTextPrimary();
	self.minuteLabel.textAlignment = NSTextAlignmentCenter;
	[self.scrollView addSubview:self.minuteLabel];

	[self addStepButtonTag:LMTagAlarmStepHourUp frame:CGRectMake(76, 102, 44, 30)
		icon:LMIconPlus label:@"小时加"];
	[self addStepButtonTag:LMTagAlarmStepMinuteUp frame:CGRectMake(200, 102, 44, 30)
		icon:LMIconPlus label:@"分钟加"];
	[self addStepButtonTag:LMTagAlarmStepHourDown frame:CGRectMake(76, 188, 44, 30)
		icon:LMIconMinus label:@"小时减"];
	[self addStepButtonTag:LMTagAlarmStepMinuteDown frame:CGRectMake(200, 188, 44, 30)
		icon:LMIconMinus label:@"分钟减"];

	NSArray *quickTimes = @[@"07:00", @"07:30", @"08:00"];
	NSMutableArray *buttons = [NSMutableArray array];
	CGFloat width = (296.0 - 24.0 - 16.0) / 3.0;
	for (NSUInteger i = 0; i < [quickTimes count]; i++) {
		UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
		button.frame = CGRectMake(24.0 + i * (width + 8.0), 222.0, width, 26.0);
		button.tag = 6110 + (NSInteger)i;
		button.backgroundColor = LMColorSurface();
		button.opaque = YES;
		[button setBackgroundImage:LMImageCapsuleOnCanvas(LMColorChip(),
			LMColorLineStrong(), 26.0, LMColorSurface()) forState:UIControlStateNormal];
		[button setTitle:[quickTimes objectAtIndex:i] forState:UIControlStateNormal];
		[button setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
		button.titleLabel.font = LMFontCaption();
		[button addTarget:self action:@selector(quickTimeTapped:)
			forControlEvents:UIControlEventTouchUpInside];
		[self.scrollView addSubview:button];
		[buttons addObject:button];
	}
	self.quickButtons = buttons;
}

- (void)addStepButtonTag:(NSInteger)tag frame:(CGRect)frame icon:(LMIcon)icon label:(NSString *)label {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = frame;
	button.tag = tag;
	button.backgroundColor = LMColorSurface();
	button.opaque = YES;
	[button setImage:[LMIconFactory icon:icon color:LMColorAccent() size:15.0]
		forState:UIControlStateNormal];
	button.accessibilityLabel = label;
	[button addTarget:self action:@selector(stepTouchDown:)
		forControlEvents:UIControlEventTouchDown];
	[button addTarget:self action:@selector(stepTouchUp:)
		forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside |
		UIControlEventTouchCancel];
	[self.scrollView addSubview:button];
}

- (void)buildStatusAndPreview {
	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 270, 196, 34)];
	self.statusLabel.tag = LMTagAlarmStatus;
	self.statusLabel.backgroundColor = LMColorBase();
	self.statusLabel.opaque = YES;
	self.statusLabel.numberOfLines = 2;
	self.statusLabel.font = LMFontCaption();
	self.statusLabel.textColor = LMColorTextSecondary();
	[self.scrollView addSubview:self.statusLabel];

	UIButton *preview = [UIButton buttonWithType:UIButtonTypeCustom];
	preview.frame = CGRectMake(216, 272, 92, 32);
	preview.backgroundColor = LMColorBase();
	preview.opaque = YES;
	[preview setBackgroundImage:LMImageCapsuleOnCanvas(LMColorAccentSurface(),
		LMColorAccentDim(), 32.0, LMColorBase()) forState:UIControlStateNormal];
	[preview setTitle:@"试听铃声" forState:UIControlStateNormal];
	[preview setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	preview.titleLabel.font = LMFontCaption();
	[preview addTarget:self action:@selector(preview)
		forControlEvents:UIControlEventTouchUpInside];
	[self.scrollView addSubview:preview];
}

- (UIButton *)capsuleButtonWithFrame:(CGRect)frame title:(NSString *)title
	tag:(NSInteger)tag action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = frame;
	button.tag = tag;
	button.backgroundColor = LMColorBase();
	button.opaque = YES;
	[button setTitle:title forState:UIControlStateNormal];
	button.titleLabel.font = LMFontSub();
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

#pragma mark - state

- (void)toggleEnabled {
	self.enabled = !self.enabled;
	[self updateSwitchImage];
	[self persistConfig];
	[self scheduleAlarm];
	[self refreshStatus];
}

- (void)updateSwitchImage {
	[self.enableSwitch setImage:LMImageToggle(self.enabled, CGSizeMake(51.0, 31.0),
		LMColorSurface()) forState:UIControlStateNormal];
}

- (void)chooseDaily {
	self.repeatDaily = YES;
	[self updateRepeatButtons];
	[self persistConfig];
	[self scheduleAlarm];
	[self refreshStatus];
}

- (void)chooseOnce {
	self.repeatDaily = NO;
	[self updateRepeatButtons];
	[self persistConfig];
	[self scheduleAlarm];
	[self refreshStatus];
}

- (void)updateRepeatButtons {
	UIColor *accent = LMColorAccent();
	UIColor *muted = LMColorTextSecondary();
	[self.dailyButton setBackgroundImage:LMImageCapsuleOnCanvas(
		self.repeatDaily ? LMColorAccentSurface() : LMColorChip(),
		self.repeatDaily ? accent : LMColorLineStrong(), 28.0, LMColorBase())
		forState:UIControlStateNormal];
	[self.dailyButton setTitleColor:(self.repeatDaily ? accent : muted)
		forState:UIControlStateNormal];
	[self.onceButton setBackgroundImage:LMImageCapsuleOnCanvas(
		self.repeatDaily ? LMColorChip() : LMColorAccentSurface(),
		self.repeatDaily ? LMColorLineStrong() : accent, 28.0, LMColorBase())
		forState:UIControlStateNormal];
	[self.onceButton setTitleColor:(self.repeatDaily ? muted : accent)
		forState:UIControlStateNormal];
}

- (void)quickTimeTapped:(UIButton *)sender {
	NSInteger index = sender.tag - 6110;
	NSArray *quickTimes = @[@(7 * 60), @(7 * 60 + 30), @(8 * 60)];
	if (index < 0 || index >= (NSInteger)[quickTimes count]) return;
	NSInteger total = [[quickTimes objectAtIndex:index] integerValue];
	self.hour = total / 60;
	self.minute = total % 60;
	[self refreshClock];
	[self persistConfig];
	[self scheduleAlarm];
}

- (void)loadConfig {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	self.enabled = [d boolForKey:@"lumone.alarm.enabled"];
	self.repeatDaily = ([d integerForKey:@"lumone.alarm.repeat"] == 0);
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	if (minutes <= 0 || minutes >= 1440) minutes = 7 * 60;
	self.hour = minutes / 60;
	self.minute = minutes % 60;

	[self updateSwitchImage];
	[self updateRepeatButtons];
	[self refreshClock];
	[self refreshStatus];
}

- (void)refreshClock {
	self.hourLabel.text = [NSString stringWithFormat:@"%02ld", (long)self.hour];
	self.minuteLabel.text = [NSString stringWithFormat:@"%02ld", (long)self.minute];
}

- (void)refreshStatus {
	NSInteger minutes = self.hour * 60 + self.minute;
	NSString *repeat = self.repeatDaily ? @"每日" : @"仅一次";
	NSString *last = [[LMAlarmManager shared] lastSource] ?: @"-";
	if (!self.enabled) {
		self.statusLabel.text = [NSString stringWithFormat:@"未启用\n开启后 %@ %02ld:%02ld 响铃",
			repeat, (long)self.hour, (long)self.minute];
		self.statusLabel.textColor = LMColorTextMuted();
		return;
	}
	self.statusLabel.textColor = LMColorTextSecondary();
	NSDate *now = [NSDate date];
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *components = [cal components:(NSHourCalendarUnit | NSMinuteCalendarUnit)
		fromDate:now];
	NSInteger nowMinutes = components.hour * 60 + components.minute;
	NSString *day = (minutes > nowMinutes) ? @"今天" : @"明天";
	self.statusLabel.text = [NSString stringWithFormat:
		@"已启用 · %@ %02ld:%02ld\n下次 %@ %02ld:%02ld · 上次 %@",
		repeat, (long)self.hour, (long)self.minute,
		day, (long)self.hour, (long)self.minute, last];
}

#pragma mark - stepping

- (void)stepTouchDown:(UIButton *)sender {
	[self applyStepTag:sender.tag];
	self.repeatTag = sender.tag;
	[self stopRepeatTimer];
	self.repeatTimer = [NSTimer scheduledTimerWithTimeInterval:0.14 target:self
		selector:@selector(repeatTick) userInfo:nil repeats:YES];
}

- (void)stepTouchUp:(UIButton *)sender {
	(void)sender;
	[self stopRepeatTimer];
	[self scheduleAlarm];
}

- (void)repeatTick {
	[self applyStepTag:self.repeatTag];
}

- (void)stopRepeatTimer {
	if (self.repeatTimer != nil) {
		[self.repeatTimer invalidate];
		self.repeatTimer = nil;
	}
}

- (void)applyStepTag:(NSInteger)tag {
	NSInteger delta = 0;
	BOOL hourUnit = NO;
	switch (tag) {
		case LMTagAlarmStepHourUp: delta = 1; hourUnit = YES; break;
		case LMTagAlarmStepHourDown: delta = -1; hourUnit = YES; break;
		case LMTagAlarmStepMinuteUp: delta = 1; break;
		case LMTagAlarmStepMinuteDown: delta = -1; break;
		default: return;
	}
	NSInteger total = self.hour * 60 + self.minute;
	total += hourUnit ? (delta * 60) : delta;
	total = ((total % 1440) + 1440) % 1440;
	self.hour = total / 60;
	self.minute = total % 60;
	[self refreshClock];
	[self persistConfig];
	[self refreshStatus];
}

#pragma mark - persistence

- (void)persistConfig {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:self.enabled forKey:@"lumone.alarm.enabled"];
	[d setInteger:(self.repeatDaily ? 0 : 1) forKey:@"lumone.alarm.repeat"];
	[d setInteger:(self.hour * 60 + self.minute) forKey:@"lumone.alarm.minutes"];
	[d synchronize];
}

- (void)scheduleAlarm {
	NSInteger minutes = self.hour * 60 + self.minute;
	if (self.enabled) {
		[[LMAlarmManager shared] scheduleWithMinutes:minutes repeatDaily:self.repeatDaily];
	} else {
		[[LMAlarmManager shared] cancel];
	}
}

- (void)preview {
	[[LMAlarmManager shared] previewFallbackRing];
	[LMToast showMessage:@"铃声试听"];
}

@end