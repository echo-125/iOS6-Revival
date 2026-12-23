//
// BriefingDetailViewController.h —— 资讯详情：真实可读的正文页。
//
// 消灭「只有一行字的空页面」：
//   顶栏标签（分类胶囊 + 信源 + 发布时间）
//   标题（18pt 粗体 + 5pt 行距）
//   核心解读卡片（item.detail，旧数据回退 summary）
//   原信源摘录卡片（item.sourceContent，非空才显示）
//   底部操作行（复制原文链接 / 收听今日早报）
//

#import <UIKit/UIKit.h>

#import "MHModels.h"

@interface BriefingDetailViewController : UIViewController

- (instancetype)initWithItem:(MHBriefingItem *)item date:(NSString *)date;
- (instancetype)initWithItems:(NSArray *)items currentIndex:(NSInteger)index date:(NSString *)date;

// 自测断言用：本页实际渲染出的正文与摘录（没有就是空串）。
- (NSString *)renderedBodyText;
- (NSString *)renderedSourceExcerpt;

@end
