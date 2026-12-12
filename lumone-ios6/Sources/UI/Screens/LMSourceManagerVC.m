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
	LMTagSourceDotBase = 5510,
};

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
		NSString *note = [sid isEqualToString:@"pyncmd"] ? @"第三方解锁源 · pyncmd"
			: ([sid isEqualToString:@"kuwo"] ? @"第三方解锁源 · 酷我"
			: ([sid isEqualToString:@"kugou"] ? @"第三方解锁源 · 酷狗" : @"第三方解锁源"));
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
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	UILabel *name = nil;
	UILabel *note = nil;
	UIImageView *dot = nil;
	UISwitch *toggle = nil;
	UIView *card = nil;
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:ident];
		cell.backgroundColor = LMColorBase();
		cell.contentView.backgroundColor = LMColorBase();
		cell.contentView.opaque = YES;
		cell.selectionStyle = UITableViewCellSelectionStyleNone;

		card = [[UIImageView alloc] initWithFrame:CGRectMake(12, 4, 296, 56)];
		card.backgroundColor = LMColorSurface();
		card.tag = 11;
		[cell.contentView addSubview:card];

		dot = [[UIImageView alloc] initWithFrame:CGRectMake(26, 20, 8, 8)];
		dot.tag = 12;
		[cell.contentView addSubview:dot];

		name = [[UILabel alloc] initWithFrame:CGRectMake(40, 11, 196, 20)];
		name.tag = 1;
		name.backgroundColor = LMColorSurface();
		name.opaque = YES;
		name.font = LMFontBody();
		name.textColor = LMColorTextPrimary();
		[cell.contentView addSubview:name];

		note = [[UILabel alloc] initWithFrame:CGRectMake(40, 32, 196, 15)];
		note.tag = 2;
		note.backgroundColor = LMColorSurface();
		note.opaque = YES;
		note.font = LMFontCaption();
		note.textColor = LMColorTextMuted();
		[cell.contentView addSubview:note];

		toggle = [[UISwitch alloc] initWithFrame:CGRectMake(244, 17, 51, 31)];
		toggle.tag = 3;
		[toggle addTarget:self action:@selector(toggleChanged:) forControlEvents:UIControlEventValueChanged];
		[cell.contentView addSubview:toggle];
	} else {
		card = [cell.contentView viewWithTag:11];
		dot = (UIImageView *)[cell.contentView viewWithTag:12];
		name = (UILabel *)[cell.contentView viewWithTag:1];
		note = (UILabel *)[cell.contentView viewWithTag:2];
		toggle = (UISwitch *)[cell.contentView viewWithTag:3];
	}
	NSDictionary *source = [self.sources objectAtIndex:indexPath.row];
	NSString *sid = [source objectForKey:@"id"];
	NSString *statusText = [self statusTextForID:sid];
	UIColor *statusColor = [self statusColorForID:sid];
	dot.tag = LMTagSourceDotBase + indexPath.row;
	dot.image = LMImageCircleOnCanvas(8.0, statusColor, statusColor, LMColorSurface());
	name.text = [source objectForKey:@"name"];
	note.text = [NSString stringWithFormat:@"%@ · %@", statusText, [source objectForKey:@"note"]];
	note.textColor = LMColorTextMuted();
	toggle.tag = 1000 + indexPath.row;
	NSString *key = [NSString stringWithFormat:@"lumone.source.%@.enabled", sid];
	BOOL enabled = ([[NSUserDefaults standardUserDefaults] objectForKey:key] != nil)
		? [[NSUserDefaults standardUserDefaults] boolForKey:key] : [sid isEqualToString:@"netease"];
	toggle.on = enabled;
	toggle.enabled = ![sid isEqualToString:@"netease"];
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

	// NetEase: a single search proves the official channel end-to-end.
	[[LMNetEaseProvider shared] searchWithKeywords:@"晴天" type:LMSearchTypeSong
		limit:1 offset:0
		completion:^(NSArray *items, BOOL hasMore, NSError *error) {
			if (gen != self.probeGeneration) return;
			[self setStatusForID:@"netease" alive:(error == nil && [items count] > 0)];
		}];

	LMTrack *probe = [self probeTrack];
	for (id<LMResourceSource> source in [[LMUnblockAggregator shared] allSources]) {
		NSString *sid = source.sourceID ?: @"";
		__weak LMSourceManagerVC *weakSelf = self;
		[source resolveTrack:probe completion:^(LMPlaybackResource *resource, NSError *error) {
			LMSourceManagerVC *self_ = weakSelf;
			if (self_ == nil || gen != self_.probeGeneration) return;
			[self_ setStatusForID:sid alive:(resource != nil && [resource.urlString length] > 0)];
		}];
	}

	// Re-enable the button after a bounded wait even if a source never calls back.
	dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15 * NSEC_PER_SEC)),
		dispatch_get_main_queue(), ^{
			if (gen != self.probeGeneration) return;
			[self.probeButton setTitle:@"探活" forState:UIControlStateNormal];
			self.probeButton.enabled = YES;
		});
}

@end