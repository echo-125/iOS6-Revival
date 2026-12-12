//
// MHQueueEditorViewController.h —— 首页与闹钟共用的「播报队列管理页」。
//
// 采用清晰的暗黑行「左侧启用勾选 + 中间源名与时长 + 右侧上移/下移按钮」，
// 避免 iOS 6 原生拖拽图标在暗黑底色上发丑。保存立即落盘。
// 闹钟模式下顶部提供「同步首页顺序」快捷按钮。
//

#import <UIKit/UIKit.h>

@interface MHQueueEditorViewController : UIViewController

// alarmMode=YES 编辑 alarmPlaylist；NO 编辑 homePlaylist。
- (instancetype)initWithAlarmMode:(BOOL)alarmMode;
@property (nonatomic, assign) BOOL alarmMode;

@end
