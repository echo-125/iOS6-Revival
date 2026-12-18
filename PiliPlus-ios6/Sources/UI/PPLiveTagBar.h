#import <UIKit/UIKit.h>

@class PPLiveTagItem;
@class PPLiveTagBar;

@protocol PPLiveTagBarDelegate <NSObject>
- (void)liveTagBar:(PPLiveTagBar *)bar didSelectIndex:(NSInteger)index;
- (void)liveTagBarDidTapExpand:(PPLiveTagBar *)bar;
@end

// v1.4.0: compact horizontally scrollable default-category bar shown under the
// home channel bar only while the 直播 channel is selected. Pure frame layout,
// pills use pre-rendered stretchable PNGs (no cornerRadius + masksToBounds).
@interface PPLiveTagBar : UIView
@property (nonatomic, weak) id<PPLiveTagBarDelegate> delegate;
@property (nonatomic, assign, readonly) NSInteger selectedIndex;
@property (nonatomic, assign, readonly) NSInteger tagCount;
- (void)setTags:(NSArray *)tags selectedIndex:(NSInteger)index;
- (void)selectIndex:(NSInteger)index;
- (NSString *)titleAtIndex:(NSInteger)index;
@end