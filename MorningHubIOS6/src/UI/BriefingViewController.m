#import "BriefingViewController.h"

#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHAPI.h"
#import "MHPlaylistStore.h"
#import "MHAudioPlayer.h"
#import "MHAudioCache.h"
#import "MHFeedCache.h"
#import "MHStateView.h"
#import "MHStyle.h"
#import "MHToast.h"
#import "MHQueueEditorViewController.h"
#import "MHLog.h"

// Tab 1｜播报（v1.2 原生 iOS 6 打磨）
//
// 设计目标：轻量、响应迅速、像系统自带 App。
//   * 整页只有一个原生 UITableView（Grouped）+ 一个原生 UISlider；
//   * 天气 / 连播清单都是系统原生 cell（Subtitle），不拼 label；
//   * 播放器卡改为上下双行控制：上行满宽滑块 + 左右时间戳，下行居中五键（上一首/-15s/播放/+30s/下一首），倍速移至标题行右侧；
//   * 首屏紧凑化：降水概率并入天气首行，离线就绪度并入「连播清单」表头，
//     省出约 65pt，让连播清单前 2–3 条直接完整露出。

static const CGFloat kPlayerRowHeight = 126.0;
static const CGFloat kWeatherRowHeight = 58.0;
static const CGFloat kSectionHeaderHeight = 28.0;

#pragma mark - 播放器 cell（原生控件组合，双行控制）

@interface MHPlayerCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *rewindButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIActivityIndicatorView *playSpinner;
@property (nonatomic, strong) UIButton *forwardButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UIButton *rateButton;
@property (nonatomic, strong) UISlider *progress;
@end

@implementation MHPlayerCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.backgroundColor = MHColorCardDark;
		self.contentView.backgroundColor = MHColorCardDark;

		// Row 1：曲目标题 + 倍速胶囊 + 轨次（1/N）。
		_titleLabel = [[UILabel alloc] init];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.adjustsFontSizeToFitWidth = YES;
		_titleLabel.minimumScaleFactor = 0.8;
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		[self.contentView addSubview:_titleLabel];

		_indexLabel = [[UILabel alloc] init];
		_indexLabel.font = MHFontRegular(12.5);
		_indexLabel.textColor = MHColorTextMuted;
		_indexLabel.textAlignment = NSTextAlignmentRight;
		_indexLabel.backgroundColor = MHColorCardDark;
		_indexLabel.opaque = YES;
		[self.contentView addSubview:_indexLabel];

		_rateButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_rateButton setTitle:@"1x" forState:UIControlStateNormal];
		[_rateButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_rateButton.titleLabel.font = MHFontBold(11.0);
		[_rateButton setBackgroundImage:[MHStyle chipImageWithSize:CGSizeMake(38, 22)
			radius:5 topFill:MHColorChipOffFill bottomFill:MHColorHex(0xE6EAF0)
			edge:MHColorChipOffEdge] forState:UIControlStateNormal];
		[self.contentView addSubview:_rateButton];

		// Row 2：满宽滑块 + 左右时间戳。
		_elapsedLabel = [[UILabel alloc] init];
		_elapsedLabel.font = MHFontRegular(11.5);
		_elapsedLabel.textColor = MHColorTextMuted;
		_elapsedLabel.textAlignment = NSTextAlignmentLeft;
		_elapsedLabel.backgroundColor = MHColorCardDark;
		_elapsedLabel.opaque = YES;
		_elapsedLabel.text = @"0:00";
		[self.contentView addSubview:_elapsedLabel];

		_progress = [[UISlider alloc] init];
		_progress.minimumValue = 0;
		_progress.maximumValue = 1;
		_progress.value = 0;
		[self.contentView addSubview:_progress];

		_durationLabel = [[UILabel alloc] init];
		_durationLabel.font = MHFontRegular(11.5);
		_durationLabel.textColor = MHColorTextMuted;
		_durationLabel.textAlignment = NSTextAlignmentRight;
		_durationLabel.backgroundColor = MHColorCardDark;
		_durationLabel.opaque = YES;
		_durationLabel.text = @"0:00";
		[self.contentView addSubview:_durationLabel];

		// Row 3：上一首 / -15s / 播放暂停(含加载转圈) / +30s / 下一首。
		_prevButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_prevButton setImage:[MHStyle skipIconWithSize:CGSizeMake(18, 13) next:NO
			color:MHColorTextBody] forState:UIControlStateNormal];
		[self.contentView addSubview:_prevButton];

		_rewindButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_rewindButton setTitle:@"-15s" forState:UIControlStateNormal];
		[_rewindButton setTitleColor:MHColorTextBody forState:UIControlStateNormal];
		_rewindButton.titleLabel.font = MHFontBold(11.0);
		[_rewindButton setBackgroundImage:[MHStyle chipImageWithSize:CGSizeMake(44, 30)
			radius:6 topFill:MHColorChipOffFill bottomFill:MHColorHex(0xE6EAF0)
			edge:MHColorChipOffEdge] forState:UIControlStateNormal];
		[self.contentView addSubview:_rewindButton];

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_playButton setBackgroundImage:[MHStyle glossyCircleButtonImageWithSize:48]
			forState:UIControlStateNormal];
		[_playButton setImage:[MHStyle playIconWithSize:CGSizeMake(18, 18)
			color:[UIColor whiteColor]] forState:UIControlStateNormal];
		[self.contentView addSubview:_playButton];

		_playSpinner = [[UIActivityIndicatorView alloc]
			initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
		_playSpinner.hidesWhenStopped = YES;
		_playSpinner.userInteractionEnabled = NO;
		[_playButton addSubview:_playSpinner];

		_forwardButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_forwardButton setTitle:@"+30s" forState:UIControlStateNormal];
		[_forwardButton setTitleColor:MHColorTextBody forState:UIControlStateNormal];
		_forwardButton.titleLabel.font = MHFontBold(11.0);
		[_forwardButton setBackgroundImage:[MHStyle chipImageWithSize:CGSizeMake(44, 30)
			radius:6 topFill:MHColorChipOffFill bottomFill:MHColorHex(0xE6EAF0)
			edge:MHColorChipOffEdge] forState:UIControlStateNormal];
		[self.contentView addSubview:_forwardButton];

		_nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
		[_nextButton setImage:[MHStyle skipIconWithSize:CGSizeMake(18, 13) next:YES
			color:MHColorTextBody] forState:UIControlStateNormal];
		[self.contentView addSubview:_nextButton];
	}
	return self;
}

