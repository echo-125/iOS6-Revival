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

static const CGFloat kTimeRowHeight = 78.0;
static const CGFloat kAlarmHeaderHeight = 28.0;

#pragma mark - 选时弹层（原生 UIDatePicker）

@interface MHTimePickerSheet : UIView
@property (nonatomic, strong) UIView *panel;
@property (nonatomic, strong) UIToolbar *toolbar;
@property (nonatomic, strong) UIDatePicker *picker;
@property (nonatomic, strong) UIBarButtonItem *cancelItem;
@property (nonatomic, strong) UIBarButtonItem *doneItem;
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

		// 原生 UIToolbar（iOS 6 蓝灰渐变，与应用导航栏同款）：
		// 左「取消」Bordered、右「完成」Done、中间带微蚀刻投影的标题。
		_toolbar = [[UIToolbar alloc] initWithFrame:
			CGRectMake(0, 0, frame.size.width, 44)];
		_toolbar.barStyle = UIBarStyleDefault;
		_toolbar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[_panel addSubview:_toolbar];

		_cancelItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
			style:UIBarButtonItemStyleBordered target:nil action:nil];
		_doneItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
			style:UIBarButtonItemStyleDone target:nil action:nil];

		UIBarButtonItem *flexL = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:
			UIBarButtonSystemItemFlexibleSpace target:nil action:nil];
		UIBarButtonItem *flexR = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:
			UIBarButtonSystemItemFlexibleSpace target:nil action:nil];

		// 中间标题：白色粗体 + (0,-1) 深色投影（原生导航栏的蚀刻感，不是 layer 阴影）。
		UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 150, 24)];
		title.text = @"设定闹钟时间";
		title.textAlignment = NSTextAlignmentCenter;
		title.font = MHFontBold(17.0);
		title.textColor = [UIColor whiteColor];
		title.backgroundColor = [UIColor clearColor];
		title.opaque = NO;
		title.shadowColor = MHColorHexAlpha(0x000000, 0.55);
		title.shadowOffset = CGSizeMake(0, -1);
		UIBarButtonItem *titleItem = [[UIBarButtonItem alloc] initWithCustomView:title];

		_toolbar.items = @[_cancelItem, flexL, titleItem, flexR, _doneItem];

		// 原生 216pt UIDatePicker；显式 24 小时制（en_GB），与页面大号 HH:mm 一致。
		_picker = [[UIDatePicker alloc] initWithFrame:
			CGRectMake(0, 44, frame.size.width, 216)];
		_picker.datePickerMode = UIDatePickerModeTime;
		_picker.minuteInterval = 5;
		_picker.locale = [[NSLocale alloc] initWithLocaleIdentifier:@"en_GB"];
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

#pragma mark - 星期 cell（自定义 layoutSubviews：按分组卡实际宽度排布 7 颗胶囊）

// v1.2.2：分组表里 cell 的可视白卡宽度约 300pt（不是 320pt 屏宽）。原先按 320pt 计算
// 芯片宽度，导致最右的「六」被挤出白卡圆角边界。这里在 -layoutSubviews 用
// contentView 的真实宽度重排：左右各留 11pt、间距 4pt，chipW = (w-22-24)/7 ≈ 36pt，
// 使「日」到「六」对称且完全落在卡内。
@interface MHWeekdayCell : UITableViewCell
@end

@implementation MHWeekdayCell

- (void)layoutSubviews
{
	[super layoutSubviews];

	CGFloat w = CGRectGetWidth(self.contentView.bounds);
	if (w <= 0)
		return;

	NSMutableArray *chips = [NSMutableArray array];
	UIButton *preset = nil;
	for (UIView *sub in self.contentView.subviews) {
		if ([sub isKindOfClass:[MHWeekdayChip class]])
			[chips addObject:sub];
		else if ([sub isKindOfClass:[UIButton class]] && sub.tag == 2001)
			preset = (UIButton *)sub;
	}
	[chips sortUsingComparator:^NSComparisonResult(MHWeekdayChip *a, MHWeekdayChip *b) {
		if (a.weekdayIndex < b.weekdayIndex) return NSOrderedAscending;
		if (a.weekdayIndex > b.weekdayIndex) return NSOrderedDescending;
		return NSOrderedSame;
	}];

	CGFloat side = 11.0;
	CGFloat gap = 4.0;
	CGFloat chipH = 30.0;
	CGFloat chipY = 6.0;
	CGFloat chipW = (w - side * 2.0 - gap * 6.0) / 7.0;
	if (chipW < 20.0)
		chipW = 20.0;

	for (NSInteger i = 0; i < (NSInteger)[chips count]; i++) {
		UIButton *c = chips[i];
		c.frame = CGRectMake(side + i * (chipW + gap), chipY, chipW, chipH);
	}

	if (preset != nil)
		preset.frame = CGRectMake(side, chipY + chipH + 4.0, w - side * 2.0, 24.0);
}

