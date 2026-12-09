#import "KMNowPlayingVC.h"

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMLyricIndex.h"
#import "KMLyricLine.h"
#import "KMPlayerManager.h"
#import "KMQueueVC.h"
#import "KMToast.h"
#import "KMTrack.h"
#import "KMUITheme.h"

static const NSInteger kKMPlayerCoverPixelSize = 400;
static const CGFloat kKMLyricRowHeightPlain = 40.0;
static const CGFloat kKMLyricRowHeightTrans = 56.0;
static const NSTimeInterval kKMProgressTimerInterval = 0.5;

#pragma mark - Vector player icons (CoreGraphics @2x)

static UIImage *KMNPImageWithSize(CGSize size, void (^drawBlock)(CGContextRef ctx)) {
	UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL && drawBlock) {
		drawBlock(ctx);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static UIImage *KMNPPlayIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(24.0, 24.0), ^(CGContextRef ctx) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 5.5, 3.0);
		CGContextAddLineToPoint(ctx, 20.5, 12.0);
		CGContextAddLineToPoint(ctx, 5.5, 21.0);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	});
}

static UIImage *KMNPPauseIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(24.0, 24.0), ^(CGContextRef ctx) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextFillRect(ctx, CGRectMake(4.5, 3.0, 4.8, 18.0));
		CGContextFillRect(ctx, CGRectMake(14.7, 3.0, 4.8, 18.0));
	});
}

static UIImage *KMNPPreviousIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(22.0, 18.0), ^(CGContextRef ctx) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextFillRect(ctx, CGRectMake(2.0, 2.5, 2.5, 13.0));
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 4.5, 9.0);
		CGContextAddLineToPoint(ctx, 12.0, 3.0);
		CGContextAddLineToPoint(ctx, 12.0, 15.0);
		CGContextClosePath(ctx);
		CGContextMoveToPoint(ctx, 11.5, 9.0);
		CGContextAddLineToPoint(ctx, 19.0, 3.0);
		CGContextAddLineToPoint(ctx, 19.0, 15.0);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	});
}

static UIImage *KMNPNextIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(22.0, 18.0), ^(CGContextRef ctx) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 3.0, 3.0);
		CGContextAddLineToPoint(ctx, 10.5, 9.0);
		CGContextAddLineToPoint(ctx, 3.0, 15.0);
		CGContextClosePath(ctx);
		CGContextMoveToPoint(ctx, 10.0, 3.0);
		CGContextAddLineToPoint(ctx, 17.5, 9.0);
		CGContextAddLineToPoint(ctx, 10.0, 15.0);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
		CGContextFillRect(ctx, CGRectMake(17.5, 2.5, 2.5, 13.0));
	});
}

static void KMNPDrawLoopPath(CGContextRef ctx, UIColor *color) {
	CGContextSetStrokeColorWithColor(ctx, color.CGColor);
	CGContextSetFillColorWithColor(ctx, color.CGColor);
	CGContextSetLineWidth(ctx, 1.8);
	CGContextSetLineCap(ctx, kCGLineCapRound);
	CGContextSetLineJoin(ctx, kCGLineJoinRound);

	// Top branch -> right arrow.
	CGContextBeginPath(ctx);
	CGContextMoveToPoint(ctx, 3.0, 8.5);
	CGContextAddLineToPoint(ctx, 3.0, 6.2);
	CGContextAddQuadCurveToPoint(ctx, 3.0, 4.5, 5.0, 4.5);
	CGContextAddLineToPoint(ctx, 15.0, 4.5);
	CGContextStrokePath(ctx);

	CGContextBeginPath(ctx);
	CGContextMoveToPoint(ctx, 14.0, 2.0);
	CGContextAddLineToPoint(ctx, 18.0, 4.5);
	CGContextAddLineToPoint(ctx, 14.0, 7.0);
	CGContextClosePath(ctx);
	CGContextFillPath(ctx);

	// Bottom branch -> left arrow.
	CGContextBeginPath(ctx);
	CGContextMoveToPoint(ctx, 17.0, 11.5);
	CGContextAddLineToPoint(ctx, 17.0, 13.8);
	CGContextAddQuadCurveToPoint(ctx, 17.0, 15.5, 15.0, 15.5);
	CGContextAddLineToPoint(ctx, 5.0, 15.5);
	CGContextStrokePath(ctx);

	CGContextBeginPath(ctx);
	CGContextMoveToPoint(ctx, 6.0, 13.0);
	CGContextAddLineToPoint(ctx, 2.0, 15.5);
	CGContextAddLineToPoint(ctx, 6.0, 18.0);
	CGContextClosePath(ctx);
	CGContextFillPath(ctx);
}

static UIImage *KMNPSequentialIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(20.0, 20.0), ^(CGContextRef ctx) {
		KMNPDrawLoopPath(ctx, color);
	});
}

static UIImage *KMNPRepeatOneIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(20.0, 20.0), ^(CGContextRef ctx) {
		KMNPDrawLoopPath(ctx, color);
		// Crisp vector numeral '1' centered inside the loop.
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextFillRect(ctx, CGRectMake(9.2, 7.0, 1.8, 6.0));
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 7.8, 8.6);
		CGContextAddLineToPoint(ctx, 9.4, 7.0);
		CGContextAddLineToPoint(ctx, 11.0, 7.0);
		CGContextAddLineToPoint(ctx, 11.0, 8.6);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	});
}

static UIImage *KMNPShuffleIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(20.0, 20.0), ^(CGContextRef ctx) {
		CGContextSetStrokeColorWithColor(ctx, color.CGColor);
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextSetLineWidth(ctx, 1.8);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextSetLineJoin(ctx, kCGLineJoinRound);

		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 2.5, 5.5);
		CGContextAddLineToPoint(ctx, 6.8, 5.5);
		CGContextAddLineToPoint(ctx, 12.8, 14.5);
		CGContextAddLineToPoint(ctx, 15.5, 14.5);
		CGContextStrokePath(ctx);

		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 2.5, 14.5);
		CGContextAddLineToPoint(ctx, 6.8, 14.5);
		CGContextAddLineToPoint(ctx, 12.8, 5.5);
		CGContextAddLineToPoint(ctx, 15.5, 5.5);
		CGContextStrokePath(ctx);

		// Two right arrowheads.
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 14.5, 3.0);
		CGContextAddLineToPoint(ctx, 18.2, 5.5);
		CGContextAddLineToPoint(ctx, 14.5, 8.0);
		CGContextClosePath(ctx);
		CGContextMoveToPoint(ctx, 14.5, 12.0);
		CGContextAddLineToPoint(ctx, 18.2, 14.5);
		CGContextAddLineToPoint(ctx, 14.5, 17.0);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	});
}

