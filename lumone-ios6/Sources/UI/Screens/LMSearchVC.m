#import "LMSearchVC.h"
#import "LMTheme.h"
#import "LMSegmented.h"
#import "LMTrackRow.h"
#import "LMPlaylistRow.h"
#import "LMTrackListVC.h"
#import "LMNowPlayingVC.h"
#import "LMTrack.h"
#import "LMPlaylist.h"
#import "LMNetEaseProvider.h"
#import "LMPlaybackCoordinator.h"
#import "LMToast.h"

@interface LMSearchVC () <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) LMSegmented *segmented;
@property (nonatomic, strong) NSArray *results;
@property (nonatomic, assign) NSInteger generation;
@end

@implementation LMSearchVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"搜索";
	self.results = @[];
	[self buildHeader];
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 80.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;

	self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 44.0)];
	self.searchBar.barStyle = UIBarStyleBlackOpaque;
	self.searchBar.placeholder = @"搜索歌曲 / 歌手 / 专辑 / 歌单";
	self.searchBar.delegate = self;
	self.searchBar.backgroundColor = LMColorBase();
	[header addSubview:self.searchBar];

	self.segmented = [[LMSegmented alloc] initWithTitles:@[@"单曲", @"歌手", @"专辑", @"歌单"]];
	self.segmented.frame = CGRectMake(0, 44.0, kLMScreenWidth, 32.0);
	__weak LMSearchVC *weakSelf = self;
	self.segmented.onSelect = ^(NSInteger index) {
		(void)index;
		[weakSelf performSearch];
	};
	[header addSubview:self.segmented];

	self.tableView.tableHeaderView = header;
}

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
	[self performSearch];
}

- (LMSearchType)currentType {
	switch (self.segmented.selectedIndex) {
		case 1: return LMSearchTypeArtist;
		case 2: return LMSearchTypeAlbum;
		case 3: return LMSearchTypePlaylist;
		default: return LMSearchTypeSong;
	}
}

- (void)performSearch {
	NSString *keyword = [self.searchBar.text stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([keyword length] == 0) {
		self.results = @[];
		[self.tableView reloadData];
		return;
	}
	self.generation += 1;
	NSInteger gen = self.generation;
	[self setFooterLoading:YES];
	__weak LMSearchVC *weakSelf = self;
	[[LMNetEaseProvider shared] searchWithKeywords:keyword type:[self currentType]
		limit:30 offset:0
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			LMSearchVC *self_ = weakSelf;
			if (self_ == nil || self_.generation != gen) return; // stale response guard
			[self_ setFooterLoading:NO];
			self_.results = items ?: @[];
			if ([self_.results count] == 0) [self_ showEmpty:@"没有结果"];
			else [self_ hideEmpty];
			[self_.tableView reloadData];
		}];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return [self.results count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	if ([self currentType] == LMSearchTypeSong) return 56.0;
	if ([self currentType] == LMSearchTypePlaylist) return 68.0;
	return 52.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	id item = [self.results objectAtIndex:indexPath.row];
	if ([self currentType] == LMSearchTypeSong && [item isKindOfClass:[LMTrack class]]) {
		static NSString *ident = @"srchtrk";
		LMTrackRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
		if (cell == nil) cell = [[LMTrackRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		[cell configureWithTrack:item isCurrent:NO isPlaying:NO];
		return cell;
	}
	if ([self currentType] == LMSearchTypePlaylist && [item isKindOfClass:[LMPlaylist class]]) {
		static NSString *ident = @"srchpl";
		LMPlaylistRow *cell = [tableView dequeueReusableCellWithIdentifier:ident];
		if (cell == nil) cell = [[LMPlaylistRow alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		[cell configureWithPlaylist:item];
		return cell;
	}
	static NSString *ident = @"srchraw";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.textLabel.backgroundColor = LMColorBase();
		cell.textLabel.textColor = LMColorTextPrimary();
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
	}
	NSString *name = ([item isKindOfClass:[NSDictionary class]]) ? [item objectForKey:@"name"] : @"";
	cell.textLabel.text = [name isKindOfClass:[NSString class]] ? name : @"";
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	id item = [self.results objectAtIndex:indexPath.row];
	if ([item isKindOfClass:[LMTrack class]]) {
		NSMutableArray *songs = [NSMutableArray array];
		for (id it in self.results) if ([it isKindOfClass:[LMTrack class]]) [songs addObject:it];
		NSInteger idx = [songs indexOfObject:item];
		[[LMPlaybackCoordinator shared] setQueue:songs startIndex:(idx == NSNotFound ? 0 : idx)];
		[[LMPlaybackCoordinator shared] play];
		[self presentViewController:[[LMNowPlayingVC alloc] init] animated:YES completion:nil];
	} else if ([item isKindOfClass:[LMPlaylist class]]) {
		LMPlaylist *p = item;
		[self.navigationController pushViewController:
			[[LMTrackListVC alloc] initWithSource:LMTrackListSourcePlaylist
				identifier:p.playlistId title:p.name coverPath:p.coverPath]
			animated:YES];
	}
}

@end
