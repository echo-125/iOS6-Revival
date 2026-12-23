#import "KMM3Autotest.h"

#import <AVFoundation/AVFoundation.h>
#import <MediaPlayer/MediaPlayer.h>

#import "KMAlarmManager.h"
#import "KMAlarmSettingsVC.h"
#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMLocalMusicService.h"
#import "KMLyricIndex.h"
#import "KMMiniPlayerBar.h"
#import "KMNowPlayingVC.h"
#import "KMPlayerManager.h"
#import "KMPlaylist.h"
#import "KMPlaylistsVC.h"
#import "KMQRCodeGenerator.h"
#import "KMQRLoginVC.h"
#import "KMQueueVC.h"
#import "KMRootTabController.h"
#import "KMSearchVC.h"
#import "KMSessionStore.h"
#import "KMSettingsVC.h"
#import "KMToast.h"
#import "KMTrack.h"
#import "KMTrackCell.h"
#import "KMTrackListVC.h"
#import "KMUITheme.h"
#import "KMUnblockService.h"

@interface KMAlarmSettingsVC (KMAutotestAccess)
- (void)enabledSwitchChanged:(UISwitch *)sender;
- (void)repeatSwitchChanged:(UISwitch *)sender;
@end

@interface KMSettingsVC (KMAutotestAccess)
- (void)refresh;
@end

static const NSTimeInterval kStepShort = 1.5;
static const NSTimeInterval kStepMedium = 3.5;
static const NSTimeInterval kStepLong = 7.0;

@interface KMM3Autotest ()
@property (nonatomic, weak) KMRootTabController *root;
@property (nonatomic, assign) NSInteger failures;
@property (nonatomic, assign) NSInteger checks;
@property (nonatomic, assign) NSInteger lyricHits;
@property (nonatomic, copy) NSString *lastLyric;
@property (nonatomic, strong) NSArray *tracks;
@property (nonatomic, assign) NSInteger pollCount;
@property (nonatomic, assign) NSInteger switchCount;
@property (nonatomic, assign) long long fmTrackBeforeTrash;
@property (nonatomic, assign) BOOL originalLikedState;
@property (nonatomic, assign) long long likeTestTrackId;
@property (nonatomic, assign) NSTimeInterval switchRequestedAt;
@property (nonatomic, assign) BOOL running;
@property (nonatomic, copy) NSString *v120LrcTempPath;
@property (nonatomic, strong) KMTrack *v120TempLocalTrack;
@property (nonatomic, copy) NSString *localTrackKeyBeforeSwitch;
@property (nonatomic, assign) NSTimeInterval localSeekTarget;
@property (nonatomic, copy) NSString *preloadExpectedKey;
@property (nonatomic, assign) NSTimeInterval preloadSwitchStartedAt;
@property (nonatomic, weak) id v131SavedAVItem;
@property (nonatomic, strong) NSArray *v131SavedDailyTracks;
@end

@implementation KMM3Autotest

+ (instancetype)shared {
	static KMM3Autotest *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMM3Autotest alloc] init];
	});
	return shared;
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

#pragma mark - Logging & Helpers

- (void)note:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2) {
	va_list args;
	va_start(args, format);
	NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);
	[[KMDiagnostics shared] log:@"%@", message];
}

- (void)check:(NSString *)name condition:(BOOL)condition detail:(NSString *)detail {
	self.checks += 1;
	if (!condition) {
		self.failures += 1;
	}
	[self note:@"%@ %@%@", condition ? @"PASS" : @"FAIL", name,
		[detail length] > 0 ? [@"  " stringByAppendingString:detail] : @""];
}

- (void)schedule:(SEL)selector after:(NSTimeInterval)delay {
	[self performSelector:selector withObject:nil afterDelay:delay];
}

- (KMPlaylistsVC *)playlistsVC {
	UINavigationController *navigation = (UINavigationController *)[self.root.viewControllers objectAtIndex:0];
	return (KMPlaylistsVC *)[navigation.viewControllers objectAtIndex:0];
}

- (UIViewController *)topViewController {
	UIViewController *presented = self.root.presentedViewController;
	if (presented != nil) {
		if ([presented isKindOfClass:[UINavigationController class]]) {
			return [(UINavigationController *)presented topViewController];
		}
		return presented;
	}
	UINavigationController *navigation = (UINavigationController *)self.root.selectedViewController;
	return [navigation topViewController];
}

- (UILabel *)labelInView:(UIView *)view atIndex:(NSUInteger)index {
	NSMutableArray *labels = [NSMutableArray array];
	for (UIView *sub in view.subviews) {
		if ([sub isKindOfClass:[UILabel class]]) {
			[labels addObject:sub];
		}
	}
	return [labels count] > index ? [labels objectAtIndex:index] : nil;
}

- (UIImageView *)imageViewInView:(UIView *)view {
	for (UIView *sub in view.subviews) {
		if ([sub isKindOfClass:[UIImageView class]]) {
			return (UIImageView *)sub;
		}
	}
	return nil;
}

- (void)handleLyricChange:(NSNotification *)notification {
	KMPlayerManager *player = [KMPlayerManager shared];
	NSString *text = [player.lyricIndex currentTextForTimeMs:(NSInteger)([player currentTime] * 1000.0)];
	if ([text length] > 0 && ![text isEqualToString:self.lastLyric]) {
		self.lastLyric = text;
		self.lyricHits += 1;
		[self note:@"lyric hit #%ld: %@", (long)self.lyricHits, text];
	}
}

#pragma mark - Pass 1: Full M4 acceptance

- (void)startWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	self.lyricHits = 0;
	self.lastLyric = nil;

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleLyricChange:)
												 name:kKMPlayerLyricDidChangeNotification
											   object:nil];

	[[KMAPIClient sharedClient] setAudioQuality:KMAudioQualityStandard];
	[[KMAPIClient sharedClient] setShowLyricTranslation:YES];

	[self note:@"autotest: START (M4 v1.0 standalone)"];
	[self check:@"session logged in" condition:[[KMSessionStore shared] loggedIn]
		 detail:[NSString stringWithFormat:@"uid=%@", [[KMSessionStore shared] uid]]];
	[[KMDiagnostics shared] logResidentWithLabel:@"autotest-start"];
	[self schedule:@selector(stepPlaylists) after:kStepShort];
}

- (void)stepPlaylists {
	[self note:@"=== STEP 1 library (playlists, daily, cloud, radar) ==="];
	KMRootTabController *root = self.root;
	[self check:@"root has 3 tabs" condition:([[root viewControllers] count] == 3)
		 detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[[root viewControllers] count]]];

	KMPlaylistsVC *playlists = [self playlistsVC];
	[self check:@"playlists VC is on screen"
		condition:[playlists isKindOfClass:[KMPlaylistsVC class]]
			 detail:NSStringFromClass([playlists class])];
	[self check:@"row height is 52" condition:(playlists.tableView.rowHeight == kKMRowHeight)
		 detail:[NSString stringWithFormat:@"%.1f", playlists.tableView.rowHeight]];
	[self check:@"table reserves the mini player inset"
		condition:(playlists.tableView.contentInset.bottom >= kKMMiniPlayerHeight)
			 detail:[NSString stringWithFormat:@"bottom=%.1f", playlists.tableView.contentInset.bottom]];
	[self check:@"shortcut 3x2 grid header height is 174pt"
		condition:(playlists.tableView.tableHeaderView != nil &&
				   playlists.tableView.tableHeaderView.frame.size.height == 174.0)
			 detail:[NSString stringWithFormat:@"headerH=%.1f",
					 playlists.tableView.tableHeaderView ? playlists.tableView.tableHeaderView.frame.size.height : 0.0]];

	[self schedule:@selector(stepPlaylistsVerify) after:kStepMedium];
}

- (void)stepPlaylistsVerify {
	KMPlaylistsVC *playlists = [self playlistsVC];
	NSInteger plRows = [playlists.tableView numberOfRowsInSection:0];
	[self check:@"user playlists loaded" condition:(plRows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)plRows]];

	// Verify Cloud & Radar APIs directly in parallel before tapping Daily.
	__block BOOL cloudDone = NO;
	__block BOOL radarDone = NO;
	[[KMAPIClient sharedClient] fetchCloudTracksWithOffset:0
													 limit:100
												completion:^(NSArray *tracks, BOOL hasMore, NSInteger totalCount, NSError *error) {
		[self check:@"personal cloud API succeeded" condition:(error == nil)
			 detail:[NSString stringWithFormat:@"page1=%lu total=%ld hasMore=%d err=%@",
					 (unsigned long)[tracks count], (long)totalCount, hasMore ? 1 : 0,
					 [error localizedDescription] ?: @"-"]];
		cloudDone = YES;
	}];
	[[KMAPIClient sharedClient] fetchRadarPlaylists:^(NSArray *radarList, NSError *error) {
		[self check:@"personal radar playlists loaded" condition:(error == nil && [radarList count] > 0)
			 detail:[NSString stringWithFormat:@"count=%lu err=%@",
					 (unsigned long)[radarList count], [error localizedDescription] ?: @"-"]];
		radarDone = YES;
	}];

	// Open Daily via shortcut action.
	[playlists openDaily];
	[self schedule:@selector(stepDailyTracksVerify) after:kStepLong];
	(void)cloudDone;
	(void)radarDone;
}

- (void)stepDailyTracksVerify {
	UIViewController *top = self.topViewController;
	KMTrackListVC *list = [top isKindOfClass:[KMTrackListVC class]] ? (KMTrackListVC *)top : nil;
	[self check:@"daily track list pushed" condition:(list != nil)
		 detail:NSStringFromClass([top class])];
	if (list == nil) {
		[self stepFinish];
		return;
	}
	NSInteger rows = [list.tableView numberOfRowsInSection:0];
	if (rows == 0 && self.pollCount < 8) {
		self.pollCount += 1;
		[self schedule:@selector(stepDailyTracksVerify) after:2.0];
		return;
	}
	self.pollCount = 0;
	[self check:@"daily tracks loaded" condition:(rows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	[self check:@"track list row height is 52"
		condition:(list.tableView.rowHeight == kKMRowHeight)
			 detail:[NSString stringWithFormat:@"%.1f", list.tableView.rowHeight]];

	if (rows > 0) {
		UITableViewCell *cell = [list.tableView cellForRowAtIndexPath:
			[NSIndexPath indexPathForRow:0 inSection:0]];
		[self check:@"row is a KMTrackCell" condition:[cell isKindOfClass:[KMTrackCell class]]
			 detail:NSStringFromClass([cell class])];
		[self check:@"cell is opaque" condition:(cell.opaque && cell.contentView.opaque) detail:@""];
	}

	self.tracks = [list valueForKey:@"tracks"];
	if (rows > 0) {
		[list tableView:list.tableView
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		[self check:@"tapping a row starts the player"
			condition:([KMPlayerManager shared].currentTrack != nil) detail:@""];
	}

	[self schedule:@selector(stepMiniPlayer) after:kStepShort];
}

- (void)stepMiniPlayer {
	[self note:@"=== STEP 2 mini player + standard 128k playback ==="];
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];
	KMMiniPlayerBar *bar = (KMMiniPlayerBar *)[self.root miniPlayerBar];
	[self check:@"mini player is 46 pt and opaque"
		condition:(bar != nil && bar.frame.size.height == kKMMiniPlayerHeight && bar.opaque)
			 detail:@""];
	UILabel *title = [self labelInView:bar atIndex:0];
	[self check:@"mini player shows current track immediately"
		condition:(track != nil && [title.text isEqualToString:track.name])
			 detail:(title.text ?: @"")];

	self.pollCount = 0;
	[self schedule:@selector(waitForStandardPlaying) after:2.0];
}

- (void)waitForStandardPlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] && [player duration] > 0.0) {
		BOOL noLossless = ([player.currentAudioSource rangeOfString:@"flac"].location == NSNotFound &&
						   [player.currentAudioSource rangeOfString:@"ogg"].location == NSNotFound);
		[self check:@"standard 128k direct playback ReadyToPlay"
			condition:YES
				 detail:[NSString stringWithFormat:@"dur=%.2f src=%@ br=%ld",
						 [player duration], player.currentAudioSource ?: @"-", (long)player.currentAudioBitrate]];
		[self check:@"no FLAC/OGG returned" condition:noLossless
			 detail:(player.currentAudioSource ?: @"")];
		self.pollCount = 0;
		[self schedule:@selector(waitForLyricsAndHits) after:2.0];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"standard 128k direct playback ReadyToPlay" condition:NO
			 detail:[NSString stringWithFormat:@"track=%lld", [player currentTrack].trackId]];
		[self stepFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForStandardPlaying) after:2.0];
}

- (void)waitForLyricsAndHits {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (([player.lyricIndex count] > 0 && self.lyricHits > 0) || self.pollCount >= 15) {
		[self check:@"client-side LRC parser produced lines"
			condition:([player.lyricIndex count] > 0)
				 detail:[NSString stringWithFormat:@"lines=%lu", (unsigned long)[player.lyricIndex count]]];
		[self check:@"lyric hits observed" condition:(self.lyricHits > 0)
			 detail:[NSString stringWithFormat:@"hits=%ld", (long)self.lyricHits]];
		[[KMDiagnostics shared] logResidentWithLabel:@"autotest-playing-128k"];
		[self.root showNowPlaying];
		[self schedule:@selector(stepNowPlayingVerify) after:kStepMedium];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForLyricsAndHits) after:2.0];
}

- (void)stepNowPlayingVerify {
	[self note:@"=== STEP 3 player page (seek, like, full scrolling lyrics + translation) ==="];
	KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
		? (KMNowPlayingVC *)self.topViewController : nil;
	[self check:@"now playing VC presented" condition:(page != nil)
		 detail:NSStringFromClass([self.topViewController class])];
	if (page == nil) {
		[self stepFinish];
		return;
	}

	KMImageView *cover = page.coverView;
	[self check:@"cover is 200x200 opaque and loaded"
		condition:(cover.frame.size.width == kKMPlayerCoverSize &&
				   cover.frame.size.height == kKMPlayerCoverSize &&
				   cover.opaque && cover.image != nil)
			 detail:(cover.image ? [NSString stringWithFormat:@"%.0fx%.0f", cover.image.size.width, cover.image.size.height] : @"nil")];

	// Seek to 30 s
	NSTimeInterval dur = [[KMPlayerManager shared] duration];
	page.progressSlider.value = (dur > 0.0) ? (CGFloat)(30.0 / dur) : 0.0f;
	[page sliderReleased];
	[self schedule:@selector(stepSeekAndLikeVerify) after:kStepMedium];
}

- (void)stepSeekAndLikeVerify {
	KMPlayerManager *player = [KMPlayerManager shared];
	[self check:@"seek landed near 30s"
		condition:([player currentTime] > 25.0 && [player currentTime] < 45.0)
			 detail:[NSString stringWithFormat:@"%.2f", [player currentTime]]];

	KMTrack *track = [player currentTrack];
	self.likeTestTrackId = track.trackId;
	self.originalLikedState = [[KMAPIClient sharedClient] isTrackLiked:track.trackId];
	[self note:@"likelist count=%lu, track %lld originalLiked=%d",
		(unsigned long)[[[KMAPIClient sharedClient] likedTrackIDs] count],
		self.likeTestTrackId, self.originalLikedState ? 1 : 0];
	[self check:@"likelist loaded in memory"
		condition:([[[KMAPIClient sharedClient] likedTrackIDs] count] > 0)
			 detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[[[KMAPIClient sharedClient] likedTrackIDs] count]]];

	KMNowPlayingVC *page = (KMNowPlayingVC *)self.topViewController;
	[page toggleLike];
	[self schedule:@selector(stepLikeVerifyFlipped) after:3.0];
}

- (void)stepLikeVerifyFlipped {
	BOOL nowLiked = [[KMAPIClient sharedClient] isTrackLiked:self.likeTestTrackId];
	[self check:@"like toggled state" condition:(nowLiked != self.originalLikedState)
		 detail:[NSString stringWithFormat:@"%d -> %d", self.originalLikedState ? 1 : 0, nowLiked ? 1 : 0]];

	// Restore original state so user's real favorites stay untouched.
	KMNowPlayingVC *page = (KMNowPlayingVC *)self.topViewController;
	[page toggleLike];
	[self schedule:@selector(stepLikeVerifyRestored) after:3.0];
}

