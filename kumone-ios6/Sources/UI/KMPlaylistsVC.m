#import "KMPlaylistsVC.h"

#import "KMAPIClient.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMLocalMusicService.h"
#import "KMPlayerManager.h"
#import "KMPlaylist.h"
#import "KMRootTabController.h"
#import "KMSessionStore.h"
#import "KMToast.h"
#import "KMTrackListVC.h"
#import "KMUITheme.h"

static const NSInteger kKMPlaylistCoverPixelSize = 88;
static const NSInteger kKMPlaylistsPageSize = 50;
static const CGFloat kKMPlaylistCountWidth = 56.0;
static const CGFloat kKMShortcutGridHeight = 174.0;

static UIColor *KMShortcutColor(CGFloat r, CGFloat g, CGFloat b) {
	return [UIColor colorWithRed:(r / 255.0) green:(g / 255.0) blue:(b / 255.0) alpha:1.0];
}

static NSInteger KMCurrentDayOfMonth(void) {
	NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSGregorianCalendar];
	NSDateComponents *comps = [cal components:NSDayCalendarUnit fromDate:[NSDate date]];
	return MAX(1, comps.day);
}

typedef NS_ENUM(NSInteger, KMShortcutRow) {
	KMShortcutDaily = 0,
	KMShortcutFM,
	KMShortcutHeartbeat,
	KMShortcutCloud,
	KMShortcutRadar,
	KMShortcutLocal,
	KMShortcutCount,
};

static UIImage *KMShortcutVectorBadgeImage(KMShortcutRow kind, UIColor *bgColor) {
	NSArray *names = @[
		@"grid_daily",
		@"grid_fm",
		@"grid_heartbeat",
		@"grid_cloud",
		@"grid_radar",
		@"grid_local",
	];
	NSString *assetName = ((NSInteger)kind >= 0 && (NSInteger)kind < (NSInteger)[names count])
		? [names objectAtIndex:(NSUInteger)kind]
		: nil;
	UIImage *asset = ([assetName length] > 0) ? [UIImage imageNamed:assetName] : nil;

	if (asset != nil && kind != KMShortcutDaily) {
		return asset;
	}

	CGSize size = CGSizeMake(48.0, 48.0);
	UIGraphicsBeginImageContextWithOptions(size, YES, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx != NULL) {
		if (asset != nil) {
			[asset drawInRect:CGRectMake(0.0, 0.0, size.width, size.height)];
			if (kind == KMShortcutDaily) {
				[[UIColor whiteColor] setFill];
				NSString *dayStr = [NSString stringWithFormat:@"%ld", (long)KMCurrentDayOfMonth()];
				[dayStr drawInRect:CGRectMake(11.0, 19.6, 26.0, 16.5)
						  withFont:[UIFont boldSystemFontOfSize:13.0]
					 lineBreakMode:NSLineBreakByClipping
						 alignment:NSTextAlignmentCenter];
			}
		} else {
			CGContextSetFillColorWithColor(ctx, bgColor.CGColor);
			CGContextFillRect(ctx, CGRectMake(0.0, 0.0, size.width, size.height));
		}
	}
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return img;
}

@interface KMPlaylistsVC ()
@property (nonatomic, assign) BOOL radarMode;
@property (nonatomic, strong) NSMutableArray *playlists;
@property (nonatomic, strong) NSMutableDictionary *coverRequests;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, assign) BOOL loadingMore;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loadedFromCache;
@property (nonatomic, assign) BOOL hasAttemptedInitialSync;
@property (nonatomic, assign) NSUInteger refreshGeneration;
@property (nonatomic, copy) NSString *statusNotice;
@property (nonatomic, assign) NSUInteger localTrackCount;
@property (nonatomic, assign) BOOL localCountLoaded;
@property (nonatomic, strong) UIView *shortcutGridHeader;
@property (nonatomic, strong) UILabel *localTileTitleLabel;
@property (nonatomic, strong) UIView *emptyFooterView;
@property (nonatomic, strong) UIView *moreFooterView;
@property (nonatomic, strong) UIButton *moreButton;
@end

