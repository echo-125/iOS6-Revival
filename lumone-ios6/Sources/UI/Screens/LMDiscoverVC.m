#import "LMDiscoverVC.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMPlaylistRow.h"
#import "LMTrackListVC.h"
#import "LMPlaylist.h"
#import "LMLibraryService.h"
#import "LMDiagnostics.h"

@interface LMDiscoverVC ()
@property (nonatomic, strong) NSMutableArray *playlists;
@end

@implementation LMDiscoverVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"发现";
	self.playlists = [NSMutableArray array];
	[self buildHeader];
	[self loadPlaylists];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 130.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;

	NSDate *now = [NSDate date];
	NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
	[fmt setDateFormat:@"M月d日 EEEE"];
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSInteger hour = [[cal components:NSHourCalendarUnit fromDate:now] hour];
	NSString *greeting = (hour < 12) ? @"早上好" : ((hour < 18) ? @"下午好" : @"晚上好");

	UILabel *hello = [[UILabel alloc] initWithFrame:CGRectMake(16, 10, 288, 30)];
	hello.backgroundColor = LMColorBase();
	hello.opaque = YES;
	hello.font = LMFontTitle();
	hello.textColor = LMColorTextPrimary();
	hello.text = greeting;
	[header addSubview:hello];

	UILabel *date = [[UILabel alloc] initWithFrame:CGRectMake(16, 38, 288, 16)];
	date.backgroundColor = LMColorBase();
	date.opaque = YES;
	date.font = LMFontSub();
	date.textColor = LMColorTextTertiary();
	date.text = [fmt stringFromDate:now];
	[header addSubview:date];

	NSArray *titles = @[@"每日推荐", @"私人FM", @"心动模式", @"雷达歌单", @"个人云盘"];
	for (NSUInteger i = 0; i < [titles count]; i++) {
		UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
		b.frame = CGRectMake(12.0 + i * 60.0, 62.0, 56.0, 56.0);
		b.backgroundColor = LMColorRaised();
		b.opaque = YES;
		[b setTitle:[titles objectAtIndex:i] forState:UIControlStateNormal];
		b.titleLabel.font = LMFontSub();
		b.titleLabel.numberOfLines = 2;
		[b setTitleColor:LMColorTextSecondary() forState:UIControlStateNormal];
		b.tag = i;
		[b addTarget:self action:@selector(tapQuick:) forControlEvents:UIControlEventTouchUpInside];
		[header addSubview:b];
	}
	self.tableView.tableHeaderView = header;
}

- (void)tapQuick:(UIButton *)sender {
	NSInteger idx = sender.tag;
	NSArray *titles = @[@"每日推荐", @"私人 FM", @"心动模式", @"雷达歌单", @"个人云盘"];
	NSArray *sources = @[@(LMTrackListSourceDaily), @(LMTrackListSourcePersonalFM),
		@(LMTrackListSourceIntelligence), @(LMTrackListSourceDaily), @(LMTrackListSourceCloud)];
	LMTrackListVC *vc = [[LMTrackListVC alloc] initWithSource:[[sources objectAtIndex:idx] integerValue]
		identifier:nil title:[titles objectAtIndex:idx]];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)loadPlaylists {
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:30
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			if (error != nil) {
				[self showEmpty:@"歌单加载失败，下拉重试"];
				return;
			}
			[self.playlists removeAllObjects];
			[self.playlists addObjectsFromArray:playlists];
			if ([self.playlists count] == 0) [self showEmpty:@"暂无歌单"];
			else [self hideEmpty];
			[self.tableView reloadData];
		}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [self.playlists count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	return 68.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"plp4";
	LMPlaylistRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[LMPlaylistRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
	}
	[cell configureWithPlaylist:[self.playlists objectAtIndex:indexPath.row]];
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	LMPlaylist *playlist = [self.playlists objectAtIndex:indexPath.row];
	LMTrackListVC *vc = [[LMTrackListVC alloc] initWithSource:LMTrackListSourcePlaylist
		identifier:playlist.playlistId title:playlist.name coverPath:playlist.coverPath];
	[self.navigationController pushViewController:vc animated:YES];
}

@end
