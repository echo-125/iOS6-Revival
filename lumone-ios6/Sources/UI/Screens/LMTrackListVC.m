#import "LMTrackListVC.h"
#import "LMTheme.h"
#import "LMTrackRow.h"
#import "LMTrack.h"
#import "LMLibraryService.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingVC.h"
#import "LMToast.h"
#import "LMBackButton.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"

@interface LMTrackListVC ()
@property (nonatomic, assign) LMTrackListSource source;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *screenTitle;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, strong) NSMutableArray *tracks;
@end

@implementation LMTrackListVC

- (instancetype)initWithSource:(LMTrackListSource)source
					identifier:(NSString *)identifier
						 title:(NSString *)title {
	return [self initWithSource:source identifier:identifier title:title coverPath:nil];
}

- (instancetype)initWithSource:(LMTrackListSource)source
					identifier:(NSString *)identifier
						 title:(NSString *)title
					 coverPath:(NSString *)coverPath {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_source = source;
		_identifier = [identifier copy];
		_screenTitle = [title copy];
		_coverPath = [coverPath copy];
		_tracks = [NSMutableArray array];
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = self.screenTitle;
	[LMBackButton installBackOn:self];
	[self buildHeader];
	[self load];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 112.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;

	UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(12, 10, 52, 52)];
	cover.backgroundColor = LMColorElevated();
	cover.opaque = YES;
	cover.contentMode = UIViewContentModeScaleAspectFill;
	cover.image = LMImagePlaceholderCover(52.0, 8.0);
	[header addSubview:cover];
	if ([self.coverPath length] > 0) {
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:self.coverPath size:104];
		UIImage *cached = [[LMImageLoader shared] cachedImageForURL:url];
		if (cached != nil) cover.image = cached;
		else if (url != nil) {
			__weak UIImageView *weakCover = cover;
			[[LMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
				if (image != nil) weakCover.image = image;
			}];
		}
	}

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(76, 14, 232, 24)];
	title.backgroundColor = LMColorBase();
	title.opaque = YES;
	title.font = LMFontTitle();
	title.textColor = LMColorTextPrimary();
	title.lineBreakMode = NSLineBreakByTruncatingTail;
	title.text = self.screenTitle;
	[header addSubview:title];

	UILabel *count = [[UILabel alloc] initWithFrame:CGRectMake(76, 39, 232, 16)];
	count.backgroundColor = LMColorBase();
	count.opaque = YES;
	count.font = LMFontSub();
	count.textColor = LMColorTextSecondary();
	count.text = @"加载中…";
	count.tag = 0x51;
	[header addSubview:count];

	UIButton *playAll = [UIButton buttonWithType:UIButtonTypeCustom];
	playAll.frame = CGRectMake(12, 72, 118, 30);
	playAll.backgroundColor = LMColorBase();
	playAll.opaque = YES;
	[playAll setBackgroundImage:LMImageCapsule(LMColorAccent(), LMColorAccent(), 30.0)
		forState:UIControlStateNormal];
	[playAll setTitle:@"▶ 播放全部" forState:UIControlStateNormal];
	[playAll setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	playAll.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:12.0];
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
		UILabel *count = (UILabel *)[self_.tableView.tableHeaderView viewWithTag:0x51];
		if (count != nil) {
			count.text = [NSString stringWithFormat:@"%lu 首", (unsigned long)[self_.tracks count]];
		}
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

- (void)applyQueueContext {
	[LMPlaybackCoordinator shared].queueContext =
		(self.source == LMTrackListSourcePersonalFM) ? @"fm" : nil;
}

- (void)playAllTapped {
	if ([self.tracks count] == 0) return;
	[self applyQueueContext];
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:0];
	[[LMPlaybackCoordinator shared] play];
	LMNowPlayingVC *vc = [[LMNowPlayingVC alloc] init];
	[self presentViewController:vc animated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return [self.tracks count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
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
	(void)tableView;
	[self applyQueueContext];
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:indexPath.row];
	[[LMPlaybackCoordinator shared] play];
	LMNowPlayingVC *vc = [[LMNowPlayingVC alloc] init];
	[self presentViewController:vc animated:YES completion:nil];
}

@end