static UIImage *KMNPTrashIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(20.0, 20.0), ^(CGContextRef ctx) {
		CGContextSetStrokeColorWithColor(ctx, color.CGColor);
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextSetLineWidth(ctx, 1.7);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextSetLineJoin(ctx, kCGLineJoinRound);

		// Handle + lid.
		CGContextFillRect(ctx, CGRectMake(7.5, 2.2, 5.0, 1.8));
		CGContextFillRect(ctx, CGRectMake(3.5, 4.5, 13.0, 2.0));

		// Can body.
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 5.2, 7.5);
		CGContextAddLineToPoint(ctx, 6.4, 17.5);
		CGContextAddLineToPoint(ctx, 13.6, 17.5);
		CGContextAddLineToPoint(ctx, 14.8, 7.5);
		CGContextStrokePath(ctx);

		// Inner vertical ribs.
		CGContextFillRect(ctx, CGRectMake(8.2, 9.5, 1.4, 5.8));
		CGContextFillRect(ctx, CGRectMake(10.6, 9.5, 1.4, 5.8));
	});
}

static void KMNPAddHeartPath(CGContextRef ctx) {
	CGContextBeginPath(ctx);
	CGContextMoveToPoint(ctx, 11.0, 17.6);
	CGContextAddCurveToPoint(ctx, 5.5, 13.8, 2.2, 10.6, 2.2, 6.8);
	CGContextAddCurveToPoint(ctx, 2.2, 4.0, 4.3, 2.2, 6.8, 2.2);
	CGContextAddCurveToPoint(ctx, 8.7, 2.2, 10.2, 3.2, 11.0, 4.8);
	CGContextAddCurveToPoint(ctx, 11.8, 3.2, 13.3, 2.2, 15.2, 2.2);
	CGContextAddCurveToPoint(ctx, 17.7, 2.2, 19.8, 4.0, 19.8, 6.8);
	CGContextAddCurveToPoint(ctx, 19.8, 10.6, 16.5, 13.8, 11.0, 17.6);
	CGContextClosePath(ctx);
}

static UIImage *KMNPHeartIcon(UIColor *color, BOOL filled) {
	return KMNPImageWithSize(CGSizeMake(22.0, 20.0), ^(CGContextRef ctx) {
		KMNPAddHeartPath(ctx);
		if (filled) {
			CGContextSetFillColorWithColor(ctx, color.CGColor);
			CGContextFillPath(ctx);
		} else {
			CGContextSetStrokeColorWithColor(ctx, color.CGColor);
			CGContextSetLineWidth(ctx, 2.0);
			CGContextSetLineJoin(ctx, kCGLineJoinRound);
			CGContextStrokePath(ctx);
		}
	});
}

static UIImage *KMNPClockIcon(UIColor *color) {
	return KMNPImageWithSize(CGSizeMake(20.0, 20.0), ^(CGContextRef ctx) {
		CGContextSetStrokeColorWithColor(ctx, color.CGColor);
		CGContextSetLineWidth(ctx, 1.8);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextSetLineJoin(ctx, kCGLineJoinRound);
		CGContextStrokeEllipseInRect(ctx, CGRectMake(2.5, 2.5, 15.0, 15.0));
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 10.0, 5.8);
		CGContextAddLineToPoint(ctx, 10.0, 10.0);
		CGContextAddLineToPoint(ctx, 13.2, 12.2);
		CGContextStrokePath(ctx);
	});
}

#pragma mark - Lyric cell

@interface KMLyricRowCell : UITableViewCell
@property (nonatomic, strong) UILabel *originalLabel;
@property (nonatomic, strong) UILabel *translationLabel;
- (void)configureWithLine:(KMLyricLine *)line active:(BOOL)active showTranslation:(BOOL)showTrans;
@end

@implementation KMLyricRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = KMColorPlayerBackground();
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = KMColorPlayerBackground();
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_originalLabel = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 6.0, kKMScreenWidth - 24.0, 28.0)];
		_originalLabel.opaque = YES;
		_originalLabel.backgroundColor = KMColorPlayerBackground();
		_originalLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_originalLabel.textAlignment = NSTextAlignmentCenter;
		_originalLabel.font = [UIFont systemFontOfSize:16.0];
		_originalLabel.textColor = KMColorText();
		_originalLabel.numberOfLines = 1;
		_originalLabel.adjustsFontSizeToFitWidth = YES;
		_originalLabel.minimumScaleFactor = 0.68;
		_originalLabel.baselineAdjustment = UIBaselineAdjustmentAlignCenters;
		_originalLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_originalLabel];

		_translationLabel = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 32.0, kKMScreenWidth - 24.0, 19.0)];
		_translationLabel.opaque = YES;
		_translationLabel.backgroundColor = KMColorPlayerBackground();
		_translationLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		_translationLabel.textAlignment = NSTextAlignmentCenter;
		_translationLabel.font = [UIFont systemFontOfSize:13.0];
		_translationLabel.textColor = KMColorSubText();
		_translationLabel.numberOfLines = 1;
		_translationLabel.adjustsFontSizeToFitWidth = YES;
		_translationLabel.minimumScaleFactor = 0.75;
		_translationLabel.baselineAdjustment = UIBaselineAdjustmentAlignCenters;
		_translationLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_translationLabel];
	}
	return self;
}

- (void)configureWithLine:(KMLyricLine *)line active:(BOOL)active showTranslation:(BOOL)showTrans {
	self.originalLabel.text = line.text ?: @"";
	self.originalLabel.font = active ? [UIFont boldSystemFontOfSize:19.0] : [UIFont systemFontOfSize:16.0];
	self.originalLabel.textColor = active ? KMColorAccent() : KMColorText();

	if (showTrans) {
		self.originalLabel.frame = CGRectMake(12.0, 4.0, kKMScreenWidth - 24.0, 27.0);
		if ([line.translation length] > 0) {
			self.translationLabel.hidden = NO;
			self.translationLabel.text = line.translation;
			self.translationLabel.textColor = active ? KMColorAccent() : KMColorSubText();
		} else {
			self.translationLabel.hidden = YES;
			self.translationLabel.text = @"";
		}
	} else {
		// Vertically center original lyric inside 40pt row when no translation is shown.
		self.originalLabel.frame = CGRectMake(12.0, 6.0, kKMScreenWidth - 24.0, 28.0);
		self.translationLabel.hidden = YES;
		self.translationLabel.text = @"";
	}
}

@end

#pragma mark - Now Playing VC

