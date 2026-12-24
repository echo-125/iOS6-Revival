#import "RRAudioEngine.h"
#import "RRStation.h"
#import "RRStreamRelay.h"
#import "RRM3UParser.h"
#import "RRLogger.h"

#import <AVFoundation/AVFoundation.h>
#import <CoreMedia/CoreMedia.h>
#import <MediaPlayer/MediaPlayer.h>

NSString *const RRAudioEngineStateDidChangeNotification = @"RRAudioEngineStateDidChangeNotification";
NSString *const RRAudioEngineMetadataDidChangeNotification = @"RRAudioEngineMetadataDidChangeNotification";
NSString *const RRAudioEngineStationDidChangeNotification = @"RRAudioEngineStationDidChangeNotification";
NSString *const RRAudioEngineSleepTimerDidChangeNotification = @"RRAudioEngineSleepTimerDidChangeNotification";

static const NSInteger kRRMaxReconnectAttempts = 3;
static void *kRRPlayerItemStatusCtx = &kRRPlayerItemStatusCtx;
static void *kRRPlayerItemBufferEmptyCtx = &kRRPlayerItemBufferEmptyCtx;
static void *kRRPlayerItemLikelyToKeepUpCtx = &kRRPlayerItemLikelyToKeepUpCtx;

@interface RRAudioEngine () {
	AVPlayer *_player;
	AVPlayerItem *_currentItem;
	BOOL _audioSessionActive;
	BOOL _itemObserversAttached;
	BOOL _wantsPlayback;
	BOOL _wasPlayingBeforeInterruption;
	NSUInteger _playGeneration;
	NSString *_activeRelayToken;
	CFAbsoluteTime _playStartTime;
	UIImage *_nowPlayingArtwork;
	NSTimer *_progressTimer;
	NSTimer *_sleepTimer;
}
@property (nonatomic, readwrite) RRAudioState state;
@property (nonatomic, readwrite, strong) RRStation *currentStation;
@property (nonatomic, readwrite, copy) NSString *currentStreamTitle;
@property (nonatomic, readwrite, copy) NSString *lastErrorMessage;
@property (nonatomic, readwrite) NSTimeInterval lastStartLatencyMs;
@property (nonatomic, readwrite) NSInteger retryCount;
@property (nonatomic, readwrite) NSInteger sleepTimerRemainingSeconds;
@end

@implementation RRAudioEngine

+ (instancetype)sharedEngine {
	static RRAudioEngine *sEngine = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sEngine = [[RRAudioEngine alloc] init];
	});
	return sEngine;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_state = RRAudioStateIdle;
		_currentPlaylistIndex = -1;
		[self registerAudioNotifications];
	}
	return self;
}

- (void)dealloc {
	[self detachItemObservers];
	[_progressTimer invalidate];
	[_sleepTimer invalidate];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)configureAudioSession {
	if (_audioSessionActive) return;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	NSError *err = nil;
	[session setCategory:AVAudioSessionCategoryPlayback error:&err];
	if (err) {
		[[RRLogger sharedLogger] logFormat:@"AVAudioSession setCategory error: %@", err.localizedDescription];
	}
	err = nil;
	[session setActive:YES error:&err];
	if (err) {
		[[RRLogger sharedLogger] logFormat:@"AVAudioSession setActive error: %@", err.localizedDescription];
	} else {
		_audioSessionActive = YES;
	}
}

- (void)registerAudioNotifications {
	NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
	[nc addObserver:self selector:@selector(handleAudioInterruption:) name:AVAudioSessionInterruptionNotification object:nil];
	[nc addObserver:self selector:@selector(handleRouteChange:) name:AVAudioSessionRouteChangeNotification object:nil];
}

- (void)setState:(RRAudioState)newState {
	if (_state != newState) {
		_state = newState;
		[[RRLogger sharedLogger] logFormat:@"audio state -> %@ (%@)", [self stateDisplayText], _currentStation.name ?: @"-"];
	}
	dispatch_async(dispatch_get_main_queue(), ^{
		[self updateNowPlayingInfo];
		[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineStateDidChangeNotification object:self];
	});
}

