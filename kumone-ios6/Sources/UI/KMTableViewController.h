#import <UIKit/UIKit.h>

@interface KMTableViewController : UITableViewController

@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) UIActivityIndicatorView *loadingSpinner;
@property (nonatomic, copy) NSString *emptyMessage;
@property (nonatomic, assign) BOOL showsLoadingSpinner;

- (void)updateEmptyState;
- (void)retryVisibleCovers;
- (CGFloat)bottomReservedHeight;

@end
