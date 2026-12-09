#import "TemperatureChartView.h"
#import "WeatherStyle.h"
#import "Settings.h"
#import <QuartzCore/QuartzCore.h>

@interface TemperatureChartView ()
@property (nonatomic, strong) NSArray *hours;
@property (nonatomic, strong) NSArray *days;
@property (nonatomic, strong) UIImage *cachedImage;
@property (nonatomic, assign) CGSize cachedSize;
@end

@implementation TemperatureChartView

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = [UIColor clearColor];
		self.opaque = NO;
		self.contentMode = UIViewContentModeRedraw;
		// 温度单位切换后缓存的位图上的数字会失效，需要重画。
		[[NSNotificationCenter defaultCenter] addObserver:self
		                                         selector:@selector(invalidateCache)
		                                             name:kSettingsDidChangeNotification
		                                           object:nil];
	}
	return self;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)setHourlyData:(NSArray *)hours {
	self.hours = hours;
	self.days = nil;
	[self invalidateCache];
}

- (void)setDailyData:(NSArray *)days {
	self.days = days;
	self.hours = nil;
	[self invalidateCache];
}

- (void)invalidateCache {
	self.cachedImage = nil;
	self.cachedSize = CGSizeZero;
	[self setNeedsDisplay];
}

- (void)layoutSubviews {
	[super layoutSubviews];
	// 尺寸变了才需要重画
	if (!CGSizeEqualToSize(self.cachedSize, self.bounds.size)) {
		self.cachedImage = nil;
		[self setNeedsDisplay];
	}
}

#pragma mark - 绘制入口

