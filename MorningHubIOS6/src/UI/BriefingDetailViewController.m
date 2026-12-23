#import "BriefingDetailViewController.h"

#import "BroadcastScriptViewController.h"
#import "MHAPI.h"
#import "MHAudioCache.h"
#import "MHAudioPlayer.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHStyle.h"
#import "MHToast.h"

static const CGFloat kDetailHMargin = 16.0;   // 左右 16pt 留白
static const CGFloat kTitleLineSpacing = 6.0;
static const CGFloat kExcerptLineSpacing = 6.0;

@interface BriefingDetailViewController () <UIActionSheetDelegate>

@property (nonatomic, strong) NSArray *items;
@property (nonatomic, assign) NSInteger currentIndex;
@property (nonatomic, strong) MHBriefingItem *item;
@property (nonatomic, copy) NSString *date;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIButton *inlinePlayButton;
@property (nonatomic, strong) UIActivityIndicatorView *inlineSpinner;
@property (nonatomic, strong) UILabel *inlineStatusLabel;
@property (nonatomic, strong) UISegmentedControl *stepper;
@property (nonatomic, assign) BOOL downloadingBriefingAudio;

@property (nonatomic, copy) NSString *renderedBody;
@property (nonatomic, copy) NSString *renderedExcerpt;

@end

@implementation BriefingDetailViewController

- (instancetype)initWithItem:(MHBriefingItem *)item date:(NSString *)date
{
	return [self initWithItems:(item ? @[item] : @[]) currentIndex:0 date:date];
}

- (instancetype)initWithItems:(NSArray *)items currentIndex:(NSInteger)index date:(NSString *)date
{
	self = [super init];
	if (self) {
		_items = [items copy] ?: @[];
		if (index < 0) index = 0;
		if (index >= (NSInteger)[_items count]) index = MAX(0, (NSInteger)[_items count] - 1);
		_currentIndex = index;
		_item = ([_items count] > 0) ? _items[index] : nil;
		_date = [date copy];
		// 二级阅读页：推入后隐藏底部 TabBar，把 49pt 屏高让给正文。
		self.hidesBottomBarWhenPushed = YES;
	}
	return self;
}

- (NSString *)renderedBodyText
{
	return _renderedBody ?: @"";
}

- (NSString *)renderedSourceExcerpt
{
	return _renderedExcerpt ?: @"";
}

#pragma mark - 排版辅助

// 只使用 iOS 6 原生可用的属性：NSFontAttributeName / NSForegroundColorAttributeName /
// NSParagraphStyleAttributeName。不碰 iOS 7+ 才有的 NSShadow / 字距等。
- (NSAttributedString *)attributedText:(NSString *)text
                                  font:(UIFont *)font
                                 color:(UIColor *)color
                           lineSpacing:(CGFloat)lineSpacing
{
	if ([text length] == 0)
		return [[NSAttributedString alloc] initWithString:@""];

	NSMutableParagraphStyle *style = [[NSMutableParagraphStyle alloc] init];
	style.lineSpacing = lineSpacing;
	// 见 FeedDetailViewController：iOS 6 下必须显式 Left，否则 Natural/Justified
	// 在 UIImage/layer 渲染路径会抛 NSInvalidArgumentException 闪退。
	style.alignment = NSTextAlignmentLeft;
	style.lineBreakMode = NSLineBreakByWordWrapping;
	style.alignment = NSTextAlignmentLeft;

	return [[NSAttributedString alloc] initWithString:text attributes:@{
		NSFontAttributeName: font,
		NSForegroundColorAttributeName: color,
		NSParagraphStyleAttributeName: style
	}];
}

// iOS 6 没有 UILabel 的 attributed 自动高度，只能自己量。
- (CGFloat)heightForAttributed:(NSAttributedString *)text width:(CGFloat)width
{
	if ([text length] == 0)
		return 0;
	CGRect rect = [text boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
		options:(NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading)
		context:nil];
	// 多留 2pt，防止中文字形下伸部在最后一行被裁掉。
	return ceilf(rect.size.height) + 2.0;
}

