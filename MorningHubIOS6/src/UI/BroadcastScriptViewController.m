#import "BroadcastScriptViewController.h"

#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"
#import "MHStyle.h"
#import "MHToast.h"

static const CGFloat kScriptHMargin = 16.0;      // 左右内边距
static const CGFloat kMiniBarHeight = 48.0;
static const CGFloat kProgressBarHeight = 2.0;

#pragma mark - 章节眉标识别

// 后端播报稿是四段结构，但没有任何显式标记。这里按内容特征识别：
//   第 1 段以「早安」开头          → 今日天气
//   第 2 段含「重点 / 快速浏览」   → 重点速览
//   最后一段含「明天见 / 关键词」  → 结语
//   其余中间段                    → 逐条详述
// 识别不出来的段不配眉标，绝不硬贴一个错的。
static NSString *MHSectionTitleForParagraph(NSString *text, NSInteger index, NSInteger total)
{
	if ([text length] == 0)
		return nil;

	if (index == 0 &&
		([text hasPrefix:@"早安"] || [text hasPrefix:@"早上好"] ||
		 [text rangeOfString:@"今天是"].location != NSNotFound))
		return @"今日天气";

	if ([text rangeOfString:@"快速浏览"].location != NSNotFound ||
		[text rangeOfString:@"几条重点"].location != NSNotFound ||
		[text rangeOfString:@"重点速览"].location != NSNotFound)
		return @"重点速览";

	if (total > 2 && index == total - 1 &&
		([text rangeOfString:@"明天见"].location != NSNotFound ||
		 [text rangeOfString:@"关键词"].location != NSNotFound ||
		 [text rangeOfString:@"我们明天"].location != NSNotFound))
		return @"结语";

	// 中间段：内容量足够长才配「逐条详述」，短句不配。
	if (total > 2 && index > 0 && index < total - 1 && [text length] > 60)
		return @"逐条详述";

	return nil;
}

#pragma mark - 迷你播放条

@interface MHMiniPlayerBar : UIView

@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIImageView *progressTrack;
@property (nonatomic, strong) UIImageView *progressFill;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIButton *rateButton;

- (void)updateState:(MHAudioPlayerState)state
        currentTime:(NSTimeInterval)currentTime
           duration:(NSTimeInterval)duration
       metaDuration:(NSTimeInterval)metaDuration
               rate:(NSString *)rateLabel;

@end

@implementation MHMiniPlayerBar

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = MHColorHex(0xF7F7F9);

		CGFloat w = frame.size.width;
		CGFloat h = frame.size.height;

		// 顶部 2pt 进度条：底槽 + 填色（都烘焙成圆角图，不做 runtime 裁剪）。
		_progressTrack = [[UIImageView alloc] initWithFrame:
			CGRectMake(0, 0, w, kProgressBarHeight)];
		_progressTrack.image = [MHStyle progressTrackWithSize:
			CGSizeMake(w, kProgressBarHeight) color:MHColorMiniBarTrack];
		_progressTrack.opaque = YES;
		_progressTrack.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_progressTrack];

		_progressFill = [[UIImageView alloc] initWithFrame:
			CGRectMake(0, 0, 0, kProgressBarHeight)];
		_progressFill.opaque = YES;
		[self addSubview:_progressFill];

		// 左：播放 / 暂停圆钮（30pt，深色条上够用且不抢戏）
		CGFloat btnSize = 30.0;
		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(14, kProgressBarHeight + (h - kProgressBarHeight - btnSize) / 2.0,
			btnSize, btnSize);
		[_playButton setBackgroundImage:
			[MHStyle circleButtonImageWithSize:btnSize
				topColor:MHColorBlueLight bottomColor:MHColorBlue]
			forState:UIControlStateNormal];
		[_playButton setImage:[MHStyle playIconWithSize:CGSizeMake(13, 13)
			color:[UIColor whiteColor]] forState:UIControlStateNormal];
		[self addSubview:_playButton];

		// 右：倍速胶囊
		CGFloat rateW = 44, rateH = 22;
		_rateButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_rateButton.frame = CGRectMake(w - 14 - rateW,
			kProgressBarHeight + (h - kProgressBarHeight - rateH) / 2.0, rateW, rateH);
		[_rateButton setTitle:@"1.0x" forState:UIControlStateNormal];
		[_rateButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		_rateButton.titleLabel.font = MHFontBold(11.0);
		[_rateButton setBackgroundImage:
			[MHStyle roundedImageWithSize:CGSizeMake(rateW, rateH) radius:rateH / 2.0
				fill:MHColorHex(0xE5E5EA) border:MHColorHex(0xC8C7CC) borderWidth:1]
			forState:UIControlStateNormal];
		_rateButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_rateButton];

		// 中：0:21 / 2:32
		CGFloat timeX = 14 + btnSize + 12.0;
		CGFloat timeW = w - timeX - 14 - rateW - 10;
		_timeLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(timeX, kProgressBarHeight,
				timeW, h - kProgressBarHeight)];
		_timeLabel.font = MHFontMonoBold(12.0);
		_timeLabel.textColor = MHColorTextMuted;
		_timeLabel.textAlignment = NSTextAlignmentCenter;
		_timeLabel.text = @"0:00 / —:—";
		_timeLabel.backgroundColor = [UIColor clearColor];
		_timeLabel.opaque = NO;
		_timeLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_timeLabel];
	}
	return self;
}

