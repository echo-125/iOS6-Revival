#import "RRLandscapeSkinRenderer.h"
#import "RRTheme.h"
#include <math.h>

const CGFloat kRRLandscapeWidth = 480.0;
const CGFloat kRRLandscapeHeight = 320.0;
const CGRect kRRLandscapeChassisFrame = {{8.0, 28.0}, {464.0, 286.0}};

static UIImage *sRRLandscapeSkinImage = nil;
static NSInteger sRRLandscapeSkinStyle = -1;

static inline CGFloat RRFA(uint32_t hex) { return (CGFloat)((hex >> 16) & 0xFF) / 255.0; }
static inline CGFloat RRFG(uint32_t hex) { return (CGFloat)((hex >> 8) & 0xFF) / 255.0; }
static inline CGFloat RRFB(uint32_t hex) { return (CGFloat)(hex & 0xFF) / 255.0; }

static UIColor *RRHexColor(uint32_t hex, CGFloat alpha) {
    return [UIColor colorWithRed:RRFA(hex) green:RRFG(hex) blue:RRFB(hex) alpha:alpha];
}

static void RRAddRoundedPath(CGContextRef ctx, CGRect r, CGFloat radius) {
    CGFloat minx = CGRectGetMinX(r), midx = CGRectGetMidX(r), maxx = CGRectGetMaxX(r);
    CGFloat miny = CGRectGetMinY(r), midy = CGRectGetMidY(r), maxy = CGRectGetMaxY(r);
    CGFloat rad = MIN(radius, MIN(r.size.width, r.size.height) * 0.5);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, minx, midy);
    CGContextAddArcToPoint(ctx, minx, miny, midx, miny, rad);
    CGContextAddArcToPoint(ctx, maxx, miny, maxx, midy, rad);
    CGContextAddArcToPoint(ctx, maxx, maxy, midx, maxy, rad);
    CGContextAddArcToPoint(ctx, minx, maxy, minx, midy, rad);
    CGContextClosePath(ctx);
}

static void RRClipRounded(CGContextRef ctx, CGRect r, CGFloat radius) {
    RRAddRoundedPath(ctx, r, radius);
    CGContextClip(ctx);
}

static void RRDrawLinear3(CGContextRef ctx, CGRect rect, uint32_t c0, uint32_t c1, uint32_t c2, BOOL vertical) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[12] = {
        RRFA(c0), RRFG(c0), RRFB(c0), 1.0,
        RRFA(c1), RRFG(c1), RRFB(c1), 1.0,
        RRFA(c2), RRFG(c2), RRFB(c2), 1.0
    };
    CGFloat locs[3] = {0.0, 0.55, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
    CGPoint s = vertical ? CGPointMake(CGRectGetMidX(rect), CGRectGetMinY(rect)) : CGPointMake(CGRectGetMinX(rect), CGRectGetMidY(rect));
    CGPoint e = vertical ? CGPointMake(CGRectGetMidX(rect), CGRectGetMaxY(rect)) : CGPointMake(CGRectGetMaxX(rect), CGRectGetMidY(rect));
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, rect);
    CGContextDrawLinearGradient(ctx, g, s, e, 0);
    CGContextRestoreGState(ctx);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}

static void RRDrawLinear2(CGContextRef ctx, CGRect rect, uint32_t c0, CGFloat a0, uint32_t c1, CGFloat a1, BOOL vertical) {
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {
        RRFA(c0), RRFG(c0), RRFB(c0), a0,
        RRFA(c1), RRFG(c1), RRFB(c1), a1
    };
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGPoint s = vertical ? CGPointMake(CGRectGetMidX(rect), CGRectGetMinY(rect)) : CGPointMake(CGRectGetMinX(rect), CGRectGetMidY(rect));
    CGPoint e = vertical ? CGPointMake(CGRectGetMidX(rect), CGRectGetMaxY(rect)) : CGPointMake(CGRectGetMaxX(rect), CGRectGetMidY(rect));
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, rect);
    CGContextDrawLinearGradient(ctx, g, s, e, 0);
    CGContextRestoreGState(ctx);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}

static void RRDrawRadial3(CGContextRef ctx, CGPoint center, CGFloat r0, CGFloat r1,
                          uint32_t c0, CGFloat a0, uint32_t c1, CGFloat a1, uint32_t c2, CGFloat a2) {
    // Quartz paints only the annulus [r0, r1]. On iOS 6 an unfilled inner disk
    // becomes a dark pinhole, so fill it with the gradient's start colour.
    if (r0 > 0.0 && a0 > 0.0) {
        CGContextSaveGState(ctx);
        CGContextSetRGBFillColor(ctx, RRFA(c0), RRFG(c0), RRFB(c0), a0);
        CGContextFillEllipseInRect(ctx, CGRectMake(center.x - r0, center.y - r0, r0 * 2.0, r0 * 2.0));
        CGContextRestoreGState(ctx);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[12] = {
        RRFA(c0), RRFG(c0), RRFB(c0), a0,
        RRFA(c1), RRFG(c1), RRFB(c1), a1,
        RRFA(c2), RRFG(c2), RRFB(c2), a2
    };
    CGFloat locs[3] = {0.0, 0.55, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 3);
    CGContextDrawRadialGradient(ctx, g, center, r0, center, r1, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}

static void RRDrawRadial2(CGContextRef ctx, CGPoint center, CGFloat r0, CGFloat r1,
                          uint32_t c0, CGFloat a0, uint32_t c1, CGFloat a1) {
    if (r0 > 0.0 && a0 > 0.0) {
        CGContextSaveGState(ctx);
        CGContextSetRGBFillColor(ctx, RRFA(c0), RRFG(c0), RRFB(c0), a0);
        CGContextFillEllipseInRect(ctx, CGRectMake(center.x - r0, center.y - r0, r0 * 2.0, r0 * 2.0));
        CGContextRestoreGState(ctx);
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {
        RRFA(c0), RRFG(c0), RRFB(c0), a0,
        RRFA(c1), RRFG(c1), RRFB(c1), a1
    };
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGContextDrawRadialGradient(ctx, g, center, r0, center, r1, 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}

static void RRFillRounded(CGContextRef ctx, CGRect r, CGFloat radius, uint32_t hex, CGFloat alpha) {
    RRAddRoundedPath(ctx, r, radius);
    CGContextSetRGBFillColor(ctx, RRFA(hex), RRFG(hex), RRFB(hex), alpha);
    CGContextFillPath(ctx);
}

static void RRStrokeRounded(CGContextRef ctx, CGRect r, CGFloat radius, uint32_t hex, CGFloat alpha, CGFloat width) {
    RRAddRoundedPath(ctx, r, radius);
    CGContextSetRGBStrokeColor(ctx, RRFA(hex), RRFG(hex), RRFB(hex), alpha);
    CGContextSetLineWidth(ctx, width);
    CGContextStrokePath(ctx);
}

static void RRHLine(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat w, CGFloat h, uint32_t hex, CGFloat alpha) {
    CGContextSetRGBFillColor(ctx, RRFA(hex), RRFG(hex), RRFB(hex), alpha);
    CGContextFillRect(ctx, CGRectMake(x, y, w, h));
}

static void RRVLine(CGContextRef ctx, CGFloat x, CGFloat y, CGFloat w, CGFloat h, uint32_t hex, CGFloat alpha) {
    CGContextSetRGBFillColor(ctx, RRFA(hex), RRFG(hex), RRFB(hex), alpha);
    CGContextFillRect(ctx, CGRectMake(x, y, w, h));
}

// 1 physical pixel bevel on Retina @2x (0.5pt)
static void __attribute__((unused)) RRBevel(CGContextRef ctx, CGRect r, uint32_t lightHex, CGFloat lightA, uint32_t darkHex, CGFloat darkA) {
    RRHLine(ctx, CGRectGetMinX(r), CGRectGetMinY(r), r.size.width, 0.5, lightHex, lightA);
    RRVLine(ctx, CGRectGetMinX(r), CGRectGetMinY(r), 0.5, r.size.height, lightHex, lightA * 0.85);
    RRHLine(ctx, CGRectGetMinX(r), CGRectGetMaxY(r) - 0.5, r.size.width, 0.5, darkHex, darkA);
    RRVLine(ctx, CGRectGetMaxX(r) - 0.5, CGRectGetMinY(r), 0.5, r.size.height, darkHex, darkA * 0.85);
}

static void RRInnerShadowTop(CGContextRef ctx, CGRect r, CGFloat radius, CGFloat height, CGFloat alpha) {
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, r, radius);
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[8] = {0.0, 0.0, 0.0, alpha, 0.0, 0.0, 0.0, 0.0};
    CGFloat locs[2] = {0.0, 1.0};
    CGGradientRef g = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r)),
                                CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r) + height), 0);
    CGGradientRelease(g);
    // left and right subtle edge shadows
    CGFloat sd[8] = {0.0, 0.0, 0.0, alpha * 0.55, 0.0, 0.0, 0.0, 0.0};
    CGGradientRef gl = CGGradientCreateWithColorComponents(cs, sd, locs, 2);
    CGContextDrawLinearGradient(ctx, gl, CGPointMake(CGRectGetMinX(r), CGRectGetMidY(r)),
                                CGPointMake(CGRectGetMinX(r) + 4.0, CGRectGetMidY(r)), 0);
    CGContextDrawLinearGradient(ctx, gl, CGPointMake(CGRectGetMaxX(r), CGRectGetMidY(r)),
                                CGPointMake(CGRectGetMaxX(r) - 4.0, CGRectGetMidY(r)), 0);
    CGGradientRelease(gl);
    CGColorSpaceRelease(cs);
    CGContextRestoreGState(ctx);
}

static void RRGlassDiagonal(CGContextRef ctx, CGRect r, CGFloat radius, CGFloat alpha) {
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, r, radius);
    CGContextMoveToPoint(ctx, CGRectGetMinX(r), CGRectGetMinY(r) + r.size.height * 0.42);
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r) + r.size.width * 0.42, CGRectGetMinY(r));
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r) + r.size.width * 0.66, CGRectGetMinY(r));
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r), CGRectGetMinY(r) + r.size.height * 0.68);
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, alpha);
    CGContextFillPath(ctx);
    CGContextMoveToPoint(ctx, CGRectGetMinX(r) + r.size.width * 0.50, CGRectGetMinY(r));
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r) + r.size.width * 0.58, CGRectGetMinY(r));
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r), CGRectGetMinY(r) + r.size.height * 0.58);
    CGContextAddLineToPoint(ctx, CGRectGetMinX(r), CGRectGetMinY(r) + r.size.height * 0.50);
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, alpha * 0.55);
    CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
}

static void RRBrushedLines(CGContextRef ctx, CGRect r, CGFloat spacing, CGFloat alpha) {
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, r);
    NSInteger i = 0;
    for (CGFloat y = CGRectGetMinY(r); y < CGRectGetMaxY(r); y += spacing, i++) {
        CGFloat a = (i % 2 == 0) ? alpha : -alpha * 0.75;
        if (a > 0) RRHLine(ctx, CGRectGetMinX(r), y, r.size.width, 0.5, 0xFFFFFF, a);
        else RRHLine(ctx, CGRectGetMinX(r), y, r.size.width, 0.5, 0x000000, -a);
    }
    CGContextRestoreGState(ctx);
}

static void RRVerticalGrain(CGContextRef ctx, CGRect r, CGFloat spacing, CGFloat alpha) {
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, r);
    NSInteger i = 0;
    for (CGFloat x = CGRectGetMinX(r); x < CGRectGetMaxX(r); x += spacing, i++) {
        CGFloat jitter = sinf((float)i * 1.73f) * 0.35f;
        if (i % 2 == 0) RRVLine(ctx, x + jitter, CGRectGetMinY(r), 0.5 + (i % 3 == 0 ? 0.5 : 0.0), r.size.height, 0x1A0D06, alpha);
        else RRVLine(ctx, x + jitter, CGRectGetMinY(r), 0.5, r.size.height, 0xE3A875, alpha * 0.45);
    }
    CGContextRestoreGState(ctx);
}

static void RRHorizontalGrain(CGContextRef ctx, CGRect r, CGFloat spacing, CGFloat alpha) {
    CGContextSaveGState(ctx);
    CGContextClipToRect(ctx, r);
    NSInteger i = 0;
    for (CGFloat y = CGRectGetMinY(r); y < CGRectGetMaxY(r); y += spacing, i++) {
        CGFloat jitter = sinf((float)i * 1.37f) * 0.4f;
        if (i % 2 == 0) RRHLine(ctx, CGRectGetMinX(r), y + jitter, r.size.width, 0.5, 0x1A0D06, alpha);
        else RRHLine(ctx, CGRectGetMinX(r), y + jitter, r.size.width, 0.5, 0xE3A875, alpha * 0.38);
    }
    CGContextRestoreGState(ctx);
}

static void RRDrawScrew(CGContextRef ctx, CGPoint c, CGFloat d) {
    CGFloat r = d * 0.5;
    // counter-sunk recess
    CGContextSetRGBFillColor(ctx, 0.05, 0.05, 0.06, 0.65);
    CGContextFillEllipseInRect(ctx, CGRectMake(c.x - r - 0.7, c.y - r - 0.7, d + 1.4, d + 1.4));
    // metal head
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(c.x - r, c.y - r, d, d));
    CGContextClip(ctx);
    RRDrawLinear2(ctx, CGRectMake(c.x - r, c.y - r, d, d), 0xF2F4F7, 0.98, 0x70757E, 0.98, NO);
    CGContextRestoreGState(ctx);
    // rim
    CGContextSetRGBStrokeColor(ctx, 0.12, 0.13, 0.15, 0.75);
    CGContextSetLineWidth(ctx, 0.5);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - r + 0.25, c.y - r + 0.25, d - 0.5, d - 0.5));
    // 45-degree slot
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, c.x, c.y);
    CGContextRotateCTM(ctx, (CGFloat)M_PI * 0.25f);
    CGContextSetRGBFillColor(ctx, 0.08, 0.09, 0.11, 0.90);
    CGContextFillRect(ctx, CGRectMake(-r * 0.78, -0.65, r * 1.56, 1.3));
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.50);
    CGContextFillRect(ctx, CGRectMake(-r * 0.78, 0.65, r * 1.56, 0.5));
    CGContextRestoreGState(ctx);
    // top glint
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.42);
    CGContextFillEllipseInRect(ctx, CGRectMake(c.x - r * 0.48, c.y - r * 0.68, d * 0.30, d * 0.18));
}

static void RRDrawTextAt(NSString *s, CGPoint p, UIFont *font, UIColor *color) {
    if (!s || !font) return;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (!ctx) return;
    CGContextSetFillColorWithColor(ctx, color.CGColor);
    [s drawAtPoint:p withFont:font];
}

static void RRDrawTextCentered(NSString *s, CGRect r, UIFont *font, UIColor *color) {
    if (!s || !font) return;
    CGSize ts = [s sizeWithFont:font];
    CGPoint p = CGPointMake(CGRectGetMidX(r) - ts.width * 0.5, CGRectGetMidY(r) - ts.height * 0.5);
    RRDrawTextAt(s, p, font, color);
}

static void RRDrawGlyphPlayPause(CGContextRef ctx, CGPoint c, CGFloat s, BOOL playing, UIColor *color, CGFloat shadowAlpha) {
    UIColor *shadow = [UIColor colorWithWhite:0.0 alpha:shadowAlpha];
    for (int pass = 0; pass < 2; pass++) {
        CGPoint o = (pass == 0) ? CGPointMake(0.7, 1.0) : CGPointZero;
        UIColor *col = (pass == 0) ? shadow : color;
        CGContextSetFillColorWithColor(ctx, col.CGColor);
        if (playing) {
            CGFloat bw = s * 0.30, bh = s * 0.86, gap = s * 0.22;
            CGContextFillRect(ctx, CGRectMake(c.x - gap * 0.5 - bw + o.x, c.y - bh * 0.5 + o.y, bw, bh));
            CGContextFillRect(ctx, CGRectMake(c.x + gap * 0.5 + o.x, c.y - bh * 0.5 + o.y, bw, bh));
        } else {
            CGContextBeginPath(ctx);
            CGContextMoveToPoint(ctx, c.x - s * 0.32 + o.x, c.y - s * 0.48 + o.y);
            CGContextAddLineToPoint(ctx, c.x + s * 0.48 + o.x, c.y + o.y);
            CGContextAddLineToPoint(ctx, c.x - s * 0.32 + o.x, c.y + s * 0.48 + o.y);
            CGContextClosePath(ctx);
            CGContextFillPath(ctx);
        }
    }
}