@interface KMNowPlayingVC () <UITableViewDataSource, UITableViewDelegate, UIActionSheetDelegate>
@property (nonatomic, readwrite) KMImageView *coverView;
@property (nonatomic, strong) UIButton *coverTapButton;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *currentLyricLabel;
@property (nonatomic, strong) UILabel *nextLyricLabel;
@property (nonatomic, strong) UILabel *lyricHintLabel;
@property (nonatomic, strong) UIButton *lyricPreviewTap;

@property (nonatomic, strong) UIView *lyricsTopBar;
@property (nonatomic, strong) UIButton *backToCoverButton;
@property (nonatomic, readwrite) UIButton *translationButton;
@property (nonatomic, readwrite) UITableView *lyricTableView;
@property (nonatomic, strong) UILabel *noLyricsLabel;

@property (nonatomic, readwrite) UISlider *progressSlider;
@property (nonatomic, strong) UILabel *elapsedLabel;
@property (nonatomic, strong) UILabel *sourceLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) UIActivityIndicatorView *loadingIndicator;
@property (nonatomic, strong) UIBarButtonItem *queueItem;
@property (nonatomic, strong) UIBarButtonItem *sleepTimerItem;
@property (nonatomic, weak) UIActionSheet *activeSleepSheet;

@property (nonatomic, readwrite) UIButton *modeOrTrashButton;
@property (nonatomic, strong) UIButton *previousButton;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, readwrite) UIButton *likeButton;

@property (nonatomic, strong) UIImage *playIcon;
@property (nonatomic, strong) UIImage *pauseIcon;
@property (nonatomic, strong) UIImage *previousIcon;
@property (nonatomic, strong) UIImage *previousDisabledIcon;
@property (nonatomic, strong) UIImage *nextIcon;
@property (nonatomic, strong) UIImage *sequentialIcon;
@property (nonatomic, strong) UIImage *repeatOneIcon;
@property (nonatomic, strong) UIImage *shuffleIcon;
@property (nonatomic, strong) UIImage *trashIcon;
@property (nonatomic, strong) UIImage *heartOutlineIcon;
@property (nonatomic, strong) UIImage *heartFilledIcon;
@property (nonatomic, strong) UIImage *heartDisabledIcon;

@property (nonatomic, strong) KMImageRequest *coverRequest;
@property (nonatomic, strong) NSTimer *progressTimer;
@property (nonatomic, assign) BOOL dragging;
@property (nonatomic, copy) NSString *coverTrackKey;
@property (nonatomic, readwrite) BOOL showingLyrics;
@property (nonatomic, assign) NSUInteger highlightedLyricRow;
@property (nonatomic, assign) NSUInteger scrolledLyricRow;
@end

@implementation KMNowPlayingVC

- (void)dealloc {
	self.activeSleepSheet.delegate = nil;
	[self.coverRequest cancel];
	[self.progressTimer invalidate];
	self.coverView.image = nil;
	self.lyricTableView.dataSource = nil;
	self.lyricTableView.delegate = nil;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	self.view.opaque = YES;
	self.view.backgroundColor = KMColorPlayerBackground();
	self.highlightedLyricRow = NSNotFound;
	self.scrolledLyricRow = NSNotFound;
	self.showingLyrics = NO;

	self.title = @"正在播放";
	self.navigationItem.backBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"返回"
										 style:UIBarButtonItemStylePlain
										target:nil
										action:nil];
	self.navigationItem.leftBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"关闭"
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(close)];
	self.queueItem =
		[[UIBarButtonItem alloc] initWithTitle:@"队列"
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(showQueue)];
	self.sleepTimerItem =
		[[UIBarButtonItem alloc] initWithImage:KMNPClockIcon([UIColor whiteColor])
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(showSleepTimerSheet)];
	self.sleepTimerItem.accessibilityLabel = @"定时停止";
	self.navigationItem.rightBarButtonItems = @[self.queueItem, self.sleepTimerItem];

	[self buildCoverArea];
	[self buildFullLyricsArea];
	[self buildProgress];
	[self buildControls];
	[self updateViewModeVisibility];

	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(handleTrackChange:) name:kKMPlayerTrackDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleStateChange:) name:kKMPlayerStateDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleLyricChange:) name:kKMPlayerLyricDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleItemReady:) name:kKMPlayerItemDidBecomeReadyNotification object:nil];
	[nc addObserver:self selector:@selector(handleArtworkChange:) name:kKMPlayerArtworkDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleLikedChange:) name:kKMLikedTracksDidChangeNotification object:nil];
	[nc addObserver:self selector:@selector(handleSleepTimerChange:) name:kKMPlayerSleepTimerDidChangeNotification object:nil];

	[self refreshAll];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self updateTranslationButtonTitle];
	[self refreshLyricTableRowHeight];
	[self refreshAll];
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	[self startProgressTimer];
}

- (void)viewWillDisappear:(BOOL)animated {
	[super viewWillDisappear:animated];
	[self.progressTimer invalidate];
	self.progressTimer = nil;
}

#pragma mark - Build

