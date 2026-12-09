#import <UIKit/UIKit.h>
#import "WeatherModels.h"

// iOS 6 观感的绘制工具集合。
// 关键点：这台设备是 A5 + 非 Retina 的主流（4s 是 Retina 但屏幕小），
// 所有圆角/阴影都不要在滚动时逐帧画；这里的图都是"画一次缓存成 UIImage"。

@interface WeatherStyle : NSObject

// 线性渐变视图（用 CAGradientLayer，硬件合成，比逐帧 drawRect 便宜）
+ (void)applyGradientToView:(UIView *)view
                        top:(UIColor *)topColor
                     bottom:(UIColor *)bottomColor;

// 玻璃质感卡片：细描边 + 内部高光，返回可直接当背景的 view
+ (UIView *)glassCardWithFrame:(CGRect)frame;

// 亚麻纹理底（iOS 6 标志性）。返回一张可平铺的 UIImage。
+ (UIImage *)linenImage;

// 天气图标（矢量绘制，避免为每个条件准备位图）
// size 建议 44~60，返回的图带轻微内阴影，接近 iOS 6 的图标观感。
+ (UIImage *)iconForCondition:(WeatherCondition)condition
                         isDay:(BOOL)isDay
                          size:(CGFloat)size;

// 温度文本："-7°" —— iOS 6 天气用细体大数字
+ (void)styleTemperatureLabel:(UILabel *)label size:(CGFloat)size;
+ (void)styleSecondaryLabel:(UILabel *)label size:(CGFloat)size;
+ (void)styleCaptionLabel:(UILabel *)label size:(CGFloat)size;

@end
