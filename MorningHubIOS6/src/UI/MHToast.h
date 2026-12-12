//
// MHToast.h —— 轻量浮层提示（不打断操作，不弹 UIAlertView）。
//
// 为什么需要它：刷新按钮以前是「点了没反应」——请求发出去了，但界面零反馈，
// 用户无法判断是「已经是最新」还是「网络挂了」。UIAlertView 又太重，
// 每次刷新都弹框会烦。所以做一个 1.6 秒自动消失的胶囊提示。
//
// 硬约束：
//   * 只在主线程用；非主线程调用会自己 dispatch 回主线程。
//   * 底图是 CoreGraphics 烘焙好的圆角图（A5 上不做 runtime 圆角 + 阴影）。
//   * 同一时刻只保留一个 toast：新的直接替换旧的，不排队堆叠。
//

#import <UIKit/UIKit.h>

@interface MHToast : NSObject

// 默认 1.6 秒。message 为空时什么也不做。
+ (void)show:(NSString *)message;
+ (void)show:(NSString *)message duration:(NSTimeInterval)duration;

// 当前是否有 toast 在屏上（自测断言用）。
+ (BOOL)isShowing;

// 上一次展示的文案（自测断言用，避免为了断言去遍历视图树）。
+ (NSString *)lastMessage;

// 清掉记录（自测在每个用例开始前调用，避免读到上一轮的文案）。
+ (void)resetLastMessage;

@end