- (NSString *)stateDisplayText {
	switch (_state) {
		case RRAudioStateIdle: return @"Idle";
		case RRAudioStateResolving: return @"Resolving";
		case RRAudioStateBuffering: return @"Buffering";
		case RRAudioStatePlaying: return @"Playing";
		case RRAudioStatePaused: return @"Paused";
		case RRAudioStateReconnecting: return @"Reconnecting";
		case RRAudioStateFailed: return @"Failed";
	}
	return @"Unknown";
}

- (double)currentTimeSeconds {
	if (!_player || !_currentItem) return 0.0;
	CMTime t = [_player currentTime];
	if (CMTIME_IS_INVALID(t) || CMTIME_IS_INDEFINITE(t)) return 0.0;
	double s = CMTimeGetSeconds(t);
	return (isnan(s) || isinf(s) || s < 0.0) ? 0.0 : s;
}

- (void)detachItemObservers {
	if (_currentItem && _itemObserversAttached) {
		[_currentItem removeObserver:self forKeyPath:@"status" context:kRRPlayerItemStatusCtx];
		[_currentItem removeObserver:self forKeyPath:@"playbackBufferEmpty" context:kRRPlayerItemBufferEmptyCtx];
		[_currentItem removeObserver:self forKeyPath:@"playbackLikelyToKeepUp" context:kRRPlayerItemLikelyToKeepUpCtx];
		[[NSNotificationCenter defaultCenter] removeObserver:self name:AVPlayerItemFailedToPlayToEndTimeNotification object:_currentItem];
		_itemObserversAttached = NO;
	}
}

- (void)attachItemObservers:(AVPlayerItem *)item {
	if (!item) return;
	_currentItem = item;
	[item addObserver:self forKeyPath:@"status" options:NSKeyValueObservingOptionNew context:kRRPlayerItemStatusCtx];
	[item addObserver:self forKeyPath:@"playbackBufferEmpty" options:NSKeyValueObservingOptionNew context:kRRPlayerItemBufferEmptyCtx];
	[item addObserver:self forKeyPath:@"playbackLikelyToKeepUp" options:NSKeyValueObservingOptionNew context:kRRPlayerItemLikelyToKeepUpCtx];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(handleItemFailed:) name:AVPlayerItemFailedToPlayToEndTimeNotification object:item];
	_itemObserversAttached = YES;
}

- (void)resetPlayerInstance {
	[self detachItemObservers];
	if (_player) {
		[_player pause];
		[_player setRate:0.0];
		[_player replaceCurrentItemWithPlayerItem:nil];
	}
	_currentItem = nil;
	_player = nil;
}

- (void)playStation:(RRStation *)station inPlaylist:(NSArray *)playlist {
	if (playlist && [playlist count] > 0) {
		self.playlist = [playlist copy];
		NSInteger idx = NSNotFound;
		NSString *key = [station normalizedURLKey];
		for (NSUInteger i = 0; i < [self.playlist count]; i++) {
			if ([[((RRStation *)self.playlist[i]) normalizedURLKey] isEqualToString:key]) {
				idx = (NSInteger)i;
				break;
			}
		}
		self.currentPlaylistIndex = (idx == NSNotFound) ? -1 : idx;
	}
	[self playStation:station];
}

- (void)playStation:(RRStation *)station {
	if (!station || [station.streamURL length] == 0) return;
	[self configureAudioSession];

	_playGeneration++;
	NSUInteger gen = _playGeneration;
	_wantsPlayback = YES;
	self.retryCount = 0;
	self.lastErrorMessage = nil;
	self.currentStreamTitle = nil;
	self.lastStartLatencyMs = 0;
	_nowPlayingArtwork = nil;
	self.currentStation = [station copy];
	_playStartTime = CFAbsoluteTimeGetCurrent();

	if (_activeRelayToken) {
		[[RRStreamRelay sharedRelay] invalidateToken:_activeRelayToken];
		_activeRelayToken = nil;
	}

	dispatch_async(dispatch_get_main_queue(), ^{
		[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineStationDidChangeNotification object:self];
		[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineMetadataDidChangeNotification object:self];
	});

	if ([RRM3UParser isPlaylistURL:station.streamURL]) {
		self.state = RRAudioStateResolving;
		[self resolvePlaylistURL:station.streamURL generation:gen];
	} else {
		[self startStreamURL:station.streamURL isHLS:station.hls generation:gen isRetry:NO];
	}
}

