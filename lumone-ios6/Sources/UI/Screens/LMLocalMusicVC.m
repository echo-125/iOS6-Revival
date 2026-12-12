#import "LMLocalMusicVC.h"
#import "LMTheme.h"
#import "LMTrackRow.h"
#import "LMTrack.h"
#import "LMLocalMusicService.h"
#import "LMPlaybackCoordinator.h"
#import "LMNowPlayingVC.h"
#import "LMIconFactory.h"

enum {
	LMTagLocalToolbar = 5300,
	LMTagLocalPlayAll = 5301,
	LMTagLocalSort = 5302,
	LMTagLocalCount = 5303,
	LMTagLocalScan = 5304,
};

@interface LMLocalMusicVC ()
@property (nonatomic, strong) NSArray *tracks;
@property (nonatomic, assign) NSInteger sortMode; // 0 default 1 title 2 artist
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIButton *sortButton;
@end

@implementation LMLocalMusicVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"本地";
	[self buildNavScan];
	[self buildHeader];
	[self reloadTracks];
}

- (void)buildNavScan {
	UIButton *scan = [UIButton buttonWithType:UIButtonTypeCustom];
	scan.frame = CGRectMake(0, 0, 46, 30);
	scan.tag = LMTagLocalScan;
	scan.backgroundColor = LMColorBar();
	scan.opaque = YES;
	[scan setTitle:@"扫描" forState:UIControlStateNormal];
	[scan setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	scan.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:13.0];
	[scan addTarget:self action:@selector(rescan) forControlEvents:UIControlEventTouchUpInside];
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:scan];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 44.0)];
	header.backgroundColor = LMColorToolbar();
	header.opaque = YES;
	header.tag = LMTagLocalToolbar;

	UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0, 43.0, kLMScreenWidth, 1.0)];
	line.backgroundColor = LMColorLine();
	line.opaque = YES;
	[header addSubview:line];

	UIButton *playAll = [UIButton buttonWithType:UIButtonTypeCustom];
	playAll.frame = CGRectMake(12, 7, 104, 30);
	playAll.tag = LMTagLocalPlayAll;
	playAll.backgroundColor = LMColorBase();
	playAll.opaque = YES;
	[playAll setBackgroundImage:LMImageCapsuleOnCanvas(LMColorAccent(), LMColorAccent(),
		30.0, LMColorToolbar()) forState:UIControlStateNormal];
	[playAll setImage:[LMIconFactory icon:LMIconPlay color:LMColorSunken() size:11]
		forState:UIControlStateNormal];
	playAll.imageEdgeInsets = UIEdgeInsetsMake(0, -3, 0, 3);
	[playAll setTitle:@"播放全部" forState:UIControlStateNormal];
	playAll.titleEdgeInsets = UIEdgeInsetsMake(0, 4, 0, -4);
	[playAll setTitleColor:LMColorSunken() forState:UIControlStateNormal];
	playAll.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:12.0];
	[playAll addTarget:self action:@selector(playAll) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:playAll];

	self.countLabel = [[UILabel alloc] initWithFrame:CGRectMake(122, 7, 60, 30)];
	self.countLabel.tag = LMTagLocalCount;
	self.countLabel.backgroundColor = header.backgroundColor;
	self.countLabel.opaque = YES;
	self.countLabel.font = LMFontMono();
	self.countLabel.textColor = LMColorTextMuted();
	self.countLabel.text = @"0 首";
	[header addSubview:self.countLabel];

	self.sortButton = [UIButton buttonWithType:UIButtonTypeCustom];
	self.sortButton.frame = CGRectMake(188, 7, 120, 30);
	self.sortButton.tag = LMTagLocalSort;
	self.sortButton.backgroundColor = header.backgroundColor;
	self.sortButton.opaque = YES;
	[self.sortButton setBackgroundImage:LMImageCapsuleOnCanvas(LMColorChip(),
		LMColorLineStrong(), 30.0, LMColorToolbar()) forState:UIControlStateNormal];
	[self.sortButton setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
	self.sortButton.titleLabel.font = LMFontSub();
	[self.sortButton addTarget:self action:@selector(cycleSort)
		forControlEvents:UIControlEventTouchUpInside];
	[self updateSortTitle];
	[header addSubview:self.sortButton];

	self.tableView.tableHeaderView = header;
}

- (void)updateSortTitle {
	NSArray *names = @[@"默认 ▾", @"按曲名 ▾", @"按艺人 ▾"];
	[self.sortButton setTitle:[names objectAtIndex:self.sortMode] forState:UIControlStateNormal];
}

- (void)rescan {
	[[LMLocalMusicService shared] refresh];
	[self reloadTracks];
}

- (void)playAll {
	if ([self.tracks count] == 0) return;
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:0];
	[LMPlaybackCoordinator shared].queueContext = nil;
	[[LMPlaybackCoordinator shared] play];
	[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
}

- (void)cycleSort {
	self.sortMode = (self.sortMode + 1) % 3;
	[self updateSortTitle];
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
	self.countLabel.text = [NSString stringWithFormat:@"%lu 首", (unsigned long)[all count]];
	if ([all count] == 0) [self showEmpty:@"本地无音乐"]; else [self hideEmpty];
	[self.tableView reloadData];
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
	static NSString *ident = @"loc";
	LMTrackRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) cell = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	[cell configureWithTrack:[self.tracks objectAtIndex:indexPath.row] isCurrent:NO isPlaying:NO];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	[[LMPlaybackCoordinator shared] setQueue:self.tracks startIndex:indexPath.row];
	[LMPlaybackCoordinator shared].queueContext = nil;
	[[LMPlaybackCoordinator shared] play];
	[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
}

@end