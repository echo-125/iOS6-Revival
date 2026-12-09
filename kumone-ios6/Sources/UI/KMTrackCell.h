#import <UIKit/UIKit.h>

@class KMTrack;

// One row in a track list.
//
// The row height is fixed at 52 pt by the table view, so this cell never
// measures anything. Everything is opaque and laid out with frames, and the
// cover is cancelled in prepareForReuse so a fast scroll cannot paint a cover
// that belongs to another row.
@interface KMTrackCell : UITableViewCell

+ (NSString *)reuseIdentifier;

// Fills the labels and starts the cover request. Pass nil to clear the row.
- (void)configureWithTrack:(KMTrack *)track;

// Retries the cover once, for a row whose request failed or timed out. Called by
// the list when the table settles, so a row that failed while the list was
// flying past does not stay blank forever.
- (void)retryCover;

// Marks the row as the one currently playing. Purely a colour change: no
// animation, no accessory view, so scrolling cost is unchanged.
- (void)setNowPlaying:(BOOL)nowPlaying;

// The title currently painted on the row, for a harness that checks a reused
// cell never shows another track's text.
- (NSString *)titleLabelText;

// YES when a cover bitmap is currently assigned.
- (BOOL)hasCover;

@end