- (void)resolvePlaylistURL:(NSString *)urlStr generation:(NSUInteger)gen {
	dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
		NSURL *u = [NSURL URLWithString:urlStr];
		NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8.0];
		[req setValue:@"RetroRadio-iOS6/1.0" forHTTPHeaderField:@"User-Agent"];
		NSURLResponse *resp = nil;
		NSError *err = nil;
		NSData *data = [NSURLConnection sendSynchronousRequest:req returningResponse:&resp error:&err];
		NSString *resolved = nil;
		if (data && !err) {
			NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
			if (!text) text = [[NSString alloc] initWithData:data encoding:NSISOLatin1StringEncoding];
			resolved = [RRM3UParser firstStreamURLFromPlaylist:text baseURL:urlStr];
		}
		dispatch_async(dispatch_get_main_queue(), ^{
			if (gen != self->_playGeneration) return;
			if ([resolved length] > 0) {
				BOOL isHLS = [RRM3UParser isHLSURL:resolved];
				[self startStreamURL:resolved isHLS:isHLS generation:gen isRetry:NO];
			} else {
				self.lastErrorMessage = err ? err.localizedDescription : @"无法解析播放列表";
				self.state = RRAudioStateFailed;
			}
		});
	});
}

- (void)startStreamURL:(NSString *)urlStr isHLS:(BOOL)isHLS generation:(NSUInteger)gen isRetry:(BOOL)isRetry {
	if (gen != _playGeneration || !_wantsPlayback) return;

	if (_activeRelayToken) {
		[[RRStreamRelay sharedRelay] invalidateToken:_activeRelayToken];
		_activeRelayToken = nil;
	}

	self.state = isRetry ? RRAudioStateReconnecting : RRAudioStateBuffering;

	__weak RRAudioEngine *weakSelf = self;
	NSString *tok = nil;
	NSURL *localURL = [[RRStreamRelay sharedRelay] registerStreamURL:urlStr
															   isHLS:isHLS
														  onMetadata:^(NSString *streamTitle) {
															  RRAudioEngine *ss = weakSelf;
															  if (!ss || gen != ss->_playGeneration) return;
															  if ([streamTitle length] > 0 && ![streamTitle isEqualToString:ss.currentStreamTitle]) {
																  ss.currentStreamTitle = streamTitle;
																  [ss updateNowPlayingInfo];
																  [[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineMetadataDidChangeNotification object:ss];
															  }
														  }
															onStatus:^(NSInteger httpStatus, NSString *contentType, NSInteger metaint) {
																(void)contentType; (void)metaint;
																[[RRLogger sharedLogger] logFormat:@"relay status=%ld ct=%@ metaint=%ld", (long)httpStatus, contentType ?: @"-", (long)metaint];
															}
															   token:&tok];
	if (!localURL) {
		self.lastErrorMessage = @"本地中继启动失败";
		self.state = RRAudioStateFailed;
		return;
	}
	_activeRelayToken = tok;

	CFAbsoluteTime p0 = CFAbsoluteTimeGetCurrent();
	[self detachItemObservers];
	CFAbsoluteTime p1 = CFAbsoluteTimeGetCurrent();
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:localURL];
	CFAbsoluteTime p2 = CFAbsoluteTimeGetCurrent();
	[self attachItemObservers:item];
	CFAbsoluteTime p3 = CFAbsoluteTimeGetCurrent();

	// Reuse a single AVPlayer on healthy switches; only recreate on retry/failure.
	if (!_player || isRetry) {
		if (_player) {
			[_player pause];
			[_player replaceCurrentItemWithPlayerItem:nil];
		}
		_player = [AVPlayer playerWithPlayerItem:item];
	} else {
		[_player replaceCurrentItemWithPlayerItem:item];
	}
	CFAbsoluteTime p4 = CFAbsoluteTimeGetCurrent();
	[_player play];
	CFAbsoluteTime p5 = CFAbsoluteTimeGetCurrent();
	[[RRLogger sharedLogger] logFormat:@"switch_prof detach=%.1fms item=%.1fms kvo=%.1fms replace=%.1fms play=%.1fms",
		(p1 - p0) * 1000.0, (p2 - p1) * 1000.0, (p3 - p2) * 1000.0, (p4 - p3) * 1000.0, (p5 - p4) * 1000.0];
	[self startProgressTimer];
}

