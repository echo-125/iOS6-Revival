#import "KMTrackListVC.h"

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMLocalMusicService.h"
#import "KMPlayerManager.h"
#import "KMPlaylist.h"
#import "KMRootTabController.h"
#import "KMToast.h"
#import "KMTrack.h"
#import "KMTrackCell.h"
#import "KMUITheme.h"

@interface KMTrackListVC ()
@property (nonatomic, assign) KMTrackListSourceType sourceType;
@property (nonatomic, strong) KMPlaylist *playlist;
@property (nonatomic, assign) long long targetId;
@property (nonatomic, strong) NSArray *tracks;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL loadingMore;
@property (nonatomic, assign) BOOL initialLoadDone;
@property (nonatomic, assign) BOOL cloudSyncedOnce;
@property (nonatomic, assign) BOOL cloudHasMore;
@property (nonatomic, assign) NSInteger cloudTotalCount;
@property (nonatomic, assign) NSInteger cloudNextOffset;
@property (nonatomic, strong) UIView *emptyFooterView;
@property (nonatomic, strong) UIView *moreFooterView;
@property (nonatomic, strong) UIButton *moreButton;
@property (nonatomic, strong) UIActivityIndicatorView *moreSpinner;
@end

@implementation KMTrackListVC

- (instancetype)initWithPlaylist:(KMPlaylist *)playlist {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_sourceType = KMTrackListSourcePlaylist;
		_playlist = playlist;
		_tracks = @[];
		self.title = playlist.name ?: @"曲目";
	}
	return self;
}

- (instancetype)initWithCloud {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_sourceType = KMTrackListSourceCloud;
		_tracks = @[];
		self.title = @"个人云盘";
	}
	return self;
}

- (instancetype)initWithArtistId:(long long)artistId name:(NSString *)name {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_sourceType = KMTrackListSourceArtist;
		_targetId = artistId;
		_tracks = @[];
		self.title = [name length] > 0 ? name : @"歌手热门";
	}
	return self;
}

- (instancetype)initWithAlbumId:(long long)albumId name:(NSString *)name {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_sourceType = KMTrackListSourceAlbum;
		_targetId = albumId;
		_tracks = @[];
		self.title = [name length] > 0 ? name : @"专辑曲目";
	}
	return self;
}

- (instancetype)initWithLocalMusic {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		_sourceType = KMTrackListSourceLocal;
		_tracks = @[];
		self.title = @"本地音乐";
	}
	return self;
}

