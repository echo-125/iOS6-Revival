#import "MHAudioPlayer.h"

#import <MediaPlayer/MediaPlayer.h>
#import "MHLog.h"

NSString *const MHAudioPlayerStateChangedNotification = @"MHAudioPlayerStateChanged";

@interface MHAudioPlayer ()
// state / rate / nowPlayingTitle 在头文件里就是 readwrite，这里不重复声明，
// 否则会报「illegal redeclaration of property in class extension」。
@property (nonatomic, strong) AVAudioPlayer *player;
@property (nonatomic, strong) NSTimer *fadeTimer;
@property (nonatomic, assign) NSTimeInterval fadeStart;
@property (nonatomic, assign) NSTimeInterval fadeDuration;
@property (nonatomic, assign) float fadeFrom;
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
		[self configureSession];
	}
	return self;
}

- (void)configureSession
{
	NSError *error = nil;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	// Playback：无视静音拨片，且允许后台持续播放（配合 Info.plist 的 audio 模式）。
	BOOL ok = [session setCategory:AVAudioSessionCategoryPlayback error:&error];
	if (!ok)
		MHLog(@"audio session setCategory 失败: %@", [error localizedDescription]);

	[[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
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
	[self stop];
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
	if (time > _player.duration)
		time = _player.duration - 0.05;

	BOOL wasPlaying = (_state == MHAudioPlayerStatePlaying);
	_player.currentTime = time;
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
	MHLog(@"audio finished successfully=%d", (int)flag);
	[self stopFadeIn];
	_state = MHAudioPlayerStateIdle;
	[[AVAudioSession sharedInstance] setActive:NO
		withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:NULL];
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

#pragma mark - notify

- (void)notifyStateChanged
{
	[[NSNotificationCenter defaultCenter] postNotificationName:MHAudioPlayerStateChangedNotification
		object:self];
}

@end
