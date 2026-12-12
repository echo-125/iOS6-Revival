#import "LMAlarmSettingsVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMAlarmManager.h"
#import "LMBackButton.h"
#import "LMIconFactory.h"
#import "LMLibraryService.h"
#import "LMPlaylist.h"

enum {
	LMTagAlarmEnable = 5601,
	LMTagAlarmStatus = 5602,
	LMTagAlarmDaily = 5603,
	LMTagAlarmOnce = 5604,
	LMTagAlarmSource = 5605,
	LMTagAlarmHour = 6105,
	LMTagAlarmMinute = 6106,
	LMTagAlarmStepHourUp = 6101,
	LMTagAlarmStepHourDown = 6102,
	LMTagAlarmStepMinuteUp = 6103,
	LMTagAlarmStepMinuteDown = 6104,
};

@interface LMAlarmSettingsVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIButton *enableSwitch;
@property (nonatomic, strong) UIButton *dailyButton;
@property (nonatomic, strong) UIButton *onceButton;
@property (nonatomic, strong) UILabel *hourLabel;
@property (nonatomic, strong) UILabel *minuteLabel;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIButton *previewButton;
@property (nonatomic, strong) UILabel *sourceValueLabel;
@property (nonatomic, strong) NSArray *quickButtons;
@property (nonatomic, strong) UIView *pickerOverlay;
@property (nonatomic, strong) UIView *pickerCard;
@property (nonatomic, strong) UITableView *pickerTable;
@property (nonatomic, strong) NSArray *presetSources;
@property (nonatomic, strong) NSArray *userPlaylists;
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

	self.presetSources = @[
		@{@"type": @(LMAlarmSourceDaily), @"title": @"每日推荐", @"sub": @"每天 06:00 更新的 30 首专属推荐"},
		@{@"type": @(LMAlarmSourcePersonalFM), @"title": @"私人 FM", @"sub": @"随心漫游无线电台流"},
		@{@"type": @(LMAlarmSourceIntelligence), @"title": @"心动模式", @"sub": @"基于红心曲库的智能情绪推荐"},
		@{@"type": @(LMAlarmSourceLocal), @"title": @"本地曲库", @"sub": @"离线免网随机播放本机歌曲"},
	];
	self.userPlaylists = @[];

	self.scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	self.scrollView.backgroundColor = LMColorBase();
	self.scrollView.opaque = YES;
	self.scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	self.scrollView.showsVerticalScrollIndicator = NO;
	self.scrollView.alwaysBounceVertical = YES;
	self.scrollView.contentSize = CGSizeMake(kLMScreenWidth, 424.0);
	self.scrollView.contentInset = UIEdgeInsetsMake(0, 0, 110.0, 0);
	[self.view addSubview:self.scrollView];

	[self buildEnableCard];
	[self buildRepeatRow];
	[self buildClockCard];
	[self buildStatusAndPreview];
	[self buildSourceCard];
	[self buildTestTriggerButton];
	[self loadConfig];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self stopRepeatTimer];
	if ([[LMAlarmManager shared] isPreviewRinging]) {
		[[LMAlarmManager shared] stopFallbackRing];
		[self updatePreviewTitle];
	}
	// The picker overlay is added to the *navigation controller's* view, not to
	// this controller's view, so it outlives a pop. Hide it here so a stale
	// sheet never floats over the previous screen.
	[self hideSourcePickerImmediately];
	// The manager may have flipped `enabled` while this page was on screen (a
	// one-shot alarm that fired self-disables). Resync before deciding anything,
	// otherwise the stale local copy re-arms an alarm the user already consumed.
	LMAlarmManager *mgr = [LMAlarmManager shared];
	if (self.enabled != [mgr enabled]) {
		self.enabled = [mgr enabled];
		[self updateSwitchImage];
	}
	if (self.enabled) {
		[self scheduleAlarm];
	}
}

