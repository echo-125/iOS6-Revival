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
+ (UIImage *)stationPlaceholderBadgeForKey:(NSString *)key size:(CGFloat)size;
+ (UIImage *)bakeRoundedArtwork:(UIImage *)source size:(CGFloat)size radius:(CGFloat)radius glossy:(BOOL)glossy;
+ (UIImage *)vintageRadioArtworkOfSize:(CGFloat)size;

+ (UIImage *)ledImageForState:(NSInteger)ledState; // 0=green, 1=amber, 2=red, 3=gray
+ (UIImage *)transportPlayImagePlaying:(BOOL)playing size:(CGFloat)size;
+ (UIImage *)transportSkipImageNext:(BOOL)isNext size:(CGFloat)size;
+ (UIImage *)miniPlayImagePlaying:(BOOL)playing;
+ (UIImage *)starImageFilled:(BOOL)filled size:(CGFloat)size;
+ (UIImage *)tabIconNamed:(NSString *)name; // discover, favorites, search, settings

@end
