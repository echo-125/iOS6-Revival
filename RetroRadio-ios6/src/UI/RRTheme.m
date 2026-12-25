#import "RRTheme.h"
#include <math.h>

static void RRDrawVerticalGradient(CGContextRef ctx, CGRect rect, CGFloat r1, CGFloat g1, CGFloat b1, CGFloat r2, CGFloat g2, CGFloat b2) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat colors[8] = { r1, g1, b1, 1.0, r2, g2, b2, 1.0 };
    CGFloat locs[2] = { 0.0, 1.0 };
    CGGradientRef grad = CGGradientCreateWithColorComponents(cs, colors, locs, 2);
    CGContextDrawLinearGradient(ctx, grad, CGPointMake(0, CGRectGetMinY(rect)), CGPointMake(0, CGRectGetMaxY(rect)), 0);
    CGGradientRelease(grad);
    CGColorSpaceRelease(cs);
}

static void RRAddRoundedRect(CGContextRef ctx, CGRect r, CGFloat rad) {
    CGFloat minx = CGRectGetMinX(r), midx = CGRectGetMidX(r), maxx = CGRectGetMaxX(r);
    CGFloat miny = CGRectGetMinY(r), midy = CGRectGetMidY(r), maxy = CGRectGetMaxY(r);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, minx, midy);
    CGContextAddArcToPoint(ctx, minx, miny, midx, miny, rad);
    CGContextAddArcToPoint(ctx, maxx, miny, maxx, midy, rad);
    CGContextAddArcToPoint(ctx, maxx, maxy, midx, maxy, rad);
    CGContextAddArcToPoint(ctx, minx, maxy, minx, midy, rad);
    CGContextClosePath(ctx);
}

@implementation RRTheme

+ (UIColor *)listBackgroundColor { return [UIColor colorWithRed:0.93 green:0.94 blue:0.96 alpha:1.0]; }
+ (UIColor *)rowColorEven { return [UIColor whiteColor]; }
+ (UIColor *)rowColorOdd { return [UIColor colorWithRed:0.965 green:0.972 blue:0.982 alpha:1.0]; }
+ (UIColor *)separatorColor { return [UIColor colorWithRed:0.84 green:0.86 blue:0.89 alpha:1.0]; }
+ (UIColor *)primaryTextColor { return [UIColor colorWithRed:0.12 green:0.14 blue:0.17 alpha:1.0]; }
+ (UIColor *)secondaryTextColor { return [UIColor colorWithRed:0.40 green:0.44 blue:0.49 alpha:1.0]; }
+ (UIColor *)accentBlueColor { return [UIColor colorWithRed:0.14 green:0.48 blue:0.86 alpha:1.0]; }
+ (UIColor *)amberGlowColor { return [UIColor colorWithRed:0.98 green:0.74 blue:0.24 alpha:1.0]; }

+ (UIFont *)monoFontOfSize:(CGFloat)size bold:(BOOL)bold {
    UIFont *f = [UIFont fontWithName:(bold ? @"CourierNewPS-BoldMT" : @"CourierNewPSMT") size:size];
    return f ?: (bold ? [UIFont boldSystemFontOfSize:size] : [UIFont systemFontOfSize:size]);
}

+ (UIColor *)groupedPinstripeBackgroundColor {
    static UIColor *sColor = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(7, 4);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        CGContextSetRGBFillColor(ctx, 0.80, 0.825, 0.86, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 0, 5, 4));
        CGContextSetRGBFillColor(ctx, 0.77, 0.798, 0.835, 1.0);
        CGContextFillRect(ctx, CGRectMake(5, 0, 2, 4));
        UIImage *pat = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        sColor = [UIColor colorWithPatternImage:pat];
    });
    return sColor;
}

+ (UIImage *)navBarBackgroundImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(320, 44);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        // Upper glossy half
        RRDrawVerticalGradient(ctx, CGRectMake(0, 0, 320, 22), 0.34, 0.37, 0.42, 0.21, 0.24, 0.28);
        // Lower deep half
        RRDrawVerticalGradient(ctx, CGRectMake(0, 22, 320, 22), 0.14, 0.16, 0.20, 0.09, 0.10, 0.13);
        // Top specular hairline
        CGContextSetRGBFillColor(ctx, 0.50, 0.54, 0.60, 0.75);
        CGContextFillRect(ctx, CGRectMake(0, 0, 320, 1));
        // Bottom dark border
        CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.06, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 43, 320, 1));
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)tabBarBackgroundImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(320, 49);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        RRDrawVerticalGradient(ctx, CGRectMake(0, 0, 320, 24), 0.22, 0.24, 0.27, 0.12, 0.13, 0.16);
        RRDrawVerticalGradient(ctx, CGRectMake(0, 24, 320, 25), 0.08, 0.09, 0.11, 0.05, 0.06, 0.07);
        CGContextSetRGBFillColor(ctx, 0.36, 0.39, 0.44, 0.85);
        CGContextFillRect(ctx, CGRectMake(0, 0, 320, 1));
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)miniPlayerBackgroundImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(320, 46);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        RRDrawVerticalGradient(ctx, CGRectMake(0, 0, 320, 23), 0.26, 0.29, 0.34, 0.16, 0.18, 0.22);
        RRDrawVerticalGradient(ctx, CGRectMake(0, 23, 320, 23), 0.11, 0.13, 0.16, 0.08, 0.09, 0.12);
        // Brushed top bevel highlight
        CGContextSetRGBFillColor(ctx, 0.48, 0.54, 0.62, 0.8);
        CGContextFillRect(ctx, CGRectMake(0, 0, 320, 1));
        // Bottom separator line
        CGContextSetRGBFillColor(ctx, 0.02, 0.03, 0.04, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 45, 320, 1));
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)nowPlayingBackdropImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(320, 416);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        RRDrawVerticalGradient(ctx, CGRectMake(0, 0, 320, 416), 0.16, 0.18, 0.22, 0.08, 0.09, 0.12);
        // Subtle warm spotlight behind vintage dial
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat cols[8] = { 0.42, 0.34, 0.24, 0.28, 0.0, 0.0, 0.0, 0.0 };
        CGFloat locs[2] = { 0.0, 1.0 };
        CGGradientRef rg = CGGradientCreateWithColorComponents(cs, cols, locs, 2);
        CGContextDrawRadialGradient(ctx, rg, CGPointMake(160, 108), 10, CGPointMake(160, 108), 190, 0);
        CGGradientRelease(rg);
        CGColorSpaceRelease(cs);
        // Subtle horizontal brushed-grain texture lines
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.018);
        for (int y = 0; y < 416; y += 3) {
            CGContextFillRect(ctx, CGRectMake(0, y, 320, 1));
        }
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)controlDeckBackgroundImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(320, 144);
        UIGraphicsBeginImageContextWithOptions(sz, YES, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        RRDrawVerticalGradient(ctx, CGRectMake(0, 0, 320, 144), 0.22, 0.24, 0.28, 0.09, 0.10, 0.13);
        // Top machined metal bevel
        CGContextSetRGBFillColor(ctx, 0.03, 0.03, 0.04, 1.0);
        CGContextFillRect(ctx, CGRectMake(0, 0, 320, 1));
        CGContextSetRGBFillColor(ctx, 0.50, 0.54, 0.60, 0.65);
        CGContextFillRect(ctx, CGRectMake(0, 1, 320, 1));
        // Subtle divider below utility row
        CGContextSetRGBFillColor(ctx, 0.04, 0.05, 0.06, 0.55);
        CGContextFillRect(ctx, CGRectMake(14, 38, 292, 1));
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.06);
        CGContextFillRect(ctx, CGRectMake(14, 39, 292, 1));
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)bakeRoundedArtwork:(UIImage *)source size:(CGFloat)size radius:(CGFloat)radius glossy:(BOOL)glossy {
    if (!source) return nil;
    CGSize sz = CGSizeMake(size, size);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, size, size);
    RRAddRoundedRect(ctx, rect, radius);
    CGContextClip(ctx);
    [source drawInRect:rect];
    if (glossy) {
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGFloat cols[8] = { 1.0, 1.0, 1.0, 0.24, 1.0, 1.0, 1.0, 0.02 };
        CGFloat locs[2] = { 0.0, 1.0 };
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, cols, locs, 2);
        CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(0, size * 0.45), 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(cs);
        // Inner 1px specular border
        RRAddRoundedRect(ctx, CGRectInset(rect, 0.5, 0.5), MAX(1.0, radius - 0.5));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.28);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextStrokePath(ctx);
    }
    UIImage *out = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return out;
}