- (void)startProgressTimer {
	if (_progressTimer) return;
	_progressTimer = [NSTimer timerWithTimeInterval:0.5 target:self selector:@selector(onProgressTick) userInfo:nil repeats:YES];
	[[NSRunLoop mainRunLoop] addTimer:_progressTimer forMode:NSRunLoopCommonModes];
}

- (void)stopProgressTimer {
	[_progressTimer invalidate];
	_progressTimer = nil;
}

- (void)onProgressTick {
	if (!_wantsPlayback) return;
	if (_state == RRAudioStateBuffering || _state == RRAudioStateReconnecting) {
		double t = [self currentTimeSeconds];
		if (t > 0.2 && _currentItem && _currentItem.status == AVPlayerItemStatusReadyToPlay) {
			if (self.lastStartLatencyMs <= 0.1) {
				self.lastStartLatencyMs = (CFAbsoluteTimeGetCurrent() - _playStartTime) * 1000.0;
			}
			self.retryCount = 0;
			self.state = RRAudioStatePlaying;
		}
	}
}

- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
	(void)keyPath; (void)object; (void)change;
	dispatch_async(dispatch_get_main_queue(), ^{
		if (object != self->_currentItem) return;
		if (context == kRRPlayerItemStatusCtx) {
			AVPlayerItemStatus st = self->_currentItem.status;
			if (st == AVPlayerItemStatusReadyToPlay) {
				if (self->_wantsPlayback) {
					[self->_player play];
					if (self.lastStartLatencyMs <= 0.1) {
						self.lastStartLatencyMs = (CFAbsoluteTimeGetCurrent() - self->_playStartTime) * 1000.0;
					}
					self.retryCount = 0;
					self.state = RRAudioStatePlaying;
				}
			} else if (st == AVPlayerItemStatusFailed) {
				NSError *err = self->_currentItem.error;
				[[RRLogger sharedLogger] logFormat:@"AVPlayerItem failed: %@", err.localizedDescription ?: @"unknown"];
				[self scheduleReconnectWithError:err];
			}
		} else if (context == kRRPlayerItemBufferEmptyCtx) {
			if (self->_wantsPlayback && self->_state == RRAudioStatePlaying && self->_currentItem.playbackBufferEmpty) {
				self.state = RRAudioStateBuffering;
			}
		} else if (context == kRRPlayerItemLikelyToKeepUpCtx) {
			if (self->_wantsPlayback && self->_currentItem.playbackLikelyToKeepUp &&
				self->_currentItem.status == AVPlayerItemStatusReadyToPlay) {
				[self->_player play];
				self.state = RRAudioStatePlaying;
			}
		}
	});
}

- (void)handleItemFailed:(NSNotification *)note {
	NSError *err = note.userInfo[AVPlayerItemFailedToPlayToEndTimeErrorKey];
	dispatch_async(dispatch_get_main_queue(), ^{
		[self scheduleReconnectWithError:err];
	});
}

