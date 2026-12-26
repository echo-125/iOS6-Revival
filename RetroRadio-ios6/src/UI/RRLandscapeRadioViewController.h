#import <UIKit/UIKit.h>
#import <MediaPlayer/MediaPlayer.h>

// Full-screen 480x320 landscape skeuomorphic receiver with 4 live-switchable skins.
// Orientation isolation is coordinated with AppDelegate and RRNowPlayingViewController.
@interface RRLandscapeRadioViewController : UIViewController

@property (nonatomic, readonly) NSInteger currentSkinStyle;
@property (nonatomic, readonly) BOOL isDisplayLinkActive;
@property (nonatomic, readonly) BOOL isLoadingSpinnerVisible;
@property (nonatomic, readonly) BOOL skinImageIsRendered;
@property (nonatomic, readonly, strong) UIView *chassisView;
@property (nonatomic, readonly, strong) UIView *topBarView;
@property (nonatomic, readonly, strong) MPVolumeView *volumeView;
@property (nonatomic, readonly) CGFloat vuNeedleAngleDegrees;
@property (nonatomic, readonly) CGFloat activeMeterPeak;
@property (nonatomic, readonly, copy) NSString *sevenSegmentDisplayText;
@property (nonatomic, readonly) CGFloat rxPulseIntensity;
@property (nonatomic, readonly, copy) NSArray *mKeyStations;
@property (nonatomic, readonly) BOOL isWalnutShowingCover;
@property (nonatomic, readonly) BOOL isCoverPreviewVisible;
@property (nonatomic, readonly, copy) NSString *walnutArtworkSourceLabel;
@property (nonatomic, readonly, copy) NSString *shortwaveRateText;

+ (BOOL)isLandscapeActive;
+ (void)setLandscapeActive:(BOOL)active;

- (void)selectSkin:(NSInteger)style animated:(BOOL)animated;
- (void)exitLandscape;
- (void)triggerMKey:(NSInteger)index;
- (void)toggleWalnutWindowMode;
- (void)toggleCoverPreview;
- (void)dismissCoverPreview;
- (void)toggleMarantzCoverOverlay;
- (void)layoutTopBarWithTitle:(NSString *)title metaText:(NSString *)metaText;
- (NSInteger)currentSeedIndex;
- (CGFloat)stationProgress;
- (void)stepStationBy:(NSInteger)delta;

@end
