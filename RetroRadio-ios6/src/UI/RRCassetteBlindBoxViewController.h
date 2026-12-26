#import <UIKit/UIKit.h>

@interface RRCassetteBlindBoxViewController : UIViewController

@property (nonatomic, readonly) NSInteger activeSceneIndex;
@property (nonatomic, readonly) NSInteger cardPoolCount; // strictly <= 5
@property (nonatomic, readonly) NSInteger currentCardIndex;
@property (nonatomic, readonly) NSUInteger cardStationCount;
@property (nonatomic, readonly) BOOL isReelAnimating;
@property (nonatomic, readonly) BOOL isSpinningDraw;

- (void)setMiniPlayerInset:(CGFloat)bottomInset;
- (void)selectSceneIndex:(NSInteger)index;
- (void)scrollToCardIndex:(NSInteger)index animated:(BOOL)animated;
- (void)drawRandomCassette;
- (void)listenCurrentCard;
- (void)purgeForImmersiveLandscape;

@end
