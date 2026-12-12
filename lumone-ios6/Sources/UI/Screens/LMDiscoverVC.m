#import "LMDiscoverVC.h"
#import "LMTheme.h"
#import "LMIconFactory.h"
#import "LMPlaylistRow.h"
#import "LMTrackListVC.h"
#import "LMPlaylist.h"
#import "LMLibraryService.h"
#import "LMDiagnostics.h"

enum {
	LMTagDiscoverHeader = 5100,
	LMTagDiscoverDaily = 5101,
	LMTagDiscoverFM = 5102,
	LMTagDiscoverIntelligence = 5103,
	LMTagDiscoverRadar = 5104,
	LMTagDiscoverCloud = 5105,
	LMTagDiscoverGroupTitle = 5106,
	LMTagDiscoverGroupCount = 5107,
};

@interface LMQuickCardButton : UIButton
- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title
	subtitle:(NSString *)subtitle icon:(LMIcon)icon hero:(BOOL)hero glow:(BOOL)glow;
@end

@implementation LMQuickCardButton

- (instancetype)initWithFrame:(CGRect)frame title:(NSString *)title
	subtitle:(NSString *)subtitle icon:(LMIcon)icon hero:(BOOL)hero glow:(BOOL)glow {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.opaque = YES;
		[self setBackgroundImage:LMImageCard(8.0) forState:UIControlStateNormal];
		[self setBackgroundImage:LMImageCardFilled(8.0, LMColorPressed(), LMColorLineStrong())
			forState:UIControlStateHighlighted];

		if (glow) {
			UIView *strip = [[UIView alloc] initWithFrame:CGRectMake(0.5, 10.0, 2.5, frame.size.height - 20.0)];
			strip.backgroundColor = LMColorAccent();
			strip.opaque = YES;
			[self addSubview:strip];
		}

		CGFloat iconSide = hero ? 22.0 : 18.0;
		CGFloat iconX = hero ? 14.0 : 11.0;
		UIImageView *iconView = [[UIImageView alloc] initWithFrame:CGRectMake(iconX,
			(frame.size.height - iconSide) / 2.0, iconSide, iconSide)];
		iconView.image = [LMIconFactory icon:icon color:LMColorAccent() size:iconSide];
		iconView.backgroundColor = LMColorBase();
		iconView.opaque = YES;
		[self addSubview:iconView];

		UILabel *titleLabel = [[UILabel alloc] init];
		titleLabel.backgroundColor = LMColorBase();
		titleLabel.opaque = YES;
		titleLabel.textColor = LMColorTextPrimary();
		titleLabel.font = hero ? LMFontSection() : LMFontSub();
		titleLabel.text = title;
		if (hero) {
			titleLabel.frame = CGRectMake(iconX + iconSide + 8.0, 9.0,
				frame.size.width - iconX - iconSide - 16.0, 18.0);
		} else {
			titleLabel.frame = CGRectMake(iconX + iconSide + 6.0, (frame.size.height - 16.0) / 2.0,
				frame.size.width - iconX - iconSide - 10.0, 16.0);
		}
		[self addSubview:titleLabel];

		if ([subtitle length] > 0) {
			UILabel *sub = [[UILabel alloc] init];
			sub.backgroundColor = LMColorBase();
			sub.opaque = YES;
			sub.textColor = LMColorTextSecondary();
			sub.font = LMFontCaption();
			sub.text = subtitle;
			sub.frame = CGRectMake(iconX + iconSide + 8.0, 27.0,
				frame.size.width - iconX - iconSide - 16.0, 14.0);
			[self addSubview:sub];
		}
	}
	return self;
}

@end

@interface LMDiscoverVC ()
@property (nonatomic, strong) NSMutableArray *playlists;
@end

@implementation LMDiscoverVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"发现";
	self.playlists = [NSMutableArray array];
	[self buildDatePill];
	[self buildHeader];
	[self loadPlaylists];
}

- (void)buildDatePill {
	NSDate *now = [NSDate date];
	NSCalendar *cal = [NSCalendar currentCalendar];
	NSInteger weekday = [[cal components:NSWeekdayCalendarUnit fromDate:now] weekday];
	NSArray *names = @[@"周日", @"周一", @"周二", @"周三", @"周四", @"周五", @"周六"];
	NSInteger month = [[cal components:NSMonthCalendarUnit fromDate:now] month];
	NSInteger day = [[cal components:NSDayCalendarUnit fromDate:now] day];
	NSString *text = [NSString stringWithFormat:@"%ld/%ld %@", (long)month, (long)day,
		[names objectAtIndex:(weekday - 1) % 7]];

	UIView *pill = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 78.0, 24.0)];
	pill.backgroundColor = LMColorChip();
	pill.opaque = YES;
	UIImageView *pillBackground = [[UIImageView alloc] initWithFrame:pill.bounds];
	pillBackground.image = LMImageCapsule(LMColorChip(), LMColorLineStrong(), 24.0);
	pillBackground.opaque = YES;
	[pill addSubview:pillBackground];
	UILabel *pillText = [[UILabel alloc] initWithFrame:CGRectMake(12, 0, 54, 24)];
	pillText.backgroundColor = LMColorChip();
	pillText.opaque = YES;
	pillText.font = LMFontCaption();
	pillText.textColor = LMColorTextSecondary();
	pillText.textAlignment = NSTextAlignmentCenter;
	pillText.text = text;
	[pill addSubview:pillText];
	UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithCustomView:pill];
	self.navigationItem.rightBarButtonItem = item;
}