// 全部用 contentView 的真实宽度排版：分组表里 cell 宽 300、自测里 320，都能对齐。
// Row 3 总宽 34+8+44+10+48+10+44+8+34 = 240pt，在 300pt 宽卡内左右各留 30pt。
- (void)layoutSubviews
{
	[super layoutSubviews];

	CGFloat w = self.contentView.bounds.size.width;
	if (w <= 0)
		return;

	_indexLabel.frame = CGRectMake(w - 54, 10, 40, 18);
	_rateButton.frame = CGRectMake(w - 98, 8, 38, 22);
	_titleLabel.frame = CGRectMake(15, 8, MAX(80, w - 15 - 104), 22);

	_elapsedLabel.frame = CGRectMake(15, 36, 36, 16);
	_progress.frame = CGRectMake(56, 32, w - 56 - 56, 23);
	_durationLabel.frame = CGRectMake(w - 15 - 40, 36, 40, 16);

	CGFloat cx = floorf(w * 0.5);
	_playButton.frame = CGRectMake(cx - 24, 64, 48, 48);
	_playSpinner.frame = CGRectMake(14, 14, 20, 20);
	_rewindButton.frame = CGRectMake(cx - 24 - 10 - 44, 73, 44, 30);
	_prevButton.frame = CGRectMake(cx - 24 - 10 - 44 - 8 - 34, 71, 34, 34);
	_forwardButton.frame = CGRectMake(cx + 24 + 10, 73, 44, 30);
	_nextButton.frame = CGRectMake(cx + 24 + 10 + 44 + 8, 71, 34, 34);
}

@end

#pragma mark - 主控制器

@interface BriefingViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) MHStateView *stateView;
@property (nonatomic, strong) MHPlayerCell *playerCell;
@property (nonatomic, strong) NSArray *items;            // MHQueueItem（已启用）
@property (nonatomic, strong) NSArray *resolvedTracks;   // MHAudioTrack
@property (nonatomic, strong) NSTimer *ticker;
@property (nonatomic, assign) BOOL refreshing;
@property (nonatomic, strong) NSDate *lastUpdateAt;
@end

