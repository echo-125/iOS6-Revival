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
		// iOS 6 原生导航栏：顶部亮蓝灰 → 底部深蓝灰的细渐变 + 1px 深色底线，
		// 与系统「设置 / 时钟 / 邮件」的观感一致。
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

		// 顶部 1px 高光（原生 nav bar 的玻璃反光感）
		CGContextSetFillColorWithColor(ctx,
			[MHColorHexAlpha(0xFFFFFF, 0.18) CGColor]);
		CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
		// 底部 1px 暗线
		CGContextSetFillColorWithColor(ctx, [MHColorHex(0x2E3F57) CGColor]);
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
		topColor:MHColorCardDark bottomColor:MHColorHex(0xF7F7F9)
		border:(border ?: MHColorBorderStrong) borderWidth:1];
}

+ (UIImage *)blueButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorHex(0x4DA2FF) bottomColor:MHColorHex(0x0072EC)
		border:MHColorHex(0x0055CC) borderWidth:1];
}

+ (UIImage *)panelButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
{
	return [self cardImageWithSize:size radius:radius
		topColor:MHColorHex(0xF0F6FE) bottomColor:MHColorHex(0xE3EEFC)
		border:MHColorBluePanelEdge borderWidth:1];
}

+ (void)applyDarkThemeToTableView:(UITableView *)tableView grouped:(BOOL)grouped
{
	if (tableView == nil)
		return;

	// 原生浅色：分组表直接交给 UIKit 画（浅灰底 + 系统分隔线 + 分组条纹），
	// 不换 backgroundView、不改 separatorStyle —— 这是「最像系统 App」的做法，
	// 也省掉了自定义分割线在 A5 上的绘制开销。
	tableView.opaque = YES;
	tableView.backgroundColor = grouped ? MHColorPageDark : MHColorCardDark;
	tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
	tableView.separatorColor = MHColorBorderDark;
	tableView.indicatorStyle = UIScrollViewIndicatorStyleBlack;
}

+ (void)applyDarkThemeToCell:(UITableViewCell *)cell
{
	if (cell == nil)
		return;

	// 原生 iOS 6 列表行：纯白底 + 系统黑字/灰副标 + 系统选中高亮。
	// 不再覆盖 selectedBackgroundView，也不自定义分割线 —— 全部交给 UIKit。
	cell.opaque = YES;
	cell.backgroundColor = MHColorCardDark;
	// v1.2.2：contentView 设为透明，让分组卡背景(backgroundView，纯白)统一透出，
	// 消除 contentView 纯白与右侧 accessory 区(#F7F7F7)之间可能出现的竖向接缝。
	cell.contentView.opaque = NO;
	cell.contentView.backgroundColor = [UIColor clearColor];

	cell.textLabel.opaque = YES;
	cell.textLabel.backgroundColor = MHColorCardDark;
	cell.textLabel.textColor = MHColorTextTitle;

	cell.detailTextLabel.opaque = YES;
	cell.detailTextLabel.backgroundColor = MHColorCardDark;
	cell.detailTextLabel.textColor = MHColorTextMuted;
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
		UIColor *t = color ?: MHColorHex(0xC0C3CB);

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
		// iOS 6 原生 UIBarButtonItem 观感：上亮下暗的蓝灰渐变 + 深色细边，
		// 按压态整体压暗一档。
		UIColor *top = pressed ? MHColorHex(0x3A4E6B) : MHColorNavButtonEdge;
		UIColor *bottom = pressed ? MHColorHex(0x2C3D55) : MHColorNavButton;

		return [MHStyle cardImageWithSize:size radius:5
			topColor:top bottomColor:bottom
			border:MHColorHex(0x2E3F57) borderWidth:1];
	}];
}