- (void)buildCoverArea {
	self.coverView = [[KMImageView alloc] initWithFrame:
		CGRectMake((kKMScreenWidth - kKMPlayerCoverSize) / 2.0, 14.0,
				   kKMPlayerCoverSize, kKMPlayerCoverSize)];
	self.coverView.opaque = YES;
	self.coverView.backgroundColor = KMColorSeparator();
	self.coverView.contentMode = UIViewContentModeScaleToFill;
	[self.view addSubview:self.coverView];

	self.coverTapButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.coverTapButton.frame = self.coverView.frame;
	self.coverTapButton.backgroundColor = [UIColor clearColor];
	self.coverTapButton.opaque = NO;
	[self.coverTapButton addTarget:self
							action:@selector(toggleLyricsMode)
				  forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.coverTapButton];

	self.artistLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(12.0, 222.0, kKMScreenWidth - 24.0, 18.0)];
	self.artistLabel.opaque = YES;
	self.artistLabel.backgroundColor = KMColorPlayerBackground();
	self.artistLabel.font = [UIFont systemFontOfSize:12.0];
	self.artistLabel.textColor = KMColorSubText();
	self.artistLabel.textAlignment = NSTextAlignmentCenter;
	self.artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.artistLabel];

	self.currentLyricLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(12.0, 246.0, kKMScreenWidth - 24.0, 20.0)];
	self.currentLyricLabel.opaque = YES;
	self.currentLyricLabel.backgroundColor = KMColorPlayerBackground();
	self.currentLyricLabel.font = [UIFont boldSystemFontOfSize:14.0];
	self.currentLyricLabel.textColor = KMColorText();
	self.currentLyricLabel.textAlignment = NSTextAlignmentCenter;
	self.currentLyricLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.currentLyricLabel];

	self.nextLyricLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(12.0, 268.0, kKMScreenWidth - 24.0, 16.0)];
	self.nextLyricLabel.opaque = YES;
	self.nextLyricLabel.backgroundColor = KMColorPlayerBackground();
	self.nextLyricLabel.font = [UIFont systemFontOfSize:12.0];
	self.nextLyricLabel.textColor = KMColorSubText();
	self.nextLyricLabel.textAlignment = NSTextAlignmentCenter;
	self.nextLyricLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.nextLyricLabel];

	self.lyricHintLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(12.0, 288.0, kKMScreenWidth - 24.0, 14.0)];
	self.lyricHintLabel.opaque = YES;
	self.lyricHintLabel.backgroundColor = KMColorPlayerBackground();
	self.lyricHintLabel.font = [UIFont systemFontOfSize:10.0];
	self.lyricHintLabel.textColor = KMColorSubText();
	self.lyricHintLabel.textAlignment = NSTextAlignmentCenter;
	self.lyricHintLabel.text = @"轻点封面或歌词查看全部歌词";
	[self.view addSubview:self.lyricHintLabel];

	self.lyricPreviewTap = [UIButton buttonWithType:UIButtonTypeCustom];
	self.lyricPreviewTap.frame = CGRectMake(0.0, 244.0, kKMScreenWidth, 62.0);
	self.lyricPreviewTap.backgroundColor = [UIColor clearColor];
	self.lyricPreviewTap.opaque = NO;
	[self.lyricPreviewTap addTarget:self
							 action:@selector(toggleLyricsMode)
				   forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:self.lyricPreviewTap];
}

- (void)buildFullLyricsArea {
	self.lyricsTopBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 4.0, kKMScreenWidth, 30.0)];
	self.lyricsTopBar.opaque = YES;
	self.lyricsTopBar.backgroundColor = KMColorPlayerBackground();
	[self.view addSubview:self.lyricsTopBar];

	self.backToCoverButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.backToCoverButton.frame = CGRectMake(12.0, 1.0, 84.0, 28.0);
	self.backToCoverButton.opaque = YES;
	self.backToCoverButton.backgroundColor = KMColorPlayerBackground();
	[self.backToCoverButton setTitle:@"返回封面" forState:UIControlStateNormal];
	[self.backToCoverButton addTarget:self
							   action:@selector(toggleLyricsMode)
					 forControlEvents:UIControlEventTouchUpInside];
	[self.lyricsTopBar addSubview:self.backToCoverButton];

	self.translationButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.translationButton.frame = CGRectMake(kKMScreenWidth - 100.0, 1.0, 88.0, 28.0);
	self.translationButton.opaque = YES;
	self.translationButton.backgroundColor = KMColorPlayerBackground();
	[self.translationButton addTarget:self
							   action:@selector(toggleTranslation)
					 forControlEvents:UIControlEventTouchUpInside];
	[self.lyricsTopBar addSubview:self.translationButton];
	[self updateTranslationButtonTitle];

	self.lyricTableView = [[UITableView alloc] initWithFrame:CGRectMake(0.0, 36.0, kKMScreenWidth, 272.0)
													   style:UITableViewStylePlain];
	self.lyricTableView.opaque = YES;
	self.lyricTableView.backgroundColor = KMColorPlayerBackground();
	self.lyricTableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	self.lyricTableView.allowsSelection = NO;
	self.lyricTableView.dataSource = self;
	self.lyricTableView.delegate = self;
	[self.lyricTableView registerClass:[KMLyricRowCell class]
				forCellReuseIdentifier:@"KMLyricRowCell"];
	[self refreshLyricTableRowHeight];
	[self.view addSubview:self.lyricTableView];

	self.noLyricsLabel = [[UILabel alloc] initWithFrame:self.lyricTableView.frame];
	self.noLyricsLabel.opaque = YES;
	self.noLyricsLabel.backgroundColor = KMColorPlayerBackground();
	self.noLyricsLabel.textColor = KMColorSubText();
	self.noLyricsLabel.font = [UIFont systemFontOfSize:14.0];
	self.noLyricsLabel.textAlignment = NSTextAlignmentCenter;
	self.noLyricsLabel.text = @"暂无歌词";
	self.noLyricsLabel.hidden = YES;
	[self.view addSubview:self.noLyricsLabel];
}

- (void)buildProgress {
	self.progressSlider = [[UISlider alloc] initWithFrame:
		CGRectMake(12.0, 314.0, kKMScreenWidth - 24.0, 22.0)];
	self.progressSlider.opaque = YES;
	self.progressSlider.backgroundColor = KMColorPlayerBackground();
	self.progressSlider.continuous = YES;
	self.progressSlider.minimumValue = 0.0;
	self.progressSlider.maximumValue = 1.0;
	self.progressSlider.value = 0.0;
	[self.progressSlider addTarget:self action:@selector(sliderTouchDown) forControlEvents:UIControlEventTouchDown];
	[self.progressSlider addTarget:self action:@selector(sliderValueChanged) forControlEvents:UIControlEventValueChanged];
	[self.progressSlider addTarget:self action:@selector(sliderReleased) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside];
	[self.view addSubview:self.progressSlider];

	self.elapsedLabel = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 340.0, 48.0, 16.0)];
	self.elapsedLabel.opaque = YES;
	self.elapsedLabel.backgroundColor = KMColorPlayerBackground();
	self.elapsedLabel.font = [UIFont systemFontOfSize:11.0];
	self.elapsedLabel.textColor = KMColorSubText();
	self.elapsedLabel.text = @"0:00";
	[self.view addSubview:self.elapsedLabel];

	self.sourceLabel = [[UILabel alloc] initWithFrame:CGRectMake(62.0, 340.0, 196.0, 16.0)];
	self.sourceLabel.opaque = YES;
	self.sourceLabel.backgroundColor = KMColorPlayerBackground();
	self.sourceLabel.font = [UIFont systemFontOfSize:10.0];
	self.sourceLabel.textColor = KMColorSubText();
	self.sourceLabel.textAlignment = NSTextAlignmentCenter;
	self.sourceLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	[self.view addSubview:self.sourceLabel];

	self.durationLabel = [[UILabel alloc] initWithFrame:CGRectMake(kKMScreenWidth - 60.0, 340.0, 48.0, 16.0)];
	self.durationLabel.opaque = YES;
	self.durationLabel.backgroundColor = KMColorPlayerBackground();
	self.durationLabel.font = [UIFont systemFontOfSize:11.0];
	self.durationLabel.textColor = KMColorSubText();
	self.durationLabel.textAlignment = NSTextAlignmentRight;
	self.durationLabel.text = @"--:--";
	[self.view addSubview:self.durationLabel];

	self.loadingIndicator = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
	self.loadingIndicator.center = CGPointMake(74.0, 348.0);
	self.loadingIndicator.hidesWhenStopped = YES;
	self.loadingIndicator.userInteractionEnabled = NO;
	[self.view addSubview:self.loadingIndicator];
}

