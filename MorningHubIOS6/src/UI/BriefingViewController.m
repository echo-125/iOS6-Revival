#import "BriefingViewController.h"

#import "MHDataStore.h"
#import "MHAPI.h"
#import "MHPlaylistStore.h"
#import "MHAudioPlayer.h"
#import "MHAudioCache.h"
#import "MHFeedCache.h"
#import "MHStyle.h"
#import "MHToast.h"
#import "MHQueueEditorViewController.h"
#import "MHLog.h"

// Tab 1｜播报（v1.1 原生 iOS 6 重构）
//
// 设计目标：轻量、响应迅速、像系统自带 App。
//   * 整页只有一个原生 UITableView（Grouped）+ 一个原生 UISlider；
//   * 天气 / 连播清单都是系统原生 cell（Subtitle / Value1），不拼 label；
//   * 播放器卡仍是一个 cell，但内部全部使用系统控件（UISlider / UIButton）；
//   * 不再烘焙任何卡片底图、不再画自定义分割线。

static const CGFloat kPlayerRowHeight = 118.0;

#pragma mark - 播放器 cell（原生控件组合）

@interface MHPlayerCell : UITableViewCell
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UISlider *progress;
@property (nonatomic, strong) UILabel *timeLabel;
@end

@implementation MHPlayerCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier
{
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.selectionStyle = UITableViewCellSelectionStyleNone;
		self.backgroundColor = MHColorCardDark;
		self.contentView.backgroundColor = MHColorCardDark;

		CGFloat w = 320.0;

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(15, 10, w - 110, 22)];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.adjustsFontSizeToFitWidth = YES;
		_titleLabel.minimumScaleFactor = 0.8;
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_titleLabel];

		_indexLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 90, 10, 76, 22)];
		_indexLabel.font = MHFontRegular(13.0);
		_indexLabel.textColor = MHColorTextMuted;
		_indexLabel.textAlignment = NSTextAlignmentRight;
		_indexLabel.backgroundColor = MHColorCardDark;
		_indexLabel.opaque = YES;
		_indexLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self.contentView addSubview:_indexLabel];

		// 上一首 / 播放 / 下一首：系统按钮 + CoreGraphics 缓存的播放三角
		_prevButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_prevButton.frame = CGRectMake(12, 42, 40, 40);
		[_prevButton setImage:[MHStyle playIconWithSize:CGSizeMake(16, 16) color:MHColorTextBody]
			forState:UIControlStateNormal];
		_prevButton.transform = CGAffineTransformMakeScale(-1, 1);
		[self.contentView addSubview:_prevButton];

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(56, 36, 52, 52);
		[_playButton setBackgroundImage:[MHStyle circleButtonImageWithSize:52
			topColor:MHColorHex(0x4DA2FF) bottomColor:MHColorHex(0x0072EC)]
			forState:UIControlStateNormal];
		[_playButton setImage:[MHStyle playIconWithSize:CGSizeMake(20, 20)
			color:[UIColor whiteColor]] forState:UIControlStateNormal];
		[self.contentView addSubview:_playButton];

		_nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_nextButton.frame = CGRectMake(112, 42, 40, 40);
		[_nextButton setImage:[MHStyle playIconWithSize:CGSizeMake(16, 16) color:MHColorTextBody]
			forState:UIControlStateNormal];
		[self.contentView addSubview:_nextButton];

		// 原生 UISlider
		_progress = [[UISlider alloc] initWithFrame:CGRectMake(160, 46, w - 160 - 14, 22)];
		_progress.minimumValue = 0;
		_progress.maximumValue = 1;
		_progress.value = 0;
		_progress.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_progress];

		_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 150, 72, 136, 18)];
		_timeLabel.font = MHFontRegular(12.0);
		_timeLabel.textColor = MHColorTextMuted;
		_timeLabel.textAlignment = NSTextAlignmentRight;
		_timeLabel.backgroundColor = MHColorCardDark;
		_timeLabel.opaque = YES;
		_timeLabel.text = @"0:00 / 0:00";
		_timeLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self.contentView addSubview:_timeLabel];
	}
	return self;
}

@end

#pragma mark - 主控制器

@interface BriefingViewController () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) MHPlayerCell *playerCell;
@property (nonatomic, strong) NSArray *items;            // MHQueueItem（已启用）
@property (nonatomic, strong) NSArray *resolvedTracks;   // MHAudioTrack
@property (nonatomic, strong) NSTimer *ticker;
@property (nonatomic, assign) BOOL refreshing;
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

	// 原生导航栏按钮（系统蓝灰胶囊）
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"队列"
		style:UIBarButtonItemStyleBordered target:self action:@selector(openQueueEditor)];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"刷新"
		style:UIBarButtonItemStyleBordered target:self action:@selector(refreshAll)];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate)
		name:MHBriefingDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate)
		name:MHFeedsDidUpdateNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onStoreUpdate)
		name:MHPlaylistDidChangeNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onPlayerUpdate)
		name:MHAudioPlayerStateChangedNotification object:nil];
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self onStoreUpdate];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[_ticker invalidate];
}