+ (void)applyDarkStyleToNavigationBar:(UINavigationBar *)bar
{
	if (bar == nil)
		return;

	// iOS 6 原生蓝灰导航栏：barStyle=Default（黑字状态栏，浅色页面标配）。
	bar.barStyle = UIBarStyleDefault;
	bar.tintColor = MHColorNavButton;

	// iOS 5+ 才有 setBackgroundImage:forBarMetrics:
	if ([bar respondsToSelector:@selector(setBackgroundImage:forBarMetrics:)])
		[bar setBackgroundImage:[self navigationBarBackground]
			forBarMetrics:UIBarMetricsDefault];

	// 标题：白色粗体 + 轻微下投影（与系统 App 完全一致）。
	if ([bar respondsToSelector:@selector(setTitleTextAttributes:)]) {
		[bar setTitleTextAttributes:@{
			UITextAttributeTextColor: [UIColor whiteColor],
			UITextAttributeTextShadowColor: MHColorHexAlpha(0x000000, 0.55),
			UITextAttributeTextShadowOffset: [NSValue valueWithCGSize:CGSizeMake(0, -1)],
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
	UIColor *tint = selected ? MHColorTabSelected : MHColorHex(0x9A9A9A);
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
	UIColor *tint = selected ? MHColorTabSelected : MHColorHex(0x9A9A9A);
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
	UIColor *tint = selected ? MHColorTabSelected : MHColorHex(0x9A9A9A);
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
	UIColor *tint = selected ? MHColorTabSelected : MHColorHex(0x9A9A9A);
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

	return MHColorHex(0x666E78);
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
	return MHColorHex(0x666E78);
}


#pragma mark - v1.2 原生打磨图元

// 双三角「上一首 / 下一首」。iOS 6 音乐 App 是「◀◀ / ▶▶」两个实心三角并排。
// 不用 transform 翻转：翻转后的抗锯齿边缘在 A5 上会发虚，直接按方向画。
+ (UIImage *)skipIconWithSize:(CGSize)size next:(BOOL)next color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"skip_%.1fx%.1f_%d_%@",
		size.width, size.height, (int)next, [color description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		[(color ?: MHColorTextBody) setFill];

		CGFloat w = size.width, h = size.height;
		CGFloat triW = w * 0.42;
		CGFloat gap = w * 0.04;
		CGFloat total = triW * 2 + gap;
		CGFloat x0 = (w - total) / 2.0;
		CGFloat top = h * 0.12, bot = h * 0.88, mid = h * 0.50;

		for (int i = 0; i < 2; i++) {
			CGFloat x = x0 + i * (triW + gap);
			if (next) {
				CGContextMoveToPoint(ctx, x, top);
				CGContextAddLineToPoint(ctx, x + triW, mid);
				CGContextAddLineToPoint(ctx, x, bot);
			} else {
				CGContextMoveToPoint(ctx, x + triW, top);
				CGContextAddLineToPoint(ctx, x, mid);
				CGContextAddLineToPoint(ctx, x + triW, bot);
			}
			CGContextClosePath(ctx);
			CGContextFillPath(ctx);
		}

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

// 高光立体圆钮（播放 / 暂停主钮）。iOS 6 音乐 App 的播放钮：
// 外圈暗描边 → 蓝渐变主体 → 上半部一层半透明白色椭圆高光。全部烘焙成静态图。
+ (UIImage *)glossyCircleButtonImageWithSize:(CGFloat)diameter
{
	if (diameter <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"glossy_%.1f", diameter];
	return [self cachedImageForKey:key build:^UIImage *{
		CGSize size = CGSizeMake(diameter, diameter);
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();

		CGRect rect = CGRectMake(0.5, 0.5, diameter - 1.0, diameter - 1.0);
		UIBezierPath *oval = [UIBezierPath bezierPathWithOvalInRect:rect];
		[oval addClip];

		// 主体渐变：上亮下深的系统蓝
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)[MHColorHex(0x6FB6FF) CGColor],
			(id)[MHColorHex(0x2E8BFF) CGColor],
			(id)[MHColorHex(0x0A66E0) CGColor]];
		CGFloat locs[3] = { 0.0, 0.52, 1.0 };
		CGGradientRef gradient = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)colors, locs);
		CGContextDrawLinearGradient(ctx, gradient, CGPointMake(0, 0),
			CGPointMake(0, diameter), 0);
		CGGradientRelease(gradient);

		// 上半部高光：白色椭圆，上实下透
		CGContextSaveGState(ctx);
		UIBezierPath *gloss = [UIBezierPath bezierPathWithOvalInRect:
			CGRectMake(diameter * 0.12, diameter * 0.06,
				diameter * 0.76, diameter * 0.46)];
		[gloss addClip];
		NSArray *gcolors = @[(id)[MHColorHexAlpha(0xFFFFFF, 0.55) CGColor],
			(id)[MHColorHexAlpha(0xFFFFFF, 0.02) CGColor]];
		CGGradientRef gg = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)gcolors, NULL);
		CGContextDrawLinearGradient(ctx, gg, CGPointMake(0, 0),
			CGPointMake(0, diameter * 0.52), 0);
		CGGradientRelease(gg);
		CGContextRestoreGState(ctx);
		CGColorSpaceRelease(space);

		// 外圈 1px 深蓝描边
		[oval setLineWidth:1.0];
		[[MHColorHex(0x0A4FB8) colorWithAlphaComponent:0.9] setStroke];
		[oval stroke];

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

// 小组件边框图：1px 描边 + 可选上下微渐变。用于星期胶囊 / 倍速按钮。
+ (UIImage *)chipImageWithSize:(CGSize)size
                        radius:(CGFloat)radius
                       topFill:(UIColor *)topFill
                    bottomFill:(UIColor *)bottomFill
                         edge:(UIColor *)edge
{
	if (size.width <= 0 || size.height <= 0)
		return nil;

	NSString *key = [NSString stringWithFormat:@"chip_%.0fx%.0f_r%.0f_%@_%@_%@",
		size.width, size.height, radius,
		[topFill description], [bottomFill description], [edge description]];

	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		CGRect rect = CGRectMake(0, 0, size.width, size.height);
		UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:
			CGRectInset(rect, 0.5, 0.5) cornerRadius:radius];
		[path addClip];

		if (topFill != nil && bottomFill != nil && ![topFill isEqual:bottomFill]) {
			CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
			NSArray *colors = @[(id)[topFill CGColor], (id)[bottomFill CGColor]];
			CGGradientRef g = CGGradientCreateWithColors(space,
				(__bridge CFArrayRef)colors, NULL);
			CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0),
				CGPointMake(0, size.height), 0);
			CGGradientRelease(g);
			CGColorSpaceRelease(space);
		} else {
			UIColor *solid = topFill ?: bottomFill;
			if (solid != nil) {
				[solid setFill];
				UIRectFill(rect);
			}
		}

		if (edge != nil) {
			UIBezierPath *stroke = [UIBezierPath bezierPathWithRoundedRect:
				CGRectInset(rect, 0.5, 0.5) cornerRadius:radius];
			stroke.lineWidth = 1.0;
			[edge setStroke];
			[stroke stroke];
		}

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		// v1.2.2：返回可拉伸图。星期胶囊在 -layoutSubviews 里按分组卡实际宽度(约 300pt)
		// 重排成 ~36pt 宽，原按 320pt 烘焙的图需靠 capInsets 自适应，圆角/描边才不糊。
		CGFloat cap = MIN(radius, floor(MIN(size.width, size.height) / 2.0) - 1.0);
		if (cap < 0) cap = 0;
		return [image resizableImageWithCapInsets:
			UIEdgeInsetsMake(cap, cap, cap, cap)];
	}];
}

