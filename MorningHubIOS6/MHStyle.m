#import "MHStyle.h"

#pragma mark - 取色

static NSMutableDictionary *gColorCache = nil;

UIColor *MHColorHexAlpha(NSUInteger rgb, CGFloat alpha)
{
	NSString *key = [NSString stringWithFormat:@"%06lx_%.3f", (unsigned long)rgb, (double)alpha];

	@synchronized ([MHStyle class]) {
		if (gColorCache == nil)
			gColorCache = [[NSMutableDictionary alloc] init];
		UIColor *cached = gColorCache[key];
		if (cached != nil)
			return cached;

		UIColor *c = [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
			green:((rgb >> 8) & 0xFF) / 255.0
			 blue:(rgb & 0xFF) / 255.0
			alpha:alpha];
		gColorCache[key] = c;
		return c;
	}
}

UIColor *MHColorHex(NSUInteger rgb)
{
	return MHColorHexAlpha(rgb, 1.0);
}

#pragma mark - 字体

// iOS 6 没有系统字重 API（UIFontWeight*），只能按 family name 取。
UIFont *MHFontRegular(CGFloat size)
{
	return [UIFont systemFontOfSize:size];
}

UIFont *MHFontMedium(CGFloat size)
{
	UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Medium" size:size];
	return f != nil ? f : [UIFont boldSystemFontOfSize:size];
}

UIFont *MHFontBold(CGFloat size)
{
	return [UIFont boldSystemFontOfSize:size];
}

UIFont *MHFontMonoBold(CGFloat size)
{
	UIFont *f = [UIFont fontWithName:@"Courier-Bold" size:size];
	return f != nil ? f : [UIFont boldSystemFontOfSize:size];
}

#pragma mark - MHStyle

@implementation MHStyle

static NSMutableDictionary *gImageCache = nil;

+ (NSMutableDictionary *)cache
{
	@synchronized ([MHStyle class]) {
		if (gImageCache == nil)
			gImageCache = [[NSMutableDictionary alloc] init];
		return gImageCache;
	}
}

+ (void)purgeImageCache
{
	@synchronized ([MHStyle class]) {
		[gImageCache removeAllObjects];
	}
}

+ (UIImage *)cachedImageForKey:(NSString *)key build:(UIImage *(^)(void))builder
{
	if (key == nil || builder == nil)
		return nil;

	NSMutableDictionary *cache = [self cache];
	@synchronized ([MHStyle class]) {
		UIImage *hit = cache[key];
		if (hit != nil)
			return hit;
	}
	// 在锁外绘制：绘制可能较慢，不能阻塞其它线程取已有缓存。
	UIImage *image = builder();
	if (image != nil) {
		@synchronized ([MHStyle class]) {
			// 512MB 设备防无限膨胀：进度条与动态高度卡片上限 128 张，超限清缓存重建热图元。
			if ([cache count] >= 128)
				[cache removeAllObjects];
			cache[key] = image;
		}
	}
	return image;
}

+ (UIImage *)cardImageWithSize:(CGSize)size
                        radius:(CGFloat)radius
                        topColor:(UIColor *)topColor
                     bottomColor:(UIColor *)bottomColor
                         border:(UIColor *)border
                   borderWidth:(CGFloat)borderWidth
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"card_%.0fx%.0f_r%.0f_%@_%@_%@_%.1f",
		size.width, size.height, radius,
		[topColor description], [bottomColor description],
		[border description], borderWidth];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();

		CGRect rect = CGRectMake(0, 0, size.width, size.height);

		// 先画描边（整条路径），再画填充——顺序反过来描边外半侧会被裁掉。
		if (border != nil && borderWidth > 0) {
			UIBezierPath *strokePath = (radius > 0) ?
				[UIBezierPath bezierPathWithRoundedRect:
					CGRectInset(rect, borderWidth / 2.0, borderWidth / 2.0)
					cornerRadius:radius] :
				[UIBezierPath bezierPathWithRect:
					CGRectInset(rect, borderWidth / 2.0, borderWidth / 2.0)];
			[border setStroke];
			strokePath.lineWidth = borderWidth;
			[strokePath stroke];
		}

		UIBezierPath *path = (radius > 0) ?
			[UIBezierPath bezierPathWithRoundedRect:
				CGRectInset(rect, borderWidth, borderWidth)
				cornerRadius:MAX(0, radius - borderWidth)] :
			[UIBezierPath bezierPathWithRect:rect];

		[path addClip];

		// 垂直渐变
		if (topColor != nil && bottomColor != nil) {
			CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
			NSArray *colors = @[(id)[topColor CGColor], (id)[bottomColor CGColor]];
			CGGradientRef gradient = CGGradientCreateWithColors(space,
				(__bridge CFArrayRef)colors, NULL);
			CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, 0),
				CGPointMake(0, size.height), 0);
			CGGradientRelease(gradient);
			CGColorSpaceRelease(space);
		} else {
			UIColor *solid = topColor ?: bottomColor;
			if (solid != nil) {
				[solid setFill];
				UIRectFill(rect);
			}
		}

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)roundedImageWithSize:(CGSize)size
                           radius:(CGFloat)radius
                             fill:(UIColor *)fill
                           border:(UIColor *)border
                      borderWidth:(CGFloat)borderWidth
{
	return [self cardImageWithSize:size radius:radius
		topColor:fill bottomColor:fill
		border:border borderWidth:borderWidth];
}

