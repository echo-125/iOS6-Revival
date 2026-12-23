#import "FeedDetailViewController.h"

#import "MHAPI.h"
#import "MHDataStore.h"
#import "MHFeedCache.h"
#import "MHLog.h"
#import "MHStyle.h"
#import "MHToast.h"
#import "MHAudioPlayer.h"

static const CGFloat kPad = 14.0;

@interface FeedDetailViewController () <UIScrollViewDelegate, UIActionSheetDelegate>
@property (nonatomic, strong) NSArray *episodes;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIView *content;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UILabel *playStatus;
@property (nonatomic, strong) UISegmentedControl *stepper;
@property (nonatomic, assign) BOOL loadingDetail;
@end

@implementation FeedDetailViewController

- (instancetype)initWithEpisode:(MHFeedEpisode *)episode
{
	return [self initWithEpisodes:(episode ? @[episode] : @[]) currentIndex:0];
}

- (instancetype)initWithEpisodes:(NSArray *)episodes currentIndex:(NSInteger)index
{
	self = [super initWithNibName:nil bundle:nil];
	if (self) {
		_episodes = [episodes copy] ?: @[];
		if (index < 0) index = 0;
		if (index >= (NSInteger)[_episodes count]) index = MAX(0, (NSInteger)[_episodes count] - 1);
		_currentIndex = index;
		_episode = ([_episodes count] > 0) ? _episodes[index] : nil;
		self.title = _episode.sourceName.length > 0 ? _episode.sourceName : @"单集详情";
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = MHColorCardDark;

	[self setupNavigationControls];

	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	self.scroll = [[UIScrollView alloc] initWithFrame:CGRectMake(0, 0, w, h)];
	self.scroll.backgroundColor = MHColorCardDark;
	self.scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	self.scroll.delegate = self;
	[self.view addSubview:self.scroll];

	[self buildContent];

	// 详情字段（核心要点 / 完整文稿）需要单独拉一次；默认不传 include_segments=1。
	if ([_episode.cleanText length] == 0 || [_episode.keyPoints count] == 0) {
		[self fetchDetailIfNeeded];
	}

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(onPlayerStateChanged)
		name:MHAudioPlayerStateChangedNotification object:nil];
}

- (void)setupNavigationControls
{
	NSMutableArray *rightItems = [NSMutableArray array];
	UIBarButtonItem *fontBtn = [[UIBarButtonItem alloc]
		initWithTitle:@"A"
		style:UIBarButtonItemStyleBordered
		target:self
		action:@selector(chooseFontSize:)];
	[rightItems addObject:fontBtn];

	if ([_episodes count] > 1) {
		_stepper = [[UISegmentedControl alloc] initWithItems:@[@"↑", @"↓"]];
		_stepper.segmentedControlStyle = UISegmentedControlStyleBar;
		_stepper.momentary = YES;
		_stepper.frame = CGRectMake(0, 0, 62, 30);
		[_stepper addTarget:self action:@selector(stepEpisode:)
			forControlEvents:UIControlEventValueChanged];
		[rightItems addObject:[[UIBarButtonItem alloc] initWithCustomView:_stepper]];
		[self updateStepperEnabledState];
	}
	self.navigationItem.rightBarButtonItems = rightItems;
}

- (void)updateStepperEnabledState
{
	if (_stepper == nil)
		return;
	[_stepper setEnabled:(_currentIndex > 0) forSegmentAtIndex:0];
	[_stepper setEnabled:(_currentIndex + 1 < (NSInteger)[_episodes count]) forSegmentAtIndex:1];
}