static void RRDrawGlyphSkip(CGContextRef ctx, CGPoint c, CGFloat s, BOOL next, UIColor *color, CGFloat shadowAlpha) {
    UIColor *shadow = [UIColor colorWithWhite:0.0 alpha:shadowAlpha];
    CGFloat dir = next ? 1.0 : -1.0;
    for (int pass = 0; pass < 2; pass++) {
        CGPoint o = (pass == 0) ? CGPointMake(0.6, 0.9) : CGPointZero;
        UIColor *col = (pass == 0) ? shadow : color;
        CGContextSetFillColorWithColor(ctx, col.CGColor);
        CGFloat tw = s * 0.46, th = s * 0.74;
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, c.x - tw * 0.52 * dir + o.x, c.y - th * 0.5 + o.y);
        CGContextAddLineToPoint(ctx, c.x + tw * 0.48 * dir + o.x, c.y + o.y);
        CGContextAddLineToPoint(ctx, c.x - tw * 0.52 * dir + o.x, c.y + th * 0.5 + o.y);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        CGFloat bx = c.x + tw * 0.64 * dir + o.x - 1.5;
        CGContextFillRect(ctx, CGRectMake(bx, c.y - th * 0.5 + o.y, 3.0, th));
    }
}


#pragma mark - Static canvas / chassis drawing

static void RRDrawCanvasBase(CGContextRef ctx) {
    // full dark matte canvas #090A0C
    CGContextSetRGBFillColor(ctx, 9.0/255.0, 10.0/255.0, 12.0/255.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, 480.0, 320.0));
    // top bar #0B0C0F
    CGContextSetRGBFillColor(ctx, 11.0/255.0, 12.0/255.0, 15.0/255.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, 480.0, 26.0));
    // bottom 1px hairline #1E2128
    RRHLine(ctx, 0, 25.5, 480.0, 0.5, 0x1E2128, 1.0);
    // top capsule slot (242,3,164,20) r10 #171A20
    RRFillRounded(ctx, CGRectMake(242.0, 3.0, 164.0, 20.0), 10.0, 0x171A20, 1.0);
    RRStrokeRounded(ctx, CGRectMake(242.5, 3.5, 163.0, 19.0), 9.5, 0x2A2F38, 0.75, 0.6);
    RRHLine(ctx, 247.0, 3.7, 154.0, 0.5, 0x3A404B, 0.45);
}

static void RRDrawMarantzChassis(CGContextRef ctx) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, kRRLandscapeChassisFrame.origin.x, kRRLandscapeChassisFrame.origin.y);
    CGRect ch = CGRectMake(0, 0, 464, 286);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, ch, 4.0);
    // brushed champagne silver central panel
    RRDrawLinear3(ctx, ch, 0xE6E8EB, 0xCFD3D9, 0xB6BBC3, YES);
    RRBrushedLines(ctx, ch, 2.0, 0.040);
    // left / right walnut side cheeks (14pt)
    CGRect lw = CGRectMake(0, 0, 14, 286);
    CGRect rw = CGRectMake(450, 0, 14, 286);
    RRDrawLinear3(ctx, lw, 0x5C371E, 0x331C0E, 0x201007, YES);
    RRVerticalGrain(ctx, lw, 1.8, 0.17);
    RRDrawLinear3(ctx, rw, 0x5C371E, 0x331C0E, 0x201007, YES);
    RRVerticalGrain(ctx, rw, 1.8, 0.17);
    // inner dark edges of wood
    RRVLine(ctx, 13.0, 0, 1.0, 286, 0x1A0E07, 0.88);
    RRVLine(ctx, 14.0, 0, 0.5, 286, 0xFFFFFF, 0.28);
    RRVLine(ctx, 450.0, 0, 0.5, 286, 0x3B3F46, 0.75);
    RRVLine(ctx, 450.5, 0, 0.5, 286, 0xFFFFFF, 0.24);
    // outer bevel silver
    RRHLine(ctx, 14.0, 0.0, 436.0, 0.5, 0xFFFFFF, 0.62);
    RRHLine(ctx, 14.0, 285.5, 436.0, 0.5, 0x3A3E45, 0.58);
    // ---- upper black glass blue-glow window (26,14,412,116) ----
    CGRect win = CGRectMake(26, 14, 412, 116);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, win, 3.5);
    RRDrawLinear3(ctx, win, 0xFAFBFC, 0xD5D9DE, 0x878E98, YES); // polished silver outer frame
    CGContextRestoreGState(ctx);
    CGRect inner = CGRectInset(win, 2.5, 2.5);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, inner, 2.0);
    RRDrawLinear3(ctx, inner, 0x0A1A29, 0x06111C, 0x02060B, YES);
    // deep blue depth reflection, kept behind the luminous markings
    RRDrawRadial2(ctx, CGPointMake(206.0, 58.0), 4.0, 220.0, 0x0E568C, 0.24, 0x0E568C, 0.0);
    RRInnerShadowTop(ctx, inner, 2.0, 10.0, 0.68);
    RRGlassDiagonal(ctx, inner, 2.0, 0.065);
    RRHLine(ctx, 30.0, 17.0, 400.0, 0.5, 0xBDEFFF, 0.22);
    RRVLine(ctx, 28.0, 20.0, 0.5, 102.0, 0xBDEFFF, 0.16);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(win, 0.5, 0.5), 3.5, 0xFFFFFF, 0.60, 0.6);
    RRStrokeRounded(ctx, CGRectInset(win, 2.5, 2.5), 2.0, 0x000000, 0.86, 0.8);

    // Tuner static scale (inside window; group x=134,y=26,w=294,h=64)
    CGFloat gx = 134.0, gw = 294.0;
    CGFloat x0 = gx + 14.0;
    CGFloat x1 = gx + gw - 14.0;
    CGFloat sy = 64.0;
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, inner, 2.0);
    // glow line
    CGContextSetRGBStrokeColor(ctx, 0.36, 0.87, 1.0, 0.20);
    CGContextSetLineWidth(ctx, 3.0);
    CGContextMoveToPoint(ctx, x0, sy); CGContextAddLineToPoint(ctx, x1, sy); CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.36, 0.87, 1.0, 0.82);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextMoveToPoint(ctx, x0, sy); CGContextAddLineToPoint(ctx, x1, sy); CGContextStrokePath(ctx);
    // 50 minor intervals: downward ticks only, safely below the numerals.
    for (int i = 0; i <= 50; i++) {
        CGFloat f = (CGFloat)i / 50.0f;
        CGFloat x = x0 + (x1 - x0) * f;
        BOOL major = (i % 5 == 0);
        CGFloat yTop = major ? 59.5f : 61.5f;
        CGFloat yBottom = major ? 71.0f : 68.5f;
        CGContextSetRGBStrokeColor(ctx, 0.36, 0.87, 1.0, major ? 0.82 : 0.46);
        CGContextSetLineWidth(ctx, major ? 0.8 : 0.5);
        CGContextMoveToPoint(ctx, x, yTop);
        CGContextAddLineToPoint(ctx, x, yBottom);
        CGContextStrokePath(ctx);
    }
    // Ice-cyan numerals 88..108: baseline band y=44..57.5, safely above the needle.
    NSArray *freqs = @[@"88", @"92", @"96", @"100", @"104", @"108"];
    UIFont *ff = [UIFont boldSystemFontOfSize:11.0];
    for (NSUInteger i = 0; i < [freqs count]; i++) {
        CGFloat f = (CGFloat)i / 5.0f;
        CGFloat x = x0 + (x1 - x0) * f;
        NSString *s = freqs[i];
        CGSize ts = [s sizeWithFont:ff];
        CGFloat lx;
        if (i == 0) lx = x0;
        else if (i == [freqs count] - 1) lx = x1 - ts.width;
        else lx = x - ts.width * 0.5f;
        CGFloat ly = 44.0;
        for (int d = 0; d < 4; d++) {
            CGFloat ox = (d == 0) ? -0.6 : (d == 1) ? 0.6 : 0.0;
            CGFloat oy = (d == 2) ? -0.6 : (d == 3) ? 0.6 : 0.0;
            CGContextSetRGBFillColor(ctx, 0.36, 0.87, 1.0, 0.22);
            [s drawAtPoint:CGPointMake(lx + ox, ly + oy) withFont:ff];
        }
        CGContextSetRGBFillColor(ctx, 0.36, 0.87, 1.0, 0.98);
        [s drawAtPoint:CGPointMake(lx, ly) withFont:ff];
    }
    CGContextSetRGBFillColor(ctx, 0.48, 0.78, 0.88, 0.82);
    [@"FM" drawAtPoint:CGPointMake(x1 - 15.0, 72.0) withFont:[UIFont boldSystemFontOfSize:7.0]];
    CGContextRestoreGState(ctx);

    // STEREO lamp plate (top-left inside tuner area)
    RRFillRounded(ctx, CGRectMake(146.0, 28.0, 54.0, 14.0), 2.5, 0x0A141E, 0.96);
    RRStrokeRounded(ctx, CGRectMake(146.0, 28.0, 54.0, 14.0), 2.5, 0x8D6530, 0.78, 0.6);
    // RX printed label + LED socket (top-right inside window)
    RRDrawTextAt(@"RX", CGPointMake(399.0, 28.0), [UIFont boldSystemFontOfSize:7.0], RRHexColor(0x6FBAD6, 0.85));
    CGContextSetRGBFillColor(ctx, 0.02, 0.04, 0.06, 0.95);
    CGContextFillEllipseInRect(ctx, CGRectMake(414.5, 29.5, 7.0, 7.0));

    // fluorescence info slot (36,96,392,26)
    CGRect info = CGRectMake(36, 96, 392, 26);
    RRDrawLinear3(ctx, info, 0x0D141D, 0x080D14, 0x04070B, YES);
    RRInnerShadowTop(ctx, info, 2.0, 5.0, 0.55);
    RRStrokeRounded(ctx, info, 2.0, 0x1D2B3A, 0.85, 0.7);
    RRHLine(ctx, 40.0, 97.0, 384.0, 0.5, 0x4A6E85, 0.30);

    // ---- lower brushed silver control deck (26,138,412,136) ----
    CGRect deck = CGRectMake(26, 138, 412, 136);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, deck, 5.0);
    RRDrawLinear3(ctx, deck, 0xD8DCE1, 0xC4C9D0, 0xAEB4BC, YES);
    RRBrushedLines(ctx, deck, 2.0, 0.035);
    RRDrawLinear2(ctx, CGRectMake(26, 138, 412, 5), 0x000000, 0.20, 0x000000, 0.0, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectMake(26.4, 138.4, 411.2, 135.2), 5.0, 0x767D87, 0.70, 0.7);
    RRHLine(ctx, 36.0, 139.0, 392.0, 0.5, 0xFFFFFF, 0.72);
    RRHLine(ctx, 36.0, 271.5, 392.0, 0.5, 0x555B64, 0.55);

    // large machined aluminum VOLUME knob (34,190,56,56)
    CGPoint kc = CGPointMake(62.0, 218.0);
    CGContextSetRGBFillColor(ctx, 10.0/255.0, 13.0/255.0, 17.0/255.0, 0.92);
    CGContextFillEllipseInRect(ctx, CGRectMake(kc.x - 30.0, kc.y - 30.0, 60.0, 60.0));
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.62);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - 30.0, kc.y - 30.0, 60.0, 60.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(kc.x - 28.0, kc.y - 28.0, 56.0, 56.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(kc.x - 8.0, kc.y - 10.0), 1.0, 38.0, 0xF7FAFC, 1.0, 0xC1C9D2, 1.0, 0x5A6572, 1.0);
    for (int i = 0; i < 64; i++) {
        CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 64.0f;
        BOOL light = (i % 2 == 0);
        CGContextSetRGBStrokeColor(ctx, light ? 1.0 : 12.0/255.0, light ? 1.0 : 17.0/255.0, light ? 1.0 : 23.0/255.0, light ? 0.35 : 0.72);
        CGContextSetLineWidth(ctx, 0.55);
        CGContextMoveToPoint(ctx, kc.x + cosf(a) * 26.2f, kc.y + sinf(a) * 26.2f);
        CGContextAddLineToPoint(ctx, kc.x + cosf(a) * 28.0f, kc.y + sinf(a) * 28.0f);
        CGContextStrokePath(ctx);
    }
    CGContextRestoreGState(ctx);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(kc.x - 24.8, kc.y - 24.8, 49.6, 49.6));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(kc.x - 8.0, kc.y - 10.0), 1.0, 38.0, 0xFFFFFF, 1.0, 0xB5BDC7, 1.0, 0x7B8692, 1.0);
    RRDrawLinear2(ctx, CGRectMake(kc.x - 24.8, kc.y - 24.8, 49.6, 26.0), 0xFFFFFF, 0.24, 0xFFFFFF, 0.0, YES);
    for (int r = 8; r <= 24; r += 2) {
        CGFloat rr = (CGFloat)r;
        CGContextSetRGBStrokeColor(ctx, 20.0/255.0, 27.0/255.0, 35.0/255.0, 0.11);
        CGContextSetLineWidth(ctx, 0.4);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - rr, kc.y - rr, rr * 2.0, rr * 2.0));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.16);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - rr - 0.7, kc.y - rr - 0.7, rr * 2.0 + 1.4, rr * 2.0 + 1.4));
    }
    // A broad soft crescent reflection, baked once.
    for (int i = 0; i < 4; i++) {
        CGFloat inset = 5.0 + (CGFloat)i;
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.065);
        CGContextSetLineWidth(ctx, 1.25);
        CGContextAddArc(ctx, kc.x, kc.y, 23.0 - (CGFloat)i * 0.4, (CGFloat)(M_PI * 1.31), (CGFloat)(M_PI * 1.57), 0);
        CGContextStrokePath(ctx);
        (void)inset;
    }
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.62);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - 24.8, kc.y - 24.8, 49.6, 49.6));
    CGContextSetRGBStrokeColor(ctx, 29.0/255.0, 38.0/255.0, 49.0/255.0, 0.72);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - 26.0, kc.y - 26.0, 52.0, 52.0));
    // matching center cap
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(kc.x - 5.0, kc.y - 5.0, 10.0, 10.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(kc.x - 1.8, kc.y - 2.2), 1.0, 8.0, 0xF4F6F8, 1.0, 0xB0BAC5, 1.0, 0x566370, 1.0);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 61.0/255.0, 73.0/255.0, 85.0/255.0, 0.70);
    CGContextSetLineWidth(ctx, 0.5);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - 5.0, kc.y - 5.0, 10.0, 10.0));
    // Exactly one index dot at twelve o'clock.
    CGContextSetRGBFillColor(ctx, 29.0/255.0, 40.0/255.0, 52.0/255.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(kc.x - 1.7, kc.y - 24.8, 3.4, 3.4));
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.35);
    CGContextSetLineWidth(ctx, 0.4);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(kc.x - 1.7, kc.y - 24.8, 3.4, 3.4));
    RRDrawTextCentered(@"VOLUME", CGRectMake(34, 248, 56, 11), [UIFont boldSystemFontOfSize:7.0], RRHexColor(0x343B44, 0.95));

    // Marantz Gyro-Touch roller (356,196,72,44) inside dark recess
    CGRect gyroRecess = CGRectMake(356, 196, 72, 44);
    RRDrawLinear3(ctx, gyroRecess, 0x232830, 0x15181D, 0x080A0D, YES);
    RRInnerShadowTop(ctx, gyroRecess, 4.0, 8.0, 0.72);
    RRStrokeRounded(ctx, gyroRecess, 4.0, 0x505862, 0.62, 0.7);
    CGRect roller = CGRectMake(359, 199, 66, 38);
    RRDrawLinear3(ctx, roller, 0xB7C0CA, 0x6D7985, 0x1D252E, YES);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, roller, 3.0);
    for (CGFloat x = roller.origin.x + 1.0; x < CGRectGetMaxX(roller); x += 1.8) {
        RRVLine(ctx, x, roller.origin.y, 1.15, roller.size.height, 0x0F1720, 0.72);
        RRVLine(ctx, x + 0.8, roller.origin.y, 0.55, roller.size.height, 0xF0F6FB, 0.42);
    }
    RRDrawLinear2(ctx, CGRectMake(roller.origin.x, roller.origin.y, 5.0, 5.0), 0x000000, 0.30, 0x000000, 0.0, NO);
    RRDrawLinear2(ctx, CGRectMake(roller.origin.x, roller.origin.y, roller.size.width, 5.0), 0xFFFFFF, 0.28, 0xFFFFFF, 0.0, YES);
    RRVLine(ctx, 368.0, roller.origin.y, 5.0, roller.size.height, 0xFFFFFF, 0.28);
    RRVLine(ctx, 373.0, roller.origin.y, 5.0, roller.size.height, 0xFFFFFF, 0.20);
    RRVLine(ctx, 378.0, roller.origin.y, 5.0, roller.size.height, 0xFFFFFF, 0.12);
    RRVLine(ctx, 414.0, roller.origin.y, 7.0, roller.size.height, 0x000000, 0.38);
    RRDrawLinear2(ctx, CGRectMake(roller.origin.x, roller.origin.y, roller.size.width, 4.0), 0x000000, 0.22, 0x000000, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(roller.origin.x, CGRectGetMaxY(roller) - 6.0, roller.size.width, 6.0), 0x000000, 0.0, 0x000000, 0.42, YES);
    RRHLine(ctx, roller.origin.x, roller.origin.y, roller.size.width, 0.6, 0xD5DEE8, 0.48);
    CGContextRestoreGState(ctx);
    RRHLine(ctx, roller.origin.x + 2.0, CGRectGetMaxY(roller) - 0.6, roller.size.width - 4.0, 0.6, 0x05090D, 0.85);
    RRStrokeRounded(ctx, roller, 3.0, 0x15181C, 0.85, 0.7);
    for (int side = 0; side < 2; side++) {
        CGRect cap = CGRectMake(side == 0 ? 355.8 : 421.2, 211.0, 7.0, 14.0);
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, cap);
        CGContextClip(ctx);
        RRDrawLinear2(ctx, cap, 0x8A97A4, 1.0, 0x070A0D, 1.0, NO);
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 0.03, 0.04, 0.05, 0.80);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextStrokeEllipseInRect(ctx, cap);
        if (side == 0) {
            CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.35);
            CGContextSetLineWidth(ctx, 0.5);
            CGContextAddArc(ctx, CGRectGetMidX(cap), CGRectGetMidY(cap), 2.8, (CGFloat)(M_PI * 1.02), (CGFloat)(M_PI * 1.56), 0);
            CGContextStrokePath(ctx);
        }
    }
    RRDrawTextCentered(@"GYRO TUNING", CGRectMake(350, 245, 84, 11), [UIFont boldSystemFontOfSize:7.2], RRHexColor(0x35404D, 0.94));

    CGContextRestoreGState(ctx); // clip
    // outer chassis subtle edge
    RRStrokeRounded(ctx, CGRectMake(0.5, 0.5, 463.0, 285.0), 4.0, 0x2A1B0F, 0.65, 0.8);
    // Four inset countersunk screws are drawn last so no frame can clip them.
    RRDrawScrew(ctx, CGPointMake(20.0, 9.0), 6.4);
    RRDrawScrew(ctx, CGPointMake(444.0, 9.0), 6.4);
    RRDrawScrew(ctx, CGPointMake(20.0, 278.0), 6.4);
    RRDrawScrew(ctx, CGPointMake(444.0, 278.0), 6.4);
    CGContextRestoreGState(ctx);
}


