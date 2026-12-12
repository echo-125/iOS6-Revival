#import "LMTheme.h"
#import "LMIconFactory.h"

const CGFloat kLMScreenWidth = 320.0;
const CGFloat kLMScreenHeight = 480.0;
const CGFloat kLMStatusBarHeight = 20.0;
const CGFloat kLMNavBarHeight = 44.0;
const CGFloat kLMTabBarHeight = 49.0;
const CGFloat kLMMiniPlayerHeight = 48.0;
const CGFloat kLMRowHeight = 56.0;

static UIColor *LMHexColor(uint32_t rgb) {
	return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
	                       green:((rgb >> 8) & 0xFF) / 255.0
	                        blue:(rgb & 0xFF) / 255.0
	                       alpha:1.0];
}

UIColor *LMColorBase(void)              { return LMHexColor(0x0B0C0F); }
UIColor *LMColorSurface(void)           { return LMHexColor(0x15171D); }
UIColor *LMColorElevated(void)          { return LMHexColor(0x1C2029); }
UIColor *LMColorPressed(void)           { return LMHexColor(0x222633); }
UIColor *LMColorSunken(void)            { return LMHexColor(0x08090C); }
UIColor *LMColorLine(void)              { return LMHexColor(0x222630); }
UIColor *LMColorLineStrong(void)        { return LMHexColor(0x242834); }
UIColor *LMColorTextPrimary(void)       { return LMHexColor(0xF4F5F7); }
UIColor *LMColorTextSecondary(void)     { return LMHexColor(0x8E95A5); }
UIColor *LMColorTextMuted(void)         { return LMHexColor(0x585F70); }
UIColor *LMColorTextTime(void)          { return LMHexColor(0x788092); }
UIColor *LMColorChevron(void)           { return LMHexColor(0x5E6678); }
UIColor *LMColorAccent(void)            { return LMHexColor(0xF2B43B); }
UIColor *LMColorAccentSurface(void)     { return LMHexColor(0x261F12); }
UIColor *LMColorAccentTranslation(void) { return LMHexColor(0xC8A252); }
UIColor *LMColorDanger(void)            { return LMHexColor(0xEB5757); }
UIColor *LMColorSuccess(void)           { return LMHexColor(0x3CC47C); }
UIColor *LMColorBadgeProxy(void)        { return LMHexColor(0x38BDF8); }
UIColor *LMColorBar(void)               { return LMHexColor(0x0D0E11); }
UIColor *LMColorMiniBar(void)           { return LMHexColor(0x161920); }
UIColor *LMColorToolbar(void)           { return LMHexColor(0x12141A); }
UIColor *LMColorChip(void)              { return LMHexColor(0x181B22); }
UIColor *LMColorTabIdle(void)           { return LMHexColor(0x687082); }
UIColor *LMColorLyricIdle(void)         { return LMHexColor(0x5A6275); }
UIColor *LMColorHeartIdle(void)         { return LMHexColor(0x7D8596); }
UIColor *LMColorSectionTitle(void)      { return LMHexColor(0x848C9E); }

// Legacy aliases: the old names keep working while all call sites migrate.
UIColor *LMColorRaised(void)        { return LMColorSurface(); }
UIColor *LMColorTextTertiary(void)  { return LMColorTextMuted(); }
UIColor *LMColorAccentDim(void)     { return LMColorAccentTranslation(); }

static UIFont *LMFont(NSString *name, CGFloat size) {
	UIFont *f = [UIFont fontWithName:name size:size];
	return f ?: [UIFont systemFontOfSize:size];
}

NSString *LMColorCacheKey(UIColor *color) {
	if (color == nil) return @"nil";
	const CGFloat *components = CGColorGetComponents(color.CGColor);
	size_t count = CGColorGetNumberOfComponents(color.CGColor);
	if (count >= 4) {
		return [NSString stringWithFormat:@"%.3f,%.3f,%.3f,%.3f",
			components[0], components[1], components[2], components[3]];
	}
	return [color description] ?: @"nil";
}