- (void)dealloc {
	self.tracks = nil;
	self.tableView.dataSource = nil;
	self.tableView.delegate = nil;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	[self.tableView registerClass:[KMTrackCell class]
		   forCellReuseIdentifier:[KMTrackCell reuseIdentifier]];

	NSString *rightTitle = (self.sourceType == KMTrackListSourceLocal) ? @"扫描" : @"刷新";
	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:rightTitle
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(manualReload)];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerTrackDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerStateDidChangeNotification
											   object:nil];

	self.emptyMessage = @"正在加载…";
	if (self.sourceType == KMTrackListSourceLocal) {
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleLocalCacheUpdate:)
													 name:kKMLocalMusicCacheDidUpdateNotification
												   object:nil];
		KMLocalMusicService *lms = [KMLocalMusicService shared];
		if ([lms hasLocalMusicCache]) {
			NSArray *cached = [lms loadCachedLocalTracks];
			self.tracks = cached ?: @[];
			self.initialLoadDone = YES;
			self.emptyMessage = @"未找到本地可播歌曲";
			[[KMDiagnostics shared] log:@"local-music: 0ms cache hit (%lu tracks)",
				(unsigned long)[self.tracks count]];
			[self updateEmptyState];
		} else {
			self.emptyMessage = @"尚未扫描本地音乐\n请在「设置 → 扫描本地音乐」或点右上角「扫描」";
			[self updateEmptyState];
		}
	} else if (self.sourceType == KMTrackListSourceCloud) {
		self.emptyFooterView = [[UIView alloc] initWithFrame:CGRectZero];
		UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kKMScreenWidth, kKMRowHeight)];
		footer.opaque = YES;
		footer.backgroundColor = KMColorBackground();
		UIButton *moreBtn = [UIButton buttonWithType:UIButtonTypeRoundedRect];
		moreBtn.frame = CGRectMake(16.0, 8.0, kKMScreenWidth - 32.0, 36.0);
		moreBtn.opaque = YES;
		moreBtn.backgroundColor = KMColorBackground();
		[moreBtn setTitle:@"加载更多" forState:UIControlStateNormal];
		[moreBtn addTarget:self action:@selector(loadMoreCloudTracks) forControlEvents:UIControlEventTouchUpInside];
		[footer addSubview:moreBtn];
		UIActivityIndicatorView *spin = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
		spin.center = CGPointMake(kKMScreenWidth - 46.0, 26.0);
		spin.hidesWhenStopped = YES;
		[footer addSubview:spin];
		self.moreButton = moreBtn;
		self.moreSpinner = spin;
		self.moreFooterView = footer;

		NSArray *cached = [[KMAPIClient sharedClient] loadCachedCloudTracks];
		if ([cached count] > 0) {
			self.tracks = cached;
			self.cloudNextOffset = (NSInteger)[cached count];
			self.cloudHasMore = YES;
			self.initialLoadDone = YES;
			[[KMDiagnostics shared] log:@"cloud: 0ms cache hit (%lu tracks)",
				(unsigned long)[cached count]];
			[self updateEmptyState];
			[self updateCloudFooter];
		}
	}
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self refreshNowPlayingHighlight];
}

- (void)handleLocalCacheUpdate:(NSNotification *)notification {
	(void)notification;
	if (self.sourceType != KMTrackListSourceLocal) {
		return;
	}
	NSArray *cached = [[KMLocalMusicService shared] loadCachedLocalTracks];
	self.tracks = cached ?: @[];
	self.initialLoadDone = YES;
	self.emptyMessage = @"未找到本地可播歌曲";
	[self.tableView reloadData];
	[self updateEmptyState];
	[self refreshNowPlayingHighlight];
}

- (void)viewDidAppear:(BOOL)animated {
	[super viewDidAppear:animated];
	if (self.sourceType == KMTrackListSourceLocal) {
		// Never auto-scan MPMediaQuery on open; rely strictly on local_music_cache.json
		// unless user manually triggers scan here or in Settings.
		return;
	}
	if (self.sourceType == KMTrackListSourceCloud) {
		if (!self.cloudSyncedOnce && !self.loading) {
			self.cloudSyncedOnce = YES;
			[self reloadWithManual:NO];
		}
		return;
	}
	if ([self.tracks count] == 0 && !self.loading) {
		[self reload];
	}
}

#pragma mark - Data

- (void)manualReload {
	[self reloadWithManual:YES];
}

- (void)reload {
	[self reloadWithManual:NO];
}

- (void)updateCloudFooter {
	if (self.sourceType != KMTrackListSourceCloud) {
		return;
	}
	BOOL show = (self.cloudHasMore && [self.tracks count] > 0);
	UIView *target = show ? self.moreFooterView : self.emptyFooterView;
	if (self.tableView.tableFooterView != target) {
		self.tableView.tableFooterView = target;
	}
	self.moreButton.enabled = !self.loadingMore;
	if (self.loadingMore) {
		[self.moreButton setTitle:@"正在加载更多…" forState:UIControlStateNormal];
		[self.moreSpinner startAnimating];
	} else {
		[self.moreButton setTitle:@"加载更多" forState:UIControlStateNormal];
		[self.moreSpinner stopAnimating];
	}
}