#pragma mark - lifecycle

- (void)viewDidLoad
{
	[super viewDidLoad];

	self.title = @"资讯详情";
	self.view.opaque = YES;
	self.view.backgroundColor = MHColorCardDark;

	[self setupNavigationControls];

	// 阅读画布统一为干净浅色纸面底（纯白），与播报稿页一致。
	_scrollView = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	_scrollView.backgroundColor = MHColorCardDark;
	_scrollView.opaque = YES;
	_scrollView.alwaysBounceVertical = YES;
	_scrollView.indicatorStyle = UIScrollViewIndicatorStyleBlack;
	_scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_scrollView];

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(onPlayerStateChanged)
		name:MHAudioPlayerStateChangedNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(onPlayerStateChanged)
		name:MHAudioCacheStatusChangedNotification object:nil];

	[self rebuildContentScrollTop:YES];
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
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

	if ([_items count] > 1) {
		_stepper = [[UISegmentedControl alloc] initWithItems:@[@"↑", @"↓"]];
		_stepper.segmentedControlStyle = UISegmentedControlStyleBar;
		_stepper.momentary = YES;
		_stepper.frame = CGRectMake(0, 0, 62, 30);
		[_stepper addTarget:self action:@selector(stepArticle:)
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
	[_stepper setEnabled:(_currentIndex + 1 < (NSInteger)[_items count]) forSegmentAtIndex:1];
}

- (void)stepArticle:(UISegmentedControl *)seg
{
	NSInteger target = _currentIndex + (seg.selectedSegmentIndex == 0 ? -1 : 1);
	if (target < 0 || target >= (NSInteger)[_items count])
		return;
	_currentIndex = target;
	_item = _items[target];
	[self updateStepperEnabledState];
	[self rebuildContentScrollTop:YES];
}

- (void)chooseFontSize:(id)sender
{
	UIActionSheet *sheet = [[UIActionSheet alloc]
		initWithTitle:[NSString stringWithFormat:@"阅读字号（当前：%@）", [MHStyle readerFontTierLabel]]
		delegate:self
		cancelButtonTitle:@"取消"
		destructiveButtonTitle:nil
		otherButtonTitles:@"小", @"中（默认）", @"大", nil];
	sheet.tag = 502;
	[sheet showInView:self.view];
}

- (void)rebuildContentScrollTop:(BOOL)scrollTop
{
	for (UIView *v in [_scrollView subviews])
		[v removeFromSuperview];
	_inlinePlayButton = nil;
	_inlineSpinner = nil;
	_inlineStatusLabel = nil;
	_renderedBody = nil;
	_renderedExcerpt = nil;

	CGFloat w = self.view.bounds.size.width;
	CGFloat contentW = w - kDetailHMargin * 2;
	CGFloat bodyFontSize = [MHStyle readerBodyFontSize];
	CGFloat bodyLineSpacing = [MHStyle readerBodyLineSpacing];
	CGFloat titleFontSize = bodyFontSize + 3.0;

	UIColor *catColor = [MHStyle categoryColor:_item.category];
	CGFloat y = 14.0;

	// ---------- 顶栏：iOS 6 蚀刻/微渐变分类标签 + 日期来源 ----------
	UIFont *metaFont = MHFontBold(11.5);
	CGSize catTextSize = [_item.category sizeWithFont:metaFont];
	CGFloat pillW = catTextSize.width + 20.0;
	if (pillW < 52)
		pillW = 52;
	CGFloat pillH = 21.0;

	UIImageView *catPill = [[UIImageView alloc] initWithFrame:
		CGRectMake(kDetailHMargin, y, pillW, pillH)];
	catPill.image = [MHStyle categoryTagImageWithSize:CGSizeMake(pillW, pillH)
		color:catColor];
	catPill.opaque = YES;
	[_scrollView addSubview:catPill];

	UILabel *catLabel = [[UILabel alloc] initWithFrame:catPill.bounds];
	catLabel.font = metaFont;
	catLabel.textColor = catColor;
	catLabel.textAlignment = NSTextAlignmentCenter;
	catLabel.text = _item.category;
	catLabel.backgroundColor = [UIColor clearColor];
	catLabel.opaque = NO;
	[catPill addSubview:catLabel];

	// 日期 + 来源：13pt
	CGFloat srcX = kDetailHMargin + pillW + 9.0;
	CGFloat srcW = w - kDetailHMargin - srcX;
	NSString *source = [_item sourceHost];
	NSMutableArray *metaParts = [NSMutableArray array];
	if ([_date length] > 0)
		[metaParts addObject:_date];
	if ([source length] > 0)
		[metaParts addObject:source];

	UILabel *srcLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(srcX, y, srcW, pillH)];
	srcLabel.font = MHFontRegular(13.0);
	srcLabel.textColor = MHColorTextMuted;
	srcLabel.text = [metaParts componentsJoinedByString:@"  ·  "];
	srcLabel.backgroundColor = [UIColor clearColor];
	srcLabel.opaque = NO;
	srcLabel.adjustsFontSizeToFitWidth = YES;
	srcLabel.minimumScaleFactor = 0.8;
	[_scrollView addSubview:srcLabel];

	y += pillH + 12.0;

	// ---------- 标题 ----------
	NSAttributedString *titleAttr = [self attributedText:_item.title
		font:MHFontBold(titleFontSize) color:MHColorTextPrimaryDark
		lineSpacing:kTitleLineSpacing];
	CGFloat titleH = [self heightForAttributed:titleAttr width:contentW];

	UILabel *titleLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(kDetailHMargin, y, contentW, titleH)];
	titleLabel.attributedText = titleAttr;
	titleLabel.numberOfLines = 0;
	titleLabel.backgroundColor = [UIColor clearColor];
	titleLabel.opaque = NO;
	[_scrollView addSubview:titleLabel];
	y += titleH + 12.0;

	// ---------- 紧凑页内播放条（与订阅单集详情视觉统一，边听边读不跳 Tab） ----------
	UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(kDetailHMargin, y, contentW, 54)];
	bar.backgroundColor = MHColorHex(0xF4F5F7);
	bar.opaque = YES;
	[_scrollView addSubview:bar];

	_inlinePlayButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_inlinePlayButton.frame = CGRectMake(10, 10, 34, 34);
	[_inlinePlayButton setBackgroundImage:[MHStyle circleButtonImageWithSize:34
		topColor:MHColorBlueLight bottomColor:MHColorBlueDark] forState:UIControlStateNormal];
	[_inlinePlayButton addTarget:self action:@selector(listenTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[bar addSubview:_inlinePlayButton];

	_inlineSpinner = [[UIActivityIndicatorView alloc]
		initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
	_inlineSpinner.frame = CGRectMake(7, 7, 20, 20);
	_inlineSpinner.hidesWhenStopped = YES;
	_inlineSpinner.userInteractionEnabled = NO;
	[_inlinePlayButton addSubview:_inlineSpinner];

	UILabel *playTitle = [[UILabel alloc] initWithFrame:CGRectMake(52, 8, contentW - 60, 20)];
	playTitle.text = @"今日早报音频";
	playTitle.font = MHFontBold(14.0);
	playTitle.textColor = MHColorTextTitle;
	playTitle.backgroundColor = MHColorHex(0xF4F5F7);
	playTitle.opaque = YES;
	[bar addSubview:playTitle];

	_inlineStatusLabel = [[UILabel alloc] initWithFrame:CGRectMake(52, 28, contentW - 60, 18)];
	_inlineStatusLabel.font = MHFontRegular(11.5);
	_inlineStatusLabel.textColor = MHColorTextMuted;
	_inlineStatusLabel.backgroundColor = MHColorHex(0xF4F5F7);
	_inlineStatusLabel.opaque = YES;
	[bar addSubview:_inlineStatusLabel];

	[self refreshInlinePlayerBar];
	y += 54.0 + 16.0;

	// ---------- 核心解读 ----------
	NSString *body = [_item bodyText];
	if ([body length] == 0)
		body = @"该条资讯暂无更多内容，可点下方「打开原文」到浏览器查看。";
	_renderedBody = body;

	y = [self appendSectionAtY:y
		contentW:contentW
		title:@"核心解读"
		body:body
		bodyFont:MHFontRegular(bodyFontSize)
		bodyColor:MHColorTextBody
		lineSpacing:bodyLineSpacing
		quoteBlock:NO];

	// ---------- 原信源摘录 ----------
	if ([_item hasSourceContent]) {
		NSString *excerpt = [self cleanedExcerpt:_item.sourceContent];
		_renderedExcerpt = excerpt;
		if ([excerpt length] > 0) {
			y = [self appendSectionAtY:y
				contentW:contentW
				title:@"原信源摘录"
				body:excerpt
				bodyFont:MHFontRegular(MAX(12.5, bodyFontSize - 1.0))
				bodyColor:MHColorTextBody
				lineSpacing:kExcerptLineSpacing
				quoteBlock:YES];
		}
	}

	// ---------- 底部两按钮：打开原文 / 复制链接 ----------
	y += 4.0;
	CGFloat btnGap = 10.0;
	CGFloat btnW = (contentW - btnGap) / 2.0;
	CGFloat btnH = 44.0;

	UIButton *openButton = [UIButton buttonWithType:UIButtonTypeCustom];
	openButton.frame = CGRectMake(kDetailHMargin, y, btnW, btnH);
	[openButton setTitle:@"在 Safari 打开" forState:UIControlStateNormal];
	[openButton setTitleColor:MHColorTextTitle forState:UIControlStateNormal];
	openButton.titleLabel.font = MHFontRegular(14.5);
	[openButton setBackgroundImage:[MHStyle darkButtonImageWithSize:
		CGSizeMake(btnW, btnH) radius:9 border:MHColorBorderStrong]
		forState:UIControlStateNormal];
	[openButton addTarget:self action:@selector(openOriginalTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[_scrollView addSubview:openButton];

	UIButton *copyButton = [UIButton buttonWithType:UIButtonTypeCustom];
	copyButton.frame = CGRectMake(kDetailHMargin + btnW + btnGap, y, btnW, btnH);
	[copyButton setTitle:@"复制链接" forState:UIControlStateNormal];
	[copyButton setTitleColor:MHColorTextTitle forState:UIControlStateNormal];
	copyButton.titleLabel.font = MHFontRegular(14.5);
	[copyButton setBackgroundImage:[MHStyle darkButtonImageWithSize:
		CGSizeMake(btnW, btnH) radius:9 border:MHColorBorderStrong]
		forState:UIControlStateNormal];
	[copyButton addTarget:self action:@selector(copyLinkTapped:)
		forControlEvents:UIControlEventTouchUpInside];
	[_scrollView addSubview:copyButton];

	y += btnH + 22.0;

	_scrollView.contentSize = CGSizeMake(w, y);
	if (scrollTop)
		_scrollView.contentOffset = CGPointZero;
}

// 统一阅读小节：小节标题 14pt Bold #385487 + 1px 浅灰分割线 + 正文 15pt。
// quoteBlock=YES 时给摘录加一层极浅灰引用底（#F4F5F7），不再画圆角描边卡片。
// 返回本小节底边的 y。
- (CGFloat)appendSectionAtY:(CGFloat)y
                        contentW:(CGFloat)contentW
                           title:(NSString *)title
                            body:(NSString *)body
                        bodyFont:(UIFont *)bodyFont
                       bodyColor:(UIColor *)bodyColor
                     lineSpacing:(CGFloat)lineSpacing
                      quoteBlock:(BOOL)quoteBlock
{
	CGFloat pad = 0.0;
	CGFloat textX = kDetailHMargin + pad;
	CGFloat textW = contentW - pad * 2;

	// 小节标题：14pt Bold #385487
	UILabel *titleLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(textX, y, textW, 18)];
	titleLabel.font = MHFontBold(14.0);
	titleLabel.textColor = MHColorValueBlue;
	titleLabel.text = title;
	titleLabel.backgroundColor = MHColorCardDark;
	titleLabel.opaque = YES;
	[_scrollView addSubview:titleLabel];
	y += 18.0 + 6.0;

	// 1px 浅灰分割线
	UIView *rule = [[UIView alloc] initWithFrame:
		CGRectMake(textX, y, textW, 1.0)];
	rule.backgroundColor = MHColorHex(0xD8DBE0);
	rule.opaque = YES;
	[_scrollView addSubview:rule];
	y += 1.0 + 10.0;

	NSAttributedString *bodyAttr = [self attributedText:body font:bodyFont
		color:bodyColor lineSpacing:lineSpacing];
	CGFloat bodyH = [self heightForAttributed:bodyAttr width:textW];

	if (quoteBlock) {
		// 极浅灰引用底（opaque 纯色，不做透明度叠加）
		UIView *quoteBg = [[UIView alloc] initWithFrame:
			CGRectMake(kDetailHMargin, y, contentW, bodyH + 20.0)];
		quoteBg.backgroundColor = MHColorHex(0xF4F5F7);
		quoteBg.opaque = YES;
		[_scrollView addSubview:quoteBg];
		UILabel *ql = [[UILabel alloc] initWithFrame:
			CGRectMake(kDetailHMargin + 12.0, y + 10.0, contentW - 24.0, bodyH)];
		ql.attributedText = bodyAttr;
		ql.numberOfLines = 0;
		ql.backgroundColor = MHColorHex(0xF4F5F7);
		ql.opaque = YES;
		[_scrollView addSubview:ql];
		y += bodyH + 20.0;
	} else {
		UILabel *bodyLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(textX, y, textW, bodyH)];
		bodyLabel.attributedText = bodyAttr;
		bodyLabel.numberOfLines = 0;
		bodyLabel.backgroundColor = MHColorCardDark;
		bodyLabel.opaque = YES;
		[_scrollView addSubview:bodyLabel];
		y += bodyH;
	}

	return y + 16.0;
}

// 清洗原文摘录：去掉 RSS 里常见的多余空白、重复空行、HTML 残留标签。
// 设备上没有正则库可用，用字符遍历 + 组件替换。
- (NSString *)cleanedExcerpt:(NSString *)raw
{
	if ([raw length] == 0)
		return @"";

	NSMutableString *s = [raw mutableCopy];

	// 1. 去掉成对的尖括号标签（<p>、</div>、<br/> 之类）。
	BOOL inTag = NO;
	NSMutableString *noTags = [NSMutableString stringWithCapacity:[s length]];
	for (NSUInteger i = 0; i < [s length]; i++) {
		unichar c = [s characterAtIndex:i];
		if (c == '<') { inTag = YES; continue; }
		if (c == '>') { inTag = NO; continue; }
		if (!inTag)
			[noTags appendFormat:@"%C", c];
	}
	s = noTags;

	// 2. 常见 HTML 实体还原。
	NSArray *entities = @[@"&nbsp;", @"&amp;", @"&lt;", @"&gt;", @"&quot;", @"&#39;", @"&hellip;"];
	NSArray *replacements = @[@" ", @"&", @"<", @">", @"\"", @"'", @"…"];
	for (NSUInteger i = 0; i < [entities count]; i++)
		[s replaceOccurrencesOfString:entities[i] withString:replacements[i]
			options:0 range:NSMakeRange(0, [s length])];

	// 3. 折叠连续空白：多个空格/换行压成一个（段落之间保留一个换行）。
	NSMutableString *collapsed = [NSMutableString stringWithCapacity:[s length]];
	BOOL lastWasSpace = NO;
	BOOL lastWasNewline = NO;
	for (NSUInteger i = 0; i < [s length]; i++) {
		unichar c = [s characterAtIndex:i];
		if (c == '\n' || c == '\r') {
			if (!lastWasNewline && [collapsed length] > 0)
				[collapsed appendString:@"\n"];
			lastWasNewline = YES;
			lastWasSpace = YES;
			continue;
		}
		if (c == ' ' || c == '\t') {
			if (!lastWasSpace)
				[collapsed appendString:@" "];
			lastWasSpace = YES;
			continue;
		}
		[collapsed appendFormat:@"%C", c];
		lastWasSpace = NO;
		lastWasNewline = NO;
	}

	NSString *final = [collapsed stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];

	// 4. 太短的摘录没有展示价值，直接当成空。
	if ([final length] < 12)
		return @"";

	return final;
}

#pragma mark - 动作

- (void)openOriginalTapped:(id)sender
{
	if ([_item.url length] == 0) {
		[MHToast show:@"该条资讯没有原文链接"];
		return;
	}

	// iOS 6 只有 UIApplication openURL；用确认框避免误触。
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:@"打开原文"
		message:_item.url delegate:self cancelButtonTitle:@"取消"
		otherButtonTitles:@"打开", nil];
	alert.tag = 301;
	[alert show];
}

- (void)showOriginalActions:(id)sender
{
	if ([_item.url length] == 0) {
		[MHToast show:@"该条资讯没有原文链接"];
		return;
	}
	// iOS 6 原生 UIActionSheet：在 Safari 中打开原文 / 复制链接 / 取消。
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:_item.title
		delegate:self cancelButtonTitle:@"取消" destructiveButtonTitle:nil
		otherButtonTitles:@"在 Safari 中打开原文", @"复制链接", nil];
	[sheet showInView:self.view];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (actionSheet.tag == 502) {
		if (buttonIndex >= 0 && buttonIndex <= 2) {
			[MHStyle setReaderFontTier:buttonIndex];
			[self rebuildContentScrollTop:NO];
		}
		return;
	}
	if (buttonIndex == 0) {
		[[UIApplication sharedApplication] openURL:[NSURL URLWithString:_item.url]];
	} else if (buttonIndex == 1) {
		[[UIPasteboard generalPasteboard] setString:_item.url];
		[MHToast show:@"已复制原文链接"];
	}
}

