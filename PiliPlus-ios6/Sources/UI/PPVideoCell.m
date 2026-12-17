#import "PPVideoCell.h"
#import <QuartzCore/QuartzCore.h>
#import "PPImageView.h"
#import "PPTheme.h"

static NSString *PPDurationString(NSTimeInterval duration) {
    return [PPTheme durationString:duration];
}

@implementation PPVideoRowCell {
    PPImageView *_cover;
    UILabel *_durationLabel;
    UILabel *_titleLabel;
    UILabel *_ownerLabel;
    UILabel *_metaLabel;
    UIView *_progressTrack;
    UIView *_progressFill;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme pageBackground];
        self.contentView.backgroundColor = [PPTheme pageBackground];
        self.selectionStyle = UITableViewCellSelectionStyleGray;
        _cover = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 8.0, 120.0, 72.0)];
        [self.contentView addSubview:_cover];
        // v1.2.0: 2 px pink watched-progress line along the bottom edge of the cover.
        _progressTrack = [[UIView alloc] initWithFrame:CGRectMake(8.0, 8.0 + 72.0 - 2.0, 120.0, 2.0)];
        _progressTrack.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.35];
        _progressTrack.hidden = YES;
        [self.contentView addSubview:_progressTrack];
        _progressFill = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 0.0, 2.0)];
        _progressFill.backgroundColor = [PPTheme pinkColor];
        [_progressTrack addSubview:_progressFill];
        _durationLabel = [PPTheme labelWithFrame:CGRectMake(8.0 + 120.0 - 48.0, 8.0 + 72.0 - 17.0, 46.0, 15.0)
                                           font:[PPTheme fontOfSize:10.0]
                                          color:[UIColor whiteColor]];
        _durationLabel.textAlignment = NSTextAlignmentCenter;
        _durationLabel.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
        [self.contentView addSubview:_durationLabel];
        _titleLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 4.0, 176.0, 38.0)
                                         font:[PPTheme boldFontOfSize:14.0]
                                        color:[PPTheme textColor]];
        _titleLabel.numberOfLines = 2;
        [self.contentView addSubview:_titleLabel];
        _ownerLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 46.0, 176.0, 16.0)
                                         font:[PPTheme fontOfSize:11.0]
                                        color:[PPTheme secondaryTextColor]];
        [self.contentView addSubview:_ownerLabel];
        _metaLabel = [PPTheme labelWithFrame:CGRectMake(136.0, 63.0, 176.0, 16.0)
                                        font:[PPTheme fontOfSize:10.5]
                                       color:[PPTheme weakTextColor]];
        [self.contentView addSubview:_metaLabel];
        UIView *separator = [[UIView alloc] initWithFrame:CGRectMake(136.0, 87.0, 176.0, 0.5)];
        separator.backgroundColor = [PPTheme separatorColor];
        [self.contentView addSubview:separator];
    }
    return self;
}

- (void)setProgressVisible:(BOOL)visible ratio:(CGFloat)ratio {
    if (!visible || ratio <= 0.0) {
        _progressTrack.hidden = YES;
        return;
    }
    if (ratio > 1.0) ratio = 1.0;
    _progressTrack.hidden = NO;
    CGRect track = _progressTrack.frame;
    _progressFill.frame = CGRectMake(0.0, 0.0, floor(track.size.width * ratio), 2.0);
}

// v1.2.0 meta: owner label carries the name; the second line carries ONLY the
// play count, so the uploader name is no longer duplicated on every card.
- (void)configureWithItem:(PPFeedVideoItem *)item {
    _titleLabel.text = item.title;
    _ownerLabel.text = [NSString stringWithFormat:@"UP主  %@", item.ownerName.length > 0 ? item.ownerName : @"未知"];
    _metaLabel.text = [NSString stringWithFormat:@"%@ 播放", [PPTheme countString:item.viewCount]];
    _durationLabel.text = PPDurationString(item.duration);
    [self setProgressVisible:NO ratio:0.0];
    [_cover setImageURLString:item.pic width:320 height:200];
}