- (void)dealloc {
	[self stopRepeatTimer];
	// A live picker table pointing at a deallocated dataSource/delegate crashes
	// the moment it touches a section. Detach it and take the overlay down.
	UITableView *table = self.pickerTable;
	table.dataSource = nil;
	table.delegate = nil;
	[self.pickerOverlay removeFromSuperview];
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
	self.hourLabel.font = LMFontMonoSized(42.0);
	self.hourLabel.textColor = LMColorTextPrimary();
	self.hourLabel.textAlignment = NSTextAlignmentCenter;
	[self.scrollView addSubview:self.hourLabel];

	UILabel *colon = [[UILabel alloc] initWithFrame:CGRectMake(140, 136, 40, 50)];
	colon.backgroundColor = LMColorSurface();
	colon.opaque = YES;
	colon.font = LMFontMonoSized(34.0);
	colon.textColor = LMColorTextMuted();
	colon.textAlignment = NSTextAlignmentCenter;
	colon.text = @":";
	[self.scrollView addSubview:colon];

	self.minuteLabel = [[UILabel alloc] initWithFrame:CGRectMake(180, 136, 84, 50)];
	self.minuteLabel.tag = LMTagAlarmMinute;
	self.minuteLabel.backgroundColor = LMColorSurface();
	self.minuteLabel.opaque = YES;
	self.minuteLabel.font = LMFontMonoSized(42.0);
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
	self.previewButton = preview;
}

- (void)buildSourceCard {
	UIButton *card = [UIButton buttonWithType:UIButtonTypeCustom];
	card.frame = CGRectMake(12, 312, 296, 50);
	card.tag = LMTagAlarmSource;
	card.backgroundColor = LMColorBase();
	card.opaque = YES;
	[card setBackgroundImage:LMImageCard(10.0) forState:UIControlStateNormal];
	[card addTarget:self action:@selector(openSourcePicker) forControlEvents:UIControlEventTouchUpInside];
	[self.scrollView addSubview:card];

	UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(12, 15, 90, 20)];
	label.backgroundColor = LMColorSurface();
	label.opaque = YES;
	label.font = LMFontBody();
	label.textColor = LMColorTextPrimary();
	label.text = @"闹钟歌单";
	label.userInteractionEnabled = NO;
	[card addSubview:label];

	self.sourceValueLabel = [[UILabel alloc] initWithFrame:CGRectMake(106, 15, 162, 20)];
	self.sourceValueLabel.backgroundColor = LMColorSurface();
	self.sourceValueLabel.opaque = YES;
	self.sourceValueLabel.font = LMFontSub();
	self.sourceValueLabel.textColor = LMColorAccent();
	self.sourceValueLabel.textAlignment = NSTextAlignmentRight;
	self.sourceValueLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	self.sourceValueLabel.userInteractionEnabled = NO;
	[card addSubview:self.sourceValueLabel];

	UIImageView *chevron = [[UIImageView alloc] initWithFrame:CGRectMake(274, 18, 12, 14)];
	chevron.image = LMImageChevron(14);
	chevron.backgroundColor = LMColorSurface();
	chevron.opaque = YES;
	chevron.userInteractionEnabled = NO;
	[card addSubview:chevron];
}