static void RRDrawWalnutChassis(CGContextRef ctx) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, kRRLandscapeChassisFrame.origin.x, kRRLandscapeChassisFrame.origin.y);
    CGRect ch = CGRectMake(0, 0, 464, 286);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, ch, 10.0);
    // horizontal walnut wood gradient #6B3F22 -> #3B1F0F -> #221006
    RRDrawLinear3(ctx, ch, 0x6B3F22, 0x3B1F0F, 0x221006, NO);
    RRHorizontalGrain(ctx, ch, 2.1, 0.17);
    // subtle vertical patina
    RRDrawLinear2(ctx, CGRectMake(0, 0, 464, 38), 0x000000, 0.26, 0x000000, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(0, 248, 464, 38), 0x000000, 0.0, 0x000000, 0.34, YES);
    // top warm-gold highlight 1px #9B6A44
    RRHLine(ctx, 10.0, 0.5, 444.0, 0.5, 0x9B6A44, 0.92);
    RRHLine(ctx, 10.0, 1.0, 444.0, 0.5, 0xE7B37E, 0.26);

    // inner 2pt brushed brass frame #DEC07A -> #8B6930
    CGRect outer = CGRectMake(4, 4, 456, 278);
    CGRect inner = CGRectMake(6, 6, 452, 274);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, outer, 7.0);
    RRAddRoundedPath(ctx, inner, 5.0);
    CGContextEOClip(ctx);
    RRDrawLinear3(ctx, outer, 0xDEC07A, 0xB89552, 0x8B6930, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(outer, 0.3, 0.3), 6.7, 0xF7E6B8, 0.48, 0.6);
    RRStrokeRounded(ctx, CGRectInset(inner, -0.2, -0.2), 5.1, 0x2A1B0D, 0.72, 0.7);

    // ---- left panel: acoustic woven grille (16,16,234,254) ----
    CGRect left = CGRectMake(16, 16, 234, 254);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, left, 6.0);
    CGContextSetRGBFillColor(ctx, 0.149, 0.118, 0.086, 1.0); // #261E16
    CGContextFillRect(ctx, left);
    // 3pt woven texture: alternating warp and weft
    for (CGFloat y = left.origin.y; y < CGRectGetMaxY(left); y += 3.0) {
        NSInteger yi = (NSInteger)((y - left.origin.y) / 3.0);
        RRHLine(ctx, left.origin.x, y, left.size.width, 1.1, (yi % 2 == 0) ? 0x3B2F23 : 0x140F0A, (yi % 2 == 0) ? 0.58 : 0.70);
        RRHLine(ctx, left.origin.x, y + 1.2, left.size.width, 0.6, 0x0E0A07, 0.34);
    }
    for (CGFloat x = left.origin.x; x < CGRectGetMaxX(left); x += 3.0) {
        NSInteger xi = (NSInteger)((x - left.origin.x) / 3.0);
        RRVLine(ctx, x, left.origin.y, 1.0, left.size.height, (xi % 2 == 0) ? 0x34291F : 0x130E0A, (xi % 2 == 0) ? 0.45 : 0.55);
    }
    // woven cross knots
    for (CGFloat y = left.origin.y + 1.5; y < CGRectGetMaxY(left) - 1.5; y += 6.0) {
        for (CGFloat x = left.origin.x + 1.5; x < CGRectGetMaxX(left) - 1.5; x += 6.0) {
            CGContextSetRGBFillColor(ctx, 0.21, 0.16, 0.11, 0.42);
            CGContextFillEllipseInRect(ctx, CGRectMake(x - 1.0, y - 0.8, 2.0, 1.6));
        }
    }
    RRInnerShadowTop(ctx, left, 6.0, 14.0, 0.78);
    RRDrawLinear2(ctx, CGRectMake(left.origin.x, CGRectGetMaxY(left) - 12.0, left.size.width, 12.0), 0x000000, 0.0, 0x000000, 0.55, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(left, 0.4, 0.4), 5.6, 0x0B0805, 0.92, 0.8);
    RRStrokeRounded(ctx, CGRectInset(left, 1.2, 1.2), 5.2, 0x5A4230, 0.32, 0.6);

    // central 156x156 brass picture window at (55,30)
    CGRect winFrame = CGRectMake(55, 30, 156, 156);
    CGContextSetRGBStrokeColor(ctx, 36.0/255.0, 21.0/255.0, 7.0/255.0, 0.92);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeRect(ctx, CGRectInset(winFrame, 0.5, 0.5));
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, winFrame, 6.0);
    RRDrawLinear3(ctx, winFrame, 0xFFF3CF, 0xBD954C, 0x7B5828, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(winFrame, 1.1, 1.1), 5.2, 0xFFF6D6, 0.86, 0.7);
    RRStrokeRounded(ctx, CGRectInset(winFrame, 3.4, 3.4), 3.6, 0x4A3318, 0.86, 0.8);
    RRStrokeRounded(ctx, CGRectInset(winFrame, 4.5, 4.5), 3.5, 0x1D1208, 0.92, 0.6);
    RRHLine(ctx, winFrame.origin.x + 5.0, CGRectGetMaxY(winFrame) - 1.1, winFrame.size.width - 10.0, 0.7, 0x3D2A12, 0.82);
    CGRect winInner = CGRectInset(winFrame, 5.0, 5.0); // 146x146 at (60,35)
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, winInner, 3.5);
    CGContextSetRGBFillColor(ctx, 0.024, 0.019, 0.016, 1.0);
    CGContextFillRect(ctx, winInner);
    RRInnerShadowTop(ctx, winInner, 3.5, 10.0, 0.86);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, winInner, 3.5, 0x23170B, 0.92, 1.0);
    RRStrokeRounded(ctx, CGRectInset(winInner, -1.0, -1.0), 4.2, 0xF3DCA0, 0.34, 0.6);
    RRHLine(ctx, winInner.origin.x + 4.0, CGRectGetMaxY(winInner) - 0.7, winInner.size.width - 8.0, 0.6, 0xFFF0C2, 0.42);
    // corner brass rivets
    RRDrawScrew(ctx, CGPointMake(60.0, 35.0), 5.0);
    RRDrawScrew(ctx, CGPointMake(206.0, 35.0), 5.0);
    RRDrawScrew(ctx, CGPointMake(60.0, 181.0), 5.0);
    RRDrawScrew(ctx, CGPointMake(206.0, 181.0), 5.0);

    // left-bottom instrument recessed slot (26,196,214,64)
    CGRect slot = CGRectMake(26, 196, 214, 64);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, slot, 5.0);
    RRDrawLinear3(ctx, slot, 0x1C140E, 0x14100B, 0x0E0A07, YES);
    RRDrawLinear2(ctx, CGRectMake(slot.origin.x, slot.origin.y, slot.size.width, 7.0), 0x000000, 0.62, 0x000000, 0.0, YES);
    RRHorizontalGrain(ctx, slot, 2.5, 0.10);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(slot, 0.4, 0.4), 4.6, 0x070503, 0.95, 0.8);
    RRHLine(ctx, slot.origin.x + 5.0, CGRectGetMaxY(slot) - 0.8, slot.size.width - 10.0, 0.5, 0x5A4028, 0.52);
    RRDrawTextAt(@"RX", CGPointMake(168.0, 199.0), [UIFont boldSystemFontOfSize:7.0], RRHexColor(0xC89A54, 0.85));

    // right dark walnut / leather panel (262,16,186,254)
    CGRect right = CGRectMake(262, 16, 186, 254);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, right, 6.0);
    RRDrawLinear3(ctx, right, 0x2A1A11, 0x20140D, 0x160D08, YES);
    RRHorizontalGrain(ctx, right, 2.6, 0.10);
    RRInnerShadowTop(ctx, right, 6.0, 12.0, 0.72);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(right, 0.4, 0.4), 5.6, 0x0A0604, 0.95, 0.8);
    RRHLine(ctx, right.origin.x + 5.0, right.origin.y + 0.7, right.size.width - 10.0, 0.5, 0x6A4C30, 0.46);
    RRHLine(ctx, right.origin.x + 5.0, CGRectGetMaxY(right) - 1.0, right.size.width - 10.0, 0.5, 0x080503, 0.75);

    // ---- 136x136 circular brass mechanical tuning dial (287,24) ----
    CGPoint dc = CGPointMake(287.0 + 68.0, 24.0 + 68.0);
    // outer dark recess + shadow ring
    CGContextSetRGBFillColor(ctx, 0.035, 0.022, 0.013, 0.96);
    CGContextFillEllipseInRect(ctx, CGRectMake(dc.x - 69.0, dc.y - 68.5, 138.0, 138.0));
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.72);
    CGContextSetLineWidth(ctx, 1.4);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - 68.0, dc.y - 68.0, 136.0, 136.0));
    // 4pt brushed brass outer ring
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(dc.x - 65.0, dc.y - 65.0, 130.0, 130.0));
    CGContextAddEllipseInRect(ctx, CGRectMake(dc.x - 61.0, dc.y - 61.0, 122.0, 122.0));
    CGContextEOClip(ctx);
    RRDrawLinear3(ctx, CGRectMake(dc.x - 65.0, dc.y - 65.0, 130.0, 130.0), 0xFFF0C0, 0xC89F4D, 0x735020, YES);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 0.973, 0.855, 0.80);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - 64.6, dc.y - 64.6, 129.2, 129.2));
    CGContextSetRGBStrokeColor(ctx, 58.0/255.0, 35.0/255.0, 13.0/255.0, 0.85);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - 61.3, dc.y - 61.3, 122.6, 122.6));
    // amber filament dial disc (base moderate brightness; dynamic glow overlay adds playing light)
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(dc.x - 60.0, dc.y - 60.0, 120.0, 120.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(dc.x - 7.0, dc.y - 9.0), 2.0, 74.0, 0xB8823E, 1.0, 0x895B2A, 1.0, 0x422810, 1.0);
    RRDrawRadial3(ctx, CGPointMake(dc.x - 7.0, dc.y - 9.0), 3.0, 57.0,
                  0xFFD991, 0.42, 0xFFB84E, 0.16, 0xFFB84E, 0.0);
    for (int r = 14; r <= 56; r += 7) {
        CGContextSetRGBStrokeColor(ctx, 42.0/255.0, 23.0/255.0, 8.0/255.0, 0.14);
        CGContextSetLineWidth(ctx, 0.4);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - r, dc.y - r, r * 2.0, r * 2.0));
        CGContextSetRGBStrokeColor(ctx, 1.0, 232.0/255.0, 176.0/255.0, 0.13);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - r - 0.7, dc.y - r - 0.7, r * 2.0 + 1.4, r * 2.0 + 1.4));
    }
    // Two restrained fixed glass reflections over the enamel dial face.
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.12);
    CGContextSetLineWidth(ctx, 5.0);
    CGContextAddArc(ctx, dc.x, dc.y, 52.0, (CGFloat)(M_PI * 1.13), (CGFloat)(M_PI * 1.40), 0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 0.906, 0.69, 0.08);
    CGContextSetLineWidth(ctx, 4.0);
    CGContextAddArc(ctx, dc.x, dc.y, 51.0, (CGFloat)(M_PI * 0.08), (CGFloat)(M_PI * 0.38), 0);
    CGContextStrokePath(ctx);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 90.0/255.0, 53.0/255.0, 20.0/255.0, 0.86);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - 60.3, dc.y - 60.3, 120.6, 120.6));

    // circular scale ticks + frequency numbers 88..108 around 135deg..405deg
    {
        CGContextSaveGState(ctx);
        for (int i = 0; i <= 108; i++) {
            CGFloat f = (CGFloat)i / 108.0f;
            CGFloat deg = 135.0f + f * 270.0f;
            CGFloat a = (CGFloat)(deg * M_PI / 180.0);
            BOOL major = (i % 18 == 0);
            BOOL medium = (i % 6 == 0);
            CGFloat rIn = major ? 53.0f : (medium ? 55.0f : 56.5f);
            CGFloat rOut = 60.0f;
            CGContextSetRGBStrokeColor(ctx, major ? 42.0/255.0 : (medium ? 46.0/255.0 : 58.0/255.0),
                                        major ? 25.0/255.0 : (medium ? 29.0/255.0 : 40.0/255.0),
                                        major ? 11.0/255.0 : (medium ? 13.0/255.0 : 20.0/255.0),
                                        major ? 0.92 : (medium ? 0.74 : 0.54));
            CGContextSetLineWidth(ctx, major ? 1.05 : (medium ? 0.72 : 0.5));
            CGContextMoveToPoint(ctx, dc.x + cosf(a) * rIn, dc.y + sinf(a) * rIn);
            CGContextAddLineToPoint(ctx, dc.x + cosf(a) * rOut, dc.y + sinf(a) * rOut);
            CGContextStrokePath(ctx);
            CGContextSetRGBStrokeColor(ctx, 1.0, 231.0/255.0, 176.0/255.0, 0.28);
            CGContextSetLineWidth(ctx, 0.4);
            CGContextMoveToPoint(ctx, dc.x + cosf(a) * (rIn - 0.45f), dc.y + sinf(a) * (rIn - 0.45f));
            CGContextAddLineToPoint(ctx, dc.x + cosf(a) * (rOut - 0.45f), dc.y + sinf(a) * (rOut - 0.45f));
            CGContextStrokePath(ctx);
        }
        NSArray *labels = @[@"88", @"92", @"96", @"100", @"104", @"108"];
        UIFont *fnt = [UIFont boldSystemFontOfSize:7.5];
        for (NSUInteger i = 0; i < [labels count]; i++) {
            CGFloat f = (CGFloat)i / 5.0f;
            CGFloat deg = 135.0f + f * 270.0f;
            CGFloat a = (CGFloat)(deg * M_PI / 180.0);
            NSString *t = labels[i];
            CGSize ts = [t sizeWithFont:fnt];
            CGFloat lx = dc.x + cosf(a) * 45.0f - ts.width * 0.5f;
            CGFloat ly = dc.y + sinf(a) * 45.0f - ts.height * 0.5f;
            CGContextSetRGBFillColor(ctx, 90.0/255.0, 59.0/255.0, 27.0/255.0, 0.35);
            [t drawAtPoint:CGPointMake(lx + 0.4, ly + 0.5) withFont:fnt];
            CGContextSetRGBFillColor(ctx, 60.0/255.0, 40.0/255.0, 21.0/255.0, 0.96);
            [t drawAtPoint:CGPointMake(lx, ly) withFont:fnt];
        }
        CGContextRestoreGState(ctx);
    }
    // centered 56x56 concentric brushed brass knob
    CGContextSetRGBFillColor(ctx, 0.06, 0.035, 0.015, 0.95);
    CGContextFillEllipseInRect(ctx, CGRectMake(dc.x - 29.5, dc.y - 29.0, 59.0, 59.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(dc.x - 28.0, dc.y - 28.0, 56.0, 56.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(dc.x - 8.0, dc.y - 10.0), 1.0, 38.0, 0xFFF0C2, 1.0, 0xCFA14B, 1.0, 0x6E4B1D, 1.0);
    for (int r = 7; r <= 24; r += 4) {
        CGContextSetRGBStrokeColor(ctx, 0.24, 0.15, 0.05, 0.22);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - r, dc.y - r, r * 2.0, r * 2.0));
        CGContextSetRGBStrokeColor(ctx, 1.0, 0.94, 0.75, 0.22);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - r - 0.8, dc.y - r - 0.8, r * 2.0 + 1.6, r * 2.0 + 1.6));
    }
    CGContextRestoreGState(ctx);
    for (int i = 0; i < 36; i++) {
        CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 36.0f;
        CGContextSetRGBStrokeColor(ctx, (i % 2 == 0) ? 1.0 : 0.08, (i % 2 == 0) ? 0.93 : 0.05, (i % 2 == 0) ? 0.72 : 0.02, (i % 2 == 0) ? 0.30 : 0.60);
        CGContextSetLineWidth(ctx, 0.6);
        CGContextMoveToPoint(ctx, dc.x + cosf(a) * 26.4f, dc.y + sinf(a) * 26.4f);
        CGContextAddLineToPoint(ctx, dc.x + cosf(a) * 28.2f, dc.y + sinf(a) * 28.2f);
        CGContextStrokePath(ctx);
    }
    CGContextSetRGBStrokeColor(ctx, 0.96, 0.82, 0.55, 0.58);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(dc.x - 27.6, dc.y - 27.6, 55.2, 55.2));
    CGContextSetRGBStrokeColor(ctx, 1.0, 0.94, 0.76, 0.42);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextAddArc(ctx, dc.x, dc.y, 20.5, (CGFloat)(M_PI * 1.14), (CGFloat)(M_PI * 1.50), 0);
    CGContextStrokePath(ctx);

    // small warm-gold speaker glyph baked beside bottom MPVolumeView
    {
        CGFloat sx = 267.0, sy = 251.0;
        CGContextSetRGBFillColor(ctx, 0.80, 0.64, 0.34, 0.88);
        CGContextFillRect(ctx, CGRectMake(sx, sy + 3.0, 4.0, 6.0));
        CGContextBeginPath(ctx);
        CGContextMoveToPoint(ctx, sx + 4.0, sy + 3.0);
        CGContextAddLineToPoint(ctx, sx + 9.0, sy + 0.5);
        CGContextAddLineToPoint(ctx, sx + 9.0, sy + 11.5);
        CGContextAddLineToPoint(ctx, sx + 4.0, sy + 9.0);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
    }
    CGContextRestoreGState(ctx); // clip
    RRStrokeRounded(ctx, CGRectMake(0.5, 0.5, 463.0, 285.0), 10.0, 0x120A05, 0.78, 0.9);
    CGContextRestoreGState(ctx);
}


