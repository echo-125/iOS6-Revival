#import "KMQueueVC.h"

#import "KMDiagnostics.h"
#import "KMPlayerManager.h"
#import "KMTrack.h"
#import "KMUITheme.h"

static const CGFloat kKMQueueSummaryHeight = 28.0;
static const CGFloat kKMQueueRowHeight = 50.0;
static const CGFloat kKMQueueDurationWidth = 44.0;

static UIColor *KMQueueColor(CGFloat r, CGFloat g, CGFloat b) {
	return [UIColor colorWithRed:(r / 255.0) green:(g / 255.0) blue:(b / 255.0) alpha:1.0];
}

static UIImage *KMQueuePlayingBarsIcon(void) {
	static UIImage *cached = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		CGSize size = CGSizeMake(16.0, 16.0);
		UIColor *bg = KMQueueColor(0xEA, 0xF2, 0xFC);   // #EAF2FC (matches active cell row)
		UIColor *fg = KMQueueColor(0x2B, 0x7D, 0xE9);   // #2B7DE9 (iOS 6 blue)
		UIGraphicsBeginImageContextWithOptions(size, YES, 0.0);
		CGContextRef ctx = UIGraphicsGetCurrentContext();
		if (ctx != NULL) {
			CGContextSetFillColorWithColor(ctx, bg.CGColor);
			CGContextFillRect(ctx, CGRectMake(0.0, 0.0, size.width, size.height));
			CGContextSetFillColorWithColor(ctx, fg.CGColor);
			CGContextFillRect(ctx, CGRectMake(2.0, 7.0, 2.5, 7.0));
			CGContextFillRect(ctx, CGRectMake(6.5, 3.0, 2.5, 11.0));
			CGContextFillRect(ctx, CGRectMake(11.0, 5.5, 2.5, 8.5));
		}
		cached = UIGraphicsGetImageFromCurrentImageContext();
		UIGraphicsEndImageContext();
	});
	return cached;
}

#pragma mark - Queue Cell

@interface KMQueueCell : UITableViewCell
@property (nonatomic, strong) UIView *accentBar;
@property (nonatomic, strong) UILabel *indexLabel;
@property (nonatomic, strong) KMImageView *playingIconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *artistLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, assign) BOOL activeRow;
- (void)configureWithTrack:(KMTrack *)track rowIndex:(NSInteger)rowIndex isCurrent:(BOOL)isCurrent;
- (void)applyPaletteForCurrent:(BOOL)isCurrent;
@end

@implementation KMQueueCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.opaque = YES;
		self.backgroundColor = [UIColor whiteColor];
		self.contentView.opaque = YES;
		self.contentView.backgroundColor = [UIColor whiteColor];
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_accentBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 3.0, kKMQueueRowHeight)];
		_accentBar.opaque = YES;
		_accentBar.backgroundColor = [UIColor whiteColor];
		[self.contentView addSubview:_accentBar];

		_indexLabel = [[UILabel alloc] initWithFrame:CGRectMake(6.0, 15.0, 28.0, 20.0)];
		_indexLabel.opaque = YES;
		_indexLabel.backgroundColor = [UIColor whiteColor];
		_indexLabel.font = [UIFont systemFontOfSize:12.0];
		_indexLabel.textColor = KMQueueColor(0x9A, 0xA0, 0xA8);
		_indexLabel.textAlignment = NSTextAlignmentCenter;
		[self.contentView addSubview:_indexLabel];

		_playingIconView = [[KMImageView alloc] initWithFrame:CGRectMake(12.0, 17.0, 16.0, 16.0)];
		_playingIconView.opaque = YES;
		_playingIconView.backgroundColor = KMQueueColor(0xEA, 0xF2, 0xFC);
		_playingIconView.image = KMQueuePlayingBarsIcon();
		_playingIconView.hidden = YES;
		[self.contentView addSubview:_playingIconView];

		CGFloat infoLeft = 38.0;
		CGFloat durationX = kKMScreenWidth - kKMQueueDurationWidth - 10.0;
		CGFloat infoWidth = durationX - infoLeft - 6.0;

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(infoLeft, 6.0, infoWidth, 20.0)];
		_titleLabel.opaque = YES;
		_titleLabel.backgroundColor = [UIColor whiteColor];
		_titleLabel.font = [UIFont systemFontOfSize:15.0];
		_titleLabel.textColor = KMQueueColor(0x1C, 0x1C, 0x1E);
		_titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_titleLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_titleLabel];

		_artistLabel = [[UILabel alloc] initWithFrame:CGRectMake(infoLeft, 27.0, infoWidth, 16.0)];
		_artistLabel.opaque = YES;
		_artistLabel.backgroundColor = [UIColor whiteColor];
		_artistLabel.font = [UIFont systemFontOfSize:12.0];
		_artistLabel.textColor = KMQueueColor(0x7A, 0x7F, 0x87);
		_artistLabel.lineBreakMode = NSLineBreakByTruncatingTail;
		_artistLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
		[self.contentView addSubview:_artistLabel];

		_durationLabel = [[UILabel alloc] initWithFrame:
			CGRectMake(durationX, 16.0, kKMQueueDurationWidth, 18.0)];
		_durationLabel.opaque = YES;
		_durationLabel.backgroundColor = [UIColor whiteColor];
		_durationLabel.font = [UIFont systemFontOfSize:12.0];
		_durationLabel.textColor = KMQueueColor(0x8E, 0x94, 0x9D);
		_durationLabel.textAlignment = NSTextAlignmentRight;
		_durationLabel.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
		[self.contentView addSubview:_durationLabel];
	}
	return self;
}