- (void)buildTestTriggerButton {
	UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
	btn.frame = CGRectMake(12, 370, 296, 38);
	btn.backgroundColor = LMColorBase();
	btn.opaque = YES;
	[btn setBackgroundImage:LMImageCapsuleOnCanvas(LMColorChip(), LMColorLineStrong(),
		38.0, LMColorBase()) forState:UIControlStateNormal];
	[btn setTitle:@"立即测试选定歌单闹钟" forState:UIControlStateNormal];
	[btn setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
	btn.titleLabel.font = LMFontSub();
	[btn addTarget:self action:@selector(testAlarmTrigger) forControlEvents:UIControlEventTouchUpInside];
	[self.scrollView addSubview:btn];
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
	[self refreshStatus];
}

- (void)loadConfig {
	LMAlarmManager *mgr = [LMAlarmManager shared];
	self.enabled = [mgr enabled];
	self.repeatDaily = [mgr repeatDaily];
	NSInteger minutes = [mgr alarmMinutes];
	// 00:00 is a legitimate alarm time: only the "unset"/out-of-range values may
	// be replaced. The old `minutes <= 0` test turned a midnight alarm back into
	// 07:00 every time the page opened.
	if (minutes < 0 || minutes >= 1440) minutes = 7 * 60;
	self.hour = minutes / 60;
	self.minute = minutes % 60;

	[self updateSwitchImage];
	[self updateRepeatButtons];
	[self refreshClock];
	[self refreshSourceDisplay];
	[self refreshStatus];
	[self updatePreviewTitle];
}

- (void)refreshClock {
	self.hourLabel.text = [NSString stringWithFormat:@"%02ld", (long)self.hour];
	self.minuteLabel.text = [NSString stringWithFormat:@"%02ld", (long)self.minute];
}

- (void)refreshSourceDisplay {
	self.sourceValueLabel.text = [[LMAlarmManager shared] sourceDisplayName];
}

- (void)refreshStatus {
	NSInteger minutes = self.hour * 60 + self.minute;
	NSString *repeat = self.repeatDaily ? @"每日" : @"仅一次";
	NSString *src = [[LMAlarmManager shared] sourceDisplayName];
	NSString *last = [[LMAlarmManager shared] lastSource] ?: @"-";
	if (!self.enabled) {
		self.statusLabel.text = [NSString stringWithFormat:@"未启用 · 歌单 %@\n开启后 %@ %02ld:%02ld 响铃",
			src, repeat, (long)self.hour, (long)self.minute];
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
		@"%@ %02ld:%02ld · %@\n下次 %@ %02ld:%02ld · 上次 %@",
		repeat, (long)self.hour, (long)self.minute, src,
		day, (long)self.hour, (long)self.minute, last];
}

- (void)updatePreviewTitle {
	BOOL ringing = [[LMAlarmManager shared] isPreviewRinging];
	[self.previewButton setTitle:(ringing ? @"停止试听" : @"试听铃声") forState:UIControlStateNormal];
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
	[d setInteger:(self.hour * 60 + self.minute) forKey:@"lumone.alarm.minutes"];
	[[LMAlarmManager shared] setRepeatDaily:self.repeatDaily];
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

- (void)hideSourcePickerImmediately {
	if (self.pickerOverlay != nil) {
		self.pickerOverlay.hidden = YES;
		self.pickerOverlay.alpha = 1.0;
	}
}

- (void)preview {
	if ([[LMAlarmManager shared] isPreviewRinging]) {
		[[LMAlarmManager shared] stopFallbackRing];
		[LMToast showMessage:@"已停止试听"];
	} else {
		[[LMAlarmManager shared] previewFallbackRing];
		[LMToast showMessage:@"铃声试听中"];
	}
	[self updatePreviewTitle];
}

- (void)testAlarmTrigger {
	[LMToast showMessage:[NSString stringWithFormat:@"测试闹钟：%@",
		[[LMAlarmManager shared] sourceDisplayName]]];
	[[LMAlarmManager shared] resetTriggerDebounce];
	[[LMAlarmManager shared] handleAlarmTrigger];
}

#pragma mark - source picker

- (void)ensureSourcePicker {
	if (self.pickerOverlay != nil) return;
	UIView *host = self.navigationController ? self.navigationController.view : self.view;
	UIView *overlay = [[UIView alloc] initWithFrame:host.bounds];
	overlay.backgroundColor = [UIColor colorWithRed:0.0 green:0.0 blue:0.0 alpha:0.65];
	overlay.opaque = NO;
	overlay.hidden = YES;

	UIButton *backdrop = [UIButton buttonWithType:UIButtonTypeCustom];
	backdrop.frame = overlay.bounds;
	[backdrop addTarget:self action:@selector(dismissSourcePicker) forControlEvents:UIControlEventTouchUpInside];
	[overlay addSubview:backdrop];

	CGFloat cardH = MIN(360.0, overlay.bounds.size.height - 80.0);
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0.0, overlay.bounds.size.height,
		kLMScreenWidth, cardH)];
	card.backgroundColor = LMColorSurface();
	card.opaque = YES;

	UIView *topLine = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kLMScreenWidth, 1.0)];
	topLine.backgroundColor = LMColorLineStrong();
	topLine.opaque = YES;
	[card addSubview:topLine];

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 12.0, 200.0, 22.0)];
	title.backgroundColor = LMColorSurface();
	title.opaque = YES;
	title.font = LMFontSection();
	title.textColor = LMColorTextPrimary();
	title.text = @"选择闹钟播放歌单";
	[card addSubview:title];

	UIButton *close = [UIButton buttonWithType:UIButtonTypeCustom];
	close.frame = CGRectMake(kLMScreenWidth - 64.0, 6.0, 54.0, 32.0);
	close.backgroundColor = LMColorSurface();
	close.opaque = YES;
	[close setTitle:@"关闭" forState:UIControlStateNormal];
	[close setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	close.titleLabel.font = LMFontSub();
	[close addTarget:self action:@selector(dismissSourcePicker) forControlEvents:UIControlEventTouchUpInside];
	[card addSubview:close];

	UIView *sep = [[UIView alloc] initWithFrame:CGRectMake(0.0, 43.0, kLMScreenWidth, 1.0)];
	sep.backgroundColor = LMColorLine();
	sep.opaque = YES;
	[card addSubview:sep];

	UITableView *table = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 44.0,
		kLMScreenWidth, cardH - 44.0) style:UITableViewStylePlain];
	table.backgroundColor = LMColorBase();
	table.opaque = YES;
	table.separatorStyle = UITableViewCellSeparatorStyleNone;
	table.dataSource = self;
	table.delegate = self;
	table.rowHeight = 46.0;
	[card addSubview:table];

	[overlay addSubview:card];
	[host addSubview:overlay];
	self.pickerOverlay = overlay;
	self.pickerCard = card;
	self.pickerTable = table;
}

