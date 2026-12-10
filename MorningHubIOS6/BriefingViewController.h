//
// BriefingViewController.h —— Tab 1 早报：纯粹的每日收听与总览中心。
//
// 纵向结构（367pt 可用高度内宽松排布）：
//   1. 深色 Hero 卡片（天气 + 穿衣/降雨提示）
//   2. 精工音频主播放器卡片（48pt 渐变圆钮 + 标题 + 进度 + 实时时长 + 离线标记 + 倍速）
//   3. 快捷操作 2 列卡片（阅读完整播报稿 / 今日全部 10 条资讯）
//   4. 精简头版导览（仅前 3 条头条标题）
//   5. 「重新生成今日早报」按钮
//
// 这一页不再承载 10 条资讯列表——那件事在 Tab 2「资讯」。
//

#import <UIKit/UIKit.h>

@interface BriefingViewController : UIViewController

@end