- (void)drawRect:(CGRect)rect {
	// 画一次，缓存各位图（A5 上逐帧重绘折线会明显掉帧）
	if (self.cachedImage != nil &&
	    CGSizeEqualToSize(self.cachedSize, self.bounds.size)) {
		[self.cachedImage drawInRect:self.bounds];
		return;
	}

	UIGraphicsBeginImageContextWithOptions(self.bounds.size, NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	if ([self.hours count] > 0) {
		[self drawHourlyInContext:ctx];
	} else if ([self.days count] > 0) {
		[self drawDailyInContext:ctx];
	}

	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();

	self.cachedImage = img;
	self.cachedSize = self.bounds.size;
	[img drawInRect:self.bounds];
}

#pragma mark - 逐时温度折线

- (void)drawHourlyInContext:(CGContextRef)ctx {
	CGRect b = self.bounds;
	NSInteger n = (NSInteger)[self.hours count];
	if (n < 2) return;

	const CGFloat padTop = 26.0;      // 给温度数字留空间
	const CGFloat padBottom = 34.0;   // 给时间轴 + 降水柱留空间
	const CGFloat padLeft = 8.0;
	const CGFloat padRight = 8.0;

	CGFloat plotW = b.size.width - padLeft - padRight;
	CGFloat plotH = b.size.height - padTop - padBottom;
	if (plotW <= 0 || plotH <= 0) return;

	// 温度范围：留 2 度余量，曲线不会贴边
	double tMin = 1e9, tMax = -1e9;
	for (WeatherHour *h in self.hours) {
		// 非有限值（NaN/inf）会让 span 变 NaN，整张图的 CGPoint 全废。
		if (!isfinite(h.temperature)) continue;
		if (h.temperature < tMin) tMin = h.temperature;
		if (h.temperature > tMax) tMax = h.temperature;
	}
	if (tMin > tMax) { tMin = 0; tMax = 1; }  // 全部无效值
	if (tMax - tMin < 1.0) { tMin -= 0.5; tMax += 0.5; }
	tMin -= 2.0; tMax += 2.0;
	double span = tMax - tMin;

	CGFloat stepX = plotW / (CGFloat)(n - 1);

	// 预先算好每个点坐标
	NSMutableArray *pts = [NSMutableArray arrayWithCapacity:n];
	for (NSInteger i = 0; i < n; i++) {
		WeatherHour *h = [self.hours objectAtIndex:i];
		CGFloat x = padLeft + stepX * i;
		double t = isfinite(h.temperature) ? h.temperature : (tMin + tMax) / 2.0;
		CGFloat y = padTop + plotH * (1.0 - (CGFloat)((t - tMin) / span));
		[pts addObject:[NSValue valueWithCGPoint:CGPointMake(x, y)]];
	}

	// --- 填充区域：曲线下方的淡色渐变 ---
	CGContextSaveGState(ctx);
	CGMutablePathRef fillPath = CGPathCreateMutable();
	CGPoint p0 = [[pts objectAtIndex:0] CGPointValue];
	CGPathMoveToPoint(fillPath, NULL, p0.x, padTop + plotH);
	CGPathAddLineToPoint(fillPath, NULL, p0.x, p0.y);
	for (NSInteger i = 1; i < n; i++) {
		CGPoint p = [[pts objectAtIndex:i] CGPointValue];
		CGPathAddLineToPoint(fillPath, NULL, p.x, p.y);
	}
	CGPoint pLast = [[pts objectAtIndex:n - 1] CGPointValue];
	CGPathAddLineToPoint(fillPath, NULL, pLast.x, padTop + plotH);
	CGPathCloseSubpath(fillPath);
	CGContextAddPath(ctx, fillPath);

	CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
	CGFloat comps[] = {
		1.0, 1.0, 1.0, 0.26,
		1.0, 1.0, 1.0, 0.02
	};
	CGGradientRef grad = CGGradientCreateWithColorComponents(cs, comps, NULL, 2);
	CGContextClip(ctx);
	CGContextDrawLinearGradient(ctx, grad,
		CGPointMake(0, padTop), CGPointMake(0, padTop + plotH), 0);
	CGGradientRelease(grad);
	CGColorSpaceRelease(cs);
	CGPathRelease(fillPath);
	CGContextRestoreGState(ctx);

	// --- 曲线本体：白色细线 ---
	CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.92].CGColor);
	CGContextSetLineWidth(ctx, 1.6);
	CGContextSetLineJoin(ctx, kCGLineJoinRound);
	CGContextSetLineCap(ctx, kCGLineCapRound);
	CGContextMoveToPoint(ctx, p0.x, p0.y);
	for (NSInteger i = 1; i < n; i++) {
		CGPoint p = [[pts objectAtIndex:i] CGPointValue];
		CGContextAddLineToPoint(ctx, p.x, p.y);
	}
	CGContextStrokePath(ctx);

	// --- 数据点：只在整点（每 3 个）画小圆，避免太密 ---
	for (NSInteger i = 0; i < n; i += 3) {
		CGPoint p = [[pts objectAtIndex:i] CGPointValue];
		CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.95].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(p.x - 2.0, p.y - 2.0, 4.0, 4.0));
	}

	// --- 温度数字 + 时间标签 ---
	UIFont *tempFont = [UIFont fontWithName:@"HelveticaNeue-Medium" size:11.0];
	if (tempFont == nil) tempFont = [UIFont systemFontOfSize:11.0];
	UIFont *timeFont = [UIFont fontWithName:@"HelveticaNeue" size:10.0];
	if (timeFont == nil) timeFont = [UIFont systemFontOfSize:10.0];

	for (NSInteger i = 0; i < n; i += 2) {
		WeatherHour *h = [self.hours objectAtIndex:i];
		CGPoint p = [[pts objectAtIndex:i] CGPointValue];

		NSString *ts = [[Settings shared] formatTemperature:
		                isfinite(h.temperature) ? h.temperature : 0];
		CGSize sz = [ts sizeWithFont:tempFont];
		CGFloat ty = p.y - sz.height - 4.0;
		if (ty < 2.0) ty = p.y + 4.0;   // 顶到边就放下方
		[[UIColor colorWithWhite:1.0 alpha:0.96] set];
		[ts drawAtPoint:CGPointMake(p.x - sz.width / 2.0, ty) withFont:tempFont];

		// 时间轴
		NSString *tl = (i == 0) ? @"现在" : h.timeLabel;
		CGSize tsz = [tl sizeWithFont:timeFont];
		[[UIColor colorWithWhite:1.0 alpha:0.70] set];
		[tl drawAtPoint:CGPointMake(p.x - tsz.width / 2.0, b.size.height - 20.0)
		       withFont:timeFont];
	}

	// --- 降水概率柱 ---
	if (self.showsPrecipitation) {
		const CGFloat barMaxH = 14.0;
		const CGFloat barBaseY = b.size.height - 24.0;
		for (NSInteger i = 0; i < n; i++) {
			WeatherHour *h = [self.hours objectAtIndex:i];
			if (h.precipChance < 20) continue;
			CGFloat bh = barMaxH * (MIN(100, h.precipChance) / 100.0);
			CGPoint p = [[pts objectAtIndex:i] CGPointValue];
			CGRect bar = CGRectMake(p.x - 2.5, barBaseY - bh, 5.0, bh);
			CGContextSetFillColorWithColor(ctx,
				[UIColor colorWithRed:0.48 green:0.78 blue:1.0 alpha:0.85].CGColor);
			CGContextFillRect(ctx, bar);
		}
	}

	// --- 底部基线 ---
	CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.14].CGColor);
	CGContextSetLineWidth(ctx, 0.5);
	CGContextMoveToPoint(ctx, padLeft, b.size.height - 22.0);
	CGContextAddLineToPoint(ctx, b.size.width - padRight, b.size.height - 22.0);
	CGContextStrokePath(ctx);
}