+ (UIImage *)circleButtonImageWithSize:(CGFloat)diameter
                             topColor:(UIColor *)topColor
                          bottomColor:(UIColor *)bottomColor
{
	if (diameter <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"circle_%.0f_%@_%@",
		diameter, [topColor description], [bottomColor description]];

	return [self cachedImageForKey:key build:^UIImage *{
		CGSize size = CGSizeMake(diameter, diameter);
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();

		UIBezierPath *path = [UIBezierPath bezierPathWithOvalInRect:
			CGRectMake(0, 0, diameter, diameter)];
		[path addClip];

		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)[(topColor ?: MHColorBlueLight) CGColor],
			(id)[(bottomColor ?: MHColorBlueDark) CGColor]];
		CGGradientRef gradient = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)colors, NULL);
		CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, 0),
			CGPointMake(0, diameter), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)progressTrackWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"track_%.0fx%.0f_%@",
		size.width, size.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGRect rect = CGRectMake(0, 0, size.width, size.height);
		UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect
			cornerRadius:size.height / 2.0];
		[(color ?: MHColorBorderDark) setFill];
		[path fill];
		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)progressFillWithSize:(CGSize)size
                         fraction:(CGFloat)fraction
                            color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;
	if (fraction <= 0)
		return nil;
	if (fraction > 1)
		fraction = 1;

	// 宽度量化到 0.5pt：既保证视觉平滑，又让缓存命中率高（不会每次都新建 key）。
	CGFloat w = floor(size.width * fraction * 2.0) / 2.0;
	if (w < size.height)   // 太窄时画不出圆角，退化为方块
		w = size.height;
	if (w > size.width)
		w = size.width;

	CGSize drawSize = CGSizeMake(w, size.height);
	NSString *key = [NSString stringWithFormat:@"fill_%.1fx%.0f_%@",
		drawSize.width, drawSize.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(drawSize, NO, 0);
		CGRect rect = CGRectMake(0, 0, drawSize.width, drawSize.height);
		UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect
			cornerRadius:drawSize.height / 2.0];
		[(color ?: MHColorGreen) setFill];
		[path fill];
		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

#pragma mark - 导航栏

+ (UIImage *)navigationBarBackground
{
	return [self cachedImageForKey:@"navbar" build:^UIImage *{
		// 高度固定 44pt + 1pt 底线，宽度用 1pt 让系统横向平铺（不会拉伸变形）。
		CGSize size = CGSizeMake(1, 45);
		UIGraphicsBeginImageContextWithOptions(size, YES, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();

		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)[MHColorNavTop CGColor], (id)[MHColorNavBottom CGColor]];
		CGGradientRef gradient = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)colors, NULL);
		CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, 0),
			CGPointMake(0, 44), 0);
		CGGradientRelease(gradient);
		CGColorSpaceRelease(space);

		// 底部 1px 暗线
		CGContextSetFillColorWithColor(ctx, [MHColorHex(0x0B0E13) CGColor]);
		CGContextFillRect(ctx, CGRectMake(0, 44, 1, 1));

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

#pragma mark - 全 App 暗黑统一图元

+ (UIImage *)darkCardImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorCardDark bottomColor:MHColorCardDark
		border:MHColorBorderDark borderWidth:1];
}