@implementation KMPlaylistsVC

- (instancetype)initWithStyle:(UITableViewStyle)style {
	self = [super initWithStyle:style];
	if (self) {
		self.title = @"歌单";
		_radarMode = NO;
		_playlists = [NSMutableArray array];
		_coverRequests = [NSMutableDictionary dictionary];
		_statusNotice = @"";
	}
	return self;
}

- (instancetype)initWithRadarMode {
	self = [super initWithStyle:UITableViewStylePlain];
	if (self) {
		self.title = @"私人雷达";
		_radarMode = YES;
		_playlists = [NSMutableArray array];
		_coverRequests = [NSMutableDictionary dictionary];
		_statusNotice = @"正在加载…";
	}
	return self;
}

- (void)dealloc {
	[self cancelAllCoverRequests];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"刷新"
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(manualRefresh)];

	if (!self.radarMode) {
		[self buildShortcutGridHeader];
		[self buildFooterViews];
		[self loadCachedPlaylistsSync];
		[self syncLocalCountFromCache];
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleLocalCacheUpdate:)
													 name:kKMLocalMusicCacheDidUpdateNotification
												   object:nil];
	}
	self.emptyMessage = self.radarMode ? @"正在加载…" : @"";
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	if (self.radarMode) {
		if ([self.playlists count] == 0 && !self.loading) {
			[self refreshFromServerManual:NO];
		}
		return;
	}

	[self syncLocalCountFromCache];
	if (![[KMSessionStore shared] loggedIn]) {
		if ([self.playlists count] > 0) {
			[self.playlists removeAllObjects];
			self.hasMore = NO;
			self.loadedFromCache = NO;
			[self.tableView reloadData];
			[self updateMoreFooter];
		}
		return;
	}
	if ([self.playlists count] == 0 && !self.loading) {
		[self refreshFromServerManual:NO];
	} else if (!self.hasAttemptedInitialSync && !self.loading) {
		[self refreshFromServerManual:NO];
	}
}

- (void)buildShortcutGridHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kKMScreenWidth, kKMShortcutGridHeight)];
	header.opaque = YES;
	header.backgroundColor = KMShortcutColor(227.0, 231.0, 237.0); // #E3E7ED 1pt grid lines

	NSArray *titles = @[@"每日推荐", @"私人 FM", @"心动模式", @"个人云盘", @"私人雷达", @"本地音乐"];
	NSArray *colors = @[
		KMShortcutColor(217.0, 54.0, 62.0),   // #D9363E
		KMShortcutColor(230.0, 126.0, 34.0),  // #E67E22
		KMShortcutColor(216.0, 74.0, 127.0),  // #D84A7F
		KMShortcutColor(43.0, 125.0, 233.0),  // #2B7DE9
		KMShortcutColor(39.0, 174.0, 96.0),   // #27AE60
		KMShortcutColor(142.0, 68.0, 173.0),  // #8E44AD
	];

	CGFloat colWidths[3] = {106.0, 106.0, 106.0};
	CGFloat colX[3] = {0.0, 107.0, 214.0};
	CGFloat rowY[2] = {0.0, 87.0};
	CGFloat tileHeight = 86.0;

	UIColor *titleColor = KMShortcutColor(46.0, 52.0, 64.0);
	for (NSInteger i = 0; i < KMShortcutCount; i++) {
		NSInteger row = i / 3;
		NSInteger col = i % 3;
		CGFloat tileW = colWidths[col];
		UIButton *tile = [UIButton buttonWithType:UIButtonTypeCustom];
		tile.frame = CGRectMake(colX[col], rowY[row], tileW, tileHeight);
		tile.opaque = YES;
		tile.backgroundColor = [UIColor whiteColor];
		tile.tag = 1000 + i;
		tile.accessibilityLabel = [titles objectAtIndex:(NSUInteger)i];
		[tile addTarget:self action:@selector(shortcutTileTouchDown:) forControlEvents:UIControlEventTouchDown];
		[tile addTarget:self action:@selector(shortcutTileTouchEnd:) forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel];
		[tile addTarget:self action:@selector(shortcutTileTapped:) forControlEvents:UIControlEventTouchUpInside];

		UIColor *badgeColor = [colors objectAtIndex:(NSUInteger)i];
		KMImageView *badge = [[KMImageView alloc] initWithFrame:
			CGRectMake(floor((tileW - 48.0) / 2.0), 7.0, 48.0, 48.0)];
		badge.backgroundColor = badgeColor;
		badge.image = KMShortcutVectorBadgeImage((KMShortcutRow)i, badgeColor);
		badge.userInteractionEnabled = NO;
		badge.tag = 2001;
		[tile addSubview:badge];

		UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(4.0, 60.0, tileW - 8.0, 16.0)];
		label.opaque = YES;
		label.backgroundColor = [UIColor whiteColor];
		label.font = [UIFont systemFontOfSize:12.0];
		label.textColor = titleColor;
		label.textAlignment = NSTextAlignmentCenter;
		label.lineBreakMode = NSLineBreakByTruncatingTail;
		label.text = [titles objectAtIndex:(NSUInteger)i];
		label.userInteractionEnabled = NO;
		label.tag = 2002;
		[tile addSubview:label];

		if (i == KMShortcutLocal) {
			self.localTileTitleLabel = label;
		}
		[header addSubview:tile];
	}

	self.shortcutGridHeader = header;
	self.tableView.tableHeaderView = header;
}

