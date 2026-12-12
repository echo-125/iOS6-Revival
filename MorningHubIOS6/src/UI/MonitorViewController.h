//
// MonitorViewController.h —— Tab 3 监控。
//
// 顶部总览（level 绿/橙/红 + alerts 高亮）
// 宿主机指标（CPU / 内存 / Swap / 磁盘 / LoadAvg / 最后刷新）
// 服务与容器分组列表（固定行高）
// 只在可见时轮询：viewWillAppear 开，viewWillDisappear 停。
//

#import <UIKit/UIKit.h>

@interface MonitorViewController : UIViewController

// 床头模式复用同一个数据源，但由床头页自己控制轮询。
- (void)setPollingEnabled:(BOOL)enabled;

@end