- (void)configureWithUserVideo:(PPUserVideoItem *)item {
    _titleLabel.text = item.title;
    _ownerLabel.text = [NSString stringWithFormat:@"UP主  %@", item.ownerName.length > 0 ? item.ownerName : @"未知"];
    // v1.2.0: drop the duplicated total duration (already on the cover badge);
    // show only the watched position, plus a 2 px pink progress line.
    BOOL hasProgress = (item.progress >= 1.0 && (item.duration <= 0.0 || item.progress < item.duration - 3.0));
    NSMutableString *meta = [NSMutableString string];
    if (hasProgress) {
        [meta appendFormat:@"看到 %@", [PPTheme durationString:item.progress]];
    } else if (item.progress > 0.0) {
        [meta setString:@"已观看"];
    } else {
        [meta setString:@"未观看"];
    }
    if (item.viewCount > 0) {
        [meta appendFormat:@" · %@ 播放", [PPTheme countString:item.viewCount]];
    }
    _metaLabel.text = meta;
    _durationLabel.text = [PPTheme durationString:item.duration];
    CGFloat ratio = (item.duration > 0.0) ? (CGFloat)(item.progress / item.duration) : 0.0;
    [self setProgressVisible:hasProgress ratio:ratio];
    [_cover setImageURLString:item.cover width:320 height:200];
}

@end

@implementation PPVideoGridCell {
    UIView *_leftCard;
    UIView *_rightCard;
    PPImageView *_leftCover;
    PPImageView *_rightCover;
    UILabel *_leftDuration;
    UILabel *_rightDuration;
    UILabel *_leftTitle;
    UILabel *_rightTitle;
    UILabel *_leftMeta;
    UILabel *_rightMeta;
    UIButton *_leftButton;
    UIButton *_rightButton;
    PPFeedVideoItem *_leftItem;
    PPFeedVideoItem *_rightItem;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        // v1.2.0: #F4F4F4 page + white cards with a 1 px #E5E5E5 border (no corner radius).
        self.backgroundColor = [PPTheme groupBackground];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        self.contentView.backgroundColor = [PPTheme groupBackground];
        _leftCard = [self cardAtX:8.0];
        _rightCard = [self cardAtX:164.0];
        [self.contentView addSubview:_leftCard];
        [self.contentView addSubview:_rightCard];
        _leftCover = [[PPImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, 148.0, 92.0)];
        _rightCover = [[PPImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, 148.0, 92.0)];
        [_leftCard addSubview:_leftCover];
        [_rightCard addSubview:_rightCover];
        _leftDuration = [self durationBadgeInCard:_leftCard];
        _rightDuration = [self durationBadgeInCard:_rightCard];
        _leftTitle = [PPTheme labelWithFrame:CGRectMake(4.0, 96.0, 140.0, 31.0)
                                        font:[PPTheme fontOfSize:12.5]
                                       color:[PPTheme textColor]];
        _rightTitle = [PPTheme labelWithFrame:CGRectMake(4.0, 96.0, 140.0, 31.0)
                                         font:[PPTheme fontOfSize:12.5]
                                        color:[PPTheme textColor]];
        _leftTitle.numberOfLines = 2;
        _rightTitle.numberOfLines = 2;
        [_leftCard addSubview:_leftTitle];
        [_rightCard addSubview:_rightTitle];
        _leftMeta = [PPTheme labelWithFrame:CGRectMake(4.0, 128.0, 140.0, 16.0)
                                       font:[PPTheme fontOfSize:10.0]
                                      color:[PPTheme weakTextColor]];
        _rightMeta = [PPTheme labelWithFrame:CGRectMake(4.0, 128.0, 140.0, 16.0)
                                        font:[PPTheme fontOfSize:10.0]
                                       color:[PPTheme weakTextColor]];
        [_leftCard addSubview:_leftMeta];
        [_rightCard addSubview:_rightMeta];
        _leftButton = [self overlayButtonInCard:_leftCard tag:0];
        _rightButton = [self overlayButtonInCard:_rightCard tag:1];
        [_leftCard addSubview:_leftButton];
        [_rightCard addSubview:_rightButton];
    }
    return self;
}