// iOS 6 分类标签：浅色半透明底 + 彩色 1px 边（不再用纯平实色胶囊）。
+ (UIImage *)categoryTagImageWithSize:(CGSize)size color:(UIColor *)color
{
	if (size.width <= 0 || size.height <= 0)
		return nil;
	UIColor *c = color ?: MHColorAccent;

	NSString *key = [NSString stringWithFormat:@"cattag_%.0fx%.0f_%@",
		size.width, size.height, [c description]];
	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGRect rect = CGRectMake(0, 0, size.width, size.height);
		UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:
			CGRectInset(rect, 0.5, 0.5) cornerRadius:size.height / 2.0];
		[path addClip];

		// 浅底：类别色 12% 叠在白上（opaque 烘焙，不依赖运行时透明度合成）
		CGFloat r = 0, g = 0, b = 0, a = 0;
		if (![c getRed:&r green:&g blue:&b alpha:&a]) { r = 0; g = 0.48; b = 1; }
		UIColor *tint = [UIColor colorWithRed:(r * 0.12 + 0.88)
			green:(g * 0.12 + 0.88) blue:(b * 0.12 + 0.88) alpha:1.0];
		[tint setFill];
		UIRectFill(rect);

		// 顶部 1px 白色高光（蚀刻感）
		[[UIColor colorWithWhite:1.0 alpha:0.55] setFill];
		UIRectFill(CGRectMake(0, 0, size.width, 1));

		// 彩色 1px 边
		UIBezierPath *stroke = [UIBezierPath bezierPathWithRoundedRect:
			CGRectInset(rect, 0.5, 0.5) cornerRadius:size.height / 2.0];
		stroke.lineWidth = 1.0;
		[c setStroke];
		[stroke stroke];

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

