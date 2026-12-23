//
// MHStyle.h —— 全局视觉基座（iOS 6 / armv7）。
//
// 硬约束：
//   * 纯 CoreGraphics 烘焙，**任何圆角/渐变/描边都一次性画成 UIImage 复用**。
//     严禁在滚动列表里用 runtime 的 cornerRadius + masksToBounds + shadowOpacity
//     （A5 上会触发离屏渲染，滚动直接掉帧）。
//   * 浅色主题下仍建议子 Label opaque = YES 且背景色与父容器一致（纯白），
//     避免透明 label 叠在分组表上出现半透明叠影。
//   * 纯 frame + autoresizingMask，不用 Auto Layout。
//

#import <Foundation/Foundation.h>

#pragma mark - 色板

// 十六进制取色（0xRRGGBB），带缓存，避免每次 UI 刷新都新建 UIColor。
UIColor *MHColorHex(NSUInteger rgb);
UIColor *MHColorHexAlpha(NSUInteger rgb, CGFloat alpha);

// ============================================================================
// 全 App 统一「原生 iOS 6」浅色板（v1.1 UI 重构）
// ----------------------------------------------------------------------------
// 目标：像系统自带的「设置 / 时钟 / 股市」一样——浅灰分组底 + 白色列表行 +
// 蓝色导航栏 + 系统蓝 tint。核心原则：
//   * 不烘焙任何渐变/圆角/阴影底图：直接用 UIColor 铺底，内存与首帧成本最低；
//   * 列表用系统原生 UITableViewCell（Default / Subtitle / Value1），
//     不自己拼 label、不重写高度——滚动交给 UIKit，A5 上最跟手；
//   * 分组表用系统原生 grouped 样式，**不再**用 backgroundView 去压条纹；
//   * 所有色值直接取 iOS 6 系统控件的标准色，肉眼与系统 App 一致。
// 旧的「MHColor*Dark」宏名保留为别名（指向浅色板），避免逐文件改引用。
// ============================================================================

// 页面底色（分组表外底色 / 白底页）
#define MHColorPageDark      MHColorHex(0xF2F2F7)
// 列表行 / 卡片底色（纯白）
#define MHColorCardDark      MHColorHex(0xFFFFFF)
// 列表行选中高亮（系统浅灰）
#define MHColorCardSelected  MHColorHex(0xD9D9D9)
// 次级引用底色（摘录 / 章节块：极浅灰）
#define MHColorQuoteDark     MHColorHex(0xF7F7F9)
// 边框与分割线（系统 hairline 灰）
#define MHColorBorderDark    MHColorHex(0xC8C7CC)
// 更强的描边（按钮边）
#define MHColorBorderStrong  MHColorHex(0xB5B5BA)

// 文字层级（系统黑 / 深灰 / 灰）
#define MHColorTextTitle     MHColorHex(0x1C1C1E)   // 主标题（近黑）
#define MHColorTextBody      MHColorHex(0x3A3A3C)   // 正文
#define MHColorTextMuted     MHColorHex(0x666E78)   // 次要文字 / 摘要（白底对比度 5.2:1，>= 4.5）

// 导航栏（iOS 6 原生「蓝灰」渐变，与系统「设置」一致）
#define MHColorNavTop        MHColorHex(0x6D84A2)
#define MHColorNavBottom     MHColorHex(0x455B7B)
#define MHColorAccent        MHColorHex(0x007AFF)   // 系统蓝 tint
#define MHColorSectionDark   MHColorHex(0xEFEFF4)   // 分组区头底（系统浅灰）
// iOS 6 原生分组表头 / 表尾文字：#4C566C（系统「设置」同款深蓝灰），
// 15pt Bold + (0,1) 白色微投影，白底对比度约 7.3:1。
#define MHColorSectionHeader MHColorHex(0x4C566C)
// 设置页 Value1 右侧值：iOS 6 原生蓝灰 #385487（系统「设置」里版本号/值那列）。
#define MHColorValueBlue     MHColorHex(0x385487)
// TabBar 选中态：系统蓝（仅用于 selectedImageTintColor，绝不设 tabBar.tintColor）。
#define MHColorTabSelected   MHColorHex(0x2890FF)
// 星期胶囊未选中态：浅灰白底 + 1px 浅灰边框 + 深灰字；选中：系统蓝底 + 白字。
#define MHColorChipOffFill   MHColorHex(0xF2F4F7)
#define MHColorChipOffEdge   MHColorHex(0xC5CBD3)
#define MHColorChipOffText   MHColorHex(0x4A5568)

#define MHColorHeroTop       MHColorHex(0xFFFFFF)
#define MHColorHeroBottom    MHColorHex(0xF7F7F9)
#define MHColorHeroDivider   MHColorHex(0xC8C7CC)

// 兼容别名：老的 primary/secondary/tertiary 全部指向新色板。
#define MHColorTextPrimaryDark   MHColorTextTitle
#define MHColorTextSecondaryDark MHColorTextMuted
#define MHColorTextTertiaryDark  MHColorTextBody

