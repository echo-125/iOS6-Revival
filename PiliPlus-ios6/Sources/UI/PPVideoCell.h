#import <UIKit/UIKit.h>
#import "PPFeedAPI.h"
#import "PPReplyAPI.h"
#import "PPPersonalAPI.h"

// Fixed-height 88 pt single-column video row.
@interface PPVideoRowCell : UITableViewCell
- (void)configureWithItem:(PPFeedVideoItem *)item;
- (void)configureWithUserVideo:(PPUserVideoItem *)item;
@end

// Fixed-height 156 pt two-card grid row (148 pt cards, 8 pt gutters).
@interface PPVideoGridCell : UITableViewCell
@property (nonatomic, copy) void (^onSelectItem)(PPFeedVideoItem *item);
- (void)configureWithLeftItem:(PPFeedVideoItem *)leftItem rightItem:(PPFeedVideoItem *)rightItem;
@end

// Precomputed-height read-only comment cell.
@interface PPCommentCell : UITableViewCell
@property (nonatomic, copy) void (^onOpenReplies)(void);
- (void)configureWithReply:(PPReplyItem *)reply;
+ (CGFloat)heightForReply:(PPReplyItem *)reply width:(CGFloat)width;
@end