+ (UIImage *)stationPlaceholderBadgeForKey:(NSString *)key size:(CGFloat)size {
    static NSCache *sBadgeCache = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        sBadgeCache = [[NSCache alloc] init];
        sBadgeCache.countLimit = 64;
    });
    NSString *k = key ?: @"R";
    NSString *cacheKey = [NSString stringWithFormat:@"%@|%.0f", k, size];
    UIImage *cached = [sBadgeCache objectForKey:cacheKey];
    if (cached) return cached;

    // Deterministic rich vintage palette
    NSUInteger h = [k hash];
    CGFloat palettes[6][6] = {
        {0.78, 0.34, 0.22, 0.48, 0.16, 0.10}, // terracotta
        {0.20, 0.48, 0.72, 0.10, 0.26, 0.45}, // slate blue
        {0.24, 0.56, 0.44, 0.12, 0.32, 0.25}, // vintage teal
        {0.66, 0.48, 0.20, 0.40, 0.26, 0.08}, // brass amber
        {0.46, 0.32, 0.60, 0.25, 0.16, 0.36}, // plum
        {0.34, 0.39, 0.46, 0.18, 0.21, 0.26}  // charcoal steel
    };
    CGFloat *p = palettes[h % 6];

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, size, size);
    CGFloat rad = size * 0.16;
    RRAddRoundedRect(ctx, rect, rad);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, rect, p[0], p[1], p[2], p[3], p[4], p[5]);

    // Subtle glossy top curve
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat gc[8] = { 1.0, 1.0, 1.0, 0.26, 1.0, 1.0, 1.0, 0.0 };
    CGFloat gl[2] = { 0.0, 1.0 };
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, gc, gl, 2);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(0, size * 0.5), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);

    // Mini tuning arc motif
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.25);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextAddArc(ctx, size * 0.5, size * 0.92, size * 0.42, (CGFloat)M_PI * 1.18, (CGFloat)M_PI * 1.82, 0);
    CGContextStrokePath(ctx);

    // Monogram letter
    NSString *glyph = ([k length] > 0) ? [[k substringToIndex:1] uppercaseString] : @"R";
    UIFont *font = [UIFont boldSystemFontOfSize:size * 0.46];
    CGSize ts = [glyph sizeWithFont:font];
    CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.35);
    [glyph drawAtPoint:CGPointMake((size - ts.width) * 0.5, (size - ts.height) * 0.48 + 1.0) withFont:font];
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.95);
    [glyph drawAtPoint:CGPointMake((size - ts.width) * 0.5, (size - ts.height) * 0.48) withFont:font];

    RRAddRoundedRect(ctx, CGRectInset(rect, 0.5, 0.5), rad - 0.5);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.24);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) [sBadgeCache setObject:img forKey:cacheKey];
    return img;
}

+ (UIImage *)vintageRadioArtworkOfSize:(CGFloat)size {
    static UIImage *sArt = nil;
    static CGFloat sArtSize = 0;
    if (sArt && fabs(sArtSize - size) < 0.5) return sArt;

    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(0, 0, size, size);
    RRAddRoundedRect(ctx, outer, 8.0);
    CGContextClip(ctx);

    // Walnut wood cabinet gradient
    RRDrawVerticalGradient(ctx, outer, 0.42, 0.26, 0.14, 0.18, 0.10, 0.05);
    // Wood grain lines
    CGContextSetRGBFillColor(ctx, 0.08, 0.04, 0.01, 0.16);
    for (CGFloat y = 2; y < size; y += 5) {
        CGContextFillRect(ctx, CGRectMake(0, y, size, 1.5));
    }

    // Inner dark metallic bezel
    CGRect bezel = CGRectInset(outer, size * 0.06, size * 0.06);
    RRAddRoundedRect(ctx, bezel, 6.0);
    CGContextSetRGBFillColor(ctx, 0.12, 0.11, 0.10, 1.0);
    CGContextFillPath(ctx);
    RRAddRoundedRect(ctx, bezel, 6.0);
    CGContextSetRGBStrokeColor(ctx, 0.78, 0.62, 0.36, 0.65);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextStrokePath(ctx);

    // Upper amber backlit FM/AM dial window
    CGRect dial = CGRectMake(bezel.origin.x + size * 0.05, bezel.origin.y + size * 0.07,
                             bezel.size.width - size * 0.10, size * 0.31);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, dial, 4.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, dial, 0.99, 0.87, 0.56, 0.84, 0.58, 0.22);

    // Frequency scale ticks
    CGContextSetRGBStrokeColor(ctx, 0.24, 0.14, 0.05, 0.75);
    CGFloat dialMidY = CGRectGetMidY(dial);
    int ticks = 25;
    for (int i = 0; i <= ticks; i++) {
        CGFloat tx = dial.origin.x + 10 + (dial.size.width - 20) * ((CGFloat)i / ticks);
        CGFloat th = (i % 5 == 0) ? 10.0 : 5.0;
        CGContextSetLineWidth(ctx, (i % 5 == 0) ? 1.4 : 0.8);
        CGContextMoveToPoint(ctx, tx, dialMidY - th * 0.5);
        CGContextAddLineToPoint(ctx, tx, dialMidY + th * 0.5);
        CGContextStrokePath(ctx);
    }
    // Dial labels
    UIFont *df = [UIFont boldSystemFontOfSize:MAX(7.0, size * 0.045)];
    CGContextSetRGBFillColor(ctx, 0.28, 0.15, 0.04, 0.9);
    [@"88" drawAtPoint:CGPointMake(dial.origin.x + 8, dial.origin.y + 4) withFont:df];
    [@"98" drawAtPoint:CGPointMake(CGRectGetMidX(dial) - 8, dial.origin.y + 4) withFont:df];
    [@"108 FM" drawAtPoint:CGPointMake(CGRectGetMaxX(dial) - size * 0.20, dial.origin.y + 4) withFont:df];

    // Glass sheen over dial
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat sc[8] = { 1.0, 1.0, 1.0, 0.36, 1.0, 1.0, 1.0, 0.02 };
    CGFloat sl[2] = { 0.0, 1.0 };
    CGGradientRef sg = CGGradientCreateWithColorComponents(cs, sc, sl, 2);
    CGContextDrawLinearGradient(ctx, sg, CGPointMake(0, dial.origin.y), CGPointMake(0, dial.origin.y + dial.size.height * 0.5), 0);
    CGGradientRelease(sg);
    CGColorSpaceRelease(cs);
    CGContextRestoreGState(ctx);

    // Lower brushed-cloth speaker grille with perforated dots
    CGRect grille = CGRectMake(dial.origin.x, CGRectGetMaxY(dial) + size * 0.06,
                               dial.size.width, bezel.origin.y + bezel.size.height - CGRectGetMaxY(dial) - size * 0.12);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, grille, 4.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, grille, 0.22, 0.20, 0.18, 0.12, 0.11, 0.10);
    CGContextSetRGBFillColor(ctx, 0.04, 0.03, 0.02, 0.82);
    CGFloat step = MAX(5.0, size * 0.042);
    for (CGFloat gy = grille.origin.y + 4; gy < CGRectGetMaxY(grille) - 3; gy += step) {
        for (CGFloat gx = grille.origin.x + 5; gx < CGRectGetMaxX(grille) - 4; gx += step) {
            CGContextFillEllipseInRect(ctx, CGRectMake(gx, gy, step * 0.48, step * 0.48));
        }
    }
    CGContextRestoreGState(ctx);

    // Small brass tuning emblem on grille center
    CGFloat em = size * 0.14;
    CGRect emb = CGRectMake(CGRectGetMidX(grille) - em * 0.5, CGRectGetMidY(grille) - em * 0.5, em, em);
    CGContextSetRGBFillColor(ctx, 0.78, 0.60, 0.30, 0.92);
    CGContextFillEllipseInRect(ctx, emb);
    CGContextSetRGBFillColor(ctx, 0.18, 0.12, 0.06, 0.9);
    CGContextFillEllipseInRect(ctx, CGRectInset(emb, em * 0.22, em * 0.22));
    CGContextSetRGBFillColor(ctx, 0.96, 0.78, 0.40, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectInset(emb, em * 0.38, em * 0.38));

    // Outer glossy highlight
    RRAddRoundedRect(ctx, CGRectInset(outer, 0.75, 0.75), 7.5);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.24);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextStrokePath(ctx);

    sArt = UIGraphicsGetImageFromCurrentImageContext();
    sArtSize = size;
    UIGraphicsEndImageContext();
    return sArt;
}

