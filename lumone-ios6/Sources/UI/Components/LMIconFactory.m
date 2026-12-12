#import "LMIconFactory.h"

@implementation LMIconFactory

+ (NSCache *)cache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
	return cache;
}

+ (NSCache *)templateCache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
	return cache;
}

+ (NSString *)resourceNameForIcon:(LMIcon)icon {
	switch (icon) {
		case LMIconTabDiscover: return @"ic_tab_discover";
		case LMIconTabSearch:
		case LMIconSearch: return @"ic_tab_search";
		case LMIconTabLocal: return @"ic_tab_local";
		case LMIconTabMe:
		case LMIconAccount: return @"ic_tab_me";
		case LMIconPlay: return @"ic_play";
		case LMIconPause: return @"ic_pause";
		case LMIconNext: return @"ic_next";
		case LMIconPrev: return @"ic_prev";
		case LMIconHeart: return @"ic_heart";
		case LMIconHeartFilled: return @"ic_heart_filled";
		case LMIconQueue: return @"ic_queue";
		case LMIconMore: return @"ic_more";
		case LMIconBack: return @"ic_back";
		case LMIconSource: return @"ic_source";
		case LMIconAlarm: return @"ic_alarm";
		case LMIconShuffle: return @"ic_shuffle";
		case LMIconRepeat: return @"ic_repeat";
		case LMIconRepeatOne: return @"ic_repeat_one";
		case LMIconTrash: return @"ic_trash";
		case LMIconChevronDown: return @"ic_chevron_down";
		case LMIconClose: return @"ic_close";
		case LMIconCalendar: return @"ic_calendar";
		case LMIconRadio: return @"ic_radio";
		case LMIconPulse: return @"ic_pulse";
		case LMIconRadar: return @"ic_radar";
		case LMIconCloud: return @"ic_cloud";
		case LMIconLyrics: return @"ic_lyrics";
		case LMIconScan: return @"ic_scan";
		case LMIconQuality: return @"ic_quality";
		case LMIconStorage: return @"ic_storage";
		case LMIconInfo: return @"ic_info";
		case LMIconPlus: return @"ic_plus";
		case LMIconMinus: return @"ic_minus";
		case LMIconNote: return @"ic_note";
	}
	return nil;
}

+ (UIImage *)templateImageForIcon:(LMIcon)icon {
	NSString *base = [self resourceNameForIcon:icon];
	if ([base length] == 0) return nil;
	UIImage *cached = [[self templateCache] objectForKey:base];
	if (cached != nil) return cached;

	NSBundle *bundle = [NSBundle mainBundle];
	CGFloat screenScale = [[UIScreen mainScreen] scale];
	NSString *path = nil;
	CGFloat imgScale = 1.0;
	if (screenScale >= 1.5) {
		path = [bundle pathForResource:[base stringByAppendingString:@"@2x"]
			ofType:@"png" inDirectory:@"icons"];
		if (path != nil) imgScale = 2.0;
	}
	if (path == nil) {
		path = [bundle pathForResource:base ofType:@"png" inDirectory:@"icons"];
		imgScale = 1.0;
	}
	if (path == nil) return nil;

	UIImage *raw = [UIImage imageWithContentsOfFile:path];
	if (raw == nil) return nil;
	UIImage *scaled = [UIImage imageWithCGImage:raw.CGImage scale:imgScale
		orientation:UIImageOrientationUp];
	if (scaled != nil) [[self templateCache] setObject:scaled forKey:base];
	return scaled;
}

+ (NSString *)keyForIcon:(LMIcon)icon color:(UIColor *)color size:(CGFloat)size {
	const CGFloat *c = CGColorGetComponents(color.CGColor);
	size_t n = CGColorGetNumberOfComponents(color.CGColor);
	NSString *components = (n >= 4)
		? [NSString stringWithFormat:@"%.3f,%.3f,%.3f,%.3f", c[0], c[1], c[2], c[3]]
		: [color description];
	return [NSString stringWithFormat:@"%ld|%.1f|%@", (long)icon, size, components];
}

