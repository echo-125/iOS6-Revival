#import "RRStationCell.h"
#import "RRStation.h"
#import "RRTheme.h"
#import "RRImageCache.h"

@interface RRStationCell () {
	UIImageView *_iconView;
	UILabel *_titleLabel;
	UILabel *_subtitleLabel;
	UIImageView *_badgeView;
	UIView *_bottomLine;
	UIView *_rowBGView;
	NSString *_currentIconURL;
}
@end

@implementation RRStationCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleBlue;
		self.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

		_iconView = [[UIImageView alloc] initWithFrame:CGRectMake(10, 8, 40, 40)];
		_iconView.opaque = NO;
		_iconView.backgroundColor = [UIColor clearColor];
		[self.contentView addSubview:_iconView];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(58, 9, 212, 20)];
		_titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
		_titleLabel.textColor = [RRTheme primaryTextColor];
		_titleLabel.highlightedTextColor = [UIColor whiteColor];
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_titleLabel.opaque = YES;
		[self.contentView addSubview:_titleLabel];

		_subtitleLabel = [[UILabel alloc] initWithFrame:CGRectMake(58, 31, 212, 16)];
		_subtitleLabel.font = [UIFont systemFontOfSize:11.5];
		_subtitleLabel.textColor = [RRTheme secondaryTextColor];
		_subtitleLabel.highlightedTextColor = [UIColor colorWithWhite:0.92 alpha:1.0];
		_subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_subtitleLabel.opaque = YES;
		[self.contentView addSubview:_subtitleLabel];

		_badgeView = [[UIImageView alloc] initWithFrame:CGRectMake(274, 21, 14, 14)];
		_badgeView.backgroundColor = [UIColor clearColor];
		_badgeView.opaque = NO;
		[self.contentView addSubview:_badgeView];

		_bottomLine = [[UIView alloc] initWithFrame:CGRectMake(0, 55, 320, 1)];
		_bottomLine.backgroundColor = [RRTheme separatorColor];
		_bottomLine.opaque = YES;
		[self.contentView addSubview:_bottomLine];

		_rowBGView = [[UIView alloc] initWithFrame:CGRectZero];
		_rowBGView.opaque = YES;
		self.backgroundView = _rowBGView;
		// Keep bottom hairline full-width including under the disclosure chevron
		UIView *fullLine = [[UIView alloc] initWithFrame:CGRectMake(0, 55, 320, 1)];
		fullLine.backgroundColor = [RRTheme separatorColor];
		fullLine.opaque = YES;
		[_rowBGView addSubview:fullLine];
		_bottomLine.hidden = YES;
	}
	return self;
}

- (void)configureWithStation:(RRStation *)station rowIdx:(NSInteger)rowIdx isFavorite:(BOOL)isFav isPlaying:(BOOL)isPlaying {
	UIColor *bg = (rowIdx % 2 == 0) ? [RRTheme rowColorEven] : [RRTheme rowColorOdd];
	self.backgroundColor = bg;
	_rowBGView.backgroundColor = bg;
	self.contentView.backgroundColor = bg;
	_titleLabel.backgroundColor = bg;
	_subtitleLabel.backgroundColor = bg;

	_titleLabel.text = station.name ?: @"未命名电台";
	_titleLabel.textColor = isPlaying ? [RRTheme accentBlueColor] : [RRTheme primaryTextColor];
	_subtitleLabel.text = [station subtitleSummary];

	if (isPlaying) {
		_badgeView.image = [RRTheme ledImageForState:0];
		_badgeView.hidden = NO;
	} else if (isFav) {
		_badgeView.image = [RRTheme starImageFilled:YES size:14.0];
		_badgeView.hidden = NO;
	} else {
		_badgeView.image = nil;
		_badgeView.hidden = YES;
	}

	UIImage *placeholder = [RRTheme stationPlaceholderBadgeForKey:station.name ?: @"R" size:40.0];
	_iconView.image = placeholder;
	_currentIconURL = [station.faviconURL copy];
	if ([_currentIconURL length] > 0) {
		__weak RRStationCell *weakSelf = self;
		NSString *reqURL = _currentIconURL;
		[[RRImageCache sharedCache] loadIconForURL:reqURL size:40.0 completion:^(UIImage *image, NSString *urlString) {
			RRStationCell *ss = weakSelf;
			if (!ss || !image) return;
			if ([ss->_currentIconURL isEqualToString:urlString]) {
				ss->_iconView.image = image;
			}
		}];
	}
}

- (void)prepareForReuse {
	[super prepareForReuse];
	_currentIconURL = nil;
}

@end