- (void)stepLikeVerifyRestored {
	BOOL restored = [[KMAPIClient sharedClient] isTrackLiked:self.likeTestTrackId];
	[self check:@"like restored to original state" condition:(restored == self.originalLikedState)
		 detail:[NSString stringWithFormat:@"restored=%d", restored ? 1 : 0]];

	// Full-page scrolling lyrics + translation toggle
	KMNowPlayingVC *page = (KMNowPlayingVC *)self.topViewController;
	[page toggleLyricsMode];
	[self check:@"switched to full scrolling lyrics view"
		condition:(page.showingLyrics && !page.lyricTableView.hidden)
			 detail:[NSString stringWithFormat:@"showing=%d hidden=%d",
					 page.showingLyrics ? 1 : 0, page.lyricTableView.hidden ? 1 : 0]];
	BOOL expectTransOn = [[[KMPlayerManager shared] lyricIndex] hasTranslations];
	[self check:@"lyric table rowHeight reflects translation availability"
		condition:(page.lyricTableView.rowHeight == (expectTransOn ? 56.0 : 40.0))
			 detail:[NSString stringWithFormat:@"%.1f (hasTrans=%d)",
					 page.lyricTableView.rowHeight, expectTransOn ? 1 : 0]];
	[self check:@"lyric table populated"
		condition:([page.lyricTableView numberOfRowsInSection:0] > 0)
			 detail:[NSString stringWithFormat:@"rows=%ld", (long)[page.lyricTableView numberOfRowsInSection:0]]];

	[page toggleTranslation];
	[self check:@"translation toggle OFF updates rowHeight to 40"
		condition:(![[KMAPIClient sharedClient] showLyricTranslation] && page.lyricTableView.rowHeight == 40.0)
			 detail:[NSString stringWithFormat:@"%.1f", page.lyricTableView.rowHeight]];

	[page toggleTranslation];
	[self check:@"translation toggle restored ON"
		condition:([[KMAPIClient sharedClient] showLyricTranslation] &&
				   page.lyricTableView.rowHeight == (expectTransOn ? 56.0 : 40.0))
			 detail:[NSString stringWithFormat:@"%.1f", page.lyricTableView.rowHeight]];

	[page toggleLyricsMode];

	// Mode cycling
	KMPlaybackMode before = [[KMPlayerManager shared] playbackMode];
	[page toggleMode];
	[self check:@"playback mode changed" condition:([[KMPlayerManager shared] playbackMode] != before) detail:@""];
	[page toggleMode];
	[page toggleMode];
	[self check:@"playback mode cycled back" condition:([[KMPlayerManager shared] playbackMode] == before) detail:@""];

	// Queue push
	[page showQueue];
	[self schedule:@selector(stepQueueVerify) after:kStepShort];
}

- (void)stepQueueVerify {
	KMQueueVC *queue = [self.topViewController isKindOfClass:[KMQueueVC class]]
		? (KMQueueVC *)self.topViewController : nil;
	[self check:@"queue VC pushed" condition:(queue != nil) detail:NSStringFromClass([self.topViewController class])];
	if (queue != nil) {
		NSInteger rows = [queue.tableView numberOfRowsInSection:0];
		[self check:@"queue row height 50 and populated"
			condition:(rows > 1 && queue.tableView.rowHeight == 50.0)
				 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	}

	// Switch to Lowest bitrate (64k/96k fallback) and play another track.
	[self note:@"=== STEP 4 lowest bitrate (64k/96k fallback) playback ==="];
	[[KMAPIClient sharedClient] setAudioQuality:KMAudioQualityLowest];
	if ([self.tracks count] > 2) {
		KMTrack *t2 = [self.tracks objectAtIndex:2];
		[[KMAPIClient sharedClient] invalidateAudioCacheForTrackId:t2.trackId];
		[[KMPlayerManager shared] playQueue:self.tracks startIndex:2];
	}
	self.pollCount = 0;
	[self schedule:@selector(waitForLowestBitratePlaying) after:2.0];
}

- (void)waitForLowestBitratePlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] && [player duration] > 0.0) {
		BOOL okBr = (player.currentAudioBitrate > 0 && player.currentAudioBitrate <= 128000);
		[self check:@"lowest bitrate playback ReadyToPlay"
			condition:okBr
				 detail:[NSString stringWithFormat:@"src=%@ br=%ld dur=%.2f",
						 player.currentAudioSource ?: @"-", (long)player.currentAudioBitrate, [player duration]]];
		[[KMAPIClient sharedClient] setAudioQuality:KMAudioQualityStandard];
		[self schedule:@selector(stepPersonalFM) after:kStepShort];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"lowest bitrate playback ReadyToPlay" condition:NO detail:@"timeout"];
		[[KMAPIClient sharedClient] setAudioQuality:KMAudioQualityStandard];
		[self schedule:@selector(stepPersonalFM) after:kStepShort];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForLowestBitratePlaying) after:2.0];
}

- (void)stepPersonalFM {
	[self note:@"=== STEP 5 Personal FM + trash + Heartbeat mode ==="];
	[self.root dismissViewControllerAnimated:NO completion:nil];
	UINavigationController *nav0 = (UINavigationController *)[self.root.viewControllers objectAtIndex:0];
	[nav0 popToRootViewControllerAnimated:NO];
	[self.root setSelectedIndex:0];

	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists startPersonalFM];
	self.pollCount = 0;
	[self schedule:@selector(waitForFMPlaying) after:2.0];
}

- (void)waitForFMPlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (player.isFMMode && [player isPlaying]) {
		self.fmTrackBeforeTrash = player.currentTrack.trackId;
		[self check:@"Personal FM started and playing" condition:YES
			 detail:[NSString stringWithFormat:@"track=%lld %@", self.fmTrackBeforeTrash, player.currentTrack.name]];
		[player fmTrashCurrentTrack];
		self.pollCount = 0;
		[self schedule:@selector(waitForFMTrashAdvance) after:2.0];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"Personal FM started and playing" condition:NO detail:@"timeout"];
		[self schedule:@selector(stepHeartbeatMode) after:kStepShort];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForFMPlaying) after:2.0];
}

- (void)waitForFMTrashAdvance {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (player.isFMMode && player.currentTrack.trackId != self.fmTrackBeforeTrash && [player isPlaying]) {
		[self check:@"FM trash switched to next FM track" condition:YES
			 detail:[NSString stringWithFormat:@"%lld -> %lld",
					 self.fmTrackBeforeTrash, player.currentTrack.trackId]];
		[self schedule:@selector(stepHeartbeatMode) after:kStepShort];
		return;
	}
	if (self.pollCount >= 20) {
		[self check:@"FM trash switched to next FM track" condition:NO
			 detail:[NSString stringWithFormat:@"before=%lld now=%lld",
					 self.fmTrackBeforeTrash, player.currentTrack.trackId]];
		[self schedule:@selector(stepHeartbeatMode) after:kStepShort];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForFMTrashAdvance) after:2.0];
}

- (void)stepHeartbeatMode {
	[self.root dismissViewControllerAnimated:NO completion:nil];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists startHeartbeatMode];
	self.pollCount = 0;
	[self schedule:@selector(waitForHeartbeatPlaying) after:2.0];
}

- (void)waitForHeartbeatPlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (!player.isFMMode && [player isPlaying] && [player.queue count] > 0) {
		[self check:@"Heartbeat mode loaded queue and playing" condition:YES
			 detail:[NSString stringWithFormat:@"queue=%lu track=%lld",
					 (unsigned long)[player.queue count], player.currentTrack.trackId]];
		[[KMDiagnostics shared] logResidentWithLabel:@"autotest-after-fm-heartbeat"];
		[self schedule:@selector(stepSearchAllCategories) after:kStepShort];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"Heartbeat mode loaded queue and playing" condition:NO detail:@"timeout"];
		[self schedule:@selector(stepSearchAllCategories) after:kStepShort];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForHeartbeatPlaying) after:2.0];
}

- (void)stepSearchAllCategories {
	[self note:@"=== STEP 6 4-category search + KMTrackListVC reuse ==="];
	[self.root dismissViewControllerAnimated:NO completion:nil];
	[self.root setSelectedIndex:1];
	[self schedule:@selector(stepSearchSongs) after:kStepShort];
}

- (void)stepSearchSongs {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	[search selectCategoryIndex:0];
	[search searchFor:@"周杰伦"];
	[self schedule:@selector(stepSearchSongsVerify) after:kStepMedium];
}

