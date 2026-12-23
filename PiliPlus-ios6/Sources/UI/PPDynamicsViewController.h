#import <UIKit/UIKit.h>

@class PPDynamicItem;

// Reusable card cell for both the Dynamics tab and UP space "动态" tab.
@interface PPDynamicViewCell : UITableViewCell
@property (nonatomic, copy) void (^onOpenAuthor)(long long mid);
@property (nonatomic, copy) void (^onOpenVideo)(NSString *bvid);
@property (nonatomic, copy) void (^onOpenImage)(NSInteger index);
- (void)configureWithItem:(PPDynamicItem *)item textHeight:(CGFloat)textHeight;
+ (CGFloat)textHeightForItem:(PPDynamicItem *)item width:(CGFloat)width;
+ (CGFloat)heightForItem:(PPDynamicItem *)item width:(CGFloat)width textHeight:(CGFloat)textHeight;
@end

@interface PPDynamicsViewController : UIViewController
@property (nonatomic, assign, readonly) BOOL showsLoginPrompt;
@property (nonatomic, assign, readonly) NSInteger visibleItemCount;
@end
