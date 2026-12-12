//
// MHStyle.h —— 全局视觉基座（iOS 6 / armv7）。
//
// 硬约束：
//   * 纯 CoreGraphics 烘焙，**任何圆角/渐变/描边都一次性画成 UIImage 复用**。
//     严禁在滚动列表里用 runtime 的 cornerRadius + masksToBounds + shadowOpacity
//     （A5 上会触发离屏渲染，滚动直接掉帧）。
//   * 所有子 Label opaque = YES，且背景色必须与父容器**严格一致**，
//     否则会出现「白块」——灰底上浮一块白色矩形。
//   * 纯 frame + autoresizingMask，不用 Auto Layout。
//

#import <Foundation/Foundation.h>

#pragma mark - 色板

// 十六进制取色（0xRRGGBB），带缓存，避免每次 UI 刷新都新建 UIColor。
UIColor *MHColorHex(NSUInteger rgb);
UIColor *MHColorHexAlpha(NSUInteger rgb, CGFloat alpha);

// ============================================================================
// 全 App 统一暗黑色板（终版，2026-12-10）
// ----------------------------------------------------------------------------
// 这一套与闹钟页 / 监控页 / 床头模式完全一致，所有页面强制复用，
// **禁止再出现任何白底或暖白底页面/卡片**（上一轮的 #F7F5F0 暖白纸面已全部废弃）。
// 所有颜色都在 CoreGraphics 里烘焙，cell 与所有子 label 一律 opaque = YES
// 且底色与父容器严格一致，杜绝白块与透底。
// ============================================================================

// 页面底色
#define MHColorPageDark      MHColorHex(0x11151B)
// 卡片 / 列表行底色
#define MHColorCardDark      MHColorHex(0x1B212C)
// 列表行选中高亮
#define MHColorCardSelected  MHColorHex(0x242D3C)
// 次级引用底色（原信源摘录 / 章节块）
#define MHColorQuoteDark     MHColorHex(0x151B24)
// 边框与分割线
#define MHColorBorderDark    MHColorHex(0x293241)
// 更强的描边（暗黑按钮边）
#define MHColorBorderStrong  MHColorHex(0x334155)

// 文字层级
#define MHColorTextTitle     MHColorHex(0xF1F5F9)   // 主标题（柔和亮白）
#define MHColorTextBody      MHColorHex(0xDCE3EC)   // 正文
#define MHColorTextMuted     MHColorHex(0x94A3B8)   // 次要文字 / 摘要

// 导航栏
#define MHColorNavTop        MHColorHex(0x1F252E)
#define MHColorNavBottom     MHColorHex(0x14181F)
#define MHColorAccent        MHColorHex(0x38BDF8)
#define MHColorSectionDark   MHColorHex(0x161B22)

#define MHColorHeroTop       MHColorHex(0x1B222C)
#define MHColorHeroBottom    MHColorHex(0x12171E)
#define MHColorHeroDivider   MHColorHex(0x28313E)

// 兼容别名：老的 primary/secondary/tertiary 全部指向新色板，
// 避免遗留代码引用到不同的白。
#define MHColorTextPrimaryDark   MHColorTextTitle
#define MHColorTextSecondaryDark MHColorTextMuted
#define MHColorTextTertiaryDark  MHColorTextBody

// 蓝色系（按钮渐变 #2563EB -> #1D4ED8）
#define MHColorBlue          MHColorHex(0x2563EB)
#define MHColorBlueLight     MHColorHex(0x3B82F6)
#define MHColorBlueDark      MHColorHex(0x1D4ED8)
// 精工深蓝按钮（#1E3A5F 底 + #3B82F6 描边 + #E0F2FE 文字）
#define MHColorBluePanel     MHColorHex(0x1E3A5F)
#define MHColorBluePanelEdge MHColorHex(0x3B82F6)
#define MHColorBluePanelText MHColorHex(0xE0F2FE)

// 状态色
#define MHColorGreen         MHColorHex(0x10B981)
#define MHColorGreenLight    MHColorHex(0x34D399)
#define MHColorGreenBg       MHColorHex(0x064E3B)
#define MHColorOrange        MHColorHex(0xF59E0B)
#define MHColorRed           MHColorHex(0xEF4444)
#define MHColorRedLight      MHColorHex(0xFCA5A5)
#define MHColorRedBg         MHColorHex(0x7F1D1D)

// 播报稿底部迷你播放条
#define MHColorMiniBar       MHColorHex(0x151A22)
#define MHColorMiniBarRule   MHColorHex(0x2A3341)
#define MHColorMiniBarTrack  MHColorHex(0x334155)

// 导航栏按钮：深岩灰（替代刺眼的默认亮天蓝 #38BDF8）
// iOS 6 的 UIBarButtonItem 用 tintColor 上色，会画出对应色的渐变胶囊，
// 所以这个值本身就要足够深，不能只是「深一点的蓝」。
#define MHColorNavButton     MHColorHex(0x273140)
#define MHColorNavButtonEdge MHColorHex(0x39465A)
#define MHColorNavButtonText MHColorHex(0xE2E8F0)

// 分类色标
#define MHColorCatModel      MHColorHex(0x4F46E5)
#define MHColorCatDevice     MHColorHex(0x0284C7)
#define MHColorCatEngineer   MHColorHex(0x0D9488)
#define MHColorCatIndustry   MHColorHex(0xD97706)

#pragma mark - 字体

UIFont *MHFontRegular(CGFloat size);
UIFont *MHFontMedium(CGFloat size);
UIFont *MHFontBold(CGFloat size);
// 数字用等宽，避免时钟/百分比跳动时宽度变化导致抖动。
UIFont *MHFontMonoBold(CGFloat size);

#pragma mark - 烘焙图元

