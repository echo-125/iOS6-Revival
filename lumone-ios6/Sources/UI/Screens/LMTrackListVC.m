#import "LMTrackListVC.h"
#import "LMTheme.h"
#import "LMTrackRow.h"
#import "LMTrack.h"
#import "LMLibraryService.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingVC.h"
#import "LMToast.h"

@interface LMTrackListVC ()
@property (nonatomic, assign) LMTrackListSource source;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *screenTitle;
@property (nonatomic, strong) NSMutableArray *tracks;
@end

@implementation LMTrackListVC

- (instancetype)initWithSource:(LMTrackListSource)source
					identifier:(NSString *)identifier
						 title:(NSString *)title {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_source = source;
		_identifier = [identifier copy];
		_screenTitle = [title copy];
		_tracks = [NSMutableArray array];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = self.screenTitle;
	[self buildHeader];
	[self load];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 92.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 288, 24)];
	title.backgroundColor = LMColorBase();
	title.opaque = YES;
	title.font = LMFontTitle();
	title.textColor = LMColorTextPrimary();
	title.text = self.screenTitle;
	[header addSubview:title];

	UIButton *playAll = [UIButton buttonWithType:UIButtonTypeCustom];
	playAll.frame = CGRectMake(16, 44, 120, 34);
	playAll.backgroundColor = LMColorAccent();
	playAll.opaque = YES;
	[playAll setTitle:@"播放全部" forState:UIControlStateNormal];
	[playAll setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	playAll.titleLabel.font = LMFontSection();
	[playAll addTarget:self action:@selector(playAllTapped) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:playAll];

	self.tableView.tableHeaderView = header;
}

- (void)load {
	__weak LMTrackListVC *weakSelf = self;
	LMLibraryTracksCompletion handler = ^(NSArray *tracks, NSError *error) {
		LMTrackListVC *self_ = weakSelf;
		if (self_ == nil) return;
		[self_.tracks removeAllObjects];
		if (error != nil) {
			[self_ showEmpty:@"加载失败，请稍后重试"];
		} else {
			[self_.tracks addObjectsFromArray:tracks];
			if ([self_.tracks count] == 0) [self_ showEmpty:@"空列表"];
			else [self_ hideEmpty];
		}
		[self_.tableView reloadData];
	};
	if (self.source == LMTrackListSourcePlaylist) {
		[[LMLibraryService shared] fetchPlaylistTracks:self.identifier completion:handler];
	} else if (self.source == LMTrackListSourceDaily) {
		[[LMLibraryService shared] fetchDailyRecommendWithCompletion:handler];
	} else if (self.source == LMTrackListSourcePersonalFM) {
		[[LMLibraryService shared] fetchPersonalFMWithCompletion:handler];
	} else if (self.source == LMTrackListSourceIntelligence) {
		[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:0 playlistId:0 completion:handler];
	} else if (self.source == LMTrackListSourceCloud) {
		[[LMLibraryService shared] fetchCloudTracksWithOffset:0 limit:100
			completion:^(NSArray *tracks, BOOL hasMore, NSInteger total, NSError *error) {
				handler(tracks, error);
			}];
	} else if (self.source == LMTrackListSourceArtistHot) {
		[[LMLibraryService shared] fetchArtistHotTracks:[self.identifier longLongValue] completion:handler];
	} else if (self.source == LMTrackListSourceAlbum) {
		[[LMLibraryService shared] fetchAlbumTracks:[self.identifier longLongValue] completion:handler];
	}
}

- (void)playAllTapped {
	if ([self.tracks count] == 0) return;
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:0];
	[[LMPlaybackCoordinator shared] play];
	LMNowPlayingVC *vc = [[LMNowPlayingVC alloc] init];
	[self presentViewController:vc animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [self.tracks count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return 56.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"trk";
	LMTrackRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	}
	BOOL current = ([[LMPlaybackCoordinator shared] currentIndex] == (NSInteger)indexPath.row) &&
		[[LMPlaybackCoordinator shared] currentTrack] != nil;
	[cell configureWithTrack:[self.tracks objectAtIndex:indexPath.row] isCurrent:current isPlaying:NO];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:indexPath.row];
	[[LMPlaybackCoordinator shared] play];
	LMNowPlayingVC *vc = [[LMNowPlayingVC alloc] init];
	[self presentViewController:vc animated:YES completion:nil];
}

@end
