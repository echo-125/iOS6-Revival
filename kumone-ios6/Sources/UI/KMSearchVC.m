#import "KMSearchVC.h"

#import "KMAlbum.h"
#import "KMArtist.h"
#import "KMDiagnostics.h"
#import "KMImageLoader.h"
#import "KMPlayerManager.h"
#import "KMPlaylist.h"
#import "KMRootTabController.h"
#import "KMToast.h"
#import "KMTrack.h"
#import "KMTrackCell.h"
#import "KMTrackListVC.h"
#import "KMUITheme.h"

const NSInteger kKMSearchPageSize = 30;
static const NSInteger kKMSearchCoverPixelSize = 88;

@interface KMSearchVC () <UISearchBarDelegate>
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, readwrite) UISegmentedControl *categoryControl;
@property (nonatomic, strong) NSMutableArray *items;
@property (nonatomic, strong) NSMutableDictionary *coverRequests;
@property (nonatomic, copy) NSString *keywords;
@property (nonatomic, assign) KMSearchType searchType;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, assign) BOOL loading;
@property (nonatomic, strong) UIView *emptyFooterView;
@property (nonatomic, strong) UIView *moreFooterView;
@property (nonatomic, readwrite) UIButton *moreButton;
@end

@implementation KMSearchVC

- (instancetype)initWithStyle:(UITableViewStyle)style {
	self = [super initWithStyle:style];
	if (self) {
		self.title = @"搜索";
		_items = [NSMutableArray array];
		_coverRequests = [NSMutableDictionary dictionary];
		_keywords = @"";
		_searchType = KMSearchTypeSong;
		_hasMore = NO;
		_loading = NO;
	}
	return self;
}

- (void)dealloc {
	[self cancelAllCoverRequests];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	[self.tableView registerClass:[KMTrackCell class]
		   forCellReuseIdentifier:[KMTrackCell reuseIdentifier]];

	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, kKMScreenWidth, 86.0)];
	header.opaque = YES;
	header.backgroundColor = KMColorPlayerBackground();

	self.searchBar = [[UISearchBar alloc] initWithFrame:
		CGRectMake(0.0, 0.0, kKMScreenWidth, kKMBarHeight)];
	self.searchBar.delegate = self;
	self.searchBar.placeholder = @"搜索歌曲、歌手、专辑或歌单";
	self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
	self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
	self.searchBar.opaque = YES;
	[header addSubview:self.searchBar];

	self.categoryControl = [[UISegmentedControl alloc] initWithItems:@[@"单曲", @"歌手", @"专辑", @"歌单"]];
	self.categoryControl.frame = CGRectMake(8.0, 49.0, kKMScreenWidth - 16.0, 30.0);
	self.categoryControl.segmentedControlStyle = UISegmentedControlStyleBar;
	self.categoryControl.selectedSegmentIndex = 0;
	self.categoryControl.opaque = YES;
	self.categoryControl.backgroundColor = KMColorPlayerBackground();
	[self.categoryControl addTarget:self
							 action:@selector(categoryChanged:)
				   forControlEvents:UIControlEventValueChanged];
	[header addSubview:self.categoryControl];

	self.tableView.tableHeaderView = header;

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
						action:@selector(loadMore)
			  forControlEvents:UIControlEventTouchUpInside];
	[footer addSubview:self.moreButton];
	self.emptyFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	self.moreFooterView = footer;
	self.moreButton.hidden = YES;
	self.tableView.tableFooterView = self.emptyFooterView;

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerTrackDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerStateDidChangeNotification
											   object:nil];

	self.emptyMessage = @"输入关键词后回车搜索";
}

- (void)cancelAllCoverRequests {
	for (id key in [self.coverRequests allKeys]) {
		KMImageRequest *req = [self.coverRequests objectForKey:key];
		[req cancel];
	}
	[self.coverRequests removeAllObjects];
}

#pragma mark - Category & Search

- (KMSearchType)searchTypeForSegmentIndex:(NSInteger)idx {
	switch (idx) {
		case 1: return KMSearchTypeArtist;
		case 2: return KMSearchTypeAlbum;
		case 3: return KMSearchTypePlaylist;
		default: return KMSearchTypeSong;
	}
}