- (void)updateLocalTileTitle {
	if (self.localTileTitleLabel == nil) {
		return;
	}
	self.localTileTitleLabel.text = self.localCountLoaded
		? [NSString stringWithFormat:@"本地 (%lu)", (unsigned long)self.localTrackCount]
		: @"本地音乐";
}

- (void)shortcutTileTouchDown:(UIButton *)sender {
	UIColor *pressed = KMShortcutColor(240.0, 243.0, 247.0);
	sender.backgroundColor = pressed;
	UILabel *lbl = (UILabel *)[sender viewWithTag:2002];
	if ([lbl isKindOfClass:[UILabel class]]) {
		lbl.backgroundColor = pressed;
	}
}

- (void)shortcutTileTouchEnd:(UIButton *)sender {
	sender.backgroundColor = [UIColor whiteColor];
	UILabel *lbl = (UILabel *)[sender viewWithTag:2002];
	if ([lbl isKindOfClass:[UILabel class]]) {
		lbl.backgroundColor = [UIColor whiteColor];
	}
}

- (void)shortcutTileTapped:(UIButton *)sender {
	[self shortcutTileTouchEnd:sender];
	switch (sender.tag - 1000) {
		case KMShortcutDaily: [self openDaily]; break;
		case KMShortcutFM: [self startPersonalFM]; break;
		case KMShortcutHeartbeat: [self startHeartbeatMode]; break;
		case KMShortcutCloud: [self openCloudDisk]; break;
		case KMShortcutRadar: [self openRadarPlaylists]; break;
		case KMShortcutLocal: [self openLocalMusic]; break;
		default: break;
	}
}

- (void)buildFooterViews {
	self.emptyFooterView = [[UIView alloc] initWithFrame:CGRectZero];

	UIView *footer = [[UIView alloc] initWithFrame:
		CGRectMake(0.0, 0.0, kKMScreenWidth, kKMRowHeight)];
	footer.opaque = YES;
	footer.backgroundColor = KMColorBackground();

	self.moreButton = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	self.moreButton.frame = CGRectMake(16.0, 8.0, kKMScreenWidth - 32.0, 36.0);
	self.moreButton.opaque = YES;
	self.moreButton.backgroundColor = KMColorBackground();
	[self.moreButton setTitle:@"加载更多" forState:UIControlStateNormal];
	[self.moreButton addTarget:self
						action:@selector(loadMorePlaylists)
			  forControlEvents:UIControlEventTouchUpInside];
	[footer addSubview:self.moreButton];

	self.moreFooterView = footer;
	self.moreButton.hidden = YES;
	self.tableView.tableFooterView = self.emptyFooterView;
}