- (void)updateState:(MHAudioPlayerState)state
        currentTime:(NSTimeInterval)currentTime
           duration:(NSTimeInterval)duration
       metaDuration:(NSTimeInterval)metaDuration
               rate:(NSString *)rateLabel
{
	BOOL playing = (state == MHAudioPlayerStatePlaying);
	[_playButton setImage:(playing ?
		[MHStyle pauseIconWithSize:CGSizeMake(13, 13) color:[UIColor whiteColor]] :
		[MHStyle playIconWithSize:CGSizeMake(13, 13) color:[UIColor whiteColor]])
		forState:UIControlStateNormal];

	NSTimeInterval total = duration;
	if (total <= 0)
		total = metaDuration;

	_timeLabel.text = [NSString stringWithFormat:@"%@ / %@",
		MHFormatDuration(currentTime),
		(total > 0 ? MHFormatDuration(total) : @"—:—")];

	[_rateButton setTitle:rateLabel ?: @"1.0x" forState:UIControlStateNormal];

	CGFloat w = self.bounds.size.width;
	if (total > 0) {
		CGFloat fraction = (CGFloat)(currentTime / total);
		if (fraction < 0)
			fraction = 0;
		if (fraction > 1)
			fraction = 1;
		_progressFill.image = [MHStyle progressFillWithSize:
			CGSizeMake(w, kProgressBarHeight) fraction:fraction
			color:MHColorAccent];
		CGFloat fillW = floor(w * fraction);
		_progressFill.frame = CGRectMake(0, 0, fillW, kProgressBarHeight);
	} else {
		_progressFill.image = nil;
		_progressFill.frame = CGRectMake(0, 0, 0, kProgressBarHeight);
	}
}

@end

#pragma mark - 主控制器

@interface BroadcastScriptViewController () <UIActionSheetDelegate>

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) MHMiniPlayerBar *miniBar;
@property (nonatomic, strong) NSTimer *tickTimer;

@property (nonatomic, assign) NSInteger paragraphCount;
@property (nonatomic, strong) NSMutableArray *sectionTitles;

@end

@implementation BroadcastScriptViewController