+ (UIImage *)icon:(LMIcon)icon color:(UIColor *)color size:(CGFloat)size {
	UIColor *tint = color ?: [UIColor whiteColor];
	NSString *key = [self keyForIcon:icon color:tint size:size];
	UIImage *cached = [[self cache] objectForKey:key];
	if (cached != nil) return cached;

	UIImage *tmpl = [self templateImageForIcon:icon];
	if (tmpl != nil) {
		UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		if (ctx != NULL) {
			CGContextSetInterpolationQuality(ctx, kCGInterpolationHigh);
		}
		CGRect rect = CGRectMake(0.0, 0.0, size, size);
		[tmpl drawInRect:rect];
		if (ctx != NULL) {
			CGContextSetBlendMode(ctx, kCGBlendModeSourceIn);
			[tint setFill];
			CGContextFillRect(ctx, CGRectMake(0.0, 0.0, ceil(size) + 1.0, ceil(size) + 1.0));
		}
		UIImage *tinted = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		if (tinted != nil) {
			[[self cache] setObject:tinted forKey:key];
			return tinted;
		}
	}

	// CoreGraphics fallback if bundled @2x icons are absent.
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextSetShouldAntialias(ctx, YES);
	[tint setStroke];
	[tint setFill];
	CGContextSetLineWidth(ctx, 1.6);
	CGContextSetLineCap(ctx, kCGLineCapRound);
	CGContextSetLineJoin(ctx, kCGLineJoinRound);
	CGFloat s = size;

	switch (icon) {
		case LMIconTabDiscover: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.1, s*0.1, s*0.8, s*0.8));
			CGContextMoveToPoint(ctx, s*0.62, s*0.38);
			CGContextAddLineToPoint(ctx, s*0.55, s*0.55);
			CGContextAddLineToPoint(ctx, s*0.38, s*0.62);
			CGContextAddLineToPoint(ctx, s*0.45, s*0.45);
			CGContextClosePath(ctx);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconTabSearch:
		case LMIconSearch: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.12, s*0.12, s*0.56, s*0.56));
			CGContextMoveToPoint(ctx, s*0.62, s*0.62);
			CGContextAddLineToPoint(ctx, s*0.88, s*0.88);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconTabLocal: {
			CGContextStrokeRect(ctx, CGRectMake(s*0.15, s*0.18, s*0.7, s*0.64));
			CGContextMoveToPoint(ctx, s*0.3, s*0.38);
			CGContextAddLineToPoint(ctx, s*0.7, s*0.38);
			CGContextMoveToPoint(ctx, s*0.3, s*0.52);
			CGContextAddLineToPoint(ctx, s*0.7, s*0.52);
			CGContextMoveToPoint(ctx, s*0.3, s*0.66);
			CGContextAddLineToPoint(ctx, s*0.55, s*0.66);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconTabMe:
		case LMIconAccount: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.34, s*0.14, s*0.32, s*0.32));
			CGContextAddArc(ctx, s*0.5, s*0.86, s*0.32, M_PI, 0.0, NO);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconPlay: {
			CGContextMoveToPoint(ctx, s*0.3, s*0.2);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.3, s*0.8);
			CGContextClosePath(ctx);
			CGContextFillPath(ctx);
			break;
		}
		case LMIconPause: {
			CGContextFillRect(ctx, CGRectMake(s*0.28, s*0.22, s*0.14, s*0.56));
			CGContextFillRect(ctx, CGRectMake(s*0.58, s*0.22, s*0.14, s*0.56));
			break;
		}
		case LMIconNext: {
			CGContextMoveToPoint(ctx, s*0.2, s*0.22);
			CGContextAddLineToPoint(ctx, s*0.62, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.2, s*0.78);
			CGContextClosePath(ctx);
			CGContextFillPath(ctx);
			CGContextFillRect(ctx, CGRectMake(s*0.66, s*0.22, s*0.12, s*0.56));
			break;
		}
		case LMIconPrev: {
			CGContextFillRect(ctx, CGRectMake(s*0.22, s*0.22, s*0.12, s*0.56));
			CGContextMoveToPoint(ctx, s*0.8, s*0.22);
			CGContextAddLineToPoint(ctx, s*0.38, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.8, s*0.78);
			CGContextClosePath(ctx);
			CGContextFillPath(ctx);
			break;
		}
		case LMIconHeart:
		case LMIconHeartFilled: {
			CGContextMoveToPoint(ctx, s*0.5, s*0.82);
			CGContextAddCurveToPoint(ctx, s*0.05, s*0.5, s*0.2, s*0.12, s*0.5, s*0.34);
			CGContextAddCurveToPoint(ctx, s*0.8, s*0.12, s*0.95, s*0.5, s*0.5, s*0.82);
			CGContextClosePath(ctx);
			if (icon == LMIconHeartFilled) CGContextFillPath(ctx);
			else CGContextStrokePath(ctx);
			break;
		}
		case LMIconQueue: {
			for (int i = 0; i < 3; i++) {
				CGFloat y = s*(0.3 + 0.2*i);
				CGContextMoveToPoint(ctx, s*0.18, y);
				CGContextAddLineToPoint(ctx, s*0.82, y);
			}
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconMore: {
			for (int i = 0; i < 3; i++) {
				CGContextFillEllipseInRect(ctx, CGRectMake(s*(0.2+0.3*i), s*0.42, s*0.12, s*0.12));
			}
			break;
		}
		case LMIconBack: {
			CGContextMoveToPoint(ctx, s*0.62, s*0.2);
			CGContextAddLineToPoint(ctx, s*0.32, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.62, s*0.8);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconChevronDown: {
			CGContextMoveToPoint(ctx, s*0.24, s*0.4);
			CGContextAddLineToPoint(ctx, s*0.5, s*0.64);
			CGContextAddLineToPoint(ctx, s*0.76, s*0.4);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconClose: {
			CGContextMoveToPoint(ctx, s*0.26, s*0.26);
			CGContextAddLineToPoint(ctx, s*0.74, s*0.74);
			CGContextMoveToPoint(ctx, s*0.74, s*0.26);
			CGContextAddLineToPoint(ctx, s*0.26, s*0.74);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconCalendar: {
			UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:
				CGRectMake(s*0.16, s*0.22, s*0.68, s*0.6) cornerRadius:2.0];
			box.lineWidth = 1.5;
			[box stroke];
			CGContextMoveToPoint(ctx, s*0.16, s*0.4);
			CGContextAddLineToPoint(ctx, s*0.84, s*0.4);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconRadio: {
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.42, s*0.42, s*0.16, s*0.16));
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.22, -M_PI*0.28, M_PI*0.28, 0);
			CGContextStrokePath(ctx);
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.22, M_PI*0.72, M_PI*1.28, 0);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconPulse: {
			CGContextMoveToPoint(ctx, s*0.1, s*0.52);
			CGContextAddLineToPoint(ctx, s*0.28, s*0.52);
			CGContextAddLineToPoint(ctx, s*0.38, s*0.3);
			CGContextAddLineToPoint(ctx, s*0.52, s*0.72);
			CGContextAddLineToPoint(ctx, s*0.62, s*0.44);
			CGContextAddLineToPoint(ctx, s*0.9, s*0.44);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconRadar: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.16, s*0.16, s*0.68, s*0.68));
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.3, s*0.3, s*0.4, s*0.4));
			CGContextMoveToPoint(ctx, s*0.5, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.78, s*0.3);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconCloud: {
			CGContextAddArc(ctx, s*0.36, s*0.55, s*0.17, M_PI*0.9, M_PI*1.9, 0);
			CGContextStrokePath(ctx);
			CGContextAddArc(ctx, s*0.56, s*0.47, s*0.22, M_PI*0.95, M_PI*1.95, 0);
			CGContextStrokePath(ctx);
			CGContextMoveToPoint(ctx, s*0.2, s*0.68);
			CGContextAddLineToPoint(ctx, s*0.78, s*0.68);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconLyrics: {
			for (int i = 0; i < 4; i++) {
				CGFloat y = s*(0.26 + 0.16*i);
				CGFloat right = (i == 1) ? 0.86 : (i == 3 ? 0.66 : 0.76);
				CGContextMoveToPoint(ctx, s*0.18, y);
				CGContextAddLineToPoint(ctx, s*right, y);
			}
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconSource: {
			CGContextStrokeRect(ctx, CGRectMake(s*0.2, s*0.2, s*0.6, s*0.24));
			CGContextStrokeRect(ctx, CGRectMake(s*0.2, s*0.56, s*0.6, s*0.24));
			break;
		}
		case LMIconAlarm: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.16, s*0.2, s*0.68, s*0.68));
			CGContextMoveToPoint(ctx, s*0.5, s*0.34);
			CGContextAddLineToPoint(ctx, s*0.5, s*0.55);
			CGContextAddLineToPoint(ctx, s*0.66, s*0.6);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconShuffle: {
			CGContextMoveToPoint(ctx, s*0.18, s*0.32);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.68);
			CGContextMoveToPoint(ctx, s*0.18, s*0.68);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.32);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconRepeat:
		case LMIconRepeatOne: {
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.28, -M_PI*0.8, M_PI*0.6, 0);
			CGContextStrokePath(ctx);
			if (icon == LMIconRepeatOne) {
				CGContextMoveToPoint(ctx, s*0.5, s*0.36);
				CGContextAddLineToPoint(ctx, s*0.5, s*0.64);
				CGContextStrokePath(ctx);
			}
			break;
		}
		case LMIconTrash: {
			CGContextStrokeRect(ctx, CGRectMake(s*0.28, s*0.3, s*0.44, s*0.5));
			CGContextMoveToPoint(ctx, s*0.22, s*0.3);
			CGContextAddLineToPoint(ctx, s*0.78, s*0.3);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconScan: {
			CGFloat a = s*0.16, b = s*0.84, len = s*0.18;
			CGContextMoveToPoint(ctx, a, a + len);
			CGContextAddLineToPoint(ctx, a, a);
			CGContextAddLineToPoint(ctx, a + len, a);
			CGContextMoveToPoint(ctx, b - len, a);
			CGContextAddLineToPoint(ctx, b, a);
			CGContextAddLineToPoint(ctx, b, a + len);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconQuality: {
			CGContextMoveToPoint(ctx, s*0.18, s*0.32);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.32);
			CGContextMoveToPoint(ctx, s*0.18, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.5);
			CGContextMoveToPoint(ctx, s*0.18, s*0.68);
			CGContextAddLineToPoint(ctx, s*0.82, s*0.68);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconStorage: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.22, s*0.16, s*0.56, s*0.2));
			CGContextMoveToPoint(ctx, s*0.22, s*0.26);
			CGContextAddLineToPoint(ctx, s*0.22, s*0.74);
			CGContextAddArc(ctx, s*0.5, s*0.74, s*0.28, M_PI, 0.0, 0);
			CGContextAddLineToPoint(ctx, s*0.78, s*0.26);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconInfo: {
			CGContextStrokeEllipseInRect(ctx, CGRectMake(s*0.16, s*0.16, s*0.68, s*0.68));
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.46, s*0.3, s*0.08, s*0.08));
			CGContextMoveToPoint(ctx, s*0.5, s*0.46);
			CGContextAddLineToPoint(ctx, s*0.5, s*0.68);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconPlus: {
			CGContextSetLineWidth(ctx, 2.2);
			CGContextMoveToPoint(ctx, s*0.2, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.8, s*0.5);
			CGContextMoveToPoint(ctx, s*0.5, s*0.2);
			CGContextAddLineToPoint(ctx, s*0.5, s*0.8);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconMinus: {
			CGContextSetLineWidth(ctx, 2.2);
			CGContextMoveToPoint(ctx, s*0.2, s*0.5);
			CGContextAddLineToPoint(ctx, s*0.8, s*0.5);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconNote: {
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.24, s*0.58, s*0.18, s*0.16));
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.56, s*0.50, s*0.18, s*0.16));
			CGContextMoveToPoint(ctx, s*0.4, s*0.64);
			CGContextAddLineToPoint(ctx, s*0.4, s*0.28);
			CGContextAddLineToPoint(ctx, s*0.72, s*0.2);
			CGContextAddLineToPoint(ctx, s*0.72, s*0.56);
			CGContextStrokePath(ctx);
			break;
		}
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image != nil) [[self cache] setObject:image forKey:key];
	return image;
}

@end
