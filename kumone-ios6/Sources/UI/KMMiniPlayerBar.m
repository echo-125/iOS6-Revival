#import "KMMiniPlayerBar.h"

#import "KMAPIClient.h"
#import "KMImageLoader.h"
#import "KMPlayerManager.h"
#import "KMTrack.h"
#import "KMUITheme.h"

static const CGFloat kKMButtonWidth = 46.0;
static const CGFloat kKMCoverSize = 34.0;
static const CGFloat kKMCoverMargin = 6.0;
static const CGFloat kKMProgressHeight = 2.0;
static const CGFloat kKMTimeWidth = 72.0;
static const NSInteger kKMMiniCoverPixelSize = 88;

static UIColor *KMMiniColor(CGFloat r, CGFloat g, CGFloat b) {
	return [UIColor colorWithRed:(r / 255.0) green:(g / 255.0) blue:(b / 255.0) alpha:1.0];
}

static NSString *KMMiniFormatElapsed(NSInteger milliseconds) {
	if (milliseconds < 0) {
		milliseconds = 0;
	}
	NSInteger totalSeconds = milliseconds / 1000;
	return [NSString stringWithFormat:@"%ld:%02ld",
		(long)(totalSeconds / 60), (long)(totalSeconds % 60)];
}

static UIImage *KMMiniPlayIcon(UIColor *color) {
	CGSize size = CGSizeMake(16.0, 16.0);
	UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, 3.5, 2.0);
		CGContextAddLineToPoint(ctx, 13.8, 8.0);
		CGContextAddLineToPoint(ctx, 3.5, 14.0);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

static UIImage *KMMiniPauseIcon(UIColor *color) {
	CGSize size = CGSizeMake(16.0, 16.0);
	UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		CGContextSetFillColorWithColor(ctx, color.CGColor);
		CGContextFillRect(ctx, CGRectMake(3.0, 2.0, 3.4, 12.0));
		CGContextFillRect(ctx, CGRectMake(9.6, 2.0, 3.4, 12.0));
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return image;
}

@interface KMMiniPlayerBar ()
@property (nonatomic, strong) UIView *topBorderView;
@property (nonatomic, strong) UIView *progressTrackView;
@property (nonatomic, strong) UIView *progressFillView;
@property (nonatomic, strong) UIView *bottomBorderView;
@property (nonatomic, strong) KMImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIView *dividerDarkView;
@property (nonatomic, strong) UIView *dividerLightView;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIActivityIndicatorView *loadingSpinner;

@property (nonatomic, strong) UIColor *barBgColor;
@property (nonatomic, strong) UIColor *barPressedColor;
@property (nonatomic, strong) UIImage *playIcon;
@property (nonatomic, strong) UIImage *playDisabledIcon;
@property (nonatomic, strong) UIImage *pauseIcon;
@property (nonatomic, strong) KMImageRequest *coverRequest;
@property (nonatomic, copy) NSString *coverTrackKey;
@property (nonatomic, assign) double lastProgressRatio;
@end