- (NSArray *)mergeCloudPage:(NSArray *)page1 withCachedTail:(NSArray *)cached {
	if ([cached count] <= [page1 count]) {
		return page1 ?: @[];
	}
	NSMutableArray *merged = [NSMutableArray arrayWithArray:(page1 ?: @[])];
	NSMutableSet *seen = [NSMutableSet setWithCapacity:[merged count]];
	for (KMTrack *t in merged) {
		[seen addObject:@(t.trackId)];
	}
	for (KMTrack *t in cached) {
		if (t.trackId > 0 && ![seen containsObject:@(t.trackId)]) {
			[seen addObject:@(t.trackId)];
			[merged addObject:t];
		}
	}
	return merged;
}

- (void)loadMoreCloudTracks {
	if (self.sourceType != KMTrackListSourceCloud || !self.cloudHasMore || self.loading || self.loadingMore) {
		return;
	}
	self.loadingMore = YES;
	[self updateCloudFooter];

	NSInteger offset = self.cloudNextOffset;
	__weak KMTrackListVC *weakSelf = self;
	[[KMAPIClient sharedClient] fetchCloudTracksWithOffset:offset
													 limit:100
												completion:^(NSArray *pageTracks, BOOL hasMore, NSInteger totalCount, NSError *error) {
		KMTrackListVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		strongSelf.loadingMore = NO;
		if (error != nil) {
			[strongSelf updateCloudFooter];
			if (error.code == 301) {
				[KMToast showMessage:@"登录状态已过期，请到设置页重新扫码"];
			} else {
				[KMToast showMessage:@"加载更多失败，请稍后重试"];
			}
			return;
		}
		if (totalCount > 0) {
			strongSelf.cloudTotalCount = totalCount;
			strongSelf.title = [NSString stringWithFormat:@"个人云盘 (%ld)", (long)totalCount];
		}
		NSMutableArray *updated = [strongSelf.tracks mutableCopy] ?: [NSMutableArray array];
		NSMutableSet *seen = [NSMutableSet setWithCapacity:[updated count]];
		for (KMTrack *t in updated) {
			[seen addObject:@(t.trackId)];
		}
		NSUInteger added = 0;
		for (KMTrack *t in pageTracks) {
			if (t.trackId > 0 && ![seen containsObject:@(t.trackId)]) {
				[seen addObject:@(t.trackId)];
				[updated addObject:t];
				added += 1;
			}
		}
		strongSelf.tracks = [updated copy];
		strongSelf.cloudNextOffset = offset + (NSInteger)[pageTracks count];
		strongSelf.cloudHasMore = hasMore && ([pageTracks count] > 0) && (added > 0 || strongSelf.cloudNextOffset < totalCount);
		[[KMAPIClient sharedClient] saveCachedCloudTracks:strongSelf.tracks];
		[[KMDiagnostics shared] log:@"cloud: paged +%lu (offset=%ld totalLoaded=%lu hasMore=%d)",
			(unsigned long)added, (long)offset, (unsigned long)[strongSelf.tracks count], strongSelf.cloudHasMore ? 1 : 0];
		[strongSelf.tableView reloadData];
		[strongSelf updateCloudFooter];
	}];
}

