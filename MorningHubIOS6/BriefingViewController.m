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

// Tab 1｜播报：多源连续播报中心。
// 结构（320x480，可用高度 367）：
//   天气条 y=8 h=42
//   C 位播放器卡 y=58 h=132
//   多源连播列表 y=198 → 底栏（rowHeight 56）
@interface BriefingViewController () <UITableViewDataSource, UITableViewDelegate>

@property (nonatomic, strong) UILabel *weatherLeft;
@property (nonatomic, strong) UILabel *weatherRight;

@property (nonatomic, strong) UILabel *trackTitle;
@property (nonatomic, strong) UILabel *trackIndex;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UISlider *progress;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *offlineLabel;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) NSArray *items;     // MHQueueItem（已启用）
@property (nonatomic, strong) NSArray *resolvedTracks;  // MHAudioTrack（已解析时长/本地路径）
@property (nonatomic, strong) NSTimer *ticker;
@property (nonatomic, assign) BOOL refreshing;

@end

@implementation BriefingViewController

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.title = @"播报";
	self.view.backgroundColor = MHColorPageDark;
	[self buildHeader];
	[self buildPlayerCard];
	[self buildTable];

	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"顺序"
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

- (UIBarButtonItem *)navButton:(NSString *)title action:(SEL)action
{
	UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
	b.frame = CGRectMake(0, 0, 52, 30);
	[b setTitle:title forState:UIControlStateNormal];
	[b setTitleColor:MHColorNavButtonText forState:UIControlStateNormal];
	b.titleLabel.font = MHFontBold(13.0);
	[b setBackgroundImage:[MHStyle navButtonImageWithSize:b.bounds.size pressed:NO]
		forState:UIControlStateNormal];
	[b setBackgroundImage:[MHStyle navButtonImageWithSize:b.bounds.size pressed:YES]
		forState:UIControlStateHighlighted];
	[b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	return [[UIBarButtonItem alloc] initWithCustomView:b];
}

#pragma mark - Header

- (void)buildHeader
{
	CGFloat w = self.view.bounds.size.width;
	UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0, 8, w, 42)];
	strip.backgroundColor = MHColorCardDark;
	strip.opaque = YES;
	strip.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:strip];

	self.weatherLeft = [[UILabel alloc] initWithFrame:CGRectMake(14, 0, w - 152, 42)];
	self.weatherLeft.font = MHFontMedium(14.0);
	self.weatherLeft.textColor = MHColorTextTitle;
	self.weatherLeft.backgroundColor = MHColorCardDark;
	self.weatherLeft.opaque = YES;
	self.weatherLeft.text = @"深圳 · --° 加载中";
	[strip addSubview:self.weatherLeft];

	self.weatherRight = [[UILabel alloc] initWithFrame:CGRectMake(w - 134, 0, 124, 42)];
	self.weatherRight.font = MHFontRegular(12.0);
	self.weatherRight.textColor = MHColorTextMuted;
	self.weatherRight.backgroundColor = MHColorCardDark;
	self.weatherRight.opaque = YES;
	self.weatherRight.textAlignment = NSTextAlignmentRight;
	self.weatherRight.text = @"--~--° · 降水 --%";
	[strip addSubview:self.weatherRight];
}

#pragma mark - Player card