- (void)copyLinkTapped:(id)sender
{
	if ([_item.url length] == 0) {
		[MHToast show:@"该条资讯没有原文链接"];
		return;
	}
	[[UIPasteboard generalPasteboard] setString:_item.url];
	[MHToast show:@"已复制原文链接"];
}

- (void)alertView:(UIAlertView *)alertView clickedButtonAtIndex:(NSInteger)buttonIndex
{
	if (alertView.tag != 301)
		return;
	if (buttonIndex != 0)
		[[UIApplication sharedApplication] openURL:[NSURL URLWithString:_item.url]];
}

- (BOOL)isBriefingAudioLoadedInPlayer
{
	MHAudioPlayer *p = [MHAudioPlayer shared];
	if (![p isLoaded])
		return NO;
	MHBriefing *b = [MHDataStore shared].briefing;
	id ctx = [p currentTrack].context;
	if ([ctx isKindOfClass:[MHBriefing class]] && b != nil &&
		[((MHBriefing *)ctx).date isEqualToString:b.date])
		return YES;
	if ([p.nowPlayingTitle length] > 0 && b != nil && [b.date length] > 0 &&
		[p.nowPlayingTitle rangeOfString:b.date].location != NSNotFound)
		return YES;
	return NO;
}

- (void)onPlayerStateChanged
{
	[self refreshInlinePlayerBar];
}