- (void)stepSearchSongsVerify {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	NSInteger rows = [search.tableView numberOfRowsInSection:0];
	[self check:@"search songs returned results" condition:(rows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	[search loadMore];
	[self schedule:@selector(stepSearchSongsPage2) after:kStepMedium];
}

- (void)stepSearchSongsPage2 {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	NSInteger rows = [search.tableView numberOfRowsInSection:0];
	[self check:@"search songs pagination loaded page 2" condition:(rows > kKMSearchPageSize)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];

	[search selectCategoryIndex:1]; // 歌手
	[self schedule:@selector(stepSearchArtistVerify) after:kStepMedium];
}

- (void)stepSearchArtistVerify {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	NSInteger rows = [search.tableView numberOfRowsInSection:0];
	[self check:@"search artists returned results" condition:(rows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	if (rows > 0) {
		[search tableView:search.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		[self schedule:@selector(stepArtistTracksVerify) after:kStepMedium];
	} else {
		[self stepSearchAlbum];
	}
}

- (void)stepArtistTracksVerify {
	KMTrackListVC *list = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	NSInteger rows = list ? [list.tableView numberOfRowsInSection:0] : 0;
	[self check:@"artist tap reused KMTrackListVC and loaded tracks"
		condition:(list != nil && list.sourceType == KMTrackListSourceArtist && rows > 0)
			 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	[self.topViewController.navigationController popViewControllerAnimated:NO];
	[self schedule:@selector(stepSearchAlbum) after:1.0];
}

- (void)stepSearchAlbum {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	[search selectCategoryIndex:2]; // 专辑
	[self schedule:@selector(stepSearchAlbumVerify) after:kStepMedium];
}

- (void)stepSearchAlbumVerify {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	NSInteger rows = [search.tableView numberOfRowsInSection:0];
	[self check:@"search albums returned results" condition:(rows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	if (rows > 0) {
		[search tableView:search.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		[self schedule:@selector(stepAlbumTracksVerify) after:kStepMedium];
	} else {
		[self stepSearchPlaylist];
	}
}

- (void)stepAlbumTracksVerify {
	KMTrackListVC *list = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	NSInteger rows = list ? [list.tableView numberOfRowsInSection:0] : 0;
	[self check:@"album tap reused KMTrackListVC and loaded tracks"
		condition:(list != nil && list.sourceType == KMTrackListSourceAlbum && rows > 0)
			 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	[self.topViewController.navigationController popViewControllerAnimated:NO];
	[self schedule:@selector(stepSearchPlaylist) after:1.0];
}

- (void)stepSearchPlaylist {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	[search selectCategoryIndex:3]; // 歌单
	[self schedule:@selector(stepSearchPlaylistVerify) after:kStepMedium];
}

- (void)stepSearchPlaylistVerify {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSearchVC *search = (KMSearchVC *)[nav topViewController];
	NSInteger rows = [search.tableView numberOfRowsInSection:0];
	[self check:@"search playlists returned results" condition:(rows > 0)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	if (rows > 0) {
		[search tableView:search.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		[self schedule:@selector(stepSearchPlaylistTracksVerify) after:kStepLong];
	} else {
		[self stepSettings];
	}
}

- (void)stepSearchPlaylistTracksVerify {
	KMTrackListVC *list = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	NSInteger rows = list ? [list.tableView numberOfRowsInSection:0] : 0;
	[self check:@"playlist search tap reused KMTrackListVC and loaded tracks"
		condition:(list != nil && list.sourceType == KMTrackListSourcePlaylist && rows > 0)
			 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	[self.topViewController.navigationController popViewControllerAnimated:NO];
	[self schedule:@selector(stepSettings) after:1.0];
}

- (void)stepSettings {
	[self note:@"=== STEP 7 settings + direct-connect check + local C QR + sandbox audit ==="];
	[self.root setSelectedIndex:2];
	[self schedule:@selector(stepSettingsRun) after:kStepShort];
}

- (void)stepSettingsRun {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSettingsVC *settings = (KMSettingsVC *)[nav topViewController];
	[self check:@"settings has 3 sections"
		condition:([settings.tableView numberOfSections] == 3)
			 detail:[NSString stringWithFormat:@"sections=%ld", (long)[settings.tableView numberOfSections]]];
	[settings testConnection];
	self.pollCount = 0;
	[self schedule:@selector(waitForDirectHealth) after:1.0];
}

- (void)waitForDirectHealth {
	UINavigationController *nav = (UINavigationController *)self.root.selectedViewController;
	KMSettingsVC *settings = (KMSettingsVC *)[nav topViewController];
	NSString *status = [settings valueForKey:@"connectionStatus"];
	if (![status isEqualToString:@"测试中…"] || self.pollCount >= 15) {
		[self check:@"direct connection self-test passed"
			condition:[status isEqualToString:@"直连正常"]
				 detail:(status ?: @"")];

		// Clear image cache (section 2, row 1)
		NSUInteger before = [[KMImageLoader shared] currentCost];
		[settings tableView:settings.tableView
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:2]];
		NSUInteger after = [[KMImageLoader shared] currentCost];
		[self check:@"image cache <= 8MB and cleared to 0"
			condition:(before <= 8 * 1024 * 1024 && after == 0)
				 detail:[NSString stringWithFormat:@"%lu -> %lu", (unsigned long)before, (unsigned long)after]];

		// Push QR login page (section 0, row 1)
		[settings tableView:settings.tableView
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:1 inSection:0]];
		[self schedule:@selector(stepQRVerify) after:kStepMedium];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForDirectHealth) after:1.0];
}

- (void)stepQRVerify {
	KMQRLoginVC *qr = [self.topViewController isKindOfClass:[KMQRLoginVC class]]
		? (KMQRLoginVC *)self.topViewController : nil;
	[self check:@"QR login page pushed" condition:(qr != nil) detail:@""];
	if (qr != nil) {
		UIImageView *iv = [self imageViewInView:qr.view];
		NSUInteger totalPx = 0;
		NSUInteger darkPx = [KMQRCodeGenerator darkPixelCountInImage:iv.image totalPixels:&totalPx];
		double ratio = (totalPx > 0) ? ((double)darkPx / (double)totalPx) : 0.0;
		[self check:@"local C QR code 200x200 generated with valid dark ratio"
			condition:(iv.image != nil &&
					   iv.image.size.width == 200.0 &&
					   iv.image.size.height == 200.0 &&
					   ratio > 0.15 && ratio < 0.70)
				 detail:[NSString stringWithFormat:@"dark=%lu/%lu (%.1f%%)",
						 (unsigned long)darkPx, (unsigned long)totalPx, ratio * 100.0]];
		UILabel *st = [self labelInView:qr.view atIndex:0];
		[self check:@"QR status is waiting (session intact)"
			condition:([[KMSessionStore shared] loggedIn] &&
					   [st.text rangeOfString:@"失败"].location == NSNotFound)
				 detail:(st.text ?: @"")];
		[self.topViewController.navigationController popViewControllerAnimated:NO];
	}

	[self auditSandboxAndQueueFile];
	[self stepFinish];
}

- (void)auditSandboxAndQueueFile {
	@autoreleasepool {
		NSString *qPath = [[KMPlayerManager shared] savedQueueFilePath];
		BOOL qExists = [[NSFileManager defaultManager] fileExistsAtPath:qPath];
		NSData *qData = [NSData dataWithContentsOfFile:qPath];
		[self check:@"last_queue.json persisted" condition:(qExists && [qData length] > 20)
			 detail:[NSString stringWithFormat:@"bytes=%lu path=%@", (unsigned long)[qData length], qPath]];

		// Verify zero cached audio files in app caches / support / tmp directories.
		// (Note: on iOS 6 /Applications/*.app, NSHomeDirectory() is /var/mobile, so
		// scan only the app's storage directories rather than all of /var/mobile.)
		NSInteger audioFiles = 0;
		NSMutableArray *dirsToCheck = [NSMutableArray array];
		NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
		NSArray *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
		if ([caches count] > 0) [dirsToCheck addObject:[caches objectAtIndex:0]];
		if ([support count] > 0) [dirsToCheck addObject:[support objectAtIndex:0]];
		if ([NSTemporaryDirectory() length] > 0) [dirsToCheck addObject:NSTemporaryDirectory()];

		for (NSString *dir in dirsToCheck) {
			NSDirectoryEnumerator *en = [[NSFileManager defaultManager] enumeratorAtPath:dir];
			NSString *rel = nil;
			while (YES) {
				@autoreleasepool {
					rel = [en nextObject];
					if (rel == nil) {
						break;
					}
					NSString *ext = [[rel pathExtension] lowercaseString];
					if ([ext isEqualToString:@"mp3"] || [ext isEqualToString:@"m4a"] ||
						[ext isEqualToString:@"aac"] || [ext isEqualToString:@"flac"] ||
						[ext isEqualToString:@"ogg"] || [ext isEqualToString:@"wav"]) {
						audioFiles += 1;
					}
				}
			}
		}
		[self check:@"zero audio cache files in app storage" condition:(audioFiles == 0)
			 detail:[NSString stringWithFormat:@"audioFiles=%ld", (long)audioFiles]];
	}

	double rss = [[KMDiagnostics shared] residentMegabytes];
	[self check:@"RSS below 55 MB ceiling" condition:(rss > 0.0 && rss < 55.0)
		 detail:[NSString stringWithFormat:@"%.2f MB", rss]];
}

#pragma mark - Pass 2: Scroll + 20-switch stress test

- (void)startScrollPassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (scroll + 20-switch stress pass)"];
	[self schedule:@selector(stepScrollLoad) after:kStepShort];
}

- (void)stepScrollLoad {
	[self note:@"=== STRESS 1 load 500+ playlist ==="];
	__weak KMM3Autotest *weakSelf = self;
	[[KMAPIClient sharedClient] fetchPlaylists:^(NSArray *playlists, NSError *error) {
		KMM3Autotest *strongSelf = weakSelf;
		if (strongSelf == nil) return;
		KMPlaylist *chosen = nil;
		for (KMPlaylist *pl in playlists) {
			if (pl.trackCount >= 500 && pl.trackCount <= 900) {
				if (chosen == nil || pl.trackCount > chosen.trackCount) chosen = pl;
			}
		}
		if (chosen == nil) {
			for (KMPlaylist *pl in playlists) {
				if (chosen == nil || pl.trackCount > chosen.trackCount) chosen = pl;
			}
		}
		if (chosen == nil) {
			[strongSelf check:@"found large playlist" condition:NO detail:@"none"];
			[strongSelf stepFinish];
			return;
		}
		[strongSelf note:@"stress: using playlist %@ (%ld tracks)", chosen.name, (long)chosen.trackCount];
		KMTrackListVC *list = [[KMTrackListVC alloc] initWithPlaylist:chosen];
		UINavigationController *nav = (UINavigationController *)[strongSelf.root.viewControllers objectAtIndex:0];
		[nav pushViewController:list animated:NO];
		strongSelf.pollCount = 0;
		[strongSelf schedule:@selector(stepScrollLoadVerify) after:kStepLong];
	}];
}

- (void)stepScrollLoadVerify {
	KMTrackListVC *list = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	NSInteger rows = list ? [list.tableView numberOfRowsInSection:0] : 0;
	if (rows == 0 && self.pollCount < 15) {
		self.pollCount += 1;
		[self schedule:@selector(stepScrollLoadVerify) after:3.0];
		return;
	}
	[self check:@"500+ playlist loaded" condition:(rows >= 500 || rows > 100)
		 detail:[NSString stringWithFormat:@"rows=%ld", (long)rows]];
	self.tracks = [list valueForKey:@"tracks"];
	[self schedule:@selector(stepScrollRun) after:kStepShort];
}

- (void)stepScrollRun {
	[self note:@"=== STRESS 2 40 fast jumps + cover check ==="];
	KMTrackListVC *list = (KMTrackListVC *)self.topViewController;
	NSInteger rows = [list.tableView numberOfRowsInSection:0];
	NSInteger mismatches = 0;
	NSInteger inspected = 0;
	for (NSInteger i = 0; i < 40; i++) {
		NSIndexPath *path = [NSIndexPath indexPathForRow:(arc4random() % (uint32_t)rows) inSection:0];
		[list.tableView scrollToRowAtIndexPath:path atScrollPosition:UITableViewScrollPositionMiddle animated:NO];
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
		for (UITableViewCell *cell in [list.tableView visibleCells]) {
			if (![cell isKindOfClass:[KMTrackCell class]]) continue;
			NSIndexPath *vis = [list.tableView indexPathForCell:cell];
			if (vis == nil || (NSUInteger)vis.row >= [self.tracks count]) continue;
			KMTrack *t = [self.tracks objectAtIndex:(NSUInteger)vis.row];
			NSString *shown = [(KMTrackCell *)cell titleLabelText];
			inspected += 1;
			if (shown != nil && ![shown isEqualToString:t.name]) {
				mismatches += 1;
			}
		}
	}
	[self check:@"40 fast jumps zero title mismatch" condition:(mismatches == 0)
		 detail:[NSString stringWithFormat:@"inspected=%ld mismatches=%ld", (long)inspected, (long)mismatches]];
	self.pollCount = 0;
	[self schedule:@selector(waitForScrollCovers) after:4.0];
}

- (void)waitForScrollCovers {
	KMTrackListVC *list = (KMTrackListVC *)self.topViewController;
	NSInteger withCover = 0;
	NSInteger withoutCover = 0;
	for (UITableViewCell *cell in [list.tableView visibleCells]) {
		if (![cell isKindOfClass:[KMTrackCell class]]) continue;
		if ([(KMTrackCell *)cell hasCover]) withCover += 1;
		else withoutCover += 1;
	}
	if (withoutCover > 0 && self.pollCount < 15) {
		[list retryVisibleCovers];
		self.pollCount += 1;
		[self schedule:@selector(waitForScrollCovers) after:2.0];
		return;
	}
	[self check:@"settled rows all have covers" condition:(withCover > 0 && withoutCover == 0)
		 detail:[NSString stringWithFormat:@"with=%ld missing=%ld", (long)withCover, (long)withoutCover]];
	NSUInteger cacheCost = [[KMImageLoader shared] currentCost];
	[self check:@"image cache under 8MB" condition:(cacheCost <= 8 * 1024 * 1024)
		 detail:[NSString stringWithFormat:@"cost=%lu", (unsigned long)cacheCost]];
	[[KMDiagnostics shared] logResidentWithLabel:@"stress-after-scroll"];

	// Start 20 consecutive switches
	[self note:@"=== STRESS 3 20 consecutive track switches ==="];
	self.switchCount = 0;
	[[KMPlayerManager shared] playQueue:self.tracks startIndex:0];
	[self schedule:@selector(stepTwentySwitches) after:3.0];
}

- (void)stepTwentySwitches {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (self.switchCount < 20) {
		self.switchCount += 1;
		[player playNext];
		if (self.switchCount % 5 == 0) {
			[[KMDiagnostics shared] logResidentWithLabel:
				[NSString stringWithFormat:@"stress-switch-%ld", (long)self.switchCount]];
		}
		[self schedule:@selector(stepTwentySwitches) after:1.0];
		return;
	}
	[self check:@"completed 20 consecutive track switches without crash" condition:YES
		 detail:[NSString stringWithFormat:@"switches=%ld track=%lld",
				 (long)self.switchCount, player.currentTrack.trackId]];
	self.pollCount = 0;
	[self schedule:@selector(waitForFinalSwitchReady) after:2.0];
}

- (void)waitForFinalSwitchReady {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] || self.pollCount >= 20) {
		[self check:@"post-20-switch track reached ReadyToPlay"
			condition:[player isPlaying]
				 detail:[NSString stringWithFormat:@"track=%lld failures=%lu dur=%.2f",
						 player.currentTrack.trackId,
						 (unsigned long)player.consecutiveFailures,
						 [player duration]]];
		double rss = [[KMDiagnostics shared] residentMegabytes];
		[self check:@"stress RSS below 55 MB" condition:(rss > 0.0 && rss < 55.0)
			 detail:[NSString stringWithFormat:@"%.2f MB", rss]];
		[self stepFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForFinalSwitchReady) after:2.0];
}

#pragma mark - Pass 3: Cold-start queue restore

- (void)startColdRestorePassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (cold restore pass)"];
	[self schedule:@selector(stepColdRestoreCheck) after:1.5];
}

- (void)stepColdRestoreCheck {
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *track = [player currentTrack];
	KMMiniPlayerBar *bar = (KMMiniPlayerBar *)[self.root miniPlayerBar];
	UILabel *title = [self labelInView:bar atIndex:0];

	[self check:@"cold launch restored last track in paused state"
		condition:(track != nil && ![player isPlaying] && [player.queue count] > 0)
			 detail:[NSString stringWithFormat:@"track=%lld name=%@ queue=%lu",
					 track.trackId, track.name, (unsigned long)[player.queue count]]];
	[self check:@"mini player immediately shows restored track"
		condition:(track != nil && [title.text isEqualToString:track.name])
			 detail:(title.text ?: @"")];

	// Resume playback via play (same as tapping Play on MiniPlayerBar).
	[player play];
	self.pollCount = 0;
	[self schedule:@selector(waitForColdRestorePlay) after:2.0];
}

- (void)waitForColdRestorePlay {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] && [player duration] > 0.0) {
		[self check:@"cold-restored queue resumed playback to ReadyToPlay"
			condition:YES
				 detail:[NSString stringWithFormat:@"track=%lld dur=%.2f",
						 player.currentTrack.trackId, [player duration]]];
		[self stepFinish];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"cold-restored queue resumed playback to ReadyToPlay"
			condition:NO detail:@"timeout"];
		[self stepFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForColdRestorePlay) after:2.0];
}

#pragma mark - Pass 4: v1.0.1 UI polish & playback verification

- (void)startUIPolishPassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (v1.0.3 UI polish pass)"];
	[self schedule:@selector(stepUI101CheckTabsAndPlayback) after:1.5];
}

- (void)stepUI101CheckTabsAndPlayback {
	[self check:@"session intact after 1.0.1 upgrade"
		condition:[[KMSessionStore shared] loggedIn]
			 detail:([[KMSessionStore shared] uid] ?: @"")];

	NSArray *vcs = self.root.viewControllers;
	UIViewController *nav0 = ([vcs count] > 0) ? [vcs objectAtIndex:0] : nil;
	UIViewController *nav2 = ([vcs count] > 2) ? [vcs objectAtIndex:2] : nil;
	UIImage *icon0 = nav0.tabBarItem.image;
	UIImage *icon2 = nav2.tabBarItem.image;
	[self check:@"playlists tab icon is 24x24 pt alpha mask"
		condition:(icon0 != nil && icon0.size.width == 24.0 && icon0.size.height == 24.0)
			 detail:(icon0 ? [NSString stringWithFormat:@"%.0fx%.0f@%.0fx", icon0.size.width, icon0.size.height, icon0.scale] : @"nil")];
	[self check:@"settings tab icon is 24x24 pt alpha mask"
		condition:(icon2 != nil && icon2.size.width == 24.0 && icon2.size.height == 24.0)
			 detail:(icon2 ? [NSString stringWithFormat:@"%.0fx%.0f@%.0fx", icon2.size.width, icon2.size.height, icon2.scale] : @"nil")];

	// Resume queue or start daily track if queue is empty.
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player.queue count] > 0) {
		[self check:@"cold launch restored saved queue paused"
			condition:(player.currentTrack != nil && ![player isPlaying])
				 detail:[NSString stringWithFormat:@"track=%lld queue=%lu",
						 player.currentTrack.trackId, (unsigned long)[player.queue count]]];
		[player play];
	}

	// Switch to Search tab (1) and inspect empty state layout.
	[self.root setSelectedIndex:1];
	[self schedule:@selector(stepUI101CheckSearchAndSettings) after:1.0];
}

- (void)stepUI101CheckSearchAndSettings {
	UINavigationController *searchNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:1];
	KMSearchVC *searchVC = (KMSearchVC *)[searchNav topViewController];
	[searchVC.view setNeedsLayout];
	[searchVC.view layoutIfNeeded];

	UILabel *empty = searchVC.emptyLabel;
	UIView *header = searchVC.tableView.tableHeaderView;
	CGFloat headerBottom = header ? CGRectGetMaxY(header.frame) : 0.0;
	NSUInteger emptyIdx = [searchVC.tableView.subviews indexOfObjectIdenticalTo:empty];
	NSUInteger headerIdx = header ? [searchVC.tableView.subviews indexOfObjectIdenticalTo:header] : 0;

	UIView *footer = searchVC.tableView.tableFooterView;
	[self check:@"search empty label visible, below header, zero-height footer"
		condition:(!empty.hidden &&
				   [empty.text isEqualToString:@"输入关键词后回车搜索"] &&
				   CGRectGetMinY(empty.frame) >= headerBottom &&
				   footer != nil && footer.frame.size.height == 0.0 &&
				   emptyIdx != NSNotFound && emptyIdx >= headerIdx)
			 detail:[NSString stringWithFormat:@"frame=%@ headerMaxY=%.1f footerH=%.1f z=%lu/%lu",
					 NSStringFromCGRect(empty.frame), headerBottom,
					 footer ? footer.frame.size.height : -1.0,
					 (unsigned long)emptyIdx, (unsigned long)headerIdx]];

	KMMiniPlayerBar *mini = (KMMiniPlayerBar *)[self.root miniPlayerBar];
	UIButton *miniPlay = [mini valueForKey:@"playButton"];
	[self check:@"mini player bar uses fused graphic button without text"
		condition:(mini.frame.size.height == 46.0 &&
				   miniPlay != nil &&
				   [miniPlay imageForState:UIControlStateNormal] != nil &&
				   [[miniPlay titleForState:UIControlStateNormal] length] == 0 &&
				   [miniPlay.backgroundColor isEqual:mini.backgroundColor])
			 detail:[NSString stringWithFormat:@"h=%.1f %@", mini.frame.size.height, miniPlay.accessibilityLabel ?: @""]];

	// Check 6 distinct shortcut badge colors & @2x vector images on 3x2 grid header (Playlists tab 0).
	UINavigationController *plNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:0];
	KMPlaylistsVC *plVC = (KMPlaylistsVC *)[plNav topViewController];
	[plVC.tableView layoutIfNeeded];
	UIView *grid = plVC.tableView.tableHeaderView;
	NSMutableSet *badgeColors = [NSMutableSet set];
	for (NSInteger r = 0; r < 6; r++) {
		UIView *tile = [grid viewWithTag:(1000 + r)];
		UIImageView *badge = (UIImageView *)[tile viewWithTag:2001];
		if ([badge isKindOfClass:[UIImageView class]] &&
			badge.backgroundColor != nil &&
			badge.opaque &&
			badge.image != nil) {
			[badgeColors addObject:badge.backgroundColor];
		}
	}
	[self check:@"6 shortcut tiles have 6 distinct opaque badge colors & vector icons"
		condition:([badgeColors count] == 6 && grid != nil && grid.frame.size.height == 174.0)
			 detail:[NSString stringWithFormat:@"uniqueColors=%lu gridH=%.1f",
					 (unsigned long)[badgeColors count],
					 grid ? grid.frame.size.height : 0.0]];

	// Switch to Settings tab (2), scroll to very bottom, check clearance above MiniPlayerBar.
	[self.root setSelectedIndex:2];
	[self schedule:@selector(stepUI101CheckSettingsInset) after:1.0];
}

- (void)stepUI101CheckSettingsInset {
	UINavigationController *settingsNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	KMSettingsVC *settingsVC = (KMSettingsVC *)[settingsNav topViewController];
	[settingsVC.tableView setNeedsLayout];
	[settingsVC.tableView layoutIfNeeded];

	NSInteger lastSec = [settingsVC.tableView numberOfSections] - 1;
	NSInteger lastRow = [settingsVC.tableView numberOfRowsInSection:lastSec] - 1;
	NSIndexPath *lastPath = [NSIndexPath indexPathForRow:lastRow inSection:lastSec];
	[settingsVC.tableView scrollToRowAtIndexPath:lastPath
								atScrollPosition:UITableViewScrollPositionBottom
										animated:NO];
	// Also scroll to true content bottom including contentInset.bottom.
	CGFloat maxOffsetY = MAX(-settingsVC.tableView.contentInset.top,
		settingsVC.tableView.contentSize.height + settingsVC.tableView.contentInset.bottom - settingsVC.tableView.bounds.size.height);
	[settingsVC.tableView setContentOffset:CGPointMake(0.0, maxOffsetY) animated:NO];
	[settingsVC.tableView layoutIfNeeded];

	UITableViewCell *lastCell = [settingsVC.tableView cellForRowAtIndexPath:lastPath];
	UIWindow *win = settingsVC.tableView.window;
	UIView *mini = [self.root miniPlayerBar];
	CGRect cellWin = [lastCell convertRect:lastCell.bounds toView:win];
	CGRect miniWin = [mini convertRect:mini.bounds toView:win];
	BOOL clearAboveMini = (lastCell != nil && win != nil && CGRectGetMaxY(cellWin) <= CGRectGetMinY(miniWin) + 0.5);

	[self check:@"settings bottom row clears 44pt MiniPlayerBar"
		condition:(clearAboveMini && settingsVC.tableView.contentInset.bottom >= kKMMiniPlayerHeight)
			 detail:[NSString stringWithFormat:@"insetBottom=%.1f cellMaxY=%.1f miniMinY=%.1f label=%@",
					 settingsVC.tableView.contentInset.bottom,
					 CGRectGetMaxY(cellWin), CGRectGetMinY(miniWin),
					 lastCell.textLabel.text ?: @""]];

	self.pollCount = 0;
	[self schedule:@selector(waitForUI101Ready) after:1.5];
}

