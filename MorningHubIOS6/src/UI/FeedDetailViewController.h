//
// FeedDetailViewController.h —— 订阅源单集详情（全暗黑）。
//
// 调 GET /api/v1/feeds/episodes/{id}（默认不传 include_segments=1），展示
// 标题 → 紧凑嵌入式播放条 → 核心要点卡 → 完整文稿卡 → 复制链接 / 缓存或删除音频。
//

#import <UIKit/UIKit.h>

#import "MHModels.h"

@interface FeedDetailViewController : UIViewController

- (instancetype)initWithEpisode:(MHFeedEpisode *)episode;
- (instancetype)initWithEpisodes:(NSArray *)episodes currentIndex:(NSInteger)index;

@property (nonatomic, strong) MHFeedEpisode *episode;

@end
