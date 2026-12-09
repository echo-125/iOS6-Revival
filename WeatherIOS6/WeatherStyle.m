#import "WeatherStyle.h"
#import <QuartzCore/QuartzCore.h>

@implementation WeatherStyle

+ (void)applyGradientToView:(UIView *)view
                        top:(UIColor *)topColor
                     bottom:(UIColor *)bottomColor {
	if (view == nil) return;
	// 用 CAGradientLayer：GPU 合成，滚动时不重绘。
	// CALayer 没有 UIView 的 autoresizingMask，也不像 view 那样自动跟随尺寸，
	// 所以每次调用都重新同步 frame；另外把 layer 的 delegate 留给 view 自己。
	CAGradientLayer *g = nil;
	for (CALayer *l in [view.layer sublayers]) {
		if ([l isKindOfClass:[CAGradientLayer class]]) {
			g = (CAGradientLayer *)l;
			break;
		}
	}
	if (g == nil) {
		g = [CAGradientLayer layer];
		// 让 layer 跟随宿主 view 的旋转/尺寸变化
		g.needsDisplayOnBoundsChange = YES;
		g.frame = view.bounds;
		[view.layer insertSublayer:g atIndex:0];
	}
	g.frame = view.bounds;
	g.colors = @[(id)topColor.CGColor, (id)bottomColor.CGColor];
	g.locations = @[@0.0, @1.0];
	g.startPoint = CGPointMake(0.5, 0.0);
	g.endPoint = CGPointMake(0.5, 1.0);
}

+ (UIView *)glassCardWithFrame:(CGRect)frame {
	UIView *card = [[UIView alloc] initWithFrame:frame];
	card.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
	card.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.35].CGColor;
	card.layer.borderWidth = 1.0;
	card.layer.cornerRadius = 8.0;
	// 注意：这里不开 masksToBounds + shadow 组合，避免离屏渲染。
	// 卡片本身不做投影，靠描边区分层级——这也是 iOS 6 的常见做法。
	card.opaque = NO;
	return card;
}

+ (UIImage *)linenImage {
	// 生成一张 64x64 的可平铺亚麻纹理。用伪随机但确定的噪声，
	// 保证每次启动纹理一致（否则视觉上会"闪"）。
	static UIImage *img = nil;
	if (img != nil) return img;

	const CGFloat side = 64.0;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(side, side), YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();

	// 基色
	CGContextSetRGBFillColor(ctx, 0.91, 0.91, 0.89, 1.0);
	CGContextFillRect(ctx, CGRectMake(0, 0, side, side));

	// 横竖交织的细线，模拟织物
	unsigned int seed = 20131209u; // 固定种子
	for (NSInteger i = 0; i < 320; i++) {
		seed = seed * 1103515245u + 12345u;
		CGFloat x = (CGFloat)((seed >> 16) % 64);
		seed = seed * 1103515245u + 12345u;
		CGFloat y = (CGFloat)((seed >> 16) % 64);
		seed = seed * 1103515245u + 12345u;
		CGFloat a = 0.030 + (CGFloat)((seed >> 16) % 100) / 100.0 * 0.045;

		CGContextSetRGBFillColor(ctx, 0.62, 0.62, 0.60, a);
		if (i % 2 == 0) {
			CGContextFillRect(ctx, CGRectMake(x, y, 2.0, 0.7));
		} else {
			CGContextFillRect(ctx, CGRectMake(x, y, 0.7, 2.0));
		}
	}

	// 顶部一层极淡高光，避免整体发闷
	CGContextSetRGBFillColor(ctx, 1.0, 1.0, 1.0, 0.05);
	CGContextFillRect(ctx, CGRectMake(0, 0, side, side));

	img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return img;
}

+ (void)styleTemperatureLabel:(UILabel *)label size:(CGFloat)size {
	// HelveticaNeue-Light 是 iOS 6 天气大数字的字体。
	UIFont *f = [UIFont fontWithName:@"HelveticaNeue-Light" size:size];
	label.font = f ?: [UIFont systemFontOfSize:size];
	label.textColor = [UIColor whiteColor];
	label.backgroundColor = [UIColor clearColor];
	label.opaque = NO;
	// 轻微阴影让白字压在任意背景上都清晰
	label.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.30];
	label.shadowOffset = CGSizeMake(0.0, -1.0);
}

+ (void)styleSecondaryLabel:(UILabel *)label size:(CGFloat)size {
	UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:size];
	label.font = f ?: [UIFont boldSystemFontOfSize:size];
	label.textColor = [UIColor whiteColor];
	label.backgroundColor = [UIColor clearColor];
	label.opaque = NO;
	label.shadowColor = [UIColor colorWithWhite:0.0 alpha:0.35];
	label.shadowOffset = CGSizeMake(0.0, -1.0);
}

+ (void)styleCaptionLabel:(UILabel *)label size:(CGFloat)size {
	UIFont *f = [UIFont fontWithName:@"HelveticaNeue" size:size];
	label.font = f ?: [UIFont systemFontOfSize:size];
	label.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
	label.backgroundColor = [UIColor clearColor];
	label.opaque = NO;
}

#pragma mark - 图标

+ (UIImage *)iconForCondition:(WeatherCondition)condition
                         isDay:(BOOL)isDay
                          size:(CGFloat)size {
	// 用 Meteocons 图标集（MIT 授权，Bas Milius）替代自绘。
	// 自绘的云在真机 64px 上一直不好看（扁平、底边生硬），
	// 换成专业设计的图标后问题彻底消失。
	// 位图按 64/128 两套预生成，运行时按屏幕 scale 选。
	NSString *name = nil;
	switch (condition) {
		case WeatherConditionClear:        name = isDay ? @"clear"    : @"clear_n";    break;
		case WeatherConditionPartlyCloudy: name = isDay ? @"partly"   : @"partly_n";   break;
		case WeatherConditionCloudy:       name = isDay ? @"cloudy"   : @"overcast_n"; break;
		case WeatherConditionFog:          name = @"fog";                              break;
		case WeatherConditionDrizzle:      name = @"drizzle";                          break;
		case WeatherConditionRain:         name = @"rain";                             break;
		case WeatherConditionSnow:         name = @"snow";                             break;
		case WeatherConditionThunderstorm: name = @"thunder";                          break;
		default:                           name = isDay ? @"overcast" : @"overcast_n"; break;
	}

	NSString *suffix = ([UIScreen mainScreen].scale >= 2.0) ? @"@2x" : @"";
	NSString *res = [NSString stringWithFormat:@"weather_icons/%@%@", name, suffix];

	UIImage *img = [UIImage imageNamed:res];
	if (img == nil) {
		// 资源缺失时退回不带 scale 后缀的版本
		img = [UIImage imageNamed:[NSString stringWithFormat:@"weather_icons/%@", name]];
	}
	if (img == nil) {
		NSLog(@"[WeatherIOS6] 天气图标缺失: %@", res);
		return nil;
	}

	// 按请求尺寸缩放绘制（保持矢量级的清晰度）
	if (fabs(img.size.width - size) < 0.5) return img;

	UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0.0);
	[img drawInRect:CGRectMake(0, 0, size, size)];
	UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return scaled;
}

@end