- (id)init
{
	self = [super init];
	if (self) {
		// 必须在 init 里设：UIKit 在 push 那一刻就读取该属性。
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (NSInteger)renderedParagraphCount
{
	return _paragraphCount;
}

- (NSArray *)renderedSectionTitles
{
	return _sectionTitles ?: @[];
}

#pragma mark - 生命周期

- (void)viewDidLoad
{
	[super viewDidLoad];

	MHBriefing *briefing = [MHDataStore shared].briefing;
	self.title = [briefing.date length] > 0 ?
		[NSString stringWithFormat:@"%@ 播报稿", briefing.date] : @"播报稿";

	self.view.opaque = YES;
	self.view.backgroundColor = MHColorCardDark;

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
		initWithTitle:@"A"
		style:UIBarButtonItemStyleBordered
		target:self
		action:@selector(chooseFontSize:)];

	_paragraphCount = 0;
	_sectionTitles = [NSMutableArray array];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;

	// 底部迷你播放条先算高度，滚动区域要给它让位。
	BOOL hasAudio = (briefing.audio != nil && [briefing.date length] > 0);
	CGFloat barH = hasAudio ? kMiniBarHeight : 0;

	_scrollView = [[UIScrollView alloc] initWithFrame:
		CGRectMake(0, 0, w, bounds.size.height - barH)];
	_scrollView.backgroundColor = MHColorCardDark;
	_scrollView.opaque = YES;
	_scrollView.alwaysBounceVertical = YES;
	_scrollView.indicatorStyle = UIScrollViewIndicatorStyleBlack;
	_scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_scrollView];

	[self rebuildScriptContent];

	// ---------- 底部 48pt 迷你播放条 ----------
	if (hasAudio) {
		_miniBar = [[MHMiniPlayerBar alloc] initWithFrame:
			CGRectMake(0, bounds.size.height - kMiniBarHeight, w, kMiniBarHeight)];
		_miniBar.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleTopMargin;
		[self.view addSubview:_miniBar];

		[_miniBar.playButton addTarget:self action:@selector(togglePlay:)
			forControlEvents:UIControlEventTouchUpInside];
		[_miniBar.rateButton addTarget:self action:@selector(rateTapped:)
			forControlEvents:UIControlEventTouchUpInside];

		[[NSNotificationCenter defaultCenter] addObserver:self
			selector:@selector(playerStateChanged:)
			name:MHAudioPlayerStateChangedNotification object:nil];
	}

	[self updateMiniBar];
}

- (void)chooseFontSize:(id)sender
{
	UIActionSheet *sheet = [[UIActionSheet alloc]
		initWithTitle:[NSString stringWithFormat:@"阅读字号（当前：%@）", [MHStyle readerFontTierLabel]]
		delegate:self
		cancelButtonTitle:@"取消"
		destructiveButtonTitle:nil
		otherButtonTitles:@"小", @"中（默认）", @"大", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (buttonIndex >= 0 && buttonIndex <= 2) {
		[MHStyle setReaderFontTier:buttonIndex];
		[self rebuildScriptContent];
	}
}

- (void)rebuildScriptContent
{
	for (UIView *v in [_scrollView subviews])
		[v removeFromSuperview];
	_paragraphCount = 0;
	[_sectionTitles removeAllObjects];

	MHBriefing *briefing = [MHDataStore shared].briefing;
	CGFloat w = self.view.bounds.size.width;
	CGFloat contentW = w - kScriptHMargin * 2;
	CGFloat y = 14.0;

	// ---------- 顶部标题头（干净纸面，无描边卡片、无粗蓝竖条） ----------
	NSString *script = briefing.broadcastScript;
	NSUInteger chars = [script length];
	NSTimeInterval duration = briefing.audio.durationSec;

	NSString *headTitle = [briefing.date length] > 0 ?
		[NSString stringWithFormat:@"%@ 早报逐字稿", briefing.date] : @"早报逐字稿";
	NSMutableArray *headMeta = [NSMutableArray array];
	if (chars > 0)
		[headMeta addObject:[NSString stringWithFormat:@"约 %lu 字", (unsigned long)chars]];
	if (duration > 0)
		[headMeta addObject:[NSString stringWithFormat:@"时长 %@", MHFormatDuration(duration)]];

	CGFloat headH = 56.0;
	UILabel *headTitleLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kScriptHMargin, y, contentW, 26)];
	headTitleLabel.font = MHFontBold([MHStyle readerBodyFontSize] + 3.0);
	headTitleLabel.textColor = MHColorTextTitle;
	headTitleLabel.text = headTitle;
	headTitleLabel.backgroundColor = MHColorCardDark;
	headTitleLabel.opaque = YES;
	headTitleLabel.adjustsFontSizeToFitWidth = YES;
	headTitleLabel.minimumScaleFactor = 0.8;
	headTitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_scrollView addSubview:headTitleLabel];

	UILabel *headMetaLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kScriptHMargin, y + 30, contentW, 17)];
	headMetaLabel.font = MHFontRegular(13.0);
	headMetaLabel.textColor = MHColorTextMuted;
	headMetaLabel.text = [headMeta componentsJoinedByString:@" · "];
	headMetaLabel.backgroundColor = MHColorCardDark;
	headMetaLabel.opaque = YES;
	headMetaLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_scrollView addSubview:headMetaLabel];

	UIView *headSep = [[UIView alloc] initWithFrame:
		CGRectMake(kScriptHMargin, y + headH - 6, contentW, 1.0)];
	headSep.backgroundColor = MHColorHex(0xD8DBE0);
	headSep.opaque = YES;
	[_scrollView addSubview:headSep];

	y += headH + 8.0;

	// ---------- 段落 ----------
	if ([script length] == 0) {
		script = @"本期播报稿尚未生成。\n\n可回到早报页点「重新生成今日早报」，"
			"服务端异步执行约需 1-2 分钟。";
	}

	NSArray *rawParagraphs = [self paragraphsFromScript:script];
	NSInteger total = [rawParagraphs count];

	for (NSInteger i = 0; i < total; i++) {
		NSString *p = rawParagraphs[i];
		NSString *section = MHSectionTitleForParagraph(p, i, total);
		if ([section length] > 0)
			[_sectionTitles addObject:section];

		y = [self appendParagraph:p section:section atY:y contentW:contentW];
	}

	_paragraphCount = total;
	y += 10.0;
	_scrollView.contentSize = CGSizeMake(w, y);
}

