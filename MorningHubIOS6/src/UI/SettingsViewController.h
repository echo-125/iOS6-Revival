//
// SettingsViewController.h —— 设置：服务器地址 / API Key / 轮询间隔 / 清理缓存。
//

#import <UIKit/UIKit.h>

@interface SettingsViewController : UIViewController

// 自测断言用：返回「维护」分组的行数与每行的标题。
// 分组表在无窗口时不会真的加载 cell，遍历 view 找不到文本，
// 所以直接问数据源要「这行长什么样」。
- (NSInteger)maintenanceRowCount;
- (NSString *)maintenanceRowTitleAtIndex:(NSInteger)index;

// 自测断言用：重新生成入口的 action。
- (void)confirmRebuild;

// 打开相机扫码导入 API Key（供未配置空态页一键直达）。
- (void)openQRScanner;

@end
