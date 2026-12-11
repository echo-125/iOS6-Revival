//
// NewsViewController.h —— Tab 2「资讯」：独立的全屏文字阅读页（全暗黑）。
//
// 当前结构：
//   顶部横滑「源切换栏」（h=38pt）：今日早报 / 全部订阅 / 各订阅源；
//   下方占满剩余高度的列表（rowHeight=108pt），点击进对应详情页。
//   上下文导航：早报视角 = 左「往期」/右「播报稿」；订阅视角 = 左「同步」/右「投喂」。
//
// 拆这一页的原因：播报页原来把「听」和「读」混在一起，320×480 上列表被压到
// 只剩一屏两条。现在播报页只负责听，完整文字内容都在这里读。
//

#import <UIKit/UIKit.h>

@interface NewsViewController : UIViewController

// 当前筛选的分类名（@"全部" 表示不筛选）。自测断言用。
- (NSString *)currentFilter;

// 打开播报稿页（导航栏右上角「播报稿」入口的 action）。
// 暴露在头文件里是为了让自测能直接调用它验证「点得开」。
- (void)openBroadcastScript:(id)sender;

@end