UIFont *LMFontTitle(void)             { return LMFont(@"HelveticaNeue-Medium", 22.0); }
UIFont *LMFontNavTitle(void)          { return LMFont(@"HelveticaNeue-Medium", 18.0); }
UIFont *LMFontSection(void)           { return LMFont(@"HelveticaNeue-Medium", 13.0); }
UIFont *LMFontBody(void)              { return LMFont(@"HelveticaNeue", 16.0); }
UIFont *LMFontSub(void)               { return LMFont(@"HelveticaNeue", 12.0); }
UIFont *LMFontCaption(void)           { return LMFont(@"HelveticaNeue", 11.0); }
UIFont *LMFontPlayerTitle(void)       { return LMFont(@"HelveticaNeue-Medium", 18.0); }
UIFont *LMFontPlayerArtist(void)      { return LMFont(@"HelveticaNeue", 13.0); }
UIFont *LMFontMonoSized(CGFloat size) {
	// Menlo ships with iOS 7+, so on 6.x fontWithName: returns nil and the label
	// silently collapses to the 17pt system default. Courier New exists on every
	// iOS 6 device and is monospaced, which is what the clock card needs.
	NSString *name = (size >= 20.0) ? @"CourierNewPS-BoldMT" : @"CourierNewPSMT";
	UIFont *font = [UIFont fontWithName:name size:size];
	if (font != nil) {
		return font;
	}
	// Bold face missing but regular present (or vice versa): take whichever
	// monospace face actually resolved before giving up on the design.
	NSString *alternate = (size >= 20.0) ? @"CourierNewPSMT" : @"CourierNewPS-BoldMT";
	font = [UIFont fontWithName:alternate size:size];
	return font ?: [UIFont systemFontOfSize:size];
}

UIFont *LMFontMono(void)              { return LMFontMonoSized(11.0); }
UIFont *LMFontLyricCurrent(void)      { return LMFont(@"HelveticaNeue-Medium", 17.0); }
UIFont *LMFontLyricNormal(void)       { return LMFont(@"HelveticaNeue", 14.0); }
UIFont *LMFontLyricTranslation(void)  { return LMFont(@"HelveticaNeue", 13.0); }

#pragma mark - rasterised surfaces

static NSCache *LMThemeImageCache(void) {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		cache = [[NSCache alloc] init];
		cache.countLimit = 64;
	});
	return cache;
}

static UIImage *LMThemeImage(NSString *key, CGSize size, BOOL opaque,
                             void (^draw)(CGContextRef ctx, CGSize size)) {
	UIImage *cached = [LMThemeImageCache() objectForKey:key];
	if (cached != nil) return cached;
	UIGraphicsBeginImageContextWithOptions(size, opaque, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL && draw != nil) {
		CGContextSetShouldAntialias(ctx, YES);
		draw(ctx, size);
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image != nil) [LMThemeImageCache() setObject:image forKey:key];
	return image;
}

UIImage *LMImageCardFilled(CGFloat radius, UIColor *fill, UIColor *border) {
	return LMImageCardFilledOnCanvas(radius, fill, border, LMColorBase());
}

UIImage *LMImageCardFilledOnCanvas(CGFloat radius, UIColor *fill, UIColor *border, UIColor *canvas) {
	if (radius < 0.0) radius = 0.0;
	UIColor *fillColor = fill ?: LMColorSurface();
	UIColor *borderColor = border ?: LMColorLineStrong();
	UIColor *canvasColor = canvas ?: LMColorBase();
	CGFloat side = radius * 2.0 + 2.0;
	NSString *key = [NSString stringWithFormat:@"card|%.1f|%@|%@|%@", radius,
		fillColor, borderColor, LMColorCacheKey(canvasColor)];
	UIImage *image = LMThemeImage(key, CGSizeMake(side, side), YES,
		^(CGContextRef ctx, CGSize size) {
			[canvasColor setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			CGRect box = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
			UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:box
				cornerRadius:radius];
			[fillColor setFill];
			[path fill];
			[borderColor setStroke];
			path.lineWidth = 1.0;
			[path stroke];
		});
	CGFloat cap = radius + 1.0;
	return [image resizableImageWithCapInsets:UIEdgeInsetsMake(cap, cap, cap, cap)];
}

