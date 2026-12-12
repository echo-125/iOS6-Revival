#import "LMMiniPlayerBar.h"
#import "LMTheme.h"
#import "LMTrack.h"
#import "LMIconFactory.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"
#import "LMLocalMusicService.h"

@implementation LMMiniPlayerBar {
	UIImageView *_cover;
	UILabel *_title;
	UILabel *_artist;
	UIButton *_playButton;
	UIButton *_nextButton;
	BOOL _isPlaying;
}

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = LMColorRaised();
		self.opaque = YES;

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(8.0, 4.0, 40.0, 40.0)];
		_cover.backgroundColor = LMColorBase();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		[self addSubview:_cover];

		_title = [[UILabel alloc] initWithFrame:CGRectMake(56.0, 6.0, 190.0, 18.0)];
		_title.backgroundColor = LMColorRaised();
		_title.opaque = YES;
		_title.font = LMFontBody();
		_title.textColor = LMColorTextPrimary();
		[self addSubview:_title];

		_artist = [[UILabel alloc] initWithFrame:CGRectMake(56.0, 25.0, 190.0, 15.0)];
		_artist.backgroundColor = LMColorRaised();
		_artist.opaque = YES;
		_artist.font = LMFontSub();
		_artist.textColor = LMColorTextSecondary();
		[self addSubview:_artist];

		_playButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_playButton.frame = CGRectMake(248.0, 6.0, 32.0, 36.0);
		_playButton.backgroundColor = LMColorRaised();
		_playButton.opaque = YES;
		[_playButton addTarget:self action:@selector(tapPlay) forControlEvents:UIControlEventTouchUpInside];
		[self addSubview:_playButton];

		_nextButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_nextButton.frame = CGRectMake(284.0, 6.0, 32.0, 36.0);
		_nextButton.backgroundColor = LMColorRaised();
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
	[_playButton setImage:[LMIconFactory icon:(playing ? LMIconPause : LMIconPlay)
		color:LMColorAccent() size:20.0] forState:UIControlStateNormal];
}

- (void)updateWithTrack:(LMTrack *)track isPlaying:(BOOL)isPlaying {
	_title.text = track.name ?: @"";
	_artist.text = track.artist ?: @"";
	[self setPlaying:isPlaying];
	UIImage *cached = nil;
	if (track.isLocal) {
		cached = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(40.0, 40.0)];
		if (cached == nil && track.localPersistentID != nil) {
			LMTrack *localTrack = track;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *art = [[LMLocalMusicService shared] artworkForTrack:localTrack
					size:CGSizeMake(40.0, 40.0)];
				if (art == nil) return;
				dispatch_async(dispatch_get_main_queue(), ^{ _cover.image = art; });
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:80];
		cached = [[LMImageLoader shared] cachedImageForURL:url];
		if (cached == nil && url != nil) {
			[[LMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
				if (image != nil) _cover.image = image;
			}];
		}
	}
	_cover.image = cached;
}

- (void)tapPlay { if (self.onPlayPause) self.onPlayPause(); }
- (void)tapNext { if (self.onNext) self.onNext(); }
- (void)tapBlank {
	if (self.onOpenPlayer) self.onOpenPlayer();
}

@end
