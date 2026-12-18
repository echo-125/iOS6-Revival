#import "PPLiveRoomGridCell.h"
#import "PPLiveAPI.h"
#import "PPImageView.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>

static const CGFloat PPLiveGridCardWidth = 148.0;
static const CGFloat PPLiveGridCardHeight = 156.0;
static const CGFloat PPLiveGridCoverHeight = 83.0;

@interface PPLiveGridCard : UIControl
@end

@interface PPLiveGridCard ()
- (void)configureWithRoom:(PPLiveRoomItem *)room;
@end

@implementation PPLiveGridCard {
    PPImageView *_cover;
    UILabel *_badge;
    UILabel *_title;
    UILabel *_owner;
    UILabel *_meta;
    UIView *_hairline;
}

- (id)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.backgroundColor = [UIColor whiteColor];
        self.layer.borderWidth = 0.5;
        self.layer.borderColor = [PPTheme separatorColor].CGColor;
        _cover = [[PPImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, PPLiveGridCardWidth, PPLiveGridCoverHeight)];
        [self addSubview:_cover];
        _badge = [PPTheme labelWithFrame:CGRectMake(5.0, 5.0, 44.0, 16.0)
                                   font:[PPTheme boldFontOfSize:9.0]
                                  color:[UIColor whiteColor]];
        _badge.text = @"直播中";
        _badge.textAlignment = NSTextAlignmentCenter;
        UIImage *badgeBG = [UIImage imageNamed:@"search_badge_hot"];
        if (badgeBG != nil) {
            UIImageView *badgeBack = [[UIImageView alloc] initWithImage:[badgeBG resizableImageWithCapInsets:UIEdgeInsetsMake(0.0, 9.0, 0.0, 9.0)]];
            badgeBack.frame = _badge.frame;
            [self addSubview:badgeBack];
        }
        [self addSubview:_badge];
        _title = [PPTheme labelWithFrame:CGRectMake(6.0, PPLiveGridCoverHeight + 5.0, PPLiveGridCardWidth - 12.0, 34.0)
                                    font:[PPTheme boldFontOfSize:12.5]
                                   color:[PPTheme textColor]];
        _title.numberOfLines = 2;
        _title.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_title];
        _owner = [PPTheme labelWithFrame:CGRectMake(6.0, PPLiveGridCoverHeight + 38.0, PPLiveGridCardWidth - 12.0, 14.0)
                                    font:[PPTheme fontOfSize:10.5]
                                   color:[PPTheme secondaryTextColor]];
        _owner.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_owner];
        _hairline = [[UIView alloc] initWithFrame:CGRectMake(6.0, PPLiveGridCoverHeight + 52.0, PPLiveGridCardWidth - 12.0, 0.5)];
        _hairline.backgroundColor = [PPTheme separatorColor];
        [self addSubview:_hairline];
        _meta = [PPTheme labelWithFrame:CGRectMake(6.0, PPLiveGridCoverHeight + 54.0, PPLiveGridCardWidth - 12.0, 13.0)
                                   font:[PPTheme fontOfSize:9.5]
                                  color:[PPTheme weakTextColor]];
        _meta.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_meta];
    }
    return self;
}

- (void)configureWithRoom:(PPLiveRoomItem *)room {
    _title.text = [room.title length] > 0 ? room.title : @"直播间";
    _owner.text = [room.uname length] > 0 ? room.uname : @"未知主播";
    NSString *area = [room.areaName length] > 0 ? room.areaName : ([room.parentAreaName length] > 0 ? room.parentAreaName : @"直播");
    _meta.text = room.online > 0 ? [NSString stringWithFormat:@"%@ · %@ 人气", area, [PPTheme countString:room.online]] : area;
    if ([room.cover length] > 0) {
        [_cover setImageURLString:room.cover width:240 height:135];
    } else {
        [_cover cancelLoading];
        _cover.image = nil;
    }
}

@end

@implementation PPLiveRoomGridCell {
    PPLiveGridCard *_leftCard;
    PPLiveGridCard *_rightCard;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme groupBackground];
        self.contentView.backgroundColor = [PPTheme groupBackground];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _leftCard = [[PPLiveGridCard alloc] initWithFrame:CGRectMake(8.0, 6.0, PPLiveGridCardWidth, PPLiveGridCardHeight)];
        _rightCard = [[PPLiveGridCard alloc] initWithFrame:CGRectMake(8.0 + PPLiveGridCardWidth + 8.0, 6.0, PPLiveGridCardWidth, PPLiveGridCardHeight)];
        _leftCard.tag = 0;
        _rightCard.tag = 1;
        [_leftCard addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [_rightCard addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
        [self.contentView addSubview:_leftCard];
        [self.contentView addSubview:_rightCard];
    }
    return self;
}

- (void)configureWithLeftRoom:(PPLiveRoomItem *)left rightRoom:(PPLiveRoomItem *)right {
    [_leftCard configureWithRoom:left];
    _leftCard.hidden = (left == nil);
    if (right != nil) {
        [_rightCard configureWithRoom:right];
        _rightCard.hidden = NO;
    } else {
        _rightCard.hidden = YES;
    }
}

- (void)cardTapped:(UIControl *)sender {
    if (self.onSelect != nil) self.onSelect(sender.tag);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _leftCard.hidden = NO;
    _rightCard.hidden = YES;
}

@end
