//
// MHAutotest.h —— 真机自测跑者。
//
// 设备上没有 XCUITest / instruments，也没有 ps / screencapture，
// 唯一可行路径：触发器文件决定跑哪个模式，App 自己断言并把结果写日志，
// 宿主脚本轮询 /var/mobile/MorningHub.log 等 autotest: DONE。
//

#import <Foundation/Foundation.h>

// 触发器文件里是否有非空模式。**必须**在 didFinishLaunching 里同步调用，
// 它只读一个小文件、很快返回。
BOOL MHAutotestRequested(void);

// 真正执行自测。必须在 didFinishLaunching 返回之后（延迟 ≥0.5s）再调：
// 长时间占住主线程会被 iOS 看门狗以 8badf00d 杀掉。
void MHAutotestRun(void);