- (void)scheduleReconnectWithError:(NSError *)error {
	if (!_wantsPlayback || !_currentStation) return;
	if (self.retryCount >= kRRMaxReconnectAttempts) {
		self.lastErrorMessage = error ? error.localizedDescription : @"连接失败，请重试";
		[self resetPlayerInstance];
		self.state = RRAudioStateFailed;
		return;
	}
	self.retryCount += 1;
	NSUInteger gen = _playGeneration;
	NSTimeInterval delay = (self.retryCount == 1) ? 1.5 : ((self.retryCount == 2) ? 3.0 : 5.0);
	self.state = RRAudioStateReconnecting;
	[[RRLogger sharedLogger] logFormat:@"scheduling reconnect %ld/%ld in %.1fs", (long)self.retryCount, (long)kRRMaxReconnectAttempts, delay];

	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
		if (gen != self->_playGeneration || !self->_wantsPlayback) return;
		[self resetPlayerInstance];
		[self startStreamURL:self.currentStation.streamURL isHLS:self.currentStation.hls generation:gen isRetry:YES];
	});
}

- (void)pause {
	_wantsPlayback = NO;
	if (_player) {
		[_player pause];
		[_player setRate:0.0];
	}
	[self stopProgressTimer];
	if (_state != RRAudioStateIdle && _state != RRAudioStateFailed) {
		self.state = RRAudioStatePaused;
	}
}

- (void)resume {
	if (!_currentStation) return;
	[self configureAudioSession];
	_wantsPlayback = YES;
	if (_player && _currentItem && _currentItem.status == AVPlayerItemStatusReadyToPlay) {
		[_player play];
		[self startProgressTimer];
		self.state = RRAudioStatePlaying;
	} else {
		NSUInteger gen = ++_playGeneration;
		_playStartTime = CFAbsoluteTimeGetCurrent();
		[self startStreamURL:_currentStation.streamURL isHLS:_currentStation.hls generation:gen isRetry:YES];
	}
}

- (void)togglePlayPause {
	if (_state == RRAudioStatePlaying || _state == RRAudioStateBuffering || _state == RRAudioStateReconnecting) {
		[self pause];
	} else {
		[self resume];
	}
}

- (void)stop {
	_playGeneration++;
	_wantsPlayback = NO;
	[self stopProgressTimer];
	[self detachItemObservers];
	if (_player) {
		[_player pause];
		[_player setRate:0.0];
		[_player replaceCurrentItemWithPlayerItem:nil];
	}
	_currentItem = nil;
	if (_activeRelayToken) {
		[[RRStreamRelay sharedRelay] invalidateToken:_activeRelayToken];
		_activeRelayToken = nil;
	}
	self.currentStreamTitle = nil;
	self.lastErrorMessage = nil;
	self.state = RRAudioStateIdle;
}

- (void)playNext {
	if ([self.playlist count] == 0) return;
	NSInteger next = (self.currentPlaylistIndex + 1) % (NSInteger)[self.playlist count];
	self.currentPlaylistIndex = next;
	[self playStation:self.playlist[next]];
}

- (void)playPrevious {
	if ([self.playlist count] == 0) return;
	NSInteger prev = self.currentPlaylistIndex - 1;
	if (prev < 0) prev = (NSInteger)[self.playlist count] - 1;
	self.currentPlaylistIndex = prev;
	[self playStation:self.playlist[prev]];
}

#pragma mark - Interruptions & Remote Control

- (void)handleAudioInterruption:(NSNotification *)note {
	NSNumber *typeNum = note.userInfo[AVAudioSessionInterruptionTypeKey];
	if (!typeNum) return;
	AVAudioSessionInterruptionType type = (AVAudioSessionInterruptionType)[typeNum unsignedIntegerValue];
	if (type == AVAudioSessionInterruptionTypeBegan) {
		_wasPlayingBeforeInterruption = _wantsPlayback;
		_audioSessionActive = NO;
		if (_wantsPlayback) [self pause];
	} else if (type == AVAudioSessionInterruptionTypeEnded) {
		NSNumber *optNum = note.userInfo[AVAudioSessionInterruptionOptionKey];
		if (_wasPlayingBeforeInterruption && optNum && ([optNum unsignedIntegerValue] & AVAudioSessionInterruptionOptionShouldResume)) {
			[self resume];
		}
		_wasPlayingBeforeInterruption = NO;
	}
}

