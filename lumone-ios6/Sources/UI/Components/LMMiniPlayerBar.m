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
@property (nonatomic, strong) UIButton *playButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) UIView *progressLine;
@property (nonatomic, assign) BOOL isPlaying;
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

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(54.0, 7.0, 148.0, 17.0)];
		_titleLabel.backgroundColor = LMColorMiniBar();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontSection();
		_titleLabel.textColor = LMColorTextPrimary();
		[self addSubview:_titleLabel];

		_artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(54.0, 25.0, 148.0, 14.0)];
		_artistLabel.backgroundColor = LMColorMiniBar();
		_artistLabel.opaque = YES;
		_artistLabel.font = LMFontCaption();
		_artistLabel.textColor = LMColorTextSecondary();
		[self addSubview:_artistLabel];

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(204.0, 4.0, 44.0, 40.0);
		_playButton.backgroundColor = LMColorMiniBar();
		_playButton.opaque = YES;
		[_playButton addTarget:self action:@selector(tapPlay) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_playButton];

		_nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_nextButton.frame = CGRectMake(254.0, 6.0, 44.0, 36.0);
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

- (void)updateWithTrack:(LMTrack *)track isPlaying:(BOOL)isPlaying {
	BOOL newTrack = ![self.titleLabel.text isEqualToString:(track.name ?: @"")];
	self.titleLabel.text = track.name ?: @"";
	self.artistLabel.text = track.artist ?: @"";
	[self setPlaying:isPlaying];
	if (!newTrack && _cover.image != nil) {
		return;
	}
	self.cover.image = LMImagePlaceholderCoverOnCanvas(38.0, 6.0, LMColorMiniBar());
	UIColor *canvas = LMColorMiniBar();
	if (track.isLocal) {
		UIImage *cached = [[LMLocalMusicService shared] cachedArtworkForTrack:track
			size:CGSizeMake(38.0, 38.0)];
		if (cached != nil) {
			self.cover.image = [[LMImageLoader shared] prebakedArtwork:cached
				cacheKey:[NSString stringWithFormat:@"local:%@:38", track.localPersistentID]
				side:38.0 radius:6.0 canvas:canvas];
		} else if (track.localPersistentID != nil) {
			LMTrack *localTrack = track;
			__weak LMMiniPlayerBar *weakSelf = self;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *art = [[LMLocalMusicService shared] artworkForTrack:localTrack
					size:CGSizeMake(38.0, 38.0)];
				if (art == nil) return;
				UIImage *baked = [[LMImageLoader shared] prebakedArtwork:art
					cacheKey:[NSString stringWithFormat:@"local:%@:38", localTrack.localPersistentID]
					side:38.0 radius:6.0 canvas:canvas];
				dispatch_async(dispatch_get_main_queue(), ^{
					weakSelf.cover.image = baked;
				});
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:38];
		if (url != nil) {
			__weak LMMiniPlayerBar *weakSelf = self;
			[[LMImageLoader shared] loadImageWithURL:url side:38.0 radius:6.0 canvas:canvas
				completion:^(UIImage *image) {
					if (image != nil) weakSelf.cover.image = image;
				}];
		}
	}
}

- (void)tapPlay { if (self.onPlayPause) self.onPlayPause(); }
- (void)tapNext { if (self.onNext) self.onNext(); }
- (void)tapBlank {
	if (self.onOpenPlayer) self.onOpenPlayer();
}

@end