// 源切换栏底：浅蓝灰（#D6DCE5 → #C9D2DE）+ 底部 1px 暗线，像 iOS 6 分组栏。
+ (UIImage *)segmentedBarBackground
{
	return [self cachedImageForKey:@"segbg" build:^UIImage *{
		CGSize size = CGSizeMake(1, 37);
		UIGraphicsBeginImageContextWithOptions(size, YES, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)[MHColorHex(0xE4E9F0) CGColor],
			(id)[MHColorHex(0xCDD5E0) CGColor]];
		CGGradientRef g = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)colors, NULL);
		CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0),
			CGPointMake(0, 36), 0);
		CGGradientRelease(g);
		CGColorSpaceRelease(space);

		// 顶部 1px 亮线 + 底部 1px 暗线
		CGContextSetFillColorWithColor(ctx, [MHColorHexAlpha(0xFFFFFF, 0.65) CGColor]);
		CGContextFillRect(ctx, CGRectMake(0, 0, 1, 1));
		CGContextSetFillColorWithColor(ctx, [MHColorHex(0x8C96A6) CGColor]);
		CGContextFillRect(ctx, CGRectMake(0, 36, 1, 1));

		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}

// 横滑源切换条右边缘 12pt 渐隐（透明 → 白），提示可横滑。
+ (UIImage *)scrollFadeImageWithSize:(CGSize)size
{
	if (size.width <= 0 || size.height <= 0)
		return nil;
	NSString *key = [NSString stringWithFormat:@"fade_%.0fx%.0f", size.width, size.height];
	return [self cachedImageForKey:key build:^UIImage *{
		UIGraphicsBeginImageContextWithOptions(size, NO, 0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
		NSArray *colors = @[(id)[MHColorHexAlpha(0xFFFFFF, 0.0) CGColor],
			(id)[MHColorHexAlpha(0xFFFFFF, 0.96) CGColor]];
		CGGradientRef g = CGGradientCreateWithColors(space,
			(__bridge CFArrayRef)colors, NULL);
		CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0),
			CGPointMake(size.width, 0), 0);
		CGGradientRelease(g);
		CGColorSpaceRelease(space);
		UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
		return image;
	}];
}


#pragma mark - 统一分组表头 / 表尾（iOS 6 原生）

+ (void)styleGroupedHeaderView:(UIView *)view
{
	if (![view isKindOfClass:[UITableViewHeaderFooterView class]])
		return;
	UITableViewHeaderFooterView *h = (UITableViewHeaderFooterView *)view;
	// 背景透明：让 grouped 表的系统竖条纹透出来，不再出现「平贴直角色块」。
	h.contentView.backgroundColor = [UIColor clearColor];
	h.contentView.opaque = NO;
	h.backgroundView = nil;
	h.textLabel.backgroundColor = [UIColor clearColor];
	h.textLabel.opaque = NO;
	h.textLabel.font = MHFontBold(15.0);
	h.textLabel.textColor = MHColorSectionHeader;
	h.textLabel.shadowColor = MHColorHexAlpha(0xFFFFFF, 0.9);
	h.textLabel.shadowOffset = CGSizeMake(0, 1);
}