+ (UIImage *)ledImageForState:(NSInteger)ledState {
    static NSMutableDictionary *sLeds = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ sLeds = [NSMutableDictionary dictionary]; });
    NSNumber *k = @(ledState);
    if (sLeds[k]) return sLeds[k];

    CGFloat sz = 14.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat r = 0.5, g = 0.5, b = 0.5;
    if (ledState == 0) { r = 0.20; g = 0.90; b = 0.36; }      // green LIVE
    else if (ledState == 1) { r = 0.98; g = 0.72; b = 0.16; } // amber BUFFERING
    else if (ledState == 2) { r = 0.95; g = 0.26; b = 0.22; } // red ERROR

    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat cols[8] = { r, g, b, 0.85, r, g, b, 0.0 };
    CGFloat locs[2] = { 0.0, 1.0 };
    CGGradientRef rg = CGGradientCreateWithColorComponents(cs, cols, locs, 2);
    CGContextDrawRadialGradient(ctx, rg, CGPointMake(7, 7), 1.5, CGPointMake(7, 7), 7.0, 0);
    CGGradientRelease(rg);
    CGColorSpaceRelease(cs);

    CGContextSetRGBFillColor(ctx, r, g, b, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(3, 3, 8, 8));
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.72);
    CGContextFillEllipseInRect(ctx, CGRectMake(4.5, 4.2, 3.0, 2.2));

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    if (img) sLeds[k] = img;
    return img;
}

static void RRDrawRadialGradient(CGContextRef ctx, CGPoint center, CGFloat r1, CGFloat r2,
                                 const CGFloat *comps, const CGFloat *locs, size_t count) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, count);
    CGContextDrawRadialGradient(ctx, g, center, r1, center, r2, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}

+ (UIImage *)transportPlayImagePlaying:(BOOL)playing size:(CGFloat)size {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect socket = CGRectInset(CGRectMake(0, 0, size, size), 1, 1);
    // Dark recessed ring
    CGContextSetRGBFillColor(ctx, 0.035, 0.042, 0.055, 1.0);
    CGContextFillEllipseInRect(ctx, socket);
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.65);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(socket, 0.5, 0.5));

    CGRect inner = CGRectInset(socket, 3, 3);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, inner);
    CGContextClip(ctx);
    const CGFloat comps[12] = { 0.80,0.83,0.88,1.0, 0.44,0.48,0.54,1.0, 0.16,0.19,0.24,1.0 };
    const CGFloat locs[3] = { 0.0, 0.58, 1.0 };
    RRDrawRadialGradient(ctx, CGPointMake(CGRectGetMidX(inner) - size*0.10, CGRectGetMidY(inner) - size*0.14),
                         1.0, size*0.72, comps, locs, 3);
    // Top 1px mirror arc
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.55);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextBeginPath(ctx);
    CGContextAddArc(ctx, size*0.5, size*0.5, size*0.5 - 4.5, -2.55, -0.60, 0);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.86, 0.89, 0.94, 0.55);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(inner, 0.5, 0.5));

    // Engraved glyph with dark shadow + crisp white face
    CGFloat cx = size * 0.5, cy = size * 0.5;
    for (int pass = 0; pass < 2; pass++) {
        CGFloat ox = (pass == 0) ? 0.8 : 0.0;
        CGFloat oy = (pass == 0) ? 1.0 : 0.0;
        CGContextSetRGBFillColor(ctx, pass == 0 ? 0.06 : 0.98, pass == 0 ? 0.07 : 0.99, pass == 0 ? 0.09 : 1.0, pass == 0 ? 0.65 : 0.98);
        if (playing) {
            CGFloat bw = size * 0.105, bh = size * 0.33, gap = size * 0.075;
            CGContextFillRect(ctx, CGRectMake(cx - gap*0.5 - bw + ox, cy - bh*0.5 + oy, bw, bh));
            CGContextFillRect(ctx, CGRectMake(cx + gap*0.5 + ox, cy - bh*0.5 + oy, bw, bh));
        } else {
            CGFloat tw = size * 0.27, th = size * 0.34;
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, cx - tw*0.40 + ox, cy - th*0.5 + oy);
            CGContextAddLineToPoint(ctx, cx + tw*0.60 + ox, cy + oy);
            CGContextAddLineToPoint(ctx, cx - tw*0.40 + ox, cy + th*0.5 + oy);
            CGContextClosePath(ctx);
            CGContextFillPath(ctx);
        }
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)transportSkipImageNext:(BOOL)isNext size:(CGFloat)size {
    CGFloat w = size * 1.15, h = size;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, h), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat cx = w * 0.5, cy = h * 0.5;
    CGFloat tw = size * 0.30, th = size * 0.42;
    CGFloat dir = isNext ? 1.0 : -1.0;
    for (int pass = 0; pass < 2; pass++) {
        CGFloat ox = (pass == 0) ? 0.8 : 0.0;
        CGFloat oy = (pass == 0) ? 1.0 : 0.0;
        CGContextSetRGBFillColor(ctx, pass == 0 ? 0.03 : 0.92, pass == 0 ? 0.04 : 0.94, pass == 0 ? 0.06 : 0.97, pass == 0 ? 0.70 : 0.98);
        // Triangle
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, cx - tw*0.55*dir + ox, cy - th*0.5 + oy);
        CGContextAddLineToPoint(ctx, cx + tw*0.45*dir + ox, cy + oy);
        CGContextAddLineToPoint(ctx, cx - tw*0.55*dir + ox, cy + th*0.5 + oy);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        // Vertical end bar
        CGFloat bx = cx + tw*0.62*dir + ox;
        CGContextFillRect(ctx, CGRectMake(bx - 2.0, cy - th*0.5 + oy, 4.0, th));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}