- (void)handleRouteChange:(NSNotification *)note {
	NSNumber *reasonNum = note.userInfo[AVAudioSessionRouteChangeReasonKey];
	if (!reasonNum) return;
	if ([reasonNum unsignedIntegerValue] == AVAudioSessionRouteChangeReasonOldDeviceUnavailable) {
		if (_wantsPlayback) {
			[[RRLogger sharedLogger] logLine:@"headphones unplugged -> pausing playback"];
			[self pause];
		}
	}
}

- (void)updateNowPlayingArtwork:(UIImage *)artwork {
	_nowPlayingArtwork = artwork;
	[self updateNowPlayingInfo];
}

- (void)updateNowPlayingInfo {
	if (!_currentStation || _state == RRAudioStateIdle) {
		[[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:nil];
		return;
	}
	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	NSString *title = ([_currentStreamTitle length] > 0) ? _currentStreamTitle : _currentStation.name;
	info[MPMediaItemPropertyTitle] = title ?: @"RetroRadio";
	info[MPMediaItemPropertyArtist] = _currentStation.name ?: @"RetroRadio";
	info[MPMediaItemPropertyAlbumTitle] = [_currentStation qualitySummary] ?: @"LIVE";
	info[MPNowPlayingInfoPropertyPlaybackRate] = (_state == RRAudioStatePlaying) ? @(1.0) : @(0.0);
	if (_nowPlayingArtwork) {
		MPMediaItemArtwork *art = [[MPMediaItemArtwork alloc] initWithImage:_nowPlayingArtwork];
		if (art) info[MPMediaItemPropertyArtwork] = art;
	}
	[[MPNowPlayingInfoCenter defaultCenter] setNowPlayingInfo:info];
}

- (void)handleRemoteControlEvent:(UIEvent *)event {
	if (!event || event.type != UIEventTypeRemoteControl) return;
	switch (event.subtype) {
		case UIEventSubtypeRemoteControlPlay: [self resume]; break;
		case UIEventSubtypeRemoteControlPause: [self pause]; break;
		case UIEventSubtypeRemoteControlTogglePlayPause: [self togglePlayPause]; break;
		case UIEventSubtypeRemoteControlStop: [self stop]; break;
		case UIEventSubtypeRemoteControlNextTrack: [self playNext]; break;
		case UIEventSubtypeRemoteControlPreviousTrack: [self playPrevious]; break;
		default: break;
	}
}

#pragma mark - Sleep Timer

- (void)setSleepTimerMinutes:(NSInteger)minutes {
	[_sleepTimer invalidate];
	_sleepTimer = nil;
	if (minutes <= 0) {
		self.sleepTimerRemainingSeconds = 0;
		[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineSleepTimerDidChangeNotification object:self];
		return;
	}
	self.sleepTimerRemainingSeconds = minutes * 60;
	_sleepTimer = [NSTimer timerWithTimeInterval:1.0 target:self selector:@selector(onSleepTick) userInfo:nil repeats:YES];
	[[NSRunLoop mainRunLoop] addTimer:_sleepTimer forMode:NSRunLoopCommonModes];
	[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineSleepTimerDidChangeNotification object:self];
}

- (void)onSleepTick {
	if (self.sleepTimerRemainingSeconds <= 1) {
		[_sleepTimer invalidate];
		_sleepTimer = nil;
		self.sleepTimerRemainingSeconds = 0;
		[[RRLogger sharedLogger] logLine:@"sleep timer expired -> stopping playback"];
		[self stop];
		[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineSleepTimerDidChangeNotification object:self];
		return;
	}
	self.sleepTimerRemainingSeconds -= 1;
	[[NSNotificationCenter defaultCenter] postNotificationName:RRAudioEngineSleepTimerDidChangeNotification object:self];
}

@end
