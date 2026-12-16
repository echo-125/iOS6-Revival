#import <UIKit/UIKit.h>

@interface PPImageViewerViewController : UIViewController <UIScrollViewDelegate>
- (instancetype)initWithImageURLStrings:(NSArray *)urlStrings startIndex:(NSInteger)startIndex;
@end
