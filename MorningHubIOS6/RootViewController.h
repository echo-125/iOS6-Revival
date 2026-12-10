//
// RootViewController.h —— 4-Tab 主架构。
//
//   0 早报   纯粹的每日收听与总览中心（天气 Hero + 播放器 + 快捷操作 + 头版导览）
//   1 资讯   独立的全屏文字阅读页（分类筛选 + 报纸列表）
//   2 闹钟   早报闹钟设定 + 床头模式入口
//   3 监控   云主机 / Docker 实时监控
//
// 为什么拆 4 个：原来「早报」一个 Tab 里同时塞了天气、播放器、10 条资讯列表、
// 重生成按钮，320×480 的屏幕上纵向挤成一团，列表第一屏只看得到 2 条。
// 拆开之后早报页只负责「听」和「总览」，读文字去资讯页，各司其职。
//

#import <UIKit/UIKit.h>

@interface RootViewController : UITabBarController

// Tab 索引常量，避免代码里到处写魔数（P0 就写错过 setSelectedIndex:）。
+ (NSUInteger)tabIndexBriefing;
+ (NSUInteger)tabIndexNews;
+ (NSUInteger)tabIndexAlarm;
+ (NSUInteger)tabIndexMonitor;

// 切到指定 Tab（越界会被夹到合法范围）。
- (void)selectTab:(NSUInteger)index;

@end