#pragma mark - 7 日双曲线

- (void)drawDailyInContext:(CGContextRef)ctx {
	CGRect b = self.bounds;
	NSInteger n = (NSInteger)[self.days count];
	if (n < 2) return;

	const CGFloat padTop = 22.0;
	const CGFloat padBottom = 30.0;
	const CGFloat padLeft = 10.0;
	const CGFloat padRight = 10.0;

	CGFloat plotW = b.size.width - padLeft - padRight;
	CGFloat plotH = b.size.height - padTop - padBottom;
	if (plotW <= 0 || plotH <= 0) return;

	double tMin = 1e9, tMax = -1e9;
	for (WeatherDay *d in self.days) {
		if (isfinite(d.tempMin) && d.tempMin < tMin) tMin = d.tempMin;
		if (isfinite(d.tempMax) && d.tempMax > tMax) tMax = d.tempMax;
	}
	if (tMin > tMax) { tMin = 0; tMax = 1; }
	if (tMax - tMin < 1.0) { tMin -= 1.0; tMax += 1.0; }
	tMin -= 1.5; tMax += 1.5;
	double span = tMax - tMin;

	// 两端留半格，点和文字不会贴边
	CGFloat usableW = plotW - 16.0;
	CGFloat stepX = usableW / (CGFloat)(n - 1);

	NSMutableArray *hiPts = [NSMutableArray array];
	NSMutableArray *loPts = [NSMutableArray array];
	for (NSInteger i = 0; i < n; i++) {
		WeatherDay *d = [self.days objectAtIndex:i];
		CGFloat x = padLeft + 8.0 + stepX * i;
		CGFloat yh = padTop + plotH * (1.0 - (CGFloat)((d.tempMax - tMin) / span));
		CGFloat yl = padTop + plotH * (1.0 - (CGFloat)((d.tempMin - tMin) / span));
		[hiPts addObject:[NSValue valueWithCGPoint:CGPointMake(x, yh)]];
		[loPts addObject:[NSValue valueWithCGPoint:CGPointMake(x, yl)]];
	}

	// --- 高温与低温之间的色带 ---
	CGContextSaveGState(ctx);
	CGMutablePathRef band = CGPathCreateMutable();
	CGPoint h0 = [[hiPts objectAtIndex:0] CGPointValue];
	CGPathMoveToPoint(band, NULL, h0.x, h0.y);
	for (NSInteger i = 1; i < n; i++) {
		CGPoint p = [[hiPts objectAtIndex:i] CGPointValue];
		CGPathAddLineToPoint(band, NULL, p.x, p.y);
	}
	for (NSInteger i = n - 1; i >= 0; i--) {
		CGPoint p = [[loPts objectAtIndex:i] CGPointValue];
		CGPathAddLineToPoint(band, NULL, p.x, p.y);
	}
	CGPathCloseSubpath(band);
	CGContextAddPath(ctx, band);
	CGContextSetFillColorWithColor(ctx,
		[UIColor colorWithRed:1.0 green:0.80 blue:0.45 alpha:0.16].CGColor);
	CGContextFillPath(ctx);
	CGPathRelease(band);
	CGContextRestoreGState(ctx);

	// --- 高温曲线（暖色）---
	CGContextSetStrokeColorWithColor(ctx,
		[UIColor colorWithRed:1.0 green:0.72 blue:0.36 alpha:0.95].CGColor);
	CGContextSetLineWidth(ctx, 1.8);
	CGContextSetLineJoin(ctx, kCGLineJoinRound);
	CGPoint q0 = [[hiPts objectAtIndex:0] CGPointValue];
	CGContextMoveToPoint(ctx, q0.x, q0.y);
	for (NSInteger i = 1; i < n; i++) {
		CGPoint p = [[hiPts objectAtIndex:i] CGPointValue];
		CGContextAddLineToPoint(ctx, p.x, p.y);
	}
	CGContextStrokePath(ctx);

	// --- 低温曲线（冷色）---
	CGContextSetStrokeColorWithColor(ctx,
		[UIColor colorWithRed:0.55 green:0.80 blue:1.0 alpha:0.95].CGColor);
	CGPoint r0 = [[loPts objectAtIndex:0] CGPointValue];
	CGContextMoveToPoint(ctx, r0.x, r0.y);
	for (NSInteger i = 1; i < n; i++) {
		CGPoint p = [[loPts objectAtIndex:i] CGPointValue];
		CGContextAddLineToPoint(ctx, p.x, p.y);
	}
	CGContextStrokePath(ctx);

	// --- 点与温度文字 ---
	UIFont *numFont = [UIFont fontWithName:@"HelveticaNeue-Medium" size:11.0];
	if (numFont == nil) numFont = [UIFont systemFontOfSize:11.0];
	UIFont *dayFont = [UIFont fontWithName:@"HelveticaNeue" size:10.0];
	if (dayFont == nil) dayFont = [UIFont systemFontOfSize:10.0];

	for (NSInteger i = 0; i < n; i++) {
		WeatherDay *d = [self.days objectAtIndex:i];
		CGPoint hp = [[hiPts objectAtIndex:i] CGPointValue];
		CGPoint lp = [[loPts objectAtIndex:i] CGPointValue];

		// 高温点
		CGContextSetFillColorWithColor(ctx,
			[UIColor colorWithRed:1.0 green:0.72 blue:0.36 alpha:1.0].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(hp.x - 2.2, hp.y - 2.2, 4.4, 4.4));
		// 低温点
		CGContextSetFillColorWithColor(ctx,
			[UIColor colorWithRed:0.55 green:0.80 blue:1.0 alpha:1.0].CGColor);
		CGContextFillEllipseInRect(ctx, CGRectMake(lp.x - 2.2, lp.y - 2.2, 4.4, 4.4));

		NSString *ht = [[Settings shared] formatTemperature:d.tempMax];
		CGSize hs = [ht sizeWithFont:numFont];
		[[UIColor colorWithRed:1.0 green:0.82 blue:0.50 alpha:0.98] set];
		[ht drawAtPoint:CGPointMake(hp.x - hs.width / 2.0, hp.y - hs.height - 3.0)
		       withFont:numFont];

		NSString *lt = [[Settings shared] formatTemperature:d.tempMin];
		CGSize ls = [lt sizeWithFont:numFont];
		[[UIColor colorWithRed:0.62 green:0.84 blue:1.0 alpha:0.98] set];
		[lt drawAtPoint:CGPointMake(lp.x - ls.width / 2.0, lp.y + 3.0) withFont:numFont];

		NSString *dl = d.dayLabel;
		CGSize ds = [dl sizeWithFont:dayFont];
		[[UIColor colorWithWhite:1.0 alpha:0.72] set];
		[dl drawAtPoint:CGPointMake(hp.x - ds.width / 2.0, b.size.height - 18.0)
		       withFont:dayFont];
	}
}

@end