- (void)stepEpisode:(UISegmentedControl *)seg
{
	NSInteger target = _currentIndex + (seg.selectedSegmentIndex == 0 ? -1 : 1);
	if (target < 0 || target >= (NSInteger)[_episodes count])
		return;
	_currentIndex = target;
	_episode = _episodes[target];
	_loadingDetail = NO;
	self.title = _episode.sourceName.length > 0 ? _episode.sourceName : @"单集详情";
	[self updateStepperEnabledState];
	self.scroll.contentOffset = CGPointZero;
	[self buildContent];
	if ([_episode.cleanText length] == 0 || [_episode.keyPoints count] == 0)
		[self fetchDetailIfNeeded];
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
		[self buildContent];
	}
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isCurrentEpisodeLoadedInPlayer
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (![p isLoaded])
		return NO;
	id ctx = [p currentTrack].context;
	if ([ctx isKindOfClass:[MHFeedEpisode class]] &&
		[((MHFeedEpisode *)ctx).episodeId isEqualToString:_episode.episodeId])
		return YES;
	return (!p.queueActive && [p.nowPlayingTitle isEqualToString:_episode.title]);
}

- (void)onPlayerStateChanged
{
	BOOL playing = ([self isCurrentEpisodeLoadedInPlayer] &&
		[MHAudioPlayer shared].state == MHAudioPlayerStatePlaying);
	[self.playButton setImage:(playing
		? [MHStyle pauseIconWithSize:CGSizeMake(16, 16) color:[UIColor whiteColor]]
		: [MHStyle playIconWithSize:CGSizeMake(16, 16) color:[UIColor whiteColor]])
		forState:UIControlStateNormal];
}

- (void)fetchDetailIfNeeded
{
	if (_loadingDetail || [_episode.episodeId length] == 0)
		return;
	_loadingDetail = YES;
	__weak FeedDetailViewController *weakSelf = self;
	[[MHAPI shared] fetchFeedEpisodeWithId:_episode.episodeId includeSegments:NO
		completion:^(NSDictionary *json, NSError *error) {
			FeedDetailViewController *ss = weakSelf;
			if (ss == nil) return;
			ss->_loadingDetail = NO;
			if (error != nil) {
				MHLog(@"feed detail 拉取失败: %@", [MHAPI messageForError:error]);
				return;
			}
			MHFeedEpisode *full = [MHFeedEpisode episodeWithDictionary:json];
			if (full != nil) {
				ss.episode = full;
				[ss buildContent];
			}
		}];
}

#pragma mark - 布局

static CGFloat MHTextHeight(NSString *text, CGFloat width, UIFont *font, CGFloat lineSpacing)
{
	if ([text length] == 0)
		return 0;
	// iOS 6 只能用 sizeWithFont:constrainedToSize:（boundingRectWithSize: 是 iOS 7+）。
	CGSize sz = [text sizeWithFont:font
		constrainedToSize:CGSizeMake(width, CGFLOAT_MAX)
		lineBreakMode:NSLineBreakByWordWrapping];
	NSInteger lines = (NSInteger)ceilf(sz.height / MAX(1.0, font.lineHeight));
	return ceilf(sz.height + (lines > 1 ? (lines - 1) * lineSpacing : 0));
}

- (UILabel *)labelWithText:(NSString *)text frame:(CGRect)frame font:(UIFont *)font
	color:(UIColor *)color lineSpacing:(CGFloat)spacing bg:(UIColor *)bg
{
	UILabel *l = [[UILabel alloc] initWithFrame:frame];
	l.backgroundColor = bg;
	l.opaque = YES;
	l.textColor = color;
	l.font = font;
	l.numberOfLines = 0;
	NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
	ps.lineSpacing = spacing;
	// iOS 6：NSParagraphStyle 默认 alignment 是 NSTextAlignmentNatural(4)，
	// 用 attributedText 绘制字符串时会抛
	// "NSTextAlignmentJustified and NSTextAlignmentNatural are invalid alignment
	//  values when drawing an NSString" → 闪退。必须显式设为 Left。
	ps.alignment = NSTextAlignmentLeft;
	l.textAlignment = NSTextAlignmentLeft;
	l.attributedText = [[NSAttributedString alloc] initWithString:(text ?: @"")
		attributes:@{NSFontAttributeName: font, NSForegroundColorAttributeName: color,
			NSParagraphStyleAttributeName: ps}];
	return l;
}