@implementation BriefingViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"播报";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds
		style:UITableViewStyleGrouped];
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 46.0;
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[MHStyle applyDarkThemeToTableView:_tableView grouped:YES];
	[self.view addSubview:_tableView];

	_refreshControl = [MHStyle makeRefreshControlWithTarget:self
		action:@selector(pullToRefresh) title:@"下拉刷新播报"];
	[_tableView addSubview:_refreshControl];

	_stateView = [[MHStateView alloc] initWithFrame:self.view.bounds];
	_stateView.hidden = YES;
	[self.view addSubview:_stateView];

	// 左上角改为「编辑」：它管的是连播清单的启用与排序，
	// 和下方「连播清单」表头不再重名（v1.2）。
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"编辑"
		style:UIBarButtonItemStyleBordered target:self action:@selector(openQueueEditor)];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(refreshAll)];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate:)
		name:MHBriefingDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate:)
		name:MHFeedsDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate:)
		name:MHPlaylistDidChangeNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onPlayerUpdate)
		name:MHAudioPlayerStateChangedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self onStoreUpdate:nil];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[_ticker invalidate];
}

#pragma mark - 数据

- (void)onStoreUpdate:(NSNotification *)note
{
	if (note == nil || [note.name isEqualToString:MHBriefingDidUpdateNotification] ||
		[note.name isEqualToString:MHFeedsDidUpdateNotification])
		self.lastUpdateAt = [NSDate date];

	MHDataStore *store = [MHDataStore shared];
	self.items = [[MHPlaylistStore shared] enabledItemsAlarm:NO];
	self.resolvedTracks = [store buildAudioQueueAlarm:NO];
	[self.tableView reloadData];
	[self refreshPlayerLabels];
	[self updateStateOverlay];
}

- (void)updateStateOverlay
{
	MHDataStore *store = [MHDataStore shared];
	BOOL unconfigured = ![[MHConfig shared] isConfigured];
	BOOL noData = (store.briefing == nil && [store.feedEpisodes count] == 0);
	if (unconfigured && noData) {
		_stateView.hidden = NO;
		[_stateView configureMode:MHStateViewModeUnconfigured
			title:@"尚未配置服务器或 API Key"
			message:@"请先扫码导入 API Key 或在设置中填写服务器地址。"
			primaryTitle:@"扫码导入"
			primaryTarget:self
			primaryAction:@selector(openQRImport)
			secondaryTitle:@"去设置"
			secondaryTarget:self
			secondaryAction:@selector(openSettingsPage)];
	} else if (noData && store.briefingState == MHConnectionStateError) {
		_stateView.hidden = NO;
		[_stateView configureMode:MHStateViewModeError
			title:@"早报加载失败"
			message:(store.briefingError ?: @"请检查网络或服务器配置")
			primaryTitle:@"重试"
			primaryTarget:self
			primaryAction:@selector(refreshAll)
			secondaryTitle:@"去设置"
			secondaryTarget:self
			secondaryAction:@selector(openSettingsPage)];
	} else {
		_stateView.hidden = YES;
	}
}

- (void)openQRImport
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenQRScanner" object:nil];
}

- (void)openSettingsPage
{
	[[NSNotificationCenter defaultCenter] postNotificationName:@"MHOpenSettings" object:nil];
}

- (void)onPlayerUpdate
{
	[self refreshPlayerLabels];
	if ([[MHAudioPlayer shared] queueActive] && self.ticker == nil) {
		self.ticker = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
			selector:@selector(tick:) userInfo:nil repeats:YES];
	}
}

- (void)tick:(NSTimer *)t
{
	[self refreshPlayerLabels];
	if (![[MHAudioPlayer shared] queueActive]) {
		[self.ticker invalidate];
		self.ticker = nil;
	}
}

static NSString *MHClockString(NSDate *date)
{
	if (date == nil)
		return nil;
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"HH:mm"];
	return [df stringFromDate:date];
}

static NSString *MHDurationString(NSInteger sec)
{
	if (sec < 0) sec = 0;
	return [NSString stringWithFormat:@"%ld:%02ld", (long)(sec / 60), (long)(sec % 60)];
}

- (NSString *)updatedClockText
{
	NSString *hm = MHClockString(self.lastUpdateAt);
	if ([hm length] > 0)
		return hm;
	// 冷启动从缓存恢复时还没有本进程刷新时间，退回服务端生成时间（generated_at）。
	return [MHStyle clockHMFromISOString:[MHDataStore shared].briefing.generatedAt];
}

