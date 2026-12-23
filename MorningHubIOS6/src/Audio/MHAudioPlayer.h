//
// MHAudioPlayer.h —— 早报音频播放。
//
// iOS 6 必须走 AVAudioPlayer 读本地文件（不为音频 URL 配 Header 的 AVPlayer 路线），
// 因为音频接口需要 X-API-Key，而 AVPlayer 在 iOS 6 上注入请求头不可靠。
//
// 已实现：
//   * AVAudioSessionCategoryPlayback（无视静音拨片）+ UIBackgroundModes=audio
//   * 倍速 1.0 / 1.25 / 1.5（AVAudioPlayer.rate + enableRate）
//   * 渐强音量（闹钟用）
//   * MPNowPlayingInfoCenter 锁屏标题
//   * remoteControlReceivedWithEvent: 线控暂停/播放
//

#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>

extern NSString *const MHAudioPlayerStateChangedNotification;

typedef NS_ENUM(NSInteger, MHAudioPlayerState) {
	MHAudioPlayerStateIdle = 0,
	MHAudioPlayerStatePlaying,
	MHAudioPlayerStatePaused
};

// 连续连播队列里的一轨。localPath 为空时，由 trackPreparer 负责下载后再播（可前台起播）。
@interface MHAudioTrack : NSObject
@property (nonatomic, copy)   NSString *title;
@property (nonatomic, copy)   NSString *localPath;   // 已离线路径；空则需 preparer 下载
@property (nonatomic, assign) NSInteger durationSec;
@property (nonatomic, strong) id context;            // 供 preparer 用（date / episode 元信息）
+ (instancetype)trackWithTitle:(NSString *)title localPath:(NSString *)path;
@end

// preparer：把一轨准备成本地文件后回调 localPath（失败回 nil）。
typedef void (^MHAudioTrackPreparer)(MHAudioTrack *track, void (^done)(NSString *localPath, NSError *error));

@interface MHAudioPlayer : NSObject <AVAudioPlayerDelegate>

+ (instancetype)shared;

@property (nonatomic, readonly) MHAudioPlayerState state;
@property (nonatomic, readonly) NSTimeInterval currentTime;
@property (nonatomic, readonly) NSTimeInterval duration;
@property (nonatomic, readwrite) float rate;           // 1.0 / 1.25 / 1.5
@property (nonatomic, readwrite, copy) NSString *nowPlayingTitle;

// 载入本地文件；返回是否成功。会配置好 audio session。
- (BOOL)loadFileAtPath:(NSString *)path title:(NSString *)title error:(NSError **)outError;

- (BOOL)play;
- (void)pause;
- (void)stop;
- (BOOL)isLoaded;

// 跳转（进度条拖动）。
- (void)seekToTime:(NSTimeInterval)time;

// 闹钟渐强：从 from 音量线性升到 1.0，耗时 duration 秒。调用前需已 load + play。
- (void)startFadeInFrom:(float)fromVolume duration:(NSTimeInterval)duration;
- (void)stopFadeIn;

// 循环倍速档位。
- (float)nextRate;
- (NSString *)rateLabel;

// 线控：AppDelegate 收到 remoteControlReceivedWithEvent: 后转进来。
- (void)handleRemoteControlEvent:(UIEvent *)event;

#pragma mark - 连续连播队列（首页 / 闹钟 / 详情页共用）

// 设置队列并立即从 startIndex 开始播。fadeIn 为 YES 时首条 20 秒渐强。
- (void)playQueue:(NSArray *)tracks startIndex:(NSInteger)startIndex fadeIn:(BOOL)fadeIn;
@property (nonatomic, copy) MHAudioTrackPreparer trackPreparer;
@property (nonatomic, readonly) NSArray *queue;
@property (nonatomic, readonly) NSInteger currentIndex;     // -1 表示无
@property (nonatomic, readonly) BOOL queueActive;
@property (nonatomic, readonly) BOOL preparing;
- (MHAudioTrack *)currentTrack;
- (void)nextTrack;
- (void)previousTrack;
// 从队列中某一项起播（点列表任意行）。
- (void)playFromIndex:(NSInteger)index;

@end