- (void)buildContent
{
	for (UIView *v in [self.content subviews])
		[v removeFromSuperview];
	[self.content removeFromSuperview];

	CGFloat w = self.scroll.bounds.size.width;
	CGFloat y = 12;
	UIView *content = [[UIView alloc] initWithFrame:CGRectMake(0, 0, w, 10)];
	content.backgroundColor = MHColorCardDark;
	content.opaque = YES;
	self.content = content;

	// 1) 标题（跟随全局阅读字号偏好）
	CGFloat bodyFontSize = [MHStyle readerBodyFontSize];
	CGFloat bodyLineSpacing = [MHStyle readerBodyLineSpacing];
	UIFont *titleFont = MHFontBold(bodyFontSize + 3.0);
	CGFloat titleH = MHTextHeight(_episode.title, w - kPad * 2, titleFont, 4) + 6;
	UILabel *title = [self labelWithText:_episode.title frame:CGRectMake(kPad, y, w - kPad * 2, titleH)
		font:titleFont color:MHColorTextTitle lineSpacing:4 bg:MHColorCardDark];
	[content addSubview:title];
	y += titleH + 6;

	// meta 行
	NSString *meta = [NSString stringWithFormat:@"%@ · %@ · %@", _episode.sourceName ?: @"",
		_episode.publishedDay ?: @"", _episode.durationLine ?: @""];
	UILabel *metaLabel = [self labelWithText:meta frame:CGRectMake(kPad, y, w - kPad * 2, 18)
		font:MHFontRegular(12.5) color:MHColorTextMuted lineSpacing:0 bg:MHColorCardDark];
	[content addSubview:metaLabel];
	y += 26;

	// 2) 紧凑嵌入式播放条
	UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(kPad, y, w - kPad * 2, 54)];
	bar.backgroundColor = MHColorHex(0xF4F5F7);
	bar.opaque = YES;
	[content addSubview:bar];

	self.playButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.playButton.frame = CGRectMake(10, 10, 34, 34);
	[self.playButton setBackgroundImage:[MHStyle circleButtonImageWithSize:34
		topColor:MHColorBlueLight bottomColor:MHColorBlueDark] forState:UIControlStateNormal];
	[self.playButton setImage:[MHStyle playIconWithSize:CGSizeMake(16, 16)
		color:[UIColor whiteColor]] forState:UIControlStateNormal];
	[self.playButton addTarget:self action:@selector(togglePlay) forControlEvents:UIControlEventTouchUpInside];
	[bar addSubview:self.playButton];

	UILabel *playTitle = [self labelWithText:@"播放本集音频" frame:CGRectMake(52, 8, bar.bounds.size.width - 60, 20)
		font:MHFontBold(14.0) color:MHColorTextTitle lineSpacing:0 bg:MHColorHex(0xF4F5F7)];
	playTitle.text = @"播放本集音频";
	[bar addSubview:playTitle];

	self.playStatus = [self labelWithText:@"" frame:CGRectMake(52, 28, bar.bounds.size.width - 60, 18)
		font:MHFontRegular(11.5) color:MHColorTextMuted lineSpacing:0 bg:MHColorHex(0xF4F5F7)];
	[self refreshPlayStatus];
	[bar addSubview:self.playStatus];
	y += 54 + 12;

	// 3) 核心要点卡（与「完整文稿」完全一致的 #1B212C 底 + #293241 描边圆角 + 相同内边距）
	NSArray *points = _episode.keyPoints;
	if ([points count] > 0) {
		CGFloat cardW = w - kPad * 2;
		CGFloat innerX = 12;
		CGFloat innerW = cardW - innerX * 2;
		UIView *card = [[UIView alloc] initWithFrame:CGRectMake(kPad, y, cardW, 10)];
		card.backgroundColor = MHColorCardDark;
		card.opaque = YES;
		[content addSubview:card];

		UILabel *hdr = [self labelWithText:@"核心要点" frame:CGRectMake(innerX, 10, 120, 16)
			font:MHFontBold(14.0) color:MHColorValueBlue lineSpacing:0 bg:MHColorHex(0xF4F5F7)];
		[card addSubview:hdr];

		CGFloat py = 30;
		UIFont *ptFont = MHFontRegular(MAX(12.5, bodyFontSize - 1.0));
		for (NSString *p in points) {
			NSString *line = [NSString stringWithFormat:@"· %@", p];
			CGFloat ph = MHTextHeight(line, innerW, ptFont, 3);
			UILabel *pl = [self labelWithText:line
				frame:CGRectMake(innerX, py, innerW, ph)
				font:ptFont color:MHColorTextBody lineSpacing:3 bg:MHColorHex(0xF4F5F7)];
			[card addSubview:pl];
			py += ph + 6;
		}
		CGFloat cardH = py + 4;
		card.frame = CGRectMake(kPad, y, cardW, cardH);
		card.backgroundColor = MHColorHex(0xF4F5F7);
		y = CGRectGetMaxY(card.frame) + 12;
	}

	// 4) 完整文稿（干净纸面：小节标题 14pt Bold #385487 + 1px 分割线 + 正文 15pt）
	NSString *clean = _episode.cleanText;
	if ([clean length] == 0)
		clean = @"本集暂无字幕文稿，可先收听音频。";
	CGFloat textW = w - kPad * 2;
	UILabel *bodyHdr = [self labelWithText:@"完整文稿" frame:CGRectMake(kPad, y, 200, 18)
		font:MHFontBold(14.0) color:MHColorValueBlue lineSpacing:0 bg:MHColorCardDark];
	[content addSubview:bodyHdr];
	y += 18 + 5;
	UIView *rule = [[UIView alloc] initWithFrame:CGRectMake(kPad, y, textW, 1.0)];
	rule.backgroundColor = MHColorHex(0xD8DBE0);
	rule.opaque = YES;
	[content addSubview:rule];
	y += 1 + 8;
	CGFloat textH = MHTextHeight(clean, textW, MHFontRegular(bodyFontSize), bodyLineSpacing);
	UILabel *bodyText = [self labelWithText:clean frame:CGRectMake(kPad, y, textW, textH)
		font:MHFontRegular(bodyFontSize) color:([_episode.cleanText length] > 0 ? MHColorTextBody : MHColorTextMuted)
		lineSpacing:bodyLineSpacing bg:MHColorCardDark];
	[content addSubview:bodyText];
	y += textH + 16;

	// 5) 底部按钮：复制链接 / 缓存或删除音频
	CGFloat bw = (w - kPad * 2 - 10) / 2.0;
	UIButton *copy = [UIButton buttonWithType:UIButtonTypeCustom];
	copy.frame = CGRectMake(kPad, y, bw, 44);
	[copy setTitle:@"复制链接" forState:UIControlStateNormal];
	[copy setTitleColor:MHColorTextTitle forState:UIControlStateNormal];
	copy.titleLabel.font = MHFontRegular(14.0);
	[copy setBackgroundImage:[MHStyle darkButtonImageWithSize:copy.bounds.size radius:8
		border:MHColorBorderStrong] forState:UIControlStateNormal];
	[copy addTarget:self action:@selector(copyLink) forControlEvents:UIControlEventTouchUpInside];
	[content addSubview:copy];

	UIButton *cacheBtn = [UIButton buttonWithType:UIButtonTypeCustom];
	cacheBtn.frame = CGRectMake(kPad + bw + 10, y, bw, 44);
	NSString *cacheTitle = [[MHFeedCache shared] isCachedForEpisode:_episode.episodeId]
		? @"删除音频" : @"缓存音频";
	[cacheBtn setTitle:cacheTitle forState:UIControlStateNormal];
	[cacheBtn setTitleColor:MHColorTextTitle forState:UIControlStateNormal];
	cacheBtn.titleLabel.font = MHFontRegular(14.0);
	[cacheBtn setBackgroundImage:[MHStyle darkButtonImageWithSize:cacheBtn.bounds.size radius:8
		border:MHColorBorderStrong] forState:UIControlStateNormal];
	[cacheBtn addTarget:self action:@selector(toggleCache:) forControlEvents:UIControlEventTouchUpInside];
	[content addSubview:cacheBtn];
	y += 44 + 20;

	content.frame = CGRectMake(0, 0, w, y);
	self.scroll.contentSize = CGSizeMake(w, y);
	[self.scroll addSubview:content];
}

