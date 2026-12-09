#import <UIKit/UIKit.h>

@class KMImageView;

// Full player page presented modally from the mini-player bar.
// Tapping the album cover or lyric toggle switches between Cover View and
// Full-Page Scrolling Lyrics View (fixed rowHeight 32pt / 48pt, no tap-to-seek).
@interface KMNowPlayingVC : UIViewController

@property (nonatomic, readonly) KMImageView *coverView;
@property (nonatomic, readonly) UITableView *lyricTableView;
@property (nonatomic, readonly) UISlider *progressSlider;
@property (nonatomic, readonly) UIButton *likeButton;
@property (nonatomic, readonly) UIButton *modeOrTrashButton;
@property (nonatomic, readonly) UIButton *translationButton;
@property (nonatomic, readonly) BOOL showingLyrics;

- (void)toggleLyricsMode;
- (void)toggleTranslation;
- (void)toggleLike;
- (void)toggleMode;
- (void)trashFMTrack;
- (void)showQueue;
- (void)showSleepTimerSheet;
- (void)sliderReleased;

@end
