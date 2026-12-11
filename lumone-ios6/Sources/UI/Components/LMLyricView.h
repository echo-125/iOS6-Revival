#import <UIKit/UIKit.h>

@class LMLyricLine;

// Full-line highlighted lyric table (translation as secondary row). Fixed row
// height, reuse pool, refresh <= 2 Hz, no per-glyph animation.
@interface LMLyricView : UITableView
@property (nonatomic, assign) BOOL showTranslation;
- (void)setLines:(NSArray *)lines;
- (void)updateToTimeMs:(NSInteger)timeMs;
@property (nonatomic, readonly) NSInteger currentIndex;
@end