- (void)applyPaletteForCurrent:(BOOL)isCurrent {
	self.activeRow = isCurrent;
	UIColor *bg = isCurrent ? KMQueueColor(0xEA, 0xF2, 0xFC) : [UIColor whiteColor];
	UIColor *blue = KMQueueColor(0x2B, 0x7D, 0xE9);

	self.opaque = YES;
	self.contentView.opaque = YES;
	self.accentBar.opaque = YES;
	self.indexLabel.opaque = YES;
	self.playingIconView.opaque = YES;
	self.titleLabel.opaque = YES;
	self.artistLabel.opaque = YES;
	self.durationLabel.opaque = YES;

	self.backgroundColor = bg;
	self.contentView.backgroundColor = bg;
	self.accentBar.backgroundColor = isCurrent ? blue : bg;
	self.accentBar.hidden = !isCurrent;
	self.indexLabel.backgroundColor = bg;
	self.playingIconView.backgroundColor = bg;
	self.titleLabel.backgroundColor = bg;
	self.artistLabel.backgroundColor = bg;
	self.durationLabel.backgroundColor = bg;

	self.indexLabel.hidden = isCurrent;
	self.playingIconView.hidden = !isCurrent;

	self.titleLabel.font = isCurrent ? [UIFont boldSystemFontOfSize:15.0] : [UIFont systemFontOfSize:15.0];
	self.titleLabel.textColor = isCurrent ? KMQueueColor(0x18, 0x5C, 0xC4) : KMQueueColor(0x1C, 0x1C, 0x1E);
	self.artistLabel.textColor = isCurrent ? KMQueueColor(0x4B, 0x79, 0xB8) : KMQueueColor(0x7A, 0x7F, 0x87);
	self.durationLabel.textColor = isCurrent ? KMQueueColor(0x4B, 0x79, 0xB8) : KMQueueColor(0x8E, 0x94, 0x9D);
}

- (void)configureWithTrack:(KMTrack *)track rowIndex:(NSInteger)rowIndex isCurrent:(BOOL)isCurrent {
	self.indexLabel.text = [NSString stringWithFormat:@"%ld", (long)(rowIndex + 1)];
	self.titleLabel.text = track.name ?: @"";
	self.artistLabel.text = track.artist ?: @"";
	self.durationLabel.text = KMFormatDuration(track.durationMs);
	[self applyPaletteForCurrent:isCurrent];
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
	[super setHighlighted:highlighted animated:animated];
	[self applyPaletteForCurrent:self.activeRow];
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
	[super setSelected:selected animated:animated];
	[self applyPaletteForCurrent:self.activeRow];
}

@end

#pragma mark - Queue VC

@interface KMQueueVC () <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UIView *summaryBar;
@property (nonatomic, strong) UILabel *summaryLabel;
@property (nonatomic, strong) UIView *summaryBorder;
@property (nonatomic, readwrite) UITableView *tableView;
@property (nonatomic, strong) UILabel *emptyLabel;
@property (nonatomic, strong) NSArray *tracks;
@end

@implementation KMQueueVC

- (instancetype)init {
	self = [super init];
	if (self) {
		self.title = @"播放队列";
		_tracks = @[];
	}
	return self;
}

