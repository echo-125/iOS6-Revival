#import "KMTrackCell.h"

#import "KMAPIClient.h"
#import "KMImageLoader.h"
#import "KMTrack.h"
#import "KMUITheme.h"

// Cover size requested from the gateway. The row draws 40x40 points on a
// non-Retina screen, so 88 px is the smaller of the two sizes the resizer
// offers and already downsamples the source.
static const NSInteger kKMCellCoverPixelSize = 88;

@interface KMTrackCell ()
@property (nonatomic, strong) KMImageView *coverView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) KMImageRequest *coverRequest;
@property (nonatomic, copy) NSString *coverURLString;
@property (nonatomic, strong) NSNumber *localPersistentID;
@property (nonatomic, assign) BOOL nowPlaying;
@end

@implementation KMTrackCell

+ (NSString *)reuseIdentifier {
	return @"KMTrackCell";
}

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = [UIColor whiteColor];
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = [UIColor whiteColor];
		// Nothing is selected by the cell itself: the row colour is the only
		// state, which keeps the selection overlay out of the render path.
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		CGFloat coverTop = (kKMRowHeight - kKMListCoverSize) / 2.0;
		_coverView = [[KMImageView alloc] initWithFrame:
			CGRectMake(8.0, coverTop, kKMListCoverSize, kKMListCoverSize)];
		_coverView.opaque = YES;
		_coverView.backgroundColor = KMColorSeparator();
		// The gateway already returns a square image, so there is no aspect
		// ratio to preserve and no letterboxing to compute.
		_coverView.contentMode = UIViewContentModeScaleToFill;
		[self.contentView addSubview:_coverView];

		CGFloat textWidth = kKMScreenWidth - kKMListTextLeft - kKMListDurationWidth - 8.0;

		_titleLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMListTextLeft, 7.0, textWidth, 20.0)];
		_titleLabel.opaque = YES;
		_titleLabel.backgroundColor = [UIColor whiteColor];
		_titleLabel.font = [UIFont systemFontOfSize:14.0];
		_titleLabel.textColor = KMColorText();
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_titleLabel];

		_subtitleLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMListTextLeft, 28.0, textWidth, 16.0)];
		_subtitleLabel.opaque = YES;
		_subtitleLabel.backgroundColor = [UIColor whiteColor];
		_subtitleLabel.font = [UIFont systemFontOfSize:11.0];
		_subtitleLabel.textColor = KMColorSubText();
		_subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_subtitleLabel];

		_durationLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMScreenWidth - kKMListDurationWidth - 8.0, 17.0,
					   kKMListDurationWidth, 18.0)];
		_durationLabel.opaque = YES;
		_durationLabel.backgroundColor = [UIColor whiteColor];
		_durationLabel.font = [UIFont systemFontOfSize:12.0];
		_durationLabel.textColor = KMColorSubText();
		_durationLabel.textAlignment = NSTextAlignmentRight;
		[self.contentView addSubview:_durationLabel];
	}
	return self;
}

- (void)dealloc {
	[self.coverRequest cancel];
	self.coverRequest = nil;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	// Abandon the in-flight cover before this row is reused for another track.
	// The loader drops the completion block on cancel, so a late response can
	// never land on a row that now shows something else.
	[self.coverRequest cancel];
	self.coverRequest = nil;
	self.coverView.image = nil;
	self.titleLabel.text = nil;
	self.subtitleLabel.text = nil;
	self.durationLabel.text = nil;
	self.coverURLString = nil;
	self.localPersistentID = nil;
	[self setNowPlaying:NO];
}

