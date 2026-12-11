#import "LMPlaylistRow.h"
#import "LMTheme.h"
#import "LMPlaylist.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"

@interface LMPlaylistRow ()
@property (nonatomic, strong) UIImageView *cover;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *countLabel;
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

		_cover = [[UIImageView alloc] initWithFrame:CGRectMake(12.0, 8.0, 52.0, 52.0)];
		_cover.backgroundColor = LMColorRaised();
		_cover.opaque = YES;
		_cover.contentMode = UIViewContentModeScaleAspectFill;
		[self.contentView addSubview:_cover];

		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(76.0, 16.0, 228.0, 20.0)];
		_nameLabel.backgroundColor = LMColorBase();
		_nameLabel.opaque = YES;
		_nameLabel.font = LMFontBody();
		_nameLabel.textColor = LMColorTextPrimary();
		[self.contentView addSubview:_nameLabel];

		_countLabel = [[UILabel alloc] initWithFrame:CGRectMake(76.0, 37.0, 228.0, 16.0)];
		_countLabel.backgroundColor = LMColorBase();
		_countLabel.opaque = YES;
		_countLabel.font = LMFontSub();
		_countLabel.textColor = LMColorTextSecondary();
		[self.contentView addSubview:_countLabel];
	}
	return self;
}

- (void)prepareForReuse {
	[super prepareForReuse];
	[self.imageRequest cancel];
	self.imageRequest = nil;
	self.cover.image = nil;
}

- (void)configureWithPlaylist:(LMPlaylist *)playlist {
	_nameLabel.text = playlist.name ?: @"";
	_countLabel.text = [NSString stringWithFormat:@"%ld 首%@",
		(long)playlist.trackCount,
		([playlist.creatorName length] > 0 ? [NSString stringWithFormat:@" · %@", playlist.creatorName] : @"")];
	UIImage *cached = nil;
	if ([playlist.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:playlist.coverPath size:104];
		cached = [[LMImageLoader shared] cachedImageForURL:url];
		if (cached == nil && url != nil) {
			self.imageRequest = [[LMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
				if (image != nil) self.cover.image = image;
			}];
		}
	}
	self.cover.image = cached;
}

@end
