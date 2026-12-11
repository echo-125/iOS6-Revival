#import "LMLocalMusicVC.h"
#import "LMTheme.h"
#import "LMTrackRow.h"
#import "LMTrack.h"
#import "LMLocalMusicService.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingVC.h"

@interface LMLocalMusicVC ()
@property (nonatomic, strong) NSArray *tracks;
@property (nonatomic, assign) NSInteger sortMode; // 0 default 1 title 2 artist
@end

@implementation LMLocalMusicVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"本地";
	[self buildHeader];
	[self reloadTracks];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 44.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;
	UIButton *rescan = [UIButton buttonWithType:UIButtonTypeCustom];
	rescan.frame = CGRectMake(12, 6, 90, 32);
	rescan.backgroundColor = LMColorRaised();
	rescan.opaque = YES;
	[rescan setTitle:@"重新扫描" forState:UIControlStateNormal];
	[rescan setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	rescan.titleLabel.font = LMFontSub();
	[rescan addTarget:self action:@selector(rescan) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:rescan];
	UIButton *sort = [UIButton buttonWithType:UIButtonTypeCustom];
	sort.frame = CGRectMake(110, 6, 90, 32);
	sort.backgroundColor = LMColorRaised();
	sort.opaque = YES;
	[sort setTitle:@"切换排序" forState:UIControlStateNormal];
	[sort setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	sort.titleLabel.font = LMFontSub();
	[sort addTarget:self action:@selector(cycleSort) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:sort];
	self.tableView.tableHeaderView = header;
}

- (void)rescan {
	[[LMLocalMusicService shared] refresh];
	[self reloadTracks];
}

- (void)cycleSort {
	self.sortMode = (self.sortMode + 1) % 3;
	[self reloadTracks];
}

- (void)reloadTracks {
	NSArray *all = [[LMLocalMusicService shared] allLocalTracks];
	if (self.sortMode == 1) {
		all = [all sortedArrayUsingComparator:^NSComparisonResult(LMTrack *a, LMTrack *b) {
			return [a.name compare:b.name];
		}];
	} else if (self.sortMode == 2) {
		all = [all sortedArrayUsingComparator:^NSComparisonResult(LMTrack *a, LMTrack *b) {
			return [a.artist compare:b.artist];
		}];
	}
	self.tracks = all;
	if ([all count] == 0) [self showEmpty:@"本地无音乐"]; else [self hideEmpty];
	[self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [self.tracks count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return 56.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"loc";
	LMTrackRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) cell = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	[cell configureWithTrack:[self.tracks objectAtIndex:indexPath.row] isCurrent:NO isPlaying:NO];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:indexPath.row];
	[[LMPlaybackCoordinator shared] play];
	[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
}

@end