- (void)refreshInlinePlayerBar
{
	if (_inlinePlayButton == nil)
		return;
	MHBriefing *b = [MHDataStore shared].briefing;
	NSString *date = b.date ?: _date;
	MHAudioPlayer *p = [MHAudioPlayer shared];
	BOOL isThisLoaded = [self isBriefingAudioLoadedInPlayer];
	BOOL playing = (isThisLoaded && p.state == MHAudioPlayerStatePlaying);
	BOOL busy = (_downloadingBriefingAudio || (isThisLoaded && p.preparing));

	if (busy) {
		[_inlinePlayButton setImage:nil forState:UIControlStateNormal];
		[_inlineSpinner startAnimating];
	} else {
		[_inlineSpinner stopAnimating];
		[_inlinePlayButton setImage:(playing
			? [MHStyle pauseIconWithSize:CGSizeMake(16, 16) color:[UIColor whiteColor]]
			: [MHStyle playIconWithSize:CGSizeMake(16, 16) color:[UIColor whiteColor]])
			forState:UIControlStateNormal];
	}

	if (_downloadingBriefingAudio) {
		_inlineStatusLabel.text = @"正在下载今日早报音频…";
	} else if (playing) {
		_inlineStatusLabel.text = @"正在播放（不打断阅读）";
	} else if ([date length] > 0 && [[MHAudioCache shared] isCachedForDate:date]) {
		long long size = [[MHAudioCache shared] cachedSizeForDate:date];
		_inlineStatusLabel.text = [NSString stringWithFormat:@"已离线 · %@", MHFormatBytes(size)];
	} else {
		_inlineStatusLabel.text = @"点击直接在当前页下载并播放";
	}
}