- (void)reloadWithManual:(BOOL)manual {
	if (self.loading) {
		return;
	}
	self.loading = YES;
	self.emptyMessage = (self.sourceType == KMTrackListSourceLocal) ? @"正在扫描本地曲库…" : @"正在加载…";
	self.showsLoadingSpinner = ([self.tracks count] == 0);

	__weak KMTrackListVC *weakSelf = self;
	KMAPITracksCompletion done = ^(NSArray *tracks, NSError *error) {
		KMTrackListVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		strongSelf.loading = NO;
		strongSelf.showsLoadingSpinner = NO;
		strongSelf.initialLoadDone = YES;
		if (error != nil) {
			[[KMDiagnostics shared] log:@"tracklist(%ld): failed %@",
				(long)strongSelf.sourceType, [error localizedDescription]];
			BOOL authExpired = (error.code == 301);
			if ([strongSelf.tracks count] == 0) {
				strongSelf.tracks = @[];
				strongSelf.emptyMessage = authExpired
					? @"登录状态已过期，请到设置页重新扫码"
					: [NSString stringWithFormat:@"加载失败\n%@", [error localizedDescription]];
			}
			[strongSelf.tableView reloadData];
			[strongSelf updateEmptyState];
			if (authExpired) {
				[KMToast showMessage:@"登录状态已过期，请到设置页重新扫码"];
			} else if (manual) {
				[KMToast showMessage:@"刷新失败，请检查网络"];
			}
			return;
		}
		strongSelf.tracks = tracks ?: @[];
		[[KMDiagnostics shared] log:@"tracklist(%ld): %lu tracks",
			(long)strongSelf.sourceType, (unsigned long)[strongSelf.tracks count]];
		strongSelf.emptyMessage = (strongSelf.sourceType == KMTrackListSourceLocal)
			? @"未找到本地可播歌曲"
			: @"暂无曲目";
		[strongSelf.tableView reloadData];
		[strongSelf updateEmptyState];
		if (manual) {
			if (strongSelf.sourceType == KMTrackListSourceLocal) {
				[KMToast showMessage:[NSString stringWithFormat:@"已扫描 %lu 首本地歌曲",
					(unsigned long)[strongSelf.tracks count]]];
			} else {
				[KMToast showMessage:@"列表已刷新"];
			}
		}
	};

	KMAPIClient *client = [KMAPIClient sharedClient];
	switch (self.sourceType) {
		case KMTrackListSourcePlaylist:
			if (self.playlist == nil) {
				self.loading = NO;
				self.showsLoadingSpinner = NO;
				return;
			}
			[client fetchPlaylistTracks:self.playlist.playlistId completion:done];
			break;
		case KMTrackListSourceCloud: {
			NSArray *existingSnapshot = [self.tracks copy];
			[client fetchCloudTracksWithOffset:0
										 limit:100
									completion:^(NSArray *pageTracks, BOOL hasMore, NSInteger totalCount, NSError *error) {
				KMTrackListVC *strongSelf = weakSelf;
				if (strongSelf == nil) {
					return;
				}
				strongSelf.loading = NO;
				strongSelf.showsLoadingSpinner = NO;
				strongSelf.initialLoadDone = YES;
				if (error != nil) {
					[[KMDiagnostics shared] log:@"cloud: page1 failed %@", [error localizedDescription]];
					BOOL authExpired = (error.code == 301);
					if ([strongSelf.tracks count] == 0) {
						strongSelf.emptyMessage = authExpired
							? @"登录状态已过期，请到设置页重新扫码"
							: [NSString stringWithFormat:@"加载失败\n%@", [error localizedDescription]];
					}
					[strongSelf.tableView reloadData];
					[strongSelf updateEmptyState];
					[strongSelf updateCloudFooter];
					if (authExpired) {
						[KMToast showMessage:@"登录状态已过期，请到设置页重新扫码"];
					} else if (manual) {
						[KMToast showMessage:@"刷新失败，请检查网络"];
					}
					return;
				}
				NSArray *finalTracks = manual
					? (pageTracks ?: @[])
					: [strongSelf mergeCloudPage:pageTracks withCachedTail:existingSnapshot];
				strongSelf.tracks = finalTracks;
				strongSelf.cloudTotalCount = totalCount > 0 ? totalCount : (NSInteger)[finalTracks count];
				strongSelf.cloudNextOffset = manual ? (NSInteger)[pageTracks count] : (NSInteger)[finalTracks count];
				strongSelf.cloudHasMore = manual
					? hasMore
					: (hasMore && (totalCount <= 0 || (NSInteger)[finalTracks count] < totalCount));
				if (strongSelf.cloudTotalCount > 0) {
					strongSelf.title = [NSString stringWithFormat:@"个人云盘 (%ld)", (long)strongSelf.cloudTotalCount];
				}
				[client saveCachedCloudTracks:finalTracks];
				strongSelf.emptyMessage = @"暂无云盘曲目";
				[[KMDiagnostics shared] log:@"cloud: page1 loaded=%lu total=%ld hasMore=%d",
					(unsigned long)[finalTracks count], (long)strongSelf.cloudTotalCount,
					strongSelf.cloudHasMore ? 1 : 0];
				[strongSelf.tableView reloadData];
				[strongSelf updateEmptyState];
				[strongSelf updateCloudFooter];
				if (manual) {
					[KMToast showMessage:@"云盘首页已刷新"];
				}
			}];
			break;
		}
		case KMTrackListSourceArtist:
			[client fetchArtistHotTracks:self.targetId completion:done];
			break;
		case KMTrackListSourceAlbum:
			[client fetchAlbumTracks:self.targetId completion:done];
			break;
		case KMTrackListSourceLocal:
			[[KMLocalMusicService shared] scanAndCacheLocalTracksWithCompletion:done];
			break;
	}
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self.tracks count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	KMTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:[KMTrackCell reuseIdentifier]
														forIndexPath:indexPath];
	if ((NSUInteger)indexPath.row >= [self.tracks count]) {
		[cell configureWithTrack:nil];
		return cell;
	}
	KMTrack *track = [self.tracks objectAtIndex:(NSUInteger)indexPath.row];
	[cell configureWithTrack:track];
	[cell setNowPlaying:[self trackIsCurrent:track]];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	if ((NSUInteger)indexPath.row >= [self.tracks count]) {
		return;
	}
	KMTrack *selected = [self.tracks objectAtIndex:(NSUInteger)indexPath.row];
	KMPlayerManager *player = [KMPlayerManager shared];
	KMTrack *current = [player currentTrack];
	if (current != nil && [selected hasValidIdentifier] && [selected isEqual:current] && ![player currentItemFailed]) {
		if (![player isPlaying] && !player.isLoading) {
			[player play];
		}
		if ([self.tabBarController isKindOfClass:[KMRootTabController class]]) {
			[(KMRootTabController *)self.tabBarController showNowPlaying];
		}
		[self refreshNowPlayingHighlight];
		return;
	}
	[[KMPlayerManager shared] playQueue:self.tracks startIndex:indexPath.row];
	[self refreshNowPlayingHighlight];
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)cell;
	if (self.sourceType == KMTrackListSourceCloud &&
		self.cloudHasMore &&
		!self.loading &&
		!self.loadingMore &&
		[self.tracks count] > 0 &&
		indexPath.row >= (NSInteger)[self.tracks count] - 8) {
		[self loadMoreCloudTracks];
	}
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
	[self retryVisibleCovers];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
	if (!decelerate) {
		[self retryVisibleCovers];
	}
}

#pragma mark - Now playing

- (BOOL)trackIsCurrent:(KMTrack *)track {
	KMTrack *current = [[KMPlayerManager shared] currentTrack];
	return (track != nil && current != nil && [track isEqual:current]);
}

- (void)handleTrackChange:(NSNotification *)notification {
	[self refreshNowPlayingHighlight];
}

- (void)refreshNowPlayingHighlight {
	for (UITableViewCell *cell in [self.tableView visibleCells]) {
		if (![cell isKindOfClass:[KMTrackCell class]]) {
			continue;
		}
		NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
		if (indexPath == nil || (NSUInteger)indexPath.row >= [self.tracks count]) {
			continue;
		}
		KMTrack *track = [self.tracks objectAtIndex:(NSUInteger)indexPath.row];
		[(KMTrackCell *)cell setNowPlaying:[self trackIsCurrent:track]];
	}
}

@end
