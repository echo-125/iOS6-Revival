#import "LMTrackListVC.h"
#import "LMTheme.h"
#import "LMTrackRow.h"
#import "LMTrack.h"
#import "LMLibraryService.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingVC.h"
#import "LMToast.h"
#import "LMBackButton.h"
#import "LMIconFactory.h"
#import "LMImageLoader.h"
#import "LMNetEaseProvider.h"
#import "LMPlaylist.h"

@interface LMTrackListVC ()
@property (nonatomic, assign) LMTrackListSource source;
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *screenTitle;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, strong) NSMutableArray *tracks;
@property (nonatomic, strong) UIButton *playAllButton;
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

	BOOL daily = (self.source == LMTrackListSourceDaily);
	BOOL intelligence = (self.source == LMTrackListSourceIntelligence);
	BOOL fm = (self.source == LMTrackListSourcePersonalFM);
	BOOL cloud = (self.source == LMTrackListSourceCloud);
	BOOL hasCover = ([self.coverPath length] > 0);
	BOOL specialCard = (daily || intelligence || fm || cloud) && !hasCover;
	BOOL showsLeftBox = (specialCard || hasCover);

	UIImageView *cover = [[UIImageView alloc] initWithFrame:CGRectMake(12, 10, 52, 52)];
	cover.backgroundColor = LMColorBase();
	cover.opaque = YES;
	cover.contentMode = UIViewContentModeScaleAspectFill;
	[header addSubview:cover];
	if (daily) {
		cover.contentMode = UIViewContentModeScaleToFill;
		cover.image = LMImageCard(8.0);
		UIImageView *calendar = [[UIImageView alloc] initWithFrame:CGRectMake(25, 17, 26, 26)];
		calendar.image = [LMIconFactory icon:LMIconCalendar color:LMColorAccent() size:26];
		calendar.backgroundColor = LMColorSurface();
		calendar.opaque = YES;
		[header addSubview:calendar];

		NSDate *now = [NSDate date];
		NSCalendar *cal = [NSCalendar currentCalendar];
		NSInteger month = [[cal components:NSMonthCalendarUnit fromDate:now] month];
		NSInteger day = [[cal components:NSDayCalendarUnit fromDate:now] day];
		UILabel *dayLabel = [[UILabel alloc] initWithFrame:CGRectMake(12, 43, 52, 13)];
		dayLabel.backgroundColor = LMColorSurface();
		dayLabel.opaque = YES;
		dayLabel.font = LMFontMono();
		dayLabel.textColor = LMColorAccent();
		dayLabel.textAlignment = NSTextAlignmentCenter;
		dayLabel.text = [NSString stringWithFormat:@"%ld/%ld", (long)month, (long)day];
		[header addSubview:dayLabel];
	} else if (specialCard) {
		cover.contentMode = UIViewContentModeScaleToFill;
		cover.image = LMImageCard(8.0);
		LMIcon badgeIcon = intelligence ? LMIconPulse : (fm ? LMIconRadio : LMIconCloud);
		UIImageView *glyph = [[UIImageView alloc] initWithFrame:CGRectMake(25, 23, 26, 26)];
		glyph.image = [LMIconFactory icon:badgeIcon color:LMColorAccent() size:26];
		glyph.backgroundColor = LMColorSurface();
		glyph.opaque = YES;
		[header addSubview:glyph];
	} else if (hasCover) {
		cover.image = LMImagePlaceholderCover(52.0, 8.0);
		NSURL *url = [[LMNetEaseProvider shared] coverURLForPath:self.coverPath size:140];
		if (url != nil) {
			__weak UIImageView *weakCover = cover;
			[[LMImageLoader shared] loadImageWithURL:url side:52.0 radius:8.0
				canvas:LMColorBase()
				completion:^(UIImage *image) {
					if (image != nil) {
						weakCover.image = image;
						weakCover.opaque = YES;
					}
				}];
		}
	} else {
		cover.hidden = YES;
	}

	CGFloat textX = showsLeftBox ? 76.0 : 16.0;
	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(textX, 14, 288 - textX + 16, 24)];
	title.backgroundColor = LMColorBase();
	title.opaque = YES;
	title.font = LMFontTitle();
	title.textColor = LMColorTextPrimary();
	title.lineBreakMode = NSLineBreakByTruncatingTail;
	title.text = self.screenTitle;
	[header addSubview:title];

	UILabel *count = [[UILabel alloc] initWithFrame:CGRectMake(textX, 39, 288 - textX + 16, 16)];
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
	playAll.imageEdgeInsets = UIEdgeInsetsMake(0, -2, 0, 2);
	[playAll setTitle:@"播放全部" forState:UIControlStateNormal];
	playAll.titleEdgeInsets = UIEdgeInsetsMake(0, 3, 0, -3);
	playAll.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:12.0];
	[playAll addTarget:self action:@selector(playAllTapped) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:playAll];
	self.playAllButton = playAll;
	[self updatePlayAllState];

	self.tableView.tableHeaderView = header;
}

