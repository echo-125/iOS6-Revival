#import <UIKit/UIKit.h>

// Tiny async image view backed by PPImageCache. Designed for reuse inside
// UITableViewCells: the latest requested URL wins and stale completions are ignored.
@interface PPImageView : UIImageView

@property (nonatomic, copy, readonly) NSString *requestedURLString;
@property (nonatomic, copy) void (^onLoadingStateChanged)(BOOL loading);

- (void)setImageURLString:(NSString *)urlString width:(NSInteger)width height:(NSInteger)height;
- (void)cancelLoading;

@end
