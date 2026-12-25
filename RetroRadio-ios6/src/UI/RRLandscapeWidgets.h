#import <UIKit/UIKit.h>

// Reusable lightweight widgets for the landscape skeuomorphic receiver.
// All decorative materials are pre-baked by RRLandscapeSkinRenderer; these views
// only redraw small dynamic indicators (bars, digits, marquee, buffer, LEDs).

typedef NS_ENUM(NSInteger, RRLandscapeMeterStyle) {
    RRLandscapeMeterStyleGradient = 0,   // WalnutTube: 7 warm green/amber bars
    RRLandscapeMeterStyleWarmBlocks = 1, // Braun: 10 pale-yellow / orange-red blocks
    RRLandscapeMeterStyleLCDBlocks = 2   // Shortwave: 10 dark-ink LCD blocks
};

@interface RRLandscapeMarqueeView : UIView
@property (nonatomic, assign) NSTextAlignment textAlignment;
- (void)setText:(NSString *)text font:(UIFont *)font color:(UIColor *)color;
- (void)setText:(NSString *)text font:(UIFont *)font color:(UIColor *)color alignment:(NSTextAlignment)alignment;
@end

@interface RRLandscapeBarMeterView : UIView
@property (nonatomic, readonly) NSInteger barCount;
@property (nonatomic, readonly) RRLandscapeMeterStyle meterStyle;
@property (nonatomic, readonly) CGFloat maxBarLevel;
- (instancetype)initWithFrame:(CGRect)frame barCount:(NSInteger)count style:(RRLandscapeMeterStyle)style;
- (void)updateEnergy:(CGFloat)energy loading:(BOOL)loading tick:(NSInteger)tick;
- (void)resetMeter;
@end

@interface RRLandscapeBufferView : UIView
@property (nonatomic, readonly) CGFloat fillFraction;
@property (nonatomic, strong) UIColor *trackColor;
- (instancetype)initWithFrame:(CGRect)frame segments:(NSInteger)segments; // 0 = continuous
- (void)updateFraction:(CGFloat)fraction color:(UIColor *)color;
@end

@interface RRLandscapeSevenSegView : UIView
@property (nonatomic, copy) NSString *displayText; // e.g. "101.70" or "---.--"
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL blinkOn;
@end

@interface RRLandscapeLCDStatusView : UIView
@property (nonatomic, assign) BOOL playing;
@property (nonatomic, assign) BOOL hasICY;
@property (nonatomic, assign) NSInteger sleepSeconds;
@end

@interface RRLandscapeScanDotsView : UIView
@property (nonatomic, assign) BOOL scanning;
@property (nonatomic, assign) CGFloat phase; // 0..1
@end