+ (void)styleGroupedFooterView:(UIView *)view
{
	if (![view isKindOfClass:[UITableViewHeaderFooterView class]])
		return;
	UITableViewHeaderFooterView *f = (UITableViewHeaderFooterView *)view;
	f.contentView.backgroundColor = [UIColor clearColor];
	f.contentView.opaque = NO;
	f.backgroundView = nil;
	f.textLabel.backgroundColor = [UIColor clearColor];
	f.textLabel.opaque = NO;
	f.textLabel.font = MHFontRegular(13.0);
	f.textLabel.textColor = MHColorTextMuted;
	f.textLabel.shadowColor = MHColorHexAlpha(0xFFFFFF, 0.9);
	f.textLabel.shadowOffset = CGSizeMake(0, 1);
}

+ (NSString *)clockHMFromISOString:(NSString *)iso
{
	if (![iso isKindOfClass:[NSString class]] || [iso length] < 16)
		return nil;
	NSRange tr = [iso rangeOfString:@"T"];
	if (tr.location == NSNotFound || tr.location + 6 > [iso length])
		return nil;
	NSString *hm = [iso substringWithRange:NSMakeRange(tr.location + 1, 5)];
	// 必须是 "HH:mm" 形态（数字 + 冒号 + 数字）
	if ([hm length] != 5 || [hm characterAtIndex:2] != ':')
		return nil;
	for (NSUInteger i = 0; i < 5; i++) {
		if (i == 2) continue;
		unichar c = [hm characterAtIndex:i];
		if (c < '0' || c > '9') return nil;
	}
	return hm;
}

#pragma mark - 阅读字号档位（小 / 中 / 大）

static NSString *const kMHReaderFontTierKey = @"MHReaderFontSizeTier";

+ (NSInteger)readerFontTier
{
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	if ([ud objectForKey:kMHReaderFontTierKey] == nil)
		return 1;   // 默认：中（15.0pt）
	NSInteger t = [ud integerForKey:kMHReaderFontTierKey];
	if (t < 0) t = 0;
	if (t > 2) t = 2;
	return t;
}

+ (void)setReaderFontTier:(NSInteger)tier
{
	if (tier < 0) tier = 0;
	if (tier > 2) tier = 2;
	NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
	[ud setInteger:tier forKey:kMHReaderFontTierKey];
	[ud synchronize];
}

+ (CGFloat)readerBodyFontSize
{
	switch ([self readerFontTier]) {
		case 0:  return 13.5;
		case 2:  return 17.5;
		default: return 15.0;
	}
}

+ (CGFloat)readerBodyLineSpacing
{
	switch ([self readerFontTier]) {
		case 0:  return 5.0;
		case 2:  return 9.0;
		default: return 7.0;
	}
}

+ (NSString *)readerFontTierLabel
{
	switch ([self readerFontTier]) {
		case 0:  return @"小";
		case 2:  return @"大";
		default: return @"中";
	}
}

#pragma mark - UIRefreshControl

+ (UIRefreshControl *)makeRefreshControlWithTarget:(id)target action:(SEL)action title:(NSString *)title
{
	UIRefreshControl *rc = [[UIRefreshControl alloc] init];
	rc.tintColor = MHColorAccent;
	[self updateRefreshControl:rc title:title];
	if (target != nil && action != NULL)
		[rc addTarget:target action:action forControlEvents:UIControlEventValueChanged];
	return rc;
}

+ (void)updateRefreshControl:(UIRefreshControl *)rc title:(NSString *)title
{
	if (rc == nil)
		return;
	rc.attributedTitle = [[NSAttributedString alloc] initWithString:(title ?: @"")
		attributes:@{ NSFontAttributeName: MHFontRegular(12.5),
			NSForegroundColorAttributeName: MHColorTextMuted }];
}

@end