@interface MHStyle : NSObject

// 垂直渐变圆角卡片。radius=0 表示直角。borderColor=nil 表示无描边。
// 结果按参数缓存，同尺寸同色只画一次。
+ (UIImage *)cardImageWithSize:(CGSize)size
                        radius:(CGFloat)radius
                        topColor:(UIColor *)topColor
                     bottomColor:(UIColor *)bottomColor
                         border:(UIColor *)border
                   borderWidth:(CGFloat)borderWidth;

// 单色圆角块（胶囊按钮底色、状态胶囊底）。
+ (UIImage *)roundedImageWithSize:(CGSize)size
                           radius:(CGFloat)radius
                             fill:(UIColor *)fill
                           border:(UIColor *)border
                      borderWidth:(CGFloat)borderWidth;

// 圆钮（播放按钮）：径向/线性渐变 + 可选外发光。
+ (UIImage *)circleButtonImageWithSize:(CGFloat)diameter
                             topColor:(UIColor *)topColor
                          bottomColor:(UIColor *)bottomColor;

// 进度条：底槽 + 填色，两者都是烘焙好的圆角图。
+ (UIImage *)progressTrackWithSize:(CGSize)size color:(UIColor *)color;
// 按 fraction 重新烘焙填色段（宽度量化到整数，便于命中缓存）。
+ (UIImage *)progressFillWithSize:(CGSize)size
                         fraction:(CGFloat)fraction
                            color:(UIColor *)color;

// 导航栏背景（深炭金属渐变 + 底部 1px 暗线）。
+ (UIImage *)navigationBarBackground;

// 把任意 UINavigationBar 切成与主界面一致的深炭金属风格：
// 渐变底图 + 深岩灰 tintColor + 柔和亮白标题。
// 用于模态弹窗（设置页）的 nav bar —— 系统默认是浅色半透明，和主界面有色差。
+ (void)applyDarkStyleToNavigationBar:(UINavigationBar *)bar;

// 导航栏按钮底图：深岩灰圆角胶囊（替代系统默认的亮蓝 tint 渐变）。
// height 用 30pt，宽度按文字量出来的宽度 + 内边距。pressed 时压暗一档。
+ (UIImage *)navButtonImageWithSize:(CGSize)size pressed:(BOOL)pressed;

// ---- 全 App 暗黑统一用的标准图元 ----

// 标准暗黑卡片：#1B212C 圆角 + #293241 描边。所有页面的卡片都用它。
+ (UIImage *)darkCardImageWithSize:(CGSize)size radius:(CGFloat)radius;

// 次级引用块：#151B24 圆角（无描边），用于原信源摘录 / 章节块。
+ (UIImage *)darkQuoteImageWithSize:(CGSize)size radius:(CGFloat)radius;

// 暗黑描边按钮：#1B212C 底 + 指定描边色（默认 #334155）。
+ (UIImage *)darkButtonImageWithSize:(CGSize)size radius:(CGFloat)radius
                              border:(UIColor *)border;

// 蓝渐变主按钮：#2563EB -> #1D4ED8。
+ (UIImage *)blueButtonImageWithSize:(CGSize)size radius:(CGFloat)radius;

// 精工深蓝按钮：#1E3A5F 底 + #3B82F6 描边（早报页「阅读完整播报稿」）。
+ (UIImage *)panelButtonImageWithSize:(CGSize)size radius:(CGFloat)radius;

// 把 UITableView 整体切成暗黑：背景、分隔线、滚动指示器。
// grouped 为 YES 时额外处理 iOS 6 分组表的浅灰条纹底。
+ (void)applyDarkThemeToTableView:(UITableView *)tableView grouped:(BOOL)grouped;

// 把 UITableViewCell 整体切成暗黑（含选中态与 textLabel/detailTextLabel 底色）。
+ (void)applyDarkThemeToCell:(UITableViewCell *)cell;

// 列表右箭头「>」：CoreGraphics 绘制的浅灰矢量。
// 系统默认的 accessoryType = DisclosureIndicator 在深色 cell 上是近黑色，几乎看不见。
+ (UIImage *)disclosureArrowImageWithSize:(CGSize)size color:(UIColor *)color;

// Tab 图标 30x30pt 画布、22x22pt 图形，纯线框矢量。
// 四个 Tab：早报（报纸）/ 资讯（文档列表）/ 闹钟 / 监控。
+ (UIImage *)tabIconBriefingSelected:(BOOL)selected;
+ (UIImage *)tabIconNewsSelected:(BOOL)selected;
+ (UIImage *)tabIconAlarmSelected:(BOOL)selected;
+ (UIImage *)tabIconMonitorSelected:(BOOL)selected;

// 手绘播放 / 暂停（纯白或指定色），彻底避开 iOS 6 字形回退问题。
+ (UIImage *)playIconWithSize:(CGSize)size color:(UIColor *)color;
+ (UIImage *)pauseIconWithSize:(CGSize)size color:(UIColor *)color;

// 手绘刷新（顺时针圆弧 + 箭头）。用矢量画而不是字符，避免 iOS 6 上
// "↻" 落到缺失字形的回退字体里变成豆腐块。
+ (UIImage *)refreshIconWithSize:(CGSize)size color:(UIColor *)color;

// 分类色标 → 颜色（按后端 category 字符串）。
+ (UIColor *)categoryColor:(NSString *)category;

// 阈值配色：0-74 绿 / 75-89 橙 / >=90 红。
+ (UIColor *)levelColorForPercent:(double)percent;

// 监控 level → 颜色。
+ (UIColor *)levelColorForLevelName:(NSString *)level;

// 清空烘焙缓存（内存告警或语言切换时用）。
+ (void)purgeImageCache;

@end
