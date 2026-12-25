#import <UIKit/UIKit.h>

@class RRStation;

@interface RRStationCell : UITableViewCell

@property (nonatomic, readonly) BOOL isShowingPlayingLED;
@property (nonatomic, readonly) BOOL isShowingLoadingSpinner;

- (void)configureWithStation:(RRStation *)station
                      rowIdx:(NSInteger)rowIdx
                  isFavorite:(BOOL)isFav
                   isPlaying:(BOOL)isPlaying;

@end