+ (UIImage *)miniPlayImagePlaying:(BOOL)playing {
    CGFloat sz = 28.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 0.95, 0.97, 1.0, 0.95);
    if (playing) {
        CGContextFillRect(ctx, CGRectMake(7, 6, 4.5, 16));
        CGContextFillRect(ctx, CGRectMake(16.5, 6, 4.5, 16));
    } else {
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, 8, 5.5);
        CGContextAddLineToPoint(ctx, 22, 14);
        CGContextAddLineToPoint(ctx, 8, 22.5);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)starImageFilled:(BOOL)filled size:(CGFloat)size {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat cx = size * 0.5, cy = size * 0.52;
    CGFloat rOut = size * 0.42, rIn = size * 0.19;
    CGContextBeginPath(ctx);
    for (int i = 0; i < 10; i++) {
        CGFloat r = (i % 2 == 0) ? rOut : rIn;
        CGFloat ang = -((CGFloat)M_PI * 0.5) + i * ((CGFloat)M_PI / 5.0);
        CGFloat x = cx + cosf(ang) * r;
        CGFloat y = cy + sinf(ang) * r;
        if (i == 0) CGContextMoveToPoint(ctx, x, y);
        else CGContextAddLineToPoint(ctx, x, y);
    }
    CGContextClosePath(ctx);
    if (filled) {
        CGContextSetRGBFillColor(ctx, 0.98, 0.76, 0.22, 1.0);
        CGContextFillPath(ctx);
    } else {
        CGContextSetRGBStrokeColor(ctx, 0.85, 0.88, 0.92, 0.9);
        CGContextSetLineWidth(ctx, 1.5);
        CGContextStrokePath(ctx);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)tabIconNamed:(NSString *)name {
    CGFloat sz = 24.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBStrokeColor(ctx, 1, 1, 1, 1);
    CGContextSetRGBFillColor(ctx, 1, 1, 1, 1);
    CGContextSetLineWidth(ctx, 1.8);

    if ([name isEqualToString:@"discover"]) {
        // Radio tower / broadcast waves
        CGContextFillEllipseInRect(ctx, CGRectMake(9.5, 9.5, 5, 5));
        CGContextAddArc(ctx, 12, 12, 6.2, -0.7, 0.7, 0);
        CGContextStrokePath(ctx);
        CGContextAddArc(ctx, 12, 12, 6.2, (CGFloat)M_PI - 0.7, (CGFloat)M_PI + 0.7, 0);
        CGContextStrokePath(ctx);
        CGContextAddArc(ctx, 12, 12, 9.6, -0.75, 0.75, 0);
        CGContextStrokePath(ctx);
        CGContextAddArc(ctx, 12, 12, 9.6, (CGFloat)M_PI - 0.75, (CGFloat)M_PI + 0.75, 0);
        CGContextStrokePath(ctx);
    } else if ([name isEqualToString:@"favorites"]) {
        UIImage *s = [self starImageFilled:YES size:sz];
        [s drawInRect:CGRectMake(0, 0, sz, sz)];
    } else if ([name isEqualToString:@"search"]) {
        CGContextStrokeEllipseInRect(ctx, CGRectMake(3.5, 3.5, 12, 12));
        CGContextSetLineWidth(ctx, 2.4);
        CGContextMoveToPoint(ctx, 14, 14);
        CGContextAddLineToPoint(ctx, 20.5, 20.5);
        CGContextStrokePath(ctx);
    } else {
        // Settings sliders / gear
        CGContextStrokeEllipseInRect(ctx, CGRectMake(6.5, 6.5, 11, 11));
        for (int i = 0; i < 8; i++) {
            CGFloat a = i * (CGFloat)M_PI / 4.0;
            CGContextMoveToPoint(ctx, 12 + cosf(a) * 6.0, 12 + sinf(a) * 6.0);
            CGContextAddLineToPoint(ctx, 12 + cosf(a) * 9.5, 12 + sinf(a) * 9.5);
            CGContextStrokePath(ctx);
        }
        CGContextFillEllipseInRect(ctx, CGRectMake(9.5, 9.5, 5, 5));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - P1 Skeuomorphic Tabletop Cabinet & Hardware Deck

+ (UIImage *)vintageRadioCabinetOfSize:(CGSize)size {
    static UIImage *sCabinet = nil;
    if (sCabinet && fabs(sCabinet.size.width - size.width) < 0.5) return sCabinet;
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(0, 0, size.width, size.height);

    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, outer, 10.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, outer, 0.45, 0.27, 0.14, 0.17, 0.09, 0.04);
    for (CGFloat y = 1; y < size.height; y += 3.5) {
        CGFloat wave = sinf(y * 0.17) * 2.0;
        CGFloat a = (fmodf(y, 7.0) < 3.5) ? 0.13 : 0.07;
        CGContextSetRGBFillColor(ctx, 0.05, 0.025, 0.01, a);
        CGContextFillRect(ctx, CGRectMake(wave, y, size.width - 2*wave, 1.2));
    }
    CGContextSetRGBFillColor(ctx, 1.0, 0.92, 0.78, 0.28);
    CGContextFillRect(ctx, CGRectMake(10, 0.5, size.width - 20, 1.0));
    CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.30);
    CGContextFillRect(ctx, CGRectMake(0, size.height - 5, size.width, 5));
    CGContextRestoreGState(ctx);

    RRAddRoundedRect(ctx, CGRectInset(outer, 3.0, 3.0), 8.0);
    CGContextSetRGBStrokeColor(ctx, 0.82, 0.66, 0.40, 0.82);
    CGContextSetLineWidth(ctx, 1.6);
    CGContextStrokePath(ctx);
    RRAddRoundedRect(ctx, CGRectInset(outer, 5.0, 5.0), 6.5);
    CGContextSetRGBStrokeColor(ctx, 0.08, 0.05, 0.02, 0.75);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);

    CGRect dial = CGRectMake(14, 12, size.width - 28, 54);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, CGRectInset(dial, -1.5, -1.5), 5.0);
    CGContextSetRGBFillColor(ctx, 0.07, 0.05, 0.03, 1.0);
    CGContextFillPath(ctx);
    RRAddRoundedRect(ctx, dial, 4.0);
    CGContextClip(ctx);
    const CGFloat glow[12] = { 0.99,0.91,0.66,1.0, 0.92,0.68,0.31,1.0, 0.55,0.33,0.10,1.0 };
    const CGFloat gloc[3] = { 0.0, 0.55, 1.0 };
    RRDrawRadialGradient(ctx, CGPointMake(CGRectGetMidX(dial), CGRectGetMidY(dial) - 4),
                         2.0, dial.size.width * 0.72, glow, gloc, 3);

    CGFloat trackL = dial.origin.x + 14.0, trackR = CGRectGetMaxX(dial) - 14.0;
    CGFloat trackW = trackR - trackL;
    CGFloat tickY = dial.origin.y + 24.0;
    for (int i = 0; i <= 40; i++) {
        CGFloat x = trackL + trackW * ((CGFloat)i / 40.0);
        BOOL major = (i % 8 == 0);
        BOOL mid = (i % 4 == 0);
        CGFloat th = major ? 12.0 : (mid ? 8.0 : 5.0);
        CGContextSetRGBStrokeColor(ctx, 0.24, 0.13, 0.04, major ? 0.92 : 0.68);
        CGContextSetLineWidth(ctx, major ? 1.4 : 0.8);
        CGContextMoveToPoint(ctx, x, tickY - th * 0.5);
        CGContextAddLineToPoint(ctx, x, tickY + th * 0.5);
        CGContextStrokePath(ctx);
    }
    UIFont *df = [UIFont boldSystemFontOfSize:9.0];
    CGContextSetRGBFillColor(ctx, 0.28, 0.14, 0.03, 0.95);
    NSArray *freqs = @[@"88", @"92", @"96", @"100", @"104", @"108"];
    for (NSUInteger i = 0; i < [freqs count]; i++) {
        CGFloat x = trackL + trackW * ((CGFloat)i / 5.0);
        NSString *s = freqs[i];
        CGSize ts = [s sizeWithFont:df];
        CGFloat lx = (i == 0) ? (dial.origin.x + 5.0) : ((i == 5) ? (trackR - ts.width) : (x - ts.width * 0.5));
        [s drawAtPoint:CGPointMake(lx, dial.origin.y + 3.0) withFont:df];
    }
    [@"MHz" drawAtPoint:CGPointMake(dial.origin.x + 14.0, CGRectGetMaxY(dial) - 11.5) withFont:[UIFont boldSystemFontOfSize:7.0]];

    CGRect meter = CGRectMake(CGRectGetMaxX(dial) - 74.0, CGRectGetMaxY(dial) - 13.0, 66.0, 10.0);
    RRAddRoundedRect(ctx, meter, 2.5);
    CGContextSetRGBFillColor(ctx, 0.24, 0.13, 0.04, 0.58);
    CGContextFillPath(ctx);
    RRAddRoundedRect(ctx, meter, 2.5);
    CGContextSetRGBStrokeColor(ctx, 0.42, 0.26, 0.09, 0.55);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokePath(ctx);

    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.16);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, dial.origin.x, dial.origin.y);
    CGContextAddLineToPoint(ctx, dial.origin.x + dial.size.width * 0.52, dial.origin.y);
    CGContextAddLineToPoint(ctx, dial.origin.x + dial.size.width * 0.24, CGRectGetMaxY(dial));
    CGContextAddLineToPoint(ctx, dial.origin.x, CGRectGetMaxY(dial));
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
    RRAddRoundedRect(ctx, dial, 4.0);
    CGContextSetRGBStrokeColor(ctx, 0.78, 0.61, 0.34, 0.75);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);

    CGRect grille = CGRectMake(16, 72, 150, 76);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, grille, 4.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, grille, 0.20, 0.185, 0.17, 0.10, 0.095, 0.09);
    for (CGFloat gy = grille.origin.y + 3; gy < CGRectGetMaxY(grille) - 2; gy += 5.0) {
        CGContextSetRGBFillColor(ctx, 0.02, 0.015, 0.01, 0.72);
        CGContextFillRect(ctx, CGRectMake(grille.origin.x, gy, grille.size.width, 1.8));
        CGContextSetRGBFillColor(ctx, 0.42, 0.38, 0.32, 0.14);
        CGContextFillRect(ctx, CGRectMake(grille.origin.x, gy + 1.8, grille.size.width, 0.7));
    }
    CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.10);
    for (CGFloat gx = grille.origin.x + 4; gx < CGRectGetMaxX(grille) - 3; gx += 6.0) {
        CGContextFillRect(ctx, CGRectMake(gx, grille.origin.y, 1.0, grille.size.height));
    }
    CGContextRestoreGState(ctx);
    RRAddRoundedRect(ctx, grille, 4.0);
    CGContextSetRGBStrokeColor(ctx, 0.72, 0.56, 0.32, 0.72);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);
    CGRect plate = CGRectMake(grille.origin.x + 48, CGRectGetMaxY(grille) - 22, 54, 15);
    RRAddRoundedRect(ctx, plate, 2.0);
    CGContextSetRGBFillColor(ctx, 0.72, 0.57, 0.32, 0.94);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.30, 0.20, 0.08, 0.8);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 0.18, 0.11, 0.04, 0.95);
    [@"FM STEREO" drawAtPoint:CGPointMake(plate.origin.x + 5, plate.origin.y + 3) withFont:[UIFont boldSystemFontOfSize:7.0]];

    // RX data-flow micro LED socket + label (pulsing bead is an overlay view)
    CGContextSetRGBFillColor(ctx, 0.05, 0.035, 0.02, 0.96);
    CGContextFillEllipseInRect(ctx, CGRectMake(180, 140, 11, 11));
    CGContextSetRGBStrokeColor(ctx, 0.66, 0.52, 0.29, 0.72);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(180.4, 140.4, 10.2, 10.2));
    CGContextSetRGBFillColor(ctx, 0.86, 0.72, 0.46, 0.88);
    [@"RX" drawAtPoint:CGPointMake(194, 142.5) withFont:[UIFont boldSystemFontOfSize:7.5]];

    CGFloat kx = size.width - 50.0, ky = 110.0, kr = 29.0;
    CGRect knob = CGRectMake(kx - kr, ky - kr, kr * 2, kr * 2);
    CGContextSetRGBFillColor(ctx, 0.02, 0.02, 0.02, 0.65);
    CGContextFillEllipseInRect(ctx, CGRectOffset(knob, 1.5, 2.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, knob);
    CGContextClip(ctx);
    const CGFloat kcomps[12] = { 0.86,0.87,0.89,1.0, 0.52,0.54,0.57,1.0, 0.22,0.24,0.27,1.0 };
    RRDrawRadialGradient(ctx, CGPointMake(kx - kr*0.32, ky - kr*0.36), 1.0, kr*1.6, kcomps, gloc, 3);
    for (CGFloat r = 6.0; r < kr; r += 2.5) {
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.06);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(kx - r, ky - r, r*2, r*2));
    }
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.88, 0.86, 0.80, 0.75);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(knob, 0.6, 0.6));
    for (int i = 0; i < 36; i++) {
        CGFloat ang = (CGFloat)i * (2.0 * M_PI / 36.0);
        CGContextSetRGBStrokeColor(ctx, 0.05, 0.05, 0.06, 0.45);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextMoveToPoint(ctx, kx + cosf(ang)*(kr-1.5), ky + sinf(ang)*(kr-1.5));
        CGContextAddLineToPoint(ctx, kx + cosf(ang)*(kr-4.5), ky + sinf(ang)*(kr-4.5));
        CGContextStrokePath(ctx);
    }
    CGRect dome = CGRectMake(kx - 18, ky - 18, 36, 36);
    CGContextSetRGBFillColor(ctx, 0.62, 0.64, 0.67, 1.0);
    CGContextFillEllipseInRect(ctx, dome);
    CGContextSetRGBStrokeColor(ctx, 0.22, 0.24, 0.27, 0.8);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, dome);
    CGFloat pang = -1.05;
    CGContextSetRGBStrokeColor(ctx, 0.10, 0.09, 0.08, 0.9);
    CGContextSetLineWidth(ctx, 2.5);
    CGContextMoveToPoint(ctx, kx + cosf(pang)*10, ky + sinf(pang)*10);
    CGContextAddLineToPoint(ctx, kx + cosf(pang)*22, ky + sinf(pang)*22);
    CGContextStrokePath(ctx);
    CGRect bead = CGRectMake(kx - kr - 12, ky + 16, 7, 7);
    CGContextSetRGBFillColor(ctx, 0.12, 0.06, 0.04, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectInset(bead, -1, -1));
    CGContextSetRGBFillColor(ctx, 0.25, 0.88, 0.42, 0.95);
    CGContextFillEllipseInRect(ctx, bead);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.75);
    CGContextFillEllipseInRect(ctx, CGRectMake(bead.origin.x + 1.5, bead.origin.y + 1.0, 2.0, 2.0));

    sCabinet = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return sCabinet;
}

