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

// Tab 3｜闹钟（v1.1 原生 iOS 6 重构）
//
// 全部用系统原生控件拼装：
//   * 外层：UITableViewStyleGrouped（系统浅灰底 + 分组条纹 + 系统分割线）
//   * 时间：大号系统字体 label（48pt） + UISwitch 作为 accessoryView
//   * 重复：7 颗原生 UIButton 圆角胶囊（系统蓝选中 / 浅灰未选）
//   * 选时：原生 UIDatePicker 贴底弹层（保留）
//   * 播报清单：系统 cell（Subtitle + 右侧预缓存按钮）
// 不再烘焙任何卡片底图。

static const CGFloat kTimeRowHeight = 92.0;

#pragma mark - 选时弹层（原生 UIDatePicker）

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
		self.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
		self.opaque = NO;

		CGFloat h = 260.0;
		_panel = [[UIView alloc] initWithFrame:
			CGRectMake(0, frame.size.height, frame.size.width, h)];
		_panel.backgroundColor = MHColorPageDark;
		_panel.opaque = YES;
		_panel.autoresizingMask = UIViewAutoresizingFlexibleTopMargin |
			UIViewAutoresizingFlexibleWidth;
		[self addSubview:_panel];

		// 顶部工具栏（与系统键盘工具栏一致：浅灰底 + 蓝字按钮）
		UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(0, 0, frame.size.width, 44)];
		bar.backgroundColor = MHColorPageDark;
		bar.opaque = YES;
		bar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_panel addSubview:bar];

		_cancelButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_cancelButton.frame = CGRectMake(8, 4, 64, 36);
		[_cancelButton setTitle:@"取消" forState:UIControlStateNormal];
		[_cancelButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_cancelButton.titleLabel.font = MHFontRegular(16.0);
		[bar addSubview:_cancelButton];

		UILabel *title = [[UILabel alloc] initWithFrame:
			CGRectMake(80, 4, frame.size.width - 160, 36)];
		title.text = @"设定闹钟时间";
		title.textAlignment = NSTextAlignmentCenter;
		title.font = MHFontBold(16.0);
		title.textColor = MHColorTextTitle;
		title.backgroundColor = MHColorPageDark;
		title.opaque = YES;
		title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[bar addSubview:title];

		_doneButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_doneButton.frame = CGRectMake(frame.size.width - 72, 4, 64, 36);
		[_doneButton setTitle:@"完成" forState:UIControlStateNormal];
		[_doneButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_doneButton.titleLabel.font = MHFontBold(16.0);
		_doneButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[bar addSubview:_doneButton];

		UIView *rule = [[UIView alloc] initWithFrame:CGRectMake(0, 43, frame.size.width, 1)];
		rule.backgroundColor = MHColorBorderDark;
		rule.opaque = YES;
		rule.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[bar addSubview:rule];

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

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
	UITouch *touch = [touches anyObject];
	CGPoint p = [touch locationInView:self];
	if (p.y < CGRectGetMinY(_panel.frame))
		[self hide];
}

@end

#pragma mark - 星期按钮

@interface MHWeekdayChip : UIButton
@property (nonatomic, assign) NSInteger weekdayIndex;
@end

@implementation MHWeekdayChip
@end

#pragma mark - 主控制器

@interface AlarmViewController () <UITableViewDataSource, UITableViewDelegate,
	UIActionSheetDelegate, UIAlertViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UISwitch *enableSwitch;
@property (nonatomic, strong) NSMutableArray *weekdayChips;
@property (nonatomic, strong) UIButton *presetButton;
@property (nonatomic, strong) UISwitch *fadeSwitch;

@property (nonatomic, strong) UILabel *audioSummaryLabel;
@property (nonatomic, strong) UILabel *audioReadyLabel;
@property (nonatomic, strong) UIButton *audioActionButton;
@property (nonatomic, strong) MHTimePickerSheet *pickerSheet;

@end

@implementation AlarmViewController

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"闹钟";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"设置"
		style:UIBarButtonItemStyleBordered target:self action:@selector(showSettings:)];

	_weekdayChips = [NSMutableArray array];

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds
		style:UITableViewStyleGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 46.0;
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:YES];
	[self.view addSubview:_tableView];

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

