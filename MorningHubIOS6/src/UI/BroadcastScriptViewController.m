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
static const CGFloat kScriptLineSpacing = 8.0;   // 正文 16.5pt + 8pt 行距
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
		self.backgroundColor = MHColorMiniBar;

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

@interface BroadcastScriptViewController ()

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) MHMiniPlayerBar *miniBar;
@property (nonatomic, strong) NSTimer *tickTimer;

@property (nonatomic, assign) NSInteger paragraphCount;
@property (nonatomic, strong) NSMutableArray *sectionTitles;

@end

@implementation BroadcastScriptViewController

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

	// 二级阅读页：推入后隐藏底部 TabBar（49pt 全给正文 + 迷你播放条）。
	self.hidesBottomBarWhenPushed = YES;

	MHBriefing *briefing = [MHDataStore shared].briefing;
	self.title = [briefing.date length] > 0 ?
		[NSString stringWithFormat:@"%@ 播报稿", briefing.date] : @"播报稿";

	self.view.opaque = YES;
	self.view.backgroundColor = MHColorPageDark;

	_paragraphCount = 0;
	_sectionTitles = [NSMutableArray array];

	CGRect bounds = self.view.bounds;
	CGFloat w = bounds.size.width;
	CGFloat contentW = w - kScriptHMargin * 2;

	// 底部迷你播放条先算高度，滚动区域要给它让位。
	BOOL hasAudio = (briefing.audio != nil && [briefing.date length] > 0);
	CGFloat barH = hasAudio ? kMiniBarHeight : 0;

	_scrollView = [[UIScrollView alloc] initWithFrame:
		CGRectMake(0, 0, w, bounds.size.height - barH)];
	_scrollView.backgroundColor = MHColorPageDark;
	_scrollView.opaque = YES;
	_scrollView.alwaysBounceVertical = YES;
	_scrollView.indicatorStyle = UIScrollViewIndicatorStyleBlack;
	_scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_scrollView];

	CGFloat y = 14.0;

	// ---------- 顶部标题头卡（#1B212C + #293241 描边 + 左侧 3pt 蓝竖条） ----------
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

	CGFloat headH = 66.0;
	UIView *headCard = [[UIView alloc] initWithFrame:
		CGRectMake(kScriptHMargin, y, contentW, headH)];
	headCard.opaque = YES;
	headCard.backgroundColor = MHColorCardDark;
	headCard.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_scrollView addSubview:headCard];

	UIImageView *headBg = [[UIImageView alloc] initWithFrame:headCard.bounds];
	headBg.image = [MHStyle darkCardImageWithSize:CGSizeMake(contentW, headH) radius:11];
	headBg.opaque = YES;
	headBg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[headCard addSubview:headBg];

	// 左侧 3pt 主题蓝竖条
	UIView *headRule = [[UIView alloc] initWithFrame:CGRectMake(14, 14, 3, headH - 28)];
	headRule.backgroundColor = MHColorAccent;
	headRule.opaque = YES;
	[headCard addSubview:headRule];

	UILabel *headTitleLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(26, 13, contentW - 40, 24)];
	headTitleLabel.font = MHFontBold(17.0);
	headTitleLabel.textColor = MHColorTextPrimaryDark;
	headTitleLabel.text = headTitle;
	headTitleLabel.backgroundColor = [UIColor clearColor];
	headTitleLabel.opaque = NO;
	headTitleLabel.adjustsFontSizeToFitWidth = YES;
	headTitleLabel.minimumScaleFactor = 0.8;
	headTitleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[headCard addSubview:headTitleLabel];

	UILabel *headMetaLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(26, 39, contentW - 40, 17)];
	headMetaLabel.font = MHFontRegular(13.0);
	headMetaLabel.textColor = MHColorTextMuted;
	headMetaLabel.text = [headMeta componentsJoinedByString:@" · "];
	headMetaLabel.backgroundColor = [UIColor clearColor];
	headMetaLabel.opaque = NO;
	headMetaLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[headCard addSubview:headMetaLabel];

	y += headH + 12.0;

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

	// 末尾留白，避免最后一段贴着播放条。
	y += 10.0;
	_scrollView.contentSize = CGSizeMake(w, y);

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

// 单段：可选章节眉标 + 正文（16.5pt + 8pt 行距）。返回下一段的 y。
- (CGFloat)appendParagraph:(NSString *)text
                   section:(NSString *)section
                       atY:(CGFloat)y
                  contentW:(CGFloat)contentW
{
	CGFloat cardX = kScriptHMargin;
	CGFloat innerPad = 15.0;
	CGFloat textW = contentW - innerPad * 2;

	CGFloat sectionH = 0;
	if ([section length] > 0)
		sectionH = 18.0 + 8.0;   // 眉标高度 + 与正文的间距

	// 正文用 NSAttributedString + NSMutableParagraphStyle 设置行距（iOS 6.0 原生属性）。
	NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
	style.lineSpacing = kScriptLineSpacing;
	// iOS 6 必须显式 Left；Natural/Justified 在渲染 NSString 时会抛异常导致闪退。
	style.alignment = NSTextAlignmentLeft;
	style.lineBreakMode = NSLineBreakByWordWrapping;
	style.alignment = NSTextAlignmentLeft;

	NSAttributedString *body = [[NSAttributedString alloc] initWithString:text
		attributes:@{
			NSFontAttributeName: MHFontRegular(16.5),
			NSForegroundColorAttributeName: MHColorTextBody,
			NSParagraphStyleAttributeName: style
		}];

	CGRect bodyRect = [body boundingRectWithSize:CGSizeMake(textW, CGFLOAT_MAX)
		options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
		context:nil];
	CGFloat bodyH = ceilf(bodyRect.size.height) + 2.0;

	CGFloat cardH = innerPad + sectionH + bodyH + innerPad;

	UIView *card = [[UIView alloc] initWithFrame:
		CGRectMake(cardX, y, contentW, cardH)];
	card.opaque = YES;
	card.backgroundColor = MHColorCardDark;
	card.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[_scrollView addSubview:card];

	UIImageView *bg = [[UIImageView alloc] initWithFrame:card.bounds];
	bg.image = [MHStyle darkCardImageWithSize:CGSizeMake(contentW, cardH) radius:11];
	bg.opaque = YES;
	bg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[card addSubview:bg];

	CGFloat textY = innerPad;

	if ([section length] > 0) {
		// 眉标：13.5pt 粗体 #38BDF8 + 左侧 3pt 主题蓝竖条
		UIView *tick = [[UIView alloc] initWithFrame:
			CGRectMake(innerPad, textY + 4, 3, 13)];
		tick.backgroundColor = MHColorAccent;
		tick.opaque = YES;
		[card addSubview:tick];

		UILabel *sectionLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(innerPad + 9, textY, textW - 9, 18)];
		sectionLabel.font = MHFontBold(13.5);
		sectionLabel.textColor = MHColorAccent;
		sectionLabel.text = section;
		sectionLabel.backgroundColor = [UIColor clearColor];
		sectionLabel.opaque = NO;
		[card addSubview:sectionLabel];

		textY += sectionH;
	}

	UILabel *bodyLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(innerPad, textY, textW, bodyH)];
	bodyLabel.attributedText = body;
	bodyLabel.numberOfLines = 0;
	bodyLabel.backgroundColor = [UIColor clearColor];
	bodyLabel.opaque = NO;
	bodyLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[card addSubview:bodyLabel];

	return y + cardH + 10.0;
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