// 蓝色系（系统蓝 / 高亮蓝）
#define MHColorBlue          MHColorHex(0x007AFF)
#define MHColorBlueLight     MHColorHex(0x4DA2FF)
#define MHColorBlueDark      MHColorHex(0x0055CC)
// 按钮面板（浅蓝底 + 系统蓝边 + 深蓝字）
#define MHColorBluePanel     MHColorHex(0xE8F1FD)
#define MHColorBluePanelEdge MHColorHex(0x007AFF)
#define MHColorBluePanelText MHColorHex(0x0A4A99)

// 状态色（iOS 6 系统色：绿 / 橙 / 红）
#define MHColorGreen         MHColorHex(0x34C759)
#define MHColorGreenLight    MHColorHex(0x28A745)
#define MHColorGreenBg       MHColorHex(0xD7F5DD)
#define MHColorOrange        MHColorHex(0xFF9500)
#define MHColorRed           MHColorHex(0xFF3B30)
#define MHColorRedLight      MHColorHex(0xC9342B)
#define MHColorRedBg         MHColorHex(0xFDE0DE)

// 播报稿底部迷你播放条（浅色半透明条）
#define MHColorMiniBar       MHColorHex(0xF7F7F9)
#define MHColorMiniBarRule   MHColorHex(0xC8C7CC)
#define MHColorMiniBarTrack  MHColorHex(0xD1D3D9)

// 导航栏按钮：iOS 6 原生 UIBarButtonItem 使用系统 tint 自动画渐变胶囊，
// 这里给一个中性蓝灰，和系统「设置 / 时钟」的按钮观感一致。
#define MHColorNavButton     MHColorHex(0x4A5F7E)
#define MHColorNavButtonEdge MHColorHex(0x5E7494)
#define MHColorNavButtonText MHColorHex(0xFFFFFF)

// 分类色标（浅色底上可读性更好的深色系）
#define MHColorCatModel      MHColorHex(0x5856D6)
#define MHColorCatDevice     MHColorHex(0x007AFF)
#define MHColorCatEngineer   MHColorHex(0x0D9488)
#define MHColorCatIndustry   MHColorHex(0xC27400)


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

// ---- v1.2 原生打磨新增图元 ----

// 双三角「上一首 / 下一首」图标（iOS 6 音乐 App 同款：两个实心三角并排）。
// next=YES 指向右，next=NO 指向左（不要再用 transform 翻转，避免 1px 锯齿）。
+ (UIImage *)skipIconWithSize:(CGSize)size next:(BOOL)next color:(UIColor *)color;

// 高光立体圆钮（播放/暂停主钮）：顶部高光 + 主体蓝渐变 + 底部暗边，
// 一次性烘焙成静态图，零离屏渲染。
+ (UIImage *)glossyCircleButtonImageWithSize:(CGFloat)diameter;

// 小组件边框图（星期胶囊、倍速按钮、分类标签）：
// 1px 描边 + 可选微渐变填充，返回可拉伸的静态图。
+ (UIImage *)chipImageWithSize:(CGSize)size
                        radius:(CGFloat)radius
                       topFill:(UIColor *)topFill
                    bottomFill:(UIColor *)bottomFill
                         edge:(UIColor *)edge;

// iOS 6 蚀刻/微渐变分类标签（详情页顶部，如「AI/大模型」）：
// 浅色半透明底 + 彩色 1px 边 + 彩色文字（颜色由 categoryColor 提供）。
+ (UIImage *)categoryTagImageWithSize:(CGSize)size color:(UIColor *)color;

// 资讯源切换栏的浅蓝灰底（36pt，系统分组栏观感）+ 底部 1px 暗线。
+ (UIImage *)segmentedBarBackground;

// 横滑源切换条右边缘的 12pt 渐隐提示（静态图，提示可横滑）。
+ (UIImage *)scrollFadeImageWithSize:(CGSize)size;

// 统一分组表 Section Header / Footer 样式（iOS 6 原生）：
//   表头 = 15pt Bold #4C566C + (0,1) 白色微投影；
//   表尾 = 13pt Regular #666E78 + (0,1) 白色微投影；
//   背景保持透明，让分组表的系统竖条纹透出来（不再刷平色块）。
+ (void)styleGroupedHeaderView:(UIView *)view;
+ (void)styleGroupedFooterView:(UIView *)view;

// 从后端 ISO 时间串（如 2026-12-15T05:02:03+08:00）取 "HH:mm"；解析失败返回 nil。
+ (NSString *)clockHMFromISOString:(NSString *)iso;

// 阅读字号档位（小 / 中 / 大，纯 UI 排版偏好，持久化在 NSUserDefaults）。
+ (NSInteger)readerFontTier;
+ (void)setReaderFontTier:(NSInteger)tier;
+ (CGFloat)readerBodyFontSize;
+ (CGFloat)readerBodyLineSpacing;
+ (NSString *)readerFontTierLabel;

// 统一的 iOS 6 原生 UIRefreshControl 工厂与文案更新。
+ (UIRefreshControl *)makeRefreshControlWithTarget:(id)target action:(SEL)action title:(NSString *)title;
+ (void)updateRefreshControl:(UIRefreshControl *)rc title:(NSString *)title;

// 清空烘焙缓存（内存告警或语言切换时用）。
+ (void)purgeImageCache;

@end
