#import <UIKit/UIKit.h>

@interface PPReplyThreadViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (instancetype)initWithAid:(long long)aid rootRpid:(long long)rootRpid;
@end