static void RRDrawBraunChassis(CGContextRef ctx) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, kRRLandscapeChassisFrame.origin.x, kRRLandscapeChassisFrame.origin.y);
    CGRect ch = CGRectMake(0, 0, 464, 286);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, ch, 8.0);
    // warm ivory matte body #F4F2EC -> #E6E3DA
    RRDrawLinear2(ctx, ch, 0xF4F2EC, 1.0, 0xE6E3DA, 1.0, YES);
    // extremely faint paper grain
    for (CGFloat y = 1.0; y < 286.0; y += 3.0) {
        RRHLine(ctx, 0, y, 464.0, 0.4, 0x000000, 0.012);
    }
    // crisp white top highlight + outer 1px border #BEB9AC
    RRHLine(ctx, 12.0, 0.5, 440.0, 0.5, 0xFFFFFF, 0.95);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectMake(0.5, 0.5, 463.0, 285.0), 8.0, 0xBEB9AC, 0.95, 1.0);

    // top-left thin sans-serif RETRORADIO wordmark with wide tracking
    UIFont *wordFont = [UIFont fontWithName:@"HelveticaNeue" size:10.0];
    if (!wordFont) wordFont = [UIFont systemFontOfSize:10.0];
    NSString *word = @"RETRORADIO";
    CGFloat wx = 18.0;
    CGContextSetRGBFillColor(ctx, 0.118, 0.118, 0.110, 0.94);
    for (NSUInteger i = 0; i < [word length]; i++) {
        NSString *ch = [word substringWithRange:NSMakeRange(i, 1)];
        CGSize cs = [ch sizeWithFont:wordFont];
        [ch drawAtPoint:CGPointMake(wx, 22.0) withFont:wordFont];
        wx += cs.width + 1.15;
    }
    // RX label (LED overlaid dynamically)
    RRDrawTextAt(@"RX", CGPointMake(204.0, 22.0), [UIFont boldSystemFontOfSize:6.5], RRHexColor(0x76736C, 0.9));

    // 16 columns x 13 rows perforated speaker grille (18,40,208,168)
    CGRect grille = CGRectMake(18, 40, 208, 168);
    CGFloat d = 5.0, step = 12.5;
    CGFloat startX = grille.origin.x + (grille.size.width - (15.0 * step + d)) * 0.5;
    CGFloat startY = grille.origin.y + (grille.size.height - (12.0 * step + d)) * 0.5;
    for (int row = 0; row < 13; row++) {
        for (int col = 0; col < 16; col++) {
            CGFloat x = startX + (CGFloat)col * step;
            CGFloat y = startY + (CGFloat)row * step;
            // 0.5pt white bottom rim for stamped-metal thickness
            CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.56);
            CGContextFillEllipseInRect(ctx, CGRectMake(x - 0.2, y + 0.35, d + 0.4, d + 0.4));
            CGContextSetRGBFillColor(ctx, 0.180, 0.180, 0.169, 1.0); // #2E2E2B
            CGContextFillEllipseInRect(ctx, CGRectMake(x, y, d, d));
            // faint inner shading at the top of each hole
            CGContextSetRGBFillColor(ctx, 0.07, 0.07, 0.065, 0.45);
            CGContextFillEllipseInRect(ctx, CGRectMake(x + 0.8, y + 0.5, d - 1.6, d * 0.55));
        }
    }

    // white thin frame cover window (18,216,46,46)
    CGRect coverFrame = CGRectMake(18, 216, 46, 46);
    RRFillRounded(ctx, coverFrame, 2.5, 0xFFFFFF, 1.0);
    RRStrokeRounded(ctx, CGRectInset(coverFrame, 0.4, 0.4), 2.3, 0xBEB9AE, 0.90, 0.6);
    RRHLine(ctx, 22.0, 260.5, 38.0, 0.8, 0x3A3832, 0.12);
    RRVLine(ctx, 62.5, 222.0, 0.8, 36.0, 0x3A3832, 0.12);
    RRInnerShadowTop(ctx, CGRectInset(coverFrame, 3.0, 3.0), 1.5, 4.0, 0.20);

    // ---- right pure-black linear tuner window (242,18,204,68) ----
    CGRect tuner = CGRectMake(242, 18, 204, 68);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, tuner, 3.0);
    CGContextSetRGBFillColor(ctx, 0x16/255.0, 0x17/255.0, 0x19/255.0, 1.0);
    CGContextFillRect(ctx, tuner);
    RRInnerShadowTop(ctx, tuner, 3.0, 8.0, 0.80);
    RRGlassDiagonal(ctx, tuner, 3.0, 0.05);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(tuner, 0.4, 0.4), 2.8, 0x08090A, 0.96, 1.0);
    RRHLine(ctx, 247.0, 18.7, 194.0, 0.5, 0x3A3C40, 0.48);

    CGFloat bx0 = 254.0, bx1 = 434.0, bsy = 42.0;
    // fine white scale line + ticks
    CGContextSetRGBStrokeColor(ctx, 0.95, 0.94, 0.90, 0.46);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextMoveToPoint(ctx, bx0, bsy); CGContextAddLineToPoint(ctx, bx1, bsy); CGContextStrokePath(ctx);
    for (int i = 0; i <= 40; i++) {
        CGFloat f = (CGFloat)i / 40.0f;
        CGFloat x = bx0 + (bx1 - bx0) * f;
        BOOL major = (i % 8 == 0);
        CGFloat th = major ? 7.0f : 3.4f;
        CGContextSetRGBStrokeColor(ctx, 0.95, 0.94, 0.90, major ? 0.78 : 0.38);
        CGContextSetLineWidth(ctx, major ? 0.8 : 0.5);
        CGContextMoveToPoint(ctx, x, bsy - th * 0.5f);
        CGContextAddLineToPoint(ctx, x, bsy + th * 0.5f);
        CGContextStrokePath(ctx);
    }
    NSArray *nums = @[@"88", @"92", @"96", @"100", @"104", @"108"];
    UIFont *nf = [UIFont fontWithName:@"HelveticaNeue-Light" size:10.0];
    if (!nf) nf = [UIFont systemFontOfSize:10.0];
    for (NSUInteger i = 0; i < [nums count]; i++) {
        CGFloat f = (CGFloat)i / 5.0f;
        CGFloat x = bx0 + (bx1 - bx0) * f;
        NSString *t = nums[i];
        CGSize ts = [t sizeWithFont:nf];
        CGFloat lx = (i == 0) ? bx0 : ((i == 5) ? bx1 - ts.width : x - ts.width * 0.5f);
        CGContextSetRGBFillColor(ctx, 0.94, 0.93, 0.90, 0.86);
        [t drawAtPoint:CGPointMake(lx, 27.0) withFont:nf];
    }

    // tiny charcoal speaker glyph beside bottom MPVolumeView
    CGContextSetRGBFillColor(ctx, 0.33, 0.33, 0.31, 0.92);
    CGContextFillRect(ctx, CGRectMake(244.0, 251.0, 4.0, 6.0));
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 248.0, 251.0);
    CGContextAddLineToPoint(ctx, 253.0, 248.5);
    CGContextAddLineToPoint(ctx, 253.0, 259.5);
    CGContextAddLineToPoint(ctx, 248.0, 257.0);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    CGContextRestoreGState(ctx);
}


static void RRDrawHexScrew(CGContextRef ctx, CGPoint c, CGFloat d) {
    CGFloat r = d * 0.5f;
    CGContextSetRGBFillColor(ctx, 0.02, 0.02, 0.025, 0.72);
    CGContextFillEllipseInRect(ctx, CGRectMake(c.x - r - 1.0, c.y - r - 1.0, d + 2.0, d + 2.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(c.x - r, c.y - r, d, d));
    CGContextClip(ctx);
    RRDrawLinear2(ctx, CGRectMake(c.x - r, c.y - r, d, d), 0x8B929A, 0.95, 0x2B2F35, 0.98, YES);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.03, 0.035, 0.04, 0.80);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - r + 0.3, c.y - r + 0.3, d - 0.6, d - 0.6));
    // recessed hex socket
    CGFloat hr = r * 0.50f;
    CGContextBeginPath(ctx);
    for (int i = 0; i < 6; i++) {
        CGFloat a = (CGFloat)(M_PI / 6.0) + (CGFloat)i * (CGFloat)(M_PI / 3.0);
        CGFloat x = c.x + cosf(a) * hr;
        CGFloat y = c.y + sinf(a) * hr;
        if (i == 0) CGContextMoveToPoint(ctx, x, y); else CGContextAddLineToPoint(ctx, x, y);
    }
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, 0.035, 0.04, 0.045, 0.95);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.58, 0.62, 0.68, 0.44);
    CGContextSetLineWidth(ctx, 0.4);
    CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.28);
    CGContextFillEllipseInRect(ctx, CGRectMake(c.x - r * 0.62, c.y - r * 0.70, d * 0.26, d * 0.14));
}