+ (UIImage *)darkQuoteImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorQuoteDark bottomColor:MHColorQuoteDark
		border:nil borderWidth:0];
}

+ (UIImage *)darkButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
                              border:(UIColor *)border
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorCardDark bottomColor:MHColorHex(0x171D26)
		border:(border ?: MHColorBorderStrong) borderWidth:1];
}

+ (UIImage *)blueButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorBlue bottomColor:MHColorBlueDark
		border:nil borderWidth:0];
}

+ (UIImage *)panelButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorBluePanel bottomColor:MHColorHex(0x18304F)
		border:MHColorBluePanelEdge borderWidth:1];
}

+ (void)applyDarkThemeToTableView:(UITableView *)tableView grouped:(BOOL)grouped
{
	if (tableView == nil)
		return;

	tableView.opaque = YES;
	tableView.backgroundColor = MHColorPageDark;
	tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;

	// iOS 6 的分组表在分组之间会画一条浅灰条纹（默认是接近白的分隔带），
	// 只有把 backgroundView 换成深色块才能彻底压掉，否则整页会露出白条。
	if (grouped) {
		UIView *bg = [[UIView alloc] initWithFrame:tableView.bounds];
		bg.opaque = YES;
		bg.backgroundColor = MHColorPageDark;
		bg.autoresizingMask = UIViewAutoresizingFlexibleWidth |
			UIViewAutoresizingFlexibleHeight;
		tableView.backgroundView = bg;
	}
}

+ (void)applyDarkThemeToCell:(UITableViewCell *)cell
{
	if (cell == nil)
		return;

	cell.opaque = YES;
	cell.backgroundColor = MHColorCardDark;
	cell.contentView.opaque = YES;
	cell.contentView.backgroundColor = MHColorCardDark;

	// **关键**：textLabel / detailTextLabel 在 iOS 6 上默认 opaque = YES 但背景色是
	// 系统给的近黑色，不是 clearColor。只改 cell 底色不改它俩，文字背后就会浮出
	// 一块比 cell 更深的矩形（往期早报页真机截图上的那种「暗色文字块」）。
	// 必须显式把它们的底色也刷成与 cell 完全一致的 #1B212C。
	cell.textLabel.opaque = YES;
	cell.textLabel.backgroundColor = MHColorCardDark;
	cell.textLabel.textColor = MHColorTextTitle;

	cell.detailTextLabel.opaque = YES;
	cell.detailTextLabel.backgroundColor = MHColorCardDark;
	cell.detailTextLabel.textColor = MHColorTextMuted;

	// 选中态：深一档的 #242D3C，不是系统默认的蓝。
	// frame 给一个名义尺寸 + 双向 flexible：cell.bounds 在 init 阶段还是零，
	// 直接用 bounds 会建出一个 0x0 的选中层，点下去看不出高亮。
	UIView *sel = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 320, 44)];
	sel.opaque = YES;
	sel.backgroundColor = MHColorCardSelected;
	sel.autoresizingMask = UIViewAutoresizingFlexibleWidth |
		UIViewAutoresizingFlexibleHeight;
	cell.selectedBackgroundView = sel;
}

#pragma mark - 列表右箭头（替代系统默认的黑箭头）

+ (UIImage *)disclosureArrowImageWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"arrow_%.1fx%.1f_%@",
		size.width, size.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		UIColor *t = color ?: MHColorHex(0x64748B);

		// 一个「>」形状：两段等长线段，圆头圆角。
		// 系统默认的 UIAccessoryDisclosureIndicator 在深色 cell 上是近黑色，
		// 几乎看不见——必须自己画。
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetLineWidth(ctx, 2.0);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextSetLineJoin(ctx, kCGLineJoinRound);

		CGFloat w = size.width, h = size.height;
		CGFloat x0 = w * 0.28;
		CGFloat x1 = w * 0.72;
		CGContextMoveToPoint(ctx, x0, h * 0.20);
		CGContextAddLineToPoint(ctx, x1, h * 0.50);
		CGContextAddLineToPoint(ctx, x0, h * 0.80);
		CGContextStrokePath(ctx);

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

#pragma mark - 导航栏按钮

