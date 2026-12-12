#import <UIKit/UIKit.h>

@class LMLyricLine;

// Centre-aligned lyric viewport: current line is 17pt Medium amber, other lines
// 14pt regular muted, per-line translation 13pt warm grey. Fixed 44pt rows,
// 102pt top/bottom insets so the current line can sit dead-centre in the 248pt
// viewport without ever touching the track title below.
@interface LMLyricView : UITableView
@property (nonatomic, assign) BOOL showTranslation;
@property (nonatomic, readonly) BOOL hasTranslation;
- (void)setLines:(NSArray *)lines;
- (void)updateToTimeMs:(NSInteger)timeMs;
@property (nonatomic, readonly) NSInteger currentIndex;
@end