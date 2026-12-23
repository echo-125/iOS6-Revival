#import "LMSourceManagerVC.h"
#import "LMTheme.h"
#import "LMToast.h"
#import "LMBackButton.h"
#import "LMUnblockAggregator.h"
#import "LMResourceSource.h"
#import "LMNetEaseProvider.h"
#import "LMSessionStore.h"
#import "LMTrack.h"
#import "LMPlaybackResource.h"

enum {
	LMTagSourceProbe = 5500,
};

// A dedicated cell subclass owns its subviews. The old code re-pointed `tag`
// on every configure (dot.tag = base + row, toggle.tag = 1000 + row) and then
// looked the views up by tag on reuse: the second pass found nothing, and a
// recycled row rendered the previous row's dot colour and switch state.
@interface LMSourceCell : UITableViewCell
@property (nonatomic, strong) UIImageView *card;
@property (nonatomic, strong) UIImageView *dot;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *noteLabel;
@property (nonatomic, strong) UISwitch *toggle;
@end

@implementation LMSourceCell

- (id)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
	self = [super initWithStyle:style reuseIdentifier:reuseIdentifier];
	if (self) {
		self.backgroundColor = LMColorBase();
		self.contentView.backgroundColor = LMColorBase();
		self.contentView.opaque = YES;
		self.selectionStyle = UITableViewCellSelectionStyleNone;

		_card = [[UIImageView alloc] initWithFrame:CGRectMake(12, 4, 296, 56)];
		_card.backgroundColor = LMColorSurface();
		_card.opaque = YES;
		[self.contentView addSubview:_card];

		_dot = [[UIImageView alloc] initWithFrame:CGRectMake(26, 20, 8, 8)];
		[self.contentView addSubview:_dot];

		_nameLabel = [[UILabel alloc] initWithFrame:CGRectMake(40, 11, 196, 20)];
		_nameLabel.backgroundColor = LMColorSurface();
		_nameLabel.opaque = YES;
		_nameLabel.font = LMFontBody();
		_nameLabel.textColor = LMColorTextPrimary();
		[self.contentView addSubview:_nameLabel];

		_noteLabel = [[UILabel alloc] initWithFrame:CGRectMake(40, 32, 196, 15)];
		_noteLabel.backgroundColor = LMColorSurface();
		_noteLabel.opaque = YES;
		_noteLabel.font = LMFontCaption();
		_noteLabel.textColor = LMColorTextMuted();
		[self.contentView addSubview:_noteLabel];

		_toggle = [[UISwitch alloc] initWithFrame:CGRectMake(244, 17, 51, 31)];
		[self.contentView addSubview:_toggle];
	}
	return self;
}

@end

@interface LMSourceManagerVC ()
@property (nonatomic, strong) NSArray *sources; // dicts: id, name, note, enabled, kind
@property (nonatomic, strong) NSMutableDictionary *status; // id -> NSNumber (-1/0/1)
@property (nonatomic, assign) NSInteger probeGeneration;
@property (nonatomic, strong) UIButton *probeButton;
@end

@implementation LMSourceManagerVC

- (void)viewDidLoad {
	[super viewDidLoad];
	self.title = @"音源管理";
	[LMBackButton installBackOn:self];
	[self buildProbeItem];
	[self buildSources];
}

- (void)buildProbeItem {
	UIButton *probe = [UIButton buttonWithType:UIButtonTypeCustom];
	probe.frame = CGRectMake(0, 0, 46, 30);
	probe.tag = LMTagSourceProbe;
	probe.backgroundColor = LMColorBar();
	probe.opaque = YES;
	[probe setTitle:@"探活" forState:UIControlStateNormal];
	[probe setTitleColor:LMColorAccent() forState:UIControlStateNormal];
	probe.titleLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:13.0];
	[probe addTarget:self action:@selector(probeAll) forControlEvents:UIControlEventTouchUpInside];
	self.probeButton = probe;
	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithCustomView:probe];
}

- (void)buildSources {
	NSMutableArray *rows = [NSMutableArray array];
	[rows addObject:@{@"id": @"netease", @"name": @"网易云（官方）",
		@"note": @"官方 eapi，始终启用", @"kind": @"netease"}];
	for (id<LMResourceSource> source in [[LMUnblockAggregator shared] allSources]) {
		NSString *sid = source.sourceID ?: @"";
		NSString *note = [sid isEqualToString:@"bodian"] ? @"第三方解锁源 · 波点"
			: ([sid isEqualToString:@"migu"] ? @"第三方解锁源 · 咪咕"
			: ([sid isEqualToString:@"pyncmd"] ? @"第三方解锁源 · pyncmd"
			: ([sid isEqualToString:@"kuwo"] ? @"第三方解锁源 · 酷我"
			: ([sid isEqualToString:@"kugou"] ? @"第三方解锁源 · 酷狗" : @"第三方解锁源"))));
		[rows addObject:@{@"id": sid, @"name": source.displayName ?: sid,
			@"note": note, @"kind": @"unblock"}];
	}
	self.sources = rows;

	self.status = [NSMutableDictionary dictionary];
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	for (NSDictionary *row in rows) {
		NSString *sid = [row objectForKey:@"id"];
		NSString *aliveKey = [NSString stringWithFormat:@"lumone.source.%@.alive", sid];
		NSInteger stored = -1;
		if ([defaults objectForKey:aliveKey] != nil) {
			stored = [defaults integerForKey:aliveKey];
		}
		if (stored > 1) stored = 1;
		if (stored < -1) stored = -1;
		[self.status setObject:@(stored) forKey:sid];
	}
	[self.tableView reloadData];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	(void)tableView;
	(void)section;
	return [self.sources count];
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
	(void)tableView;
	(void)indexPath;
	return 64.0;
}

