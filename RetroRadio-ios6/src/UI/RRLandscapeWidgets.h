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
@property (nonatomic, assign) BOOL truncateWithEllipsis; // YES = static tail ellipsis (NSLineBreakByTruncatingTail)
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

// Pure, UI-independent HLS rate smoothing helper used by the shortwave skin.
// Feed every telemetry refresh sample: time (CFAbsoluteTime), cumulative relay
// bytes, and station audio bitrate in kbit/s. Returns KB/s, or a negative value
// when neither a valid measurement nor a bitrate fallback is available.
typedef struct {
    double times[12];
    long long bytes[12];
    NSInteger index;
    NSInteger count;
    double lastProgressAt;
    double smoothed;
    BOOL hasValue;
} RRLandscapeRateState;

void RRLandscapeRateStateReset(RRLandscapeRateState *state);
double RRLandscapeRateStateStep(RRLandscapeRateState *state, double now,
                                long long totalBytes, NSInteger bitrateKbps);
