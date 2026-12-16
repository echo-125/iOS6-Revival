#import <UIKit/UIKit.h>

@interface PPMeViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, assign, readonly) BOOL showsLoggedOutState;
@end
