#import <UIKit/UIKit.h>

// Notification posted when full-screen landscape receiver takes over the screen.
extern NSString *const RRDidEnterImmersiveLandscapeNotification;

typedef NS_ENUM(NSInteger, RRMapSheetDetent) {
    RRMapSheetDetentMinimized = 0, // y = H - 34, sheetH = 34, mapVis = H - 34 (287 w/ MiniBar)
    RRMapSheetDetentHalf = 1,      // y = H - 156, sheetH = 156, mapVis = H - 156 (165 w/ MiniBar, 2 full rows)
    RRMapSheetDetentFull = 2       // y = 28, sheetH = H - 28 (293 w/ MiniBar), peek = 28
};

@interface RRWaveMapViewController : UIViewController

@property (nonatomic, readonly) NSInteger currentScope;        // 0=China 1=World
@property (nonatomic, readonly) NSInteger activeMapImageCount; // strictly 0 or 1
@property (nonatomic, readonly) BOOL isUsingVectorFocusImage;  // YES when zoomed 1:1 CGContext bake active
@property (nonatomic, readonly, copy) NSString *zoomedRegionName;
@property (nonatomic, readonly, copy) NSString *selectedAreaName; // province or countryCode
@property (nonatomic, readonly) RRMapSheetDetent sheetDetent;
@property (nonatomic, readonly) BOOL drawerExpanded;           // YES when Half or Full
@property (nonatomic, readonly) CGRect bottomSheetFrame;
@property (nonatomic, readonly) CGFloat visibleMapHeight;
@property (nonatomic, readonly) CGFloat availableStageHeight;
@property (nonatomic, readonly) CGPoint selectedAreaScreenPoint;
@property (nonatomic, readonly) BOOL hasBottomSheetShadowOpacity;
@property (nonatomic, readonly) NSInteger activeFilterIndex;   // 0=全 1=音 2=新 3=交
@property (nonatomic, readonly) BOOL isBeaconAnimating;
@property (nonatomic, readonly) BOOL isShowingChinaMapImage;
@property (nonatomic, readonly) BOOL hasDoubleTapGesture;
@property (nonatomic, readonly) CGPoint currentPanOffset;
@property (nonatomic, readonly, strong) UITableView *tableView;

- (void)setMiniPlayerInset:(CGFloat)bottomInset;
- (void)switchToScope:(NSInteger)scope animated:(BOOL)animated;
- (void)zoomToRegionNamed:(NSString *)regionName animated:(BOOL)animated;
- (void)zoomOutToOverviewAnimated:(BOOL)animated;
- (void)selectAreaNamed:(NSString *)areaName;
- (void)drillToChinaFromWorld;
- (void)setSheetDetent:(RRMapSheetDetent)detent animated:(BOOL)animated;
- (void)toggleDrawerExpanded;
- (void)selectFilterIndex:(NSInteger)filterIdx;
- (void)playRandomInCurrentList;
- (NSString *)polygonHitAreaAtMapPoint:(CGPoint)pt;
- (void)simulatePanDelta:(CGPoint)delta ended:(BOOL)ended;
- (void)simulateMapPanBegan;
- (void)simulateSheetPanWithTranslationY:(CGFloat)dy velocityY:(CGFloat)vy ended:(BOOL)ended;
- (void)tapTopPeekDimArea;
- (BOOL)verifyOrientationForScope:(NSInteger)scope detail:(NSString **)detailOut;
- (BOOL)verifyVisiblePillsZeroOverlap:(NSString **)detailOut;
- (BOOL)verifyEuropeSpatialSpread:(NSString **)detailOut;
- (NSUInteger)currentStationCount;
- (void)purgeForImmersiveLandscape;

@end