static void RRDrawShortwaveChassis(CGContextRef ctx) {
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, kRRLandscapeChassisFrame.origin.x, kRRLandscapeChassisFrame.origin.y);
    CGRect ch = CGRectMake(0, 0, 464, 286);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, ch, 6.0);
    // matte charcoal anodized metal #24272D -> #14161A
    RRDrawLinear3(ctx, ch, 0x24272D, 0x1B1E23, 0x14161A, YES);
    RRBrushedLines(ctx, ch, 2.4, 0.030);
    // very subtle diagonal vignette darkening at sides
    RRDrawLinear2(ctx, CGRectMake(0, 0, 464, 22), 0x000000, 0.22, 0x000000, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(0, 264, 464, 22), 0x000000, 0.0, 0x000000, 0.30, YES);
    // top 1px cold-gray highlight #3C424D
    RRHLine(ctx, 8.0, 0.5, 448.0, 0.5, 0x3C424D, 0.95);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectMake(0.5, 0.5, 463.0, 285.0), 6.0, 0x070809, 0.95, 0.9);
    // four hex-socket dark-silver screws
    RRDrawHexScrew(ctx, CGPointMake(12.0, 12.0), 9.0);
    RRDrawHexScrew(ctx, CGPointMake(452.0, 12.0), 9.0);
    RRDrawHexScrew(ctx, CGPointMake(12.0, 274.0), 9.0);
    RRDrawHexScrew(ctx, CGPointMake(452.0, 274.0), 9.0);

    // engineering framing hairlines #343942
    CGContextSetRGBStrokeColor(ctx, 0.204, 0.224, 0.259, 0.78);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokeRect(ctx, CGRectMake(16.5, 16.5, 151.0, 143.0));
    CGContextStrokeRect(ctx, CGRectMake(180.5, 16.5, 267.0, 143.0));
    RRHLine(ctx, 16.0, 166.0, 432.0, 0.5, 0x343942, 0.72);
    // small orange-red / cold-white silk-screen separator ticks
    RRHLine(ctx, 16.0, 165.6, 28.0, 1.0, 0xE84A27, 0.82);
    RRHLine(ctx, 48.0, 165.6, 12.0, 1.0, 0xD8DDE5, 0.56);
    RRHLine(ctx, 236.0, 165.6, 18.0, 1.0, 0xE84A27, 0.72);
    RRHLine(ctx, 350.0, 165.6, 22.0, 1.0, 0xD8DDE5, 0.52);

    // ---- upper-left angled dust grille (16,16,152,86) ----
    CGRect grille = CGRectMake(16, 16, 152, 86);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, grille, 3.0);
    RRDrawLinear3(ctx, grille, 0x14161A, 0x0D0F12, 0x080A0C, YES);
    RRInnerShadowTop(ctx, grille, 3.0, 8.0, 0.82);
    // horizontal slots with metal ribs #2A2E35
    for (CGFloat y = 32.0; y < 97.0; y += 4.6) {
        RRHLine(ctx, 21.0, y, 142.0, 0.6, 0x3A404A, 0.62);
        RRHLine(ctx, 21.0, y + 0.6, 142.0, 2.2, 0x07090B, 0.92);
        RRHLine(ctx, 21.0, y + 2.8, 142.0, 1.1, 0x2A2E35, 0.96);
        RRHLine(ctx, 21.0, y + 3.9, 142.0, 0.5, 0x4B535E, 0.42);
    }
    // diagonal braces inside grille
    CGContextSetRGBStrokeColor(ctx, 0.19, 0.21, 0.24, 0.34);
    CGContextSetLineWidth(ctx, 1.0);
    for (CGFloat x = -40.0; x < 170.0; x += 17.0) {
        CGContextMoveToPoint(ctx, 16.0 + x, 100.0);
        CGContextAddLineToPoint(ctx, 16.0 + x + 62.0, 32.0);
        CGContextStrokePath(ctx);
    }
    RRDrawLinear2(ctx, CGRectMake(16, 16, 152, 14), 0x000000, 0.50, 0x000000, 0.0, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(grille, 0.3, 0.3), 2.8, 0x060708, 0.95, 0.8);
    RRHLine(ctx, 21.0, 17.0, 142.0, 0.5, 0x59616C, 0.42);
    // silkscreen labels
    UIFont *tiny = [UIFont boldSystemFontOfSize:5.6];
    RRDrawTextAt(@"PLL SYNTHESIZED", CGPointMake(21.0, 20.0), tiny, RRHexColor(0xAEB6C2, 0.86));
    RRDrawTextAt(@"RX", CGPointMake(104.0, 20.0), tiny, RRHexColor(0x8B93A0, 0.82));
    RRDrawTextAt(@"ON AIR", CGPointMake(128.0, 20.0), tiny, RRHexColor(0x8B93A0, 0.82));

    // ---- lower tactical cover / engineering info window (16,108,152,52) ----
    CGRect lower = CGRectMake(16, 108, 152, 52);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, lower, 2.5);
    RRDrawLinear3(ctx, lower, 0x1A1D22, 0x15181C, 0x101216, YES);
    RRInnerShadowTop(ctx, lower, 2.5, 5.0, 0.62);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(lower, 0.3, 0.3), 2.3, 0x060709, 0.95, 0.7);
    // 48x48 dark cover recess
    CGRect coverBox = CGRectMake(18, 110, 48, 48);
    RRDrawLinear2(ctx, coverBox, 0x07080A, 0.95, 0x15181C, 0.95, YES);
    RRInnerShadowTop(ctx, coverBox, 2.0, 5.0, 0.76);
    RRStrokeRounded(ctx, CGRectInset(coverBox, 0.3, 0.3), 1.8, 0x39414B, 0.75, 0.7);
    RRHLine(ctx, 70.0, 110.0, 96.0, 0.5, 0x343B45, 0.55);

    // ---- upper-right LCD bezel (180,16,268,144) ----
    CGRect lcdBezel = CGRectMake(180, 16, 268, 144);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, lcdBezel, 3.0);
    RRDrawLinear3(ctx, lcdBezel, 0x0B0D0F, 0x070809, 0x040506, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(lcdBezel, 0.3, 0.3), 2.8, 0x353A43, 0.86, 0.8);
    RRHLine(ctx, 185.0, 16.8, 258.0, 0.5, 0x6A737E, 0.46);
    CGRect lcd = CGRectMake(186, 22, 256, 132);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, lcd, 2.0);
    // retro yellow-green backlight (Playing bright; dynamic dim view darkens for paused)
    RRDrawLinear3(ctx, lcd, 0x8CAF7C, 0x7EA06F, 0x668658, YES);
    // faint LCD pixel grid
    for (CGFloat y = lcd.origin.y + 1.0; y < CGRectGetMaxY(lcd); y += 4.0) {
        RRHLine(ctx, lcd.origin.x, y, lcd.size.width, 0.4, 0x162212, 0.055);
    }
    for (CGFloat x = lcd.origin.x + 1.0; x < CGRectGetMaxX(lcd); x += 4.0) {
        RRVLine(ctx, x, lcd.origin.y, 0.4, lcd.size.height, 0x162212, 0.055);
    }
    RRInnerShadowTop(ctx, lcd, 2.0, 9.0, 0.48);
    RRGlassDiagonal(ctx, lcd, 2.0, 0.05);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectInset(lcd, -0.4, -0.4), 2.3, 0x0B120B, 0.72, 0.8);
    RRStrokeRounded(ctx, CGRectInset(lcd, 0.3, 0.3), 1.8, 0xC7DAB9, 0.20, 0.6);

    // ---- M1..M6 tray frame (15,169,226,68) ----
    CGRect tray = CGRectMake(15, 169, 226, 68);
    RRFillRounded(ctx, tray, 4.0, 0x0D0F12, 0.74);
    RRInnerShadowTop(ctx, tray, 4.0, 5.0, 0.66);
    RRStrokeRounded(ctx, CGRectInset(tray, 0.3, 0.3), 3.8, 0x343942, 0.75, 0.6);

    // ---- jog dial (366,170,82,82) ----
    CGPoint jc = CGPointMake(407.0, 211.0);
    CGContextSetRGBFillColor(ctx, 0.022, 0.025, 0.03, 0.96);
    CGContextFillEllipseInRect(ctx, CGRectMake(jc.x - 42.0, jc.y - 41.5, 84.0, 84.0));
    // knurled outer ring 36..41
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(jc.x - 41.0, jc.y - 41.0, 82.0, 82.0));
    CGContextAddEllipseInRect(ctx, CGRectMake(jc.x - 36.0, jc.y - 36.0, 72.0, 72.0));
    CGContextEOClip(ctx);
    RRDrawLinear3(ctx, CGRectMake(jc.x - 41.0, jc.y - 41.0, 82.0, 82.0), 0x6B7480, 0x2B3038, 0x0B0D10, YES);
    CGContextRestoreGState(ctx);
    for (int i = 0; i < 72; i++) {
        CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 72.0f;
        CGFloat r1 = 36.2f, r2 = 40.6f;
        CGContextSetRGBStrokeColor(ctx, (i % 2 == 0) ? 0.78 : 0.03, (i % 2 == 0) ? 0.82 : 0.035, (i % 2 == 0) ? 0.88 : 0.04, (i % 2 == 0) ? 0.42 : 0.72);
        CGContextSetLineWidth(ctx, 0.65);
        CGContextMoveToPoint(ctx, jc.x + cosf(a) * r1, jc.y + sinf(a) * r1);
        CGContextAddLineToPoint(ctx, jc.x + cosf(a) * r2, jc.y + sinf(a) * r2);
        CGContextStrokePath(ctx);
    }
    CGContextSetRGBStrokeColor(ctx, 137.0/255.0, 148.0/255.0, 161.0/255.0, 0.60);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(jc.x - 41.0, jc.y - 41.0, 82.0, 82.0));
    // brushed aluminum disc radius 36
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(jc.x - 36.0, jc.y - 36.0, 72.0, 72.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(jc.x - 9.0, jc.y - 10.0), 1.0, 48.0, 0xE3E8ED, 1.0, 0xBDC5CE, 1.0, 0x343C46, 1.0);
    RRDrawLinear2(ctx, CGRectMake(jc.x - 36.0, jc.y - 36.0, 72.0, 18.0), 0xFFFFFF, 0.14, 0xFFFFFF, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(jc.x - 36.0, jc.y + 18.0, 72.0, 18.0), 0x000000, 0.0, 0x000000, 0.18, YES);
    for (CGFloat r = 16.0; r <= 33.0; r += 2.2) {
        CGContextSetRGBStrokeColor(ctx, 12.0/255.0, 17.0/255.0, 23.0/255.0, 0.14);
        CGContextSetLineWidth(ctx, 0.38);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(jc.x - r, jc.y - r, r * 2.0, r * 2.0));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.11);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(jc.x - r - 0.6, jc.y - r - 0.6, r * 2.0 + 1.2, r * 2.0 + 1.2));
    }
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 210.0/255.0, 217.0/255.0, 225.0/255.0, 0.38);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(jc.x - 35.7, jc.y - 35.7, 71.4, 71.4));
    // Eccentric concave thumb dish: far wall catches the upper-left light.
    CGPoint dimple = CGPointMake(jc.x - 7.0, jc.y - 7.0);
    CGContextSetRGBFillColor(ctx, 3.0/255.0, 5.0/255.0, 7.0/255.0, 0.85);
    CGContextFillEllipseInRect(ctx, CGRectMake(dimple.x - 15.0, dimple.y - 14.5, 30.0, 29.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(dimple.x - 13.0, dimple.y - 13.0, 26.0, 26.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(dimple.x + 2.5, dimple.y + 3.0), 1.0, 16.0,
                  0x4A5562, 0.98, 0x18202A, 0.99, 0x06090D, 1.0);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.86);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextAddArc(ctx, dimple.x, dimple.y, 12.4, (CGFloat)(M_PI * 1.05), (CGFloat)(M_PI * 1.55), 0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 163.0/255.0, 175.0/255.0, 188.0/255.0, 0.50);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextAddArc(ctx, dimple.x, dimple.y, 11.9, (CGFloat)(M_PI * 0.05), (CGFloat)(M_PI * 0.55), 0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 216.0/255.0, 224.0/255.0, 233.0/255.0, 0.55);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextAddArc(ctx, dimple.x, dimple.y, 13.4, (CGFloat)(M_PI * 1.05), (CGFloat)(M_PI * 1.55), 0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.72);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextAddArc(ctx, dimple.x, dimple.y, 13.4, (CGFloat)(M_PI * 0.05), (CGFloat)(M_PI * 0.55), 0);
    CGContextStrokePath(ctx);
    // baked index notch at top of jog dial
    RRHLine(ctx, jc.x - 1.5, jc.y - 39.0, 3.0, 3.0, 0xE84A27, 0.98);
    RRHLine(ctx, jc.x - 1.0, jc.y - 39.0, 2.0, 0.5, 0xFF9D7E, 0.72);
    RRDrawTextCentered(@"TUNING JOG", CGRectMake(366, 254, 82, 11), [UIFont boldSystemFontOfSize:7.0], RRHexColor(0x9BA3AF, 0.95));

    // cold-gray speaker glyph beside bottom-left MPVolumeView
    CGContextSetRGBFillColor(ctx, 0.60, 0.65, 0.71, 0.86);
    CGContextFillRect(ctx, CGRectMake(16.0, 251.0, 4.0, 6.0));
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 20.0, 251.0);
    CGContextAddLineToPoint(ctx, 25.0, 248.5);
    CGContextAddLineToPoint(ctx, 25.0, 259.5);
    CGContextAddLineToPoint(ctx, 20.0, 257.0);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);

    CGContextRestoreGState(ctx);
}

static UIImage *RRVolumeTrackImage(uint32_t c0, uint32_t c1, uint32_t c2,
                                   uint32_t hiHex, CGFloat hiA, CGFloat hiH,
                                   uint32_t loHex, CGFloat loA, CGFloat loH,
                                   CGFloat innerShadeA) {
    CGSize sz = CGSizeMake(18.0, 18.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect body = CGRectMake(0.0, 5.0, 18.0, 8.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, body, 4.0);
    CGContextClip(ctx);
    RRDrawLinear3(ctx, body, c0, c1, c2, YES);
    if (innerShadeA > 0.0) {
        RRDrawLinear2(ctx, CGRectMake(0.0, 5.0, 18.0, 2.6), 0x000000, innerShadeA, 0x000000, 0.0, YES);
    }
    if (hiH > 0.0 && hiA > 0.0) {
        RRHLine(ctx, 1.0, 5.0, 16.0, hiH, hiHex, hiA);
    }
    if (loH > 0.0 && loA > 0.0) {
        RRHLine(ctx, 1.0, 13.0 - loH, 16.0, loH, loHex, loA);
    }
    CGContextRestoreGState(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

@implementation RRLandscapeSkinRenderer

+ (NSInteger)skinCount { return 4; }

+ (NSString *)displayNameForSkin:(NSInteger)style {
    switch (style) {
        case RRLandscapeSkinMarantz: return @"蓝光";
        case RRLandscapeSkinWalnutTube: return @"胆机";
        case RRLandscapeSkinBraun: return @"博朗";
        case RRLandscapeSkinShortwave: return @"短波";
        default: return @"蓝光";
    }
}

+ (NSInteger)activeSkinCacheCount { return sRRLandscapeSkinImage ? 1 : 0; }
+ (NSInteger)cachedSkinStyle { return sRRLandscapeSkinStyle; }

+ (void)releaseCachedImage {
    sRRLandscapeSkinImage = nil;
    sRRLandscapeSkinStyle = -1;
}

#pragma mark - Shared button assets

+ (UIImage *)segmentCapsuleSelectedAccentBlue:(BOOL)blue {
    CGSize sz = CGSizeMake(41.0, 20.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 9.5);
    CGContextClip(ctx);
    if (blue) {
        RRDrawLinear3(ctx, r, 0x74DCF8, 0x4CC9F0, 0x2A93BD, YES);
    } else {
        RRDrawLinear3(ctx, r, 0xF7CB6A, 0xE5A93C, 0xB57B1D, YES);
    }
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.18);
    CGContextFillRect(ctx, CGRectMake(0.5, 0.5, sz.width - 1.0, 1.0));
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0), 9.5, 0xFFFFFF, 0.28, 0.5);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)exitButtonImageHighlighted:(BOOL)highlighted {
    CGSize sz = CGSizeMake(58.0, 20.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 10.0);
    CGContextClip(ctx);
    RRDrawLinear3(ctx, r, highlighted ? 0x303743 : 0x262B35, highlighted ? 0x252A33 : 0x1E222A, highlighted ? 0x1C2027 : 0x171A20, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, r, 10.0, highlighted ? 0x4B5464 : 0x343A46, 0.95, 0.7);
    // self-drawn "shrink" icon (two inward diagonal arrows) on the left
    CGContextSetRGBStrokeColor(ctx, 0.85, 0.88, 0.92, 0.92);
    CGContextSetLineWidth(ctx, 1.15);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    // top-right arrow pointing to center
    CGContextMoveToPoint(ctx, 16.0, 5.5); CGContextAddLineToPoint(ctx, 11.5, 10.0); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 11.5, 6.8); CGContextAddLineToPoint(ctx, 11.5, 10.0); CGContextAddLineToPoint(ctx, 14.7, 10.0); CGContextStrokePath(ctx);
    // bottom-left arrow pointing to center
    CGContextMoveToPoint(ctx, 5.5, 14.5); CGContextAddLineToPoint(ctx, 10.0, 10.0); CGContextStrokePath(ctx);
    CGContextMoveToPoint(ctx, 10.0, 13.2); CGContextAddLineToPoint(ctx, 10.0, 10.0); CGContextAddLineToPoint(ctx, 6.8, 10.0); CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)volumeMinimumTrackForSkin:(NSInteger)style {
    switch (style) {
        case RRLandscapeSkinMarantz:
            return RRVolumeTrackImage(0x8BE5FF, 0x3EBDE9, 0x147CA9, 0xDFF8FF, 0.70, 0.7, 0x0B4A67, 0.65, 0.6, 0.0);
        case RRLandscapeSkinWalnutTube:
            return RRVolumeTrackImage(0xFFF0B8, 0xD0A04C, 0x77501E, 0xFFF7D6, 0.75, 0.7, 0x2A1708, 0.70, 0.7, 0.0);
        case RRLandscapeSkinBraun:
            return RRVolumeTrackImage(0x7B776E, 0x4C4A44, 0x22221F, 0xFFFFFF, 0.18, 0.5, 0x0E0E0C, 0.46, 0.7, 0.0);
        case RRLandscapeSkinShortwave:
            return RRVolumeTrackImage(0xF2CB78, 0xC3923E, 0x70491B, 0xFFF0B4, 0.50, 0.6, 0x2B1808, 0.75, 0.7, 0.0);
        default:
            return RRVolumeTrackImage(0x8BE5FF, 0x3EBDE9, 0x147CA9, 0xDFF8FF, 0.70, 0.7, 0x0B4A67, 0.65, 0.6, 0.0);
    }
}

+ (UIImage *)volumeMaximumTrackForSkin:(NSInteger)style {
    switch (style) {
        case RRLandscapeSkinMarantz:
            return RRVolumeTrackImage(0x7D8995, 0xA9B2BC, 0xD8DDE3, 0xFFFFFF, 0.65, 0.6, 0x3B4651, 0.65, 0.5, 0.65);
        case RRLandscapeSkinWalnutTube:
            return RRVolumeTrackImage(0x34200F, 0x25160C, 0x160C06, 0x8D6533, 0.55, 0.6, 0x000000, 0.35, 0.5, 0.78);
        case RRLandscapeSkinBraun:
            return RRVolumeTrackImage(0xE0DBD0, 0xCBC6BA, 0xB0AB9F, 0xFFFFFF, 0.58, 0.6, 0x6A665C, 0.50, 0.5, 0.50);
        case RRLandscapeSkinShortwave:
            return RRVolumeTrackImage(0x363C44, 0x1D2127, 0x0B0D10, 0x5B6470, 0.48, 0.6, 0x000000, 0.72, 0.5, 0.80);
        default:
            return RRVolumeTrackImage(0x7D8995, 0xA9B2BC, 0xD8DDE3, 0xFFFFFF, 0.65, 0.6, 0x3B4651, 0.65, 0.5, 0.65);
    }
}

