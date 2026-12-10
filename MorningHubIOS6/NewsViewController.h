//
// NewsViewController.h —— Tab 2 资讯：独立的全屏文字阅读页。
//
// 顶部紧凑分类筛选栏（h=36pt：全部 / AI/大模型 / 数码硬件 / 工程/行业）
// 下方占满剩余高度的暖白报纸列表（rowHeight=98pt），点击进资讯详情页。
//
// 拆这一页的原因：早报页原来把「听」和「读」混在一起，320×480 上列表被压到
// 只剩一屏两条。现在早报页只留前 3 条导览，完整 10 条在这里读。
//

#import <UIKit/UIKit.h>

@interface NewsViewController : UIViewController

// 当前筛选的分类名（@"全部" 表示不筛选）。自测断言用。
- (NSString *)currentFilter;

// 打开播报稿页（导航栏右上角「播报稿」入口的 action）。
// 暴露在头文件里是为了让自测能直接调用它验证「点得开」。
- (void)openBroadcastScript:(id)sender;

@end
