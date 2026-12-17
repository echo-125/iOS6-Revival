#import <UIKit/UIKit.h>

// Tiny async image view backed by PPImageCache. Designed for reuse inside
// UITableViewCells: the latest requested URL wins and stale completions are ignored.
// v1.2.0: avatars are pre-clipped circular bitmaps (zero layer cornerRadius /
// masksToBounds offscreen rendering); ordinary covers use plain rectangular JPEGs.
@interface PPImageView : UIImageView

@property (nonatomic, copy, readonly) NSString *requestedURLString;
@property (nonatomic, assign, readonly) CGFloat avatarDiameter;
@property (nonatomic, copy) void (^onLoadingStateChanged)(BOOL loading);

- (void)setImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height;
// v1.2.0 (audit P2-4): circular avatar rendered on the background fetch queue.
- (void)setAvatarURLString:(NSString *)urlString diameter:(CGFloat)diameter;
- (void)cancelLoading;

@end
