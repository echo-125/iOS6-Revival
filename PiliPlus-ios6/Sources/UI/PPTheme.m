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
+ (UIColor *)cardBorderColor { return PPHexColor(0xE5E5E5); }
+ (UIColor *)placeholderBackground { return PPHexColor(0xECECEC); }
+ (UIColor *)valueTextColor { return PPHexColor(0x333333); }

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
    // v1.2.0: lightweight high-frequency Bilibili emoji map (zero image assets).
    // Order matters: longer / more specific tokens first so prefixes match cleanly.
    static NSArray *pairs = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        pairs = @[
            @[@"[脱单doge]", @"🐶"], @[@"[doge_金箍]", @"🐶"], @[@"[笑哭]", @"😂"], @[@"[微笑]", @"😊"],
            @[@"[偷笑]", @"😏"], @[@"[花]", @"🌺"], @[@"[赞]", @"👍"], @[@"[点赞]", @"👍"],
            @[@"[爱心]", @"❤️"], @[@"[鼓掌]", @"👏"], @[@"[支持]", @"👏"], @[@"[抱拳]", @"🙏"],
            @[@"[星星眼]", @"😍"], @[@"[妙啊]", @"✨"], @[@"[吃瓜]", @"🍉"], @[@"[OK]", @"👌"],
            @[@"[委屈]", @"😔"], @[@"[捂脸]", @"😓"], @[@"[滑稽]", @"😏"], @[@"[笑哭]", @"😂"],
            @[@"[大哭]", @"😭"], @[@"[大哭]", @"😭"], @[@"[呲牙]", @"😁"], @[@"[害羞]", @"😊"],
            @[@"[思考]", @"😕"], @[@"[疑问]", @"❓"], @[@"[惊讶]", @"😲"], @[@"[无语]", @"😑"],
            @[@"[生气]", @"😠"], @[@"[傲娇]", @"😤"], @[@"[加油]", @"💪"], @[@"[给心心]", @"💗"],
            @[@"[保佑]", @"🙏"], @[@"[喜欢]", @"😍"], @[@"[热词系列_知识增加]", @"📚"], @[@"[热词系列_妙啊]", @"✨"],
            @[@"[热词系列_可以]", @"👌"], @[@"[热词系列_好活]", @"👍"], @[@"[热词系列_爱了爱了]", @"❤️"], @[@"[热词系列_吹爆]", @"🔥"],
            @[@"[干杯]", @"🍻"], @[@"[奶茶]", @"🍵"], @[@"[tv_doge]", @"🐶"], @[@"[doge]", @"🐶"]
        ];
    });
    NSMutableString *result = [text mutableCopy];
    for (NSArray *pair in pairs) {
        [result replaceOccurrencesOfString:[pair objectAtIndex:0]
                                withString:[pair objectAtIndex:1]
                                   options:0
                                     range:NSMakeRange(0, [result length])];
    }
    // iOS 6 ships Unicode 6.0 fonts: astral emoji added in Unicode 7+ (U+1F900..U+1FAFF,
    // U+1F7E0..U+1F7FF) render as tofu boxes. Drop them instead of showing a square.
    for (NSInteger i = (NSInteger)[result length] - 1; i >= 0; i--) {
        unichar hi = [result characterAtIndex:i];
        if (hi >= 0xD800 && hi <= 0xDBFF && i + 1 < (NSInteger)[result length]) {
            unichar lo = [result characterAtIndex:i + 1];
            if (lo >= 0xDC00 && lo <= 0xDFFF) {
                uint32_t cp = 0x10000 + (((uint32_t)(hi - 0xD800) << 10) | (uint32_t)(lo - 0xDC00));
                if ((cp >= 0x1F900 && cp <= 0x1FAFF) || (cp >= 0x1F7E0 && cp <= 0x1F7FF)) {
                    [result deleteCharactersInRange:NSMakeRange(i, 2)];
                }
            }
        }
    }
    // v1.2.0 (screenshot 05 fix): unmapped Bilibili emoji codes are NEVER
    // stripped of their brackets any more. A code that contains an underscore
    // is shortened to its action part `[动作]` (e.g. [星瞳-表情包_好欸好欸] ->
    // [好欸好欸]); a code without an underscore keeps its original `[名称]`.
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"\\[([^\\[\\]]+)\\]" options:0 error:NULL];
    if (regex != nil) {
        NSArray *matches = [regex matchesInString:result options:0 range:NSMakeRange(0, [result length])];
        // Replace from the end so earlier ranges stay valid.
        for (NSInteger i = (NSInteger)[matches count] - 1; i >= 0; i--) {
            NSTextCheckingResult *match = [matches objectAtIndex:(NSUInteger)i];
            NSRange tokenRange = [match rangeAtIndex:1];
            NSString *token = [result substringWithRange:tokenRange];
            NSRange underscore = [token rangeOfString:@"_" options:NSBackwardsSearch];
            if (underscore.location == NSNotFound) continue; // keep [名称] verbatim
            NSString *action = [token substringFromIndex:NSMaxRange(underscore)];
            if ([action length] == 0) continue;
            NSString *shortened = [NSString stringWithFormat:@"[%@]", action];
            [result replaceCharactersInRange:[match range] withString:shortened];
        }
    }
    return [result copy];
}

@end