#pragma mark - 表格结构

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return 4;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0) return 1;   // 时间
	if (section == 1) return 2;   // 重复 / 渐强
	if (section == 2) return 1;   // 播报清单
	return 1;                     // 床头模式
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0) return @"闹钟时间";
	if (section == 1) return @"重复与音量";
	if (section == 2) return @"闹钟播报清单";
	return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
	if (section == 2)
		return @"锁屏/后台到点由系统守护进程按此清单顺序连播；此处显示离线就绪度。";
	if (section == 3)
		return @"床头模式：横屏常亮大时钟，可上下滑调亮度、点时钟切配色。";
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0) return kTimeRowHeight;
	if (indexPath.section == 1 && indexPath.row == 0) return 78.0;
	return 46.0;
}

#pragma mark - 单元格

- (UITableViewCell *)timeCell
{
	static NSString *cid = @"MHTimeCell";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.backgroundColor = MHColorCardDark;
		cell.contentView.backgroundColor = MHColorCardDark;

		_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 10, 180, 54)];
		_timeLabel.font = MHFontBold(48.0);
		_timeLabel.textColor = MHColorTextTitle;
		_timeLabel.backgroundColor = MHColorCardDark;
		_timeLabel.opaque = YES;
		_timeLabel.text = @"07:30";
		[cell.contentView addSubview:_timeLabel];

		// 副标要能完整放下「12月16日 08:30 响铃 · 点击调时间」而不截断。
		// **坑**：accessoryView 是 UISwitch 时，UIKit 会把 contentView 从 320 压到 211；
		// 用 FlexibleWidth 时右侧边距保持不变，所以初始宽度必须按「320 - 左边距 15 - 右边距 6」设，
		// 压窄后正好得到 190pt（文本 11.5pt 需要约 153pt）。
		_subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 64, 320 - 15 - 6, 18)];
		_subtitleLabel.font = MHFontRegular(11.5);
		_subtitleLabel.adjustsFontSizeToFitWidth = YES;
		_subtitleLabel.minimumScaleFactor = 0.82;
		_subtitleLabel.textColor = MHColorTextMuted;
		_subtitleLabel.backgroundColor = MHColorCardDark;
		_subtitleLabel.opaque = YES;
		_subtitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_subtitleLabel.text = @"明天 07:30 响铃 · 点击调时间";
		[cell.contentView addSubview:_subtitleLabel];

		_enableSwitch = [[UISwitch alloc] init];
		[_enableSwitch sizeToFit];
		_enableSwitch.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		_enableSwitch.center = CGPointMake(320 - 15 - _enableSwitch.bounds.size.width / 2.0,
			kTimeRowHeight / 2.0);
		[_enableSwitch addTarget:self action:@selector(toggleEnabled:)
			forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = _enableSwitch;
	}
	return cell;
}