- (UIButton *)iconButtonWithFrame:(CGRect)frame action:(SEL)action {
	UIButton *button = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	button.frame = frame;
	button.opaque = YES;
	button.backgroundColor = KMColorPlayerBackground();
	[button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:button];
	return button;
}

- (void)prepareControlIcons {
	UIColor *ink = KMColorText();
	UIColor *disabledInk = [UIColor colorWithRed:0.10 green:0.10 blue:0.12 alpha:0.32];
	UIColor *heartStroke = [UIColor colorWithRed:0.23 green:0.23 blue:0.25 alpha:1.0];
	UIColor *fmTrashColor = [UIColor colorWithRed:0.851 green:0.212 blue:0.243 alpha:1.0];

	self.playIcon = KMNPPlayIcon(ink);
	self.pauseIcon = KMNPPauseIcon(ink);
	self.previousIcon = KMNPPreviousIcon(ink);
	self.previousDisabledIcon = KMNPPreviousIcon(disabledInk);
	self.nextIcon = KMNPNextIcon(ink);
	self.sequentialIcon = KMNPSequentialIcon(ink);
	self.repeatOneIcon = KMNPRepeatOneIcon(ink);
	self.shuffleIcon = KMNPShuffleIcon(ink);
	self.trashIcon = KMNPTrashIcon(fmTrashColor);
	self.heartOutlineIcon = KMNPHeartIcon(heartStroke, NO);
	self.heartFilledIcon = KMNPHeartIcon(KMColorHeart(), YES);
	self.heartDisabledIcon = KMNPHeartIcon(disabledInk, NO);
}

- (void)buildControls {
	[self prepareControlIcons];

	// Symmetrical 5-button transport bar with enlarged center play/pause.
	CGFloat sideY = 366.0;
	CGFloat sideH = 38.0;
	self.modeOrTrashButton = [self iconButtonWithFrame:CGRectMake(10.0, sideY, 50.0, sideH)
												action:@selector(handleModeOrTrash)];
	self.previousButton = [self iconButtonWithFrame:CGRectMake(64.0, sideY, 54.0, sideH)
											 action:@selector(previousTrack)];
	[self.previousButton setImage:self.previousIcon forState:UIControlStateNormal];
	[self.previousButton setImage:self.previousDisabledIcon forState:UIControlStateDisabled];
	self.previousButton.accessibilityLabel = @"上一曲";

	self.playButton = [self iconButtonWithFrame:CGRectMake(124.0, 363.0, 72.0, 44.0)
										 action:@selector(togglePlay)];
	self.nextButton = [self iconButtonWithFrame:CGRectMake(202.0, sideY, 54.0, sideH)
										 action:@selector(nextTrack)];
	[self.nextButton setImage:self.nextIcon forState:UIControlStateNormal];
	self.nextButton.accessibilityLabel = @"下一曲";

	self.likeButton = [self iconButtonWithFrame:CGRectMake(260.0, sideY, 50.0, sideH)
										 action:@selector(toggleLike)];
	[self.likeButton setImage:self.heartDisabledIcon forState:UIControlStateDisabled];
}

- (void)updateViewModeVisibility {
	BOOL lyrics = self.showingLyrics;
	self.coverView.hidden = lyrics;
	self.coverTapButton.hidden = lyrics;
	self.artistLabel.hidden = lyrics;
	self.currentLyricLabel.hidden = lyrics;
	self.nextLyricLabel.hidden = lyrics;
	self.lyricHintLabel.hidden = lyrics;
	self.lyricPreviewTap.hidden = lyrics;

	self.lyricsTopBar.hidden = !lyrics;
	self.lyricTableView.hidden = !lyrics;
	if (!lyrics) {
		self.noLyricsLabel.hidden = YES;
	} else {
		self.noLyricsLabel.hidden = ([[[KMPlayerManager shared] lyricIndex] count] > 0);
	}
}

- (void)updateTranslationButtonTitle {
	BOOL on = [[KMAPIClient sharedClient] showLyricTranslation];
	[self.translationButton setTitle:(on ? @"译文: 开" : @"译文: 关")
							forState:UIControlStateNormal];
}

- (BOOL)effectiveShowTranslationInTable {
	return [[KMAPIClient sharedClient] showLyricTranslation]
		&& [[[KMPlayerManager shared] lyricIndex] hasTranslations];
}

- (void)refreshLyricTableRowHeight {
	BOOL showTrans = [self effectiveShowTranslationInTable];
	CGFloat targetHeight = showTrans ? kKMLyricRowHeightTrans : kKMLyricRowHeightPlain;
	if (self.lyricTableView.rowHeight != targetHeight) {
		self.lyricTableView.rowHeight = targetHeight;
	}
}

#pragma mark - Refresh

- (void)refreshAll {
	[self refreshCover];
	[self refreshControls];
	[self refreshLikeButton];
	[self refreshLyrics];
	[self refreshProgress];
}

- (void)refreshCover {
	KMTrack *track = [[KMPlayerManager shared] currentTrack];
	if (track == nil) {
		[self.coverRequest cancel];
		self.coverRequest = nil;
		self.coverView.image = nil;
		self.coverTrackKey = nil;
		return;
	}
	NSString *targetKey = [track trackIdString];
	if ([self.coverTrackKey isEqualToString:targetKey] && self.coverView.image != nil) {
		return;
	}

	[self.coverRequest cancel];
	self.coverRequest = nil;
	self.coverView.image = nil;
	self.coverTrackKey = targetKey;

	// Reuse the single 400x400 cover held by KMPlayerManager if already decoded.
	UIImage *sharedArtwork = [[KMPlayerManager shared] currentArtworkForTrack:track];
	if (sharedArtwork != nil) {
		self.coverView.image = sharedArtwork;
		return;
	}

	__weak KMNowPlayingVC *weakSelf = self;
	void (^applyCover)(UIImage *) = ^(UIImage *image) {
		KMNowPlayingVC *strongSelf = weakSelf;
		if (strongSelf == nil || image == nil) {
			return;
		}
		if (![strongSelf.coverTrackKey isEqualToString:targetKey]) {
			return;
		}
		strongSelf.coverView.image = image;
		[[KMPlayerManager shared] adoptArtwork:image forTrack:track];
	};

	if (track.isLocal) {
		if (track.localPersistentID == nil) {
			return;
		}
		UIImage *cachedLocal = [[KMImageLoader shared] cachedLocalArtworkForPersistentID:track.localPersistentID
																			   pixelSize:kKMPlayerCoverPixelSize];
		if (cachedLocal != nil) {
			self.coverView.image = cachedLocal;
			[[KMPlayerManager shared] adoptArtwork:cachedLocal forTrack:track];
			return;
		}
		self.coverRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:track.localPersistentID
																		  pixelSize:kKMPlayerCoverPixelSize
																		 completion:applyCover];
		return;
	}

	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:track.coverLargePath
													   size:kKMPlayerCoverPixelSize];
	if (url == nil) {
		return;
	}
	UIImage *cachedLarge = [[KMImageLoader shared] cachedImageForURL:url];
	if (cachedLarge != nil) {
		self.coverView.image = cachedLarge;
		[[KMPlayerManager shared] adoptArtwork:cachedLarge forTrack:track];
		return;
	}

	self.coverRequest = [[KMImageLoader shared] loadImageWithURL:url completion:applyCover];
}

