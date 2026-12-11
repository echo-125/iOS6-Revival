#import <UIKit/UIKit.h>

@class LMTrack;

// Fixed 56pt row: 44x44 pre-baked opaque cover, 3pt amber bar for the current
// track, single-line labels. prepareForReuse cancels any in-flight cover load.
@interface LMTrackRow : UITableViewCell
- (void)configureWithTrack:(LMTrack *)track isCurrent:(BOOL)isCurrent isPlaying:(BOOL)isPlaying;
@end