- (void)openSourcePicker {
	[self ensureSourcePicker];
	[self.pickerTable reloadData];
	UIView *host = self.navigationController ? self.navigationController.view : self.view;
	[host bringSubviewToFront:self.pickerOverlay];
	self.pickerOverlay.hidden = NO;
	self.pickerOverlay.alpha = 0.0;
	CGRect endFrame = self.pickerCard.frame;
	endFrame.origin.y = self.pickerOverlay.bounds.size.height - endFrame.size.height;
	CGRect startFrame = endFrame;
	startFrame.origin.y = self.pickerOverlay.bounds.size.height;
	self.pickerCard.frame = startFrame;
	[UIView animateWithDuration:0.2 animations:^{
		self.pickerOverlay.alpha = 1.0;
		self.pickerCard.frame = endFrame;
	}];

	__weak LMAlarmSettingsVC *weakSelf = self;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:50
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			(void)hasMore;
			LMAlarmSettingsVC *self_ = weakSelf;
			if (self_ == nil || error != nil) return;
			self_.userPlaylists = playlists ?: @[];
			[self_.pickerTable reloadData];
		}];
}

- (void)dismissSourcePicker {
	if (self.pickerOverlay == nil || self.pickerOverlay.hidden) return;
	CGRect offFrame = self.pickerCard.frame;
	offFrame.origin.y = self.pickerOverlay.bounds.size.height;
	[UIView animateWithDuration:0.18 animations:^{
		self.pickerOverlay.alpha = 0.0;
		self.pickerCard.frame = offFrame;
	} completion:^(BOOL finished) {
		(void)finished;
		self.pickerOverlay.hidden = YES;
		self.pickerOverlay.alpha = 1.0;
	}];
}