- (NSString *)formattedSourceLabelForPlayer:(KMPlayerManager *)player track:(KMTrack *)track {
	if (track == nil) {
		return @"";
	}
	NSString *baseLabel = @"";
	if (track.isLocal) {
		baseLabel = ([player.lyricSourceLabel length] > 0)
			? player.lyricSourceLabel
			: @"本地音乐";
	} else {
		NSString *raw = player.currentAudioSource ?: @"";
		NSInteger br = player.currentAudioBitrate;
		NSInteger kbps = (br > 0) ? ((br + 500) / 1000) : 0;

		NSString *qualityLabel = @"";
		if ([raw length] > 0) {
			if ([raw hasPrefix:@"trial:"]) {
				qualityLabel = @"试听片段";
			} else if ([raw hasPrefix:@"unblock:"]) {
				qualityLabel = @"解灰 MP3";
			} else if (track.isCloud) {
				qualityLabel = @"云盘 MP3";
			} else if (kbps > 0 && kbps <= 96) {
				qualityLabel = [NSString stringWithFormat:@"省流 %ldk", (long)kbps];
			} else if (kbps >= 256) {
				qualityLabel = [NSString stringWithFormat:@"高品 %ldk", (long)kbps];
			} else if (kbps > 0) {
				qualityLabel = [NSString stringWithFormat:@"标准 %ldk", (long)kbps];
			} else {
				qualityLabel = @"标准 MP3";
			}
		} else if (track.isCloud) {
			qualityLabel = @"云盘 MP3";
		}

		if (player.isFMMode) {
			baseLabel = ([qualityLabel length] > 0)
				? [NSString stringWithFormat:@"私人 FM · %@", qualityLabel]
				: @"私人 FM";
		} else {
			baseLabel = qualityLabel;
		}
	}

	if (player.isLoading) {
		baseLabel = ([baseLabel length] > 0)
			? [NSString stringWithFormat:@"%@ · 正在缓冲…", baseLabel]
			: @"正在缓冲…";
	}

	if (player.sleepTimerMode == KMSleepTimerCountdown && player.sleepRemainingSeconds > 0) {
		NSInteger rem = player.sleepRemainingSeconds;
		NSString *sleepTag = [NSString stringWithFormat:@"%02ld:%02ld", (long)(rem / 60), (long)(rem % 60)];
		baseLabel = ([baseLabel length] > 0)
			? [NSString stringWithFormat:@"%@ · %@", baseLabel, sleepTag]
			: sleepTag;
	} else if (player.sleepTimerMode == KMSleepTimerAfterCurrentTrack) {
		baseLabel = ([baseLabel length] > 0)
			? [NSString stringWithFormat:@"%@ · 播完停", baseLabel]
			: @"播完停";
	}
	return baseLabel;
}

- (void)refreshControls {
	KMPlayerManager *player = [KMPlayerManager shared];
	BOOL playing = [player isPlaying];
	[self.playButton setImage:(playing ? self.pauseIcon : self.playIcon)
					 forState:UIControlStateNormal];
	self.playButton.accessibilityLabel = playing ? @"暂停" : @"播放";

	if (player.isFMMode) {
		[self.modeOrTrashButton setImage:self.trashIcon forState:UIControlStateNormal];
		self.modeOrTrashButton.accessibilityLabel = @"不喜欢";
		self.previousButton.enabled = NO;
	} else {
		self.previousButton.enabled = YES;
		UIImage *modeImage = self.sequentialIcon;
		NSString *modeLabel = @"顺序";
		switch ([player playbackMode]) {
			case KMPlaybackModeSequential:
				modeImage = self.sequentialIcon;
				modeLabel = @"顺序";
				break;
			case KMPlaybackModeRepeatOne:
				modeImage = self.repeatOneIcon;
				modeLabel = @"单曲";
				break;
			case KMPlaybackModeShuffle:
				modeImage = self.shuffleIcon;
				modeLabel = @"随机";
				break;
		}
		[self.modeOrTrashButton setImage:modeImage forState:UIControlStateNormal];
		self.modeOrTrashButton.accessibilityLabel = modeLabel;
	}

	KMTrack *track = [player currentTrack];
	self.title = track != nil ? track.name : @"正在播放";
	if (track != nil) {
		self.artistLabel.text = ([track.album length] > 0)
			? [NSString stringWithFormat:@"%@ · %@", track.artist, track.album]
			: (track.artist ?: @"");
	} else {
		self.artistLabel.text = @"";
	}
	self.sourceLabel.text = [self formattedSourceLabelForPlayer:player track:track];
	if (player.isLoading) {
		[self.loadingIndicator startAnimating];
	} else {
		[self.loadingIndicator stopAnimating];
	}
}

- (void)refreshLikeButton {
	KMTrack *track = [[KMPlayerManager shared] currentTrack];
	if (track == nil || track.isLocal) {
		[self.likeButton setImage:self.heartDisabledIcon forState:UIControlStateNormal];
		self.likeButton.accessibilityLabel = track.isLocal ? @"本地曲目不支持在线红心" : @"喜欢";
		self.likeButton.enabled = NO;
		return;
	}
	self.likeButton.enabled = YES;
	BOOL liked = [[KMAPIClient sharedClient] isTrackLiked:track.trackId];
	[self.likeButton setImage:(liked ? self.heartFilledIcon : self.heartOutlineIcon)
					 forState:UIControlStateNormal];
	self.likeButton.accessibilityLabel = liked ? @"取消喜欢" : @"喜欢";
}