- (void)updateMoreFooter {
	if (self.radarMode) {
		return;
	}
	BOOL show = (self.hasMore && [self.playlists count] > 0);
	self.moreButton.hidden = !show;
	self.moreButton.enabled = !self.loadingMore;
	[self.moreButton setTitle:(self.loadingMore ? @"正在加载更多…" : @"加载更多")
					 forState:UIControlStateNormal];
	UIView *target = show ? self.moreFooterView : self.emptyFooterView;
	if (self.tableView.tableFooterView != target) {
		self.tableView.tableFooterView = target;
	}
}

#pragma mark - Local Cache & Count

- (void)loadCachedPlaylistsSync {
	if (![[KMSessionStore shared] loggedIn]) {
		return;
	}
	NSArray *cached = [[KMAPIClient sharedClient] loadCachedPlaylists];
	if ([cached count] > 0) {
		[self.playlists setArray:cached];
		self.loadedFromCache = YES;
		self.statusNotice = @"";
		[[KMDiagnostics shared] log:@"playlists: cache hit 0ms (%lu entries)",
			(unsigned long)[self.playlists count]];
		[self.tableView reloadData];
		[self updateMoreFooter];
		[self updateEmptyState];
	}
}

- (void)syncLocalCountFromCache {
	KMLocalMusicService *lms = [KMLocalMusicService shared];
	if ([lms hasLocalMusicCache]) {
		self.localTrackCount = [lms cachedLocalTrackCount];
		self.localCountLoaded = YES;
	} else {
		self.localCountLoaded = NO;
	}
	[self updateLocalTileTitle];
}

- (void)handleLocalCacheUpdate:(NSNotification *)notification {
	(void)notification;
	if (!self.radarMode) {
		[self syncLocalCountFromCache];
	}
}

#pragma mark - Data

- (void)manualRefresh {
	[self refreshFromServerManual:YES];
}

- (void)reload {
	[self refreshFromServerManual:NO];
}

