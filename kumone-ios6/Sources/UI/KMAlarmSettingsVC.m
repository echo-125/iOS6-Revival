#import "KMAlarmSettingsVC.h"

#import "KMAlarmManager.h"
#import "KMDiagnostics.h"
#import "KMToast.h"
#import "KMUITheme.h"

static const CGFloat kKMDatePickerHeight = 216.0;

static const NSInteger kKMAlarmRowEnabled = 0;
static const NSInteger kKMAlarmRowRepeat = 1;
static const NSInteger kKMAlarmRowSource = 2;
static const NSInteger kKMAlarmRowTestRing = 3;
static const NSInteger kKMAlarmRowCount = 4;

@interface KMAlarmSettingsVC ()
@property (nonatomic, strong) UIDatePicker *timePicker;
@property (nonatomic, strong) UISwitch *enabledSwitch;
@property (nonatomic, strong) UISwitch *repeatSwitch;
@property (nonatomic, assign) BOOL pendingPickerUpdate;
@property (nonatomic, assign) NSInteger pendingPickerHour;
@property (nonatomic, assign) NSInteger pendingPickerMinute;
@end

@implementation KMAlarmSettingsVC

- (instancetype)initWithStyle:(UITableViewStyle)style {
	self = [super initWithStyle:UITableViewStyleGrouped];
	if (self) {
		self.title = @"音乐闹钟";
	}
	return self;
}

- (void)dealloc {
	[NSObject cancelPreviousPerformRequestsWithTarget:self];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.emptyMessage = @"";

	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kKMScreenWidth, kKMDatePickerHeight)];
	header.opaque = YES;
	header.backgroundColor = [UIColor groupTableViewBackgroundColor];

	self.timePicker = [[UIDatePicker alloc] initWithFrame:CGRectMake(0.0, 0.0, kKMScreenWidth, kKMDatePickerHeight)];
	self.timePicker.datePickerMode = UIDatePickerModeTime;
	self.timePicker.opaque = YES;
	self.timePicker.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.timePicker addTarget:self
						action:@selector(timePickerChanged:)
			  forControlEvents:UIControlEventValueChanged];
	[header addSubview:self.timePicker];
	self.tableView.tableHeaderView = header;

	self.enabledSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
	self.enabledSwitch.opaque = YES;
	self.enabledSwitch.backgroundColor = [UIColor whiteColor];
	[self.enabledSwitch addTarget:self
						   action:@selector(enabledSwitchChanged:)
				 forControlEvents:UIControlEventValueChanged];

	self.repeatSwitch = [[UISwitch alloc] initWithFrame:CGRectZero];
	self.repeatSwitch.opaque = YES;
	self.repeatSwitch.backgroundColor = [UIColor whiteColor];
	[self.repeatSwitch addTarget:self
						  action:@selector(repeatSwitchChanged:)
				forControlEvents:UIControlEventValueChanged];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleAlarmSettingsDidChange:)
												 name:kKMAlarmSettingsDidChangeNotification
											   object:nil];

	[self syncFromManager];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[[KMAlarmManager shared] syncExpiredOneShotStateIfNeeded];
	[self syncFromManager];
	[self.tableView reloadData];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[NSObject cancelPreviousPerformRequestsWithTarget:self
											 selector:@selector(applyPendingPickerChange)
											   object:nil];
	if (self.pendingPickerUpdate) {
		[self applyPendingPickerChange];
	}
}

- (void)syncFromManager {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	self.enabledSwitch.on = mgr.alarmEnabled;
	self.repeatSwitch.on = mgr.alarmRepeatDaily;

	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
	[cal setTimeZone:[NSTimeZone defaultTimeZone]];
	NSDateComponents *comps = [cal components:(NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit)
									 fromDate:[NSDate date]];
	comps.hour = mgr.alarmHour;
	comps.minute = mgr.alarmMinute;
	comps.second = 0;
	NSDate *pickerDate = [cal dateFromComponents:comps];
	if (pickerDate != nil) {
		[self.timePicker setDate:pickerDate animated:NO];
	}
}

- (void)handleAlarmSettingsDidChange:(NSNotification *)notification {
	(void)notification;
	[self syncFromManager];
	[self.tableView reloadData];
}

#pragma mark - Control actions

