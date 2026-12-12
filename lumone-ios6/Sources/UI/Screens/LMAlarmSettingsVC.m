#import "LMAlarmSettingsVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMAlarmManager.h"
#import "LMBackButton.h"

enum {
	LMTagAlarmEnable = 5601,
	LMTagAlarmStatus = 5602,
	LMTagAlarmDaily = 5603,
	LMTagAlarmOnce = 5604,
};

@interface LMAlarmSettingsVC ()
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, strong) UIButton *dailyButton;
@property (nonatomic, strong) UIButton *onceButton;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) BOOL repeatDaily;
@end

@implementation LMAlarmSettingsVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"闹钟设置";
	[LMBackButton installBackOn:self];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	UIImageView *enableCard = [[UIImageView alloc] initWithFrame:CGRectMake(12, 12, 296, 56)];
	enableCard.image = LMImageCard(10.0);
	enableCard.opaque = YES;
	[self.view addSubview:enableCard];

	UILabel *l1 = [[UILabel alloc] initWithFrame:CGRectMake(24, 24, 150, 20)];
	l1.backgroundColor = LMColorSurface();
	l1.opaque = YES;
	l1.text = @"启用闹钟";
	l1.textColor = LMColorTextPrimary();
	l1.font = LMFontBody();
	[self.view addSubview:l1];

	self.enableSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(240, 24, 51, 31)];
	self.enableSwitch.tag = LMTagAlarmEnable;
	[self.enableSwitch addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
	[self.view addSubview:self.enableSwitch];

	UILabel *repeatTitle = [[UILabel alloc] initWithFrame:CGRectMake(12, 78, 200, 16)];
	repeatTitle.backgroundColor = LMColorBase();
	repeatTitle.opaque = YES;
	repeatTitle.text = @"重复";
	repeatTitle.textColor = LMColorTextMuted();
	repeatTitle.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:12.0];
	[self.view addSubview:repeatTitle];

	self.dailyButton = [self capsuleButtonWithFrame:CGRectMake(12, 96, 144, 32)
		title:@"每日" tag:LMTagAlarmDaily action:@selector(chooseDaily)];
	self.onceButton = [self capsuleButtonWithFrame:CGRectMake(164, 96, 144, 32)
		title:@"仅一次" tag:LMTagAlarmOnce action:@selector(chooseOnce)];
	[self.view addSubview:self.dailyButton];
	[self.view addSubview:self.onceButton];

	self.picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 140, kLMScreenWidth, 162)];
	self.picker.datePickerMode = UIDatePickerModeTime;
	self.picker.backgroundColor = LMColorSurface();
	self.picker.opaque = YES;
	[self.picker addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
	[self.view addSubview:self.picker];

	UIView *topLine = [[UIView alloc] initWithFrame:CGRectMake(0, 140, kLMScreenWidth, 1)];
	topLine.backgroundColor = LMColorLine();
	topLine.opaque = YES;
	[self.view addSubview:topLine];
	UIView *bottomLine = [[UIView alloc] initWithFrame:CGRectMake(0, 302, kLMScreenWidth, 1)];
	bottomLine.backgroundColor = LMColorLine();
	bottomLine.opaque = YES;
	[self.view addSubview:bottomLine];

	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 312, 288, 34)];
	self.statusLabel.tag = LMTagAlarmStatus;
	self.statusLabel.backgroundColor = LMColorBase();
	self.statusLabel.opaque = YES;
	self.statusLabel.numberOfLines = 2;
	self.statusLabel.font = LMFontCaption();
	self.statusLabel.textColor = LMColorTextSecondary();
	[self.view addSubview:self.statusLabel];

	UIButton *saveBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	saveBtn.frame = CGRectMake(12, 348, 146, 34);
	saveBtn.backgroundColor = LMColorBase();
	saveBtn.opaque = YES;
	[saveBtn setBackgroundImage:LMImageCapsule(LMColorAccent(), LMColorAccent(), 34.0)
		forState:UIControlStateNormal];
	[saveBtn setTitle:@"保存" forState:UIControlStateNormal];
	[saveBtn setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	saveBtn.titleLabel.font = LMFontBody();
	[saveBtn addTarget:self action:@selector(saveAndToast) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:saveBtn];

	UIButton *testBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	testBtn.frame = CGRectMake(162, 348, 146, 34);
	testBtn.backgroundColor = LMColorBase();
	testBtn.opaque = YES;
	[testBtn setBackgroundImage:LMImageCapsule(LMColorChip(), LMColorLineStrong(), 34.0)
		forState:UIControlStateNormal];
	[testBtn setTitle:@"试听" forState:UIControlStateNormal];
	[testBtn setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	testBtn.titleLabel.font = LMFontBody();
	[testBtn addTarget:self action:@selector(preview) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:testBtn];

	[self loadConfig];
}

- (UIButton *)capsuleButtonWithFrame:(CGRect)frame title:(NSString *)title
	tag:(NSInteger)tag action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
	button.frame = frame;
	button.tag = tag;
	button.backgroundColor = LMColorBase();
	button.opaque = YES;
	[button setBackgroundImage:LMImageCapsule(LMColorChip(), LMColorLineStrong(), frame.size.height)
		forState:UIControlStateNormal];
	[button setTitle:title forState:UIControlStateNormal];
	[button setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
	button.titleLabel.font = LMFontSub();
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return button;
}

- (void)updateRepeatButtons {
	UIColor *accent = LMColorAccent();
	UIColor *muted = LMColorTextSecondary();
	[self.dailyButton setBackgroundImage:LMImageCapsule(
		self.repeatDaily ? LMColorAccentSurface() : LMColorChip(),
		self.repeatDaily ? accent : LMColorLineStrong(), 32.0) forState:UIControlStateNormal];
	[self.dailyButton setTitleColor:(self.repeatDaily ? accent : muted) forState:UIControlStateNormal];
	[self.onceButton setBackgroundImage:LMImageCapsule(
		self.repeatDaily ? LMColorChip() : LMColorAccentSurface(),
		self.repeatDaily ? LMColorLineStrong() : accent, 32.0) forState:UIControlStateNormal];
	[self.onceButton setTitleColor:(self.repeatDaily ? muted : accent) forState:UIControlStateNormal];
}

- (void)chooseDaily {
	self.repeatDaily = YES;
	[self updateRepeatButtons];
	[self save];
}

- (void)chooseOnce {
	self.repeatDaily = NO;
	[self updateRepeatButtons];
	[self save];
}

- (void)loadConfig {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	self.enableSwitch.on = [d boolForKey:@"lumone.alarm.enabled"];
	self.repeatDaily = ([d integerForKey:@"lumone.alarm.repeat"] == 0);
	[self updateRepeatButtons];
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	if (minutes <= 0) minutes = 7 * 60;
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *comp = [[NSDateComponents alloc] init];
	comp.hour = minutes / 60;
	comp.minute = minutes % 60;
	NSDate *date = [cal dateFromComponents:comp];
	if (date != nil) self.picker.date = date;
	[self updateStatus];
}

- (void)save {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:self.enableSwitch.on forKey:@"lumone.alarm.enabled"];
	[d setInteger:(self.repeatDaily ? 0 : 1) forKey:@"lumone.alarm.repeat"];
	NSDateComponents *c = [[NSCalendar currentCalendar]
		components:(NSHourCalendarUnit | NSMinuteCalendarUnit) fromDate:self.picker.date];
	[d setInteger:c.hour * 60 + c.minute forKey:@"lumone.alarm.minutes"];
	[d synchronize];
	[self updateStatus];
}

- (void)saveAndToast {
	[self save];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	if (self.enableSwitch.on) {
		[[LMAlarmManager shared] scheduleWithMinutes:minutes repeatDaily:self.repeatDaily];
	} else {
		[[LMAlarmManager shared] cancel];
	}
	[LMToast showMessage:self.enableSwitch.on ? @"闹钟已保存" : @"闹钟已关闭"];
	[self updateStatus];
}

- (void)preview {
	[[LMAlarmManager shared] previewFallbackRing];
	[LMToast showMessage:@"铃声试听"];
}

- (void)updateStatus {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	BOOL on = [d boolForKey:@"lumone.alarm.enabled"];
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	NSString *repeat = self.repeatDaily ? @"每日" : @"仅一次";
	self.statusLabel.text = on
		? [NSString stringWithFormat:@"已启用 · %02ld:%02ld · %@（上次来源：%@）",
			(long)(minutes / 60), (long)(minutes % 60), repeat,
			[[LMAlarmManager shared] lastSource] ?: @"-"]
		: @"未启用";
}

@end