@end

#pragma mark - 主控制器

@interface AlarmViewController () <UITableViewDataSource, UITableViewDelegate,
	UIActionSheetDelegate, UIAlertViewDelegate>

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *adjustLabel;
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
	// 底部留白：滚动到底时，最后一段 footer/行与底部 TabBar 之间保留呼吸空间，
	// 避免文字贴着 TabBar 上沿被「腰斩」。
	_tableView.contentInset = UIEdgeInsetsMake(0, 0, 16, 0);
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
		return @"与播报页清单同源，锁屏/后台自动连播。";
	if (section == 3)
		return @"床头模式：横屏常亮大时钟，可上下滑调亮度、点时钟切配色。";
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0) return kTimeRowHeight;
	if (indexPath.section == 1 && indexPath.row == 0) return 64.0;
	return 46.0;
}

// 分组头统一紧凑高度：iOS 6 默认 grouped 表头 44pt 在 320×480 上太奢侈，
// 三个表头就吃掉 132pt。统一收到 36pt（与全 App 其它分组表一致），
// 让「闹钟播报清单」在首屏完整露出。
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
	if (section == 3) return 12.0;   // 床头模式入口：无标题，只留一点呼吸
	return kAlarmHeaderHeight;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view
	forSection:(NSInteger)section
{
	[MHStyle styleGroupedHeaderView:view];
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view
	forSection:(NSInteger)section
{
	[MHStyle styleGroupedFooterView:view];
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
		cell.contentView.backgroundColor = [UIColor clearColor];
		cell.contentView.opaque = NO;

		_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 2, 132, 54)];
		_timeLabel.font = MHFontBold(48.0);
		_timeLabel.textColor = MHColorTextTitle;
		_timeLabel.backgroundColor = MHColorCardDark;
		_timeLabel.opaque = YES;
		_timeLabel.text = @"07:30";
		[cell.contentView addSubview:_timeLabel];

		// 可点击引导（v1.2）：大号时间右侧的交互蓝文字「调整 ›」，
		// 明确告诉用户这一行点下去是调时间，而不是只能去点那个开关。
		_adjustLabel = [[UILabel alloc] initWithFrame:CGRectMake(151, 24, 54, 20)];
		_adjustLabel.font = MHFontBold(13.0);
		_adjustLabel.textColor = MHColorAccent;
		_adjustLabel.backgroundColor = MHColorCardDark;
		_adjustLabel.opaque = YES;
		_adjustLabel.text = @"调整 ›";
		_adjustLabel.autoresizingMask = UIViewAutoresizingFlexibleRightMargin;
		[cell.contentView addSubview:_adjustLabel];

		// 副标要能完整放下「12月16日 08:30 响铃 · 点击调时间」而不截断。
		// **坑**：accessoryView 是 UISwitch 时，UIKit 会把 contentView 从 320 压到 211；
		// 用 FlexibleWidth 时右侧边距保持不变，所以初始宽度必须按「320 - 左边距 15 - 右边距 6」设，
		// 压窄后正好得到 190pt（文本 11.5pt 需要约 153pt）。
		_subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 57, 320 - 15 - 6, 16)];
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
	MHWeekdayCell *cell = (MHWeekdayCell *)[self.tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[MHWeekdayCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:cid];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.backgroundColor = MHColorCardDark;
		cell.contentView.backgroundColor = [UIColor clearColor];
		cell.contentView.opaque = NO;

		NSArray *names = @[@"日", @"一", @"二", @"三", @"四", @"五", @"六"];
		// 占位几何：按分组卡约 300pt 计算；最终由 -layoutSubviews 用 contentView 真实宽度精排。
		CGFloat side = 11, gap = 4;
		CGFloat chipW = (300 - side * 2 - gap * 6) / 7.0;
		for (NSInteger i = 0; i < 7; i++) {
			MHWeekdayChip *chip = [MHWeekdayChip buttonWithType:UIButtonTypeCustom];
			chip.weekdayIndex = i;
			chip.frame = CGRectMake(side + i * (chipW + gap), 6, chipW, 30);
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

		// 左下：重复方式快捷入口（工作日 / 每天 / 周末 / 单次）。
		// 右侧原来的「点击切换重复方式」纯属重复引导，v1.2 已删除，腾出的纵向空间
		// 让下方「闹钟播报清单」能在 320×480 首屏完整露出。
		_presetButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_presetButton.frame = CGRectMake(side, 40, 280, 24);
		_presetButton.tag = 2001;   // MHWeekdayCell -layoutSubviews 据此识别并重排
		[_presetButton setTitle:@"工作日" forState:UIControlStateNormal];
		[_presetButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_presetButton.titleLabel.font = MHFontBold(13.0);
		_presetButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
		[_presetButton addTarget:self action:@selector(showPresetMenu:)
			forControlEvents:UIControlEventTouchUpInside];
		[cell.contentView addSubview:_presetButton];

		// 关键（v1.2 修复）：cell 是懒加载的，loadFromConfig 时 _presetButton 还是 nil，
		// 标题会永远停在创建时的默认值「工作日」——设备配了「每天」也显示工作日。
		// 这里在 cell 建好后补一次同步。
		[self updatePresetTitle];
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
		cell.contentView.backgroundColor = [UIColor clearColor];
		cell.contentView.opaque = NO;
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
		cell.contentView.backgroundColor = [UIColor clearColor];
		cell.contentView.opaque = NO;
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
		_audioReadyLabel.text = @"";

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
	_audioSummaryLabel = cell.textLabel;
	_audioReadyLabel = cell.detailTextLabel;
	// v1.2.1：cell 懒加载时 detailTextLabel 初始文案是占位符，viewWillAppear 里的
	// refreshAudioStatus 早于 cell 建好就跑完了，导致副标永远停在「检查中…」。
	// 这里在 cell 建好/复用时立即刷新一次，保证显示真实的离线就绪度。
	[self updateAudioLabels];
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
	// v1.2 修复：原来选中/未选中都画成亮蓝（fill 三元式写错），7 颗胶囊糊成一片，
	// 根本看不出哪些星期启用、和下方「工作日 / 每天」文案也对不上。
	// 明确两态：
	//   选中  = 经典系统蓝渐变底 + 白字（1px 深蓝描边）
	//   未选中 = 浅灰白底 #F2F4F7 + 1px 浅灰边 #C5CBD3 + 深灰字 #4A5568
	if (selected) {
		[chip setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
		[chip setBackgroundImage:[MHStyle chipImageWithSize:chip.bounds.size radius:6
			topFill:MHColorHex(0x4DA2FF) bottomFill:MHColorHex(0x0A72E8)
			edge:MHColorHex(0x0A55B8)] forState:UIControlStateNormal];
	} else {
		[chip setTitleColor:MHColorChipOffText forState:UIControlStateNormal];
		[chip setBackgroundImage:[MHStyle chipImageWithSize:chip.bounds.size radius:6
			topFill:MHColorChipOffFill bottomFill:MHColorChipOffFill
			edge:MHColorChipOffEdge] forState:UIControlStateNormal];
	}
}

- (void)updatePresetTitle
{
	MHAlarmConfig *a = [MHConfig shared].alarmConfig;
	// 先按集合语义排序去重再判断：持久化出来的数组顺序不保证（0..6 升序/乱序），
	// 用 isEqualToArray 直接比会因顺序不同而误判成「自定义」，甚至把「每天」说成「工作日」。
	NSArray *sorted = [[NSSet setWithArray:(a.weekdays ?: @[])]
		allObjects];
	sorted = [sorted sortedArrayUsingComparator:^NSComparisonResult(id x, id y) {
		return [x compare:y];
	}];
	NSString *text = @"自定义 ›";
	if ([sorted isEqualToArray:@[@1, @2, @3, @4, @5]])
		text = @"工作日 ›";
	else if ([sorted count] == 7)
		text = @"每天 ›";
	else if ([sorted isEqualToArray:@[@0, @6]])
		text = @"周末 ›";
	else if ([sorted count] == 1)
		text = @"单次 ›";
	else if ([sorted count] == 0)
		text = @"不重复 ›";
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

	// 挂到 tabBarController.view（而不是 self.view）：遮罩 + Picker 从底部完整覆盖 TabBar，
	// 防止用户在选时过程中误切 Tab。
	UIView *host = self.tabBarController.view ?: self.view;
	_pickerSheet = [[MHTimePickerSheet alloc] initWithFrame:host.bounds];
	_pickerSheet.cancelItem.target = self;
	_pickerSheet.cancelItem.action = @selector(pickerCancel:);
	_pickerSheet.doneItem.target = self;
	_pickerSheet.doneItem.action = @selector(pickerDone:);
	[_pickerSheet showInView:host initialDate:initial];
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

// 只更新音频清单 cell 的文案（不触碰 tableView，可在 cellForRow 里安全调用，避免递归）。
- (void)updateAudioLabels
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
}

- (void)refreshAudioStatus
{
	[self updateAudioLabels];

	NSInteger ready = 0, total = 0;
	[self audioCountsReady:&ready total:&total];
	BOOL allReady = (total > 0 && ready == total);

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
	// 从 tabBarController 模态弹出（iOS 5+ presentViewController；
	// 已弃用的 presentModalViewController:animated: 不再使用），整页覆盖 TabBar，
	// 与右上角「完成」的 dismissViewControllerAnimated: 成对。
	UIViewController *host = self.tabBarController ?: self;
	[host presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 提示

- (void)alert:(NSString *)title message:(NSString *)message
{
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title message:message
		delegate:nil cancelButtonTitle:@"好" otherButtonTitles:nil];
	[alert show];
}

@end
