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
@property (nonatomic, readonly) NSInteger dialMidDragSwitchCount;
@property (nonatomic, readonly) NSInteger dialLockSwitchCount;
@property (nonatomic, readonly) BOOL isCabinetImageLoaded;
@property (nonatomic, readonly) CGRect cabinetFrame;
@property (nonatomic, readonly) CGRect backCardFrame;
@property (nonatomic, readonly) CGRect dialNeedleFrameInWindow;
@property (nonatomic, readonly) CGRect dialTextZoneInWindow;
@property (nonatomic, readonly, strong) UIScrollView *dialScrollView;

- (void)flipCoverCardAnimated:(BOOL)animated;
- (void)handleCabinetTapAtPoint:(CGPoint)pointInFrontView;
- (void)suspendDisplayLinkForLandscape;
- (void)resumeDisplayLinkAfterLandscape;
- (BOOL)isDisplayLinkSuspended;
- (void)refreshCoverBackContent;
- (CGFloat)meterBarHeightAtIndex:(NSInteger)index;
- (void)syncNeedleToStation;
- (void)resetDialCounters;
- (void)simulateDialScrollBySlots:(NSInteger)slotDelta lockOnEnd:(BOOL)lock;
- (void)purgeForImmersiveLandscape;

@end
