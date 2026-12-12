#import "LMIconFactory.h"

@implementation LMIconFactory

+ (NSCache *)cache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
	return cache;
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
	NSString *key = [self keyForIcon:icon color:color size:size];
	UIImage *cached = [[self cache] objectForKey:key];
	if (cached != nil) return cached;

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 1.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextSetShouldAntialias(ctx, YES);
	[color setStroke];
	[color setFill];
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
			CGContextMoveToPoint(ctx, s*0.32, s*0.14);
			CGContextAddLineToPoint(ctx, s*0.32, s*0.26);
			CGContextMoveToPoint(ctx, s*0.68, s*0.14);
			CGContextAddLineToPoint(ctx, s*0.68, s*0.26);
			CGContextStrokePath(ctx);
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.44, s*0.52, s*0.12, s*0.12));
			break;
		}
		case LMIconRadio: {
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.42, s*0.42, s*0.16, s*0.16));
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.22, -M_PI*0.28, M_PI*0.28, 0);
			CGContextStrokePath(ctx);
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.34, -M_PI*0.28, M_PI*0.28, 0);
			CGContextStrokePath(ctx);
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.22, M_PI*0.72, M_PI*1.28, 0);
			CGContextStrokePath(ctx);
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.34, M_PI*0.72, M_PI*1.28, 0);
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
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.45, s*0.45, s*0.1, s*0.1));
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
			CGContextStrokeRect(ctx, CGRectMake(s*0.2, s*0.2, s*0.24, s*0.24));
			CGContextStrokeRect(ctx, CGRectMake(s*0.56, s*0.2, s*0.24, s*0.24));
			CGContextStrokeRect(ctx, CGRectMake(s*0.38, s*0.56, s*0.24, s*0.24));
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
		case LMIconRepeat: {
			CGContextAddArc(ctx, s*0.5, s*0.5, s*0.28, -M_PI*0.8, M_PI*0.6, 0);
			CGContextStrokePath(ctx);
			break;
		}
		case LMIconTrash: {
			CGContextStrokeRect(ctx, CGRectMake(s*0.28, s*0.3, s*0.44, s*0.5));
			CGContextMoveToPoint(ctx, s*0.22, s*0.3);
			CGContextAddLineToPoint(ctx, s*0.78, s*0.3);
			CGContextMoveToPoint(ctx, s*0.4, s*0.22);
			CGContextAddLineToPoint(ctx, s*0.6, s*0.22);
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
			CGContextMoveToPoint(ctx, a, b - len);
			CGContextAddLineToPoint(ctx, a, b);
			CGContextAddLineToPoint(ctx, a + len, b);
			CGContextMoveToPoint(ctx, b - len, b);
			CGContextAddLineToPoint(ctx, b, b);
			CGContextAddLineToPoint(ctx, b, b - len);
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
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.36, s*0.27, s*0.1, s*0.1));
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.56, s*0.45, s*0.1, s*0.1));
			CGContextFillEllipseInRect(ctx, CGRectMake(s*0.44, s*0.63, s*0.1, s*0.1));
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
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image != nil) [[self cache] setObject:image forKey:key];
	return image;
}

@end