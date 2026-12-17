#import <UIKit/UIKit.h>

// Early-Bilibili light palette and small formatting helpers.
@interface PPTheme : NSObject

+ (UIColor *)pinkColor;
+ (UIColor *)blueColor;
+ (UIColor *)pageBackground;
+ (UIColor *)groupBackground;
+ (UIColor *)separatorColor;
+ (UIColor *)textColor;
+ (UIColor *)secondaryTextColor;
+ (UIColor *)weakTextColor;
+ (UIColor *)playerBackground;
+ (UIColor *)cardBorderColor;
+ (UIColor *)placeholderBackground;
+ (UIColor *)valueTextColor;

+ (UIFont *)fontOfSize:(CGFloat)size;
+ (UIFont *)boldFontOfSize:(CGFloat)size;
+ (UILabel *)labelWithFrame:(CGRect)frame font:(UIFont *)font color:(UIColor *)color;
+ (UIButton *)buttonWithFrame:(CGRect)frame title:(NSString *)title action:(SEL)action target:(id)target;

+ (NSString *)durationString:(NSTimeInterval)seconds;
+ (NSString *)countString:(long long)value;
+ (NSString *)timeStringForTimestamp:(long long)timestamp;
+ (NSString *)dateStringForTimestamp:(long long)timestamp;
+ (NSString *)relativeTimeStringForTimestamp:(long long)timestamp;
+ (NSString *)emojiText:(NSString *)text;

@end