@implementation KMMiniPlayerBar

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		_barBgColor = KMMiniColor(0xE6, 0xEB, 0xF1);      // #E6EBF1 light silver metallic
		_barPressedColor = KMMiniColor(0xD5, 0xDC, 0xE6); // #D5DCE6
		self.opaque = YES;
		self.backgroundColor = _barBgColor;

		UIColor *iconColor = KMMiniColor(0x25, 0x2A, 0x32); // #252A32
		UIColor *disabledIconColor = KMMiniColor(0x8A, 0x93, 0xA0);
		_playIcon = KMMiniPlayIcon(iconColor);
		_playDisabledIcon = KMMiniPlayIcon(disabledIconColor);
		_pauseIcon = KMMiniPauseIcon(iconColor);

		CGFloat w = frame.size.width;
		CGFloat h = frame.size.height;

		// Top 1pt sharp border separating from content above.
		_topBorderView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, w, 1.0)];
		_topBorderView.opaque = YES;
		_topBorderView.backgroundColor = KMMiniColor(0x9F, 0xA9, 0xB6); // #9FA9B6
		_topBorderView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_topBorderView];

		// 2pt iOS 6 blue progress track right below the top 1pt border.
		_progressTrackView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 1.0, w, kKMProgressHeight)];
		_progressTrackView.opaque = YES;
		_progressTrackView.backgroundColor = KMMiniColor(0xCF, 0xD7, 0xE2); // #CFD7E2
		_progressTrackView.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_progressTrackView];

		_progressFillView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 1.0, 0.0, kKMProgressHeight)];
		_progressFillView.opaque = YES;
		_progressFillView.backgroundColor = KMMiniColor(0x2B, 0x7D, 0xE9); // #2B7DE9
		[self addSubview:_progressFillView];

		_bottomBorderView = [[UIView alloc] initWithFrame:CGRectMake(0.0, h - 1.0, w, 1.0)];
		_bottomBorderView.opaque = YES;
		_bottomBorderView.backgroundColor = KMMiniColor(0xBA, 0xC2, 0xCC); // #BAC2CC
		_bottomBorderView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
		[self addSubview:_bottomBorderView];

		// Left 34x34 cover thumbnail (opaque = YES, light slate placeholder).
		_coverView = [[KMImageView alloc] initWithFrame:
			CGRectMake(kKMCoverMargin, kKMCoverMargin, kKMCoverSize, kKMCoverSize)];
		_coverView.opaque = YES;
		_coverView.backgroundColor = KMMiniColor(0xD2, 0xD9, 0xE2);
		_coverView.contentMode = UIViewContentModeScaleToFill;
		[self addSubview:_coverView];

		CGFloat textLeft = 46.0;
		CGFloat dividerX = w - kKMButtonWidth - 2.0;
		CGFloat titleWidth = MAX(40.0, dividerX - textLeft - 4.0);
		CGFloat artistWidth = MAX(30.0, titleWidth - kKMTimeWidth - 4.0);

		// Note: _titleLabel remains index 0 UILabel subview.
		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(textLeft, 6.0, titleWidth, 17.0)];
		_titleLabel.opaque = YES;
		_titleLabel.backgroundColor = _barBgColor;
		_titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
		_titleLabel.textColor = KMMiniColor(0x1C, 0x1F, 0x24); // #1C1F24
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_titleLabel];

		_artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(textLeft, 25.0, artistWidth, 15.0)];
		_artistLabel.opaque = YES;
		_artistLabel.backgroundColor = _barBgColor;
		_artistLabel.font = [UIFont systemFontOfSize:11.0];
		_artistLabel.textColor = KMMiniColor(0x5A, 0x62, 0x6D); // #5A626D
		_artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_artistLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self addSubview:_artistLabel];

		_timeLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(dividerX - kKMTimeWidth - 4.0, 25.0, kKMTimeWidth, 15.0)];
		_timeLabel.opaque = YES;
		_timeLabel.backgroundColor = _barBgColor;
		_timeLabel.font = [UIFont systemFontOfSize:11.0];
		_timeLabel.textColor = KMMiniColor(0x5A, 0x62, 0x6D); // #5A626D
		_timeLabel.textAlignment = NSTextAlignmentRight;
		_timeLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_timeLabel];

		// Etched iOS 6 vertical groove (dark border #BAC2CC + light silver highlight #F5F8FB).
		_dividerDarkView = [[UIView alloc] initWithFrame:CGRectMake(dividerX, 7.0, 1.0, h - 14.0)];
		_dividerDarkView.opaque = YES;
		_dividerDarkView.backgroundColor = KMMiniColor(0xBA, 0xC2, 0xCC);
		_dividerDarkView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_dividerDarkView];

		_dividerLightView = [[UIView alloc] initWithFrame:CGRectMake(dividerX + 1.0, 7.0, 1.0, h - 14.0)];
		_dividerLightView.opaque = YES;
		_dividerLightView.backgroundColor = KMMiniColor(0xF5, 0xF8, 0xFB);
		_dividerLightView.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_dividerLightView];

		// Fused right-hand Play/Pause button matching light silver chrome.
		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(w - kKMButtonWidth, 3.0,
									   kKMButtonWidth, h - 4.0);
		_playButton.opaque = YES;
		_playButton.backgroundColor = _barBgColor;
		_playButton.adjustsImageWhenHighlighted = YES;
		_playButton.accessibilityLabel = @"播放";
		_playButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[_playButton setImage:_playIcon forState:UIControlStateNormal];
		[_playButton setImage:_playDisabledIcon forState:UIControlStateDisabled];
		[_playButton addTarget:self action:@selector(handlePlayTouchDown:) forControlEvents:UIControlEventTouchDown];
		[_playButton addTarget:self action:@selector(handlePlayTouchEnd:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
		[_playButton addTarget:self action:@selector(handlePlayButton:) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_playButton];

		_loadingSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
		_loadingSpinner.center = CGPointMake(dividerX - 14.0, 14.0);
		_loadingSpinner.hidesWhenStopped = YES;
		_loadingSpinner.userInteractionEnabled = NO;
		_loadingSpinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self addSubview:_loadingSpinner];

		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleProgressNotification:)
													 name:kKMPlayerProgressDidChangeNotification
												   object:nil];

		[self updateWithTrackName:nil artist:nil playing:NO];
	}
	return self;
}