UIImage *LMImageVerticalFade(CGFloat height, UIColor *color, BOOL bottomUp) {
	CGFloat h = height > 2.0 ? height : 24.0;
	UIColor *base = color ?: LMColorSunken();
	NSString *key = [NSString stringWithFormat:@"vfade|%.1f|%@|%d",
		h, LMColorCacheKey(base), bottomUp ? 1 : 0];
	UIImage *image = LMThemeImage(key, CGSizeMake(4.0, h), NO,
		^(CGContextRef ctx, CGSize size) {
			const CGFloat *c = CGColorGetComponents(base.CGColor);
			size_t n = CGColorGetNumberOfComponents(base.CGColor);
			CGFloat r = (n >= 3) ? c[0] : 0.03;
			CGFloat g = (n >= 3) ? c[1] : 0.035;
			CGFloat b = (n >= 3) ? c[2] : 0.047;
			CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
			CGFloat locs[2] = {0.0, 1.0};
			CGFloat comps[8] = {
				r, g, b, bottomUp ? 0.0 : 1.0,
				r, g, b, bottomUp ? 1.0 : 0.0,
			};
			CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, locs, 2);
			CGContextDrawLinearGradient(ctx, grad, CGPointMake(0.0, 0.0),
				CGPointMake(0.0, size.height), 0);
			CGGradientRelease(grad);
			CGColorSpaceRelease(cs);
		});
	return [image resizableImageWithCapInsets:UIEdgeInsetsZero];
}

UIImage *LMImageCard(CGFloat radius) {
	return LMImageCardFilled(radius, LMColorSurface(), LMColorLineStrong());
}

UIImage *LMImageCapsule(UIColor *fill, UIColor *border, CGFloat height) {
	return LMImageCapsuleOnCanvas(fill, border, height, LMColorBase());
}

UIImage *LMImageCapsuleOnCanvas(UIColor *fill, UIColor *border, CGFloat height, UIColor *canvas) {
	UIColor *fillColor = fill ?: LMColorChip();
	UIColor *borderColor = border ?: LMColorLineStrong();
	UIColor *canvasColor = canvas ?: LMColorBase();
	CGFloat h = height > 2.0 ? height : 34.0;
	NSString *key = [NSString stringWithFormat:@"capsule|%@|%@|%.1f|%@",
		fillColor, borderColor, h, LMColorCacheKey(canvasColor)];
	UIImage *image = LMThemeImage(key, CGSizeMake(h, h), YES,
		^(CGContextRef ctx, CGSize size) {
			[canvasColor setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			CGRect box = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
			UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:box
				cornerRadius:size.height / 2.0];
			[fillColor setFill];
			[path fill];
			[borderColor setStroke];
			path.lineWidth = 1.0;
			[path stroke];
		});
	CGFloat cap = h / 2.0;
	return [image resizableImageWithCapInsets:UIEdgeInsetsMake(0, cap, 0, cap)];
}

UIImage *LMImagePlayCircle(BOOL pause, CGFloat diameter) {
	CGFloat d = diameter > 0.0 ? diameter : 56.0;
	NSString *key = [NSString stringWithFormat:@"playcircle3|%d|%.1f", pause ? 1 : 0, d];
	return LMThemeImage(key, CGSizeMake(d, d), NO,
		^(CGContextRef ctx, CGSize size) {
			[LMColorAccent() setFill];
			CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, size.width, size.height));
			CGFloat glyphSide = floor(size.width * 0.44);
			UIImage *glyph = [LMIconFactory icon:(pause ? LMIconPause : LMIconPlay)
				color:LMColorSunken() size:glyphSide];
			CGFloat gx = floor((size.width - glyphSide) / 2.0) + (pause ? 0.0 : 1.0);
			CGFloat gy = floor((size.height - glyphSide) / 2.0);
			[glyph drawInRect:CGRectMake(gx, gy, glyphSide, glyphSide)];
		});
}