- (void)refreshFromServerManual:(BOOL)manual {
	if (self.loading) {
		return;
	}
	self.loading = YES;
	self.loadingMore = NO;
	self.refreshGeneration += 1;
	NSUInteger generation = self.refreshGeneration;
	if (!self.radarMode) {
		self.hasAttemptedInitialSync = YES;
	}

	if ([self.playlists count] == 0) {
		self.statusNotice = @"正在加载…";
		self.emptyMessage = @"正在加载…";
		self.showsLoadingSpinner = YES;
		if (!self.radarMode) {
			[self.tableView reloadData];
		}
	}

	__weak KMPlaylistsVC *weakSelf = self;
	if (self.radarMode) {
		[[KMAPIClient sharedClient] fetchRadarPlaylists:^(NSArray *playlists, NSError *error) {
			KMPlaylistsVC *strongSelf = weakSelf;
			if (strongSelf == nil || strongSelf.refreshGeneration != generation) {
				return;
			}
			strongSelf.loading = NO;
			strongSelf.showsLoadingSpinner = NO;
			if (error != nil) {
				[[KMDiagnostics shared] log:@"playlists(radar=1): failed %@", [error localizedDescription]];
				if ([strongSelf.playlists count] == 0) {
					strongSelf.statusNotice = [error localizedDescription];
					strongSelf.emptyMessage = [NSString stringWithFormat:@"加载失败\n%@",
											   [error localizedDescription]];
				}
				[strongSelf.tableView reloadData];
				[strongSelf updateEmptyState];
				if (manual) {
					[KMToast showMessage:@"刷新失败，请检查网络"];
				}
				return;
			}
			[strongSelf cancelAllCoverRequests];
			[strongSelf.playlists setArray:(playlists ?: @[])];
			strongSelf.statusNotice = ([strongSelf.playlists count] == 0) ? @"暂无歌单" : @"";
			strongSelf.emptyMessage = @"暂无雷达歌单";
			[[KMDiagnostics shared] log:@"playlists(radar=1): %lu entries",
				(unsigned long)[strongSelf.playlists count]];
			[strongSelf.tableView reloadData];
			[strongSelf updateEmptyState];
			if (manual) {
				[KMToast showMessage:@"歌单已刷新"];
			}
		}];
		return;
	}

	[[KMAPIClient sharedClient] fetchPlaylistsWithOffset:0
												   limit:kKMPlaylistsPageSize
											  completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
		KMPlaylistsVC *strongSelf = weakSelf;
		if (strongSelf == nil || strongSelf.refreshGeneration != generation) {
			return;
		}
		strongSelf.loading = NO;
		strongSelf.showsLoadingSpinner = NO;
		if (error != nil) {
			[[KMDiagnostics shared] log:@"playlists(radar=0): failed %@", [error localizedDescription]];
			if (error.code == 301) {
				strongSelf.statusNotice = ([strongSelf.playlists count] == 0) ? @"登录已过期" : @"";
				if ([strongSelf.playlists count] == 0) {
					strongSelf.emptyMessage = @"登录状态已过期，请到设置页重新扫码";
				}
				[KMToast showMessage:@"登录状态已过期，请到设置页重新扫码"];
			} else if ([strongSelf.playlists count] > 0) {
				strongSelf.statusNotice = @"";
				[KMToast showMessage:@"网络不可用，已加载本地缓存"];
			} else {
				strongSelf.statusNotice = [error localizedDescription];
				if (manual) {
					[KMToast showMessage:@"刷新失败，请检查网络"];
				}
			}
			[strongSelf.tableView reloadData];
			[strongSelf updateMoreFooter];
			[strongSelf updateEmptyState];
			return;
		}

		[strongSelf cancelAllCoverRequests];
		[strongSelf.playlists setArray:(playlists ?: @[])];
		strongSelf.hasMore = hasMore;
		strongSelf.loadedFromCache = NO;
		strongSelf.statusNotice = ([strongSelf.playlists count] == 0) ? @"暂无歌单" : @"";
		strongSelf.emptyMessage = @"";

		[[KMAPIClient sharedClient] saveCachedPlaylists:strongSelf.playlists];
		[[KMDiagnostics shared] log:@"playlists(radar=0): page1=%lu hasMore=%d",
			(unsigned long)[strongSelf.playlists count], hasMore ? 1 : 0];

		[strongSelf.tableView reloadData];
		[strongSelf updateMoreFooter];
		[strongSelf updateEmptyState];
		if (manual) {
			[KMToast showMessage:@"歌单已刷新"];
		}
	}];

	if ([[KMSessionStore shared] loggedIn] &&
		[[[KMAPIClient sharedClient] likedTrackIDs] count] == 0) {
		[[KMAPIClient sharedClient] fetchLikedTrackIDs:nil];
	}
}