- (void)refreshLyrics {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];
	KMLyricIndex *index = [player lyricIndex];
	NSString *emptyText = track.isLocal ? @"未找到本地歌词" : @"暂无歌词";
	self.noLyricsLabel.text = emptyText;

	if (index.isUntimed && [index count] > 0) {
		KMLyricLine *firstLine = [index lineAtIndex:0];
		KMLyricLine *secondLine = ([index count] > 1) ? [index lineAtIndex:1] : nil;
		self.currentLyricLabel.text = firstLine.text ?: @"";
		self.nextLyricLabel.text = secondLine.text ?: @"";
		self.highlightedLyricRow = NSNotFound;
		if (self.showingLyrics) {
			self.noLyricsLabel.hidden = YES;
			[self refreshVisibleLyricHighlights];
		}
		return;
	}

	NSInteger timeMs = (NSInteger)([player currentTime] * 1000.0);
	NSString *current = [index currentTextForTimeMs:timeMs];
	NSString *translation = [index currentTranslationForTimeMs:timeMs];
	NSString *next = [index nextTextForTimeMs:timeMs];
	BOOL showTrans = [[KMAPIClient sharedClient] showLyricTranslation];

	if ([current length] == 0) {
		self.currentLyricLabel.text = ([index count] == 0) ? emptyText : @"";
	} else if (showTrans && [translation length] > 0) {
		self.currentLyricLabel.text = [NSString stringWithFormat:@"%@  %@", current, translation];
	} else {
		self.currentLyricLabel.text = current;
	}
	self.nextLyricLabel.text = next ?: @"";

	NSUInteger activeRow = [index indexForTimeMs:timeMs];
	if (self.showingLyrics) {
		self.noLyricsLabel.hidden = ([index count] > 0);
		if (activeRow != self.highlightedLyricRow) {
			self.highlightedLyricRow = activeRow;
			[self refreshVisibleLyricHighlights];
		}
		[self scrollToActiveLyricIfNeededAnimated:YES];
	} else {
		self.highlightedLyricRow = activeRow;
	}
}

- (void)scrollToActiveLyricIfNeededAnimated:(BOOL)animated {
	if (!self.showingLyrics) {
		return;
	}
	KMLyricIndex *index = [[KMPlayerManager shared] lyricIndex];
	NSUInteger active = self.highlightedLyricRow;
	if (active == NSNotFound || active >= [index count] || active == self.scrolledLyricRow) {
		return;
	}
	self.scrolledLyricRow = active;
	NSIndexPath *path = [NSIndexPath indexPathForRow:(NSInteger)active inSection:0];
	[self.lyricTableView scrollToRowAtIndexPath:path
							   atScrollPosition:UITableViewScrollPositionMiddle
									   animated:animated];
}

- (void)refreshVisibleLyricHighlights {
	KMLyricIndex *index = [[KMPlayerManager shared] lyricIndex];
	BOOL showTrans = [self effectiveShowTranslationInTable];
	for (UITableViewCell *cell in [self.lyricTableView visibleCells]) {
		if (![cell isKindOfClass:[KMLyricRowCell class]]) continue;
		NSIndexPath *path = [self.lyricTableView indexPathForCell:cell];
		if (path == nil) continue;
		KMLyricLine *line = [index lineAtIndex:(NSUInteger)path.row];
		if (line != nil) {
			[(KMLyricRowCell *)cell configureWithLine:line
											   active:((NSUInteger)path.row == self.highlightedLyricRow)
									  showTranslation:showTrans];
		}
	}
}

- (void)refreshProgress {
	if (self.dragging) {
		return;
	}
	KMPlayerManager *player = [KMPlayerManager shared];
	NSTimeInterval duration = [player duration];
	NSTimeInterval elapsed = [player currentTime];

	self.durationLabel.text = KMFormatDuration((NSInteger)(duration * 1000.0));
	self.elapsedLabel.text = KMFormatDuration((NSInteger)(elapsed * 1000.0));
	self.progressSlider.value = (duration > 0.0) ? (CGFloat)(elapsed / duration) : 0.0;
}

- (void)startProgressTimer {
	if (self.progressTimer != nil) {
		return;
	}
	self.progressTimer = [NSTimer scheduledTimerWithTimeInterval:kKMProgressTimerInterval
														  target:self
														selector:@selector(handleProgressTick)
														userInfo:nil
														 repeats:YES];
}

- (void)handleProgressTick {
	[self refreshProgress];
}

#pragma mark - UITableViewDataSource (Lyrics)

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[[[KMPlayerManager shared] lyricIndex] count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	KMLyricRowCell *cell = [tableView dequeueReusableCellWithIdentifier:@"KMLyricRowCell"
														   forIndexPath:indexPath];
	KMLyricIndex *index = [[KMPlayerManager shared] lyricIndex];
	KMLyricLine *line = [index lineAtIndex:(NSUInteger)indexPath.row];
	BOOL showTrans = [self effectiveShowTranslationInTable];
	if (line != nil) {
		[cell configureWithLine:line
						 active:((NSUInteger)indexPath.row == self.highlightedLyricRow)
				showTranslation:showTrans];
	}
	return cell;
}

#pragma mark - Notifications

- (void)handleTrackChange:(NSNotification *)notification {
	self.highlightedLyricRow = NSNotFound;
	self.scrolledLyricRow = NSNotFound;
	[self refreshLyricTableRowHeight];
	[self.lyricTableView reloadData];
	[self refreshAll];
}

- (void)handleStateChange:(NSNotification *)notification {
	[self refreshControls];
	[self refreshProgress];
}

- (void)handleLyricChange:(NSNotification *)notification {
	[self refreshLyricTableRowHeight];
	if (self.showingLyrics) {
		[self.lyricTableView reloadData];
	}
	[self refreshLyrics];
	[self refreshControls];
}

- (void)handleSleepTimerChange:(NSNotification *)notification {
	(void)notification;
	[self refreshControls];
}

- (void)handleItemReady:(NSNotification *)notification {
	[self refreshCover];
	[self refreshControls];
	[self refreshProgress];
}

- (void)handleArtworkChange:(NSNotification *)notification {
	KMTrack *track = [[KMPlayerManager shared] currentTrack];
	UIImage *sharedArtwork = [[KMPlayerManager shared] currentArtworkForTrack:track];
	if (sharedArtwork != nil && self.coverView.image == nil) {
		[self.coverRequest cancel];
		self.coverRequest = nil;
		self.coverTrackKey = [track trackIdString];
		self.coverView.image = sharedArtwork;
	}
}