UIImage *LMImageChevron(CGFloat height) {
	CGFloat h = height > 4.0 ? height : 16.0;
	CGFloat w = h * 0.62;
	NSString *key = [NSString stringWithFormat:@"chevron|%.1f", h];
	return LMThemeImage(key, CGSizeMake(w, h), NO,
		^(CGContextRef ctx, CGSize size) {
			[LMColorChevron() setStroke];
			CGContextSetLineWidth(ctx, 1.8);
			CGContextSetLineCap(ctx, kCGLineCapRound);
			CGContextSetLineJoin(ctx, kCGLineJoinRound);
			CGContextMoveToPoint(ctx, size.width * 0.22, size.height * 0.18);
			CGContextAddLineToPoint(ctx, size.width * 0.76, size.height * 0.5);
			CGContextAddLineToPoint(ctx, size.width * 0.22, size.height * 0.82);
			CGContextStrokePath(ctx);
		});
}

UIImage *LMImagePlaceholderCover(CGFloat side, CGFloat radius) {
	return LMImagePlaceholderCoverOnCanvas(side, radius, LMColorBase());
}

UIImage *LMImagePlaceholderCoverOnCanvas(CGFloat side, CGFloat radius, UIColor *canvas) {
	CGFloat s = side > 4.0 ? side : 44.0;
	CGFloat r = radius > 0.0 ? radius : 6.0;
	UIColor *canvasColor = canvas ?: LMColorBase();
	NSString *key = [NSString stringWithFormat:@"placeholder|%.1f|%.1f|%@",
		s, r, LMColorCacheKey(canvasColor)];
	return LMThemeImage(key, CGSizeMake(s, s), YES,
		^(CGContextRef ctx, CGSize size) {
			[canvasColor setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			CGRect box = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
			UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:box cornerRadius:r];
			[LMColorElevated() setFill];
			[path fill];
			[LMColorLineStrong() setStroke];
			path.lineWidth = 1.0;
			[path stroke];

			CGFloat glyphSide = MAX(18.0, size.width * 0.44);
			if (glyphSide > 72.0) glyphSide = 72.0;
			UIImage *note = [LMIconFactory icon:LMIconNote color:LMColorTextMuted() size:glyphSide];
			CGFloat gx = (size.width - glyphSide) / 2.0;
			CGFloat gy = (size.height - glyphSide) / 2.0;
			[note drawInRect:CGRectMake(gx, gy, glyphSide, glyphSide)];
		});
}