+ (UIImage *)volumeThumbForSkin:(NSInteger)style {
    // iOS 6 UISlider centers the thumb image on the slider bounds while the
    // custom track rect sits ~4pt higher. Extend the transparent canvas below
    // the artwork (leaving the circle at its original top-left) so the visual
    // knob lands exactly on the track center across all 4 skins.
    CGFloat base = (style == RRLandscapeSkinBraun) ? 16.0 : 18.0;
    CGSize sz = CGSizeMake(base, base + 5.5);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    if (style == RRLandscapeSkinMarantz) {
        CGFloat c = 9.0;
        CGContextSetRGBFillColor(ctx, 10.0/255.0, 15.0/255.0, 20.0/255.0, 0.32);
        CGContextFillEllipseInRect(ctx, CGRectMake(1.5, 2.2, 15.2, 15.2));
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(1.0, 1.0, 16.0, 16.0));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(6.0, 5.5), 1.0, 14.0, 0xFAFBFC, 1.0, 0xD8DEE5, 1.0, 0x697582, 1.0);
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 45.0/255.0, 55.0/255.0, 66.0/255.0, 0.80);
        CGContextSetLineWidth(ctx, 0.55);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(1.2, 1.2, 15.6, 15.6));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.38);
        CGContextSetLineWidth(ctx, 0.4);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(2.6, 2.6, 12.8, 12.8));
        CGContextSetRGBStrokeColor(ctx, 59.0/255.0, 70.0/255.0, 81.0/255.0, 0.42);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(2.75, 2.75, 12.8, 12.8));
        CGContextSetRGBFillColor(ctx, 53.0/255.0, 64.0/255.0, 76.0/255.0, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(c - 1.2, c - 1.2, 2.4, 2.4));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.68);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextAddArc(ctx, c, c, 6.1, (CGFloat)(M_PI * 1.16), (CGFloat)(M_PI * 1.84), 0);
        CGContextStrokePath(ctx);
    } else if (style == RRLandscapeSkinWalnutTube) {
        CGFloat c = 9.0;
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.38);
        CGContextFillEllipseInRect(ctx, CGRectMake(1.5, 2.1, 15.2, 15.2));
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(1.0, 1.0, 16.0, 16.0));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(6.2, 5.2), 1.0, 14.0, 0xFFF1BE, 1.0, 0xD3A657, 1.0, 0x5A3A16, 1.0);
        for (int i = 0; i < 36; i++) {
            CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 36.0f;
            BOOL light = (i % 2 == 0);
            CGContextSetRGBStrokeColor(ctx, light ? 1.0 : 43.0/255.0, light ? 231.0/255.0 : 23.0/255.0, light ? 167.0/255.0 : 9.0/255.0, light ? 0.36 : 0.55);
            CGContextSetLineWidth(ctx, 0.45);
            CGContextMoveToPoint(ctx, c + cosf(a) * 5.6f, c + sinf(a) * 5.6f);
            CGContextAddLineToPoint(ctx, c + cosf(a) * 8.2f, c + sinf(a) * 8.2f);
            CGContextStrokePath(ctx);
        }
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 44.0/255.0, 24.0/255.0, 8.0/255.0, 0.80);
        CGContextSetLineWidth(ctx, 0.55);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(1.2, 1.2, 15.6, 15.6));
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(5.5, 5.5, 7.0, 7.0));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(7.4, 7.1), 1.0, 6.5, 0xFFE3A0, 1.0, 0xBD8D3D, 1.0, 0x684319, 1.0);
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 1.0, 0.91, 0.68, 0.52);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(5.55, 5.55, 6.9, 6.9));
        CGContextSetRGBStrokeColor(ctx, 1.0, 247.0/255.0, 214.0/255.0, 0.78);
        CGContextSetLineWidth(ctx, 0.55);
        CGContextAddArc(ctx, c, c, 6.7, (CGFloat)(M_PI * 1.15), (CGFloat)(M_PI * 1.72), 0);
        CGContextStrokePath(ctx);
    } else if (style == RRLandscapeSkinBraun) {
        CGFloat c = 8.0;
        CGContextSetRGBFillColor(ctx, 41.0/255.0, 37.0/255.0, 31.0/255.0, 0.20);
        CGContextFillEllipseInRect(ctx, CGRectMake(1.4, 2.0, 13.2, 13.2));
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(1.0, 1.0, 14.0, 14.0));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(5.0, 4.5), 1.0, 13.5, 0xFFFFFF, 1.0, 0xF5F3EC, 1.0, 0xC5C0B4, 1.0);
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 141.0/255.0, 136.0/255.0, 125.0/255.0, 0.70);
        CGContextSetLineWidth(ctx, 0.6);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(1.2, 1.2, 13.6, 13.6));
        CGContextSetRGBFillColor(ctx, 232.0/255.0, 74.0/255.0, 39.0/255.0, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(c - 1.5, c - 1.5, 3.0, 3.0));
        CGContextSetRGBFillColor(ctx, 1.0, 215.0/255.0, 199.0/255.0, 0.50);
        CGContextFillEllipseInRect(ctx, CGRectMake(c - 1.3, c - 1.3, 0.9, 0.9));
    } else {
        CGFloat c = 9.0;
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.42);
        CGContextFillEllipseInRect(ctx, CGRectMake(1.5, 2.2, 15.2, 15.2));
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(1.0, 1.0, 16.0, 16.0));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(6.1, 5.3), 1.0, 14.0, 0xD6DCE3, 1.0, 0x87919D, 1.0, 0x323A44, 1.0);
        for (int i = 0; i < 36; i++) {
            CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 36.0f;
            BOOL light = (i % 2 == 0);
            CGContextSetRGBStrokeColor(ctx, light ? 221.0/255.0 : 11.0/255.0, light ? 229.0/255.0 : 16.0/255.0, light ? 237.0/255.0 : 21.0/255.0, light ? 0.34 : 0.55);
            CGContextSetLineWidth(ctx, 0.5);
            CGContextMoveToPoint(ctx, c + cosf(a) * 5.5f, c + sinf(a) * 5.5f);
            CGContextAddLineToPoint(ctx, c + cosf(a) * 8.1f, c + sinf(a) * 8.1f);
            CGContextStrokePath(ctx);
        }
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 10.0/255.0, 13.0/255.0, 17.0/255.0, 0.90);
        CGContextSetLineWidth(ctx, 0.7);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(1.2, 1.2, 15.6, 15.6));
        CGContextSetRGBStrokeColor(ctx, 232.0/255.0, 240.0/255.0, 247.0/255.0, 0.55);
        CGContextSetLineWidth(ctx, 0.55);
        CGContextAddArc(ctx, c, c, 6.7, (CGFloat)(M_PI * 1.16), (CGFloat)(M_PI * 1.72), 0);
        CGContextStrokePath(ctx);
        CGContextSaveGState(ctx);
        CGContextAddEllipseInRect(ctx, CGRectMake(6.1, 6.1, 5.8, 5.8));
        CGContextClip(ctx);
        RRDrawRadial3(ctx, CGPointMake(8.0, 7.7), 1.0, 5.5, 0x242C35, 1.0, 0x10151B, 1.0, 0x06090D, 1.0);
        CGContextRestoreGState(ctx);
        CGContextSetRGBStrokeColor(ctx, 94.0/255.0, 105.0/255.0, 118.0/255.0, 0.70);
        CGContextSetLineWidth(ctx, 0.45);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(6.15, 6.15, 5.7, 5.7));
        CGContextSetRGBFillColor(ctx, 1.0, 128.0/255.0, 90.0/255.0, 1.0);
        CGContextFillRect(ctx, CGRectMake(8.35, 2.2, 1.3, 3.2));
        CGContextSetRGBFillColor(ctx, 1.0, 208.0/255.0, 181.0/255.0, 0.55);
        CGContextFillRect(ctx, CGRectMake(8.4, 2.2, 1.2, 0.4));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Per-skin control artwork

