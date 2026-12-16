#import <UIKit/UIKit.h>

@interface PPSearchViewController : UIViewController
@property (nonatomic, assign, readonly) NSInteger resultCount;
@property (nonatomic, copy, readonly) NSString *activeKeyword;
- (void)searchWithKeyword:(NSString *)keyword;
@end