- (void)dealloc {
	self.tableView.dataSource = nil;
	self.tableView.delegate = nil;
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
	[super viewDidLoad];

	self.view.opaque = YES;
	self.view.backgroundColor = KMColorBackground();

	self.navigationItem.rightBarButtonItem =
		[[UIBarButtonItem alloc] initWithTitle:@"定位"
										 style:UIBarButtonItemStylePlain
										target:self
										action:@selector(handleLocateTapped)];

	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;

	UIColor *barBg = KMQueueColor(0xE6, 0xE9, 0xEE); // #E6E9EE
	self.summaryBar = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, w, kKMQueueSummaryHeight)];
	self.summaryBar.opaque = YES;
	self.summaryBar.backgroundColor = barBg;
	self.summaryBar.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:self.summaryBar];

	self.summaryLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(12.0, 0.0, w - 24.0, kKMQueueSummaryHeight - 1.0)];
	self.summaryLabel.opaque = YES;
	self.summaryLabel.backgroundColor = barBg;
	self.summaryLabel.font = [UIFont systemFontOfSize:12.0];
	self.summaryLabel.textColor = KMQueueColor(0x4A, 0x50, 0x5A);
	self.summaryLabel.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.summaryBar addSubview:self.summaryLabel];

	self.summaryBorder = [[UIView alloc] initWithFrame:
		CGRectMake(0.0, kKMQueueSummaryHeight - 1.0, w, 1.0)];
	self.summaryBorder.opaque = YES;
	self.summaryBorder.backgroundColor = KMQueueColor(0xC5, 0xCA, 0xD2); // #C5CAD2
	self.summaryBorder.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.summaryBar addSubview:self.summaryBorder];

	self.tableView = [[UITableView alloc] initWithFrame:
		CGRectMake(0.0, kKMQueueSummaryHeight, w, MAX(100.0, h - kKMQueueSummaryHeight))
												  style:UITableViewStylePlain];
	self.tableView.opaque = YES;
	self.tableView.backgroundColor = KMColorBackground();
	self.tableView.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
	self.tableView.separatorColor = KMColorSeparator();
	self.tableView.rowHeight = kKMQueueRowHeight;
	self.tableView.dataSource = self;
	self.tableView.delegate = self;
	self.tableView.tableFooterView = [[UIView alloc] initWithFrame:CGRectZero];
	self.tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.tableView registerClass:[KMQueueCell class] forCellReuseIdentifier:@"KMQueueCell"];
	[self.view addSubview:self.tableView];

	self.emptyLabel = [[UILabel alloc] initWithFrame:
		CGRectMake(16.0, kKMQueueSummaryHeight + 80.0, w - 32.0, 40.0)];
	self.emptyLabel.opaque = YES;
	self.emptyLabel.backgroundColor = KMColorBackground();
	self.emptyLabel.font = [UIFont systemFontOfSize:14.0];
	self.emptyLabel.textColor = KMColorSubText();
	self.emptyLabel.textAlignment = NSTextAlignmentCenter;
	self.emptyLabel.text = @"队列为空";
	self.emptyLabel.hidden = YES;
	[self.view addSubview:self.emptyLabel];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerTrackDidChangeNotification
											   object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(handleTrackChange:)
												 name:kKMPlayerStateDidChangeNotification
											   object:nil];

	[self reload];
}

- (void)viewWillAppear:(BOOL)animated {
	[super viewWillAppear:animated];
	[self.tableView layoutIfNeeded];
	[self scrollToCurrentTrackAnimated:NO];
}

- (void)viewDidLayoutSubviews {
	[super viewDidLayoutSubviews];
	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	self.summaryBar.frame = CGRectMake(0.0, 0.0, w, kKMQueueSummaryHeight);
	self.tableView.frame = CGRectMake(0.0, kKMQueueSummaryHeight, w, MAX(0.0, h - kKMQueueSummaryHeight));
	self.emptyLabel.frame = CGRectMake(16.0,
									   kKMQueueSummaryHeight + MAX(0.0, (self.tableView.bounds.size.height - 40.0) / 2.0),
									   w - 32.0, 40.0);
}

#pragma mark - State & Summary

- (void)reload {
	self.tracks = [[KMPlayerManager shared] queue] ?: @[];
	[self.tableView reloadData];
	[self updateSummaryAndEmptyState];
}