- (void)timePickerChanged:(UIDatePicker *)sender {
	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
	[cal setTimeZone:[NSTimeZone defaultTimeZone]];
	NSDateComponents *comps = [cal components:(NSHourCalendarUnit | NSMinuteCalendarUnit)
									 fromDate:sender.date];
	self.pendingPickerHour = comps.hour;
	self.pendingPickerMinute = comps.minute;
	self.pendingPickerUpdate = YES;
	[NSObject cancelPreviousPerformRequestsWithTarget:self
											 selector:@selector(applyPendingPickerChange)
											   object:nil];
	[self performSelector:@selector(applyPendingPickerChange)
			   withObject:nil
			   afterDelay:0.4];
}

- (void)applyPendingPickerChange {
	if (!self.pendingPickerUpdate) {
		return;
	}
	self.pendingPickerUpdate = NO;
	KMAlarmManager *mgr = [KMAlarmManager shared];
	[mgr setAlarmEnabled:mgr.alarmEnabled
					hour:self.pendingPickerHour
				  minute:self.pendingPickerMinute
			 repeatDaily:mgr.alarmRepeatDaily];
	[[KMDiagnostics shared] log:@"alarm UI: time -> %02ld:%02ld (enabled=%d)",
		(long)mgr.alarmHour, (long)mgr.alarmMinute, mgr.alarmEnabled ? 1 : 0];
	if (mgr.alarmEnabled) {
		[KMToast showMessage:[NSString stringWithFormat:@"闹钟已设在 %@（%@）",
							  [mgr formattedTimeString],
							  mgr.alarmRepeatDaily ? @"每天" : @"仅一次"]];
	}
}

- (void)enabledSwitchChanged:(UISwitch *)sender {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	[mgr setAlarmEnabled:sender.on];
	[[KMDiagnostics shared] log:@"alarm UI: enabled -> %d (%@)",
		sender.on ? 1 : 0, [mgr formattedTimeString]];
	if (sender.on) {
		[KMToast showMessage:[NSString stringWithFormat:@"闹钟已设在 %@（%@）",
							  [mgr formattedTimeString],
							  mgr.alarmRepeatDaily ? @"每天" : @"仅一次"]];
	} else {
		[KMToast showMessage:@"音乐闹钟已关闭"];
	}
}

- (void)repeatSwitchChanged:(UISwitch *)sender {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	[mgr setAlarmRepeatDaily:sender.on];
	[[KMDiagnostics shared] log:@"alarm UI: repeatDaily -> %d", sender.on ? 1 : 0];
	[KMToast showMessage:(sender.on ? @"已设为每天重复" : @"已设为仅响一次")];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	(void)tableView;
	return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return kKMAlarmRowCount;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return @"到点后自动拉取「每日推荐」播放；若网络暂未就绪，将自动重试并兜底本地曲库或内置铃声。注：若设备开启了锁屏密码，到点将由系统播放内置闹钟铃声。";
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *identifier = @"KMAlarmSettingCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
									  reuseIdentifier:identifier];
		cell.opaque = YES;
		cell.backgroundColor = [UIColor whiteColor];
		cell.contentView.opaque = YES;
		cell.contentView.backgroundColor = [UIColor whiteColor];
		cell.textLabel.font = [UIFont systemFontOfSize:14.0];
		cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
	}
	cell.textLabel.textColor = KMColorText();
	cell.detailTextLabel.text = nil;
	cell.detailTextLabel.textColor = KMColorSubText();
	cell.accessoryType = UITableViewCellAccessoryNone;
	cell.accessoryView = nil;
	cell.selectionStyle = UITableViewCellSelectionStyleNone;

	switch (indexPath.row) {
		case kKMAlarmRowEnabled:
			cell.textLabel.text = @"开启闹钟";
			cell.accessoryView = self.enabledSwitch;
			break;
		case kKMAlarmRowRepeat:
			cell.textLabel.text = @"每天重复";
			cell.accessoryView = self.repeatSwitch;
			break;
		case kKMAlarmRowSource:
			cell.textLabel.text = @"铃声来源";
			cell.detailTextLabel.text = @"每日推荐（断网播本地）";
			break;
		case kKMAlarmRowTestRing:
			cell.textLabel.text = @"立即试响";
			cell.textLabel.textColor = KMColorAccent();
			cell.selectionStyle = UITableViewCellSelectionStyleBlue;
			break;
		default:
			break;
	}
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	if (indexPath.row == kKMAlarmRowTestRing) {
		[[KMDiagnostics shared] log:@"alarm UI: test ring tapped"];
		[KMToast showMessage:@"正在试响闹钟…"];
		[[KMAlarmManager shared] triggerAlarmPlaybackBypassingDebounce:YES];
	}
}

@end