#pragma mark - 数据

- (void)onStoreUpdate
{
	MHDataStore *store = [MHDataStore shared];
	self.items = [[MHPlaylistStore shared] enabledItemsAlarm:NO];
	self.resolvedTracks = [store buildAudioQueueAlarm:NO];
	[self.tableView reloadData];
	[self refreshPlayerLabels];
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
		cell.indexLabel.text = [NSString stringWithFormat:@"%ld/%ld · %@",
			(long)(idx + 1), (long)total, [p rateLabel]];
	} else {
		MHBriefing *b = [MHDataStore shared].briefing;
		cell.titleLabel.text = (b && [b.date length] > 0) ?
			[NSString stringWithFormat:@"每日科技早报 · %@", b.date] : @"每日科技早报";
		NSInteger n = (NSInteger)[_resolvedTracks count];
		if (n <= 0) n = (NSInteger)[_items count];
		if (n <= 0) n = 1;
		cell.indexLabel.text = [NSString stringWithFormat:@"1/%ld · %@", (long)n, [p rateLabel]];
	}

	if (p.duration > 0) {
		NSInteger cur = (NSInteger)p.currentTime;
		NSInteger dur = (NSInteger)p.duration;
		cell.timeLabel.text = [NSString stringWithFormat:@"%ld:%02ld / %ld:%02ld",
			(long)(cur / 60), (long)(cur % 60), (long)(dur / 60), (long)(dur % 60)];
		cell.progress.value = (float)(p.currentTime / p.duration);
	} else {
		cell.progress.value = 0;
		MHBriefing *b = [MHDataStore shared].briefing;
		NSInteger dur = (NSInteger)(b.audio ? b.audio.durationSec : 0);
		cell.timeLabel.text = dur > 0 ?
			[NSString stringWithFormat:@"0:00 / %ld:%02ld", (long)(dur / 60), (long)(dur % 60)]
			: @"0:00 / 0:00";
	}

	BOOL playing = (p.state == MHAudioPlayerStatePlaying);
	[cell.playButton setImage:(playing
		? [MHStyle pauseIconWithSize:CGSizeMake(20, 20) color:[UIColor whiteColor]]
		: [MHStyle playIconWithSize:CGSizeMake(20, 20) color:[UIColor whiteColor]])
		forState:UIControlStateNormal];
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
		return [NSString stringWithFormat:@"● %ld/%ld 项音频已离线", (long)readyCount, (long)total];
	return [NSString stringWithFormat:@"● %ld/%ld 项已离线（点播放自动缓存）",
		(long)readyCount, (long)total];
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
	if (section == 1)
		return @"正在播放";
	if (section == 2) {
		NSInteger totalDur = 0;
		for (MHAudioTrack *t in _resolvedTracks)
			totalDur += t.durationSec;
		NSInteger count = (NSInteger)[_resolvedTracks count];
		if (count <= 0) count = (NSInteger)[_items count];
		return [NSString stringWithFormat:@"连播清单 · 已启用 %ld 项 · 预计 %ld:%02ld",
			(long)count, (long)(totalDur / 60), (long)(totalDur % 60)];
	}
	return nil;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section
{
	if (section == 0)
		return [[MHDataStore shared].briefing precipitationLine];
	if (section == 1)
		return [self offlineSummary];
	return nil;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath
{
	if (indexPath.section == 1)
		return kPlayerRowHeight;
	return 46.0;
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
		}
		MHBriefing *b = [MHDataStore shared].briefing;
		if (b != nil) {
			cell.textLabel.text = [NSString stringWithFormat:@"%@ · %.1f° %@",
				b.weatherCity.length ? b.weatherCity : @"深圳", b.temperatureC,
				b.weatherText.length ? b.weatherText : @""];
			// 降水概率放在 section footer（precipitationLine），这里只放温度区间 + 穿衣建议，
			// 避免两行都重复「降水」。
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
			[cell.playButton addTarget:self action:@selector(onPlayPause)
				forControlEvents:UIControlEventTouchUpInside];
			[cell.nextButton addTarget:self action:@selector(onNext)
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
	dur.text = (durSec > 0) ? [NSString stringWithFormat:@"%ld:%02ld",
		(long)(durSec / 60), (long)(durSec % 60)] : @"--:--";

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
		[ss onStoreUpdate];
		[MHToast show:(errMsg ? [NSString stringWithFormat:@"刷新失败：%@", errMsg] : @"已更新")];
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

- (void)onSeek
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (p.duration > 0)
		[p seekToTime:self.playerCell.progress.value * p.duration];
}

@end