- (void)refreshPlayStatus
{
	if (![self.playStatus isKindOfClass:[UILabel class]])
		return;
	NSString *status;
	if ([[MHFeedCache shared] isCachedForEpisode:_episode.episodeId]) {
		// 只拼一次「已离线 · 2.2 MB」，不再套用已含「已离线」前缀的 statusLabel。
		long long size = [[MHFeedCache shared] cachedSizeForEpisode:_episode.episodeId];
		status = [NSString stringWithFormat:@"已离线 · %@", MHFormatBytes(size)];
	} else
		status = @"未缓存（播放时自动下载）";
	self.playStatus.text = status;
}

#pragma mark - 动作

- (void)togglePlay
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if ([self isCurrentEpisodeLoadedInPlayer]) {
		if (p.state == MHAudioPlayerStatePlaying) {
			[p pause];
		} else {
			[p play];
		}
		[self onPlayerStateChanged];
		return;
	}
	[self.playButton setImage:[MHStyle pauseIconWithSize:CGSizeMake(16, 16)
		color:[UIColor whiteColor]] forState:UIControlStateNormal];

	NSString *cached = [[MHFeedCache shared] pathForEpisode:_episode.episodeId];
	if ([[MHFeedCache shared] isCachedForEpisode:_episode.episodeId]) {
		[p stop];
		[p loadFileAtPath:cached title:_episode.title error:NULL];
		[p play];
		[self onPlayerStateChanged];
		return;
	}

	__weak FeedDetailViewController *weakSelf = self;
	[[MHFeedCache shared] ensureAudioForEpisode:_episode.episodeId meta:_episode progress:nil
		completion:^(NSString *path, NSError *error) {
			FeedDetailViewController *ss = weakSelf;
			if (ss == nil) return;
			if (error != nil) {
				[MHToast show:@"下载失败，请重试"];
				[ss.playButton setImage:[MHStyle playIconWithSize:CGSizeMake(16, 16)
					color:[UIColor whiteColor]] forState:UIControlStateNormal];
				return;
			}
			[p stop];
			[p loadFileAtPath:path title:ss->_episode.title error:NULL];
			[p play];
			[ss onPlayerStateChanged];
		}];
}

