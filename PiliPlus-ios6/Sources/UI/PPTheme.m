#import "PPTheme.h"

static UIColor *PPHexColor(unsigned int hex) {
    return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                           green:((hex >> 8) & 0xFF) / 255.0
                            blue:(hex & 0xFF) / 255.0
                           alpha:1.0];
}

@implementation PPTheme

+ (UIColor *)pinkColor { return PPHexColor(0xFB7299); }
+ (UIColor *)blueColor { return PPHexColor(0x00A1D6); }
+ (UIColor *)pageBackground { return PPHexColor(0xFFFFFF); }
+ (UIColor *)groupBackground { return PPHexColor(0xF4F4F4); }
+ (UIColor *)separatorColor { return PPHexColor(0xE5E5E5); }
+ (UIColor *)textColor { return PPHexColor(0x222222); }
+ (UIColor *)secondaryTextColor { return PPHexColor(0x666666); }
+ (UIColor *)weakTextColor { return PPHexColor(0x999999); }
+ (UIColor *)playerBackground { return [UIColor blackColor]; }

+ (UIFont *)fontOfSize:(CGFloat)size {
    return [UIFont systemFontOfSize:size];
}

+ (UIFont *)boldFontOfSize:(CGFloat)size {
    return [UIFont boldSystemFontOfSize:size];
}

+ (UILabel *)labelWithFrame:(CGRect)frame font:(UIFont *)font color:(UIColor *)color {
    UILabel *label = [[UILabel alloc] initWithFrame:frame];
    label.backgroundColor = [UIColor clearColor];
    label.font = font;
    label.textColor = color;
    return label;
}

+ (UIButton *)buttonWithFrame:(CGRect)frame title:(NSString *)title action:(SEL)action target:(id)target {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = frame;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[self blueColor] forState:UIControlStateNormal];
    button.titleLabel.font = [self fontOfSize:13.0];
    if (target != nil && action != NULL) {
        [button addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    }
    return button;
}

+ (NSString *)durationString:(NSTimeInterval)seconds {
    long long total = (long long)seconds;
    if (total < 0) total = 0;
    long long h = total / 3600;
    long long m = (total % 3600) / 60;
    long long s = total % 60;
    if (h > 0) return [NSString stringWithFormat:@"%lld:%02lld:%02lld", h, m, s];
    return [NSString stringWithFormat:@"%02lld:%02lld", m, s];
}

+ (NSString *)countString:(long long)value {
    if (value < 0) return @"0";
    if (value >= 100000000LL) return [NSString stringWithFormat:@"%.1f亿", (double)value / 100000000.0];
    if (value >= 10000LL) return [NSString stringWithFormat:@"%.1f万", (double)value / 10000.0];
    return [NSString stringWithFormat:@"%lld", value];
}

+ (NSString *)timeStringForTimestamp:(long long)timestamp {
    if (timestamp <= 0) return @"";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)timestamp];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"MM-dd HH:mm"];
    return [formatter stringFromDate:date];
}

+ (NSString *)dateStringForTimestamp:(long long)timestamp {
    if (timestamp <= 0) return @"";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)timestamp];
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    [formatter setDateFormat:@"yyyy-MM-dd"];
    return [formatter stringFromDate:date];
}

+ (NSString *)relativeTimeStringForTimestamp:(long long)timestamp {
    if (timestamp <= 0) return @"";
    NSTimeInterval delta = [[NSDate date] timeIntervalSince1970] - (NSTimeInterval)timestamp;
    if (delta < 60) return @"刚刚";
    if (delta < 3600) return [NSString stringWithFormat:@"%ld分钟前", (long)(delta / 60.0)];
    if (delta < 86400) return [NSString stringWithFormat:@"%ld小时前", (long)(delta / 3600.0)];
    if (delta < 30 * 86400) return [NSString stringWithFormat:@"%ld天前", (long)(delta / 86400.0)];
    return [self timeStringForTimestamp:timestamp];
}

+ (NSString *)emojiText:(NSString *)text {
    if ([text length] == 0) return @"";
    NSDictionary *map = @{
        @"[doge]": @"🐶", @"[微笑]": @"🙂", @"[笑哭]": @"😂", @"[偷笑]": @"😏",
        @"[花]": @"🌺", @"[赞]": @"👍", @"[爱心]": @"❤️", @"[鼓掌]": @"👏",
        @"[抱拳]": @"🙏", @"[星星眼]": @"🤩", @"[妙啊]": @"👌", @"[吃瓜]": @"🍉",
        @"[OK]": @"👌", @"[脱单doge]": @"🐶", @"[委屈]": @"🥺", @"[捂脸]": @"🤦"
    };
    NSMutableString *result = [text mutableCopy];
    for (NSString *token in map) {
        [result replaceOccurrencesOfString:token
                                withString:[map objectForKey:token]
                                   options:0
                                     range:NSMakeRange(0, [result length])];
    }
    return [result copy];
}

@end