+ (UIImage *)dialWarmGlowOverlayOfSize:(CGSize)size {
    static UIImage *sGlow = nil;
    if (sGlow && fabs(sGlow.size.width - size.width) < 0.5) return sGlow;
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    const CGFloat c[8] = { 1.0, 0.86, 0.50, 0.52, 1.0, 0.72, 0.28, 0.04 };
    const CGFloat l[2] = { 0.0, 1.0 };
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, c, l, 2);
    CGPoint ctr = CGPointMake(size.width * 0.5, size.height * 0.48);
    CGContextDrawRadialGradient(ctx, g, ctr, 2.0, ctr, size.width * 0.62, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
    sGlow = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return sGlow;
}

+ (UIImage *)tuningNeedleImageOfHeight:(CGFloat)height {
    CGFloat w = 14.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(w, height), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 0.18, 0.06, 0.02, 0.35);
    CGContextFillRect(ctx, CGRectMake(w * 0.5 + 0.4, 3.0, 3.2, height - 5.0));
    CGContextSetRGBFillColor(ctx, 0.84, 0.13, 0.08, 0.96);
    CGContextFillRect(ctx, CGRectMake(w * 0.5 - 1.2, 3.0, 2.4, height - 5.0));
    CGContextSetRGBFillColor(ctx, 1.0, 0.56, 0.38, 0.85);
    CGContextFillRect(ctx, CGRectMake(w * 0.5 - 0.4, 3.0, 0.9, height - 5.0));
    CGContextSetRGBFillColor(ctx, 1.0, 0.36, 0.22, 0.38);
    CGContextFillEllipseInRect(ctx, CGRectMake(w * 0.5 - 4.5, 0, 9, 9));
    CGContextSetRGBFillColor(ctx, 0.96, 0.20, 0.12, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(w * 0.5 - 2.5, 2, 5, 5));
    CGContextSetRGBFillColor(ctx, 1.0, 0.82, 0.65, 0.9);
    CGContextFillEllipseInRect(ctx, CGRectMake(w * 0.5 - 0.8, 2.6, 1.6, 1.6));
    CGContextSetRGBFillColor(ctx, 0.72, 0.55, 0.28, 0.9);
    CGContextFillRect(ctx, CGRectMake(w * 0.5 - 3.0, height - 3.0, 6.0, 2.0));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)controlDeckBackgroundOfSize:(CGSize)size {
    static UIImage *sDeck = nil;
    if (sDeck && fabs(sDeck.size.height - size.height) < 0.5) return sDeck;
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    RRDrawVerticalGradient(ctx, CGRectMake(0, 0, size.width, size.height),
                           0.20, 0.22, 0.25, 0.10, 0.11, 0.13);
    for (CGFloat x = 0; x < size.width; x += 2.0) {
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, (fmodf(x, 4.0) < 2.0) ? 0.025 : 0.012);
        CGContextFillRect(ctx, CGRectMake(x, 1, 1, size.height - 1));
    }
    CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.85);
    CGContextFillRect(ctx, CGRectMake(0, 0, size.width, 1.0));
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.22);
    CGContextFillRect(ctx, CGRectMake(0, 1.0, size.width, 1.0));
    sDeck = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return sDeck;
}