- (void)buildPlayerCard
{
	CGFloat w = self.view.bounds.size.width;
	UIView *card = [[UIView alloc] initWithFrame:CGRectMake(0, 58, w, 132)];
	card.backgroundColor = MHColorCardDark;
	card.opaque = YES;
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:card];

	self.trackTitle = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, w - 110, 22)];
	self.trackTitle.font = MHFontBold(16.5);
	self.trackTitle.textColor = MHColorTextTitle;
	self.trackTitle.backgroundColor = MHColorCardDark;
	self.trackTitle.opaque = YES;
	self.trackTitle.text = @"每日科技早报";
	[card addSubview:self.trackTitle];

	self.trackIndex = [[UILabel alloc] initWithFrame:CGRectMake(w - 92, 10, 78, 22)];
	self.trackIndex.font = MHFontRegular(12.0);
	self.trackIndex.textColor = MHColorTextMuted;
	self.trackIndex.backgroundColor = MHColorCardDark;
	self.trackIndex.opaque = YES;
	self.trackIndex.textAlignment = NSTextAlignmentRight;
	self.trackIndex.text = @"0/0 · 1.0x";
	[card addSubview:self.trackIndex];

	// 控制行：上一首 / 播放 / 下一首
	self.prevButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.prevButton.frame = CGRectMake(18, 44, 40, 40);
	[self.prevButton setImage:[MHStyle playIconWithSize:CGSizeMake(18, 18) color:MHColorTextBody]
		forState:UIControlStateNormal];
	self.prevButton.transform = CGAffineTransformMakeScale(-1, 1); // 复用播放三角做「上一首」
	[self.prevButton addTarget:self action:@selector(onPrev) forControlEvents:UIControlEventTouchUpInside];
	[card addSubview:self.prevButton];

	self.playButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.playButton.frame = CGRectMake(64, 38, 50, 50);
	[self.playButton setBackgroundImage:[MHStyle circleButtonImageWithSize:50
		topColor:MHColorBlueLight bottomColor:MHColorBlueDark] forState:UIControlStateNormal];
	[self.playButton setImage:[MHStyle playIconWithSize:CGSizeMake(20, 20)
		color:[UIColor whiteColor]] forState:UIControlStateNormal];
	[self.playButton addTarget:self action:@selector(onPlayPause) forControlEvents:UIControlEventTouchUpInside];
	[card addSubview:self.playButton];

	self.nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.nextButton.frame = CGRectMake(120, 44, 40, 40);
	[self.nextButton setImage:[MHStyle playIconWithSize:CGSizeMake(18, 18) color:MHColorTextBody]
		forState:UIControlStateNormal];
	[self.nextButton addTarget:self action:@selector(onNext) forControlEvents:UIControlEventTouchUpInside];
	[card addSubview:self.nextButton];

	self.progress = [[UISlider alloc] initWithFrame:CGRectMake(168, 44, w - 168 - 14, 20)];
	self.progress.minimumValue = 0;
	self.progress.maximumValue = 1;
	self.progress.value = 0;
	self.progress.maximumTrackTintColor = MHColorBorderStrong;
	self.progress.minimumTrackTintColor = MHColorAccent;
	[self.progress addTarget:self action:@selector(onSeek) forControlEvents:UIControlEventTouchUpInside];
	[card addSubview:self.progress];

	self.timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(w - 148, 68, 134, 18)];
	self.timeLabel.font = MHFontMonoBold(11.5);
	self.timeLabel.textColor = MHColorTextMuted;
	self.timeLabel.backgroundColor = MHColorCardDark;
	self.timeLabel.opaque = YES;
	self.timeLabel.textAlignment = NSTextAlignmentRight;
	self.timeLabel.text = @"0:00 / 0:00";
	[card addSubview:self.timeLabel];

	self.offlineLabel = [[UILabel alloc] initWithFrame:CGRectMake(14, 104, w - 28, 18)];
	self.offlineLabel.font = MHFontRegular(11.5);
	self.offlineLabel.textColor = MHColorGreenLight;
	self.offlineLabel.backgroundColor = MHColorCardDark;
	self.offlineLabel.opaque = YES;
	self.offlineLabel.text = @"● 就绪";
	[card addSubview:self.offlineLabel];
}

#pragma mark - List

- (void)buildTable
{
	CGFloat w = self.view.bounds.size.width;
	CGFloat top = 198;
	// 注意：VC 的 view 已经不含 TabBar（UITabBarController 会把内容区截到 TabBar 之上），
	// 这里**不能再减 49**，否则列表底边会离 TabBar 多出一条黑带。
	CGFloat h = self.view.bounds.size.height - top;
	self.tableView = [[UITableView alloc] initWithFrame:CGRectMake(0, top, w, h)
		style:UITableViewStylePlain];
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	self.tableView.rowHeight = 56;
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[MHStyle applyDarkThemeToTableView:self.tableView grouped:NO];
	[self.view addSubview:self.tableView];
}

// 转屏/尺寸变化后用真实 bounds 重排：列表撑满 y=198 到 view 底边。
- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	CGRect b = self.view.bounds;
	self.tableView.frame = CGRectMake(0, 198, b.size.width, b.size.height - 198);
}

- (void)viewWillAppear:(BOOL)animated
{
	[super viewWillAppear:animated];
	[self onStoreUpdate];
}