- (UIView *)cardAtX:(CGFloat)x {
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(x, 4.0, 148.0, 148.0)];
    card.backgroundColor = [PPTheme pageBackground];
    card.layer.borderColor = [PPTheme cardBorderColor].CGColor;
    card.layer.borderWidth = 0.5;
    card.clipsToBounds = YES;
    return card;
}

- (UILabel *)durationBadgeInCard:(UIView *)card {
    UILabel *label = [PPTheme labelWithFrame:CGRectMake(148.0 - 48.0, 92.0 - 17.0, 46.0, 15.0)
                                        font:[PPTheme fontOfSize:10.0]
                                       color:[UIColor whiteColor]];
    label.textAlignment = NSTextAlignmentCenter;
    label.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
    [card addSubview:label];
    return label;
}

- (UIButton *)overlayButtonInCard:(UIView *)card tag:(NSInteger)tag {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = card.bounds;
    button.tag = tag;
    button.backgroundColor = [UIColor clearColor];
    [button addTarget:self action:@selector(cardTapped:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}

// v1.2.0: "<UP name> · <N> 播放" with a middle truncation that protects the
// play count on the narrow 140 pt meta line.
- (NSString *)gridMetaTextForItem:(PPFeedVideoItem *)item {
    NSString *name = item.ownerName.length > 0 ? item.ownerName : @"未知";
    NSString *plays = [NSString stringWithFormat:@"%@ 播放", [PPTheme countString:item.viewCount]];
    UIFont *font = [PPTheme fontOfSize:10.0];
    CGFloat maxWidth = 140.0;
    NSString *candidate = [NSString stringWithFormat:@"%@ · %@", name, plays];
    if ([candidate sizeWithFont:font].width <= maxWidth) return candidate;
    // Truncate the owner name first, keep the play count intact.
    NSString *suffix = [NSString stringWithFormat:@" · %@", plays];
    CGFloat available = maxWidth - [suffix sizeWithFont:font].width;
    if (available < 20.0) available = 20.0;
    NSMutableString *shortName = [name mutableCopy];
    while ([shortName length] > 1 && [shortName sizeWithFont:font].width > available) {
        [shortName deleteCharactersInRange:NSMakeRange([shortName length] - 1, 1)];
    }
    if ([shortName length] < [name length]) shortName = [[shortName stringByAppendingString:@"…"] mutableCopy];
    return [NSString stringWithFormat:@"%@%@", shortName, suffix];
}

- (void)configureWithLeftItem:(PPFeedVideoItem *)leftItem rightItem:(PPFeedVideoItem *)rightItem {
    _leftItem = leftItem;
    _rightItem = rightItem;
    _leftButton.hidden = (leftItem == nil);
    _leftCard.hidden = (leftItem == nil);
    _rightButton.hidden = (rightItem == nil);
    _rightCard.hidden = (rightItem == nil);
    if (leftItem != nil) {
        _leftTitle.text = leftItem.title;
        _leftMeta.text = [self gridMetaTextForItem:leftItem];
        _leftDuration.text = PPDurationString(leftItem.duration);
        [_leftCover setImageURLString:leftItem.pic width:320 height:200];
    }
    if (rightItem != nil) {
        _rightTitle.text = rightItem.title;
        _rightMeta.text = [self gridMetaTextForItem:rightItem];
        _rightDuration.text = PPDurationString(rightItem.duration);
        [_rightCover setImageURLString:rightItem.pic width:320 height:200];
    }
}

- (void)cardTapped:(UIButton *)sender {
    PPFeedVideoItem *item = sender.tag == 0 ? _leftItem : _rightItem;
    if (item != nil && self.onSelectItem) self.onSelectItem(item);
}

- (void)prepareForReuse {
    [super prepareForReuse];
    _leftItem = nil;
    _rightItem = nil;
    [_leftCover cancelLoading];
    [_rightCover cancelLoading];
}

@end

@implementation PPCommentCell {
    PPImageView *_avatar;
    UILabel *_nameLabel;
    UILabel *_timeLabel;
    UILabel *_likeLabel;
    UILabel *_messageLabel;
    UIButton *_repliesButton;
}

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
    if (self) {
        self.backgroundColor = [PPTheme pageBackground];
        self.selectionStyle = UITableViewCellSelectionStyleNone;
        _avatar = [[PPImageView alloc] initWithFrame:CGRectMake(8.0, 8.0, 32.0, 32.0)];
        // v1.2.0 (P2-4): circular avatar is a pre-clipped bitmap; no layer cornerRadius/masksToBounds.
        [self.contentView addSubview:_avatar];
        _nameLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 6.0, 190.0, 18.0)
                                        font:[PPTheme fontOfSize:12.5]
                                       color:[PPTheme blueColor]];
        [self.contentView addSubview:_nameLabel];
        _likeLabel = [PPTheme labelWithFrame:CGRectMake(250.0, 6.0, 62.0, 16.0)
                                        font:[PPTheme fontOfSize:10.5]
                                       color:[PPTheme weakTextColor]];
        _likeLabel.textAlignment = NSTextAlignmentRight;
        [self.contentView addSubview:_likeLabel];
        _timeLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 24.0, 180.0, 13.0)
                                        font:[PPTheme fontOfSize:10.0]
                                       color:[PPTheme weakTextColor]];
        [self.contentView addSubview:_timeLabel];
        _messageLabel = [PPTheme labelWithFrame:CGRectMake(48.0, 40.0, 264.0, 18.0)
                                           font:[PPTheme fontOfSize:13.5]
                                          color:[PPTheme textColor]];
        _messageLabel.numberOfLines = 0;
        [self.contentView addSubview:_messageLabel];
        // v1.2.0: inline link aligned to the comment body (no heavy full-width grey bar),
        // 44 pt tall touch target for the replies row.
        _repliesButton = [PPTheme buttonWithFrame:CGRectMake(48.0, 60.0, 264.0, 44.0)
                                            title:@"查看回复 ›"
                                           action:@selector(repliesTapped)
                                           target:self];
        _repliesButton.titleLabel.font = [PPTheme fontOfSize:12.0];
        _repliesButton.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _repliesButton.backgroundColor = [UIColor clearColor];
        [_repliesButton setTitleColor:[PPTheme blueColor] forState:UIControlStateNormal];
        [self.contentView addSubview:_repliesButton];
    }
    return self;
}