- (void)handleLikedChange:(NSNotification *)notification {
	[self refreshLikeButton];
}

#pragma mark - Actions

- (void)close {
	[self dismissViewControllerAnimated:YES completion:nil];
}

- (void)showQueue {
	KMQueueVC *queue = [[KMQueueVC alloc] init];
	[self.navigationController pushViewController:queue animated:YES];
}

- (void)showSleepTimerSheet {
	KMPlayerManager *player = [KMPlayerManager shared];
	NSString *title = @"定时停止";
	if (player.sleepTimerMode == KMSleepTimerCountdown && player.sleepRemainingSeconds > 0) {
		NSInteger rem = player.sleepRemainingSeconds;
		title = [NSString stringWithFormat:@"定时停止 · 剩余 %02ld:%02ld",
			(long)(rem / 60), (long)(rem % 60)];
	} else if (player.sleepTimerMode == KMSleepTimerAfterCurrentTrack) {
		title = @"定时停止 · 本曲播完停止";
	}
	UIActionSheet *sheet = [[UIActionSheet alloc] initWithTitle:title
													   delegate:self
											  cancelButtonTitle:@"取消"
										 destructiveButtonTitle:nil
											  otherButtonTitles:@"关闭", @"15 分钟后", @"30 分钟后", @"60 分钟后", @"播完本曲", nil];
	self.activeSleepSheet = sheet;
	UIView *hostView = self.navigationController.view ?: self.view;
	[sheet showInView:hostView];
}

- (void)actionSheet:(UIActionSheet *)actionSheet clickedButtonAtIndex:(NSInteger)buttonIndex {
	if (buttonIndex == actionSheet.cancelButtonIndex || buttonIndex < 0) {
		return;
	}
	NSString *btnTitle = [actionSheet buttonTitleAtIndex:buttonIndex];
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([btnTitle isEqualToString:@"关闭"]) {
		[player cancelSleepTimer];
		[KMToast showMessage:@"定时停止已关闭"];
	} else if ([btnTitle isEqualToString:@"15 分钟后"]) {
		[player setSleepTimerMinutes:15];
		[KMToast showMessage:@"15 分钟后将暂停播放"];
	} else if ([btnTitle isEqualToString:@"30 分钟后"]) {
		[player setSleepTimerMinutes:30];
		[KMToast showMessage:@"30 分钟后将暂停播放"];
	} else if ([btnTitle isEqualToString:@"60 分钟后"]) {
		[player setSleepTimerMinutes:60];
		[KMToast showMessage:@"60 分钟后将暂停播放"];
	} else if ([btnTitle isEqualToString:@"播完本曲"]) {
		[player setStopAfterCurrentTrack];
		[KMToast showMessage:@"本曲播完后将暂停播放"];
	}
}

- (void)toggleLyricsMode {
	self.showingLyrics = !self.showingLyrics;
	[self updateViewModeVisibility];
	if (self.showingLyrics) {
		[self refreshLyricTableRowHeight];
		[self.lyricTableView reloadData];
		self.scrolledLyricRow = NSNotFound;
		[self refreshLyrics];
		[self scrollToActiveLyricIfNeededAnimated:NO];
	}
}

- (void)toggleTranslation {
	KMAPIClient *client = [KMAPIClient sharedClient];
	client.showLyricTranslation = !client.showLyricTranslation;
	[self updateTranslationButtonTitle];
	[self refreshLyricTableRowHeight];
	[self.lyricTableView reloadData];
	self.scrolledLyricRow = NSNotFound;
	[self refreshLyrics];
	[self scrollToActiveLyricIfNeededAnimated:NO];
}

- (void)toggleLike {
	KMTrack *track = [[KMPlayerManager shared] currentTrack];
	if (track == nil) {
		return;
	}
	if (track.isLocal) {
		[KMToast showMessage:@"本地曲目不支持在线红心"];
		return;
	}
	if (track.trackId <= 0) {
		return;
	}
	BOOL nextLiked = ![[KMAPIClient sharedClient] isTrackLiked:track.trackId];
	[[KMAPIClient sharedClient] setTrackId:track.trackId
									 liked:nextLiked
								completion:^(NSError *error) {
		if (error != nil) {
			[[KMDiagnostics shared] log:@"like %lld failed: %@",
				track.trackId, [error localizedDescription]];
			[KMToast showMessage:@"操作失败，请检查网络"];
		} else {
			[KMToast showMessage:(nextLiked ? @"已添加到我喜欢的音乐" : @"已取消喜欢")];
		}
	}];
}

- (void)handleModeOrTrash {
	if ([[KMPlayerManager shared] isFMMode]) {
		[self trashFMTrack];
	} else {
		[self toggleMode];
	}
}

- (void)trashFMTrack {
	[[KMPlayerManager shared] fmTrashCurrentTrack];
}

- (void)toggleMode {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMPlaybackMode next = KMPlaybackModeSequential;
	NSString *toastTitle = @"顺序播放";
	switch ([player playbackMode]) {
		case KMPlaybackModeSequential:
			next = KMPlaybackModeRepeatOne;
			toastTitle = @"单曲循环";
			break;
		case KMPlaybackModeRepeatOne:
			next = KMPlaybackModeShuffle;
			toastTitle = @"随机播放";
			break;
		case KMPlaybackModeShuffle:
			next = KMPlaybackModeSequential;
			toastTitle = @"顺序播放";
			break;
	}
	[player setPlaybackMode:next];
	[self refreshControls];
	[KMToast showMessage:toastTitle];
}

- (void)togglePlay {
	[[KMPlayerManager shared] togglePlayPause];
}

- (void)previousTrack {
	[[KMPlayerManager shared] playPrevious];
}

- (void)nextTrack {
	[[KMPlayerManager shared] playNext];
}

#pragma mark - Slider

- (void)sliderTouchDown {
	self.dragging = YES;
}

- (void)sliderValueChanged {
	if (!self.dragging) {
		return;
	}
	NSTimeInterval duration = [[KMPlayerManager shared] duration];
	NSTimeInterval target = duration * (NSTimeInterval)self.progressSlider.value;
	self.elapsedLabel.text = KMFormatDuration((NSInteger)(target * 1000.0));
}

- (void)sliderReleased {
	self.dragging = NO;
	NSTimeInterval duration = [[KMPlayerManager shared] duration];
	if (duration <= 0.0) {
		return;
	}
	NSTimeInterval target = duration * (NSTimeInterval)self.progressSlider.value;
	[[KMDiagnostics shared] log:@"ui: seek to %.2f of %.2f", target, duration];
	[[KMPlayerManager shared] seekToSeconds:target];
}

@end
