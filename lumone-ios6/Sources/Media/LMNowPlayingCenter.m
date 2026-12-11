#import "LMNowPlayingCenter.h"
#import "LMTrack.h"
#import "LMImageLoader.h"
#import "LMDiagnostics.h"
#import "LMDefines.h"
#import <MediaPlayer/MediaPlayer.h>
#import <AVFoundation/AVFoundation.h>

@interface LMNowPlayingCenter ()
@property (nonatomic, strong) dispatch_queue_t queue;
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
	NSMutableDictionary *info = [NSMutableDictionary dictionary];
	info[MPMediaItemPropertyTitle] = track.name ?: @"";
	info[MPMediaItemPropertyArtist] = track.artist ?: @"";
	info[MPMediaItemPropertyAlbumTitle] = track.album ?: @"";
	if (track.durationMs > 0) {
		info[MPMediaItemPropertyPlaybackDuration] = @(track.durationMs / 1000.0);
	}
	info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = @(currentTime);
	info[MPNowPlayingInfoPropertyPlaybackRate] = @(rate);
	[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = info;

	if (coverURL != nil) {
		// Lazily attach a 400px cover; never blocks the player.
		[[LMImageLoader shared] loadLargeImageWithURL:coverURL completion:^(UIImage *image) {
			if (image == nil) return;
			MPMediaItemArtwork *artwork = [[MPMediaItemArtwork alloc] initWithImage:image];
			dispatch_async(self.queue, ^{
				NSMutableDictionary *cur = [[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo mutableCopy];
				if (cur == nil) cur = [NSMutableDictionary dictionary];
				cur[MPMediaItemPropertyArtwork] = artwork;
				[MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo = cur;
			});
		}];
	}
}

- (void)clear {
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
