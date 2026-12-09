#import "SunArcView.h"
#import <QuartzCore/QuartzCore.h>

@interface SunArcView ()
@property (nonatomic, assign) double progress;   // 0=日出 1=日落
@property (nonatomic, assign) BOOL isNight;
@end

@implementation SunArcView

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];
		self.opaque = NO;
	}
	return self;
}

- (void)updateWithReport:(WeatherReport *)report {
	self.sunrise = report.sunrise;
	self.sunset = report.sunset;
	self.daylightMinutes = report.daylightMinutes;

	// 计算当前时刻在日出-日落之间的进度
	NSInteger rise = [self minutesFromClock:report.sunrise];
	NSInteger set = [self minutesFromClock:report.sunset];
	NSDateComponents *c = [[NSCalendar currentCalendar]
		components:NSHourCalendarUnit | NSMinuteCalendarUnit fromDate:[NSDate date]];
	NSInteger now = [c hour] * 60 + [c minute];

	if (rise < 0 || set < 0 || set <= rise) {
		self.progress = 0;
		self.isNight = YES;
	} else if (now < rise) {
		self.progress = 0;
		self.isNight = YES;      // 还没日出
	} else if (now > set) {
		self.progress = 1;
		self.isNight = YES;      // 已日落
	} else {
		self.progress = (double)(now - rise) / (double)(set - rise);
		self.isNight = NO;
	}
	[self setNeedsDisplay];
}

- (NSInteger)minutesFromClock:(NSString *)clock {
	if (![clock isKindOfClass:[NSString class]] || [clock length] < 5) return -1;
	NSInteger h = [[clock substringWithRange:NSMakeRange(0, 2)] integerValue];
	NSInteger m = [[clock substringWithRange:NSMakeRange(3, 2)] integerValue];
	return h * 60 + m;
}

- (void)drawRect:(CGRect)rect {
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGRect b = self.bounds;

	const CGFloat padX = 14.0;
	const CGFloat arcTop = 8.0;
	CGFloat arcW = b.size.width - padX * 2.0;
	// 弧高必须和宽度分开算：半圆的半径是宽度的一半，但可用高度往往远小于半径。
	// 之前把 radius 当成宽度的一半直接画圆，弧顶跑到视图外（y=-74），
	// 整条弧线几乎不可见——真机截图里就是这样。
	CGFloat arcH = b.size.height - arcTop - 24.0;
	if (arcW <= 0 || arcH <= 0) return;

	CGFloat cx = padX + arcW / 2.0;
	CGFloat cy = arcTop + arcH;         // 圆心在弧的底线上
	CGFloat rx = arcW / 2.0;            // 水平半径
	CGFloat ry = arcH;                  // 垂直半径（椭圆的短半轴）

	// 用椭圆弧：把坐标系纵向压扁后再画圆弧，避免半径超出可视范围。
	// t 从 0(日出) 到 1(日落)，角度 = π - π*t
	// 注意 cos/sin 返回 double，要显式转 CGFloat 才能匹配 block 类型
	CGFloat (^xAt)(CGFloat) = ^CGFloat(CGFloat t) {
		return (CGFloat)(cx - rx * cos(M_PI * t));
	};
	CGFloat (^yAt)(CGFloat) = ^CGFloat(CGFloat t) {
		return (CGFloat)(cy - ry * sin(M_PI * t));
	};

	// --- 底弧（未走过的部分）---
	CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.22].CGColor);
	CGContextSetLineWidth(ctx, 1.5);
	CGContextSetLineCap(ctx, kCGLineCapRound);
	CGContextMoveToPoint(ctx, xAt(0), yAt(0));
	NSInteger segs = 40;
	for (NSInteger i = 1; i <= segs; i++) {
		CGFloat t = (CGFloat)i / (CGFloat)segs;
		CGContextAddLineToPoint(ctx, xAt(t), yAt(t));
	}
	CGContextStrokePath(ctx);

	// --- 已走过的部分（暖色高亮）---
	if (self.progress > 0.001) {
		CGContextSetStrokeColorWithColor(ctx,
			[UIColor colorWithRed:1.0 green:0.82 blue:0.42 alpha:0.95].CGColor);
		CGContextSetLineWidth(ctx, 2.2);
		CGContextMoveToPoint(ctx, xAt(0), yAt(0));
		NSInteger used = (NSInteger)(segs * self.progress);
		for (NSInteger i = 1; i <= used; i++) {
			CGFloat t = (CGFloat)i / (CGFloat)segs;
			CGContextAddLineToPoint(ctx, xAt(t), yAt(t));
		}
		CGContextAddLineToPoint(ctx, xAt(self.progress), yAt(self.progress));
		CGContextStrokePath(ctx);
	}

	// --- 地平线 ---
	CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.26].CGColor);
	CGContextSetLineWidth(ctx, 0.5);
	CGContextMoveToPoint(ctx, padX - 4, cy);
	CGContextAddLineToPoint(ctx, padX + arcW + 4, cy);
	CGContextStrokePath(ctx);

	// --- 太阳位置 ---
	CGFloat sx = xAt(self.progress);
	CGFloat sy = yAt(self.progress);

	if (!self.isNight) {
		// 在线上的位置：光晕 + 本体
		CGContextSetFillColorWithColor(ctx,
			[UIColor colorWithRed:1.0 green:0.85 blue:0.45 alpha:0.22].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(sx - 10, sy - 10, 20, 20));
		CGContextSetFillColorWithColor(ctx,
			[UIColor colorWithRed:1.0 green:0.86 blue:0.42 alpha:1.0].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(sx - 5, sy - 5, 10, 10));
	} else {
		// 夜间：太阳已在地平线下，在弧端点画一个淡色空心点表示"已落下"，
		// 不要让它离开弧线悬在半空。
		CGFloat ex = xAt(self.progress);
		CGFloat ey = cy;
		CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.40].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(ex - 4, ey - 4, 8, 8));
	}

	// --- 日出/日落时间 ---
	UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:11.0];
	if (f == nil) f = [UIFont systemFontOfSize:11.0];

	[[UIColor colorWithWhite:1.0 alpha:0.75] set];
	NSString *riseText = [self.sunrise length] > 0 ? self.sunrise : @"--:--";
	[riseText drawAtPoint:CGPointMake(padX - 2, cy + 4) withFont:f];

	NSString *setText = [self.sunset length] > 0 ? self.sunset : @"--:--";
	CGSize ss = [setText sizeWithFont:f];
	[setText drawAtPoint:CGPointMake(b.size.width - padX - ss.width + 2, cy + 4)
	            withFont:f];

	// 中间显示日照时长
	if (self.daylightMinutes > 0) {
		NSString *dur = [NSString stringWithFormat:@"日照 %ld小时%ld分",
			(long)(self.daylightMinutes / 60), (long)(self.daylightMinutes % 60)];
		UIFont *df = [UIFont fontWithName:@"HelveticaNeue" size:10.0];
		if (df == nil) df = [UIFont systemFontOfSize:10.0];
		CGSize ds = [dur sizeWithFont:df];
		[[UIColor colorWithWhite:1.0 alpha:0.55] set];
		[dur drawAtPoint:CGPointMake(cx - ds.width / 2.0, cy + 4) withFont:df];
	}
}

@end