+ (CGFloat)textHeightForReply:(PPReplyItem *)reply width:(CGFloat)width {
    NSString *text = [PPTheme emojiText:reply.message ?: @""];
    UIFont *font = [PPTheme fontOfSize:13.5];
    CGSize size = [text sizeWithFont:font constrainedToSize:CGSizeMake(width, 1000.0) lineBreakMode:NSLineBreakByWordWrapping];
    return MAX(18.0, ceil(size.height));
}

+ (CGFloat)heightForReply:(PPReplyItem *)reply width:(CGFloat)width {
    CGFloat textHeight = [self textHeightForReply:reply width:width];
    return 40.0 + textHeight + (reply.replyCount > 0 ? 48.0 : 0.0) + 8.0;
}

- (void)configureWithReply:(PPReplyItem *)reply {
    _nameLabel.text = reply.userName;
    _timeLabel.text = [PPTheme timeStringForTimestamp:reply.ctime];
    _likeLabel.text = [NSString stringWithFormat:@"赞 %@", [PPTheme countString:reply.likeCount]];
    _messageLabel.text = [PPTheme emojiText:reply.message];
    [_avatar setAvatarURLString:reply.avatarURL diameter:32.0];
    CGFloat textHeight = [[self class] textHeightForReply:reply width:264.0];
    _messageLabel.frame = CGRectMake(48.0, 40.0, 264.0, textHeight);
    if (reply.replyCount > 0) {
        _repliesButton.hidden = NO;
        _repliesButton.frame = CGRectMake(48.0, 40.0 + textHeight + 2.0, 264.0, 44.0);
        [_repliesButton setTitle:[NSString stringWithFormat:@"查看全部 %ld 条回复 ›", (long)reply.replyCount] forState:UIControlStateNormal];
    } else {
        _repliesButton.hidden = YES;
    }
}

- (void)repliesTapped {
    if (self.onOpenReplies) self.onOpenReplies();
}

- (void)prepareForReuse {
    [super prepareForReuse];
    self.onOpenReplies = nil;
    [_avatar cancelLoading];
}

@end