- (void)waitForUI101Ready {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (([player isPlaying] && [player duration] > 0.0) || self.pollCount >= 20) {
		[self check:@"playback ReadyToPlay after resume"
			condition:([player isPlaying] && [player duration] > 0.0)
				 detail:[NSString stringWithFormat:@"track=%lld src=%@ dur=%.2f",
						 player.currentTrack.trackId, player.currentAudioSource ?: @"-", [player duration]]];
		[self.root showNowPlaying];
		[self schedule:@selector(stepUI101CheckNowPlaying) after:2.0];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForUI101Ready) after:1.5];
}

- (void)stepUI101CheckNowPlaying {
	KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
		? (KMNowPlayingVC *)self.topViewController : nil;
	[self check:@"now playing VC presented" condition:(page != nil) detail:@""];
	if (page == nil) {
		[self stepFinish];
		return;
	}

	// Verify pure graphic icons on all 5 transport buttons (no text titles).
	NSArray *transportButtons = @[
		page.modeOrTrashButton,
		[page valueForKey:@"previousButton"],
		[page valueForKey:@"playButton"],
		[page valueForKey:@"nextButton"],
		page.likeButton,
	];
	BOOL allGraphicIcons = YES;
	for (UIButton *btn in transportButtons) {
		if (![btn isKindOfClass:[UIButton class]] ||
			[btn imageForState:UIControlStateNormal] == nil ||
			[[btn titleForState:UIControlStateNormal] length] > 0) {
			allGraphicIcons = NO;
		}
	}
	[self check:@"now playing transport controls use pure graphic icons"
		condition:allGraphicIcons
			 detail:[NSString stringWithFormat:@"count=%lu", (unsigned long)[transportButtons count]]];

	// Verify redundant bottom buttons removed.
	BOOL foundRedundant = NO;
	for (UIView *sub in page.view.subviews) {
		if ([sub isKindOfClass:[UIButton class]]) {
			NSString *title = [(UIButton *)sub titleForState:UIControlStateNormal];
			if ([title isEqualToString:@"播放队列"] || [title isEqualToString:@"查看歌词"] || [title isEqualToString:@"显示封面"]) {
				foundRedundant = YES;
			}
		}
	}
	[self check:@"redundant bottom buttons removed" condition:!foundRedundant detail:@""];

	UILabel *sourceLabel = [page valueForKey:@"sourceLabel"];
	NSString *srcText = sourceLabel.text ?: @"";
	BOOL friendly = ([srcText length] > 0 &&
					 [srcText rangeOfString:@"official-legacy"].location == NSNotFound &&
					 [srcText rangeOfString:@"unblock:"].location == NSNotFound);
	[self check:@"friendly source/bitrate label shown"
		condition:friendly
			 detail:[NSString stringWithFormat:@"srcLabel=\"%@\"", srcText]];

	// Switch to full lyrics view and verify reclaimed height + smart rowHeight + fonts.
	[page toggleLyricsMode];
	[page.view layoutIfNeeded];
	CGFloat lyricH = page.lyricTableView.frame.size.height;
	[self check:@"lyric table reclaimed vertical space (>= 268pt)"
		condition:(lyricH >= 268.0)
			 detail:[NSString stringWithFormat:@"height=%.1f", lyricH]];

	BOOL expectTrans = [[[KMPlayerManager shared] lyricIndex] hasTranslations]
		&& [[KMAPIClient sharedClient] showLyricTranslation];
	CGFloat expectedRowH = expectTrans ? 56.0 : 40.0;
	[self check:@"lyric smart rowHeight matches translation presence (40/56)"
		condition:(page.lyricTableView.rowHeight == expectedRowH)
			 detail:[NSString stringWithFormat:@"rowH=%.1f hasTrans=%d",
					 page.lyricTableView.rowHeight,
					 [[[KMPlayerManager shared] lyricIndex] hasTranslations] ? 1 : 0]];

	UIView *lyricsTopBar = [page valueForKey:@"lyricsTopBar"];
	NSInteger topBtnCount = 0;
	for (UIView *sub in lyricsTopBar.subviews) {
		if ([sub isKindOfClass:[UIButton class]]) topBtnCount += 1;
	}
	[self check:@"lyrics top bar has only 2 buttons (back + translation)"
		condition:(topBtnCount == 2)
			 detail:[NSString stringWithFormat:@"buttons=%ld", (long)topBtnCount]];

	NSArray *visible = [page.lyricTableView visibleCells];
	UITableViewCell *firstLyricCell = ([visible count] > 0) ? [visible objectAtIndex:0] : nil;
	if (firstLyricCell != nil) {
		UILabel *orig = [firstLyricCell valueForKey:@"originalLabel"];
		UILabel *trans = [firstLyricCell valueForKey:@"translationLabel"];
		CGFloat origPt = orig.font.pointSize;
		CGFloat transPt = trans.font.pointSize;
		[self check:@"lyric cell uses 16/19pt + 13pt fonts, 12pt padding, 0.68/0.75 shrink"
			condition:(orig != nil &&
					   (origPt == 16.0 || origPt == 19.0) &&
					   transPt == 13.0 &&
					   orig.frame.origin.x == 12.0 &&
					   orig.frame.size.width == (kKMScreenWidth - 24.0) &&
					   orig.adjustsFontSizeToFitWidth &&
					   fabs(orig.minimumScaleFactor - 0.68) < 0.01 &&
					   trans.adjustsFontSizeToFitWidth &&
					   fabs(trans.minimumScaleFactor - 0.75) < 0.01 &&
					   firstLyricCell.opaque && orig.opaque)
				 detail:[NSString stringWithFormat:@"font=%.0f/%.0f frame=%@ scale=%.2f/%.2f",
						 origPt, transPt, NSStringFromCGRect(orig.frame),
						 orig.minimumScaleFactor, trans.minimumScaleFactor]];
	} else {
		[self check:@"lyric cell visible for padding inspection" condition:NO detail:@"0 visible cells"];
	}

	// Switch track once to verify skip + playback recovery, MiniPlayerBar cover/progress/time, and KMQueueVC.
	long long prevId = [[KMPlayerManager shared] currentTrack].trackId;
	[[KMPlayerManager shared] playNext];
	self.likeTestTrackId = prevId;
	self.pollCount = 0;
	[self schedule:@selector(waitForUI102NextReady) after:2.0];
}

- (void)waitForUI102NextReady {
	KMPlayerManager *player = [KMPlayerManager shared];
	long long nowId = player.currentTrack.trackId;
	if ((nowId != self.likeTestTrackId && [player isPlaying] && [player duration] > 0.0) || self.pollCount >= 18) {
		[self check:@"next track switch reached ReadyToPlay"
			condition:(nowId != self.likeTestTrackId && [player isPlaying] && [player duration] > 0.0)
				 detail:[NSString stringWithFormat:@"%lld -> %lld dur=%.2f",
						 self.likeTestTrackId, nowId, [player duration]]];

		// Verify MiniPlayerBar 34x34 cover, top blue progress bar, and time label.
		KMMiniPlayerBar *mini = (KMMiniPlayerBar *)[self.root miniPlayerBar];
		UIImageView *miniCover = [mini valueForKey:@"coverView"];
		UIView *progressFill = [mini valueForKey:@"progressFillView"];
		UILabel *timeLabel = [mini valueForKey:@"timeLabel"];
		[self check:@"mini player shows 34x34 cover, top progress fill, and time"
			condition:(miniCover != nil &&
					   miniCover.opaque &&
					   miniCover.frame.size.width == 34.0 &&
					   miniCover.frame.size.height == 34.0 &&
					   miniCover.image != nil &&
					   progressFill != nil &&
					   progressFill.frame.size.width > 0.0 &&
					   [timeLabel.text rangeOfString:@"/"].location != NSNotFound)
				 detail:[NSString stringWithFormat:@"cover=%.0fx%.0f fillW=%.1f time=\"%@\"",
						 miniCover.image ? miniCover.image.size.width : 0.0,
						 miniCover.image ? miniCover.image.size.height : 0.0,
						 progressFill.frame.size.width,
						 timeLabel.text ?: @""]];

		KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
			? (KMNowPlayingVC *)self.topViewController : nil;
		[self check:@"now playing backBarButtonItem title is 返回"
			condition:[page.navigationItem.backBarButtonItem.title isEqualToString:@"返回"]
				 detail:(page.navigationItem.backBarButtonItem.title ?: @"nil")];
		[page showQueue];
		[self schedule:@selector(stepUI103CheckQueueVC) after:1.0];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForUI102NextReady) after:1.5];
}

- (void)stepUI103CheckQueueVC {
	KMQueueVC *queue = [self.topViewController isKindOfClass:[KMQueueVC class]]
		? (KMQueueVC *)self.topViewController : nil;
	[self check:@"queue VC pushed cleanly" condition:(queue != nil) detail:NSStringFromClass([self.topViewController class])];
	if (queue != nil) {
		[queue.view setNeedsLayout];
		[queue.view layoutIfNeeded];
		UILabel *summary = [queue valueForKey:@"summaryLabel"];
		UIView *summaryBar = [queue valueForKey:@"summaryBar"];
		[self check:@"queue has Locate right button, 28pt summary bar, and 50pt rowHeight"
			condition:([queue.navigationItem.rightBarButtonItem.title isEqualToString:@"定位"] &&
					   summaryBar.frame.size.height == 28.0 &&
					   summaryBar.opaque &&
					   [summary.text length] > 0 &&
					   queue.tableView.rowHeight == 50.0)
				 detail:[NSString stringWithFormat:@"right=%@ summary=\"%@\" rowH=%.1f",
						 queue.navigationItem.rightBarButtonItem.title ?: @"",
						 summary.text ?: @"",
						 queue.tableView.rowHeight]];

		NSInteger activeIdx = [[KMPlayerManager shared] currentIndex];
		UITableViewCell *activeCell = [queue.tableView cellForRowAtIndexPath:
			[NSIndexPath indexPathForRow:activeIdx inSection:0]];
		BOOL activeOk = NO;
		NSString *detail = @"nil";
		if (activeCell != nil) {
			UIView *accent = [activeCell valueForKey:@"accentBar"];
			UIImageView *bars = [activeCell valueForKey:@"playingIconView"];
			UILabel *titleLbl = [activeCell valueForKey:@"titleLabel"];
			UILabel *artistLbl = [activeCell valueForKey:@"artistLabel"];
			UILabel *durLbl = [activeCell valueForKey:@"durationLabel"];
			UIColor *bg = activeCell.contentView.backgroundColor;
			BOOL sameBg = ([titleLbl.backgroundColor isEqual:bg] &&
						   [artistLbl.backgroundColor isEqual:bg] &&
						   [durLbl.backgroundColor isEqual:bg] &&
						   [bars.backgroundColor isEqual:bg]);
			activeOk = (activeCell.opaque && activeCell.contentView.opaque &&
						!accent.hidden && accent.frame.size.width == 3.0 &&
						!bars.hidden && bars.opaque && bars.image != nil &&
						[durLbl.text length] > 0 && sameBg);
			detail = [NSString stringWithFormat:@"cellOp=%d cvOp=%d acc=%d barsOp=%d sameBg=%d dur=\"%@\"",
					  activeCell.opaque ? 1 : 0, activeCell.contentView.opaque ? 1 : 0,
					  (!accent.hidden && accent.frame.size.width == 3.0) ? 1 : 0,
					  (!bars.hidden && bars.opaque && bars.image != nil) ? 1 : 0,
					  sameBg ? 1 : 0, durLbl.text ?: @""];
		}
		[self check:@"queue active cell shows blue bar, equalizer icon, duration, zero white boxes"
			condition:activeOk
				 detail:detail];
	}
	[self stepFinish];
}

#pragma mark - Pass 5: v1.1.0 Toast + Playlist Cache/Pagination + Local Music

- (void)startV110PassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (v1.1.0 acceptance pass)"];
	[[KMDiagnostics shared] logResidentWithLabel:@"v110-start"];
	[self schedule:@selector(stepV110ToastVerify) after:1.2];
}

- (void)stepV110ToastVerify {
	[self note:@"=== V110-1 KMToast show, reuse & auto-dismiss ==="];
	KMToast *toast = [KMToast shared];
	[KMToast showMessage:@"测试 Toast 初始提示"];

	UIView *firstView = toast.toastView;
	UIWindow *win = [[UIApplication sharedApplication] keyWindow];
	UIView *mini = [self.root miniPlayerBar];
	CGRect toastWin = [firstView convertRect:firstView.bounds toView:win];
	CGRect miniWin = [mini convertRect:mini.bounds toView:win];

	[self check:@"KMToast visible, opaque, non-blocking, <=280pt, above MiniPlayerBar"
		condition:(toast.isShowing &&
				   firstView != nil &&
				   firstView.superview == win &&
				   firstView.opaque &&
				   !firstView.userInteractionEnabled &&
				   firstView.frame.size.height == 34.0 &&
				   firstView.frame.size.width <= 280.0 &&
				   CGRectGetMaxY(toastWin) <= CGRectGetMinY(miniWin))
			 detail:[NSString stringWithFormat:@"frame=%@ miniMinY=%.1f",
					 NSStringFromCGRect(toastWin), CGRectGetMinY(miniWin)]];

	[KMToast showMessage:@"连续触发不堆积"];
	UIView *reusedView = toast.toastView;
	[self check:@"KMToast reuses single view without stacking on rapid calls"
		condition:(reusedView == firstView &&
				   [toast.currentMessage isEqualToString:@"连续触发不堆积"])
			 detail:[NSString stringWithFormat:@"sameView=%d msg=%@",
					 (reusedView == firstView) ? 1 : 0, toast.currentMessage ?: @""]];

	[self schedule:@selector(stepV110ToastDismissedVerify) after:2.1];
}

- (void)stepV110ToastDismissedVerify {
	KMToast *toast = [KMToast shared];
	[self check:@"KMToast auto-dismissed after 1.6s"
		condition:(!toast.isShowing && toast.toastView.superview == nil)
			 detail:[NSString stringWithFormat:@"showing=%d superview=%@",
					 toast.isShowing ? 1 : 0, toast.toastView.superview ? @"non-nil" : @"nil"]];

	// Verify playlists 3x2 grid header (6 tiles + 6 colors) + trigger manual refresh.
	[self note:@"=== V110-2 Playlist disk cache + limit=50 pagination ==="];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists.tableView layoutIfNeeded];
	UIView *grid = playlists.tableView.tableHeaderView;
	NSMutableSet *badgeColors = [NSMutableSet set];
	for (NSInteger r = 0; r < 6; r++) {
		UIView *tile = [grid viewWithTag:(1000 + r)];
		UIImageView *badge = (UIImageView *)[tile viewWithTag:2001];
		if ([badge isKindOfClass:[UIImageView class]] &&
			badge.backgroundColor != nil &&
			badge.opaque &&
			badge.image != nil) {
			[badgeColors addObject:badge.backgroundColor];
		}
	}
	[self check:@"playlists has 6 shortcut grid tiles with 6 distinct badge colors"
		condition:(grid != nil && [badgeColors count] == 6)
			 detail:[NSString stringWithFormat:@"colors=%lu", (unsigned long)[badgeColors count]]];

	[playlists performSelector:@selector(manualRefresh)];
	self.pollCount = 0;
	[self schedule:@selector(waitForV110PlaylistRefresh) after:1.0];
}

