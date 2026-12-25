#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, RRLandscapeSkinStyle) {
    RRLandscapeSkinMarantz = 0,   // 蓝光 Marantz Hi-Fi
    RRLandscapeSkinWalnutTube = 1,// 胆机 Walnut tube
    RRLandscapeSkinBraun = 2,     // 博朗 Braun
    RRLandscapeSkinShortwave = 3  // 短波 Shortwave
};

extern const CGFloat kRRLandscapeWidth;
extern const CGFloat kRRLandscapeHeight;
extern const CGRect kRRLandscapeChassisFrame; // {8, 28, 464, 286}

// RRLandscapeSkinRenderer pre-bakes expensive materials with CGContext.
// Only ONE full-canvas skin bitmap (480x320 @2x = 960x640 px) is retained at a time.
@interface RRLandscapeSkinRenderer : NSObject

+ (NSInteger)skinCount;
+ (NSString *)displayNameForSkin:(NSInteger)style;
+ (UIImage *)imageForSkin:(NSInteger)style;
+ (NSInteger)activeSkinCacheCount;
+ (NSInteger)cachedSkinStyle;
+ (void)releaseCachedImage;

// Top bar / shared controls
+ (UIImage *)segmentCapsuleSelectedAccentBlue:(BOOL)blue;   // 41x20
+ (UIImage *)exitButtonImageHighlighted:(BOOL)highlighted;  // 58x20

// Per-skin native UISlider artwork used inside MPVolumeView.
// Track images are 18x18 @2x resizable capsules with 5pt horizontal caps;
// thumbs are 18x18 except Braun's 16x16 ivory knob.
+ (UIImage *)volumeMinimumTrackForSkin:(NSInteger)style;
+ (UIImage *)volumeMaximumTrackForSkin:(NSInteger)style;
+ (UIImage *)volumeThumbForSkin:(NSInteger)style;

// Per-skin control artwork
+ (UIImage *)marantzCapsuleKeyHighlighted:(BOOL)highlighted; // 82x24
+ (UIImage *)walnutCapsuleKeyHighlighted:(BOOL)highlighted; // 56x22
+ (UIImage *)shortwaveTacticalButtonWithSize:(CGSize)size orangeBorder:(BOOL)orange; // dark tactical key
+ (UIImage *)shortwaveMKeyImage; // 70x29
+ (UIImage *)braunDiscImage; // 92x92
+ (UIImage *)braunKeyImageForType:(NSInteger)type; // 28x28: 0 prev,1 next,2 fav off,3 fav on,4 timer,5 info,6 cover

+ (UIImage *)marantzPlayImagePlaying:(BOOL)playing; // 54x54
+ (UIImage *)walnutPlayImagePlaying:(BOOL)playing;  // 42x42
+ (UIImage *)metalSkipGlyphNext:(BOOL)isNext size:(CGFloat)size brass:(BOOL)brass;
+ (UIImage *)glyphImagePlaying:(BOOL)playing color:(UIColor *)color size:(CGFloat)size;

// Dynamic pre-baked assets
+ (UIImage *)marantzVUGlowImagePlaying:(BOOL)playing; // 88x64
+ (UIImage *)marantzVUScaleImage;                     // 88x64 transparent overlay
+ (UIImage *)marantzVUNeedleImage;                    // 6x52 (pivot at bottom center)
+ (UIImage *)marantzTunerNeedleImage;                 // 10x54
+ (UIImage *)marantzCoverOverlayBackground;           // 412x116

+ (UIImage *)walnutTubeModeImage;                     // 146x146
+ (UIImage *)walnutTubeGlowImage;                     // 146x146
+ (UIImage *)walnutDialGlowImage;                     // 136x136
+ (UIImage *)walnutDialPointerImage;                  // 6x64 (pivot at bottom center)
+ (UIImage *)walnutCoverGlassImage;                   // 146x146

+ (UIImage *)braunPointerImage;                       // 6x34
+ (UIImage *)braunCoverHairlineImage;                // 46x46 transparent border overlay

@end
