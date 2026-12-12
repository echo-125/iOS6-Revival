//
// BriefingViewController.h —— Tab 1「播报」：多源连续播报中心（全暗黑）。
//
// 当前纵向结构（320×480，可用高度 367pt）：
//   1. 天气条        y=8   h=42   （城市/温度/降水）
//   2. C 位播放器卡  y=58  h=132  （轨次 1/N、倍速、进度、离线就绪）
//   3. 多源连播列表  y=198 → 底边（rowHeight=56，已启用源 + 真实时长）
//
// 导航栏：左「顺序」（队列编辑页）/ 右「刷新」（转圈 + Toast）。
// 不再承载资讯列表与「重生成」按钮——分别迁到资讯页与设置页。
//

#import <UIKit/UIKit.h>

@interface BriefingViewController : UIViewController

@end