- (void)loadMorePlaylists {
	if (self.radarMode || !self.hasMore || self.loading || self.loadingMore) {
		return;
	}
	self.loadingMore = YES;
	[self updateMoreFooter];

	NSInteger offset = (NSInteger)[self.playlists count];
	NSUInteger generation = self.refreshGeneration;
	__weak KMPlaylistsVC *weakSelf = self;
	[[KMAPIClient sharedClient] fetchPlaylistsWithOffset:offset
												   limit:kKMPlaylistsPageSize
											  completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
		KMPlaylistsVC *strongSelf = weakSelf;
		if (strongSelf == nil || strongSelf.refreshGeneration != generation) {
			return;
		}
		strongSelf.loadingMore = NO;
		if (error != nil) {
			[[KMDiagnostics shared] log:@"playlists: loadMore failed at %ld: %@",
				(long)offset, [error localizedDescription]];
			[strongSelf updateMoreFooter];
			[KMToast showMessage:@"加载更多失败，请检查网络"];
			return;
		}

		NSMutableSet *existingIds = [NSMutableSet setWithCapacity:[strongSelf.playlists count]];
		for (KMPlaylist *pl in strongSelf.playlists) {
			if ([pl.playlistId length] > 0) {
				[existingIds addObject:pl.playlistId];
			}
		}
		NSInteger added = 0;
		for (KMPlaylist *pl in playlists) {
			if ([pl.playlistId length] > 0 && ![existingIds containsObject:pl.playlistId]) {
				[existingIds addObject:pl.playlistId];
				[strongSelf.playlists addObject:pl];
				added += 1;
			}
		}
		strongSelf.hasMore = (hasMore && added > 0);
		[[KMAPIClient sharedClient] saveCachedPlaylists:strongSelf.playlists];
		[[KMDiagnostics shared] log:@"playlists: loadMore +%ld (total=%lu, hasMore=%d)",
			(long)added, (unsigned long)[strongSelf.playlists count],
			strongSelf.hasMore ? 1 : 0];

		[strongSelf.tableView reloadData];
		[strongSelf updateMoreFooter];
	}];
}

- (void)cancelAllCoverRequests {
	for (id key in [self.coverRequests allKeys]) {
		KMImageRequest *request = [self.coverRequests objectForKey:key];
		[request cancel];
	}
	[self.coverRequests removeAllObjects];
}

#pragma mark - Shortcut actions

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
	UIAlertView *alert = [[UIAlertView alloc] initWithTitle:title
													message:message
												   delegate:nil
										  cancelButtonTitle:@"好"
										  otherButtonTitles:nil];
	[alert show];
}

- (void)presentNowPlayingIfRoot {
	if ([self.tabBarController isKindOfClass:[KMRootTabController class]]) {
		[(KMRootTabController *)self.tabBarController showNowPlaying];
	}
}

- (void)openDaily {
	KMPlaylist *daily = [[KMPlaylist alloc] init];
	daily.playlistId = @"daily";
	daily.name = @"每日推荐";
	KMTrackListVC *list = [[KMTrackListVC alloc] initWithPlaylist:daily];
	[self.navigationController pushViewController:list animated:YES];
}

- (void)startPersonalFM {
	[[KMDiagnostics shared] log:@"ui: starting Personal FM"];
	__weak KMPlaylistsVC *weakSelf = self;
	[[KMAPIClient sharedClient] fetchPersonalFM:^(NSArray *tracks, NSError *error) {
		KMPlaylistsVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		if (error != nil || [tracks count] == 0) {
			NSString *msg = error ? [error localizedDescription] : @"未获取到私人 FM 曲目";
			[[KMDiagnostics shared] log:@"fm: failed %@", msg];
			[strongSelf showAlertWithTitle:@"私人 FM" message:msg];
			return;
		}
		[[KMPlayerManager shared] startPersonalFMWithTracks:tracks];
		[strongSelf presentNowPlayingIfRoot];
	}];
}

