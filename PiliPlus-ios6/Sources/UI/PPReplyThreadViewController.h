#import <UIKit/UIKit.h>

@interface PPReplyThreadViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, assign) BOOL inlineMode;
@property (nonatomic, copy) void (^onClose)(void);
- (instancetype)initWithAid:(long long)aid rootRpid:(long long)rootRpid;
@end