- (UITableViewCell *)weekdayCell
{
	static NSString *cid = @"MHWeekdayCell";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.backgroundColor = MHColorCardDark;
		cell.contentView.backgroundColor = MHColorCardDark;

		NSArray *names = @[@"日", @"一", @"二", @"三", @"四", @"五", @"六"];
		CGFloat side = 12, gap = 5;
		CGFloat chipW = (320 - side * 2 - gap * 6) / 7.0;
		for (NSInteger i = 0; i < 7; i++) {
			MHWeekdayChip *chip = [MHWeekdayChip buttonWithType:UIButtonTypeCustom];
			chip.weekdayIndex = i;
			chip.frame = CGRectMake(side + i * (chipW + gap), 10, chipW, 34);
			[chip setTitle:names[i] forState:UIControlStateNormal];
			chip.titleLabel.font = MHFontBold(13.0);
			[chip addTarget:self action:@selector(weekdayTapped:)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.contentView addSubview:chip];
			[_weekdayChips addObject:chip];
		}
		// 关键：cell 是懒加载的，viewDidLoad 里 loadFromConfig 时 _weekdayChips 还是空的。
		// 这里补一次样式，否则星期胶囊永远停在未着色状态。
		MHAlarmConfig *cur = [MHConfig shared].alarmConfig;
		for (MHWeekdayChip *chip in _weekdayChips) {
			BOOL on = [cur.weekdays containsObject:@(chip.weekdayIndex)];
			[self styleChip:chip selected:on];
		}

		_presetButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_presetButton.frame = CGRectMake(side, 48, 96, 24);
		[_presetButton setTitle:@"工作日" forState:UIControlStateNormal];
		[_presetButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_presetButton.titleLabel.font = MHFontBold(12.5);
		_presetButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
		[_presetButton addTarget:self action:@selector(showPresetMenu:)
			forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:_presetButton];

		UILabel *hint = [[UILabel alloc] initWithFrame:
			CGRectMake(110, 48, 320 - 110 - 12, 24)];
		hint.text = @"点击切换重复方式";
		hint.font = MHFontRegular(12.0);
		hint.textColor = MHColorTextMuted;
		hint.textAlignment = NSTextAlignmentRight;
		hint.backgroundColor = MHColorCardDark;
		hint.opaque = YES;
		hint.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[cell.contentView addSubview:hint];
	}
	return cell;
}

- (UITableViewCell *)fadeCell
{
	static NSString *cid = @"MHFadeCell";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.backgroundColor = MHColorCardDark;
		cell.contentView.backgroundColor = MHColorCardDark;
		cell.textLabel.font = MHFontRegular(16.0);
		cell.textLabel.textColor = MHColorTextTitle;
		cell.textLabel.backgroundColor = MHColorCardDark;
		cell.textLabel.opaque = YES;
		cell.textLabel.text = @"渐强音量（20 秒）";

		_fadeSwitch = [[UISwitch alloc] init];
		[_fadeSwitch sizeToFit];
		[_fadeSwitch addTarget:self action:@selector(toggleFade:)
			forControlEvents:UIControlEventValueChanged];
		cell.accessoryView = _fadeSwitch;
	}
	return cell;
}

- (UITableViewCell *)audioCell
{
	static NSString *cid = @"MHAudioCell";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.backgroundColor = MHColorCardDark;
		cell.contentView.backgroundColor = MHColorCardDark;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

		_audioSummaryLabel = cell.textLabel;
		_audioSummaryLabel.font = MHFontRegular(16.0);
		_audioSummaryLabel.textColor = MHColorTextTitle;
		_audioSummaryLabel.backgroundColor = MHColorCardDark;
		_audioSummaryLabel.opaque = YES;
		_audioSummaryLabel.text = @"闹钟播报清单";

		_audioReadyLabel = cell.detailTextLabel;
		_audioReadyLabel.font = MHFontRegular(12.5);
		_audioReadyLabel.textColor = MHColorTextMuted;
		_audioReadyLabel.backgroundColor = MHColorCardDark;
		_audioReadyLabel.opaque = YES;
		_audioReadyLabel.text = @"检查中…";

		_audioActionButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_audioActionButton.frame = CGRectMake(0, 0, 62, 30);
		[_audioActionButton setTitle:@"预缓存" forState:UIControlStateNormal];
		[_audioActionButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_audioActionButton.titleLabel.font = MHFontBold(13.0);
		[_audioActionButton addTarget:self action:@selector(audioActionTapped:)
			forControlEvents:UIControlEventTouchUpInside];
	}
	// 用 accessoryView 放「预缓存」按钮会顶掉箭头，这里把按钮放在右侧并保留箭头不可行；
	// 采用系统 accessor：有缺口时显示「预缓存」按钮，全部就绪时显示箭头。
	NSInteger ready = 0, total = 0;
	[self audioCountsReady:&ready total:&total];
	if (total > 0 && ready < total)
		cell.accessoryView = _audioActionButton;
	else
		cell.accessoryView = nil;
	return cell;
}