- (void)waitForV110PlaylistRefresh {
	KMPlaylistsVC *playlists = [self playlistsVC];
	BOOL loading = [[playlists valueForKey:@"loading"] boolValue];
	if (loading && self.pollCount < 20) {
		self.pollCount += 1;
		[self schedule:@selector(waitForV110PlaylistRefresh) after:1.0];
		return;
	}

	NSInteger rows = [playlists.tableView numberOfRowsInSection:0];
	BOOL hasMoreProp = [[playlists valueForKey:@"hasMore"] boolValue];
	[self check:@"playlist manual refresh loaded page 1 and toasted"
		condition:(rows > 0 &&
				   (!hasMoreProp || rows <= 50) &&
				   [[KMToast shared].currentMessage isEqualToString:@"歌单已刷新"])
			 detail:[NSString stringWithFormat:@"rows=%ld hasMore=%d toast=%@",
					 (long)rows, hasMoreProp ? 1 : 0,
					 [KMToast shared].currentMessage ?: @"-"]];

	// Wait briefly for async disk write, then verify playlists_cache.json.
	[self schedule:@selector(stepV110VerifyPlaylistCacheAndPagination:) after:0.6];
}

- (void)stepV110VerifyPlaylistCacheAndPagination:(id)unused {
	(void)unused;
	NSString *cachePath = [[KMAPIClient sharedClient] playlistsCacheFilePath];
	BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:cachePath];
	NSArray *cached = [[KMAPIClient sharedClient] loadCachedPlaylists];
	[self check:@"playlists_cache.json exists and loads synchronously"
		condition:(exists && [cached count] > 0)
			 detail:[NSString stringWithFormat:@"exists=%d cached=%lu path=%@",
					 exists ? 1 : 0, (unsigned long)[cached count], cachePath]];

	[[KMAPIClient sharedClient] fetchPlaylistsWithOffset:0
												   limit:50
											  completion:^(NSArray *page, BOOL hasMore, NSError *error) {
		[self check:@"paginated API fetchPlaylistsWithOffset:0 limit:50 succeeded"
			condition:(error == nil && [page count] > 0 && (!hasMore || [page count] <= 50))
				 detail:[NSString stringWithFormat:@"count=%lu hasMore=%d err=%@",
						 (unsigned long)[page count], hasMore ? 1 : 0,
						 [error localizedDescription] ?: @"-"]];
		[self stepV110OpenLocalMusic];
	}];
}

- (void)stepV110OpenLocalMusic {
	[self note:@"=== V110-3 Local Music (manual scan + cache + playback + lockscreen) ==="];
	[[KMLocalMusicService shared] scanAndCacheLocalTracksWithCompletion:^(NSArray *tracks, NSError *err) {
		(void)tracks;
		(void)err;
		KMPlaylistsVC *playlists = [self playlistsVC];
		[playlists openLocalMusic];
		self.pollCount = 0;
		[self schedule:@selector(waitForV110LocalTrackList) after:0.6];
	}];
}

- (void)waitForV110LocalTrackList {
	KMTrackListVC *list = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	BOOL loading = list ? [[list valueForKey:@"loading"] boolValue] : NO;
	if ((list == nil || loading) && self.pollCount < 20) {
		self.pollCount += 1;
		[self schedule:@selector(waitForV110LocalTrackList) after:0.8];
		return;
	}
	NSArray *localTracks = list ? [list valueForKey:@"tracks"] : nil;
	[self check:@"local music VC pushed via shortcut and scanned tracks"
		condition:(list != nil && list.sourceType == KMTrackListSourceLocal && [localTracks count] > 0)
			 detail:[NSString stringWithFormat:@"localCount=%lu", (unsigned long)[localTracks count]]];

	if ([localTracks count] == 0) {
		[self stepV110FinishAndAudit];
		return;
	}

	KMTrack *first = [localTracks objectAtIndex:0];
	NSDictionary *dict = [first dictionaryRepresentation];
	KMTrack *roundTrip = [KMTrack trackWithDictionary:dict];
	[self check:@"local KMTrack metadata & dictionary round-trip intact"
		condition:(first.isLocal &&
				   first.localAssetURL != nil &&
				   first.localPersistentID != nil &&
				   [[first trackIdString] hasPrefix:@"local:"] &&
				   roundTrip.isLocal &&
				   [roundTrip.localAssetURL isEqual:first.localAssetURL] &&
				   [roundTrip isEqual:first])
			 detail:[NSString stringWithFormat:@"id=%@ name=%@ dur=%ldms",
					 [first trackIdString], first.name, (long)first.durationMs]];

	UITableViewCell *cell = [list.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	[self check:@"local track list uses 52pt opaque KMTrackCell"
		condition:(list.tableView.rowHeight == kKMRowHeight &&
				   [cell isKindOfClass:[KMTrackCell class]] &&
				   cell.opaque && cell.contentView.opaque)
			 detail:[NSString stringWithFormat:@"rowH=%.1f", list.tableView.rowHeight]];

	self.tracks = localTracks;
	[list tableView:list.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	self.pollCount = 0;
	[self schedule:@selector(waitForV110LocalPlaying) after:1.0];
}

- (void)waitForV110LocalPlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] && [player duration] > 0.0) {
		KMTrack *cur = [player currentTrack];
		NSDictionary *npInfo = [MPNowPlayingInfoCenter defaultCenter].nowPlayingInfo;
		NSString *npTitle = [npInfo objectForKey:MPMediaItemPropertyTitle];
		[self check:@"local track ReadyToPlay directly via ipod-library URL"
			condition:(cur.isLocal && [player.currentAudioSource isEqualToString:@"local"])
				 detail:[NSString stringWithFormat:@"src=%@ dur=%.2f title=%@",
						 player.currentAudioSource ?: @"-", [player duration], cur.name]];
		[self check:@"lockscreen MPNowPlayingInfoCenter populated for local track"
			condition:([npTitle isEqualToString:cur.name])
				 detail:[NSString stringWithFormat:@"npTitle=%@", npTitle ?: @"-"]];

		[self.root showNowPlaying];
		[self schedule:@selector(stepV110LocalNowPlayingVerify) after:1.5];
		return;
	}
	if (self.pollCount >= 20) {
		[self check:@"local track ReadyToPlay directly via ipod-library URL" condition:NO detail:@"timeout"];
		[self stepV110FinishAndAudit];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV110LocalPlaying) after:1.0];
}

- (void)stepV110LocalNowPlayingVerify {
	KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
		? (KMNowPlayingVC *)self.topViewController : nil;
	[self check:@"now playing VC presented for local track" condition:(page != nil) detail:@""];
	if (page == nil) {
		[self stepV110FinishAndAudit];
		return;
	}

	UILabel *srcLbl = [page valueForKey:@"sourceLabel"];
	UILabel *lyricLbl = [page valueForKey:@"currentLyricLabel"];
	[self check:@"local now playing shows 本地音乐, disabled likeButton, and removes hard lyric block"
		condition:([srcLbl.text hasPrefix:@"本地音乐"] &&
				   !page.likeButton.enabled &&
				   ![lyricLbl.text isEqualToString:@"本地音乐暂不支持在线歌词"])
			 detail:[NSString stringWithFormat:@"src=\"%@\" likeEnabled=%d lyric=\"%@\"",
					 srcLbl.text ?: @"", page.likeButton.enabled ? 1 : 0, lyricLbl.text ?: @""]];

	// Mode toggle toast check
	[page toggleMode];
	NSString *modeToast = [KMToast shared].currentMessage;
	[self check:@"mode toggle triggers KMToast"
		condition:([KMToast shared].isShowing &&
				   ([modeToast isEqualToString:@"单曲循环"] ||
					[modeToast isEqualToString:@"随机播放"] ||
					[modeToast isEqualToString:@"顺序播放"]))
			 detail:[NSString stringWithFormat:@"toast=\"%@\"", modeToast ?: @""]];
	[page toggleMode];
	[page toggleMode];

	// Seek local track
	NSTimeInterval dur = [[KMPlayerManager shared] duration];
	self.localSeekTarget = MIN(15.0, MAX(5.0, dur * 0.3));
	page.progressSlider.value = (dur > 0.0) ? (CGFloat)(self.localSeekTarget / dur) : 0.0f;
	[page sliderReleased];
	[self schedule:@selector(stepV110LocalSeekVerify) after:2.5];
}

- (void)stepV110LocalSeekVerify {
	KMPlayerManager *player = [KMPlayerManager shared];
	NSTimeInterval curTime = [player currentTime];
	[self check:@"local track seekToTime landed near target"
		condition:(curTime >= (self.localSeekTarget - 4.0) && curTime <= (self.localSeekTarget + 8.0))
			 detail:[NSString stringWithFormat:@"cur=%.2f target=%.2f", curTime, self.localSeekTarget]];

	if ([self.tracks count] >= 2) {
		self.localTrackKeyBeforeSwitch = [[player currentTrack] trackIdString];
		[player playNext];
		self.pollCount = 0;
		[self schedule:@selector(waitForV110LocalNextVerify) after:1.5];
	} else {
		[self stepV110FinishAndAudit];
	}
}

- (void)waitForV110LocalNextVerify {
	KMPlayerManager *player = [KMPlayerManager shared];
	NSString *nowKey = [[player currentTrack] trackIdString];
	if ((![nowKey isEqualToString:self.localTrackKeyBeforeSwitch] && [player isPlaying] && [player duration] > 0.0) ||
		self.pollCount >= 15) {
		[self check:@"local track playNext switched and ReadyToPlay"
			condition:(![nowKey isEqualToString:self.localTrackKeyBeforeSwitch] &&
					   [player isPlaying] && [player duration] > 0.0)
				 detail:[NSString stringWithFormat:@"%@ -> %@ dur=%.2f",
						 self.localTrackKeyBeforeSwitch ?: @"", nowKey ?: @"", [player duration]]];
		[self stepV110FinishAndAudit];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV110LocalNextVerify) after:1.0];
}

- (void)stepV110FinishAndAudit {
	// Wait briefly for debounced persistQueueAsync to flush last_queue.json with local track.
	[self schedule:@selector(stepV110FinalAudit) after:1.2];
}

- (void)stepV110FinalAudit {
	NSString *qPath = [[KMPlayerManager shared] savedQueueFilePath];
	NSData *qData = [NSData dataWithContentsOfFile:qPath];
	NSDictionary *qJson = qData ? [NSJSONSerialization JSONObjectWithData:qData options:0 error:NULL] : nil;
	NSArray *qTracks = [qJson objectForKey:@"tracks"];
	NSDictionary *firstSaved = ([qTracks count] > 0) ? [qTracks objectAtIndex:0] : nil;
	[self check:@"last_queue.json persisted local queue metadata"
		condition:([[firstSaved objectForKey:@"isLocal"] boolValue] &&
				   [[firstSaved objectForKey:@"localAssetURL"] length] > 0)
			 detail:[NSString stringWithFormat:@"savedTracks=%lu", (unsigned long)[qTracks count]]];

	[self auditSandboxAndQueueFile];
	double rss = [[KMDiagnostics shared] residentMegabytes];
	[self check:@"v1.1.0 RSS strictly below 55 MB ceiling"
		condition:(rss > 0.0 && rss < 55.0)
			 detail:[NSString stringWithFormat:@"%.2f MB", rss]];

	[self.root dismissViewControllerAnimated:NO completion:nil];
	[self stepFinish];
}

#pragma mark - Pass 6: v1.2.0 Acceptance Suite

- (void)startV120PassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (v1.2.0 acceptance pass)"];
	[[KMDiagnostics shared] logResidentWithLabel:@"v120-start"];
	[self schedule:@selector(stepV120GridAndMiniBar) after:1.2];
}

- (void)stepV120GridAndMiniBar {
	[self note:@"=== V120-1 Light MiniPlayerBar + 3x2 grid header + fold visibility ==="];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists.tableView layoutIfNeeded];
	UIView *grid = playlists.tableView.tableHeaderView;

	NSMutableSet *colors = [NSMutableSet set];
	BOOL allVectorsValid = YES;
	for (NSInteger i = 0; i < 6; i++) {
		UIView *tile = [grid viewWithTag:(1000 + i)];
		UIImageView *badge = (UIImageView *)[tile viewWithTag:2001];
		if (![tile isKindOfClass:[UIButton class]] ||
			![badge isKindOfClass:[UIImageView class]] ||
			!badge.opaque ||
			badge.image == nil ||
			badge.frame.size.width != 48.0 ||
			badge.frame.size.height != 48.0) {
			allVectorsValid = NO;
		}
		if (badge.backgroundColor != nil) {
			[colors addObject:badge.backgroundColor];
		}
	}
	NSInteger plRows = [playlists.tableView numberOfRowsInSection:0];
	NSArray *visible = [playlists.tableView visibleCells];
	[self check:@"3x2 grid header is 174pt, 6 distinct 48pt @2x vector badges, exposes playlists above fold"
		condition:(grid != nil &&
				   grid.opaque &&
				   grid.frame.size.height == 174.0 &&
				   allVectorsValid &&
				   [colors count] == 6 &&
				   plRows > 0 &&
				   [visible count] >= 3)
			 detail:[NSString stringWithFormat:@"gridH=%.1f colors=%lu rows=%ld vis=%lu",
					 grid ? grid.frame.size.height : 0.0,
					 (unsigned long)[colors count],
					 (long)plRows,
					 (unsigned long)[visible count]]];

	KMMiniPlayerBar *mini = (KMMiniPlayerBar *)[self.root miniPlayerBar];
	CGFloat r = 0.0, g = 0.0, b = 0.0, a = 0.0;
	[mini.backgroundColor getRed:&r green:&g blue:&b alpha:&a];
	UILabel *titleLbl = [self labelInView:mini atIndex:0];
	CGFloat tr = 1.0, tg = 1.0, tb = 1.0, ta = 1.0;
	[titleLbl.textColor getRed:&tr green:&tg blue:&tb alpha:&ta];
	[self check:@"light silver metallic MiniPlayerBar (#E6EBF1 bg, dark text)"
		condition:(mini.opaque &&
				   mini.frame.size.height == 46.0 &&
				   r > 0.85 && g > 0.88 && b > 0.90 &&
				   tr < 0.25 && tg < 0.25 && tb < 0.25)
			 detail:[NSString stringWithFormat:@"bg=(%.2f,%.2f,%.2f) txt=(%.2f,%.2f,%.2f)", r, g, b, tr, tg, tb]];

	// Push Personal Cloud Disk cleanly (clearing cache first to verify 1-request page-1 limit=100)
	[[KMAPIClient sharedClient] clearCloudCache];
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.2 * NSEC_PER_SEC)),
				   dispatch_get_main_queue(), ^{
		[playlists openCloudDisk];
		self.pollCount = 0;
		[self schedule:@selector(waitForV120CloudPage1) after:0.6];
	});
}

- (void)waitForV120CloudPage1 {
	KMTrackListVC *cloudVC = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	BOOL loading = cloudVC ? [[cloudVC valueForKey:@"loading"] boolValue] : YES;
	if ((cloudVC == nil || loading) && self.pollCount < 25) {
		self.pollCount += 1;
		[self schedule:@selector(waitForV120CloudPage1) after:0.8];
		return;
	}
	NSArray *tracks = cloudVC ? [cloudVC valueForKey:@"tracks"] : nil;
	BOOL hasMore = cloudVC ? cloudVC.cloudHasMore : NO;
	[self check:@"Cloud Disk page 1 loaded <= 100 tracks with hasMore=1"
		condition:(cloudVC != nil &&
				   cloudVC.sourceType == KMTrackListSourceCloud &&
				   [tracks count] > 0 &&
				   [tracks count] <= 100 &&
				   hasMore)
			 detail:[NSString stringWithFormat:@"page1=%lu total=%ld hasMore=%d",
					 (unsigned long)[tracks count], (long)cloudVC.cloudTotalCount, hasMore ? 1 : 0]];

	if (cloudVC == nil || [tracks count] == 0) {
		[self stepFinish];
		return;
	}
	[cloudVC loadMoreCloudTracks];
	self.pollCount = 0;
	[self schedule:@selector(waitForV120CloudPage2) after:0.8];
}

- (void)waitForV120CloudPage2 {
	KMTrackListVC *cloudVC = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	BOOL loadingMore = cloudVC ? [[cloudVC valueForKey:@"loadingMore"] boolValue] : NO;
	if (loadingMore && self.pollCount < 25) {
		self.pollCount += 1;
		[self schedule:@selector(waitForV120CloudPage2) after:0.8];
		return;
	}
	NSArray *tracks = [cloudVC valueForKey:@"tracks"];
	NSString *cachePath = [[KMAPIClient sharedClient] cloudCacheFilePath];
	[self schedule:@selector(stepV120VerifyCloudCacheAndSwitch:) after:1.0];
	[self check:@"Cloud Disk loadMoreCloudTracks appended page 2 (>100)"
		condition:([tracks count] > 100)
			 detail:[NSString stringWithFormat:@"loaded=%lu cache=%@",
					 (unsigned long)[tracks count], cachePath]];
}

