#import <UIKit/UIKit.h>

@interface PPSearchViewController : UIViewController
@property (nonatomic, assign, readonly) NSInteger resultCount;
@property (nonatomic, copy, readonly) NSString *activeKeyword;
// v1.2.1: landing page (search home) introspection for UI tests.
@property (nonatomic, copy, readonly) NSString *defaultKeyword;        // display hint (show_name)
@property (nonatomic, copy, readonly) NSString *defaultQueryKeyword;   // real keyword (name)
@property (nonatomic, assign, readonly) NSInteger hotWordCount;        // top-10 list actually shown
@property (nonatomic, assign, readonly) NSInteger discoverWordCount;   // discovery words actually shown
@property (nonatomic, assign, readonly) NSInteger discoverRequestCount;
@property (nonatomic, assign, readonly) NSInteger discoverRefreshCount;
- (void)searchWithKeyword:(NSString *)keyword;
- (NSArray *)displayedHotWords;
- (NSArray *)displayedDiscoverWords;
- (void)refreshDiscover;
- (void)submitSearchFromBar;
// v1.4.1: re-read the search layout preference without faking a lifecycle call.
- (void)applyLayoutPreference;
@end
