#import <UIKit/UIKit.h>

@interface RRTheme : NSObject

+ (UIColor *)listBackgroundColor;
+ (UIColor *)rowColorEven;
+ (UIColor *)rowColorOdd;
+ (UIColor *)separatorColor;
+ (UIColor *)primaryTextColor;
+ (UIColor *)secondaryTextColor;
+ (UIColor *)accentBlueColor;
+ (UIColor *)amberGlowColor;
+ (UIColor *)groupedPinstripeBackgroundColor;

+ (UIFont *)monoFontOfSize:(CGFloat)size bold:(BOOL)bold;

// Pre-baked CGContext bitmaps (cached, zero runtime offscreen rendering)
+ (UIImage *)navBarBackgroundImage;
+ (UIImage *)tabBarBackgroundImage;
+ (UIImage *)miniPlayerBackgroundImage;
+ (UIImage *)nowPlayingBackdropImage;
+ (UIImage *)controlDeckBackgroundImage;
+ (UIImage *)controlDeckBackgroundOfSize:(CGSize)size;
+ (UIImage *)stationPlaceholderBadgeForKey:(NSString *)key size:(CGFloat)size;
+ (UIImage *)bakeRoundedArtwork:(UIImage *)source size:(CGFloat)size radius:(CGFloat)radius glossy:(BOOL)glossy;
+ (UIImage *)vintageRadioArtworkOfSize:(CGFloat)size;
+ (UIImage *)vintageRadioCabinetOfSize:(CGSize)size;      // 272x160 landscape tabletop cabinet
+ (UIImage *)vintageRadioBackplateOfSize:(CGSize)size;    // matching walnut frame + velvet panel
+ (UIImage *)retroVinylArtworkOfSize:(CGFloat)size;        // default vinyl sleeve artwork
+ (UIImage *)coverGlassOverlayOfSize:(CGFloat)size;        // rounded 5pt cover glass reflection
+ (UIImage *)flipHintBadgeLit:(BOOL)lit;                   // 3D flip hint corner badge
+ (UIImage *)fullscreenExpandBadgeImage;                   // 20x20 landscape expand corner badge
+ (UIImage *)rxPulseLedImage;                              // RX data-flow pulse LED bead
+ (UIImage *)dialWarmGlowOverlayOfSize:(CGSize)size;      // 244x54 tungsten warm-up overlay
+ (UIImage *)brushedCapsuleButtonHighlighted:(BOOL)highlighted size:(CGSize)size;
+ (UIImage *)capsuleClockIconHighlighted:(BOOL)highlighted;
+ (UIImage *)capsuleWaveIcon;
+ (UIImage *)navFavoriteStarFilled:(BOOL)filled;
+ (UIImage *)volumeSpeakerIconSmall:(BOOL)small;

+ (UIImage *)ledImageForState:(NSInteger)ledState; // 0=green, 1=amber, 2=red, 3=gray
+ (UIImage *)transportPlayImagePlaying:(BOOL)playing size:(CGFloat)size;
+ (UIImage *)transportSkipImageNext:(BOOL)isNext size:(CGFloat)size; // legacy 36pt
+ (UIImage *)tuningNeedleImageOfHeight:(CGFloat)height;
+ (UIImage *)miniPlayImagePlaying:(BOOL)playing;
+ (UIImage *)starImageFilled:(BOOL)filled size:(CGFloat)size;
+ (UIImage *)tabIconNamed:(NSString *)name; // discover, favorites, search, settings

@end