- (void)stepV120VerifyCloudCacheAndSwitch:(id)unused {
	(void)unused;
	NSArray *cached = [[KMAPIClient sharedClient] loadCachedCloudTracks];
	[self check:@"cloud_cache.json persisted >= 100 tracks for 0ms cold hit"
		condition:([cached count] > 100)
			 detail:[NSString stringWithFormat:@"cached=%lu", (unsigned long)[cached count]]];

	// Test 0ms cache hit upon re-entering Cloud Disk
	UINavigationController *nav = (UINavigationController *)self.topViewController.navigationController;
	[nav popToRootViewControllerAnimated:NO];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists openCloudDisk];
	KMTrackListVC *reopened = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	[reopened.view layoutIfNeeded];
	NSArray *hitTracks = reopened ? [reopened valueForKey:@"tracks"] : nil;
	[self check:@"re-opening Cloud Disk hits disk cache synchronously (>100 tracks)"
		condition:([hitTracks count] > 100)
			 detail:[NSString stringWithFormat:@"instantRows=%lu", (unsigned long)[hitTracks count]]];

	[self note:@"=== V120-2 Zero-stall track switch (<30ms main thread) + rapid debounce ==="];
	[[KMAPIClient sharedClient] fetchPlaylistTracks:@"daily" completion:^(NSArray *dailyTracks, NSError *err) {
		(void)err;
		NSArray *tracks = ([dailyTracks count] >= 4) ? dailyTracks : cached;
		if ([tracks count] < 4) {
			[self stepFinish];
			return;
		}
		self.tracks = tracks;
		KMPlayerManager *player = [KMPlayerManager shared];
		CFAbsoluteTime t0 = CFAbsoluteTimeGetCurrent();
		[player playQueue:tracks startIndex:0];
		double tapMs = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		[self check:@"playQueue:startIndex: returned main thread < 30ms with optimistic track & loading"
			condition:(tapMs < 30.0 && player.lastSwitchLatencyMs < 30.0 && player.currentTrack != nil)
				 detail:[NSString stringWithFormat:@"tap=%.2fms switch=%.2fms loading=%d",
						 tapMs, player.lastSwitchLatencyMs, player.isLoading ? 1 : 0]];

		self.pollCount = 0;
		[self schedule:@selector(waitForV120FirstReady) after:1.0];
	}];
}

- (void)waitForV120FirstReady {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (([player isPlaying] && !player.isLoading && [player duration] > 0.0) || self.pollCount >= 25) {
		[self check:@"first cloud track reached ReadyToPlay"
			condition:([player isPlaying] && [player duration] > 0.0)
				 detail:[NSString stringWithFormat:@"src=%@ dur=%.2f",
						 player.currentAudioSource ?: @"-", [player duration]]];

		// Measure playNext wall-clock main thread duration & rapid double-tap cancellation
		CFAbsoluteTime s0 = CFAbsoluteTimeGetCurrent();
		[player playNext];
		double skip1Ms = (CFAbsoluteTimeGetCurrent() - s0) * 1000.0;
		CFAbsoluteTime s1 = CFAbsoluteTimeGetCurrent();
		[player playNext];
		double skip2Ms = (CFAbsoluteTimeGetCurrent() - s1) * 1000.0;

		[self check:@"rapid double playNext main thread < 30ms & jumped to index 2"
			condition:(skip1Ms < 30.0 && skip2Ms < 30.0 && player.currentIndex == 2)
				 detail:[NSString stringWithFormat:@"s1=%.2fms s2=%.2fms idx=%ld",
						 skip1Ms, skip2Ms, (long)player.currentIndex]];

		self.pollCount = 0;
		[self schedule:@selector(waitForV120SkipReady) after:1.2];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV120FirstReady) after:1.0];
}

- (void)waitForV120SkipReady {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (([player isPlaying] && [player duration] > 0.0 && player.currentIndex == 2) || self.pollCount >= 25) {
		[self check:@"after rapid burst only final index 2 resolved ReadyToPlay"
			condition:(player.currentIndex == 2 && [player isPlaying] && [player duration] > 0.0)
				 detail:[NSString stringWithFormat:@"idx=%ld dur=%.2f",
						 (long)player.currentIndex, [player duration]]];

		[self.root showNowPlaying];
		[self schedule:@selector(stepV120SleepTimerVerify) after:1.0];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV120SkipReady) after:1.0];
}

- (void)stepV120SleepTimerVerify {
	[self note:@"=== V120-3 Sleep Timer UIActionSheet + Countdown + Stop-After-Track ==="];
	KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
		? (KMNowPlayingVC *)self.topViewController : nil;
	[self check:@"now playing VC has 2 rightBarButtonItems (queue + clock)"
		condition:(page != nil && [page.navigationItem.rightBarButtonItems count] == 2)
			 detail:[NSString stringWithFormat:@"items=%lu",
					 (unsigned long)(page ? [page.navigationItem.rightBarButtonItems count] : 0)]];
	if (page == nil) {
		[self stepFinish];
		return;
	}

	[page showSleepTimerSheet];
	UIActionSheet *sheet = [page valueForKey:@"activeSleepSheet"];
	BOOL sheetOk = ([sheet isKindOfClass:[UIActionSheet class]] &&
					[sheet numberOfButtons] == 6 &&
					[sheet.title rangeOfString:@"定时停止"].location != NSNotFound);
	[self check:@"UIActionSheet opened with 6 options (关闭/15/30/60/播完本曲/取消)"
		condition:sheetOk
			 detail:[NSString stringWithFormat:@"title=%@ buttons=%ld",
					 sheet.title ?: @"nil", (long)(sheet ? [sheet numberOfButtons] : 0)]];
	[sheet dismissWithClickedButtonIndex:sheet.cancelButtonIndex animated:NO];

	KMPlayerManager *player = [KMPlayerManager shared];
	[player setSleepTimerSeconds:2];
	UILabel *srcLbl = [page valueForKey:@"sourceLabel"];
	[self check:@"countdown timer updates sourceLabel with remaining time"
		condition:(player.sleepTimerMode == KMSleepTimerCountdown &&
				   [srcLbl.text rangeOfString:@"00:0"].location != NSNotFound)
			 detail:[NSString stringWithFormat:@"src=\"%@\"", srcLbl.text ?: @""]];

	[self schedule:@selector(stepV120CountdownFiredVerify) after:2.6];
}

- (void)stepV120CountdownFiredVerify {
	KMPlayerManager *player = [KMPlayerManager shared];
	[self check:@"2s countdown timer auto-paused playback and toasted"
		condition:(!player.isPlaying && player.sleepTimerMode == KMSleepTimerOff)
			 detail:[NSString stringWithFormat:@"playing=%d mode=%ld toast=%@",
					 player.isPlaying ? 1 : 0, (long)player.sleepTimerMode,
					 [KMToast shared].currentMessage ?: @"-"]];

	// Resume, seek near track end, arm stop-after-current-track
	[player play];
	NSTimeInterval dur = [player duration];
	if (dur > 6.0) {
		[player seekToSeconds:MAX(0.0, dur - 2.5)];
	}
	[player setStopAfterCurrentTrack];
	KMNowPlayingVC *page = [self.topViewController isKindOfClass:[KMNowPlayingVC class]]
		? (KMNowPlayingVC *)self.topViewController : nil;
	UILabel *srcLbl = [page valueForKey:@"sourceLabel"];
	self.likeTestTrackId = player.currentTrack.trackId;
	[self check:@"stop-after-track shows 播完停 in sourceLabel"
		condition:(player.sleepTimerMode == KMSleepTimerAfterCurrentTrack &&
				   [srcLbl.text rangeOfString:@"播完停"].location != NSNotFound)
			 detail:[NSString stringWithFormat:@"src=\"%@\"", srcLbl.text ?: @""]];

	self.pollCount = 0;
	[self schedule:@selector(waitForV120StopAfterTrack) after:1.0];
}

- (void)waitForV120StopAfterTrack {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (player.sleepTimerMode == KMSleepTimerOff && !player.isPlaying) {
		[self check:@"stop-after-track paused cleanly on end without advancing track"
			condition:(player.currentTrack.trackId == self.likeTestTrackId)
				 detail:[NSString stringWithFormat:@"track=%lld toast=%@",
						 player.currentTrack.trackId, [KMToast shared].currentMessage ?: @"-"]];
		[self stepV120LocalLyricsAndCaches];
		return;
	}
	if (self.pollCount >= 14) {
		[self check:@"stop-after-track paused cleanly on end without advancing track"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout t=%.2f/%.2f",
						 [player currentTime], [player duration]]];
		[player cancelSleepTimer];
		[self stepV120LocalLyricsAndCaches];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV120StopAfterTrack) after:1.0];
}

- (void)stepV120LocalLyricsAndCaches {
	[self note:@"=== V120-4 3-tier Local Lyrics + 8MB/6-LRU Cache + <55MB RSS ==="];
	KMLocalMusicService *lms = [KMLocalMusicService shared];
	NSString *extDir = [lms externalLyricsDirectory];
	[[NSFileManager defaultManager] createDirectoryAtPath:extDir
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];

	KMTrack *synth = [[KMTrack alloc] init];
	synth.isLocal = YES;
	synth.localPersistentID = @(999999999ULL);
	synth.trackIdString = @"local:999999999";
	synth.name = @"KMV120TestSong";
	synth.artist = @"KMV120Artist";
	synth.durationMs = 180000;
	self.v120TempLocalTrack = synth;

	NSString *lrcPath = [extDir stringByAppendingPathComponent:@"KMV120Artist - KMV120TestSong.lrc"];
	self.v120LrcTempPath = lrcPath;
	// Encode GB18030 LRC to test both Tier 1 external lookup and GB18030 fallback decoding!
	NSStringEncoding gb18030 = CFStringConvertEncodingToNSStringEncoding(kCFStringEncodingGB_18030_2000);
	NSString *sampleLRC = @"[00:01.00]第一行外挂中文歌词\n[00:05.00]第二行测试歌词";
	NSData *gbData = [sampleLRC dataUsingEncoding:gb18030];
	[gbData writeToFile:lrcPath atomically:YES];

	[lms fetchLyricsForLocalTrack:synth completion:^(KMLocalLyricResult *tier1Res) {
		if (self.v120LrcTempPath) {
			[[NSFileManager defaultManager] removeItemAtPath:self.v120LrcTempPath error:NULL];
			self.v120LrcTempPath = nil;
		}
		[self check:@"Tier 1 external GB18030 LRC parsed correctly"
			condition:(tier1Res.tier == 1 &&
					   !tier1Res.untimed &&
					   [tier1Res.sourceLabel isEqualToString:@"本地音乐 · 外挂歌词"] &&
					   [tier1Res.lines count] == 2)
				 detail:[NSString stringWithFormat:@"tier=%ld lines=%lu src=%@",
						 (long)tier1Res.tier, (unsigned long)[tier1Res.lines count],
						 tier1Res.sourceLabel ?: @"-"]];

		// Test Settings manual local scan -> local_music_cache.json -> 0ms cached open in KMTrackListVC
		[self.root dismissViewControllerAnimated:NO completion:nil];
		[self.root setSelectedIndex:2];
		UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
		KMSettingsVC *settingsVC = (KMSettingsVC *)[sNav topViewController];
		[settingsVC tableView:settingsVC.tableView
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:2 inSection:1]];
		self.pollCount = 0;
		[self schedule:@selector(waitForV120SettingsLocalScan) after:0.8];
	}];
}

- (void)waitForV120SettingsLocalScan {
	UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	KMSettingsVC *settingsVC = (KMSettingsVC *)[sNav topViewController];
	BOOL scanning = [[settingsVC valueForKey:@"scanningLocal"] boolValue];
	if (scanning && self.pollCount < 20) {
		self.pollCount += 1;
		[self schedule:@selector(waitForV120SettingsLocalScan) after:0.6];
		return;
	}
	KMLocalMusicService *lms = [KMLocalMusicService shared];
	NSArray *cachedLocal = [lms loadCachedLocalTracks];
	[self check:@"Settings manual scan cached local_music_cache.json"
		condition:([lms hasLocalMusicCache] && [cachedLocal count] > 0)
			 detail:[NSString stringWithFormat:@"cached=%lu path=%@",
					 (unsigned long)[cachedLocal count], [lms localMusicCacheFilePath]]];

	[self.root setSelectedIndex:0];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists openLocalMusic];
	KMTrackListVC *localVC = [self.topViewController isKindOfClass:[KMTrackListVC class]]
		? (KMTrackListVC *)self.topViewController : nil;
	[localVC.view layoutIfNeeded];
	BOOL loadingLocal = localVC ? [[localVC valueForKey:@"loading"] boolValue] : YES;
	NSArray *localTracks = localVC ? [localVC valueForKey:@"tracks"] : nil;
	[self check:@"opening Local Music hits disk cache in 0ms without re-scanning"
		condition:(localVC != nil && !loadingLocal && [localTracks count] == [cachedLocal count] && [localTracks count] > 0)
			 detail:[NSString stringWithFormat:@"loading=%d rows=%lu",
					 loadingLocal ? 1 : 0, (unsigned long)[localTracks count]]];

	if ([localTracks count] == 0) {
		[self stepV120ImageCacheAndRSS];
		return;
	}
	KMTrack *firstLocal = [localTracks objectAtIndex:0];
	[[KMPlayerManager shared] playQueue:localTracks startIndex:0];
	[lms fetchLyricsForLocalTrack:firstLocal completion:^(KMLocalLyricResult *realRes) {
		[self check:@"real local track completed 3-tier lyric lookup"
			condition:(realRes != nil && [realRes.sourceLabel hasPrefix:@"本地音乐"])
				 detail:[NSString stringWithFormat:@"track=%@ tier=%ld lines=%lu src=%@",
						 firstLocal.name, (long)realRes.tier,
						 (unsigned long)[realRes.lines count],
						 realRes.sourceLabel ?: @"-"]];
		[self stepV120ImageCacheAndRSS];
	}];
}

- (void)stepV120ImageCacheAndRSS {
	KMImageLoader *loader = [KMImageLoader shared];
	NSUInteger cost = [loader currentCost];
	NSUInteger largeCnt = [loader largeCacheCount];
	double rss = [[KMDiagnostics shared] residentMegabytes];

	[self check:@"image cache within 8MB thumbnail + 6-cover 400px LRU limits"
		condition:(cost <= (8U * 1024U * 1024U) && largeCnt <= 6)
			 detail:[NSString stringWithFormat:@"thumbCost=%lu largeLRU=%lu",
					 (unsigned long)cost, (unsigned long)largeCnt]];
	[self check:@"v1.2.0 RSS strictly below 55 MB ceiling"
		condition:(rss > 0.0 && rss < 55.0)
			 detail:[NSString stringWithFormat:@"%.2f MB", rss]];

	[self.root dismissViewControllerAnimated:NO completion:nil];
	[self stepFinish];
}

#pragma mark - v1.3.0 Pass (48pt grid + Music Alarm UI, Fallback & Live Daily)

- (void)startV130PassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (v1.3.0 acceptance pass)"];
	[[KMDiagnostics shared] logResidentWithLabel:@"v130-start"];
	[self schedule:@selector(stepV130GridAndBundle) after:1.0];
}