+ (UIImage *)marantzCapsuleKeyHighlighted:(BOOL)highlighted {
    CGSize sz = CGSizeMake(82.0, 24.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 6.0);
    CGContextClip(ctx);
    uint32_t cols[5];
    if (highlighted) {
        cols[0] = 0xB6BEC7; cols[1] = 0xC4CCD4; cols[2] = 0xD3D8DE;
        cols[3] = 0xB2BAC3; cols[4] = 0x929BA6;
    } else {
        cols[0] = 0xFAFBFC; cols[1] = 0xE8EBEF; cols[2] = 0xCFD4DA;
        cols[3] = 0xB2B9C2; cols[4] = 0x8E97A2;
    }
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGFloat comps[20];
    for (int i = 0; i < 5; i++) {
        comps[i * 4 + 0] = RRFA(cols[i]);
        comps[i * 4 + 1] = RRFG(cols[i]);
        comps[i * 4 + 2] = RRFB(cols[i]);
        comps[i * 4 + 3] = 1.0;
    }
    CGFloat locs[5] = {0.0, 0.22, 0.55, 0.86, 1.0};
    CGGradientRef gradient = CGGradientCreateWithColorComponents(cs, comps, locs, 5);
    CGContextDrawLinearGradient(ctx, gradient, CGPointMake(CGRectGetMidX(r), CGRectGetMinY(r)),
                                CGPointMake(CGRectGetMidX(r), CGRectGetMaxY(r)), 0);
    CGGradientRelease(gradient);
    CGColorSpaceRelease(cs);
    RRBrushedLines(ctx, r, 2.2, highlighted ? 0.085 : 0.028);
    RRDrawLinear2(ctx, CGRectMake(0, 0, sz.width, 3), 0x0A0E13, highlighted ? 0.28 : 0.10, 0x0A0E13, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(0, sz.height - 2.0, sz.width, 2.0), 0xFFFFFF, 0.0, 0xFFFFFF, highlighted ? 0.08 : 0.20, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, r, 6.0, 0x5A636E, 0.88, 0.8);
    RRStrokeRounded(ctx, CGRectInset(r, 1.2, 1.2), 4.8, 0x414952, 0.80, 0.7);
    RRHLine(ctx, 6.0, 1.0, sz.width - 12.0, 0.7, 0xFFFFFF, highlighted ? 0.38 : 0.92);
    RRVLine(ctx, 1.0, 6.0, 0.7, sz.height - 12.0, 0xFFFFFF, highlighted ? 0.32 : 0.72);
    RRHLine(ctx, 6.0, 1.9, sz.width - 12.0, 0.5, 0xFFFFFF, highlighted ? 0.12 : 0.30);
    RRHLine(ctx, 6.0, sz.height - 2.0, sz.width - 12.0, 0.8, 0x5A636E, 0.88);
    RRVLine(ctx, sz.width - 1.0, 6.0, 0.8, sz.height - 12.0, 0x5A636E, 0.88);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutCapsuleKeyHighlighted:(BOOL)highlighted {
    CGSize sz = CGSizeMake(56.0, 22.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 6.0);
    CGContextClip(ctx);
    if (highlighted) RRDrawLinear3(ctx, r, 0xD0AF6C, 0xA47F3B, 0x6F5120, YES);
    else RRDrawLinear3(ctx, r, 0xE9CF92, 0xC19A50, 0x86642B, YES);
    RRDrawLinear2(ctx, CGRectMake(0, 0, sz.width, 4), 0x000000, 0.20, 0x000000, 0.0, YES);
    RRBrushedLines(ctx, r, 1.6, 0.07);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, r, 6.0, 0x362512, 0.95, 0.8);
    RRHLine(ctx, 5.0, 1.0, sz.width - 10.0, 0.5, 0xFFF1C8, 0.68);
    RRHLine(ctx, 5.0, sz.height - 1.5, sz.width - 10.0, 0.5, 0x2B1D0D, 0.56);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)shortwaveTacticalButtonWithSize:(CGSize)size orangeBorder:(BOOL)orange {
    UIGraphicsBeginImageContextWithOptions(size, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 3.0);
    CGContextClip(ctx);
    RRDrawLinear3(ctx, r, 0x333A43, 0x252A31, 0x191C21, YES);
    RRDrawLinear2(ctx, CGRectMake(0, 0, size.width, size.height * 0.28), 0xFFFFFF, 0.07, 0xFFFFFF, 0.0, YES);
    CGContextRestoreGState(ctx);
    if (orange) RRStrokeRounded(ctx, CGRectMake(1.4, 1.4, size.width - 2.8, size.height - 2.8), 2.4, 0xE84A27, 0.98, 1.5);
    else RRStrokeRounded(ctx, r, 3.0, 0x0A0C0F, 0.95, 0.8);
    RRHLine(ctx, 2.5, 1.0, size.width - 5.0, 0.5, 0x76808D, 0.62);
    RRHLine(ctx, 2.0, size.height - 1.3, size.width - 4.0, 0.5, 0x060708, 0.7);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)shortwaveMKeyImage {
    CGSize sz = CGSizeMake(70.0, 29.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRAddRoundedPath(ctx, r, 4.0);
    CGContextClip(ctx);
    RRDrawLinear3(ctx, r, 0x3B424C, 0x2B3038, 0x1C2025, YES);
    RRDrawLinear2(ctx, CGRectMake(0, 0, sz.width, 8), 0xFFFFFF, 0.08, 0xFFFFFF, 0.0, YES);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, r, 4.0, 0x0B0D10, 0.95, 0.8);
    RRHLine(ctx, 5.0, 1.2, sz.width - 10.0, 0.5, 0x8B95A3, 0.62);
    RRHLine(ctx, 4.0, sz.height - 1.6, sz.width - 8.0, 0.5, 0x050607, 0.72);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)braunDiscImage {
    CGSize sz = CGSizeMake(92.0, 92.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 53.0/255.0, 51.0/255.0, 46.0/255.0, 0.18);
    CGContextFillEllipseInRect(ctx, CGRectMake(2.8, 3.4, 86.0, 86.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(2.0, 2.0, 88.0, 88.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(40.0, 36.0), 2.0, 50.0, 0xFBFAF5, 1.0, 0xEEEAE1, 1.0, 0xD3CEC2, 1.0);
    RRDrawLinear2(ctx, CGRectMake(2.0, 2.0, 88.0, 7.0), 0x4A463D, 0.18, 0x4A463D, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(2.0, 87.0, 88.0, 3.0), 0xFFFFFF, 0.0, 0xFFFFFF, 0.22, YES);
    // Subtle lathe-turned concentric grain (static, baked once).
    for (int r = 16; r <= 42; r += 2) {
        CGContextSetRGBStrokeColor(ctx, 99.0/255.0, 94.0/255.0, 85.0/255.0, 0.045);
        CGContextSetLineWidth(ctx, 0.35);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(46.0 - r, 46.0 - r, r * 2.0, r * 2.0));
        CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.045);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(46.0 - r - 0.6, 46.0 - r - 0.6, r * 2.0 + 1.2, r * 2.0 + 1.2));
    }
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 145.0/255.0, 139.0/255.0, 127.0/255.0, 0.78);
    CGContextSetLineWidth(ctx, 0.9);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(2.5, 2.5, 87.0, 87.0));
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.68);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextAddArc(ctx, 46.0, 46.0, 42.2, (CGFloat)(M_PI * 1.10), (CGFloat)(M_PI * 1.62), 0);
    CGContextStrokePath(ctx);
    // Quiet double lathe ring, closer to Braun than a heavy grey border.
    CGContextSetRGBStrokeColor(ctx, 99.0/255.0, 97.0/255.0, 90.0/255.0, 0.22);
    CGContextSetLineWidth(ctx, 0.5);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(3.0, 3.0, 86.0, 86.0));
    CGContextSetRGBStrokeColor(ctx, 125.0/255.0, 120.0/255.0, 111.0/255.0, 0.24);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(12.0, 12.0, 68.0, 68.0));
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.40);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(14.0, 14.0, 64.0, 64.0));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)braunKeyImageForType:(NSInteger)type {
    uint32_t hi = 0xE84A27, mid = 0xE84A27, lo = 0xA62E12;
    switch (type) {
        case 0: hi = 0xF26A4C; mid = 0xE84A27; lo = 0xA62E12; break;
        case 1: hi = 0xF5CE4B; mid = 0xEAB308; lo = 0xB08504; break;
        case 2: case 3: hi = 0x57BB70; mid = 0x389E52; lo = 0x236D38; break;
        case 4: hi = 0xEFECE5; mid = 0xD8D4CA; lo = 0xA7A195; break;
        case 5: hi = 0x74746E; mid = 0x555550; lo = 0x32322F; break;
        default: hi = 0xFFFFFF; mid = 0xF8F7F4; lo = 0xC6C2B8; break;
    }
    CGSize sz = CGSizeMake(28.0, 28.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGPoint c = CGPointMake(14.0, 14.0);
    CGContextSetRGBFillColor(ctx, 15.0/255.0, 14.0/255.0, 12.0/255.0, 0.20);
    CGContextFillEllipseInRect(ctx, CGRectMake(2.0, 3.0, 24.0, 24.0));
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, CGRectMake(2.0, 2.0, 24.0, 24.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(11.0, 9.8), 1.0, 16.5, hi, 1.0, mid, 1.0, lo, 1.0);
    RRDrawLinear2(ctx, CGRectMake(2.0, 2.0, 24.0, 5.0), 0x000000, 0.16, 0x000000, 0.0, YES);
    RRDrawLinear2(ctx, CGRectMake(2.0, 24.4, 24.0, 1.6), 0xFFFFFF, 0.0, 0xFFFFFF, 0.14, YES);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 41.0/255.0, 38.0/255.0, 31.0/255.0, 0.32);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(2.4, 2.4, 23.2, 23.2));
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.42);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextAddArc(ctx, c.x, c.y, 11.2, (CGFloat)M_PI * 1.12f, (CGFloat)M_PI * 1.62f, 0);
    CGContextStrokePath(ctx);

    UIColor *glyphCol = [UIColor colorWithRed:1.0 green:253.0/255.0 blue:247.0/255.0 alpha:1.0];
    if (type == 1) glyphCol = [UIColor colorWithRed:38.0/255.0 green:37.0/255.0 blue:32.0/255.0 alpha:1.0];
    if (type == 4 || type == 6) glyphCol = [UIColor colorWithRed:63.0/255.0 green:61.0/255.0 blue:55.0/255.0 alpha:1.0];
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    if (type == 0 || type == 1) {
        // Crisp geometric skip glyph, optically centred at 14/14.
        CGFloat dir = (type == 1) ? 1.0 : -1.0;
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.20);
        CGContextMoveToPoint(ctx, c.x - 4.6 * dir + 0.35, c.y - 4.6 + 0.45);
        CGContextAddLineToPoint(ctx, c.x + 3.0 * dir + 0.35, c.y + 0.45);
        CGContextAddLineToPoint(ctx, c.x - 4.6 * dir + 0.35, c.y + 4.6 + 0.45);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        CGContextSetFillColorWithColor(ctx, glyphCol.CGColor);
        CGContextMoveToPoint(ctx, c.x - 4.6 * dir, c.y - 4.6);
        CGContextAddLineToPoint(ctx, c.x + 3.0 * dir, c.y);
        CGContextAddLineToPoint(ctx, c.x - 4.6 * dir, c.y + 4.6);
        CGContextClosePath(ctx);
        CGContextFillPath(ctx);
        CGContextFillRect(ctx, CGRectMake(type == 1 ? c.x + 4.0 : c.x - 6.2, c.y - 4.7, 2.2, 9.4));
    } else if (type == 2) {
        // Star with a tiny baked drop shadow.
        CGFloat radii[2] = {6.4, 2.7};
        for (int pass = 0; pass < 2; pass++) {
            CGContextBeginPath(ctx);
            for (int i = 0; i < 10; i++) {
                CGFloat r = radii[i % 2];
                CGFloat a = -(CGFloat)M_PI * 0.5f + (CGFloat)i * (CGFloat)M_PI / 5.0f;
                CGFloat x = c.x + cosf(a) * r + (pass == 0 ? 0.35 : 0.0);
                CGFloat y = c.y + sinf(a) * r + (pass == 0 ? 0.5 : 0.0);
                if (i == 0) CGContextMoveToPoint(ctx, x, y); else CGContextAddLineToPoint(ctx, x, y);
            }
            CGContextClosePath(ctx);
            if (pass == 0) CGContextSetRGBFillColor(ctx, 20.0/255.0, 56.0/255.0, 31.0/255.0, 0.35);
            else CGContextSetRGBFillColor(ctx, 250.0/255.0, 249.0/255.0, 243.0/255.0, 1.0);
            CGContextFillPath(ctx);
        }
    } else if (type == 3) {
        CGContextSetFillColorWithColor(ctx, glyphCol.CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 5.0, c.y - 5.0, 10.0, 10.0));
        CGContextSetRGBFillColor(ctx, 0.22, 0.62, 0.32, 1.0);
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 2.0, c.y - 2.0, 4.0, 4.0));
    } else if (type == 4) {
        // Timer: clean ring and two hands, no system-font variation.
        CGContextSetStrokeColorWithColor(ctx, glyphCol.CGColor);
        CGContextSetLineWidth(ctx, 1.25);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(c.x - 6.1, c.y - 6.1, 12.2, 12.2));
        CGContextMoveToPoint(ctx, c.x, c.y - 4.0); CGContextAddLineToPoint(ctx, c.x, c.y);
        CGContextAddLineToPoint(ctx, c.x + 2.95, c.y + 1.75);
        CGContextStrokePath(ctx);
    } else if (type == 5) {
        // Custom information glyph: 2.2pt stem, 3.2pt dot, 1.0pt gap.
        CGRect stem = CGRectMake(c.x - 1.1, c.y - 1.3, 2.2, 6.2);
        CGContextSetStrokeColorWithColor(ctx, glyphCol.CGColor);
        CGContextSetLineWidth(ctx, 2.2);
        CGContextMoveToPoint(ctx, c.x, c.y - 0.2); CGContextAddLineToPoint(ctx, c.x, c.y + 3.8);
        CGContextStrokePath(ctx);
        CGContextSetFillColorWithColor(ctx, glyphCol.CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x - 1.6, c.y - 5.2, 3.2, 3.2));
        (void)stem;
    } else if (type == 6) {
        CGContextSetStrokeColorWithColor(ctx, glyphCol.CGColor);
        CGContextSetLineWidth(ctx, 1.25);
        CGRect frame = CGRectMake(c.x - 6.2, c.y - 5.1, 12.4, 10.2);
        CGContextStrokeRect(ctx, frame);
        CGContextSetLineWidth(ctx, 1.0);
        CGContextMoveToPoint(ctx, c.x - 4.6, c.y + 3.2);
        CGContextAddLineToPoint(ctx, c.x - 1.6, c.y - 0.5);
        CGContextAddLineToPoint(ctx, c.x + 1.0, c.y + 2.0);
        CGContextAddLineToPoint(ctx, c.x + 2.8, c.y + 0.4);
        CGContextAddLineToPoint(ctx, c.x + 4.8, c.y + 3.2);
        CGContextStrokePath(ctx);
        CGContextSetFillColorWithColor(ctx, glyphCol.CGColor);
        CGContextFillEllipseInRect(ctx, CGRectMake(c.x + 1.7, c.y - 3.4, 1.8, 1.8));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)marantzPlayImagePlaying:(BOOL)playing {
    CGFloat sz = 54.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(1.5, 1.5, sz - 3.0, sz - 3.0);
    CGContextSetRGBFillColor(ctx, 0.035, 0.04, 0.055, 1.0);
    CGContextFillEllipseInRect(ctx, outer);
    CGContextSetRGBStrokeColor(ctx, 0.0, 0.0, 0.0, 0.7);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextStrokeEllipseInRect(ctx, outer);
    CGRect inner = CGRectInset(outer, 4.0, 4.0);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, inner);
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(CGRectGetMidX(inner) - 4.0, CGRectGetMidY(inner) - 5.0), 1.0, 23.0,
                  0xF4F6F9, 1.0, 0xB8BEC7, 1.0, 0x515A66, 1.0);
    RRDrawLinear2(ctx, CGRectMake(0, 0, sz, sz * 0.45), 0xFFFFFF, 0.16, 0xFFFFFF, 0.0, YES);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.62, 0.68, 0.76, 0.85);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(inner, 0.5, 0.5));
    CGContextSetRGBStrokeColor(ctx, 0.30, 0.80, 0.98, 0.55);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(outer, 2.2, 2.2));
    RRDrawGlyphPlayPause(ctx, CGPointMake(sz * 0.5, sz * 0.5), sz * 0.38, playing,
                         [UIColor colorWithRed:0.95 green:0.97 blue:1.0 alpha:0.98], 0.55);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutPlayImagePlaying:(BOOL)playing {
    CGFloat sz = 42.0;
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(sz, sz), NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect outer = CGRectMake(1.0, 1.0, sz - 2.0, sz - 2.0);
    CGContextSetRGBFillColor(ctx, 0.07, 0.04, 0.02, 1.0);
    CGContextFillEllipseInRect(ctx, outer);
    CGRect inner = CGRectInset(outer, 3.0, 3.0);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, inner);
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(CGRectGetMidX(inner) - 3.0, CGRectGetMidY(inner) - 4.0), 1.0, 19.0,
                  0xFFF0BE, 1.0, 0xD0A24D, 1.0, 0x76511F, 1.0);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.94, 0.79, 0.47, 0.72);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(inner, 0.4, 0.4));
    // knurled teeth
    for (int i = 0; i < 28; i++) {
        CGFloat a = (CGFloat)i * (CGFloat)M_PI * 2.0f / 28.0f;
        CGFloat x1 = sz * 0.5 + cosf(a) * (sz * 0.5 - 1.2);
        CGFloat y1 = sz * 0.5 + sinf(a) * (sz * 0.5 - 1.2);
        CGFloat x2 = sz * 0.5 + cosf(a) * (sz * 0.5 - 2.6);
        CGFloat y2 = sz * 0.5 + sinf(a) * (sz * 0.5 - 2.6);
        CGContextSetRGBStrokeColor(ctx, 1.0, 0.92, 0.68, 0.32);
        CGContextSetLineWidth(ctx, 0.6);
        CGContextMoveToPoint(ctx, x1, y1); CGContextAddLineToPoint(ctx, x2, y2); CGContextStrokePath(ctx);
    }
    RRDrawGlyphPlayPause(ctx, CGPointMake(sz * 0.5, sz * 0.5), sz * 0.36, playing,
                         [UIColor colorWithRed:0.15 green:0.09 blue:0.04 alpha:0.96], 0.0);
    // tiny upper-left glint
    CGContextSetRGBFillColor(ctx, 1.0, 0.96, 0.80, 0.45);
    CGContextFillEllipseInRect(ctx, CGRectMake(11.0, 8.0, 9.0, 5.0));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)metalSkipGlyphNext:(BOOL)isNext size:(CGFloat)size brass:(BOOL)brass {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(1.0, 1.0, size - 2.0, size - 2.0);
    // recessed circular medallion
    CGContextSetRGBFillColor(ctx, 0.04, 0.04, 0.05, 0.72);
    CGContextFillEllipseInRect(ctx, r);
    CGRect inner = CGRectInset(r, 1.4, 1.4);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, inner);
    CGContextClip(ctx);
    RRDrawLinear2(ctx, inner, brass ? 0x9A7638 : 0x7D8793, 0.92, brass ? 0x2A1A0A : 0x1D2128, 0.95, YES);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, brass ? 0.28 : 0.34);
    CGContextSetLineWidth(ctx, 0.55);
    CGContextAddArc(ctx, size * 0.5, size * 0.5, size * 0.5 - 2.1, (CGFloat)(M_PI * 1.12), (CGFloat)(M_PI * 1.62), 0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, brass ? 0.96 * 255.0 / 255.0 : 0.78, brass ? 0.82 : 0.82, brass ? 0.52 : 0.88, 0.72);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeEllipseInRect(ctx, CGRectInset(r, 0.6, 0.6));
    UIColor *glyph = brass ? [UIColor colorWithRed:1.0 green:0.89 blue:0.62 alpha:0.98]
                           : [UIColor colorWithRed:0.94 green:0.96 blue:0.99 alpha:0.98];
    RRDrawGlyphSkip(ctx, CGPointMake(size * 0.5, size * 0.5), size * 0.46, isNext, glyph, 0.55);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)glyphImagePlaying:(BOOL)playing color:(UIColor *)color size:(CGFloat)size {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    RRDrawGlyphPlayPause(ctx, CGPointMake(size * 0.5, size * 0.5), size * 0.72, playing, color ?: [UIColor whiteColor], 0.0);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Dynamic pre-baked assets

+ (UIImage *)marantzVUGlowImagePlaying:(BOOL)playing {
    CGSize sz = CGSizeMake(88.0, 64.0);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 1.0/255.0, 5.0/255.0, 10.0/255.0, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
    CGFloat energy = playing ? 1.0 : 0.45;
    RRDrawRadial3(ctx, CGPointMake(42.0, 35.0), 2.0, 62.0,
                  0x159DD3, 0.52 * energy, 0x0A4263, 0.20 * energy, 0x0A4263, 0.0);
    // subtle horizontal scan texture
    for (CGFloat y = 1.0; y < sz.height; y += 2.0) {
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.09);
        CGContextFillRect(ctx, CGRectMake(0, y, sz.width, 0.5));
    }
    // glass sheen
    RRGlassDiagonal(ctx, CGRectMake(0, 0, sz.width, sz.height), 0.0, 0.045);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)marantzVUScaleImage {
    CGSize sz = CGSizeMake(88.0, 64.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGPoint pivot = CGPointMake(44.0, 60.0);
    // upper arc
    CGContextSetRGBStrokeColor(ctx, 0.725, 0.933, 1.0, 0.56);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextAddArc(ctx, pivot.x, pivot.y, 42.0, (CGFloat)(-130.0 * M_PI / 180.0), (CGFloat)(-50.0 * M_PI / 180.0), 0);
    CGContextStrokePath(ctx);
    NSArray *labels = @[@"-20", @"-10", @"-5", @"0", @"+1", @"+3"];
    for (int i = 0; i <= 20; i++) {
        CGFloat f = (CGFloat)i / 20.0f;
        CGFloat deg = -130.0f + f * 80.0f;
        CGFloat rad = (CGFloat)(deg * M_PI / 180.0);
        BOOL major = (i % 4 == 0);
        CGFloat rIn = major ? 36.0f : 37.5f;
        CGFloat rOut = 42.0f;
        CGContextSetRGBStrokeColor(ctx, 0.725, 0.933, 1.0, major ? 0.82 : 0.46);
        CGContextSetLineWidth(ctx, major ? 0.8 : 0.5);
        CGContextMoveToPoint(ctx, pivot.x + cosf(rad) * rIn, pivot.y + sinf(rad) * rIn);
        CGContextAddLineToPoint(ctx, pivot.x + cosf(rad) * rOut, pivot.y + sinf(rad) * rOut);
        CGContextStrokePath(ctx);
    }
    UIFont *f6 = [UIFont boldSystemFontOfSize:5.4];
    static const float labelDeg[6] = {-126.0f, -110.0f, -94.0f, -78.0f, -62.0f, -47.0f};
    for (NSUInteger i = 0; i < [labels count]; i++) {
        CGFloat rad = (CGFloat)(labelDeg[i] * M_PI / 180.0);
        NSString *s = labels[i];
        CGSize ts = [s sizeWithFont:f6];
        CGFloat x = pivot.x + cosf(rad) * 46.0f - ts.width * 0.5f;
        CGFloat y = pivot.y + sinf(rad) * 46.0f - ts.height * 0.5f;
        UIColor *col = (i < 4) ? RRHexColor(0xC4F6FF, 0.98) : RRHexColor(0xFF6B55, 0.98);
        CGContextSetFillColorWithColor(ctx, col.CGColor);
        [s drawAtPoint:CGPointMake(x, y) withFont:f6];
    }
    UIFont *sf = [UIFont boldSystemFontOfSize:5.5];
    CGContextSetFillColorWithColor(ctx, RRHexColor(0x9EDCEF, 0.78).CGColor);
    [@"SIGNAL" drawAtPoint:CGPointMake(6.0, 52.0) withFont:sf];
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)marantzVUNeedleImage {
    CGSize sz = CGSizeMake(8.0, 36.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetRGBStrokeColor(ctx, 226.0/255.0, 68.0/255.0, 44.0/255.0, 0.98);
    CGContextSetLineWidth(ctx, 2.6);
    CGContextMoveToPoint(ctx, 4.0, 3.5); CGContextAddLineToPoint(ctx, 4.0, 33.0); CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 154.0/255.0, 124.0/255.0, 0.98);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextMoveToPoint(ctx, 4.0, 3.5); CGContextAddLineToPoint(ctx, 4.0, 31.5); CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 209.0/255.0, 188.0/255.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(3.6, 2.4, 0.8, 0.8));
    // Rotating pivot cap.
    CGRect hub = CGRectMake(0.5, 29.0, 7.0, 7.0);
    CGContextSaveGState(ctx);
    CGContextAddEllipseInRect(ctx, hub);
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(3.5, 32.0), 1.0, 5.0, 0xEAF0F5, 1.0, 0x8C99A7, 1.0, 0x3D4B5A, 1.0);
    CGContextRestoreGState(ctx);
    CGContextSetRGBStrokeColor(ctx, 24.0/255.0, 33.0/255.0, 43.0/255.0, 0.80);
    CGContextSetLineWidth(ctx, 0.55);
    CGContextStrokeEllipseInRect(ctx, hub);
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.55);
    CGContextSetLineWidth(ctx, 0.5);
    CGContextAddArc(ctx, 4.0, 32.5, 2.8, (CGFloat)(M_PI * 1.05), (CGFloat)(M_PI * 1.55), 0);
    CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)marantzTunerNeedleImage {
    CGSize sz = CGSizeMake(10.0, 24.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 5.0, 1.5);
    CGContextAddLineToPoint(ctx, 8.6, 8.6);
    CGContextAddLineToPoint(ctx, 1.4, 8.6);
    CGContextClosePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 75.0/255.0, 50.0/255.0, 0.24);
    CGContextFillPath(ctx);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetRGBStrokeColor(ctx, 1.0, 75.0/255.0, 50.0/255.0, 0.24);
    CGContextSetLineWidth(ctx, 4.6);
    CGContextMoveToPoint(ctx, 5.0, 5.0); CGContextAddLineToPoint(ctx, 5.0, 23.0); CGContextStrokePath(ctx);
    // Outer core with a clean kite-shaped tip.
    CGContextSetRGBFillColor(ctx, 229.0/255.0, 65.0/255.0, 43.0/255.0, 0.98);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 5.0, 0.8);
    CGContextAddLineToPoint(ctx, 7.7, 4.2);
    CGContextAddLineToPoint(ctx, 5.8, 5.4);
    CGContextAddLineToPoint(ctx, 5.8, 22.6);
    CGContextAddArcToPoint(ctx, 5.0, 23.4, 4.2, 22.6, 0.8);
    CGContextAddLineToPoint(ctx, 4.2, 5.4);
    CGContextAddLineToPoint(ctx, 2.3, 4.2);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 166.0/255.0, 141.0/255.0, 0.95);
    CGContextSetLineWidth(ctx, 1.1);
    CGContextMoveToPoint(ctx, 5.0, 4.8); CGContextAddLineToPoint(ctx, 5.0, 22.2); CGContextStrokePath(ctx);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)marantzCoverOverlayBackground {
    CGSize sz = CGSizeMake(412.0, 116.0);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 0.023, 0.039, 0.059, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
    RRDrawRadial3(ctx, CGPointMake(206.0, 54.0), 4.0, 260.0, 0x10263A, 0.50, 0x0A1521, 0.22, 0x03060A, 0.0);
    RRGlassDiagonal(ctx, CGRectMake(0, 0, sz.width, sz.height), 0.0, 0.065);
    RRInnerShadowTop(ctx, CGRectMake(0, 0, sz.width, sz.height), 0.0, 14.0, 0.55);
    CGContextSetRGBStrokeColor(ctx, 0.42, 0.49, 0.58, 0.75);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeRect(ctx, CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

static void RRDrawVacuumTube(CGContextRef ctx, CGFloat cx) {
    // Glass envelope: dome + cylindrical body
    CGRect dome = CGRectMake(cx - 21.0, 10.0, 42.0, 42.0);
    CGRect body = CGRectMake(cx - 21.0, 31.0, 42.0, 80.0);
    CGContextSaveGState(ctx);
    CGContextBeginPath(ctx);
    CGContextAddEllipseInRect(ctx, dome);
    CGContextAddRect(ctx, body);
    CGContextClip(ctx);
    RRDrawLinear2(ctx, CGRectMake(cx - 21.0, 10.0, 42.0, 102.0), 0xFFFFFF, 0.075, 0x7E8A92, 0.025, YES);
    // inner dark interior
    RRDrawRadial2(ctx, CGPointMake(cx, 62.0), 4.0, 44.0, 0x2A1C12, 0.40, 0x070504, 0.72);
    // glass diagonal sheen
    CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.10);
    CGContextMoveToPoint(ctx, cx - 16.0, 30.0); CGContextAddLineToPoint(ctx, cx - 7.0, 14.0);
    CGContextAddLineToPoint(ctx, cx + 1.0, 14.0); CGContextAddLineToPoint(ctx, cx - 14.0, 42.0);
    CGContextClosePath(ctx); CGContextFillPath(ctx);
    CGContextRestoreGState(ctx);
    // glass edge outline
    CGContextSetRGBStrokeColor(ctx, 0.63, 0.72, 0.73, 0.42);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextAddArc(ctx, cx, 31.0, 21.0, (CGFloat)M_PI, (CGFloat)(M_PI * 2.0), 0);
    CGContextMoveToPoint(ctx, cx - 21.0, 31.0); CGContextAddLineToPoint(ctx, cx - 21.0, 111.0);
    CGContextMoveToPoint(ctx, cx + 21.0, 31.0); CGContextAddLineToPoint(ctx, cx + 21.0, 111.0);
    CGContextStrokePath(ctx);
    // dome highlight arc
    CGContextSetRGBStrokeColor(ctx, 1.0, 1.0, 1.0, 0.62);
    CGContextSetLineWidth(ctx, 1.4);
    CGContextAddArc(ctx, cx, 31.0, 17.5, (CGFloat)(M_PI * 1.10), (CGFloat)(M_PI * 1.52), 0);
    CGContextStrokePath(ctx);
    // mica spacers
    for (int s = 0; s < 2; s++) {
        CGFloat my = (s == 0) ? 45.0 : 89.0;
        CGContextSetRGBFillColor(ctx, 0.78, 0.70, 0.56, 0.34);
        CGContextFillEllipseInRect(ctx, CGRectMake(cx - 16.0, my, 32.0, 4.6));
        CGContextSetRGBStrokeColor(ctx, 0.92, 0.86, 0.72, 0.35);
        CGContextSetLineWidth(ctx, 0.5);
        CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - 16.0, my, 32.0, 4.6));
    }
    // metal anode plate with horizontal slots
    CGRect anode = CGRectMake(cx - 10.5, 50.0, 21.0, 38.0);
    RRDrawLinear3(ctx, anode, 0x8A9096, 0x565B61, 0x2A2D31, NO);
    CGContextSetRGBStrokeColor(ctx, 0.08, 0.09, 0.10, 0.65);
    CGContextSetLineWidth(ctx, 0.6);
    for (int i = 0; i < 8; i++) {
        CGFloat sy = 53.5 + (CGFloat)i * 4.2;
        CGContextMoveToPoint(ctx, anode.origin.x + 3.0, sy);
        CGContextAddLineToPoint(ctx, CGRectGetMaxX(anode) - 3.0, sy);
        CGContextStrokePath(ctx);
    }
    CGContextSetRGBStrokeColor(ctx, 0.80, 0.85, 0.90, 0.42);
    CGContextSetLineWidth(ctx, 0.6);
    CGContextStrokeRect(ctx, anode);
    // support rods + getter ring
    CGContextSetRGBStrokeColor(ctx, 0.44, 0.47, 0.50, 0.75);
    CGContextSetLineWidth(ctx, 1.0);
    CGContextMoveToPoint(ctx, cx - 14.0, 38.0); CGContextAddLineToPoint(ctx, cx - 14.0, 106.0);
    CGContextMoveToPoint(ctx, cx + 14.0, 38.0); CGContextAddLineToPoint(ctx, cx + 14.0, 106.0);
    CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 0.72, 0.75, 0.78, 0.55);
    CGContextSetLineWidth(ctx, 1.2);
    CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - 11.0, 32.0, 22.0, 6.0));
    // dim orange filament wires near bottom (glow layer animates the brightness)
    CGContextSetRGBStrokeColor(ctx, 0.86, 0.34, 0.08, 0.65);
    CGContextSetLineWidth(ctx, 1.1);
    CGContextMoveToPoint(ctx, cx - 7.0, 92.0); CGContextAddLineToPoint(ctx, cx - 3.0, 104.0);
    CGContextAddLineToPoint(ctx, cx + 3.0, 104.0); CGContextAddLineToPoint(ctx, cx + 7.0, 92.0);
    CGContextStrokePath(ctx);
    // bakelite base
    CGRect base = CGRectMake(cx - 16.0, 110.0, 32.0, 18.0);
    RRDrawLinear3(ctx, base, 0x4A3524, 0x2A1B11, 0x100A06, YES);
    RRStrokeRounded(ctx, base, 3.0, 0x080604, 0.85, 0.8);
    RRHLine(ctx, cx - 13.0, 111.0, 26.0, 0.6, 0x8C6B48, 0.42);
    // contacts
    CGContextSetRGBFillColor(ctx, 0.62, 0.58, 0.48, 0.62);
    for (int p = 0; p < 4; p++) {
        CGContextFillRect(ctx, CGRectMake(cx - 12.0 + (CGFloat)p * 7.0, 127.5, 3.0, 4.0));
    }
}