- (void)refreshPlayerLabels
{
	if (self.playerCell == nil)
		return;
	MHAudioPlayer *p = [MHAudioPlayer shared];
	MHPlayerCell *cell = self.playerCell;
	NSInteger total = (NSInteger)[p queue].count;
	NSInteger idx = p.currentIndex;

	if (p.queueActive && total > 0) {
		cell.titleLabel.text = [p currentTrack].title ?: @"播报";
		cell.indexLabel.text = [NSString stringWithFormat:@"%ld/%ld",
			(long)(idx + 1), (long)total];
	} else {
		MHBriefing *b = [MHDataStore shared].briefing;
		cell.titleLabel.text = (b && [b.date length] > 0) ?
			[NSString stringWithFormat:@"每日科技早报 · %@", b.date] : @"每日科技早报";
		NSInteger n = (NSInteger)[_resolvedTracks count];
		if (n <= 0) n = (NSInteger)[_items count];
		if (n <= 0) n = 1;
		cell.indexLabel.text = [NSString stringWithFormat:@"1/%ld", (long)n];
	}

	if (p.duration > 0) {
		cell.elapsedLabel.text = MHDurationString((NSInteger)p.currentTime);
		cell.durationLabel.text = MHDurationString((NSInteger)p.duration);
		cell.progress.value = (float)(p.currentTime / p.duration);
	} else {
		cell.progress.value = 0;
		cell.elapsedLabel.text = @"0:00";
		MHBriefing *b = [MHDataStore shared].briefing;
		NSInteger dur = (NSInteger)(b.audio ? b.audio.durationSec : 0);
		cell.durationLabel.text = dur > 0 ? MHDurationString(dur) : @"0:00";
	}

	[cell.rateButton setTitle:[p rateLabel] forState:UIControlStateNormal];

	BOOL preparing = p.preparing;
	BOOL playing = (p.state == MHAudioPlayerStatePlaying);
	if (preparing) {
		[cell.playButton setImage:nil forState:UIControlStateNormal];
		[cell.playSpinner startAnimating];
	} else {
		[cell.playSpinner stopAnimating];
		[cell.playButton setImage:(playing
			? [MHStyle pauseIconWithSize:CGSizeMake(18, 18) color:[UIColor whiteColor]]
			: [MHStyle playIconWithSize:CGSizeMake(18, 18) color:[UIColor whiteColor]])
			forState:UIControlStateNormal];
	}
}

- (NSString *)offlineSummary
{
	NSInteger readyCount = 0;
	for (MHAudioTrack *t in _resolvedTracks)
		if ([t.localPath length] > 0)
			readyCount++;
	NSInteger total = (NSInteger)[_resolvedTracks count];
	if (total == 0)
		return @"暂无可播报内容";
	if (readyCount == total)
		return [NSString stringWithFormat:@"%ld项已离线", (long)total];
	return [NSString stringWithFormat:@"%ld/%ld项已离线", (long)readyCount, (long)total];
}