+ (UIImage *)brushedCapsuleButtonHighlighted:(BOOL)highlighted size:(CGSize)size {
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, r, 5.0);
    CGContextClip(ctx);
    if (highlighted) {
        RRDrawVerticalGradient(ctx, r, 0.09, 0.10, 0.12, 0.14, 0.16, 0.19);
    } else {
        RRDrawVerticalGradient(ctx, r, 0.32, 0.35, 0.39, 0.18, 0.20, 0.24);
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.14);
        CGContextFillRect(ctx, CGRectMake(1, 1, size.width - 2, 1));
    }
    CGContextRestoreGState(ctx);
    RRAddRoundedRect(ctx, r, 5.0);
    CGContextSetRGBStrokeColor(ctx, 0.05, 0.06, 0.08, 0.9);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)capsuleClockIconHighlighted:(BOOL)highlighted {
    CGFloat s = 14.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIColor *col = highlighted ? [UIColor colorWithRed:0.98 green:0.74 blue:0.24 alpha:1.0]
                               : [UIColor colorWithRed:0.88 green:0.90 blue:0.93 alpha:0.95];
    CGContextSetStrokeColorWithColor(ctx, col.CGColor);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(1.5, 1.5, 11, 11));
    CGContextMoveToPoint(ctx, 7, 7); CGContextAddLineToPoint(ctx, 7, 3.8); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 7, 7); CGContextAddLineToPoint(ctx, 9.8, 8.4); CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)capsuleWaveIcon {
    CGFloat s = 14.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 0.88, 0.90, 0.93, 0.95);
    CGFloat heights[5] = { 4.0, 9.0, 12.0, 7.0, 10.0 };
    for (int i = 0; i < 5; i++) {
        CGFloat x = 1.0 + i * 2.6;
        CGContextFillRect(ctx, CGRectMake(x, 7.0 - heights[i]*0.5, 1.6, heights[i]));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)navFavoriteStarFilled:(BOOL)filled {
    CGFloat s = 16.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGFloat cx = s*0.5, cy = s*0.5, ro = 6.6, ri = 2.9;
    CGContextBeginPath(ctx);
    for (int i = 0; i < 10; i++) {
        CGFloat ang = -M_PI_2 + (CGFloat)i * (M_PI / 5.0);
        CGFloat r = (i % 2 == 0) ? ro : ri;
        CGFloat x = cx + cosf(ang)*r, y = cy + sinf(ang)*r;
        if (i == 0) CGContextMoveToPoint(ctx, x, y); else CGContextAddLineToPoint(ctx, x, y);
    }
    CGContextClosePath(ctx);
    if (filled) {
        CGContextSetRGBFillColor(ctx, 0.99, 0.76, 0.26, 1.0);
        CGContextFillPath(ctx);
        CGContextSetRGBStrokeColor(ctx, 0.42, 0.27, 0.06, 0.9);
        CGContextSetLineWidth(ctx, 0.7);
        CGContextStrokePath(ctx);
    } else {
        CGContextSetRGBStrokeColor(ctx, 0.90, 0.93, 0.97, 0.95);
        CGContextSetLineWidth(ctx, 1.2);
        CGContextStrokePath(ctx);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)volumeSpeakerIconSmall:(BOOL)small {
    CGFloat s = 20.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    for (int pass = 0; pass < 2; pass++) {
        CGContextSetRGBFillColor(ctx, pass == 0 ? 0.02 : 0.85,
                                 pass == 0 ? 0.03 : 0.88, pass == 0 ? 0.05 : 0.92, pass == 0 ? 0.75 : 0.95);
        CGFloat ox = pass == 0 ? 0.7 : 0.0, oy = pass == 0 ? 0.8 : 0.0;
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, 2 + ox, 7.5 + oy);
        CGContextAddLineToPoint(ctx, 6 + ox, 7.5 + oy);
        CGContextAddLineToPoint(ctx, 10 + ox, 4 + oy);
        CGContextAddLineToPoint(ctx, 10 + ox, 16 + oy);
        CGContextAddLineToPoint(ctx, 6 + ox, 12.5 + oy);
        CGContextAddLineToPoint(ctx, 2 + ox, 12.5 + oy);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        CGContextSetStrokeColorWithColor(ctx, pass == 0 ? [UIColor colorWithWhite:0.02 alpha:0.75].CGColor
                                                       : [UIColor colorWithWhite:0.85 alpha:0.95].CGColor);
        CGContextSetLineWidth(ctx, 1.2);
        CGContextBeginPath(ctx);
        CGContextAddArc(ctx, 10.5 + ox, 10 + oy, 3.2, -0.9, 0.9, 0);
        CGContextStrokePath(ctx);
        if (!small) {
            CGContextBeginPath(ctx);
            CGContextAddArc(ctx, 10.5 + ox, 10 + oy, 6.0, -0.85, 0.85, 0);
            CGContextStrokePath(ctx);
        }
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}
#pragma mark - Scheme A Flip Cover Card Bitmaps

+ (UIImage *)vintageRadioBackplateOfSize:(CGSize)size {
    UIGraphicsBeginImageContextWithOptions(size, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(0, 0, size.width, size.height);

    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, outer, 10.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, outer, 0.45, 0.27, 0.14, 0.17, 0.09, 0.04);
    for (CGFloat y = 1; y < size.height; y += 3.5) {
        CGFloat wave = sinf(y * 0.17) * 2.0;
        CGFloat a = (fmodf(y, 7.0) < 3.5) ? 0.13 : 0.07;
        CGContextSetRGBFillColor(ctx, 0.05, 0.025, 0.01, a);
        CGContextFillRect(ctx, CGRectMake(wave, y, size.width - 2*wave, 1.2));
    }
    CGContextSetRGBFillColor(ctx, 1.0, 0.92, 0.78, 0.28);
    CGContextFillRect(ctx, CGRectMake(10, 0.5, size.width - 20, 1.0));
    CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.30);
    CGContextFillRect(ctx, CGRectMake(0, size.height - 5, size.width, 5));
    CGContextRestoreGState(ctx);

    RRAddRoundedRect(ctx, CGRectInset(outer, 3.0, 3.0), 8.0);
    CGContextSetRGBStrokeColor(ctx, 0.82, 0.66, 0.40, 0.82);
    CGContextSetLineWidth(ctx, 1.6);
    CGContextStrokePath(ctx);
    RRAddRoundedRect(ctx, CGRectInset(outer, 5.0, 5.0), 6.5);
    CGContextSetRGBStrokeColor(ctx, 0.08, 0.05, 0.02, 0.75);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);

    // Deep warm-gray velvet information panel
    CGRect velvet = CGRectMake(7, 7, size.width - 14, size.height - 14);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, velvet, 5.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, velvet, 0.24, 0.215, 0.19, 0.09, 0.08, 0.07);
    for (CGFloat x = velvet.origin.x; x < CGRectGetMaxX(velvet); x += 3.0) {
        CGContextSetRGBFillColor(ctx, 1.0, 0.95, 0.86, (fmodf(x, 6.0) < 3.0) ? 0.035 : 0.015);
        CGContextFillRect(ctx, CGRectMake(x, velvet.origin.y, 1.0, velvet.size.height));
    }
    CGContextRestoreGState(ctx);
    RRAddRoundedRect(ctx, velvet, 5.0);
    CGContextSetRGBStrokeColor(ctx, 0.02, 0.015, 0.01, 0.85);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokePath(ctx);
    RRAddRoundedRect(ctx, CGRectInset(velvet, 1.0, 1.0), 4.0);
    CGContextSetRGBStrokeColor(ctx, 1.0, 0.93, 0.80, 0.10);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokePath(ctx);

    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)retroVinylArtworkOfSize:(CGFloat)size {
    static NSCache *sVinylCache = nil;
    static dispatch_once_t sVinylOnce;
    dispatch_once(&sVinylOnce, ^{ sVinylCache = [[NSCache alloc] init]; });
    NSString *vkey = [NSString stringWithFormat:@"vinyl|%.0f", size];
    UIImage *vcached = [sVinylCache objectForKey:vkey];
    if (vcached) return vcached;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, size, size);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, rect, 5.0);
    CGContextClip(ctx);
    RRDrawVerticalGradient(ctx, rect, 0.22, 0.19, 0.17, 0.09, 0.08, 0.075);

    // Vinyl disc
    CGFloat cx = size * 0.5, cy = size * 0.5, rr = size * 0.36;
    CGRect disc = CGRectMake(cx - rr, cy - rr, rr * 2, rr * 2);
    CGContextSetRGBFillColor(ctx, 0.02, 0.02, 0.022, 0.65);
    CGContextFillEllipseInRect(ctx, CGRectOffset(disc, 1.5, 2.0));
    const CGFloat vc[12] = { 0.30,0.30,0.32,1.0, 0.085,0.085,0.095,1.0, 0.02,0.02,0.025,1.0 };
    const CGFloat vl[3] = { 0.0, 0.55, 1.0 };
    RRDrawRadialGradient(ctx, CGPointMake(cx - rr*0.35, cy - rr*0.38), 1.0, rr*1.55, vc, vl, 3);
    // Grooves
    for (CGFloat r = rr * 0.42; r < rr * 0.96; r += MAX(1.6, rr * 0.055)) {
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.075);
        CGContextSetLineWidth(ctx, 0.6);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2, r * 2));
    }
    // Sheen wedge
    CGContextSetRGBFillColor(ctx, 1.0, 0.96, 0.86, 0.10);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, cx, cy);
    CGContextAddLineToPoint(ctx, cx + rr * 0.96, cy - rr * 0.52);
    CGContextAddLineToPoint(ctx, cx + rr * 0.96, cy - rr * 0.16);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    // Label
    CGFloat lr = rr * 0.36;
    CGContextSetRGBFillColor(ctx, 0.86, 0.62, 0.24, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - lr, cy - lr, lr * 2, lr * 2));
    CGContextSetRGBStrokeColor(ctx, 0.30, 0.18, 0.05, 0.8);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - lr, cy - lr, lr * 2, lr * 2));
    CGContextSetRGBFillColor(ctx, 0.16, 0.10, 0.04, 0.95);
    [@"RETRO" drawAtPoint:CGPointMake(cx - lr * 0.62, cy - 4.0) withFont:[UIFont boldSystemFontOfSize:MAX(6.0, size * 0.05)]];
    CGContextSetRGBFillColor(ctx, 0.05, 0.05, 0.055, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - 2.2, cy - 2.2, 4.4, 4.4));
    CGContextSetRGBFillColor(ctx, 0.72, 0.72, 0.74, 0.8);
    CGContextFillEllipseInRect(ctx, CGRectMake(cx - 0.9, cy - 0.9, 1.8, 1.8));
    CGContextRestoreGState(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    [sVinylCache setObject:img forKey:vkey];
    return img;
}