- (void)onStoreUpdate
{
	MHDataStore *store = [MHDataStore shared];

	// 天气条
	MHBriefing *b = store.briefing;
	if (b) {
		self.weatherLeft.text = [NSString stringWithFormat:@"%@ · %.1f° %@",
			b.weatherCity.length ? b.weatherCity : @"深圳", b.temperatureC,
			b.weatherText.length ? b.weatherText : @""];
		self.weatherRight.text = [NSString stringWithFormat:@"%.0f~%.0f° · 降水 %ld%%",
			b.temperatureMinC, b.temperatureMaxC, (long)b.precipitationProbability];
	}

	self.items = [[MHPlaylistStore shared] enabledItemsAlarm:NO];
	// 统一解析：把「已启用源」解析成带真实时长的轨道列表，供区头总时长 / 轨次 / 起播复用。
	self.resolvedTracks = [store buildAudioQueueAlarm:NO];
	[self.tableView reloadData];
	[self refreshPlayerLabels];
}

- (void)refreshPlayerLabels
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	NSInteger total = (NSInteger)[p queue].count;
	NSInteger idx = p.currentIndex;
	if (p.queueActive && total > 0) {
		self.trackTitle.text = [p currentTrack].title ?: @"播报";
		self.trackIndex.text = [NSString stringWithFormat:@"%ld/%ld · %@",
			(long)(idx + 1), (long)total, [p rateLabel]];
	} else {
		MHBriefing *b = [MHDataStore shared].briefing;
		self.trackTitle.text = (b && [b.date length] > 0) ?
			[NSString stringWithFormat:@"每日科技早报 · %@", b.date] : @"每日科技早报";
		NSInteger total = (NSInteger)[_resolvedTracks count];
		if (total <= 0) total = (NSInteger)[_items count];
		if (total <= 0) total = 1;
		self.trackIndex.text = [NSString stringWithFormat:@"1/%ld · %@", (long)total, [p rateLabel]];
	}
	if (p.duration > 0) {
		NSInteger cur = (NSInteger)p.currentTime;
		NSInteger dur = (NSInteger)p.duration;
		self.timeLabel.text = [NSString stringWithFormat:@"%ld:%02ld / %ld:%02ld",
			(long)(cur / 60), (long)(cur % 60), (long)(dur / 60), (long)(dur % 60)];
		self.progress.value = (float)(p.currentTime / p.duration);
	} else {
		self.progress.value = 0;
		// 未播放时用早报元信息里的总时长填上，避免显示 0:00 / 0:00。
		MHBriefing *b = [MHDataStore shared].briefing;
		NSInteger dur = (NSInteger)(b.audio ? b.audio.durationSec : 0);
		if (dur > 0)
			self.timeLabel.text = [NSString stringWithFormat:@"0:00 / %ld:%02ld",
				(long)(dur / 60), (long)(dur % 60)];
		else
			self.timeLabel.text = @"0:00 / 0:00";
	}
	// 更新真实离线状态，避免永远停在静态「● 就绪」。
	NSInteger readyCount = 0;
	for (MHAudioTrack *t in _resolvedTracks) {
		if ([t.localPath length] > 0)
			readyCount++;
	}
	NSInteger trackTotal = (NSInteger)[_resolvedTracks count];
	if (trackTotal == 0) {
		self.offlineLabel.text = @"● 暂无可播报内容";
		self.offlineLabel.textColor = MHColorTextMuted;
	} else if (readyCount == trackTotal) {
		self.offlineLabel.text = [NSString stringWithFormat:@"● %ld/%ld 项音频已离线",
			(long)readyCount, (long)trackTotal];
		self.offlineLabel.textColor = MHColorGreenLight;
	} else {
		self.offlineLabel.text = [NSString stringWithFormat:@"● %ld/%ld 项已离线（点播放自动缓存）",
			(long)readyCount, (long)trackTotal];
		self.offlineLabel.textColor = MHColorTextMuted;
	}
	BOOL playing = (p.state == MHAudioPlayerStatePlaying);
	[self.playButton setImage:(playing
		? [MHStyle pauseIconWithSize:CGSizeMake(20, 20) color:[UIColor whiteColor]]
		: [MHStyle playIconWithSize:CGSizeMake(20, 20) color:[UIColor whiteColor]])
		forState:UIControlStateNormal];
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

#pragma mark - Actions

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
	// 右上角换成转圈指示器，结束后恢复。
	UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc]
		initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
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
		// 从第一项起播整条队列（优先用已解析的完整队列）。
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
		[p seekToTime:self.progress.value * p.duration];
}

