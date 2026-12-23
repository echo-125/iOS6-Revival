#import "MHAudioPlayer.h"

#import <MediaPlayer/MediaPlayer.h>
#import "MHLog.h"

NSString *const MHAudioPlayerStateChangedNotification = @"MHAudioPlayerStateChanged";

@implementation MHAudioTrack

+ (instancetype)trackWithTitle:(NSString *)title localPath:(NSString *)path
{
	MHAudioTrack *t = [[MHAudioTrack alloc] init];
	t.title = title ?: @"";
	t.localPath = path ?: @"";
	return t;
}

@end

@interface MHAudioPlayer ()
// state / rate / nowPlayingTitle 在头文件里就是 readwrite，这里不重复声明，
// 否则会报「illegal redeclaration of property in class extension」。
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, strong) NSTimer *fadeTimer;
@property (nonatomic, assign) NSTimeInterval fadeStart;
@property (nonatomic, assign) NSTimeInterval fadeDuration;
@property (nonatomic, assign) float fadeFrom;
// 连续队列
@property (nonatomic, strong) NSMutableArray *mutableQueue;
@property (nonatomic, assign) NSInteger queueIndex;
@property (nonatomic, assign) BOOL queueActive;
@property (nonatomic, assign) BOOL preparing;
@property (nonatomic, assign) NSUInteger queueGeneration;
@end

@implementation MHAudioPlayer

static MHAudioPlayer *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHAudioPlayer class]) {
		if (gShared == nil)
			gShared = [[MHAudioPlayer alloc] init];
		return gShared;
	}
}

- (id)init
{
	self = [super init];
	if (self) {
		_state = MHAudioPlayerStateIdle;
		_rate = 1.0;
		_queueIndex = -1;
		[self configureSession];
	}
	return self;
}

- (void)dealloc
{
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self stopFadeIn];
}