- (void)listenTapped:(id)sender
{
	MHBriefing *briefing = [MHDataStore shared].briefing;
	NSString *date = briefing.date ?: _date;
	if ([date length] == 0 || briefing.audio == nil) {
		[MHToast show:@"今日早报暂无音频"];
		return;
	}

	MHAudioPlayer *p = [MHAudioPlayer shared];
	if ([self isBriefingAudioLoadedInPlayer]) {
		if (p.state == MHAudioPlayerStatePlaying)
			[p pause];
		else
			[p play];
		[self refreshInlinePlayerBar];
		return;
	}

	MHAudioCache *cache = [MHAudioCache shared];
	if ([cache isCachedForDate:date]) {
		NSString *path = [cache pathForDate:date];
		NSString *title = [NSString stringWithFormat:@"%@ 早报", date];
		[p stop];
		if ([p loadFileAtPath:path title:title error:NULL])
			[p play];
		[self refreshInlinePlayerBar];
		return;
	}

	if (_downloadingBriefingAudio)
		return;
	_downloadingBriefingAudio = YES;
	[self refreshInlinePlayerBar];
	__weak BriefingDetailViewController *weakSelf = self;
	[cache ensureAudioForDate:date meta:briefing.audio progress:nil
		completion:^(NSString *path, NSError *error) {
			BriefingDetailViewController *ss = weakSelf;
			if (ss == nil) return;
			ss->_downloadingBriefingAudio = NO;
			if (error != nil || [path length] == 0) {
				[MHToast show:@"早报音频下载失败"];
				[ss refreshInlinePlayerBar];
				return;
			}
			NSString *title = [NSString stringWithFormat:@"%@ 早报", date];
			[p stop];
			if ([p loadFileAtPath:path title:title error:NULL])
				[p play];
			[ss refreshInlinePlayerBar];
		}];
}

@end