- (void)viewDidAppear:(BOOL)animated
{
	[super viewDidAppear:animated];
	[self startTickTimer];
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self stopTickTimer];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	if (_tickTimer != nil)
		[_tickTimer invalidate];
}

#pragma mark - 段落拆分

// 按 \n\n 拆段（服务端就是这么分的）。兼容 \r\n 与连续多个空行。
- (NSArray *)paragraphsFromScript:(NSString *)script
{
	NSString *normalized = [script stringByReplacingOccurrencesOfString:@"\r\n"
		withString:@"\n"];

	NSMutableArray *out = [NSMutableArray array];
	NSArray *chunks = [normalized componentsSeparatedByString:@"\n\n"];
	for (NSString *chunk in chunks) {
		NSString *trimmed = [chunk stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([trimmed length] == 0)
			continue;
		// 段内单个换行也清掉：中文段落不需要硬换行，交给 label 自动折行。
		NSString *flattened = [trimmed stringByReplacingOccurrencesOfString:@"\n"
			withString:@""];
		[out addObject:flattened];
	}

	// 服务端如果只用单 \n 分段（旧数据），上面会得到 1 段，这里兜底再拆一次。
	if ([out count] <= 1) {
		[out removeAllObjects];
		for (NSString *chunk in [normalized componentsSeparatedByString:@"\n"]) {
			NSString *t = [chunk stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			if ([t length] > 0)
				[out addObject:t];
		}
	}

	return out;
}

// 单段：可选小节标题（14pt Bold #385487）+ 1px 浅灰分割线 + 正文（15pt，行距 6pt）。
// 无卡片外框、无左侧粗蓝竖条 —— 与资讯详情页共用同一套阅读排版层级。
- (CGFloat)appendParagraph:(NSString *)text
                   section:(NSString *)section
                       atY:(CGFloat)y
                  contentW:(CGFloat)contentW
{
	CGFloat textW = contentW;

	NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
	style.lineSpacing = [MHStyle readerBodyLineSpacing];
	// iOS 6 必须显式 Left；Natural/Justified 在渲染 NSString 时会抛异常导致闪退。
	style.alignment = NSTextAlignmentLeft;
	style.lineBreakMode = NSLineBreakByWordWrapping;

	NSAttributedString *body = [[NSAttributedString alloc] initWithString:text
		attributes:@{
			NSFontAttributeName: MHFontRegular([MHStyle readerBodyFontSize]),
			NSForegroundColorAttributeName: MHColorTextBody,
			NSParagraphStyleAttributeName: style
		}];

	CGRect bodyRect = [body boundingRectWithSize:CGSizeMake(textW, CGFLOAT_MAX)
		options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
		context:nil];
	CGFloat bodyH = ceilf(bodyRect.size.height) + 2.0;

	if ([section length] > 0) {
		UILabel *sectionLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kScriptHMargin, y, textW, 18)];
		sectionLabel.font = MHFontBold(14.0);
		sectionLabel.textColor = MHColorValueBlue;
		sectionLabel.text = section;
		sectionLabel.backgroundColor = MHColorCardDark;
		sectionLabel.opaque = YES;
		[_scrollView addSubview:sectionLabel];
		y += 18.0 + 5.0;

		UIView *sep = [[UIView alloc] initWithFrame:
			CGRectMake(kScriptHMargin, y, textW, 1.0)];
		sep.backgroundColor = MHColorHex(0xD8DBE0);
		sep.opaque = YES;
		[_scrollView addSubview:sep];
		y += 1.0 + 8.0;
	}

	UILabel *bodyLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kScriptHMargin, y, textW, bodyH)];
	bodyLabel.attributedText = body;
	bodyLabel.numberOfLines = 0;
	bodyLabel.backgroundColor = MHColorCardDark;
	bodyLabel.opaque = YES;
	bodyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_scrollView addSubview:bodyLabel];

	return y + bodyH + 14.0;
}