- (void)configureSession
{
	NSError *error = nil;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	// Playback：无视静音拨片，且允许后台持续播放（配合 Info.plist 的 audio 模式）。
	BOOL ok = [session setCategory:AVAudioSessionCategoryPlayback error:&error];
	if (!ok)
		MHLog(@"audio session setCategory 失败: %@", [error localizedDescription]);

	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(handleAudioInterruption:)
		name:AVAudioSessionInterruptionNotification object:session];
	[[NSNotificationCenter defaultCenter] addObserver:self
		selector:@selector(handleRouteChange:)
		name:AVAudioSessionRouteChangeNotification object:session];

	[[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
}

- (void)handleAudioInterruption:(NSNotification *)note
{
	NSNumber *typeNum = note.userInfo[AVAudioSessionInterruptionTypeKey];
	if (![typeNum isKindOfClass:[NSNumber class]])
		return;
	if ([typeNum unsignedIntegerValue] == AVAudioSessionInterruptionTypeBegan) {
		MHLog(@"AVAudioSession 中断开始，暂停播放");
		if (_state == MHAudioPlayerStatePlaying)
			[self pause];
	}
}

- (void)handleRouteChange:(NSNotification *)note
{
	NSNumber *reasonNum = note.userInfo[AVAudioSessionRouteChangeReasonKey];
	if (![reasonNum isKindOfClass:[NSNumber class]])
		return;
	if ([reasonNum unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
		MHLog(@"音频输出设备拔出（耳机断开），暂停播放");
		if (_state == MHAudioPlayerStatePlaying)
			[self pause];
	}
}

#pragma mark - load

- (BOOL)isLoaded
{
	return _player != nil;
}

- (BOOL)loadFileAtPath:(NSString *)path title:(NSString *)title error:(NSError **)outError
{
	if ([path length] == 0 || ![[NSFileManager defaultManager] fileExistsAtPath:path]) {
		if (outError)
			*outError = [NSError errorWithDomain:@"MHAudioPlayer" code:1
				userInfo:@{NSLocalizedDescriptionKey: @"音频文件不存在"}];
		return NO;
	}

	// 换曲前先停掉旧的并停用 session，否则 iOS 6 上偶尔会两路并行出声。
	[self unloadPlayer];
	[[AVAudioSession sharedInstance] setActive:YES error:NULL];

	NSError *error = nil;
	AVAudioPlayer *p = [[AVAudioPlayer alloc] initWithContentsOfURL:
		[NSURL fileURLWithPath:path] error:&error];
	if (p == nil) {
		MHLog(@"AVAudioPlayer init 失败: %@", [error localizedDescription]);
		if (outError)
			*outError = error;
		[[AVAudioSession sharedInstance] setActive:NO error:NULL];
		return NO;
	}

	p.delegate = self;
	p.enableRate = YES;
	p.rate = _rate;
	[p prepareToPlay];

	_player = p;
	_nowPlayingTitle = [title copy];
	[self updateNowPlayingInfo];

	MHLog(@"audio loaded: %@ duration=%.1fs rate=%.2f", [path lastPathComponent], p.duration, p.rate);
	[self notifyStateChanged];
	return YES;
}

#pragma mark - transport

- (BOOL)play
{
	if (_player == nil)
		return NO;

	[[AVAudioSession sharedInstance] setActive:YES error:NULL];
	BOOL ok = [_player play];
	if (ok) {
		_player.rate = _rate;   // enableRate 生效后必须重新赋值
		_state = MHAudioPlayerStatePlaying;
		[self updateNowPlayingInfo];
		[self notifyStateChanged];
	}
	return ok;
}

- (void)pause
{
	if (_player == nil)
		return;
	[_player pause];
	_state = MHAudioPlayerStatePaused;
	[self updateNowPlayingInfo];
	[self notifyStateChanged];
}

- (void)stop
{
	_queueGeneration++;
	_preparing = NO;
	[self unloadPlayer];
	[self.mutableQueue removeAllObjects];
	_queueActive = NO;
	_queueIndex = -1;
}

// 只卸载当前播放器，不动队列（连播推进时用）。
- (void)unloadPlayer
{
	[self stopFadeIn];
	if (_player != nil) {
		[_player stop];
		_player.delegate = nil;
		_player = nil;
	}
	_state = MHAudioPlayerStateIdle;
	[[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:nil];
	[self notifyStateChanged];
}

- (void)seekToTime:(NSTimeInterval)time
{
	if (_player == nil)
		return;
	if (time < 0)
		time = 0;
	if (_player.duration > 0 && time > _player.duration)
		time = MAX(0.0, _player.duration - 0.05);

	BOOL wasPlaying = (_state == MHAudioPlayerStatePlaying);
	_player.currentTime = time;
	[self updateNowPlayingInfo];
	if (wasPlaying)
		[self play];
}

- (NSTimeInterval)currentTime
{
	return _player ? _player.currentTime : 0;
}

- (NSTimeInterval)duration
{
	return _player ? _player.duration : 0;
}

#pragma mark - rate

- (float)nextRate
{
	if (_rate < 1.2)
		_rate = 1.25;
	else if (_rate < 1.4)
		_rate = 1.5;
	else
		_rate = 1.0;

	if (_player != nil)
		_player.rate = _rate;
	[self updateNowPlayingInfo];
	return _rate;
}

- (NSString *)rateLabel
{
	return [NSString stringWithFormat:@"%.2gx", _rate];
}

#pragma mark - fade in（闹钟）

- (void)startFadeInFrom:(float)fromVolume duration:(NSTimeInterval)duration
{
	[self stopFadeIn];
	if (_player == nil)
		return;

	_fadeFrom = fromVolume;
	_fadeStart = [NSDate timeIntervalSinceReferenceDate];
	_fadeDuration = duration > 0 ? duration : 20.0;
	_player.volume = fromVolume;

	_fadeTimer = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
		selector:@selector(fadeTick:) userInfo:nil repeats:YES];
}

- (void)fadeTick:(NSTimer *)timer
{
	if (_player == nil) {
		[self stopFadeIn];
		return;
	}
	NSTimeInterval elapsed = [NSDate timeIntervalSinceReferenceDate] - _fadeStart;
	float fraction = (float)(elapsed / _fadeDuration);
	if (fraction >= 1.0) {
		_player.volume = 1.0;
		[self stopFadeIn];
		return;
	}
	_player.volume = _fadeFrom + (1.0 - _fadeFrom) * fraction;
}

- (void)stopFadeIn
{
	if (_fadeTimer != nil) {
		[_fadeTimer invalidate];
		_fadeTimer = nil;
	}
}

#pragma mark - now playing

- (void)updateNowPlayingInfo
{
	if (_player == nil) {
		[[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:nil];
		return;
	}

	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	info[MPMediaItemPropertyTitle] = _nowPlayingTitle ?: @"今日早报";
	info[MPMediaItemPropertyArtist] = @"MorningHub 早报";
	info[MPMediaItemPropertyPlaybackDuration] = @(_player.duration);
	info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(_player.currentTime);
	info[MPNowPlayingInfoPropertyPlaybackRate] =
		@(_state == MHAudioPlayerStatePlaying ? _rate : 0.0);
	[[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:info];
}

#pragma mark - delegate

- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag
{
	MHLog(@"audio finished successfully=%d index=%ld/%lu", (int)flag,
		(long)_queueIndex, (unsigned long)[_mutableQueue count]);
	[self stopFadeIn];

	if (_queueActive && _queueIndex + 1 < (NSInteger)[_mutableQueue count]) {
		// 自动无缝推进到下一条启用曲目。
		[self playTrackAtIndex:_queueIndex + 1 fadeIn:NO];
		return;
	}

	// 队列播完（或单曲模式）：停用 session 并结束队列。
	_state = MHAudioPlayerStateIdle;
	[[AVAudioSession sharedInstance] setActive:NO
		withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
	_queueActive = NO;
	_queueIndex = -1;
	[self notifyStateChanged];
}

- (void)audioPlayerBeginInterruption:(AVAudioPlayer *)player
{
	// 来电等打断：先暂停，恢复时由用户或系统事件决定。
	MHLog(@"audio interruption begin");
	[self pause];
}

- (void)audioPlayerEndInterruption:(AVAudioPlayer *)player
{
	MHLog(@"audio interruption end");
	// iOS 6 上不自动续播，交给用户点播放，避免被电话打断后突然出声。
}

#pragma mark - remote control

- (void)handleRemoteControlEvent:(UIEvent *)event
{
	switch (event.subtype) {
		case UIEventSubtypeRemoteControlNextTrack:
			[self nextTrack];
			return;
		case UIEventSubtypeRemoteControlPreviousTrack:
			[self previousTrack];
			return;
		default:
			break;
	}
	if (event.subtype != UIEventSubtypeRemoteControlTogglePlayPause &&
		event.subtype != UIEventSubtypeRemoteControlPlay &&
		event.subtype != UIEventSubtypeRemoteControlPause) {
		return;
	}

	if (_state == MHAudioPlayerStatePlaying)
		[self pause];
	else
		[self play];
}

#pragma mark - 连续连播队列

- (NSArray *)queue
{
	return [_mutableQueue copy] ?: @[];
}

- (NSInteger)currentIndex
{
	return _queueIndex;
}

- (MHAudioTrack *)currentTrack
{
	if (!_queueActive || _queueIndex < 0 || _queueIndex >= (NSInteger)[_mutableQueue count])
		return nil;
	return _mutableQueue[_queueIndex];
}

- (void)playQueue:(NSArray *)tracks startIndex:(NSInteger)startIndex fadeIn:(BOOL)fadeIn
{
	[self stop];
	_mutableQueue = [tracks mutableCopy] ?: [NSMutableArray array];
	if ([_mutableQueue count] == 0) {
		MHLog(@"playQueue: 空队列");
		return;
	}
	if (startIndex < 0) startIndex = 0;
	if (startIndex >= (NSInteger)[_mutableQueue count])
		startIndex = [(_mutableQueue) count] - 1;
	_queueActive = YES;
	[self playTrackAtIndex:startIndex fadeIn:fadeIn];
}

- (void)playFromIndex:(NSInteger)index
{
	if (index < 0 || index >= (NSInteger)[_mutableQueue count])
		return;
	_queueActive = YES;
	[self playTrackAtIndex:index fadeIn:NO];
}

- (void)nextTrack
{
	if ([_mutableQueue count] == 0)
		return;
	NSInteger n = _queueIndex + 1;
	if (n < (NSInteger)[_mutableQueue count]) {
		_queueActive = YES;
		[self playTrackAtIndex:n fadeIn:NO];
	}
}

- (void)previousTrack
{
	if ([_mutableQueue count] == 0)
		return;
	NSInteger n = _queueIndex - 1;
	if (n < 0) n = 0;
	_queueActive = YES;
	[self playTrackAtIndex:n fadeIn:NO];
}

// 播第 index 轨：本地有就直接放；没有就交给 preparer 下载，失败自动跳过下一轨。
// 使用 queueGeneration 代际号：快速连点上一首/下一首/停止时，旧下载回调自动丢弃。
- (void)playTrackAtIndex:(NSInteger)index fadeIn:(BOOL)fadeIn
{
	if (index < 0 || index >= (NSInteger)[_mutableQueue count]) {
		[self stop];
		return;
	}
	_queueGeneration++;
	NSUInteger gen = _queueGeneration;
	_queueIndex = index;
	MHAudioTrack *track = _mutableQueue[index];
	MHLog(@"queue 准备播放 %ld/%lu: %@", (long)(index + 1),
		(unsigned long)[_mutableQueue count], track.title);

	if ([track.localPath length] > 0 &&
		[[NSFileManager defaultManager] fileExistsAtPath:track.localPath]) {
		_preparing = NO;
		[self startTrack:track fadeIn:fadeIn];
		return;
	}

	MHAudioTrackPreparer preparer = self.trackPreparer;
	if (preparer == nil) {
		MHLog(@"queue 无 preparer，跳过：%@", track.title);
		[self skipToNextFrom:index];
		return;
	}

	_preparing = YES;
	[self notifyStateChanged];
	__weak MHAudioPlayer *weakSelf = self;
	preparer(track, ^(NSString *localPath, NSError *error) {
		MHAudioPlayer *strongSelf = weakSelf;
		if (strongSelf == nil)
			return;
		if (strongSelf->_queueGeneration != gen || !strongSelf->_queueActive) {
			MHLog(@"queue 过期回调丢弃: %@ (gen %lu != %lu)",
				track.title, (unsigned long)gen, (unsigned long)strongSelf->_queueGeneration);
			return;
		}
		strongSelf->_preparing = NO;
		if ([localPath length] > 0 &&
			[[NSFileManager defaultManager] fileExistsAtPath:localPath]) {
			track.localPath = localPath;
			[strongSelf startTrack:track fadeIn:fadeIn];
		} else {
			// 单条异常：记日志并跳过，不中断整条队列。
			MHLog(@"queue 单条失败，跳过：%@ err=%@", track.title,
				error ? [error localizedDescription] : @"nil");
			[strongSelf notifyStateChanged];
			[strongSelf skipToNextFrom:strongSelf->_queueIndex];
		}
	});
}

- (void)skipToNextFrom:(NSInteger)index
{
	if (index + 1 < (NSInteger)[_mutableQueue count]) {
		[self playTrackAtIndex:index + 1 fadeIn:NO];
	} else {
		MHLog(@"queue 全部结束（含跳过）");
		[self stop];
	}
}

- (void)startTrack:(MHAudioTrack *)track fadeIn:(BOOL)fadeIn
{
	if (![self loadFileAtPath:track.localPath title:track.title error:NULL]) {
		MHLog(@"queue 载入失败，跳过：%@", track.title);
		[self skipToNextFrom:_queueIndex];
		return;
	}
	[self play];
	if (fadeIn) {
		[self startFadeInFrom:0.05 duration:20.0];
	}
}

#pragma mark - notify

- (void)notifyStateChanged
{
	[[NSNotificationCenter defaultCenter] postNotificationName:MHAudioPlayerStateChangedNotification
		object:self];
}

@end