+ (UIImage *)navButtonImageWithSize:(CGSize)size pressed:(BOOL)pressed
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"navbtn_%.0fx%.0f_%d",
		size.width, size.height, (int)pressed];

	return [self cachedImageForKey:key build:^UIImage *{
		// 深岩灰：上浅下深一档，按压再压暗，保证在深色导航栏上能看出层次，
		// 又不像系统默认 tint 那样是刺眼的亮天蓝。
		UIColor *top = pressed ? MHColorHex(0x1D2634) : MHColorNavButtonEdge;
		UIColor *bottom = pressed ? MHColorHex(0x151C26) : MHColorNavButton;

		return [MHStyle cardImageWithSize:size radius:7
			topColor:top bottomColor:bottom
			border:MHColorHex(0x3D4A5C) borderWidth:1];
	}];
}

+ (void)applyDarkStyleToNavigationBar:(UINavigationBar *)bar
{
	if (bar == nil)
		return;

	bar.barStyle = UIBarStyleBlack;

	// iOS 5+ 才有 setBackgroundImage:forBarMetrics:
	if ([bar respondsToSelector:@selector(setBackgroundImage:forBarMetrics:)])
		[bar setBackgroundImage:[self navigationBarBackground]
			forBarMetrics:UIBarMetricsDefault];

	bar.tintColor = MHColorNavButton;

	// 标题字色：iOS 6 用 setTitleTextAttributes:
	if ([bar respondsToSelector:@selector(setTitleTextAttributes:)]) {
		[bar setTitleTextAttributes:@{
			UITextAttributeTextColor: MHColorTextPrimaryDark,
			UITextAttributeTextShadowColor: [UIColor clearColor],
			UITextAttributeFont: MHFontBold(17.0)
		}];
	}
}

#pragma mark - Tab 图标

