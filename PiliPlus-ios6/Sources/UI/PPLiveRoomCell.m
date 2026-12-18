#import "PPLiveRoomCell.h"
#import "PPLiveAPI.h"
#import "PPImageView.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>

@implementation PPLiveRoomCell {
    UIView *_cardView;
    PPImageView *_cover;
    UILabel *_liveBadge;
    UILabel *_titleLabel;
    UILabel *_ownerLabel;
    UILabel *_metaLabel;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme groupBackground];
        self.contentView.backgroundColor = [PPTheme groupBackground];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _cardView = [[UIView alloc] initWithFrame:CGRectMake(8.0, 6.0, 304.0, 88.0)];
        _cardView.backgroundColor = [UIColor whiteColor];
        _cardView.layer.borderWidth = 0.5;
        _cardView.layer.borderColor = [PPTheme separatorColor].CGColor;
        [self.contentView addSubview:_cardView];
        _cover = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 8.0, 120.0, 72.0)];
        [_cardView addSubview:_cover];
        _liveBadge = [PPTheme labelWithFrame:CGRectMake(12.0, 12.0, 42.0, 16.0)
                                        font:[PPTheme boldFontOfSize:9.5]
                                       color:[UIColor whiteColor]];
        _liveBadge.text = @"直播中";
        _liveBadge.textAlignment = NSTextAlignmentCenter;
        _liveBadge.backgroundColor = [PPTheme pinkColor];
        [_cardView addSubview:_liveBadge];
        _titleLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 7.0, 160.0, 38.0)
                                         font:[PPTheme boldFontOfSize:13.5]
                                        color:[PPTheme textColor]];
        _titleLabel.numberOfLines = 2;
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_cardView addSubview:_titleLabel];
        _ownerLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 48.0, 160.0, 17.0)
                                         font:[PPTheme fontOfSize:11.0]
                                        color:[PPTheme secondaryTextColor]];
        _ownerLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_cardView addSubview:_ownerLabel];
        _metaLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 67.0, 160.0, 16.0)
                                        font:[PPTheme fontOfSize:10.5]
                                       color:[PPTheme weakTextColor]];
        _metaLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_cardView addSubview:_metaLabel];
    }
    return self;
}

- (void)configureWithRoom:(PPLiveRoomItem *)room {
    _titleLabel.text = [room.title length] > 0 ? room.title : @"直播间";
    _ownerLabel.text = [NSString stringWithFormat:@"主播  %@", [room.uname length] > 0 ? room.uname : @"未知"];
    NSString *area = [room.areaName length] > 0 ? room.areaName : ([room.parentAreaName length] > 0 ? room.parentAreaName : @"直播");
    _metaLabel.text = room.online > 0 ? [NSString stringWithFormat:@"%@ · %@ 人气", area, [PPTheme countString:room.online]] : area;
    if ([room.cover length] > 0) {
        [_cover setImageURLString:room.cover width:240 height:150];
    } else {
        [_cover cancelLoading];
        _cover.image = nil;
    }
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [_cover cancelLoading];
}

@end