+ (UIImage *)walnutTubeModeImage {
    CGSize sz = CGSizeMake(146.0, 146.0);
    UIGraphicsBeginImageContextWithOptions(sz, YES, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetRGBFillColor(ctx, 0.027, 0.020, 0.016, 1.0);
    CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
    RRDrawRadial2(ctx, CGPointMake(73.0, 74.0), 4.0, 110.0, 0x1B130D, 0.84, 0x070504, 0.95);
    RRInnerShadowTop(ctx, CGRectMake(0, 0, sz.width, sz.height), 0.0, 18.0, 0.72);
    for (CGFloat y = 1.0; y < sz.height; y += 3.0) {
        CGContextSetRGBFillColor(ctx, 0.0, 0.0, 0.0, 0.10);
        CGContextFillRect(ctx, CGRectMake(0, y, sz.width, 0.6));
    }
    RRDrawVacuumTube(ctx, 46.0);
    RRDrawVacuumTube(ctx, 100.0);
    CGContextSetRGBStrokeColor(ctx, 0.36, 0.28, 0.18, 0.55);
    CGContextSetLineWidth(ctx, 0.8);
    CGContextStrokeRect(ctx, CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutTubeGlowImage {
    CGSize sz = CGSizeMake(146.0, 146.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    for (int i = 0; i < 2; i++) {
        CGFloat cx = (i == 0) ? 46.0 : 100.0;
        RRDrawRadial2(ctx, CGPointMake(cx, 103.0), 2.0, 34.0, 0xFF9A3D, 0.85, 0xFF7E1D, 0.0);
        RRDrawRadial2(ctx, CGPointMake(cx, 76.0), 2.0, 25.0, 0xFF7E1D, 0.34, 0xFF7E1D, 0.0);
        CGContextSetRGBFillColor(ctx, 1.0, 0.70, 0.34, 0.80);
        CGContextFillEllipseInRect(ctx, CGRectMake(cx - 3.2, 100.0, 6.4, 6.4));
    }
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutDialGlowImage {
    CGSize sz = CGSizeMake(136.0, 136.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextAddEllipseInRect(ctx, CGRectMake(8.0, 8.0, 120.0, 120.0));
    CGContextClip(ctx);
    RRDrawRadial3(ctx, CGPointMake(68.0, 68.0), 4.0, 58.0, 0xFFE3A6, 0.42, 0xFFBC52, 0.18, 0xFFBC52, 0.0);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutDialPointerImage {
    CGSize sz = CGSizeMake(10.0, 44.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetLineCap(ctx, kCGLineCapRound);
    // Soft local halo only.
    CGContextSetRGBFillColor(ctx, 226.0/255.0, 59.0/255.0, 41.0/255.0, 0.22);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 5.0, 10.2);
    CGContextAddLineToPoint(ctx, 8.8, 14.8);
    CGContextAddLineToPoint(ctx, 1.2, 14.8);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 226.0/255.0, 59.0/255.0, 41.0/255.0, 0.22);
    CGContextSetLineWidth(ctx, 4.9);
    CGContextMoveToPoint(ctx, 5.0, 12.5); CGContextAddLineToPoint(ctx, 5.0, 18.5); CGContextStrokePath(ctx);
    // Red lacquered index, tip radius 35pt, base tucked into the centre knob.
    CGContextSetRGBFillColor(ctx, 217.0/255.0, 47.0/255.0, 37.0/255.0, 0.98);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 5.0, 9.0);
    CGContextAddLineToPoint(ctx, 7.2, 12.5);
    CGContextAddLineToPoint(ctx, 5.9, 13.8);
    CGContextAddLineToPoint(ctx, 5.9, 15.5);
    CGContextAddLineToPoint(ctx, 4.1, 15.5);
    CGContextAddLineToPoint(ctx, 4.1, 13.8);
    CGContextAddLineToPoint(ctx, 2.8, 12.5);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 128.0/255.0, 106.0/255.0, 0.98);
    CGContextSetLineWidth(ctx, 0.9);
    CGContextMoveToPoint(ctx, 5.0, 11.2); CGContextAddLineToPoint(ctx, 5.0, 15.2); CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 208.0/255.0, 181.0/255.0, 1.0);
    CGContextFillEllipseInRect(ctx, CGRectMake(4.4, 9.2, 1.2, 1.2));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)walnutCoverGlassImage {
    CGSize sz = CGSizeMake(146.0, 146.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
    CGContextSaveGState(ctx);
    RRClipRounded(ctx, r, 3.5);
    RRGlassDiagonal(ctx, r, 3.5, 0.028);
    RRDrawLinear2(ctx, CGRectMake(9.0, 0.0, 4.2, sz.height), 0xFFFFFF, 0.055, 0xFFFFFF, 0.0, NO);
    RRDrawLinear2(ctx, CGRectMake(0.0, 0.4, sz.width, 0.6), 0xFFFFFF, 0.22, 0xFFFFFF, 0.0, NO);
    RRDrawLinear2(ctx, CGRectMake(0.4, 0.0, 0.6, sz.height), 0xFFFFFF, 0.15, 0xFFFFFF, 0.0, YES);
    RRHLine(ctx, 5.0, sz.height - 1.0, sz.width - 10.0, 0.5, 0xFFF4D2, 0.10);
    CGContextRestoreGState(ctx);
    RRStrokeRounded(ctx, r, 3.5, 0xFFFFFF, 0.24, 0.7);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)braunPointerImage {
    CGSize sz = CGSizeMake(6.0, 11.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetLineCap(ctx, kCGLineCapRound);
    // Short downward cursor, never climbing into the frequency numerals.
    CGContextSetRGBStrokeColor(ctx, 1.0, 133.0/255.0, 95.0/255.0, 0.24);
    CGContextSetLineWidth(ctx, 3.2);
    CGContextMoveToPoint(ctx, 3.0, 3.0); CGContextAddLineToPoint(ctx, 3.0, 10.2); CGContextStrokePath(ctx);
    CGContextSetRGBStrokeColor(ctx, 230.0/255.0, 74.0/255.0, 44.0/255.0, 0.98);
    CGContextSetLineWidth(ctx, 1.5);
    CGContextMoveToPoint(ctx, 3.0, 4.3); CGContextAddLineToPoint(ctx, 3.0, 10.2); CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 230.0/255.0, 74.0/255.0, 44.0/255.0, 0.98);
    CGContextBeginPath(ctx);
    CGContextMoveToPoint(ctx, 3.0, 0.5);
    CGContextAddLineToPoint(ctx, 5.2, 4.3);
    CGContextAddLineToPoint(ctx, 0.8, 4.3);
    CGContextClosePath(ctx);
    CGContextFillPath(ctx);
    CGContextSetRGBStrokeColor(ctx, 1.0, 179.0/255.0, 153.0/255.0, 0.90);
    CGContextSetLineWidth(ctx, 0.7);
    CGContextMoveToPoint(ctx, 3.0, 4.5); CGContextAddLineToPoint(ctx, 3.0, 9.6); CGContextStrokePath(ctx);
    CGContextSetRGBFillColor(ctx, 1.0, 190.0/255.0, 165.0/255.0, 0.9);
    CGContextFillEllipseInRect(ctx, CGRectMake(2.5, 1.2, 1.0, 0.8));
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

+ (UIImage *)braunCoverHairlineImage {
    CGSize sz = CGSizeMake(46.0, 46.0);
    UIGraphicsBeginImageContextWithOptions(sz, NO, 2.0);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect r = CGRectMake(2.5, 2.5, 41.0, 41.0);
    RRStrokeRounded(ctx, r, 2.0, 0xBDB9AE, 0.95, 0.55);
    RRStrokeRounded(ctx, CGRectInset(r, 0.5, 0.5), 1.6, 0xFFFFFF, 0.65, 0.4);
    UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return img;
}

#pragma mark - Single-live skin bitmap cache

+ (UIImage *)imageForSkin:(NSInteger)style {
    NSInteger st = MAX(0, MIN(3, style));
    if (sRRLandscapeSkinImage && sRRLandscapeSkinStyle == st) {
        return sRRLandscapeSkinImage;
    }
    // Drop the previous skin bitmap BEFORE allocating / baking the new one.
    sRRLandscapeSkinImage = nil;
    sRRLandscapeSkinStyle = -1;
    @autoreleasepool {
        UIGraphicsBeginImageContextWithOptions(CGSizeMake(kRRLandscapeWidth, kRRLandscapeHeight), YES, 2.0);
        CGContextRef ctx = UIGraphicsGetCurrentContext();
        if (ctx) {
            RRDrawCanvasBase(ctx);
            switch (st) {
                case RRLandscapeSkinMarantz: RRDrawMarantzChassis(ctx); break;
                case RRLandscapeSkinWalnutTube: RRDrawWalnutChassis(ctx); break;
                case RRLandscapeSkinBraun: RRDrawBraunChassis(ctx); break;
                case RRLandscapeSkinShortwave: RRDrawShortwaveChassis(ctx); break;
                default: RRDrawMarantzChassis(ctx); break;
            }
        }
        UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (img) {
            sRRLandscapeSkinImage = img;
            sRRLandscapeSkinStyle = st;
        }
    }
    return sRRLandscapeSkinImage;
}

@end
