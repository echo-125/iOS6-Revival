#import "LMTrackRow.h"
#import "LMTheme.h"
#import "LMTrack.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"
#import "LMLocalMusicService.h"

static const CGFloat kLMTrackRowHeight = 56.0;

@interface LMTrackRow ()
@property (nonatomic, strong) UIView *amberBar;
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, strong) UIView *separator;
@property (nonatomic, strong) LMImageRequest *imageRequest;
@property (nonatomic, strong) NSNumber *currentLocalPid;
@end

@implementation LMTrackRow

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.contentView.backgroundColor = LMColorBase();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_amberBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 3.0, kLMTrackRowHeight)];
		_amberBar.tag = 22;
		_amberBar.backgroundColor = LMColorAccent();
		_amberBar.opaque = YES;
		[self.contentView addSubview:_amberBar];

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(12.0, 6.0, 44.0, 44.0)];
		_cover.tag = 21;
		_cover.backgroundColor = LMColorElevated();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		_cover.image = LMImagePlaceholderCover(44.0, 6.0);
		[self.contentView addSubview:_cover];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(64.0, 8.0, 196.0, 20.0)];
		_titleLabel.tag = 23;
		_titleLabel.backgroundColor = LMColorBase();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontBody();
		_titleLabel.textColor = LMColorTextPrimary();
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_titleLabel];

		_subLabel = [[UILabel alloc] initWithFrame:CGRectMake(64.0, 29.0, 196.0, 16.0)];
		_subLabel.tag = 24;
		_subLabel.backgroundColor = LMColorBase();
		_subLabel.opaque = YES;
		_subLabel.font = LMFontSub();
		_subLabel.textColor = LMColorTextSecondary();
		_subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_subLabel];

		_durationLabel = [[UILabel alloc] initWithFrame:CGRectMake(264.0, 19.0, 44.0, 16.0)];
		_durationLabel.tag = 25;
		_durationLabel.backgroundColor = LMColorBase();
		_durationLabel.opaque = YES;
		_durationLabel.font = LMFontMono();
		_durationLabel.textColor = LMColorTextMuted();
		_durationLabel.textAlignment = NSTextAlignmentRight;
		[self.contentView addSubview:_durationLabel];

		_separator = LMSeparatorLine(244.0, LMColorLine());
		_separator.tag = 26;
		_separator.frame = CGRectMake(64.0, kLMTrackRowHeight - _separator.frame.size.height,
			244.0, _separator.frame.size.height);
		[self.contentView addSubview:_separator];
	}
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self.imageRequest cancel];
	self.imageRequest = nil;
	self.cover.image = LMImagePlaceholderCover(44.0, 6.0);
	self.cover.opaque = YES;
}

- (void)configureWithTrack:(LMTrack *)track isCurrent:(BOOL)isCurrent isPlaying:(BOOL)isPlaying {
	// Cancel first: configureWith* runs on reused cells, and prepareForReuse is
	// not guaranteed to have fired for the current row before a reload.
	[self.imageRequest cancel];
	self.imageRequest = nil;
	_titleLabel.text = track.name ?: @"";
	_subLabel.text = [NSString stringWithFormat:@"%@%@%@",
		track.artist ?: @"",
		([track.album length] > 0 ? @" · " : @""), track.album ?: @""];
	NSInteger seconds = track.durationMs / 1000;
	_durationLabel.text = (seconds > 0) ? [NSString stringWithFormat:@"%ld:%02ld",
		(long)(seconds / 60), (long)(seconds % 60)] : @"";
	_amberBar.hidden = !isCurrent;
	_titleLabel.textColor = isCurrent ? LMColorAccent() : LMColorTextPrimary();
	(void)isPlaying;

	UIImage *cached = nil;
	self.currentLocalPid = nil;
	self.cover.image = LMImagePlaceholderCover(44.0, 6.0);
	if (track.isLocal) {
		cached = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(44.0, 44.0)];
		if (cached != nil) {
			cached = [[LMImageLoader shared] prebakedArtwork:cached
				cacheKey:[NSString stringWithFormat:@"local:%@:44", track.localPersistentID]
				side:44.0 radius:6.0 canvas:LMColorBase()];
		} else if (track.localPersistentID != nil) {
			NSNumber *pid = track.localPersistentID;
			self.currentLocalPid = pid;
			__weak LMTrackRow *weakSelf = self;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *art = [[LMLocalMusicService shared] artworkForTrack:track size:CGSizeMake(44.0, 44.0)];
				if (art == nil) return;
				UIImage *baked = [[LMImageLoader shared] prebakedArtwork:art
					cacheKey:[NSString stringWithFormat:@"local:%@:44", pid]
					side:44.0 radius:6.0 canvas:LMColorBase()];
				dispatch_async(dispatch_get_main_queue(), ^{
					LMTrackRow *self_ = weakSelf;
					if (self_ == nil || ![self_.currentLocalPid isEqual:pid]) return;
					self_.cover.image = baked;
					self_.cover.opaque = YES;
				});
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:140];
		if (url != nil) {
			__weak LMTrackRow *weakSelf = self;
			self.imageRequest = [[LMImageLoader shared] loadImageWithURL:url
				side:44.0 radius:6.0 canvas:LMColorBase()
				completion:^(UIImage *image) {
					if (image != nil) {
						weakSelf.cover.image = image;
						weakSelf.cover.opaque = YES;
					}
				}];
		}
	}
	self.cover.image = cached ?: self.cover.image;
	// UIImageView resets the opaque hint when the image changes; restore it so
	// the scrolling path has zero transparent layers.
	self.cover.opaque = YES;
}

@end