- (void)dealloc {
	[self.coverRequest cancel];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	CGFloat w = self.bounds.size.width;
	CGFloat ratio = (CGFloat)self.lastProgressRatio;
	if (ratio < 0.0) ratio = 0.0;
	if (ratio > 1.0) ratio = 1.0;
	self.progressFillView.frame = CGRectMake(0.0, 1.0, floor(w * ratio), kKMProgressHeight);
}

- (void)updateWithTrackName:(NSString *)name
					 artist:(NSString *)artist
				   playing:(BOOL)playing {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];

	if ([name length] == 0) {
		[self.coverRequest cancel];
		self.coverRequest = nil;
		self.coverTrackKey = nil;
		self.coverView.image = nil;

		self.titleLabel.text = @"未在播放";
		self.artistLabel.text = @"";
		self.timeLabel.text = @"";
		self.playButton.enabled = NO;
		self.playButton.accessibilityLabel = @"播放";
		[self.loadingSpinner stopAnimating];
		[self.playButton setImage:self.playDisabledIcon forState:UIControlStateNormal];
		[self applyProgressRatio:0.0];
		return;
	}

	self.titleLabel.text = name;
	self.artistLabel.text = artist ?: @"";
	self.playButton.enabled = YES;
	CGFloat w = self.bounds.size.width;
	CGFloat dividerX = w - kKMButtonWidth - 2.0;
	CGFloat textLeft = 46.0;
	CGFloat fullTitleW = MAX(40.0, dividerX - textLeft - 4.0);
	if (player.isLoading) {
		self.titleLabel.frame = CGRectMake(textLeft, 6.0, MAX(30.0, fullTitleW - 22.0), 17.0);
		self.playButton.accessibilityLabel = playing ? @"暂停" : @"播放";
		[self.playButton setImage:(playing ? self.pauseIcon : self.playIcon)
						 forState:UIControlStateNormal];
		[self.loadingSpinner startAnimating];
	} else {
		self.titleLabel.frame = CGRectMake(textLeft, 6.0, fullTitleW, 17.0);
		[self.loadingSpinner stopAnimating];
		self.playButton.accessibilityLabel = playing ? @"暂停" : @"播放";
		[self.playButton setImage:(playing ? self.pauseIcon : self.playIcon)
						 forState:UIControlStateNormal];
	}

	[self refreshCoverForTrack:track];
	[self refreshProgress];
}