- (void)selectCategoryIndex:(NSInteger)index {
	if (index < 0 || index > 3) {
		return;
	}
	self.categoryControl.selectedSegmentIndex = index;
	[self categoryChanged:self.categoryControl];
}

- (void)categoryChanged:(UISegmentedControl *)sender {
	self.searchType = [self searchTypeForSegmentIndex:sender.selectedSegmentIndex];
	[self cancelAllCoverRequests];
	[self.items removeAllObjects];
	self.hasMore = NO;
	self.loading = NO;
	self.showsLoadingSpinner = NO;
	[self.tableView reloadData];
	[self updateMoreButton];
	if ([self.keywords length] > 0) {
		[self loadPageAtOffset:0];
	} else {
		self.emptyMessage = @"输入关键词后回车搜索";
		[self updateEmptyState];
	}
}

- (void)searchFor:(NSString *)keywords {
	NSString *trimmed = [keywords stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([trimmed length] == 0) {
		return;
	}
	self.searchBar.text = trimmed;
	self.keywords = trimmed;
	[self cancelAllCoverRequests];
	[self.items removeAllObjects];
	self.hasMore = NO;
	self.loading = NO;
	self.showsLoadingSpinner = NO;
	[self.tableView reloadData];
	[self updateEmptyState];
	[self loadPageAtOffset:0];
}

- (void)loadMore {
	if (self.loading || !self.hasMore) {
		return;
	}
	[self loadPageAtOffset:(NSInteger)[self.items count]];
}

- (void)loadPageAtOffset:(NSInteger)offset {
	if (self.loading) {
		return;
	}
	self.loading = YES;
	self.showsLoadingSpinner = ([self.items count] == 0);
	self.emptyMessage = @"正在搜索…";

	NSString *keywords = self.keywords;
	KMSearchType requestedType = self.searchType;
	NSInteger requestedOffset = offset;
	__weak KMSearchVC *weakSelf = self;
	[[KMAPIClient sharedClient] searchWithKeywords:keywords
											  type:requestedType
											 limit:kKMSearchPageSize
											offset:requestedOffset
										completion:^(NSArray *items, BOOL hasMore, NSError *error) {
		KMSearchVC *strongSelf = weakSelf;
		if (strongSelf == nil) {
			return;
		}
		// Ignore stale responses if the user switched query or category.
		if (![keywords isEqualToString:strongSelf.keywords] || requestedType != strongSelf.searchType) {
			return;
		}
		strongSelf.loading = NO;
		strongSelf.showsLoadingSpinner = NO;
		if (error != nil) {
			[[KMDiagnostics shared] log:@"search(%ld) %@: failed %@",
				(long)requestedType, keywords, [error localizedDescription]];
			strongSelf.hasMore = NO;
			BOOL authExpired = (error.code == 301);
			if ([strongSelf.items count] == 0) {
				strongSelf.emptyMessage = authExpired
					? @"登录状态已过期，请到设置页重新扫码"
					: [NSString stringWithFormat:@"搜索失败\n%@", [error localizedDescription]];
			}
			[KMToast showMessage:(authExpired ? @"登录状态已过期，请到设置页重新扫码" : @"网络不可用，搜索失败")];
			[strongSelf.tableView reloadData];
			[strongSelf updateEmptyState];
			[strongSelf updateMoreButton];
			return;
		}

		[strongSelf.items addObjectsFromArray:items ?: @[]];
		strongSelf.hasMore = hasMore;
		[[KMDiagnostics shared] log:@"search(%ld) %@: +%lu at %ld, has_more=%d total=%lu",
			(long)requestedType, keywords, (unsigned long)[items count], (long)requestedOffset,
			hasMore ? 1 : 0, (unsigned long)[strongSelf.items count]];

		strongSelf.emptyMessage = @"没有找到结果";
		[strongSelf.tableView reloadData];
		[strongSelf updateEmptyState];
		[strongSelf updateMoreButton];
	}];
}

- (void)updateMoreButton {
	BOOL show = self.hasMore && [self.items count] > 0;
	self.moreButton.hidden = !show;
	UIView *targetFooter = show ? self.moreFooterView : self.emptyFooterView;
	if (self.tableView.tableFooterView != targetFooter) {
		self.tableView.tableFooterView = targetFooter;
	}
	[self updateEmptyState];
}

#pragma mark - UISearchBarDelegate

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
	[self searchFor:searchBar.text];
}

