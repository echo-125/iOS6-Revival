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

	// Glowing red tuning needle
	CGFloat needleX = dial.origin.x + dial.size.width * 0.62;
	CGContextSetRGBFillColor(ctx, 0.85, 0.16, 0.10, 0.95);
	CGContextFillRect(ctx, CGRectMake(needleX - 1.2, dial.origin.y + 2, 2.4, dial.size.height - 4));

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

+ (UIImage *)transportPlayImagePlaying:(BOOL)playing size:(CGFloat)size {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGRect outer = CGRectInset(CGRectMake(0, 0, size, size), 2, 2);
	// Dark outer socket
	CGContextSetRGBFillColor(ctx, 0.05, 0.06, 0.08, 1.0);
	CGContextFillEllipseInRect(ctx, outer);
	// Brushed metallic button body
	CGRect inner = CGRectInset(outer, 2, 2);
	CGContextSaveGState(ctx);
	CGContextAddEllipseInRect(ctx, inner);
	CGContextClip(ctx);
	RRDrawVerticalGradient(ctx, inner, 0.44, 0.48, 0.54, 0.16, 0.18, 0.22);
	// Upper gloss cap
	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGFloat gc[8] = { 1.0, 1.0, 1.0, 0.30, 1.0, 1.0, 1.0, 0.02 };
	CGFloat gl[2] = { 0.0, 1.0 };
	CGGradientRef gg = CGGradientCreateWithColorComponents(cs, gc, gl, 2);
	CGContextDrawLinearGradient(ctx, gg, CGPointMake(0, inner.origin.y), CGPointMake(0, CGRectGetMidY(inner)), 0);
	CGGradientRelease(gg);
	CGColorSpaceRelease(cs);
	CGContextRestoreGState(ctx);
	// Metallic rim
	CGContextSetRGBStrokeColor(ctx, 0.72, 0.76, 0.82, 0.65);
	CGContextSetLineWidth(ctx, 1.2);
	CGContextStrokeEllipseInRect(ctx, CGRectInset(inner, 0.6, 0.6));

	// Glyph
	CGFloat cx = size * 0.5, cy = size * 0.5;
	CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.96);
	if (playing) {
		CGFloat bw = size * 0.11, bh = size * 0.34, gap = size * 0.08;
		CGContextFillRect(ctx, CGRectMake(cx - gap * 0.5 - bw, cy - bh * 0.5, bw, bh));
		CGContextFillRect(ctx, CGRectMake(cx + gap * 0.5, cy - bh * 0.5, bw, bh));
	} else {
		CGFloat tw = size * 0.28, th = size * 0.34;
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, cx - tw * 0.38, cy - th * 0.5);
		CGContextAddLineToPoint(ctx, cx + tw * 0.62, cy);
		CGContextAddLineToPoint(ctx, cx - tw * 0.38, cy + th * 0.5);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
	}
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return img;
}

+ (UIImage *)transportSkipImageNext:(BOOL)isNext size:(CGFloat)size {
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGFloat cx = size * 0.5, cy = size * 0.5;
	CGFloat tw = size * 0.26, th = size * 0.38;
	CGContextSetRGBFillColor(ctx, 0.92, 0.94, 0.97, 0.95);
	CGFloat dir = isNext ? 1.0 : -1.0;
	for (int i = 0; i < 2; i++) {
		CGFloat ox = (i == 0 ? -tw * 0.52 : tw * 0.42) * dir;
		CGContextBeginPath(ctx);
		CGContextMoveToPoint(ctx, cx + ox - tw * 0.5 * dir, cy - th * 0.5);
		CGContextAddLineToPoint(ctx, cx + ox + tw * 0.5 * dir, cy);
		CGContextAddLineToPoint(ctx, cx + ox - tw * 0.5 * dir, cy + th * 0.5);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);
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

@end
