#import "LMMiniPlayerBar.h"
#import "LMTheme.h"
#import "LMTrack.h"
#import "LMIconFactory.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"
#import "LMLocalMusicService.h"

@interface LMMiniPlayerBar ()
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UIView *progressLine;
@property (nonatomic, assign) BOOL isPlaying;
@property (nonatomic, strong) LMImageRequest *coverRequest;
@property (nonatomic, copy) NSString *coverKey;
@end

@implementation LMMiniPlayerBar

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = LMColorMiniBar();
		self.opaque = YES;

		UIView *topLine = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 1.0)];
		topLine.backgroundColor = LMColorLineStrong();
		topLine.opaque = YES;
		[self addSubview:topLine];

		UIView *progressTrack = [[UIView alloc] initWithFrame:CGRectMake(0, 1.0, kLMScreenWidth, 2.0)];
		progressTrack.backgroundColor = LMColorLineStrong();
		progressTrack.opaque = YES;
		[self addSubview:progressTrack];

		_progressLine = [[UIView alloc] initWithFrame:CGRectMake(0, 1.0, 0.0, 2.0)];
		_progressLine.backgroundColor = LMColorAccent();
		_progressLine.opaque = YES;
		[self addSubview:_progressLine];

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(8.0, 7.0, 38.0, 38.0)];
		_cover.backgroundColor = LMColorElevated();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		_cover.image = LMImagePlaceholderCoverOnCanvas(38.0, 6.0, LMColorMiniBar());
		[self addSubview:_cover];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(54.0, 7.0, 176.0, 17.0)];
		_titleLabel.backgroundColor = LMColorMiniBar();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontSection();
		_titleLabel.textColor = LMColorTextPrimary();
		[self addSubview:_titleLabel];

		_artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(54.0, 26.0, 108.0, 14.0)];
		_artistLabel.backgroundColor = LMColorMiniBar();
		_artistLabel.opaque = YES;
		_artistLabel.font = LMFontCaption();
		_artistLabel.textColor = LMColorTextSecondary();
		[self addSubview:_artistLabel];

		_timeLabel = [[UILabel alloc] initWithFrame:CGRectMake(164.0, 26.0, 66.0, 14.0)];
		_timeLabel.backgroundColor = LMColorMiniBar();
		_timeLabel.opaque = YES;
		_timeLabel.font = LMFontMonoSized(9.5);
		_timeLabel.textColor = LMColorTextTime();
		_timeLabel.textAlignment = NSTextAlignmentRight;
		_timeLabel.text = @"0:00/0:00";
		[self addSubview:_timeLabel];

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(234.0, 4.0, 40.0, 40.0);
		_playButton.backgroundColor = LMColorMiniBar();
		_playButton.opaque = YES;
		[_playButton addTarget:self action:@selector(tapPlay) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_playButton];

		_nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_nextButton.frame = CGRectMake(276.0, 4.0, 40.0, 40.0);
		_nextButton.backgroundColor = LMColorMiniBar();
		_nextButton.opaque = YES;
		[_nextButton setImage:[LMIconFactory icon:LMIconNext color:LMColorTextPrimary() size:18.0]
			forState:UIControlStateNormal];
		[_nextButton addTarget:self action:@selector(tapNext) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_nextButton];

		UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tapBlank)];
		[self addGestureRecognizer:tap];
		[self setPlaying:NO];
	}
	return self;
}

- (void)setPlaying:(BOOL)playing {
	_isPlaying = playing;
	[self.playButton setImage:[LMIconFactory icon:(playing ? LMIconPause : LMIconPlay)
		color:LMColorAccent() size:20.0] forState:UIControlStateNormal];
}

- (void)setProgress:(CGFloat)progress {
	CGFloat clamped = progress;
	if (clamped < 0.0) clamped = 0.0;
	if (clamped > 1.0) clamped = 1.0;
	CGRect frame = self.progressLine.frame;
	frame.size.width = kLMScreenWidth * clamped;
	self.progressLine.frame = frame;
}