- (void)updatePlayAllState {
	BOOL enabled = ([self.tracks count] > 0);
	self.playAllButton.enabled = enabled;
	UIColor *fill = enabled ? LMColorAccent() : LMColorChip();
	UIColor *border = enabled ? LMColorAccent() : LMColorLineStrong();
	UIColor *fg = enabled ? LMColorSunken() : LMColorTextMuted();
	[self.playAllButton setBackgroundImage:LMImageCapsuleOnCanvas(fill, border, 30.0, LMColorBase())
		forState:UIControlStateNormal];
	[self.playAllButton setImage:[LMIconFactory icon:LMIconPlay color:fg size:13]
		forState:UIControlStateNormal];
	[self.playAllButton setTitleColor:fg forState:UIControlStateNormal];
}

- (void)loadIntelligenceWithCompletion:(LMLibraryTracksCompletion)handler {
	__weak LMTrackListVC *weakSelf = self;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:30
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			(void)hasMore;
			if (weakSelf == nil) return;
			if (error != nil || [playlists count] == 0) {
				if (handler) handler(@[], error);
				return;
			}
			LMPlaylist *likedList = nil;
			for (LMPlaylist *pl in playlists) {
				if ([pl isLikedSongsList]) {
					likedList = pl;
					break;
				}
			}
			if (likedList == nil) likedList = [playlists objectAtIndex:0];
			long long playlistId = [likedList.playlistId longLongValue];
			if (playlistId <= 0) {
				if (handler) handler(@[], nil);
				return;
			}
			[[LMNetEaseProvider shared] fetchLikedTrackIDsWithCompletion:^(NSSet *likedIds, NSError *idErr) {
				if (weakSelf == nil) return;
				NSArray *allIds = [likedIds allObjects];
				if ([allIds count] > 0) {
					NSNumber *seedNum = [allIds objectAtIndex:(arc4random_uniform((uint32_t)[allIds count]))];
					[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:[seedNum longLongValue]
						playlistId:playlistId completion:handler];
					return;
				}
				[[LMLibraryService shared] fetchPlaylistTracks:likedList.playlistId
					completion:^(NSArray *plTracks, NSError *plErr) {
						if (weakSelf == nil) return;
						if (plErr != nil || [plTracks count] == 0) {
							if (handler) handler(@[], plErr ?: idErr);
							return;
						}
						LMTrack *first = [plTracks objectAtIndex:0];
						[[LMNetEaseProvider shared] fetchIntelligenceTracksWithSeedId:first.trackId
							playlistId:playlistId completion:handler];
					}];
			}];
		}];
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
		[self_ updatePlayAllState];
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
		[self loadIntelligenceWithCompletion:handler];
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
	BOOL current = [self isTrackCurrent:[self.tracks objectAtIndex:indexPath.row]];
	[cell configureWithTrack:[self.tracks objectAtIndex:indexPath.row] isCurrent:current isPlaying:NO];
	return cell;
}

- (BOOL)isTrackCurrent:(LMTrack *)track {
	if (track == nil) return NO;
	LMTrack *current = [[LMPlaybackCoordinator shared] currentTrack];
	if (current == nil) return NO;
	NSString *trackKey = [track globalKey];
	NSString *currentKey = [current globalKey];
	if ([trackKey length] == 0 || [currentKey length] == 0) return NO;
	return [trackKey isEqualToString:currentKey];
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