#pragma mark - UITableView

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView
{
	return 3;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	if (section == 0) return 1;   // 天气
	if (section == 1) return 1;   // 播放器
	return (NSInteger)[_items count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section
{
	if (section == 0) {
		NSString *hm = [self updatedClockText];
		return [hm length] > 0 ?
			[NSString stringWithFormat:@"天气 · 更新于 %@", hm] : @"天气";
	}
	if (section == 1)
		return @"正在播放";
	if (section == 2) {
		NSInteger totalDur = 0;
		for (MHAudioTrack *t in _resolvedTracks)
			totalDur += t.durationSec;
		NSInteger count = (NSInteger)[_resolvedTracks count];
		if (count <= 0) count = (NSInteger)[_items count];
		// 离线就绪度从原来的独立 footer 合并到这里（v1.2），省掉一行 24pt。
		return [NSString stringWithFormat:@"连播清单 · %@ · %@",
			[self offlineSummary], MHDurationString(totalDur)];
	}
	return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
	// 降水概率已并入天气首行、离线状态已并入「连播清单」表头，两个 footer 都撤掉。
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0)
		return kWeatherRowHeight;
	if (indexPath.section == 1)
		return kPlayerRowHeight;
	return 44.0;
}

// 分组头收到 28pt（系统默认 44pt 在 320×480 上三个表头就吃掉 130pt），
// 省出的高度让连播清单前 2 条完整落在首屏内。
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
	return kSectionHeaderHeight;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section
{
	return 2.0;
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

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 0) {
		static NSString *cid = @"MHWeatherRow";
		UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
		if (cell == nil) {
			cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
				reuseIdentifier:cid];
			[MHStyle applyDarkThemeToCell:cell];
			cell.selectionStyle = UITableViewCellSelectionStyleNone;
			cell.textLabel.font = MHFontBold(15.0);
			cell.detailTextLabel.font = MHFontRegular(12.5);
			cell.detailTextLabel.numberOfLines = 2;
			cell.detailTextLabel.lineBreakMode = NSLineBreakByWordWrapping;
		}
		MHBriefing *b = [MHDataStore shared].briefing;
		if (b != nil) {
			// 降水概率并入首行：深圳 · 12.9° 晴 · 降水 0%
			cell.textLabel.text = [NSString stringWithFormat:@"%@ · %.1f° %@ · 降水 %ld%%",
				b.weatherCity.length ? b.weatherCity : @"深圳", b.temperatureC,
				b.weatherText.length ? b.weatherText : @"",
				(long)b.precipitationProbability];
			cell.detailTextLabel.text = b.weatherAdvice.length > 0
				? [NSString stringWithFormat:@"%.0f~%.0f°C · %@",
					b.temperatureMinC, b.temperatureMaxC, b.weatherAdvice]
				: [NSString stringWithFormat:@"%.0f~%.0f°C",
					b.temperatureMinC, b.temperatureMaxC];
		} else {
			cell.textLabel.text = @"天气加载中…";
			cell.detailTextLabel.text = @"";
		}
		return cell;
	}

	if (indexPath.section == 1) {
		static NSString *pid = @"MHPlayerRow";
		MHPlayerCell *cell = (MHPlayerCell *)[tableView dequeueReusableCellWithIdentifier:pid];
		if (cell == nil) {
			cell = [[MHPlayerCell alloc] initWithStyle:UITableViewCellStyleDefault
				reuseIdentifier:pid];
			[cell.prevButton addTarget:self action:@selector(onPrev)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.rewindButton addTarget:self action:@selector(onRewind)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.playButton addTarget:self action:@selector(onPlayPause)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.forwardButton addTarget:self action:@selector(onForward)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.nextButton addTarget:self action:@selector(onNext)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.rateButton addTarget:self action:@selector(onRate)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.progress addTarget:self action:@selector(onSeek)
				forControlEvents:UIControlEventTouchUpInside];
		}
		self.playerCell = cell;
		[self refreshPlayerLabels];
		return cell;
	}

	static NSString *cid = @"MHQueueRow";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle
			reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];
		cell.textLabel.font = MHFontBold(15.5);
		cell.detailTextLabel.font = MHFontRegular(12.5);
		cell.accessoryType = UITableViewCellAccessoryNone;
	}
	if (indexPath.row < 0 || indexPath.row >= (NSInteger)[_items count])
		return cell;

	MHQueueItem *it = _items[indexPath.row];
	cell.textLabel.text = it.title;

	MHDataStore *store = [MHDataStore shared];
	NSString *subText = it.latestTitle;
	NSInteger durSec = it.durationSec;
	if (![it isBriefing]) {
		NSString *sid = [it.sourceId hasPrefix:@"feed:"] ? [it.sourceId substringFromIndex:5] : it.sourceId;
		MHFeedEpisode *ep = [store latestEpisodeForSourceId:sid];
		if (ep) {
			subText = ep.title;
			durSec = (NSInteger)ep.durationSec;
		}
	}
	cell.detailTextLabel.text = subText ?: @"";
	cell.detailTextLabel.lineBreakMode = NSLineBreakByTruncatingTail;

	// 右侧时长：原生 accessoryView（灰字）
	UILabel *dur = (UILabel *)[cell.accessoryView viewWithTag:77];
	if (dur == nil) {
		dur = [[UILabel alloc] initWithFrame:CGRectMake(0, 0, 52, 18)];
		dur.tag = 77;
		dur.font = MHFontRegular(13.0);
		dur.textColor = MHColorTextMuted;
		dur.backgroundColor = [UIColor clearColor];
		dur.textAlignment = NSTextAlignmentRight;
		cell.accessoryView = dur;
	}
	dur.text = (durSec > 0) ? MHDurationString(durSec) : @"--:--";

	BOOL isCurrent = ([[MHAudioPlayer shared] queueActive] &&
		[[MHAudioPlayer shared] currentIndex] == (NSInteger)indexPath.row);
	cell.textLabel.textColor = isCurrent ? MHColorAccent : MHColorTextTitle;
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:YES];
	if (indexPath.section != 2)
		return;
	NSArray *tracks = [_resolvedTracks count] > 0 ? _resolvedTracks
		: [[MHDataStore shared] buildAudioQueueAlarm:NO];
	if (indexPath.row >= (NSInteger)[tracks count]) {
		[MHToast show:@"该源暂无最新一期"];
		return;
	}
	[[MHAudioPlayer shared] playQueue:tracks startIndex:indexPath.row fadeIn:NO];
	[self onPlayerUpdate];
}