- (void)updateSummaryAndEmptyState {
	NSUInteger count = [self.tracks count];
	self.emptyLabel.hidden = (count > 0);
	if (!self.emptyLabel.hidden) {
		[self.view bringSubviewToFront:self.emptyLabel];
	}

	if (count == 0) {
		self.summaryLabel.text = @"队列为空";
		return;
	}
	KMPlayerManager *player = [KMPlayerManager shared];
	if (player.isFMMode) {
		self.summaryLabel.text = [NSString stringWithFormat:@"私人 FM · %lu 首", (unsigned long)count];
		return;
	}
	NSString *modeName = @"顺序播放";
	switch ([player playbackMode]) {
		case KMPlaybackModeSequential: modeName = @"顺序播放"; break;
		case KMPlaybackModeRepeatOne: modeName = @"单曲循环"; break;
		case KMPlaybackModeShuffle: modeName = @"随机播放"; break;
	}
	NSInteger idx = [player currentIndex];
	NSInteger displayPos = (idx >= 0 && (NSUInteger)idx < count) ? (idx + 1) : 1;
	self.summaryLabel.text = [NSString stringWithFormat:@"%@ · 第 %ld / %lu 首",
		modeName, (long)displayPos, (unsigned long)count];
}

- (void)handleLocateTapped {
	[self scrollToCurrentTrackAnimated:YES];
}

- (void)scrollToCurrentTrackAnimated:(BOOL)animated {
	NSInteger idx = [[KMPlayerManager shared] currentIndex];
	NSInteger rows = [self.tableView numberOfRowsInSection:0];
	if (idx < 0 || idx >= rows) {
		return;
	}
	NSIndexPath *path = [NSIndexPath indexPathForRow:idx inSection:0];
	[self.tableView scrollToRowAtIndexPath:path
						   atScrollPosition:UITableViewScrollPositionMiddle
								   animated:animated];
}

- (void)handleTrackChange:(NSNotification *)notification {
	NSArray *queue = [[KMPlayerManager shared] queue] ?: @[];
	if (![queue isEqualToArray:self.tracks]) {
		self.tracks = queue;
		[self.tableView reloadData];
		[self updateSummaryAndEmptyState];
		return;
	}
	[self refreshHighlight];
	[self updateSummaryAndEmptyState];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	return (NSInteger)[self.tracks count];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	KMQueueCell *cell = [tableView dequeueReusableCellWithIdentifier:@"KMQueueCell"
														forIndexPath:indexPath];
	if ((NSUInteger)indexPath.row >= [self.tracks count]) {
		[cell configureWithTrack:nil rowIndex:indexPath.row isCurrent:NO];
		return cell;
	}
	KMTrack *track = [self.tracks objectAtIndex:(NSUInteger)indexPath.row];
	BOOL current = (indexPath.row == [[KMPlayerManager shared] currentIndex]);
	[cell configureWithTrack:track rowIndex:indexPath.row isCurrent:current];
	return cell;
}

- (void)tableView:(UITableView *)tableView
  willDisplayCell:(UITableViewCell *)cell
forRowAtIndexPath:(NSIndexPath *)indexPath {
	if ([cell isKindOfClass:[KMQueueCell class]]) {
		BOOL current = (indexPath.row == [[KMPlayerManager shared] currentIndex]);
		[(KMQueueCell *)cell applyPaletteForCurrent:current];
	}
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
		[self.navigationController popViewControllerAnimated:YES];
		return;
	}
	[[KMPlayerManager shared] playQueue:self.tracks startIndex:indexPath.row];
	[self refreshHighlight];
	[self updateSummaryAndEmptyState];
}

- (void)refreshHighlight {
	KMPlayerManager *player = [KMPlayerManager shared];
	NSInteger activeIdx = [player currentIndex];
	for (UITableViewCell *cell in [self.tableView visibleCells]) {
		if (![cell isKindOfClass:[KMQueueCell class]]) {
			continue;
		}
		NSIndexPath *indexPath = [self.tableView indexPathForCell:cell];
		if (indexPath == nil || (NSUInteger)indexPath.row >= [self.tracks count]) {
			continue;
		}
		KMTrack *track = [self.tracks objectAtIndex:(NSUInteger)indexPath.row];
		[(KMQueueCell *)cell configureWithTrack:track
									   rowIndex:indexPath.row
									  isCurrent:(indexPath.row == activeIdx)];
	}
}

@end