- (void)copyLink
{
	if ([_episode.url length] == 0) {
		[MHToast show:@"没有可复制的链接"];
		return;
	}
	[[UIPasteboard generalPasteboard] setString:_episode.url];
	[MHToast show:@"链接已复制"];
}

- (void)toggleCache:(UIButton *)sender
{
	if ([[MHFeedCache shared] isCachedForEpisode:_episode.episodeId]) {
		[[MHFeedCache shared] removeAudioForEpisode:_episode.episodeId];
		[MHToast show:@"音频已删除"];
		[sender setTitle:@"缓存音频" forState:UIControlStateNormal];
		[self refreshPlayStatus];
		return;
	}
	[sender setTitle:@"缓存中…" forState:UIControlStateNormal];
	__weak FeedDetailViewController *weakSelf = self;
	[[MHFeedCache shared] ensureAudioForEpisode:_episode.episodeId meta:_episode progress:nil
		completion:^(NSString *path, NSError *error) {
			FeedDetailViewController *ss = weakSelf;
			if (ss == nil) return;
			[sender setTitle:(error ? @"缓存音频" : @"删除音频") forState:UIControlStateNormal];
			[MHToast show:(error ? @"缓存失败" : @"音频已缓存")];
			[ss refreshPlayStatus];
		}];
}

@end
