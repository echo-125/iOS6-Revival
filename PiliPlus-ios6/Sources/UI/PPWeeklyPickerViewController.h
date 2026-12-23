#import <UIKit/UIKit.h>

@class PPWeeklySeriesItem;

@interface PPWeeklyPickerViewController : UITableViewController

@property (nonatomic, copy) void (^onSelectSeries)(PPWeeklySeriesItem *item);

- (instancetype)initWithSeriesList:(NSArray *)seriesList selectedNumber:(NSInteger)selectedNumber;

@end
