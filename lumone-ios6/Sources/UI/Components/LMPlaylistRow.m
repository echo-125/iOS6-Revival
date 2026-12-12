#import "LMPlaylistRow.h"
#import "LMTheme.h"
#import "LMPlaylist.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"

@interface LMPlaylistRow ()
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIImageView *chevron;
@property (nonatomic, strong) UIView *separator;
@property (nonatomic, strong) LMImageRequest *imageRequest;
@end

@implementation LMPlaylistRow

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.contentView.backgroundColor = LMColorBase();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(12.0, 8.0, 48.0, 48.0)];
		_cover.tag = 21;
		_cover.backgroundColor = LMColorElevated();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		_cover.image = LMImagePlaceholderCover(48.0, 6.0);
		[self.contentView addSubview:_cover];

		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(72.0, 11.0, 208.0, 20.0)];
		_nameLabel.backgroundColor = LMColorBase();
		_nameLabel.opaque = YES;
		_nameLabel.font = LMFontBody();
		_nameLabel.textColor = LMColorTextPrimary();
		_nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		[self.contentView addSubview:_nameLabel];

		_countLabel = [[UILabel alloc] initWithFrame:CGRectMake(72.0, 33.0, 208.0, 16.0)];
		_countLabel.backgroundColor = LMColorBase();
		_countLabel.opaque = YES;
		_countLabel.font = LMFontSub();
		_countLabel.textColor = LMColorTextSecondary();
		[self.contentView addSubview:_countLabel];

		_chevron = [[UIImageView alloc] initWithFrame:CGRectMake(292.0, 25.0, 12.0, 14.0)];
		_chevron.image = LMImageChevron(14.0);
		_chevron.backgroundColor = LMColorBase();
		_chevron.opaque = YES;
		[self.contentView addSubview:_chevron];

		_separator = LMSeparatorLine(248.0, LMColorLine());
		_separator.frame = CGRectMake(72.0, 64.0 - _separator.frame.size.height,
			248.0, _separator.frame.size.height);
		[self.contentView addSubview:_separator];
	}
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self.imageRequest cancel];
	self.imageRequest = nil;
	self.cover.image = LMImagePlaceholderCover(48.0, 6.0);
	self.cover.opaque = YES;
}

- (void)configureWithPlaylist:(LMPlaylist *)playlist {
	// Cancel first: configureWith* runs on reused cells, and prepareForReuse is
	// not guaranteed to have fired for the current row before a reload.
	[self.imageRequest cancel];
	self.imageRequest = nil;
	_nameLabel.text = playlist.name ?: @"";
	_countLabel.text = [NSString stringWithFormat:@"%ld 首%@",
		(long)playlist.trackCount,
		([playlist.creatorName length] > 0 ? [NSString stringWithFormat:@" · %@", playlist.creatorName] : @"")];
	self.cover.image = LMImagePlaceholderCover(48.0, 6.0);
	if ([playlist.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:playlist.coverPath size:140];
		if (url != nil) {
			__weak LMPlaylistRow *weakSelf = self;
			self.imageRequest = [[LMImageLoader shared] loadImageWithURL:url
				side:48.0 radius:6.0 canvas:LMColorBase()
				completion:^(UIImage *image) {
					if (image != nil) {
						weakSelf.cover.image = image;
						weakSelf.cover.opaque = YES;
					}
				}];
		}
	}
	self.cover.opaque = YES;
}

@end