- (void)setCurrentTime:(double)currentTime duration:(double)duration {
	double cur = (currentTime > 0.0 && !isnan(currentTime)) ? currentTime : 0.0;
	double dur = (duration > 0.0 && !isnan(duration)) ? duration : 0.0;
	[self setProgress:(dur > 0.0) ? (CGFloat)(cur / dur) : 0.0];
	long c = (long)cur;
	long d = (long)dur;
	NSString *text = (dur > 0.0)
		? [NSString stringWithFormat:@"%ld:%02ld/%ld:%02ld", c / 60, c % 60, d / 60, d % 60]
		: @"0:00/--:--";
	if (![self.timeLabel.text isEqualToString:text]) {
		self.timeLabel.text = text;
	}
}

- (void)updateWithTrack:(LMTrack *)track isPlaying:(BOOL)isPlaying {
	self.titleLabel.text = track.name ?: @"";
	self.artistLabel.text = track.artist ?: @"";
	[self setPlaying:isPlaying];
	// Title text is not an identity: two different tracks can share a name (live
	// vs studio), and an unchanged title is no proof the artwork is current.
	// Compare the stable global key instead, and guard on a non-empty cover so a
	// failure placeholder is retried on the next update.
	NSString *key = [track globalKey] ?: (track.name ?: @"");
	BOOL sameTrack = ([key length] > 0 && [key isEqualToString:(self.coverKey ?: @"")]
		&& self.cover.image != nil);
	self.coverKey = key;
	if (sameTrack) {
		return;
	}
	// Cancel whatever was still downloading for the previous track, or a slow
	// 140px cover overwrites the new track's artwork when it finally lands.
	[self.coverRequest cancel];
	self.coverRequest = nil;

	self.cover.image = LMImagePlaceholderCoverOnCanvas(38.0, 6.0, LMColorMiniBar());
	UIColor *canvas = LMColorMiniBar();
	if (track.isLocal) {
		UIImage *cached = [[LMLocalMusicService shared] cachedArtworkForTrack:track
			size:CGSizeMake(38.0, 38.0)];
		if (cached != nil) {
			self.cover.image = [[LMImageLoader shared] prebakedArtwork:cached
				cacheKey:[NSString stringWithFormat:@"local:%@:38", track.localPersistentID]
				side:38.0 radius:6.0 canvas:canvas];
			self.cover.opaque = YES;
		} else if (track.localPersistentID != nil) {
			LMTrack *localTrack = track;
			NSString *expected = key;
			__weak LMMiniPlayerBar *weakSelf = self;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *art = [[LMLocalMusicService shared] artworkForTrack:localTrack
					size:CGSizeMake(38.0, 38.0)];
				if (art == nil) return;
				UIImage *baked = [[LMImageLoader shared] prebakedArtwork:art
					cacheKey:[NSString stringWithFormat:@"local:%@:38", localTrack.localPersistentID]
					side:38.0 radius:6.0 canvas:canvas];
				dispatch_async(dispatch_get_main_queue(), ^{
					LMMiniPlayerBar *self_ = weakSelf;
					if (self_ == nil) return;
					if (![expected isEqualToString:(self_.coverKey ?: @"")]) return;
					self_.cover.image = baked;
					self_.cover.opaque = YES;
				});
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:140];
		if (url != nil) {
			NSString *expected = key;
			__weak LMMiniPlayerBar *weakSelf = self;
			self.coverRequest = [[LMImageLoader shared] loadImageWithURL:url
				side:38.0 radius:6.0 canvas:canvas
				completion:^(UIImage *image) {
					LMMiniPlayerBar *self_ = weakSelf;
					if (self_ == nil || image == nil) return;
					if (![expected isEqualToString:(self_.coverKey ?: @"")]) return;
					self_.cover.image = image;
					self_.cover.opaque = YES;
				}];
		}
	}
}

- (void)tapPlay { if (self.onPlayPause) self.onPlayPause(); }

- (void)tapNext { if (self.onNext) self.onNext(); }

- (void)tapBlank {
	if (self.onOpenPlayer) self.onOpenPlayer();
}

- (void)dealloc {
	[self.coverRequest cancel];
}

@end