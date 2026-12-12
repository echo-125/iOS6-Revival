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
		_amberBar.backgroundColor = LMColorAccent();
		_amberBar.opaque = YES;
		[self.contentView addSubview:_amberBar];

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(12.0, 6.0, 44.0, 44.0)];
		_cover.backgroundColor = LMColorRaised();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		[self.contentView addSubview:_cover];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(64.0, 8.0, 200.0, 20.0)];
		_titleLabel.backgroundColor = LMColorBase();
		_titleLabel.opaque = YES;
		_titleLabel.font = LMFontBody();
		_titleLabel.textColor = LMColorTextPrimary();
		[self.contentView addSubview:_titleLabel];

		_subLabel = [[UILabel alloc] initWithFrame:CGRectMake(64.0, 29.0, 200.0, 16.0)];
		_subLabel.backgroundColor = LMColorBase();
		_subLabel.opaque = YES;
		_subLabel.font = LMFontSub();
		_subLabel.textColor = LMColorTextSecondary();
		[self.contentView addSubview:_subLabel];

		_durationLabel = [[UILabel alloc] initWithFrame:CGRectMake(264.0, 19.0, 44.0, 16.0)];
		_durationLabel.backgroundColor = LMColorBase();
		_durationLabel.opaque = YES;
		_durationLabel.font = LMFontMono();
		_durationLabel.textColor = LMColorTextTertiary();
		_durationLabel.textAlignment = NSTextAlignmentRight;
		[self.contentView addSubview:_durationLabel];
	}
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self.imageRequest cancel];
	self.imageRequest = nil;
	self.cover.image = nil;
}

- (void)configureWithTrack:(LMTrack *)track isCurrent:(BOOL)isCurrent isPlaying:(BOOL)isPlaying {
	_titleLabel.text = track.name ?: @"";
	_subLabel.text = [NSString stringWithFormat:@"%@%@%@",
		track.artist ?: @"",
		([track.album length] > 0 ? @" · " : @""), track.album ?: @""];
	NSInteger seconds = track.durationMs / 1000;
	_durationLabel.text = (seconds > 0) ? [NSString stringWithFormat:@"%ld:%02ld",
		(long)(seconds / 60), (long)(seconds % 60)] : @"";
	_amberBar.hidden = !isCurrent;
	_titleLabel.textColor = isCurrent ? LMColorAccent() : LMColorTextPrimary();

	UIImage *cached = nil;
	self.currentLocalPid = nil;
	if (track.isLocal) {
		cached = [[LMLocalMusicService shared] cachedArtworkForTrack:track size:CGSizeMake(44.0, 44.0)];
		if (cached == nil && track.localPersistentID != nil) {
			NSNumber *pid = track.localPersistentID;
			self.currentLocalPid = pid;
			__weak LMTrackRow *weakSelf = self;
			dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_LOW, 0), ^{
				UIImage *art = [[LMLocalMusicService shared] artworkForTrack:track size:CGSizeMake(44.0, 44.0)];
				if (art == nil) return;
				dispatch_async(dispatch_get_main_queue(), ^{
					LMTrackRow *self_ = weakSelf;
					if (self_ == nil || ![self_.currentLocalPid isEqual:pid]) return;
					self_.cover.image = art;
				});
			});
		}
	} else if ([track.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:track.coverPath size:88];
		cached = [[LMImageLoader shared] cachedImageForURL:url];
		if (cached == nil && url != nil) {
			self.imageRequest = [[LMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
				if (image != nil) self.cover.image = image;
			}];
		}
	}
	self.cover.image = cached;
	(void)isPlaying;
}

@end