#pragma mark - picker table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	(void)tableView;
	return ([self.userPlaylists count] > 0) ? 2 : 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	if (section == 0) return [self.presetSources count];
	return [self.userPlaylists count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return 26.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
	(void)tableView;
	UIView *v = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kLMScreenWidth, 26.0)];
	v.backgroundColor = LMColorToolbar();
	v.opaque = YES;
	UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 4.0, 220.0, 18.0)];
	lbl.backgroundColor = LMColorToolbar();
	lbl.opaque = YES;
	lbl.font = LMFontCaption();
	lbl.textColor = LMColorSectionTitle();
	lbl.text = (section == 0) ? @"推荐与智能模式" : @"我的歌单（含我喜欢的音乐）";
	[v addSubview:lbl];
	return v;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"alarmsrc";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	UIView *bar = nil;
	UILabel *titleLbl = nil;
	UILabel *subLbl = nil;
	UILabel *tagLbl = nil;
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;

		bar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 6.0, 3.0, 34.0)];
		bar.tag = 1;
		bar.backgroundColor = LMColorAccent();
		bar.opaque = YES;
		[cell.contentView addSubview:bar];

		titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 6.0, 220.0, 18.0)];
		titleLbl.tag = 2;
		titleLbl.backgroundColor = LMColorBase();
		titleLbl.opaque = YES;
		titleLbl.font = LMFontSub();
		titleLbl.lineBreakMode = NSLineBreakByTruncatingTail;
		[cell.contentView addSubview:titleLbl];

		subLbl = [[UILabel alloc] initWithFrame:CGRectMake(16.0, 25.0, 220.0, 14.0)];
		subLbl.tag = 3;
		subLbl.backgroundColor = LMColorBase();
		subLbl.opaque = YES;
		subLbl.font = LMFontCaption();
		subLbl.textColor = LMColorTextMuted();
		subLbl.lineBreakMode = NSLineBreakByTruncatingTail;
		[cell.contentView addSubview:subLbl];

		tagLbl = [[UILabel alloc] initWithFrame:CGRectMake(244.0, 14.0, 60.0, 18.0)];
		tagLbl.tag = 4;
		tagLbl.backgroundColor = LMColorBase();
		tagLbl.opaque = YES;
		tagLbl.font = LMFontCaption();
		tagLbl.textColor = LMColorAccent();
		tagLbl.textAlignment = NSTextAlignmentRight;
		[cell.contentView addSubview:tagLbl];

		UIView *line = LMSeparatorLine(304.0, LMColorLine());
		line.frame = CGRectMake(16.0, 46.0 - line.frame.size.height, 304.0, line.frame.size.height);
		[cell.contentView addSubview:line];
	} else {
		bar = [cell.contentView viewWithTag:1];
		titleLbl = (UILabel *)[cell.contentView viewWithTag:2];
		subLbl = (UILabel *)[cell.contentView viewWithTag:3];
		tagLbl = (UILabel *)[cell.contentView viewWithTag:4];
	}

	LMAlarmManager *mgr = [LMAlarmManager shared];
	BOOL selected = NO;
	if (indexPath.section == 0) {
		NSDictionary *item = [self.presetSources objectAtIndex:indexPath.row];
		LMAlarmSourceType type = (LMAlarmSourceType)[[item objectForKey:@"type"] integerValue];
		selected = (mgr.sourceType == type);
		titleLbl.text = [item objectForKey:@"title"];
		subLbl.text = [item objectForKey:@"sub"];
	} else {
		LMPlaylist *pl = [self.userPlaylists objectAtIndex:indexPath.row];
		selected = (mgr.sourceType == LMAlarmSourcePlaylist &&
			[mgr.playlistId isEqualToString:(pl.playlistId ?: @"")]);
		titleLbl.text = pl.name ?: @"";
		subLbl.text = [NSString stringWithFormat:@"%ld 首%@", (long)pl.trackCount,
			[pl isLikedSongsList] ? @" · 红心歌单" : @""];
	}
	bar.hidden = !selected;
	titleLbl.textColor = selected ? LMColorAccent() : LMColorTextPrimary();
	tagLbl.text = selected ? @"当前" : @"";
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	if (indexPath.section == 0) {
		NSDictionary *item = [self.presetSources objectAtIndex:indexPath.row];
		LMAlarmSourceType type = (LMAlarmSourceType)[[item objectForKey:@"type"] integerValue];
		[[LMAlarmManager shared] setAlarmSourceType:type playlistId:nil
			sourceName:[item objectForKey:@"title"]];
	} else {
		LMPlaylist *pl = [self.userPlaylists objectAtIndex:indexPath.row];
		[[LMAlarmManager shared] setAlarmSourceType:LMAlarmSourcePlaylist
			playlistId:pl.playlistId sourceName:pl.name];
	}
	[self refreshSourceDisplay];
	[self refreshStatus];
	[self dismissSourcePicker];
	[LMToast showMessage:[NSString stringWithFormat:@"闹钟歌单：%@",
		[[LMAlarmManager shared] sourceDisplayName]]];
}

@end