- (void)searchBarCancelButtonClicked:(UISearchBar *)searchBar {
	[searchBar resignFirstResponder];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self.items count];
}

- (UITableViewCell *)entityCellForTableView:(UITableView *)tableView {
	static NSString *identifier = @"KMSearchEntityCell";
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

		CGFloat textWidth = kKMScreenWidth - kKMListTextLeft - 28.0;
		UILabel *title = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMListTextLeft, 7.0, textWidth, 20.0)];
		title.opaque = YES;
		title.backgroundColor = [UIColor whiteColor];
		title.font = [UIFont systemFontOfSize:14.0];
		title.textColor = KMColorText();
		title.lineBreakMode = NSLineBreakByTruncatingTail;
		title.tag = 101;
		[cell.contentView addSubview:title];

		UILabel *subtitle = [[UILabel alloc] initWithFrame:
			CGRectMake(kKMListTextLeft, 28.0, textWidth, 16.0)];
		subtitle.opaque = YES;
		subtitle.backgroundColor = [UIColor whiteColor];
		subtitle.font = [UIFont systemFontOfSize:11.0];
		subtitle.textColor = KMColorSubText();
		subtitle.lineBreakMode = NSLineBreakByTruncatingTail;
		subtitle.tag = 102;
		[cell.contentView addSubview:subtitle];
	}
	return cell;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	if (self.searchType == KMSearchTypeSong) {
		KMTrackCell *cell = [tableView dequeueReusableCellWithIdentifier:[KMTrackCell reuseIdentifier]
															forIndexPath:indexPath];
		if ((NSUInteger)indexPath.row >= [self.items count]) {
			[cell configureWithTrack:nil];
			return cell;
		}
		id obj = [self.items objectAtIndex:(NSUInteger)indexPath.row];
		KMTrack *track = [obj isKindOfClass:[KMTrack class]] ? (KMTrack *)obj : nil;
		[cell configureWithTrack:track];
		[cell setNowPlaying:[self trackIsCurrent:track]];
		return cell;
	}

	UITableViewCell *cell = [self entityCellForTableView:tableView];
	KMImageView *cover = (KMImageView *)[cell.contentView viewWithTag:100];
	UILabel *titleLabel = (UILabel *)[cell.contentView viewWithTag:101];
	UILabel *subLabel = (UILabel *)[cell.contentView viewWithTag:102];

	NSString *reqKey = [NSString stringWithFormat:@"%ld", (long)indexPath.row];
	KMImageRequest *prev = [self.coverRequests objectForKey:reqKey];
	[prev cancel];
	[self.coverRequests removeObjectForKey:reqKey];
	cover.image = nil;

	if ((NSUInteger)indexPath.row >= [self.items count]) {
		titleLabel.text = @"";
		subLabel.text = @"";
		return cell;
	}

	id item = [self.items objectAtIndex:(NSUInteger)indexPath.row];
	NSString *coverPath = nil;
	if ([item isKindOfClass:[KMArtist class]]) {
		KMArtist *a = (KMArtist *)item;
		titleLabel.text = a.name;
		subLabel.text = [NSString stringWithFormat:@"%ld 张专辑 · %ld 首单曲",
			(long)a.albumSize, (long)a.musicSize];
		coverPath = a.coverPath;
	} else if ([item isKindOfClass:[KMAlbum class]]) {
		KMAlbum *al = (KMAlbum *)item;
		titleLabel.text = al.name;
		subLabel.text = ([al.publishYear length] > 0)
			? [NSString stringWithFormat:@"%@ · %@ · %ld 首", al.artistName, al.publishYear, (long)al.trackCount]
			: [NSString stringWithFormat:@"%@ · %ld 首", al.artistName, (long)al.trackCount];
		coverPath = al.coverPath;
	} else if ([item isKindOfClass:[KMPlaylist class]]) {
		KMPlaylist *pl = (KMPlaylist *)item;
		titleLabel.text = pl.name;
		subLabel.text = ([pl.creatorName length] > 0)
			? [NSString stringWithFormat:@"%ld 首 · %@", (long)pl.trackCount, pl.creatorName]
			: [NSString stringWithFormat:@"%ld 首", (long)pl.trackCount];
		coverPath = pl.coverPath;
	}

	NSURL *url = [[KMAPIClient sharedClient] coverURLForPath:coverPath size:kKMSearchCoverPixelSize];
	if (url != nil) {
		UIImage *cached = [[KMImageLoader shared] cachedImageForURL:url];
		if (cached != nil) {
			cover.image = cached;
		} else {
			__weak KMSearchVC *weakSelf = self;
			__weak KMImageView *weakCover = cover;
			KMImageRequest *req = [[KMImageLoader shared] loadImageWithURL:url completion:^(UIImage *image) {
				if (image == nil) return;
				KMSearchVC *strongSelf = weakSelf;
				if (strongSelf != nil) {
					[strongSelf.coverRequests removeObjectForKey:reqKey];
				}
				weakCover.image = image;
			}];
			if (req != nil) {
				[self.coverRequests setObject:req forKey:reqKey];
			}
		}
	}
	return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
	[tableView deselectRowAtIndexPath:indexPath animated:NO];
	if ((NSUInteger)indexPath.row >= [self.items count]) {
		return;
	}
	id item = [self.items objectAtIndex:(NSUInteger)indexPath.row];
	if (self.searchType == KMSearchTypeSong && [item isKindOfClass:[KMTrack class]]) {
		KMTrack *selected = (KMTrack *)item;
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
		[[KMPlayerManager shared] playQueue:self.items startIndex:indexPath.row];
		[self refreshNowPlayingHighlight];
		return;
	}
	KMTrackListVC *list = nil;
	if ([item isKindOfClass:[KMArtist class]]) {
		KMArtist *a = (KMArtist *)item;
		list = [[KMTrackListVC alloc] initWithArtistId:a.artistId name:a.name];
	} else if ([item isKindOfClass:[KMAlbum class]]) {
		KMAlbum *al = (KMAlbum *)item;
		list = [[KMTrackListVC alloc] initWithAlbumId:al.albumId name:al.name];
	} else if ([item isKindOfClass:[KMPlaylist class]]) {
		list = [[KMTrackListVC alloc] initWithPlaylist:(KMPlaylist *)item];
	}
	if (list != nil) {
		[self.navigationController pushViewController:list animated:YES];
	}
}

- (void)tableView:(UITableView *)tableView
	didEndDisplayingCell:(UITableViewCell *)cell
	forRowAtIndexPath:(NSIndexPath *)indexPath {
	NSString *reqKey = [NSString stringWithFormat:@"%ld", (long)indexPath.row];
	KMImageRequest *req = [self.coverRequests objectForKey:reqKey];
	[req cancel];
	[self.coverRequests removeObjectForKey:reqKey];
}

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
	[self.searchBar resignFirstResponder];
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
	if (self.searchType == KMSearchTypeSong) {
		[self refreshNowPlayingHighlight];
	}
}

- (void)refreshNowPlayingHighlight {
	for (UITableViewCell *cell in [self.tableView visibleCells]) {
		if (![cell isKindOfClass:[KMTrackCell class]]) {
			continue;
		}
		NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
		if (indexPath == nil || (NSUInteger)indexPath.row >= [self.items count]) {
			continue;
		}
		id obj = [self.items objectAtIndex:(NSUInteger)indexPath.row];
		if ([obj isKindOfClass:[KMTrack class]]) {
			[(KMTrackCell *)cell setNowPlaying:[self trackIsCurrent:(KMTrack *)obj]];
		}
	}
}

@end
