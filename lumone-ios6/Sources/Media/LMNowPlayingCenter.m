#import "LMNowPlayingCenter.h"
#import "LMTrack.h"
#import "LMImageLoader.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>

@interface LMNowPlayingCenter ()
@property (nonatomic, strong) dispatch_queue_t queue;
@property (nonatomic, copy) NSString *currentTrackKey;
@end

@implementation LMNowPlayingCenter

+ (instancetype)shared {
	static LMNowPlayingCenter *shared = nil;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[LMNowPlayingCenter alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_queue = dispatch_queue_create("com.lumone.ios6.nowplaying", NULL);
	}
	return self;
}

- (void)activateAudioSession {
	NSError *error = nil;
	AVAudioSession *session = [AVAudioSession sharedInstance];
	[session setCategory:AVAudioSessionCategoryPlayback error:&error];
	[session setActive:YES error:&error];
	if (error != nil) {
		LMLog(@"nowplaying: audio session error %@", [error localizedDescription]);
	} else {
		LMLog(@"nowplaying: audio session active (playback)");
	}
}

- (void)updateWithTrack:(LMTrack *)track
			currentTime:(NSTimeInterval)currentTime
				   rate:(float)rate
			   coverURL:(NSURL *)coverURL {
	if (track == nil) {
		[self clear];
		return;
	}
	NSString *trackKey = [track globalKey] ?: (track.name ?: @"");
	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	info[MPMediaItemPropertyTitle] = track.name ?: @"";
	info[MPMediaItemPropertyArtist] = track.artist ?: @"";
	info[MPMediaItemPropertyAlbumTitle] = track.album ?: @"";
	if (track.durationMs > 0) {
		info[MPMediaItemPropertyPlaybackDuration] = @(track.durationMs / 1000.0);
	}
	info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(currentTime);
	info[MPNowPlayingInfoPropertyPlaybackRate] = @(rate);
	// Setting nowPlayingInfo replaces the whole dictionary, so every update
	// (pause, seek, rate change) used to wipe the lock-screen artwork. Carry the
	// current cover over unless this is a different track.
	NSDictionary *current = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo;
	if ([trackKey isEqualToString:(self.currentTrackKey ?: @"")]) {
		id artwork = [current objectForKey:MPMediaItemPropertyArtwork];
		if (artwork != nil) {
			info[MPMediaItemPropertyArtwork] = artwork;
		}
	}
	self.currentTrackKey = trackKey;
	[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;

	if (coverURL != nil) {
		// Lazily attach a 400px cover; never blocks the player.
		__weak LMNowPlayingCenter *weakSelf = self;
		[[LMImageLoader shared] loadLargeImageWithURL:coverURL completion:^(UIImage *image) {
			LMNowPlayingCenter *self_ = weakSelf;
			if (self_ == nil || image == nil) return;
			MPMediaItemArtwork *artwork = [[MPMediaItemArtwork alloc] initWithImage:image];
			dispatch_async(self_.queue, ^{
				// The track may have changed while the cover decoded: only apply
				// the artwork if this reply still belongs to the current track,
				// otherwise a slow cover stomps the newer one (out-of-order).
				LMNowPlayingCenter *self2 = weakSelf;
				if (self2 == nil) return;
				if (![trackKey isEqualToString:(self2.currentTrackKey ?: @"")]) return;
				NSMutableDictionary *cur = [[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo mutableCopy];
				if (cur == nil) cur = [NSMutableDictionary dictionary];
				cur[MPMediaItemPropertyArtwork] = artwork;
				[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = cur;
			});
		}];
	}
}

- (void)clear {
	self.currentTrackKey = nil;
	[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = nil;
}

- (void)startRemoteControl {
	[[UIApplication sharedApplication] beginReceivingRemoteControlEvents];
	LMLog(@"nowplaying: remote control enabled");
}

- (BOOL)handleRemoteControlEvent:(UIEvent *)event {
	if (event.type != UIEventTypeRemoteControl) {
		return NO;
	}
	switch (event.subtype) {
		case UIEventSubtypeRemoteControlPlay:
		case UIEventSubtypeRemoteControlPause:
		case UIEventSubtypeRemoteControlTogglePlayPause:
			if (self.onPlayPause) self.onPlayPause();
			return YES;
		case UIEventSubtypeRemoteControlNextTrack:
			if (self.onNext) self.onNext();
			return YES;
		case UIEventSubtypeRemoteControlPreviousTrack:
			if (self.onPrev) self.onPrev();
			return YES;
		default:
			return NO;
	}
}

@end