#pragma mark - 迷你播放条

- (void)updateMiniBar
{
	if (_miniBar == nil)
		return;

	MHAudioPlayer *player = [MHAudioPlayer shared];
	MHBriefing *briefing = [MHDataStore shared].briefing;

	[_miniBar updateState:player.state
		currentTime:player.currentTime
		   duration:player.duration
	     metaDuration:briefing.audio.durationSec
	             rate:[player rateLabel]];
}

- (void)startTickTimer
{
	if (_miniBar == nil || _tickTimer != nil)
		return;
	_tickTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
		selector:@selector(tickFired:) userInfo:nil repeats:YES];
}

- (void)stopTickTimer
{
	if (_tickTimer != nil) {
		[_tickTimer invalidate];
		_tickTimer = nil;
	}
}

- (void)tickFired:(NSTimer *)timer
{
	[self updateMiniBar];
}

- (void)playerStateChanged:(NSNotification *)note
{
	[self updateMiniBar];
}

- (void)togglePlay:(id)sender
{
	MHBriefing *briefing = [MHDataStore shared].briefing;
	MHAudioPlayer *player = [MHAudioPlayer shared];

	if (player.state == MHAudioPlayerStatePlaying) {
		[player pause];
		return;
	}

	if ([player isLoaded]) {
		[player play];
		return;
	}

	NSString *date = briefing.date;
	MHAudioCache *cache = [MHAudioCache shared];
	if (![cache isCachedForDate:date]) {
		[MHToast show:@"音频未离线，请先在早报页点播放"];
		return;
	}

	NSError *error = nil;
	NSString *path = [cache pathForDate:date];
	NSString *title = [NSString stringWithFormat:@"%@ 早报", date];
	if ([player loadFileAtPath:path title:title error:&error]) {
		[player play];
		[self updateMiniBar];
	} else {
		[MHToast show:[NSString stringWithFormat:@"无法播放：%@",
			[MHAPI messageForError:error]]];
	}
}

- (void)rateTapped:(id)sender
{
	MHAudioPlayer *player = [MHAudioPlayer shared];
	[player nextRate];
	[self updateMiniBar];
}

@end
