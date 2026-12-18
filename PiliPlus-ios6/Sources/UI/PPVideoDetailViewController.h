#import <UIKit/UIKit.h>

// Video detail + player + read-only comments + related/auto-next.
@interface PPVideoDetailViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UIGestureRecognizerDelegate>

@property (nonatomic, copy, readonly) NSString *bvid;
@property (nonatomic, assign) NSTimeInterval cloudProgress;
@property (nonatomic, assign) BOOL hasCloudProgress;
@property (nonatomic, assign, readonly) BOOL isFullscreenMode;
@property (nonatomic, copy, readonly) NSString *displayedQualityLabel;
@property (nonatomic, assign, readonly) NSUInteger currentRouteAttempts;
@property (nonatomic, assign, readonly) NSInteger loadedCommentCount;
@property (nonatomic, assign, readonly) BOOL playerReady;
@property (nonatomic, assign, readonly) NSTimeInterval playbackTime;
@property (nonatomic, assign, readonly) float playbackRate;
@property (nonatomic, assign, readonly) NSTimeInterval lastSeekMilliseconds;
@property (nonatomic, copy, readonly) NSString *currentRouteName;

- (instancetype)initWithBVID:(NSString *)bvid;
- (instancetype)initWithBVID:(NSString *)bvid aid:(long long)aid cid:(long long)cid;

// UI actions are exposed for both target/action wiring and in-app autotests.
- (void)toggleFullscreen:(id)sender;
- (void)selectQuality:(id)sender;
- (void)togglePlayPause:(id)sender;
- (void)seekBy:(NSTimeInterval)delta;
- (void)reloadComments;

@end