#pragma mark - 动作

- (void)openQueueEditor
{
	MHQueueEditorViewController *vc = [[MHQueueEditorViewController alloc] initWithAlarmMode:NO];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)pullToRefresh
{
	if (_refreshing) {
		if (_refreshControl.refreshing)
			[_refreshControl endRefreshing];
		return;
	}
	[self refreshAll];
}

- (void)refreshAll
{
	if (_refreshing)
		return;
	_refreshing = YES;
	UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc]
		initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	[sp startAnimating];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:sp];

	MHDataStore *store = [MHDataStore shared];
	__block int pending = 3;
	__block NSString *errMsg = nil;
	__weak BriefingViewController *weakSelf = self;
	void (^done)(void) = ^{
		pending--;
		if (pending > 0) return;
		BriefingViewController *ss = weakSelf;
		if (ss == nil) return;
		ss->_refreshing = NO;
		ss.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
			style:UIBarButtonItemStyleBordered target:ss action:@selector(refreshAll)];
		[ss onStoreUpdate:nil];
		NSString *hm = MHClockString([NSDate date]);
		NSString *rcTitle = errMsg ? @"刷新失败，下拉重试" :
			[NSString stringWithFormat:@"更新于 %@", hm];
		[MHStyle updateRefreshControl:ss.refreshControl title:rcTitle];
		if (ss.refreshControl.refreshing)
			[ss.refreshControl endRefreshing];
		[MHToast show:(errMsg ? [NSString stringWithFormat:@"刷新失败：%@", errMsg]
			: [NSString stringWithFormat:@"已更新 · %@", hm])];
	};
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome outcome, NSError *e, MHBriefing *bb) {
		if (e) errMsg = [MHAPI messageForError:e];
		done();
	}];
	[store refreshFeedsForce:YES completion:^(NSError *e) {
		if (e && errMsg == nil) errMsg = [MHAPI messageForError:e];
		done();
	}];
	[store refreshSettingsWithCompletion:^(NSError *e) { done(); }];
}

- (void)onPlayPause
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (!p.queueActive || [p queue].count == 0) {
		NSArray *tracks = [_resolvedTracks count] > 0 ? _resolvedTracks
			: [[MHDataStore shared] buildAudioQueueAlarm:NO];
		if ([tracks count] == 0) {
			[MHToast show:@"暂无可播报内容"];
			return;
		}
		[p playQueue:tracks startIndex:0 fadeIn:NO];
		[self onPlayerUpdate];
		return;
	}
	if (p.state == MHAudioPlayerStatePlaying)
		[p pause];
	else
		[p play];
	[self refreshPlayerLabels];
}

- (void)onPrev { [[MHAudioPlayer shared] previousTrack]; [self refreshPlayerLabels]; }
- (void)onNext { [[MHAudioPlayer shared] nextTrack]; [self refreshPlayerLabels]; }

- (void)onRewind
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.duration > 0) {
		[p seekToTime:MAX(0.0, p.currentTime - 15.0)];
		[self refreshPlayerLabels];
	}
}

- (void)onForward
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.duration > 0) {
		[p seekToTime:MIN(MAX(0.0, p.duration - 0.05), p.currentTime + 30.0)];
		[self refreshPlayerLabels];
	}
}

- (void)onRate
{
	[[MHAudioPlayer shared] nextRate];
	[self refreshPlayerLabels];
}

- (void)onSeek
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.duration > 0)
		[p seekToTime:self.playerCell.progress.value * p.duration];
}

@end