// 统一在 30x30 画布内画 22x22 图形，居中；selected 用高亮色，否则灰。
// 放在 @implementation 内部调用私有缓存方法，避免 C 函数里访问类私有接口。
static UIImage *MHTabIconInternal(NSString *key, BOOL selected,
	UIColor *tint, void (^draw)(CGContextRef ctx, CGRect box, UIColor *tint))
{
	NSString *cacheKey = [NSString stringWithFormat:@"tab_%@_%d", key, (int)selected];

	return [MHStyle cachedImageForKey:cacheKey build:^UIImage *{
		CGSize size = CGSizeMake(30, 30);
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();

		CGFloat inset = 4.0;
		CGRect box = CGRectMake(inset, inset, size.width - inset * 2, size.height - inset * 2);

		draw(ctx, box, tint);

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)tabIconBriefingSelected:(BOOL)selected
{
	// 报纸：外框 + 三行横线 + 左上小标题块
	UIColor *tint = selected ? MHColorAccent : MHColorHex(0x7C8798);
	return MHTabIconInternal(@"briefing", selected, tint, ^(CGContextRef ctx, CGRect box, UIColor *t) {
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetLineWidth(ctx, 1.6);
		CGContextStrokeRect(ctx, CGRectInset(box, 0.8, 2.5));

		CGContextSetFillColorWithColor(ctx, [t CGColor]);
		// 标题块
		CGContextFillRect(ctx, CGRectMake(CGRectGetMinX(box) + 3.5,
			CGRectGetMinY(box) + 6.0, 9.0, 3.0));
		// 三行正文
		for (int i = 0; i < 3; i++) {
			CGFloat y = CGRectGetMinY(box) + 12.0 + i * 3.4;
			CGContextFillRect(ctx, CGRectMake(CGRectGetMinX(box) + 3.5, y,
				CGRectGetWidth(box) - 7.0, 1.4));
		}
	});
}

+ (UIImage *)tabIconNewsSelected:(BOOL)selected
{
	// 资讯列表：一叠文档（两张错开的纸 + 左侧分类竖条 + 三行正文）
	UIColor *tint = selected ? MHColorAccent : MHColorHex(0x7C8798);
	return MHTabIconInternal(@"news", selected, tint, ^(CGContextRef ctx, CGRect box, UIColor *t) {
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetLineWidth(ctx, 1.6);

		// 后面那张纸（右上角错开，暗示「一叠」）
		CGContextStrokeRect(ctx, CGRectMake(CGRectGetMinX(box) + 3.5,
			CGRectGetMinY(box) + 0.8, CGRectGetWidth(box) - 3.5,
			CGRectGetHeight(box) - 4.0));

		// 前面那张纸：用底色擦出一条缝，再描边，避免两框相交看起来像乱码
		CGContextSetFillColorWithColor(ctx, [[UIColor clearColor] CGColor]);
		CGContextStrokeRect(ctx, CGRectMake(CGRectGetMinX(box) + 0.8,
			CGRectGetMinY(box) + 3.2, CGRectGetWidth(box) - 6.5,
			CGRectGetHeight(box) - 4.0));

		// 左侧分类竖条
		CGContextSetFillColorWithColor(ctx, [t CGColor]);
		CGContextFillRect(ctx, CGRectMake(CGRectGetMinX(box) + 3.0,
			CGRectGetMinY(box) + 6.2, 1.6, CGRectGetHeight(box) - 9.0));

		// 三行正文
		for (int i = 0; i < 3; i++) {
			CGFloat y = CGRectGetMinY(box) + 6.2 + i * 3.4;
			CGFloat w = (i == 2) ? (CGRectGetWidth(box) - 12.0) : (CGRectGetWidth(box) - 8.0);
			CGContextFillRect(ctx, CGRectMake(CGRectGetMinX(box) + 6.2, y, w, 1.4));
		}
	});
}

+ (UIImage *)tabIconAlarmSelected:(BOOL)selected
{
	// 闹钟表盘：圆 + 两根指针 + 顶部双铃
	UIColor *tint = selected ? MHColorAccent : MHColorHex(0x7C8798);
	return MHTabIconInternal(@"alarm", selected, tint, ^(CGContextRef ctx, CGRect box, UIColor *t) {
		CGFloat cx = CGRectGetMidX(box);
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetLineWidth(ctx, 1.6);

		CGFloat r = CGRectGetWidth(box) / 2.0 - 2.0;
		CGFloat cy = CGRectGetMidY(box) + 1.5;
		CGContextStrokeEllipseInRect(ctx, CGRectMake(cx - r, cy - r, r * 2, r * 2));

		// 双铃（顶部两个小斜线）
		CGContextSetLineWidth(ctx, 1.8);
		CGContextMoveToPoint(ctx, cx - r * 0.72, cy - r * 0.86);
		CGContextAddLineToPoint(ctx, cx - r * 0.38, cy - r * 1.18);
		CGContextMoveToPoint(ctx, cx + r * 0.72, cy - r * 0.86);
		CGContextAddLineToPoint(ctx, cx + r * 0.38, cy - r * 1.18);
		CGContextStrokePath(ctx);

		// 指针：时针向上、分针向右
		CGContextSetLineWidth(ctx, 1.6);
		CGContextMoveToPoint(ctx, cx, cy);
		CGContextAddLineToPoint(ctx, cx, cy - r * 0.55);
		CGContextMoveToPoint(ctx, cx, cy);
		CGContextAddLineToPoint(ctx, cx + r * 0.42, cy);
		CGContextStrokePath(ctx);
	});
}

+ (UIImage *)tabIconMonitorSelected:(BOOL)selected
{
	// 脉搏仪表：折线心电图 + 右侧刻度点
	UIColor *tint = selected ? MHColorAccent : MHColorHex(0x7C8798);
	return MHTabIconInternal(@"monitor", selected, tint, ^(CGContextRef ctx, CGRect box, UIColor *t) {
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetLineWidth(ctx, 1.8);
		CGContextSetLineJoin(ctx, kCGLineJoinRound);

		CGFloat minX = CGRectGetMinX(box);
		CGFloat maxX = CGRectGetMaxX(box);
		CGFloat cy = CGRectGetMidY(box);
		CGFloat amp = CGRectGetHeight(box) * 0.34;

		CGContextMoveToPoint(ctx, minX, cy);
		CGContextAddLineToPoint(ctx, minX + (maxX - minX) * 0.26, cy);
		CGContextAddLineToPoint(ctx, minX + (maxX - minX) * 0.38, cy - amp);
		CGContextAddLineToPoint(ctx, minX + (maxX - minX) * 0.52, cy + amp);
		CGContextAddLineToPoint(ctx, minX + (maxX - minX) * 0.64, cy);
		CGContextAddLineToPoint(ctx, maxX, cy);
		CGContextStrokePath(ctx);
	});
}

#pragma mark - 播放 / 暂停图标

+ (UIImage *)playIconWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"play_%.1fx%.1f_%@",
		size.width, size.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		[(color ?: [UIColor whiteColor]) setFill];

		CGFloat w = size.width, h = size.height;
		CGContextMoveToPoint(ctx, w * 0.24, h * 0.10);
		CGContextAddLineToPoint(ctx, w * 0.84, h * 0.50);
		CGContextAddLineToPoint(ctx, w * 0.24, h * 0.90);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)pauseIconWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"pause_%.1fx%.1f_%@",
		size.width, size.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		[(color ?: [UIColor whiteColor]) setFill];

		CGFloat w = size.width, h = size.height;
		CGFloat barW = w * 0.26;
		CGFloat gap = w * 0.18;
		CGFloat x0 = (w - barW * 2 - gap) / 2.0;
		CGContextFillRect(ctx, CGRectMake(x0, h * 0.10, barW, h * 0.80));
		CGContextFillRect(ctx, CGRectMake(x0 + barW + gap, h * 0.10, barW, h * 0.80));

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

+ (UIImage *)refreshIconWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"refresh_%.1fx%.1f_%@",
		size.width, size.height, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		UIColor *t = color ?: [UIColor whiteColor];
		CGContextSetStrokeColorWithColor(ctx, [t CGColor]);
		CGContextSetFillColorWithColor(ctx, [t CGColor]);

		CGFloat w = size.width, h = size.height;
		CGFloat cx = w / 2.0, cy = h / 2.0;
		CGFloat r = MIN(w, h) / 2.0 - 1.0;

		// 3/4 圆弧（从 -60° 逆时针画到 200°），留出右上角的缺口给箭头。
		CGContextSetLineWidth(ctx, 1.9);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextAddArc(ctx, cx, cy, r, -M_PI / 3.0, M_PI * 1.15, 0);
		CGContextStrokePath(ctx);

		// 箭头：在弧线起点处画一个实心三角，指向顺时针方向。
		CGFloat ax = cx + r * cos(-M_PI / 3.0);
		CGFloat ay = cy + r * sin(-M_PI / 3.0);
		CGFloat s = MAX(2.6, r * 0.42);
		CGContextMoveToPoint(ctx, ax, ay - s * 0.15);
		CGContextAddLineToPoint(ctx, ax - s * 0.05, ay + s * 1.05);
		CGContextAddLineToPoint(ctx, ax + s * 0.95, ay + s * 0.55);
		CGContextClosePath(ctx);
		CGContextFillPath(ctx);

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

#pragma mark - 语义色

+ (UIColor *)categoryColor:(NSString *)category
{
	NSString *c = [category lowercaseString];

	// 大模型 / AI
	if ([c rangeOfString:@"ai"].location != NSNotFound ||
		[c rangeOfString:@"模型"].location != NSNotFound ||
		[c rangeOfString:@"大模型"].location != NSNotFound)
		return MHColorCatModel;

	// 数码 / 芯片 / 硬件
	if ([c rangeOfString:@"数码"].location != NSNotFound ||
		[c rangeOfString:@"芯片"].location != NSNotFound ||
		[c rangeOfString:@"硬件"].location != NSNotFound ||
		[c rangeOfString:@"开发"].location != NSNotFound)
		return MHColorCatDevice;

	// 工程 / 开源 / 科学
	if ([c rangeOfString:@"工程"].location != NSNotFound ||
		[c rangeOfString:@"开源"].location != NSNotFound ||
		[c rangeOfString:@"科学"].location != NSNotFound ||
		[c rangeOfString:@"安全"].location != NSNotFound)
		return MHColorCatEngineer;

	// 行业 / 产业 / 商业
	if ([c rangeOfString:@"行业"].location != NSNotFound ||
		[c rangeOfString:@"产业"].location != NSNotFound ||
		[c rangeOfString:@"商业"].location != NSNotFound ||
		[c rangeOfString:@"融资"].location != NSNotFound)
		return MHColorCatIndustry;

	return MHColorHex(0x64748B);
}

+ (UIColor *)levelColorForPercent:(double)percent
{
	if (percent >= 90)
		return MHColorRed;
	if (percent >= 75)
		return MHColorOrange;
	return MHColorGreen;
}

+ (UIColor *)levelColorForLevelName:(NSString *)level
{
	if ([level isEqualToString:@"critical"])
		return MHColorRed;
	if ([level isEqualToString:@"warn"])
		return MHColorOrange;
	if ([level isEqualToString:@"ok"])
		return MHColorGreen;
	return MHColorHex(0x64748B);
}

@end
