#import <UIKit/UIKit.h>

@interface PPSpaceViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, assign, readonly) long long mid;
- (instancetype)initWithMid:(long long)mid;
@end