+ (UIImage *)coverGlassOverlayOfSize:(CGFloat)size {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect rect = CGRectMake(0, 0, size, size);
    CGContextSaveGState(ctx);
    RRAddRoundedRect(ctx, rect, 5.0);
    CGContextClip(ctx);
    // Diagonal cover-glass reflection
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat cols[8] = { 1.0, 1.0, 1.0, 0.26, 1.0, 1.0, 1.0, 0.0 };
    CGFloat locs[2] = { 0.0, 1.0 };
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, cols, locs, 2);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0), CGPointMake(size * 0.55, size * 0.62), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
    // Secondary glint band
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.14);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, size * 0.52, 0);
    CGContextAddLineToPoint(ctx, size * 0.74, 0);
    CGContextAddLineToPoint(ctx, size * 0.42, size);
    CGContextAddLineToPoint(ctx, size * 0.20, size);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
    // Hairline inner recessed dark frame + top specular
    RRAddRoundedRect(ctx, CGRectInset(rect, 0.8, 0.8), 4.5);
    CGContextSetRGBStrokeColor(ctx, 0.02, 0.015, 0.01, 0.72);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextStrokePath(ctx);
    RRAddRoundedRect(ctx, CGRectInset(rect, 1.6, 1.6), 4.0);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.22);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)flipHintBadgeLit:(BOOL)lit {
    CGSize sz = CGSizeMake(22.0, 16.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    RRAddRoundedRect(ctx, r, 4.0);
    if (lit) {
        CGContextSetRGBFillColor(ctx, 0.98, 0.72, 0.22, 0.30);
        CGContextFillPath(ctx);
        RRAddRoundedRect(ctx, r, 4.0);
        CGContextSetRGBStrokeColor(ctx, 0.99, 0.78, 0.30, 0.95);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextStrokePath(ctx);
    } else {
        CGContextSetRGBFillColor(ctx, 0.06, 0.05, 0.04, 0.58);
        CGContextFillPath(ctx);
        RRAddRoundedRect(ctx, r, 4.0);
        CGContextSetRGBStrokeColor(ctx, 0.80, 0.66, 0.42, 0.55);
        CGContextSetLineWidth(ctx, 0.8);
        CGContextStrokePath(ctx);
    }
    // Dual flip arrows
    UIColor *col = lit ? [UIColor colorWithRed:1.0 green:0.86 blue:0.46 alpha:1.0]
                       : [UIColor colorWithRed:0.86 green:0.76 blue:0.56 alpha:0.85];
    CGContextSetStrokeColorWithColor(ctx, col.CGColor);
    CGContextSetLineWidth(ctx, 1.3);
    CGContextMoveToPoint(ctx, 4.5, 6.0); CGContextAddLineToPoint(ctx, 17.0, 6.0); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 14.5, 3.8); CGContextAddLineToPoint(ctx, 17.2, 6.0); CGContextAddLineToPoint(ctx, 14.5, 8.2); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 17.5, 10.4); CGContextAddLineToPoint(ctx, 5.0, 10.4); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 7.5, 8.2); CGContextAddLineToPoint(ctx, 4.8, 10.4); CGContextAddLineToPoint(ctx, 7.5, 12.6); CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)rxPulseLedImage {
    static UIImage *sImg = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CGSize sz = CGSizeMake(12.0, 12.0);
        UIGraphicsBeginImageContextWithOptions(sz, NO, 0.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        const CGFloat halo[8] = { 1.0, 0.72, 0.24, 0.62, 1.0, 0.60, 0.18, 0.0 };
        const CGFloat locs[2] = { 0.0, 1.0 };
        CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
        CGGradientRef g = CGGradientCreateWithColorComponents(cs, halo, locs, 2);
        CGContextDrawRadialGradient(ctx, g, CGPointMake(6, 6), 0.5, CGPointMake(6, 6), 6.0, 0);
        CGGradientRelease(g);
        CGColorSpaceRelease(cs);
        CGContextSetRGBFillColor(ctx, 0.14, 0.09, 0.03, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(2.5, 2.5, 7.0, 7.0));
        CGContextSetRGBFillColor(ctx, 0.28, 0.92, 0.44, 0.98);
        CGContextFillEllipseInRect(ctx, CGRectMake(3.2, 3.2, 5.6, 5.6));
        CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.80);
        CGContextFillEllipseInRect(ctx, CGRectMake(4.3, 3.9, 1.8, 1.8));
        sImg = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
    });
    return sImg;
}