- (UITableViewCell *)bedsideCell
{
	static NSString *cid = @"MHBedsideCell";
	UITableViewCell *cell = [self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.textLabel.text = @"进入床头桌面模式";
		cell.textLabel.font = MHFontRegular(16.0);
		cell.textLabel.textColor = MHColorAccent;
		cell.textLabel.textAlignment = NSTextAlignmentCenter;
		cell.textLabel.backgroundColor = MHColorCardDark;
		cell.textLabel.opaque = YES;
		cell.accessoryType = UITableViewCellAccessoryNone;
	}
	return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0)
		return [self timeCell];
	if (indexPath.section == 1)
		return indexPath.row == 0 ? [self weekdayCell] : [self fadeCell];
	if (indexPath.section == 2)
		return [self audioCell];
	return [self bedsideCell];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section == 0) {
		[self showTimePicker:nil];
	} else if (indexPath.section == 2) {
		[self openQueueEditor:nil];
	} else if (indexPath.section == 3) {
		[self enterBedside:nil];
	}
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
	UIColor *fill = selected ? MHColorAccent : MHColorHex(0xE5E5EA);
	UIColor *text = selected ? [UIColor whiteColor] : MHColorTextBody;

	[chip setTitleColor:text forState:UIControlStateNormal];
	[chip setBackgroundImage:[MHStyle roundedImageWithSize:chip.bounds.size radius:6
		fill:fill border:nil borderWidth:0] forState:UIControlStateNormal];
}

- (void)updatePresetTitle
{
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	NSArray *weekdays = a.weekdays;
	NSString *text = @"自定义 ›";
	if ([weekdays isEqualToArray:@[@1, @2, @3, @4, @5]])
		text = @"工作日 ›";
	else if ([weekdays count] == 7)
		text = @"每天 ›";
	else if ([weekdays isEqualToArray:@[@0, @6]])
		text = @"周末 ›";
	else if ([weekdays count] == 1)
		text = @"单次 ›";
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

- (void)audioCountsReady:(NSInteger *)outReady total:(NSInteger *)outTotal
{
	MHDataStore *store = [MHDataStore shared];
	NSArray *items = [[MHPlaylistStore shared] enabledItemsAlarm:YES];
	NSInteger total = (NSInteger)[items count];
	NSInteger ready = 0;

	for (MHQueueItem *it in items) {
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
	if (outReady) *outReady = ready;
	if (outTotal) *outTotal = total;
}

- (void)refreshAudioStatus
{
	NSArray *items = [[MHPlaylistStore shared] enabledItemsAlarm:YES];
	NSInteger total = (NSInteger)[items count];
	NSInteger ready = 0;
	[self audioCountsReady:&ready total:&total];

	NSMutableArray *names = [NSMutableArray array];
	for (MHQueueItem *it in items)
		[names addObject:it.title ?: @""];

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
	_audioReadyLabel.textColor = allReady ? MHColorGreenLight : MHColorOrange;
	_audioActionButton.hidden = (total == 0 || allReady);

	// 刷新一下当前 cell 的 accessoryView 选择（仅当音频 cell 可见时）
	NSIndexPath *ip = [NSIndexPath indexPathForRow:0 inSection:2];
	UITableViewCell *c = [self.tableView cellForRowAtIndexPath:ip];
	if (c != nil)
		c.accessoryView = (total > 0 && !allReady) ? _audioActionButton : nil;
}

- (void)openQueueEditor:(id)sender
{
	MHQueueEditorViewController *vc = [[MHQueueEditorViewController alloc] initWithAlarmMode:YES];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)audioActionTapped:(id)sender
{
	NSArray *tracks = [[MHDataStore shared] buildAudioQueueAlarm:YES];
	if ([tracks count] == 0) {
		[self alert:@"暂无音频" message:@"闹钟播报清单为空，请先选择播报源。"];
		return;
	}
	_audioReadyLabel.text = @"正在预缓存…";
	_audioReadyLabel.textColor = MHColorAccent;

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