#pragma mark - UITableView

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section
{
	return [_items count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section
{
	return 30;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section
{
	CGFloat w = tableView.bounds.size.width;
	UIView *h = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 30)];
	h.backgroundColor = MHColorPageDark;
	h.opaque = YES;
	UILabel *l = [[UILabel alloc] initWithFrame:CGRectMake(14, 6, w - 28, 18)];
	NSInteger totalDur = 0;
	for (MHAudioTrack *t in _resolvedTracks)
		totalDur += t.durationSec;
	NSInteger count = (NSInteger)[_resolvedTracks count];
	if (count <= 0) count = (NSInteger)[_items count];
	l.text = [NSString stringWithFormat:@"连播清单 · 已启用 %ld 项 · 预计 %ld:%02ld",
		(long)count, (long)(totalDur / 60), (long)(totalDur % 60)];
	l.font = MHFontBold(12.0);
	l.textColor = MHColorTextMuted;
	l.backgroundColor = MHColorPageDark;
	l.opaque = YES;
	[h addSubview:l];
	return h;
}

static NSString *MHDurationLine(NSInteger sec)
{
	if (sec <= 0)
		return @"--:--";
	return [NSString stringWithFormat:@"%ld:%02ld", (long)(sec / 60), (long)(sec % 60)];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath
{
	static NSString *cid = @"MHQueueRow";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cid];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cid];
		[MHStyle applyDarkThemeToCell:cell];

		UILabel *num = [[UILabel alloc] initWithFrame:CGRectMake(12, 19, 20, 18)];
		num.tag = 10;
		num.font = MHFontMonoBold(12.0);
		num.textColor = MHColorTextMuted;
		num.backgroundColor = MHColorCardDark;
		num.opaque = YES;
		[cell.contentView addSubview:num];

		UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(36, 9, 180, 20)];
		name.tag = 11;
		name.font = MHFontBold(15.5);
		name.textColor = MHColorTextTitle;
		name.backgroundColor = MHColorCardDark;
		name.opaque = YES;
		[cell.contentView addSubview:name];

		UILabel *sub = [[UILabel alloc] initWithFrame:CGRectMake(36, 30, 210, 18)];
		sub.tag = 12;
		sub.font = MHFontRegular(12.5);
		sub.textColor = MHColorTextMuted;
		sub.backgroundColor = MHColorCardDark;
		sub.opaque = YES;
		[cell.contentView addSubview:sub];

		UILabel *dur = [[UILabel alloc] initWithFrame:CGRectMake(tableView.bounds.size.width - 74, 19, 62, 18)];
		dur.tag = 13;
		dur.font = MHFontMonoBold(11.5);
		dur.textColor = MHColorTextMuted;
		dur.backgroundColor = MHColorCardDark;
		dur.opaque = YES;
		dur.textAlignment = NSTextAlignmentRight;
		dur.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[cell.contentView addSubview:dur];
	}

	if (indexPath.row < 0 || indexPath.row >= (NSInteger)[_items count])
		return cell;
	MHQueueItem *it = _items[indexPath.row];
	UILabel *num = (UILabel *)[cell.contentView viewWithTag:10];
	UILabel *name = (UILabel *)[cell.contentView viewWithTag:11];
	UILabel *sub = (UILabel *)[cell.contentView viewWithTag:12];
	UILabel *dur = (UILabel *)[cell.contentView viewWithTag:13];

	num.text = [NSString stringWithFormat:@"%ld", (long)(indexPath.row + 1)];
	name.text = it.title;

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
	sub.text = subText ?: @"";
	dur.text = MHDurationLine(durSec);

	BOOL isCurrent = ([[MHAudioPlayer shared] queueActive] &&
		[[MHAudioPlayer shared] currentIndex] == (NSInteger)indexPath.row);
	num.textColor = isCurrent ? MHColorAccent : MHColorTextMuted;
	name.textColor = isCurrent ? MHColorAccent : MHColorTextTitle;

	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath
{
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	NSArray *tracks = [_resolvedTracks count] > 0 ? _resolvedTracks
		: [[MHDataStore shared] buildAudioQueueAlarm:NO];
	if (indexPath.row >= (NSInteger)[tracks count]) {
		[MHToast show:@"该源暂无最新一期"];
		return;
	}
	[[MHAudioPlayer shared] playQueue:tracks startIndex:indexPath.row fadeIn:NO];
	[self onPlayerUpdate];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[_ticker invalidate];
}

@end