- (void)startHeartbeatMode {
	[[KMDiagnostics shared] log:@"ui: starting Heartbeat Mode"];
	KMPlaylist *likedList = nil;
	for (KMPlaylist *pl in self.playlists) {
		if ([pl isLikedSongsList]) {
			likedList = pl;
			break;
		}
	}
	if (likedList == nil && [self.playlists count] > 0) {
		likedList = [self.playlists objectAtIndex:0];
	}
	if (likedList == nil) {
		[self showAlertWithTitle:@"心动模式" message:@"请先登录并加载我的歌单"];
		return;
	}
	long long playlistId = [likedList.playlistId longLongValue];

	__weak KMPlaylistsVC *weakSelf = self;
	void (^launchWithSet)(NSSet *) = ^(NSSet *likedSet) {
		KMPlaylistsVC *strongInner = weakSelf;
		if (strongInner == nil) {
			return;
		}
		NSArray *allIds = [likedSet allObjects];
		if ([allIds count] == 0) {
			[strongInner showAlertWithTitle:@"心动模式" message:@"请先红心收藏一些喜欢的歌曲"];
			return;
		}
		NSNumber *seedNum = [allIds objectAtIndex:(arc4random() % (uint32_t)[allIds count])];
		long long seedId = [seedNum longLongValue];
		[[KMAPIClient sharedClient] fetchIntelligenceTracksWithSeedId:seedId
															playlistId:playlistId
															completion:^(NSArray *tracks, NSError *error) {
			KMPlaylistsVC *strongSelf = weakSelf;
			if (strongSelf == nil) {
				return;
			}
			if (error != nil || [tracks count] == 0) {
				NSString *msg = error ? [error localizedDescription] : @"心动模式暂时不可用";
				[[KMDiagnostics shared] log:@"heartbeat: failed %@", msg];
				[strongSelf showAlertWithTitle:@"心动模式" message:msg];
				return;
			}
			[[KMDiagnostics shared] log:@"heartbeat: loaded %lu tracks (seed=%lld)",
				(unsigned long)[tracks count], seedId];
			[[KMPlayerManager shared] playQueue:tracks startIndex:0];
			[strongSelf presentNowPlayingIfRoot];
		}];
	};

	NSSet *currentSet = [[KMAPIClient sharedClient] likedTrackIDs];
	if ([currentSet count] > 0) {
		launchWithSet(currentSet);
	} else {
		[[KMAPIClient sharedClient] fetchLikedTrackIDs:^(NSSet *likedIds, NSError *error) {
			KMPlaylistsVC *strongSelf = weakSelf;
			if (strongSelf == nil) {
				return;
			}
			if (error != nil) {
				[strongSelf showAlertWithTitle:@"心动模式" message:[error localizedDescription]];
				return;
			}
			launchWithSet(likedIds);
		}];
	}
}

- (void)openCloudDisk {
	KMTrackListVC *list = [[KMTrackListVC alloc] initWithCloud];
	[self.navigationController pushViewController:list animated:YES];
}

- (void)openRadarPlaylists {
	KMPlaylistsVC *radar = [[KMPlaylistsVC alloc] initWithRadarMode];
	[self.navigationController pushViewController:radar animated:YES];
}

- (void)openLocalMusic {
	KMTrackListVC *list = [[KMTrackListVC alloc] initWithLocalMusic];
	[self.navigationController pushViewController:list animated:YES];
}