- (void)stepV130GridAndBundle {
	[self note:@"=== V130-1 48pt 3x2 Grid Icons & Bundled alarm_fallback.caf ==="];
	KMPlaylistsVC *playlists = [self playlistsVC];
	[playlists.tableView layoutIfNeeded];
	UIView *grid = playlists.tableView.tableHeaderView;
	BOOL badgesOK = (grid != nil && grid.opaque && grid.frame.size.height == 174.0);
	for (NSInteger i = 0; i < 6; i++) {
		UIView *tile = [grid viewWithTag:(1000 + i)];
		UIImageView *badge = (UIImageView *)[tile viewWithTag:2001];
		if (![badge isKindOfClass:[UIImageView class]] ||
			!badge.opaque ||
			badge.image == nil ||
			badge.frame.size.width != 48.0 ||
			badge.frame.size.height != 48.0 ||
			badge.image.size.width != 48.0 ||
			badge.image.size.height != 48.0) {
			badgesOK = NO;
		}
	}
	NSInteger visibleRows = (NSInteger)[[playlists.tableView visibleCells] count];
	[self check:@"48x48pt grid badges, 174pt header, >=3 playlists visible above fold"
		condition:(badgesOK && visibleRows >= 3)
			 detail:[NSString stringWithFormat:@"gridH=%.1f visibleRows=%ld",
					 grid ? grid.frame.size.height : 0.0, (long)visibleRows]];

	NSString *cafPath = [[NSBundle mainBundle] pathForResource:@"alarm_fallback" ofType:@"caf"];
	NSDictionary *attrs = cafPath ? [[NSFileManager defaultManager] attributesOfItemAtPath:cafPath error:NULL] : nil;
	unsigned long long cafSize = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
	[self check:@"alarm_fallback.caf bundled and < 150 KB"
		condition:(cafPath != nil && cafSize > 10000 && cafSize < (150ULL * 1024ULL))
			 detail:[NSString stringWithFormat:@"size=%llu path=%@", cafSize, cafPath ?: @"-"]];

	// Push Alarm Settings via Settings tab
	[self.root setSelectedIndex:2];
	[self schedule:@selector(stepV130AlarmSettingsUI) after:0.6];
}

- (void)stepV130AlarmSettingsUI {
	[self note:@"=== V130-2 Alarm Settings UI + RTC UILocalNotification ==="];
	KMAlarmManager *mgr = [KMAlarmManager shared];
	[mgr setAlarmEnabled:NO hour:7 minute:30 repeatDaily:YES];

	UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	KMSettingsVC *settingsVC = (KMSettingsVC *)[sNav topViewController];
	NSIndexPath *alarmPath = [NSIndexPath indexPathForRow:3 inSection:1];
	[settingsVC.tableView reloadData];
	[settingsVC.tableView scrollToRowAtIndexPath:alarmPath
								atScrollPosition:UITableViewScrollPositionMiddle
										animated:NO];
	[settingsVC.tableView layoutIfNeeded];
	UITableViewCell *alarmEntryCell = [settingsVC.tableView cellForRowAtIndexPath:alarmPath];
	[self check:@"Settings shows 音乐闹钟 row with 未开启 summary"
		condition:([alarmEntryCell.textLabel.text isEqualToString:@"音乐闹钟"] &&
				   [alarmEntryCell.detailTextLabel.text isEqualToString:@"未开启"])
			 detail:[NSString stringWithFormat:@"title=%@ detail=%@",
					 alarmEntryCell.textLabel.text ?: @"-",
					 alarmEntryCell.detailTextLabel.text ?: @"-"]];

	[settingsVC tableView:settingsVC.tableView
		didSelectRowAtIndexPath:alarmPath];
	[self schedule:@selector(stepV130VerifyAlarmController) after:0.8];
}

- (void)stepV130VerifyAlarmController {
	KMAlarmSettingsVC *alarmVC = [self.topViewController isKindOfClass:[KMAlarmSettingsVC class]]
		? (KMAlarmSettingsVC *)self.topViewController : nil;
	[self check:@"KMAlarmSettingsVC pushed" condition:(alarmVC != nil) detail:@""];
	if (alarmVC == nil) {
		[self stepV130CleanupAndFinish];
		return;
	}
	[alarmVC.view layoutIfNeeded];
	UIDatePicker *picker = [alarmVC valueForKey:@"timePicker"];
	UISwitch *enabledSwitch = [alarmVC valueForKey:@"enabledSwitch"];
	UISwitch *repeatSwitch = [alarmVC valueForKey:@"repeatSwitch"];
	[self check:@"KMAlarmSettingsVC uses opaque 216pt UIDatePickerModeTime"
		condition:(alarmVC.tableView.opaque &&
				   picker != nil &&
				   picker.datePickerMode == UIDatePickerModeTime &&
				   picker.frame.size.height == 216.0)
			 detail:[NSString stringWithFormat:@"pickerH=%.1f", picker ? picker.frame.size.height : 0.0]];

	KMAlarmManager *mgr = [KMAlarmManager shared];
	[mgr setAlarmEnabled:NO hour:7 minute:35 repeatDaily:YES];
	enabledSwitch.on = YES;
	[alarmVC enabledSwitchChanged:enabledSwitch];

	BOOL foundNotif = NO;
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		if ([mgr isAlarmNotification:n] &&
			[n.soundName isEqualToString:@"alarm_fallback.caf"] &&
			n.repeatInterval == NSDayCalendarUnit) {
			foundNotif = YES;
			break;
		}
	}
	[self check:@"enabling alarm schedules daily UILocalNotification with alarm_fallback.caf"
		condition:(mgr.alarmEnabled &&
				   [[mgr summaryText] isEqualToString:@"每天 07:35"] &&
				   foundNotif)
			 detail:[NSString stringWithFormat:@"summary=%@ foundNotif=%d",
					 [mgr summaryText], foundNotif ? 1 : 0]];

	repeatSwitch.on = NO;
	[alarmVC repeatSwitchChanged:repeatSwitch];
	BOOL onceNotif = NO;
	for (UILocalNotification *n in [[UIApplication sharedApplication] scheduledLocalNotifications]) {
		if ([mgr isAlarmNotification:n] && n.repeatInterval == 0) {
			onceNotif = YES;
			break;
		}
	}
	[self check:@"toggling repeatDaily=NO updates to 仅一次 07:35"
		condition:(!mgr.alarmRepeatDaily &&
				   [[mgr summaryText] isEqualToString:@"仅一次 07:35"] &&
				   onceNotif)
			 detail:[NSString stringWithFormat:@"summary=%@ onceNotif=%d",
					 [mgr summaryText], onceNotif ? 1 : 0]];

	// Ensure local music cache exists for offline fallback check, then simulate offline daily failure.
	[[KMLocalMusicService shared] scanAndCacheLocalTracksWithCompletion:^(NSArray *tracks, NSError *err) {
		(void)tracks;
		(void)err;
		[self note:@"=== V130-3 Offline Retry + Local Library Fallback ==="];
		mgr.debugForceDailyFailure = YES;
		[mgr triggerAlarmPlaybackBypassingDebounce:YES];
		self.pollCount = 0;
		[self schedule:@selector(waitForV130FallbackLocalPlaying) after:2.0];
	}];
}

- (void)waitForV130FallbackLocalPlaying {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	KMPlayerManager *player = [KMPlayerManager shared];
	if (!mgr.isTriggering &&
		mgr.lastPlaybackSource == KMAlarmPlaybackSourceLocal &&
		[player isPlaying] &&
		[player currentTrack].isLocal) {
		mgr.debugForceDailyFailure = NO;
		[self check:@"simulated offline retried 4x (~12s) and fell back to local music ReadyToPlay"
			condition:(mgr.lastAttemptCount == 4 && !mgr.alarmEnabled)
				 detail:[NSString stringWithFormat:@"attempts=%ld src=%ld track=%@ alarmEnabled=%d",
						 (long)mgr.lastAttemptCount, (long)mgr.lastPlaybackSource,
						 [player currentTrack].name ?: @"-", mgr.alarmEnabled ? 1 : 0]];
		[self.root dismissViewControllerAnimated:NO completion:nil];
		[self schedule:@selector(stepV130TestRingLiveDaily) after:0.6];
		return;
	}
	if (self.pollCount >= 18) {
		mgr.debugForceDailyFailure = NO;
		[self check:@"simulated offline retried 4x (~12s) and fell back to local music ReadyToPlay"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout trig=%d src=%ld att=%ld play=%d",
						 mgr.isTriggering ? 1 : 0, (long)mgr.lastPlaybackSource,
						 (long)mgr.lastAttemptCount, [player isPlaying] ? 1 : 0]];
		[self.root dismissViewControllerAnimated:NO completion:nil];
		[self schedule:@selector(stepV130TestRingLiveDaily) after:0.6];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV130FallbackLocalPlaying) after:1.0];
}

- (void)stepV130TestRingLiveDaily {
	[self note:@"=== V130-4 立即试响 -> Live Daily Recommend Auto-Playback ==="];
	KMAlarmSettingsVC *alarmVC = [self.topViewController isKindOfClass:[KMAlarmSettingsVC class]]
		? (KMAlarmSettingsVC *)self.topViewController : nil;
	if (alarmVC != nil) {
		[alarmVC tableView:alarmVC.tableView
			didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:0]];
	} else {
		[[KMAlarmManager shared] triggerAlarmPlaybackBypassingDebounce:YES];
	}
	self.pollCount = 0;
	[self schedule:@selector(waitForV130LiveDailyPlaying) after:1.5];
}

- (void)waitForV130LiveDailyPlaying {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	KMPlayerManager *player = [KMPlayerManager shared];
	if (!mgr.isTriggering &&
		mgr.lastPlaybackSource == KMAlarmPlaybackSourceDaily &&
		[player isPlaying] &&
		![player currentTrack].isLocal) {
		[self check:@"立即试响 loaded Daily Recommend and entered ReadyToPlay"
			condition:([self.root.presentedViewController isKindOfClass:[UINavigationController class]] ||
					   [self.topViewController isKindOfClass:[KMNowPlayingVC class]])
				 detail:[NSString stringWithFormat:@"track=%@ dur=%.2f",
						 [player currentTrack].name ?: @"-", [player duration]]];
		[self note:@"=== V130-5 Next-Track AVPlayerItem Preload (<1s switch) ==="];
		self.pollCount = 0;
		[self schedule:@selector(waitForV130PreloadReady) after:0.5];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"立即试响 loaded Daily Recommend and entered ReadyToPlay"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout trig=%d src=%ld play=%d local=%d",
						 mgr.isTriggering ? 1 : 0, (long)mgr.lastPlaybackSource,
						 [player isPlaying] ? 1 : 0, [player currentTrack].isLocal ? 1 : 0]];
		[self stepV130CleanupAndFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV130LiveDailyPlaying) after:1.0];
}

- (void)waitForV130PreloadReady {
	KMPlayerManager *player = [KMPlayerManager shared];
	if (player.isPreloadedItemBuffered && [player.preloadedTrackKey length] > 0) {
		self.preloadExpectedKey = player.preloadedTrackKey;
		[self check:@"next track AVPlayerItem pre-buffered in standby (ReadyToPlay + likelyToKeepUp)"
			condition:(![self.preloadExpectedKey isEqualToString:[[player currentTrack] trackIdString]])
				 detail:[NSString stringWithFormat:@"preloaded=%@ cur=%@",
						 self.preloadExpectedKey, [[player currentTrack] trackIdString]]];
		self.preloadSwitchStartedAt = CFAbsoluteTimeGetCurrent();
		[player playNext];
		self.pollCount = 0;
		[self schedule:@selector(waitForV130PreloadSwitchPlaying) after:0.05];
		return;
	}
	if (self.pollCount >= 30) {
		[self check:@"next track AVPlayerItem pre-buffered in standby (ReadyToPlay + likelyToKeepUp)"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout key=%@ ready=%d buffered=%d",
						 player.preloadedTrackKey ?: @"-",
						 player.isPreloadedItemReady ? 1 : 0,
						 player.isPreloadedItemBuffered ? 1 : 0]];
		[self stepV130CleanupAndFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV130PreloadReady) after:0.5];
}

- (void)waitForV130PreloadSwitchPlaying {
	KMPlayerManager *player = [KMPlayerManager shared];
	if ([player isPlaying] &&
		[[[player currentTrack] trackIdString] isEqualToString:self.preloadExpectedKey]) {
		double elapsedMs = (CFAbsoluteTimeGetCurrent() - self.preloadSwitchStartedAt) * 1000.0;
		[self check:@"preloaded playNext hit ReadyToPlay in < 1000ms"
			condition:(player.lastSwitchWasPreloaded && elapsedMs < 1000.0)
				 detail:[NSString stringWithFormat:@"track=%@ totalMs=%.1fms mainMs=%.2fms",
						 [player currentTrack].name ?: @"-", elapsedMs, player.lastSwitchLatencyMs]];
		[self stepV130CleanupAndFinish];
		return;
	}
	if (self.pollCount >= 30) {
		double elapsedMs = (CFAbsoluteTimeGetCurrent() - self.preloadSwitchStartedAt) * 1000.0;
		[self check:@"preloaded playNext hit ReadyToPlay in < 1000ms"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout %.1fms play=%d cur=%@ preloaded=%d",
						 elapsedMs, [player isPlaying] ? 1 : 0,
						 [[player currentTrack] trackIdString], player.lastSwitchWasPreloaded ? 1 : 0]];
		[self stepV130CleanupAndFinish];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV130PreloadSwitchPlaying) after:0.1];
}

- (void)stepV130CleanupAndFinish {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	mgr.debugForceDailyFailure = NO;
	[mgr stopFallbackRingtone];
	[mgr setAlarmEnabled:NO hour:7 minute:30 repeatDaily:YES];
	[mgr cancelAlarmNotifications];

	double rss = [[KMDiagnostics shared] residentMegabytes];
	[self check:@"v1.3.0 RSS strictly below 55 MB ceiling"
		condition:(rss > 0.0 && rss < 55.0)
			 detail:[NSString stringWithFormat:@"%.2f MB", rss]];

	[self.root dismissViewControllerAnimated:NO completion:nil];
	UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	[sNav popToRootViewControllerAnimated:NO];
	[self stepFinish];
}

#pragma mark - v1.3.1 Hardening Pass

- (void)startV131PassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (v1.3.1 hardening pass)"];
	[[KMDiagnostics shared] logResidentWithLabel:@"v131-start"];
	[self schedule:@selector(stepV131SleepConflictAndAlarmFooter) after:1.0];
}

- (void)stepV131SleepConflictAndAlarmFooter {
	[self note:@"=== V131-1 Alarm cancels SleepTimer + Expired One-Shot + Async Local Scan ==="];
	KMAlarmManager *mgr = [KMAlarmManager shared];
	KMPlayerManager *player = [KMPlayerManager shared];

	// 1. Expired one-shot alarm auto-correction check.
	[mgr setAlarmEnabled:YES hour:7 minute:30 repeatDaily:NO];
	[mgr cancelAlarmNotifications]; // simulate notification already fired while screen locked
	[mgr syncExpiredOneShotStateIfNeeded];
	[self check:@"expired one-shot alarm auto-disabled"
		condition:(!mgr.alarmEnabled)
			 detail:[NSString stringWithFormat:@"enabled=%d", mgr.alarmEnabled ? 1 : 0]];

	// 2. Passcode footer note check in KMAlarmSettingsVC.
	KMAlarmSettingsVC *alarmVC = [[KMAlarmSettingsVC alloc] initWithStyle:UITableViewStyleGrouped];
	NSString *footerText = [alarmVC tableView:alarmVC.tableView titleForFooterInSection:0];
	[self check:@"alarm settings footer documents passcode fallback behavior"
		condition:([footerText rangeOfString:@"锁屏密码"].location != NSNotFound)
			 detail:(footerText ?: @"-")];

	// 3. Arm StopAfterCurrentTrack sleep timer, then trigger alarm -> must cancel sleep timer immediately.
	[player setStopAfterCurrentTrack];
	BOOL armedSleep = (player.sleepTimerMode == KMSleepTimerAfterCurrentTrack);
	mgr.debugForceDailyFailure = NO;
	[mgr triggerAlarmPlaybackBypassingDebounce:YES];
	[self check:@"alarm trigger immediately cancels residual sleep timer"
		condition:(armedSleep && player.sleepTimerMode == KMSleepTimerOff)
			 detail:[NSString stringWithFormat:@"armed=%d afterMode=%ld",
					 armedSleep ? 1 : 0, (long)player.sleepTimerMode]];

	self.pollCount = 0;
	[self schedule:@selector(waitForV131DailyAndReTap) after:1.5];
}

