#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, PPUserVideoListKind) {
    PPUserVideoListKindHistory = 0,
    PPUserVideoListKindToView = 1,
    PPUserVideoListKindFav = 2
};

@interface PPUserVideoListViewController : UIViewController <UITableViewDataSource, UITableViewDelegate>
- (instancetype)initWithKind:(PPUserVideoListKind)kind folderID:(long long)folderID folderTitle:(NSString *)folderTitle;
@end