UIImage *LMImageGroupCard(LMGroupCardPosition position) {
	NSString *key = [NSString stringWithFormat:@"groupcard|%ld", (long)position];
	CGFloat radius = 10.0;
	CGSize size = CGSizeMake(radius * 2.0 + 6.0, radius + 3.0);
	UIImage *image = LMThemeImage(key, size, YES,
		^(CGContextRef ctx, CGSize sz) {
			[LMColorBase() setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
			CGFloat r = radius;
			CGContextBeginPath(ctx);
			CGContextMoveToPoint(ctx, 0.5, sz.height - 0.5);
			if (position == LMGroupCardTop) {
				CGContextAddArc(ctx, 0.5 + r, 0.5 + r, r, M_PI, 1.5 * M_PI, 0);
			} else {
				CGContextAddLineToPoint(ctx, 0.5, 0.5);
			}
			CGContextAddLineToPoint(ctx, sz.width - 0.5 - r, 0.5);
			if (position == LMGroupCardTop) {
				CGContextAddArc(ctx, sz.width - 0.5 - r, 0.5 + r, r, 1.5 * M_PI, 2.0 * M_PI, 0);
			} else {
				CGContextAddLineToPoint(ctx, sz.width - 0.5, 0.5);
			}
			CGContextAddLineToPoint(ctx, sz.width - 0.5, sz.height - 0.5);
			if (position == LMGroupCardBottom) {
				CGContextAddArc(ctx, sz.width - 0.5 - r, sz.height - 0.5 - r, r, 0.0, 0.5 * M_PI, 0);
			} else {
				CGContextAddLineToPoint(ctx, sz.width - 0.5, sz.height - 0.5);
			}
			CGContextAddLineToPoint(ctx, 0.5 + r, sz.height - 0.5);
			if (position == LMGroupCardBottom) {
				CGContextAddArc(ctx, 0.5 + r, sz.height - 0.5 - r, r, 0.5 * M_PI, M_PI, 0);
			} else {
				CGContextAddLineToPoint(ctx, 0.5, sz.height - 0.5);
			}
			CGContextClosePath(ctx);
			[LMColorSurface() setFill];
			CGContextFillPath(ctx);
			[LMColorLineStrong() setStroke];
			CGContextSetLineWidth(ctx, 1.0);
			CGContextStrokePath(ctx);
		});
	if (position == LMGroupCardTop) {
		return [image resizableImageWithCapInsets:UIEdgeInsetsMake(radius + 1.0, radius + 1.0,
			1.0, radius + 1.0)];
	}
	if (position == LMGroupCardBottom) {
		return [image resizableImageWithCapInsets:UIEdgeInsetsMake(1.0, radius + 1.0,
			radius + 1.0, radius + 1.0)];
	}
	return [image resizableImageWithCapInsets:UIEdgeInsetsMake(1.0, radius + 1.0,
		1.0, radius + 1.0)];
}

UIImage *LMImageCircle(CGFloat diameter, UIColor *fill, UIColor *border) {
	return LMImageCircleOnCanvas(diameter, fill, border, LMColorBase());
}

UIImage *LMImageCircleOnCanvas(CGFloat diameter, UIColor *fill, UIColor *border, UIColor *canvas) {
	CGFloat d = diameter > 4.0 ? diameter : 44.0;
	UIColor *f = fill ?: LMColorAccentSurface();
	UIColor *b = border ?: LMColorAccentTranslation();
	UIColor *canvasColor = canvas ?: LMColorBase();
	NSString *key = [NSString stringWithFormat:@"circle|%.1f|%@|%@|%@",
		d, f, b, LMColorCacheKey(canvasColor)];
	return LMThemeImage(key, CGSizeMake(d, d), YES,
		^(CGContextRef ctx, CGSize size) {
			[canvasColor setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			CGRect box = CGRectMake(0.5, 0.5, size.width - 1.0, size.height - 1.0);
			UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:box];
			[f setFill];
			[path fill];
			[b setStroke];
			path.lineWidth = 1.0;
			[path stroke];
		});
}

UIImage *LMImageToggle(BOOL on, CGSize size, UIColor *canvas) {
	CGSize s = size;
	if (s.width < 20.0 || s.height < 12.0) s = CGSizeMake(51.0, 31.0);
	UIColor *canvasColor = canvas ?: LMColorBase();
	NSString *key = [NSString stringWithFormat:@"toggle|%d|%.1f|%.1f|%@",
		on ? 1 : 0, s.width, s.height, LMColorCacheKey(canvasColor)];
	return LMThemeImage(key, s, YES,
		^(CGContextRef ctx, CGSize sz) {
			[canvasColor setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, sz.width, sz.height));
			CGRect track = CGRectMake(0.5, 0.5, sz.width - 1.0, sz.height - 1.0);
			UIBezierPath *trackPath = [UIBezierPath bezierPathWithRoundedRect:track
				cornerRadius:sz.height / 2.0];
			[(on ? LMColorAccentSurface() : LMColorElevated()) setFill];
			[trackPath fill];
			[(on ? LMColorAccent() : LMColorLineStrong()) setStroke];
			trackPath.lineWidth = 1.0;
			[trackPath stroke];
			CGFloat knob = sz.height - 6.0;
			CGFloat knobX = on ? (sz.width - knob - 3.0) : 3.0;
			CGRect knobRect = CGRectMake(knobX, 3.0, knob, knob);
			[(on ? LMColorAccent() : LMColorTextSecondary()) setFill];
			CGContextFillEllipseInRect(ctx, knobRect);
		});
}