- (NSString *)statusTextForID:(NSString *)sid {
	NSInteger status = [[self.status objectForKey:sid] integerValue];
	if (status == 1) return @"存活";
	if (status == 0) return @"不可用";
	return @"未测";
}

- (UIColor *)statusColorForID:(NSString *)sid {
	NSInteger status = [[self.status objectForKey:sid] integerValue];
	if (status == 1) return LMColorSuccess();
	if (status == 0) return LMColorDanger();
	return LMColorTextMuted();
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"src";
	LMSourceCell *cell = (LMSourceCell *)[tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[LMSourceCell alloc] initWithStyle:UITableViewCellStyleDefault
			reuseIdentifier:ident];
		[cell.toggle addTarget:self action:@selector(toggleChanged:)
			forControlEvents:UIControlEventValueChanged];
	}
	NSDictionary *source = [self.sources objectAtIndex:indexPath.row];
	NSString *sid = [source objectForKey:@"id"];
	NSString *statusText = [self statusTextForID:sid];
	UIColor *statusColor = [self statusColorForID:sid];
	cell.dot.image = LMImageCircleOnCanvas(8.0, statusColor, statusColor, LMColorSurface());
	cell.nameLabel.text = [source objectForKey:@"name"];
	cell.noteLabel.text = [NSString stringWithFormat:@"%@ · %@", statusText,
		[source objectForKey:@"note"]];
	cell.noteLabel.textColor = LMColorTextMuted();
	BOOL enabled = [sid isEqualToString:@"netease"];
	if (!enabled) {
		for (id<LMResourceSource> s in [[LMUnblockAggregator shared] allSources]) {
			if ([s.sourceID isEqualToString:sid]) {
				enabled = s.isEnabled;
				break;
			}
		}
	}
	cell.toggle.on = enabled;
	cell.toggle.enabled = ![sid isEqualToString:@"netease"];
	// The switch reports through this tag; it is stable per row and only read
	// while the row is on screen, so it cannot go stale the way the old
	// view-lookup-by-tag scheme did.
	cell.toggle.tag = 1000 + indexPath.row;
	return cell;
}

- (void)toggleChanged:(UISwitch *)sender {
	NSInteger row = sender.tag - 1000;
	if (row < 0 || row >= (NSInteger)[self.sources count]) return;
	NSString *sid = [[self.sources objectAtIndex:row] objectForKey:@"id"];
	NSString *key = [NSString stringWithFormat:@"lumone.source.%@.enabled", sid];
	[[NSUserDefaults standardUserDefaults] setBool:sender.on forKey:key];
	[[NSUserDefaults standardUserDefaults] synchronize];
	[LMToast showMessage:[NSString stringWithFormat:@"%@ %@", sid, sender.on ? @"已启用" : @"已关闭"]];
}

#pragma mark - probing

- (LMTrack *)probeTrack {
	LMTrack *track = [[LMTrack alloc] init];
	track.provider = @"netease";
	track.providerTrackID = @"186016";
	track.trackId = 186016;
	track.trackIdString = @"186016";
	track.name = @"晴天";
	track.artist = @"周杰伦";
	track.album = @"叶惠美";
	track.durationMs = 269000;
	track.coverPath = @"";
	return track;
}

- (void)setStatusForID:(NSString *)sid alive:(BOOL)alive {
	NSInteger value = alive ? 1 : 0;
	[self.status setObject:@(value) forKey:sid];
	[[NSUserDefaults standardUserDefaults] setInteger:value forKey:
		[NSString stringWithFormat:@"lumone.source.%@.alive", sid]];
	[[NSUserDefaults standardUserDefaults] synchronize];
	[self.tableView reloadData];
}

- (void)probeAll {
	if (self.probeButton.enabled == NO) return;
	self.probeButton.enabled = NO;
	[self.probeButton setTitle:@"探测中" forState:UIControlStateNormal];
	self.probeGeneration += 1;
	NSInteger gen = self.probeGeneration;
	// Every probe callback below is asynchronous and can outlive the screen.
	// Capturing self strongly here kept the whole controller (and its table view)
	// alive until each source replied, or forever if one never did.
	__weak LMSourceManagerVC *weakSelf = self;

	// NetEase: a single search proves the official channel end-to-end.
	[[LMNetEaseProvider shared] searchWithKeywords:@"晴天" type:LMSearchTypeSong
		limit:1 offset:0
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			(void)hasMore;
			LMSourceManagerVC *self_ = weakSelf;
			if (self_ == nil || gen != self_.probeGeneration) return;
			[self_ setStatusForID:@"netease" alive:(error == nil && [items count] > 0)];
		}];

	LMTrack *probe = [self probeTrack];
	for (id<LMResourceSource> source in [[LMUnblockAggregator shared] allSources]) {
		NSString *sid = source.sourceID ?: @"";
		[source resolveTrack:probe completion:^(LMPlaybackResource *resource, NSError *error) {
			(void)error;
			LMSourceManagerVC *self_ = weakSelf;
			if (self_ == nil || gen != self_.probeGeneration) return;
			[self_ setStatusForID:sid alive:(resource != nil && [resource.urlString length] > 0)];
		}];
	}

	// Re-enable the button after a bounded wait even if a source never calls back.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			LMSourceManagerVC *self_ = weakSelf;
			if (self_ == nil || gen != self_.probeGeneration) return;
			[self_.probeButton setTitle:@"探活" forState:UIControlStateNormal];
			self_.probeButton.enabled = YES;
		});
}

@end