#import "LMAlarmSettingsVC.h"
#import "LMTheme.h"
#import "LMSegmented.h"
#import "LMToast.h"
#import "LMAlarmManager.h"
#import "LMBackButton.h"

@interface LMAlarmSettingsVC ()
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, strong) LMSegmented *repeatSeg;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UILabel *statusLabel;
@end

@implementation LMAlarmSettingsVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"闹钟设置";
	[LMBackButton installBackOn:self];
	self.view.backgroundColor = LMColorBase();
	self.view.opaque = YES;

	UILabel *l1 = [[UILabel alloc] initWithFrame:CGRectMake(16, 8, 120, 30)];
	l1.backgroundColor = LMColorBase(); l1.opaque = YES; l1.text = @"启用闹钟";
	l1.textColor = LMColorTextPrimary(); l1.font = LMFontBody();
	[self.view addSubview:l1];
	self.enableSwitch = [[UISwitch alloc] initWithFrame:CGRectMake(248, 9, 51, 31)];
	[self.enableSwitch addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
	[self.view addSubview:self.enableSwitch];

	self.repeatSeg = [[LMSegmented alloc] initWithTitles:@[@"每日", @"仅一次"]];
	self.repeatSeg.frame = CGRectMake(0, 46, kLMScreenWidth, 32);
	[self.repeatSeg addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
	[self.view addSubview:self.repeatSeg];

	self.picker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0, 84, kLMScreenWidth, 162)];
	self.picker.datePickerMode = UIDatePickerModeTime;
	self.picker.backgroundColor = LMColorRaised();
	[self.picker addTarget:self action:@selector(save) forControlEvents:UIControlEventValueChanged];
	[self.view addSubview:self.picker];

	self.statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(16, 252, 288, 34)];
	self.statusLabel.backgroundColor = LMColorBase(); self.statusLabel.opaque = YES;
	self.statusLabel.numberOfLines = 2;
	self.statusLabel.font = LMFontSub();
	self.statusLabel.textColor = LMColorTextSecondary();
	[self.view addSubview:self.statusLabel];

	UIButton *saveBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	saveBtn.frame = CGRectMake(16, 292, 136, 34);
	saveBtn.backgroundColor = LMColorAccent(); saveBtn.opaque = YES;
	[saveBtn setTitle:@"保存" forState:UIControlStateNormal];
	[saveBtn setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	saveBtn.titleLabel.font = LMFontBody();
	[saveBtn addTarget:self action:@selector(saveAndToast) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:saveBtn];

	UIButton *testBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	testBtn.frame = CGRectMake(168, 292, 136, 34);
	testBtn.backgroundColor = LMColorRaised(); testBtn.opaque = YES;
	[testBtn setTitle:@"试听" forState:UIControlStateNormal];
	[testBtn setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	testBtn.titleLabel.font = LMFontBody();
	[testBtn addTarget:self action:@selector(preview) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:testBtn];

	[self loadConfig];
}

- (void)loadConfig {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	self.enableSwitch.on = [d boolForKey:@"lumone.alarm.enabled"];
	self.repeatSeg.selectedIndex = [d integerForKey:@"lumone.alarm.repeat"] ? 1 : 0;
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	if (minutes <= 0) minutes = 7 * 60;
	NSDate *date = [NSDate dateWithTimeIntervalSince1970:0];
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSDateComponents *comp = [[NSDateComponents alloc] init];
	comp.hour = minutes / 60; comp.minute = minutes % 60;
	date = [cal dateFromComponents:comp];
	if (date != nil) self.picker.date = date;
	[self updateStatus];
}

- (void)save {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	[d setBool:self.enableSwitch.on forKey:@"lumone.alarm.enabled"];
	[d setInteger:(self.repeatSeg.selectedIndex == 1 ? 1 : 0) forKey:@"lumone.alarm.repeat"];
	NSDateComponents *c = [[NSCalendar currentCalendar] components:(NSHourCalendarUnit | NSMinuteCalendarUnit)
		fromDate:self.picker.date];
	[d setInteger:c.hour * 60 + c.minute forKey:@"lumone.alarm.minutes"];
	[d synchronize];
	[self updateStatus];
}

- (void)saveAndToast {
	[self save];
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	if (self.enableSwitch.on) {
		[[LMAlarmManager shared] scheduleWithMinutes:minutes
			repeatDaily:(self.repeatSeg.selectedIndex == 0)];
	} else {
		[[LMAlarmManager shared] cancel];
	}
	[LMToast showMessage:self.enableSwitch.on ? @"闹钟已保存" : @"闹钟已关闭"];
	[self updateStatus];
}

- (void)preview {
	[[LMAlarmManager shared] previewFallbackRing];
	[LMToast showMessage:@"铃声试听（P5 已接通）"];
}

- (void)updateStatus {
	NSUserDefaults *d = [NSUserDefaults standardUserDefaults];
	BOOL on = [d boolForKey:@"lumone.alarm.enabled"];
	NSInteger minutes = [d integerForKey:@"lumone.alarm.minutes"];
	NSString *repeat = [d integerForKey:@"lumone.alarm.repeat"] ? @"仅一次" : @"每日";
	self.statusLabel.text = on
		? [NSString stringWithFormat:@"已启用 · %02ld:%02ld · %@（上次来源：%@）", (long)(minutes/60), (long)(minutes%60), repeat,
			[[LMAlarmManager shared] lastSource] ?: @"-"]
		: @"未启用";
}

@end