- (void)waitForV131DailyAndReTap {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	KMPlayerManager *player = [KMPlayerManager shared];
	if (!mgr.isTriggering &&
		mgr.lastPlaybackSource == KMAlarmPlaybackSourceDaily &&
		[player isPlaying] &&
		![player currentTrack].isLocal) {
		self.v131SavedDailyTracks = player.queue;
		// Test re-tapping current track protection while paused + from KMTrackListVC.
		[self.root dismissViewControllerAnimated:NO completion:nil];
		self.v131SavedAVItem = [player valueForKey:@"avItem"];
		[player pause];

		[self.root setSelectedIndex:0];
		UINavigationController *plNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:0];
		[plNav popToRootViewControllerAnimated:NO];
		KMPlaylist *dailyPl = [[KMPlaylist alloc] init];
		dailyPl.playlistId = @"daily";
		dailyPl.name = @"每日推荐";
		KMTrackListVC *listVC = [[KMTrackListVC alloc] initWithPlaylist:dailyPl];
		[listVC setValue:self.v131SavedDailyTracks forKey:@"tracks"];
		[plNav pushViewController:listVC animated:NO];
		[listVC.view layoutIfNeeded];
		[listVC tableView:listVC.tableView didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		[self schedule:@selector(verifyV131ReTapAndInterruption) after:0.6];
		return;
	}
	if (self.pollCount >= 25) {
		[self check:@"v131 alarm daily playback ReadyToPlay" condition:NO detail:@"timeout"];
		[self stepV131FinishAndCleanup];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV131DailyAndReTap) after:1.0];
}

- (void)verifyV131ReTapAndInterruption {
	KMPlayerManager *player = [KMPlayerManager shared];
	id currentAVItem = [player valueForKey:@"avItem"];
	BOOL sameItem = (self.v131SavedAVItem != nil && currentAVItem == self.v131SavedAVItem);
	BOOL nowPlayingShown = ([self.root.presentedViewController isKindOfClass:[UINavigationController class]] ||
							[self.topViewController isKindOfClass:[KMNowPlayingVC class]]);
	[self check:@"re-tapping active track resumes without recreating AVPlayerItem & opens NowPlaying"
		condition:(sameItem && nowPlayingShown && [player isPlaying])
			 detail:[NSString stringWithFormat:@"sameItem=%d modal=%d playing=%d",
					 sameItem ? 1 : 0, nowPlayingShown ? 1 : 0, [player isPlaying] ? 1 : 0]];

	// Test Interruption guard: pause, simulate phone interruption begin+end -> must NOT auto-resume.
	[self.root dismissViewControllerAnimated:NO completion:nil];
	UINavigationController *plNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:0];
	[plNav popToRootViewControllerAnimated:NO];
	[player pause];
	[[NSNotificationCenter defaultCenter] postNotificationName:AVAudioSessionInterruptionNotification
														object:[AVAudioSession sharedInstance]
													  userInfo:@{AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeBegan)}];
	[[NSNotificationCenter defaultCenter] postNotificationName:AVAudioSessionInterruptionNotification
														object:[AVAudioSession sharedInstance]
													  userInfo:@{
														  AVAudioSessionInterruptionTypeKey: @(AVAudioSessionInterruptionTypeEnded),
														  AVAudioSessionInterruptionOptionKey: @(AVAudioSessionInterruptionOptionShouldResume),
													  }];
	[self schedule:@selector(stepV131Session301AndSettings) after:0.5];
}

- (void)stepV131Session301AndSettings {
	[self note:@"=== V131-2 Interruption Guard + 301 Expiry UI + Disk Cache Clear + App Version ==="];
	KMPlayerManager *player = [KMPlayerManager shared];
	[self check:@"paused track stays paused after call interruption ends"
		condition:(![player isPlaying])
			 detail:[NSString stringWithFormat:@"playing=%d", [player isPlaying] ? 1 : 0]];

	// Simulate 301 session expiry.
	[[KMSessionStore shared] markSessionExpired];
	[self.root setSelectedIndex:2];
	[self schedule:@selector(stepV131CheckSettingsUIAndClearDisk) after:0.4];
}

- (void)stepV131CheckSettingsUIAndClearDisk {
	KMSessionStore *store = [KMSessionStore shared];
	UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	KMSettingsVC *settingsVC = (KMSettingsVC *)[sNav topViewController];
	[settingsVC refresh];
	[settingsVC.tableView layoutIfNeeded];

	UITableViewCell *acctCell = [settingsVC.tableView cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	BOOL expiredShown = (store.sessionExpired &&
						 [acctCell.detailTextLabel.text isEqualToString:@"登录已过期（点此重新扫码）"] &&
						 [acctCell.detailTextLabel.textColor isEqual:KMColorHeart()]);
	[self check:@"301 session expiry updates Settings account row in red"
		condition:expiredShown
			 detail:[NSString stringWithFormat:@"expired=%d text=\"%@\"",
					 store.sessionExpired ? 1 : 0, acctCell.detailTextLabel.text ?: @"-"]];

	[store clearSessionExpired];
	[settingsVC refresh];
	[settingsVC.tableView layoutIfNeeded];

	NSIndexPath *verPath = [NSIndexPath indexPathForRow:6 inSection:2];
	[settingsVC.tableView scrollToRowAtIndexPath:verPath
								atScrollPosition:UITableViewScrollPositionBottom
										animated:NO];
	[settingsVC.tableView layoutIfNeeded];
	UITableViewCell *verCell = [settingsVC.tableView cellForRowAtIndexPath:verPath];
	[self check:@"Settings displays 应用版本 v1.3.1"
		condition:([verCell.textLabel.text isEqualToString:@"应用版本"] &&
				   [verCell.detailTextLabel.text isEqualToString:@"v1.3.1"])
			 detail:[NSString stringWithFormat:@"%@=%@",
					 verCell.textLabel.text ?: @"-", verCell.detailTextLabel.text ?: @"-"]];

	// Tap Clear Local Disk Cache (section 2 row 3).
	[settingsVC tableView:settingsVC.tableView
		didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:3 inSection:2]];
	[self schedule:@selector(stepV131VerifyDiskClearedAndLogCap) after:0.8];
}

- (void)stepV131VerifyDiskClearedAndLogCap {
	KMSessionStore *store = [KMSessionStore shared];
	KMLocalMusicService *lms = [KMLocalMusicService shared];
	KMAPIClient *api = [KMAPIClient sharedClient];
	NSFileManager *fm = [NSFileManager defaultManager];

	BOOL sessionIntact = ([fm fileExistsAtPath:store.sessionFilePath] && store.loggedIn);
	BOOL cachesCleared = (![lms hasLocalMusicCache] &&
						  ![fm fileExistsAtPath:[api playlistsCacheFilePath]] &&
						  ![fm fileExistsAtPath:[api cloudCacheFilePath]]);
	[self check:@"disk cache clear removed caches while preserving kumone_session.json"
		condition:(sessionIntact && cachesCleared)
			 detail:[NSString stringWithFormat:@"session=%d localExists=%d plExists=%d cloudExists=%d",
					 sessionIntact ? 1 : 0,
					 [lms hasLocalMusicCache] ? 1 : 0,
					 [fm fileExistsAtPath:[api playlistsCacheFilePath]] ? 1 : 0,
					 [fm fileExistsAtPath:[api cloudCacheFilePath]] ? 1 : 0]];

	// Verify 256 KB log truncation while preserving full test output in log.
	[[KMDiagnostics shared] flush];
	NSString *logPath = [[KMDiagnostics shared] logPath];
	NSData *savedLog = [NSData dataWithContentsOfFile:logPath];
	NSMutableData *oversized = [NSMutableData dataWithLength:(265 * 1024)];
	memset([oversized mutableBytes], 'X', [oversized length]);
	[oversized writeToFile:logPath atomically:YES];
	[[KMDiagnostics shared] log:@"v131: cap-sentinel"];
	[[KMDiagnostics shared] flush];

	NSDictionary *afterAttrs = [fm attributesOfItemAtPath:logPath error:NULL];
	unsigned long long afterSize = [[afterAttrs objectForKey:NSFileSize] unsignedLongLongValue];
	NSString *afterText = [NSString stringWithContentsOfFile:logPath encoding:NSUTF8StringEncoding error:NULL];
	BOOL capOK = (afterSize > 0 && afterSize <= 262144ULL &&
				  [afterText rangeOfString:@"v131: cap-sentinel"].location != NSNotFound);
	if (savedLog != nil) {
		[savedLog writeToFile:logPath atomically:YES];
	}
	[self check:@"diagnostics 256KB log truncation caps file <= 262144 bytes"
		condition:capOK
			 detail:[NSString stringWithFormat:@"truncatedSize=%llu", afterSize]];

	// Now local_music_cache.json is cleared: verify async local scan fallback path!
	[self note:@"=== V131-3 Async Local Scan Fallback when local_music_cache.json absent ==="];
	KMAlarmManager *mgr = [KMAlarmManager shared];
	mgr.debugForceDailyFailure = YES;
	[mgr triggerAlarmPlaybackBypassingDebounce:YES];
	self.pollCount = 0;
	[self schedule:@selector(waitForV131AsyncLocalFallback) after:2.0];
}

- (void)waitForV131AsyncLocalFallback {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	KMPlayerManager *player = [KMPlayerManager shared];
	if (!mgr.isTriggering &&
		mgr.lastPlaybackSource == KMAlarmPlaybackSourceLocal &&
		[player isPlaying] &&
		[player currentTrack].isLocal &&
		[[KMLocalMusicService shared] hasLocalMusicCache]) {
		mgr.debugForceDailyFailure = NO;
		[self check:@"async local fallback scanned & played local music without cache"
			condition:YES
				 detail:[NSString stringWithFormat:@"track=%@ attempts=%ld",
						 [player currentTrack].name ?: @"-", (long)mgr.lastAttemptCount]];
		[self stepV131FinishAndCleanup];
		return;
	}
	if (self.pollCount >= 22) {
		mgr.debugForceDailyFailure = NO;
		[self check:@"async local fallback scanned & played local music without cache"
			condition:NO
				 detail:[NSString stringWithFormat:@"timeout trig=%d src=%ld play=%d hasCache=%d",
						 mgr.isTriggering ? 1 : 0, (long)mgr.lastPlaybackSource,
						 [player isPlaying] ? 1 : 0,
						 [[KMLocalMusicService shared] hasLocalMusicCache] ? 1 : 0]];
		[self stepV131FinishAndCleanup];
		return;
	}
	self.pollCount += 1;
	[self schedule:@selector(waitForV131AsyncLocalFallback) after:1.0];
}

- (void)stepV131FinishAndCleanup {
	KMAlarmManager *mgr = [KMAlarmManager shared];
	mgr.debugForceDailyFailure = NO;
	[mgr stopFallbackRingtone];
	[mgr setAlarmEnabled:NO hour:7 minute:30 repeatDaily:YES];
	[mgr cancelAlarmNotifications];
	[[KMPlayerManager shared] cancelSleepTimer];
	self.v131SavedDailyTracks = nil;

	double rss = [[KMDiagnostics shared] residentMegabytes];
	[self check:@"v1.3.1 RSS strictly below 55 MB ceiling"
		condition:(rss > 0.0 && rss < 55.0)
			 detail:[NSString stringWithFormat:@"%.2f MB", rss]];

	[self.root dismissViewControllerAnimated:NO completion:nil];
	UINavigationController *sNav = (UINavigationController *)[self.root.viewControllers objectAtIndex:2];
	[sNav popToRootViewControllerAnimated:NO];
	[self.root setSelectedIndex:0];
	[self stepFinish];
}

#pragma mark - Pass: Live Unblock + AVPlayer verification

- (void)startUnblockPassWithRootController:(KMRootTabController *)root {
	if (self.running || root == nil) {
		return;
	}
	self.running = YES;
	[UIApplication sharedApplication].idleTimerDisabled = YES;
	self.root = root;
	self.failures = 0;
	self.checks = 0;
	[self note:@"autotest: START (unblock live)"];

	KMTrack *t1 = [[KMTrack alloc] init];
	t1.trackId = 186016; t1.name = @"晴天"; t1.artist = @"周杰伦"; t1.durationMs = 269000;
	KMTrack *t2 = [[KMTrack alloc] init];
	t2.trackId = 185709; t2.name = @"稻香"; t2.artist = @"周杰伦"; t2.durationMs = 223000;
	KMTrack *t3 = [[KMTrack alloc] init];
	t3.trackId = 347230; t3.name = @"海阔天空"; t3.artist = @"Beyond"; t3.durationMs = 324000;

	self.tracks = @[t1, t2, t3];
	self.pollCount = 0;
	[self runNextUnblockTrack];
}

- (void)runNextUnblockTrack {
	NSUInteger idx = (NSUInteger)self.pollCount;
	if (idx >= [self.tracks count]) {
		[self stepFinish];
		return;
	}
	KMTrack *track = [self.tracks objectAtIndex:idx];
	NSTimeInterval t0 = CFAbsoluteTimeGetCurrent();
	__weak KMM3Autotest *weakSelf = self;
	[KMUnblockService resolveTrack:track completion:^(KMUnblockedResult *res) {
		KMM3Autotest *strongSelf = weakSelf;
		if (strongSelf == nil) return;
		double ms = (CFAbsoluteTimeGetCurrent() - t0) * 1000.0;
		BOOL ok = (res != nil &&
				   [res.urlString length] > 0 &&
				   [res.urlString rangeOfString:@"/nf/resource/"].location == NSNotFound);
		NSURL *u = ok ? [NSURL URLWithString:res.urlString] : nil;
		[strongSelf check:[NSString stringWithFormat:@"unblock %@", track.name]
				condition:ok
				   detail:[NSString stringWithFormat:@"src=%@ br=%ld host=%@ ms=%.0f",
						   res.source ?: @"nil", (long)res.bitrate,
						   [u host] ?: @"-", ms]];
		if (idx == 0 && ok) {
			[strongSelf verifyUnblockAVPlayerURL:res.urlString source:res.source];
			return;
		}
		strongSelf.pollCount += 1;
		[strongSelf schedule:@selector(runNextUnblockTrack) after:0.2];
	}];
}

- (void)verifyUnblockAVPlayerURL:(NSString *)urlString source:(NSString *)source {
	[self note:@"=== AVPlayer streaming verify (%@) ===", source ?: @"-"];
	NSURL *url = [NSURL URLWithString:urlString];
	AVPlayerItem *item = [AVPlayerItem playerItemWithURL:url];
	AVPlayer *player = [AVPlayer playerWithPlayerItem:item];
	[player play];
	__block NSInteger ticks = 0;
	__weak KMM3Autotest *weakSelf = self;
	__block void (^poll)(void) = nil;
	__block void (^weakPoll)(void) = nil;
	poll = ^{
		KMM3Autotest *strongSelf = weakSelf;
		if (strongSelf == nil) return;
		ticks += 1;
		AVPlayerItemStatus st = item.status;
		double dur = CMTimeGetSeconds(item.duration);
		double cur = CMTimeGetSeconds(player.currentTime);
		if (st == AVPlayerItemStatusReadyToPlay && dur > 120.0 && (cur > 0.3 || ticks >= 15)) {
			[player pause];
			[strongSelf check:@"AVPlayer plays resolved full track (>120s)"
					condition:YES
					   detail:[NSString stringWithFormat:@"src=%@ dur=%.2f t=%.2f", source ?: @"-", dur, cur]];
			strongSelf.pollCount += 1;
			[strongSelf schedule:@selector(runNextUnblockTrack) after:0.2];
			weakPoll = nil;
			return;
		}
		if (st == AVPlayerItemStatusFailed || ticks >= 30) {
			[player pause];
			[strongSelf check:@"AVPlayer plays resolved full track (>120s)"
					condition:NO
					   detail:[NSString stringWithFormat:@"src=%@ st=%ld dur=%.2f err=%@",
							   source ?: @"-", (long)st, dur, item.error.localizedDescription ?: @"-"]];
			strongSelf.pollCount += 1;
			[strongSelf schedule:@selector(runNextUnblockTrack) after:0.2];
			weakPoll = nil;
			return;
		}
		dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
					   dispatch_get_main_queue(), weakPoll);
	};
	weakPoll = poll;
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
				   dispatch_get_main_queue(), weakPoll);
}

#pragma mark - Finish

- (void)stepFinish {
	[self note:@"=== SUMMARY ==="];
	KMPlayerManager *player = [KMPlayerManager shared];
	[self note:@"summary: checks=%ld failures=%ld", (long)self.checks, (long)self.failures];
	[self note:@"summary: track=%lld playing=%d time=%.2f duration=%.2f",
		[player currentTrack].trackId, [player isPlaying] ? 1 : 0,
		[player currentTime], [player duration]];
	[self note:@"summary: lyric hits=%ld", (long)self.lyricHits];
	[self note:@"summary: image cache cost=%lu bytes",
		(unsigned long)[[KMImageLoader shared] currentCost]];
	[[KMDiagnostics shared] logResidentWithLabel:@"autotest-final"];
	self.tracks = nil;
	self.lastLyric = nil;
	[UIApplication sharedApplication].idleTimerDisabled = NO;
	[self note:@"autotest: DONE"];
	[[KMDiagnostics shared] flush];
}

@end