- (void)buildHeader {
	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, kLMScreenWidth, 150.0)];
	header.backgroundColor = LMColorBase();
	header.opaque = YES;
	header.tag = LMTagDiscoverHeader;

	CGFloat margin = 12.0;
	CGFloat heroW = (kLMScreenWidth - margin * 2.0 - 8.0) / 2.0;
	LMQuickCardButton *daily = [[LMQuickCardButton alloc] initWithFrame:
		CGRectMake(margin, 8.0, heroW, 52.0) title:@"每日推荐" subtitle:@"今日专属"
		icon:LMIconCalendar hero:YES glow:YES];
	daily.tag = LMTagDiscoverDaily;
	[daily addTarget:self action:@selector(tapQuick:) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:daily];

	LMQuickCardButton *fm = [[LMQuickCardButton alloc] initWithFrame:
		CGRectMake(margin + heroW + 8.0, 8.0, heroW, 52.0) title:@"私人 FM" subtitle:@"随心漫游"
		icon:LMIconRadio hero:YES glow:NO];
	fm.tag = LMTagDiscoverFM;
	[fm addTarget:self action:@selector(tapQuick:) forControlEvents:UIControlEventTouchUpInside];
	[header addSubview:fm];

	CGFloat gap = 8.0;
	CGFloat smallW = (kLMScreenWidth - margin * 2.0 - gap * 2.0) / 3.0;
	NSArray *smallTitles = @[@"心动模式", @"雷达歌单", @"个人云盘"];
	NSArray *smallIcons = @[@(LMIconPulse), @(LMIconRadar), @(LMIconCloud)];
	NSArray *smallTags = @[@(LMTagDiscoverIntelligence), @(LMTagDiscoverRadar), @(LMTagDiscoverCloud)];
	for (NSUInteger i = 0; i < 3; i++) {
		LMQuickCardButton *card = [[LMQuickCardButton alloc] initWithFrame:
			CGRectMake(margin + i * (smallW + gap), 68.0, smallW, 42.0)
			title:[smallTitles objectAtIndex:i] subtitle:nil
			icon:(LMIcon)[[smallIcons objectAtIndex:i] integerValue] hero:NO glow:NO];
		card.tag = [[smallTags objectAtIndex:i] integerValue];
		[card addTarget:self action:@selector(tapQuick:) forControlEvents:UIControlEventTouchUpInside];
		[header addSubview:card];
	}

	UILabel *groupTitle = [[UILabel alloc] initWithFrame:CGRectMake(12.0, 124.0, 180.0, 18.0)];
	groupTitle.tag = LMTagDiscoverGroupTitle;
	groupTitle.backgroundColor = LMColorBase();
	groupTitle.opaque = YES;
	groupTitle.font = LMFontSection();
	groupTitle.textColor = LMColorTextSecondary();
	groupTitle.text = @"我的歌单";
	[header addSubview:groupTitle];

	UILabel *groupCount = [[UILabel alloc] initWithFrame:CGRectMake(240.0, 125.0, 68.0, 16.0)];
	groupCount.tag = LMTagDiscoverGroupCount;
	groupCount.backgroundColor = LMColorBase();
	groupCount.opaque = YES;
	groupCount.font = LMFontMono();
	groupCount.textColor = LMColorTextMuted();
	groupCount.textAlignment = NSTextAlignmentRight;
	groupCount.text = @"0";
	[header addSubview:groupCount];

	self.tableView.tableHeaderView = header;
}

- (void)tapQuick:(UIButton *)sender {
	NSInteger idx = -1;
	NSInteger tag = sender.tag;
	if (tag == LMTagDiscoverDaily) idx = 0;
	else if (tag == LMTagDiscoverFM) idx = 1;
	else if (tag == LMTagDiscoverIntelligence) idx = 2;
	else if (tag == LMTagDiscoverRadar) idx = 3;
	else if (tag == LMTagDiscoverCloud) idx = 4;
	if (idx < 0) return;
	NSArray *titles = @[@"每日推荐", @"私人 FM", @"心动模式", @"雷达歌单", @"个人云盘"];
	NSArray *sources = @[@(LMTrackListSourceDaily), @(LMTrackListSourcePersonalFM),
		@(LMTrackListSourceIntelligence), @(LMTrackListSourceDaily), @(LMTrackListSourceCloud)];
	LMTrackListVC *vc = [[LMTrackListVC alloc] initWithSource:[[sources objectAtIndex:idx] integerValue]
		identifier:nil title:[titles objectAtIndex:idx]];
	[self.navigationController pushViewController:vc animated:YES];
}

- (void)loadPlaylists {
	__weak LMDiscoverVC *weakSelf = self;
	[[LMLibraryService shared] fetchPlaylistsWithOffset:0 limit:30
		completion:^(NSArray *playlists, BOOL hasMore, NSError *error) {
			LMDiscoverVC *self_ = weakSelf;
			if (self_ == nil) return;
			if (error != nil) {
				[self_ showEmpty:@"歌单加载失败，下拉重试"];
				return;
			}
			[self_.playlists removeAllObjects];
			[self_.playlists addObjectsFromArray:playlists];
			if ([self_.playlists count] == 0) [self_ showEmpty:@"暂无歌单"];
			else [self_ hideEmpty];
			[self_.tableView reloadData];
			[self_ updateGroupCount];
		}];
}

- (void)updateGroupCount {
	UILabel *label = (UILabel *)[self.tableView.tableHeaderView viewWithTag:LMTagDiscoverGroupCount];
	if (label != nil) {
		label.text = [NSString stringWithFormat:@"%lu", (unsigned long)[self.playlists count]];
	}
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return [self.playlists count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	return 64.0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"plp5";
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