#pragma mark - Table

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	(void)tableView;
	return 1;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	if (self.radarMode) {
		return nil;
	}
	if ([self.statusNotice length] > 0 && [self.playlists count] == 0) {
		return [NSString stringWithFormat:@"我的歌单 (%@)", self.statusNotice];
	}
	return @"我的歌单";
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return (NSInteger)[self.playlists count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *identifier = @"KMPlaylistCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
									  reuseIdentifier:identifier];
		cell.opaque = YES;
		cell.backgroundColor = [UIColor whiteColor];
		cell.contentView.opaque = YES;
		cell.contentView.backgroundColor = [UIColor whiteColor];
		cell.selectionStyle = UITableViewCellSelectionStyleBlue;
		cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;

		KMImageView *cover = [[KMImageView alloc] initWithFrame:
			CGRectMake(8.0, (kKMRowHeight - kKMListCoverSize) / 2.0,
					   kKMListCoverSize, kKMListCoverSize)];
		cover.opaque = YES;
		cover.backgroundColor = KMColorSeparator();
		cover.contentMode = UIViewContentModeScaleToFill;
		cover.tag = 100;
		[cell.contentView addSubview:cover];

		CGFloat textWidth = kKMScreenWidth - kKMListTextLeft - kKMPlaylistCountWidth - 24.0;
		UILabel *title = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMListTextLeft, 16.0, textWidth, 20.0)];
		title.opaque = YES;
		title.backgroundColor = [UIColor whiteColor];
		title.font = [UIFont systemFontOfSize:14.0];
		title.textColor = KMColorText();
		title.lineBreakMode = NSLineBreakByTruncatingTail;
		title.tag = 101;
		[cell.contentView addSubview:title];

		UILabel *count = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMScreenWidth - kKMPlaylistCountWidth - 24.0, 17.0,
					   kKMPlaylistCountWidth, 18.0)];
		count.opaque = YES;
		count.backgroundColor = [UIColor whiteColor];
		count.font = [UIFont systemFontOfSize:12.0];
		count.textColor = KMColorSubText();
		count.textAlignment = NSTextAlignmentRight;
		count.tag = 102;
		[cell.contentView addSubview:count];
	}

	KMImageView *cover = (KMImageView *)[cell.contentView viewWithTag:100];
	UILabel *title = (UILabel *)[cell.contentView viewWithTag:101];
	UILabel *count = (UILabel *)[cell.contentView viewWithTag:102];

	NSString *key = [NSString stringWithFormat:@"%ld-%ld", (long)indexPath.section, (long)indexPath.row];
	KMImageRequest *previous = [self.coverRequests objectForKey:key];
	[previous cancel];
	[self.coverRequests removeObjectForKey:key];
	cover.image = nil;

	if ((NSUInteger)indexPath.row >= [self.playlists count]) {
		title.text = @"";
		count.text = @"";
		return cell;
	}
	KMPlaylist *playlist = [self.playlists objectAtIndex:(NSUInteger)indexPath.row];
	title.text = playlist.name;
	count.text = [NSString stringWithFormat:@"%ld", (long)playlist.trackCount];

	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:playlist.coverPath
													   size:kKMPlaylistCoverPixelSize];
	if (url == nil) {
		return cell;
	}
	UIImage *cached = [[KMImageLoader shared] cachedImageForURL:url];
	if (cached != nil) {
		cover.image = cached;
		return cell;
	}

	__weak KMPlaylistsVC *weakSelf = self;
	__weak KMImageView *weakCover = cover;
	KMImageRequest *request = [[KMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
		if (image == nil) {
			return;
		}
		KMPlaylistsVC *strongSelf = weakSelf;
		if (strongSelf != nil) {
			[strongSelf.coverRequests removeObjectForKey:key];
		}
		weakCover.image = image;
	}];
	if (request != nil) {
		[self.coverRequests setObject:request forKey:key];
	}
	return cell;
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)cell;
	if (!self.radarMode &&
		self.hasMore &&
		!self.loading &&
		!self.loadingMore &&
		[self.playlists count] > 0 &&
		indexPath.row >= (NSInteger)[self.playlists count] - 3) {
		__weak KMPlaylistsVC *weakSelf = self;
		dispatch_async(dispatch_get_main_queue(), ^{
			[weakSelf loadMorePlaylists];
		});
	}
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	if ((NSUInteger)indexPath.row >= [self.playlists count]) {
		return;
	}
	KMPlaylist *playlist = [self.playlists objectAtIndex:(NSUInteger)indexPath.row];
	KMTrackListVC *controller = [[KMTrackListVC alloc] initWithPlaylist:playlist];
	[self.navigationController pushViewController:controller animated:YES];
}

- (void)tableView:(UITableView *)tableView
	didEndDisplayingCell:(UITableViewCell *)cell
	forRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *key = [NSString stringWithFormat:@"%ld-%ld", (long)indexPath.section, (long)indexPath.row];
	KMImageRequest *request = [self.coverRequests objectForKey:key];
	[request cancel];
	[self.coverRequests removeObjectForKey:key];
}

@end
