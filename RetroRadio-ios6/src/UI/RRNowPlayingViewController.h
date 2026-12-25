#import <UIKit/UIKit.h>

@interface RRNowPlayingViewController : UIViewController

@property (nonatomic, readonly) BOOL isShowingPauseIcon;
@property (nonatomic, readonly) BOOL isShowingPlayingLED;
@property (nonatomic, readonly) BOOL isShowingCoverBack;
@property (nonatomic, readonly) NSInteger artworkSource;
@property (nonatomic, readonly, copy) NSString *artworkSourceLabel;
@property (nonatomic, readonly) BOOL isLoading;
@property (nonatomic, readonly, copy) NSString *loadingStageText;
@property (nonatomic, readonly) BOOL isLoadingSpinnerVisible;
@property (nonatomic, readonly) BOOL isDisplayLinkPaused;

- (void)flipCoverCardAnimated:(BOOL)animated;
- (void)handleCabinetTapAtPoint:(CGPoint)pointInFrontView;
- (void)suspendDisplayLinkForLandscape;
- (void)resumeDisplayLinkAfterLandscape;
- (BOOL)isDisplayLinkSuspended;
- (void)refreshCoverBackContent;
- (CGFloat)meterBarHeightAtIndex:(NSInteger)index;

@end