- (void)configureWithTrack:(KMTrack *)track {
	[self.coverRequest cancel];
	self.coverRequest = nil;

	if (track == nil) {
		self.coverView.image = nil;
		self.titleLabel.text = nil;
		self.subtitleLabel.text = nil;
		self.durationLabel.text = nil;
		self.coverURLString = nil;
		self.localPersistentID = nil;
		return;
	}

	self.titleLabel.text = track.name;
	self.titleLabel.textColor = track.noCopyright ? KMColorSubText() : KMColorText();
	NSString *subtitle = track.artist;
	if ([track.album length] > 0) {
		subtitle = [NSString stringWithFormat:@"%@ · %@", track.artist, track.album];
	}
	self.subtitleLabel.text = subtitle;
	self.durationLabel.text = KMFormatDuration(track.durationMs);

	if (track.isLocal) {
		self.coverURLString = nil;
		self.localPersistentID = track.localPersistentID;
		if (track.localPersistentID == nil) {
			self.coverView.image = nil;
			return;
		}
		UIImage *cachedLocal = [[KMImageLoader shared] cachedLocalArtworkForPersistentID:track.localPersistentID
																			   pixelSize:kKMCellCoverPixelSize];
		if (cachedLocal != nil) {
			self.coverView.image = cachedLocal;
			return;
		}
		self.coverView.image = nil;
		__weak KMTrackCell *weakSelf = self;
		self.coverRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:track.localPersistentID
																		  pixelSize:kKMCellCoverPixelSize
																		 completion:^(UIImage *image) {
			KMTrackCell *strongSelf = weakSelf;
			if (strongSelf == nil || image == nil) {
				return;
			}
			strongSelf.coverView.image = image;
		}];
		return;
	}

	self.localPersistentID = nil;
	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:track.coverPath
													   size:kKMCellCoverPixelSize];
	self.coverURLString = [url absoluteString];
	if (url == nil) {
		self.coverView.image = nil;
		return;
	}

	// Paint a cached cover straight away; waiting for the async callback would
	// leave the row blank for one run loop pass on every reuse.
	UIImage *cached = [[KMImageLoader shared] cachedImageForURL:url];
	if (cached != nil) {
		self.coverView.image = cached;
		return;
	}
	self.coverView.image = nil;

	__weak KMTrackCell *weakSelf = self;
	self.coverRequest = [[KMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
		KMTrackCell *strongSelf = weakSelf;
		if (strongSelf == nil || image == nil) {
			return;
		}
		// A cancelled request never calls back, so reaching here means the row
		// still wants this cover.
		strongSelf.coverView.image = image;
	}];
}

// A cover that failed or timed out leaves the row blank, and a row that is not
// reconfigured never asks again. The list calls this once the scroll settles, so
// one more attempt is made for the rows the listener is actually looking at.
- (void)retryCover {
	if (self.coverView.image != nil || self.coverRequest != nil) {
		return;
	}
	if (self.localPersistentID != nil) {
		UIImage *cachedLocal = [[KMImageLoader shared] cachedLocalArtworkForPersistentID:self.localPersistentID
																			   pixelSize:kKMCellCoverPixelSize];
		if (cachedLocal != nil) {
			self.coverView.image = cachedLocal;
			return;
		}
		__weak KMTrackCell *weakSelf = self;
		self.coverRequest = [[KMImageLoader shared] loadLocalArtworkForPersistentID:self.localPersistentID
																		  pixelSize:kKMCellCoverPixelSize
																		 completion:^(UIImage *image) {
			KMTrackCell *strongSelf = weakSelf;
			if (strongSelf == nil || image == nil) {
				return;
			}
			strongSelf.coverView.image = image;
		}];
		return;
	}
	if ([self.coverURLString length] == 0) {
		return;
	}
	NSURL *url = [NSURL URLWithString:self.coverURLString];
	if (url == nil) {
		return;
	}
	UIImage *cached = [[KMImageLoader shared] cachedImageForURL:url];
	if (cached != nil) {
		self.coverView.image = cached;
		return;
	}
	__weak KMTrackCell *weakSelf = self;
	self.coverRequest = [[KMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
		KMTrackCell *strongSelf = weakSelf;
		if (strongSelf == nil || image == nil) {
			return;
		}
		strongSelf.coverView.image = image;
	}];
}

- (void)setNowPlaying:(BOOL)nowPlaying {
	_nowPlaying = nowPlaying;
	UIColor *background = nowPlaying ? KMColorHighlight() : [UIColor whiteColor];
	self.backgroundColor = background;
	self.contentView.backgroundColor = background;
	self.coverView.backgroundColor = KMColorSeparator();
	self.titleLabel.backgroundColor = background;
	self.subtitleLabel.backgroundColor = background;
	self.durationLabel.backgroundColor = background;
}

- (NSString *)titleLabelText {
	return self.titleLabel.text;
}

- (BOOL)hasCover {
	return self.coverView.image != nil;
}

@end
