#import <UIKit/UIKit.h>

@class RRStation;

@interface RRStationCell : UITableViewCell

- (void)configureWithStation:(RRStation *)station
					  rowIdx:(NSInteger)rowIdx
				  isFavorite:(BOOL)isFav
				   isPlaying:(BOOL)isPlaying;

@end
