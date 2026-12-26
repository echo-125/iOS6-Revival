#import <UIKit/UIKit.h>

// Notification posted when full-screen landscape receiver takes over the screen.
extern NSString *const RRDidEnterImmersiveLandscapeNotification;

@interface RRWaveMapViewController : UIViewController

@property (nonatomic, readonly) NSInteger currentScope;        // 0=China 1=World
@property (nonatomic, readonly) NSInteger activeMapImageCount; // strictly 0 or 1
@property (nonatomic, readonly) BOOL isUsingVectorFocusImage;  // YES when zoomed 1:1 CGContext bake active
@property (nonatomic, readonly, copy) NSString *zoomedRegionName;
@property (nonatomic, readonly, copy) NSString *selectedAreaName; // province or countryCode
@property (nonatomic, readonly) BOOL drawerExpanded;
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
- (void)toggleDrawerExpanded;
- (void)selectFilterIndex:(NSInteger)filterIdx;
- (void)playRandomInCurrentList;
- (NSString *)polygonHitAreaAtMapPoint:(CGPoint)pt;
- (void)simulatePanDelta:(CGPoint)delta ended:(BOOL)ended;
- (BOOL)verifyOrientationForScope:(NSInteger)scope detail:(NSString **)detailOut;
- (BOOL)verifyVisiblePillsZeroOverlap:(NSString **)detailOut;
- (BOOL)verifyEuropeSpatialSpread:(NSString **)detailOut;
- (NSUInteger)currentStationCount;
- (void)purgeForImmersiveLandscape;

@end