- (void)refreshCoverForTrack:(KMTrack *)track {
	if (track == nil) {
		[self.coverRequest cancel];
		self.coverRequest = nil;
		self.coverTrackKey = nil;
		self.coverView.image = nil;
		return;
	}
	NSString *targetKey = [track trackIdString];
	if ([self.coverTrackKey isEqualToString:targetKey] && self.coverView.image != nil) {
		return;
	}

	[self.coverRequest cancel];
	self.coverRequest = nil;
	if (![self.coverTrackKey isEqualToString:targetKey]) {
		self.coverView.image = nil;
	}
	self.coverTrackKey = targetKey;

	__weak KMMiniPlayerBar *weakSelf = self;
	void (^applyCover)(UIImage *) = ^(UIImage *image) {
		KMMiniPlayerBar *strongSelf = weakSelf;
		if (strongSelf == nil || image == nil) {
			return;
		}
		if (![strongSelf.coverTrackKey isEqualToString:targetKey]) {
			return;
		}
		strongSelf.coverView.image = image;
	};

	if (track.isLocal) {
		if (track.localPersistentID == nil) {
			return;
		}
		UIImage *cachedLocal = [[KMImageLoader shared] cachedLocalArtworkForPersistentID:track.localPersistentID
																			   pixelSize:kKMMiniCoverPixelSize];
		if (cachedLocal != nil) {
			self.coverView.image = cachedLocal;
			return;
		}
		// Defer MPMediaQuery artwork lookup on cold-paused restore until playback starts
		// so online sessions do not pay the ~1.9 MB MusicLibrary framework RSS cost upfront.
		KMPlayerManager *player = [KMPlayerManager shared];
		if (![player isPlaying] && [player.currentAudioSource length] == 0) {
			self.coverTrackKey = nil;
			return;
		}
		self.coverRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:track.localPersistentID
																		  pixelSize:kKMMiniCoverPixelSize
																		 completion:applyCover];
		return;
	}

	NSString *path = ([track.coverPath length] > 0) ? track.coverPath : track.coverLargePath;
	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:path size:kKMMiniCoverPixelSize];
	if (url == nil) {
		return;
	}
	UIImage *cached = [[KMImageLoader shared] cachedImageForURL:url];
	if (cached != nil) {
		self.coverView.image = cached;
		return;
	}

	self.coverRequest = [[KMImageLoader shared] loadImageWithURL:url completion:applyCover];
}

- (void)handleProgressNotification:(NSNotification *)notification {
	[self refreshProgress];
}

- (void)refreshProgress {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];
	if (track == nil) {
		self.timeLabel.text = @"";
		[self applyProgressRatio:0.0];
		return;
	}

	NSTimeInterval elapsedSec = [player currentTime];
	NSTimeInterval durationSec = [player duration];
	NSInteger elapsedMs = (NSInteger)(elapsedSec * 1000.0);
	NSInteger durationMs = (durationSec > 0.0)
		? (NSInteger)(durationSec * 1000.0)
		: track.durationMs;

	NSString *elapsedText = KMMiniFormatElapsed(elapsedMs);
	NSString *durationText = KMFormatDuration(durationMs);
	self.timeLabel.text = [NSString stringWithFormat:@"%@ / %@", elapsedText, durationText];

	double ratio = 0.0;
	if (durationMs > 0 && elapsedMs > 0) {
		ratio = (double)elapsedMs / (double)durationMs;
	}
	[self applyProgressRatio:ratio];
}

- (void)applyProgressRatio:(double)ratio {
	if (ratio < 0.0) ratio = 0.0;
	if (ratio > 1.0) ratio = 1.0;
	self.lastProgressRatio = ratio;
	CGFloat w = self.bounds.size.width;
	self.progressFillView.frame = CGRectMake(0.0, 1.0, floor(w * (CGFloat)ratio), kKMProgressHeight);
}

- (void)handlePlayTouchDown:(id)sender {
	self.playButton.backgroundColor = self.barPressedColor;
}

- (void)handlePlayTouchEnd:(id)sender {
	self.playButton.backgroundColor = self.barBgColor;
}

- (void)handlePlayButton:(id)sender {
	self.playButton.backgroundColor = self.barBgColor;
	[[KMPlayerManager shared] togglePlayPause];
}

@end
