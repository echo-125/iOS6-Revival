#import "LMIconFactory.h"

@implementation LMIconFactory

+ (NSCache *)cache {
	static NSCache *cache = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; });
	return cache;
}

+ (UIImage *)icon:(LMIcon)icon color:(UIColor *)color size:(CGFloat)size {
	NSString *key = [NSString stringWithFormat:@"%ld|%0.1f|%@", (long)icon, size,
		NSStringFromCGPoint(CGPointMake(CGColorGetComponents(color.CGColor)[0],
			CGColorGetComponents(color.CGColor)[1]))];
	UIImage *cached = [[self cache] objectForKey:key];
	if (cached != nil) return cached;

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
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
		case LMIconTabSearch: {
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
		case LMIconTabMe: {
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
	}
	UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (image != nil) [[self cache] setObject:image forKey:key];
	return image;
}

@end