UIImage *LMImageDot(CGFloat diameter, UIColor *color) {
	CGFloat d = diameter > 1.0 ? diameter : 6.0;
	UIColor *dotColor = color ?: LMColorTextSecondary();
	NSString *key = [NSString stringWithFormat:@"dot|%.1f|%@", d, dotColor];
	return LMThemeImage(key, CGSizeMake(d, d), NO,
		^(CGContextRef ctx, CGSize size) {
			[dotColor setFill];
			CGContextFillEllipseInRect(ctx, CGRectMake(0, 0, size.width, size.height));
		});
}

UIImage *LMImageNavBackground(void) {
	return LMThemeImage(@"navbg", CGSizeMake(1.0, kLMNavBarHeight), YES,
		^(CGContextRef ctx, CGSize size) {
			[LMColorBar() setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
		});
}

UIImage *LMImageTabBarBackground(void) {
	return LMThemeImage(@"tabbg", CGSizeMake(1.0, kLMTabBarHeight), YES,
		^(CGContextRef ctx, CGSize size) {
			[LMColorBase() setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			[LMColorLine() setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, 1.0));
		});
}

UIImage *LMImageTabSelectionIndicator(void) {
	return LMThemeImage(@"tabsel", CGSizeMake(80.0, kLMTabBarHeight), YES,
		^(CGContextRef ctx, CGSize size) {
			[LMColorBase() setFill];
			CGContextFillRect(ctx, CGRectMake(0, 0, size.width, size.height));
			[LMColorAccent() setFill];
			CGContextFillRect(ctx, CGRectMake((size.width - 24.0) / 2.0,
				size.height - 3.0, 24.0, 2.5));
		});
}

#pragma mark - flat chrome

void LMApplyFlatNavBar(UINavigationBar *bar) {
	if (bar == nil) return;
	UIImage *bg = LMImageNavBackground();
	UIImage *shadow = [[UIImage alloc] init];
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(1.0, 1.0), YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		[LMColorLine() setFill];
		CGContextFillRect(ctx, CGRectMake(0, 0, 1.0, 1.0));
	}
	shadow = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	bar.barStyle = UIBarStyleBlack;
	@try { bar.translucent = NO; } @catch (__unused id e) {}
	[bar setBackgroundImage:bg forBarMetrics:UIBarMetricsDefault];
	if ([bar respondsToSelector:@selector(setShadowImage:)]) {
		[bar setShadowImage:shadow];
	}
}

void LMApplyFlatTabBar(UITabBar *tabBar) {
	if (tabBar == nil) return;
	tabBar.opaque = YES;
	tabBar.backgroundColor = LMColorBase();
	UIImage *bg = LMImageTabBarBackground();
	if ([tabBar respondsToSelector:@selector(setBackgroundImage:)]) {
		[tabBar setBackgroundImage:bg];
	}
	if ([tabBar respondsToSelector:@selector(setSelectionIndicatorImage:)]) {
		[tabBar setSelectionIndicatorImage:LMImageTabSelectionIndicator()];
	}
}

void LMApplyTabItemTitles(UITabBarItem *item) {
	if (item == nil || ![item respondsToSelector:@selector(setTitleTextAttributes:forState:)]) {
		return;
	}
	NSDictionary *normal = @{
		UITextAttributeTextColor: LMColorTextSecondary(),
		UITextAttributeTextShadowColor: [UIColor clearColor],
		UITextAttributeFont: LMFontCaption(),
	};
	NSDictionary *selected = @{
		UITextAttributeTextColor: LMColorAccent(),
		UITextAttributeTextShadowColor: [UIColor clearColor],
		UITextAttributeFont: LMFontCaption(),
	};
	@try {
		[item setTitleTextAttributes:normal forState:UIControlStateNormal];
		[item setTitleTextAttributes:selected forState:UIControlStateSelected];
	} @catch (__unused id e) {}
}

UIView *LMSeparatorLine(CGFloat width, UIColor *color) {
	CGFloat scale = [[UIScreen mainScreen] scale];
	if (scale <= 0.0) scale = 1.0;
	UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 0, width, 1.0 / scale)];
	line.backgroundColor = color ?: LMColorLine();
	line.opaque = YES;
	return line;
}