+ (UIImage *)fullscreenExpandBadgeImage {
    CGSize sz = CGSizeMake(20.0, 20.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    RRAddRoundedRect(ctx, r, 4.0);
    CGContextSetRGBFillColor(ctx, 0.045, 0.040, 0.032, 0.72);
    CGContextFillPath(ctx);
    RRAddRoundedRect(ctx, r, 4.0);
    CGContextSetRGBStrokeColor(ctx, 0.92, 0.80, 0.58, 0.62);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokePath(ctx);

    // four diagonal outward arrows (expand to full-screen)
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    for (int pass = 0; pass < 2; pass++) {
        CGContextSetRGBStrokeColor(ctx,
            pass == 0 ? 1.0 : 1.0,
            pass == 0 ? 0.82 : 0.92,
            pass == 0 ? 0.50 : 0.72,
            pass == 0 ? 0.24 : 0.98);
        CGContextSetLineWidth(ctx, pass == 0 ? 3.2 : 1.45);
        // TL
        CGContextMoveToPoint(ctx, 6.4, 6.4); CGContextAddLineToPoint(ctx, 3.2, 3.2);
        CGContextMoveToPoint(ctx, 3.2, 3.2); CGContextAddLineToPoint(ctx, 5.9, 3.2);
        CGContextMoveToPoint(ctx, 3.2, 3.2); CGContextAddLineToPoint(ctx, 3.2, 5.9);
        // TR
        CGContextMoveToPoint(ctx, 13.6, 6.4); CGContextAddLineToPoint(ctx, 16.8, 3.2);
        CGContextMoveToPoint(ctx, 16.8, 3.2); CGContextAddLineToPoint(ctx, 14.1, 3.2);
        CGContextMoveToPoint(ctx, 16.8, 3.2); CGContextAddLineToPoint(ctx, 16.8, 5.9);
        // BL
        CGContextMoveToPoint(ctx, 6.4, 13.6); CGContextAddLineToPoint(ctx, 3.2, 16.8);
        CGContextMoveToPoint(ctx, 3.2, 16.8); CGContextAddLineToPoint(ctx, 5.9, 16.8);
        CGContextMoveToPoint(ctx, 3.2, 16.8); CGContextAddLineToPoint(ctx, 3.2, 14.1);
        // BR
        CGContextMoveToPoint(ctx, 13.6, 13.6); CGContextAddLineToPoint(ctx, 16.8, 16.8);
        CGContextMoveToPoint(ctx, 16.8, 16.8); CGContextAddLineToPoint(ctx, 14.1, 16.8);
        CGContextMoveToPoint(ctx, 16.8, 16.8); CGContextAddLineToPoint(ctx, 16.8, 14.1);
        CGContextStrokePath(ctx);
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@end
