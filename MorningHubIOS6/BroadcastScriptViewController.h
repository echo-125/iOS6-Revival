//
// BroadcastScriptViewController.h —— 播报稿：杂志感逐字稿页。
//
// 为什么不用 UITextView：iOS 6 的 UITextView 没有 textContainerInset，
// 靠 contentInset 凑出来的留白在滚动时会跟着内容走，第一行永远贴着左边，
// 看起来像粗糙的记事本。这里改成 UIScrollView + 逐段 UILabel，
// 每一段都是独立卡片，行距与留白完全可控。
//
// 结构：
//   顶部标题头卡（2026-12-10 早报逐字稿 + 约 XXX 字 · 时长 2:32）
//   按 \n\n 拆段的段落卡片，自动识别章节眉标
//   底部 48pt 深色迷你播放条（顶部 2pt 进度 + 播放圆钮 + 0:21 / 2:32 + 1.0x）
//

#import <UIKit/UIKit.h>

@interface BroadcastScriptViewController : UIViewController

// 自测断言用：本页实际渲染出的段落数。
- (NSInteger)renderedParagraphCount;
// 自测断言用：本页识别出的章节眉标列表。
- (NSArray *)renderedSectionTitles;

@end
