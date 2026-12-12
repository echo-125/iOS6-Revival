#import "MHPlaylistStore.h"

#import "MHLog.h"

NSString *const MHPlaylistDidChangeNotification = @"MHPlaylistDidChange";
NSString *const MHBriefingSourceId = @"briefing";
NSString *const MHPlaylistPath =
	@"/var/mobile/Library/Application Support/MorningHub/playlists.plist";

@implementation MHQueueItem

+ (instancetype)itemWithDictionary:(NSDictionary *)dict
{
	if (![dict isKindOfClass:[NSDictionary class]])
		return nil;
	NSString *sid = dict[@"sourceId"];
	if (![sid isKindOfClass:[NSString class]] || [sid length] == 0)
		return nil;
	MHQueueItem *i = [[MHQueueItem alloc] init];
	i.sourceId = sid;
	i.title = [dict[@"title"] isKindOfClass:[NSString class]] ? dict[@"title"] : sid;
	i.enabled = [dict[@"enabled"] isKindOfClass:[NSNumber class]] ?
		[dict[@"enabled"] boolValue] : YES;
	i.durationSec = [dict[@"durationSec"] isKindOfClass:[NSNumber class]] ?
		[dict[@"durationSec"] integerValue] : 0;
	i.latestTitle = [dict[@"latestTitle"] isKindOfClass:[NSString class]] ?
		dict[@"latestTitle"] : @"";
	return i;
}

- (NSDictionary *)dictionaryRepresentation
{
	return @{
		@"sourceId": _sourceId ?: @"",
		@"title": _title ?: @"",
		@"enabled": @(_enabled),
		@"durationSec": @(_durationSec),
		@"latestTitle": _latestTitle ?: @""
	};
}

- (BOOL)isBriefing
{
	return [_sourceId isEqualToString:MHBriefingSourceId];
}

@end

@implementation MHPlaylistStore

static MHPlaylistStore *gShared = nil;

+ (instancetype)shared
{
	@synchronized([MHPlaylistStore class]) {
		if (gShared == nil) {
			gShared = [[MHPlaylistStore alloc] init];
			[gShared reload];
		}
		return gShared;
	}
}

- (instancetype)init
{
	self = [super init];
	if (self) {
		_homePlaylist = @[];
		_alarmPlaylist = @[];
	}
	return self;
}

- (void)reload
{
	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:MHPlaylistPath];
	NSArray *home = nil;
	NSArray *alarm = nil;
	if ([dict isKindOfClass:[NSDictionary class]]) {
		home = [self itemsFromArray:dict[@"homePlaylist"]];
		alarm = [self itemsFromArray:dict[@"alarmPlaylist"]];
	}
	if ([home count] == 0)
		home = [self defaultPlaylist];
	if ([alarm count] == 0)
		alarm = [self itemsFromArray:[self dictionariesFrom:home]];
	_homePlaylist = home;
	_alarmPlaylist = alarm;
}

- (NSArray *)itemsFromArray:(id)raw
{
	if (![raw isKindOfClass:[NSArray class]])
		return @[];
	NSMutableArray *out = [NSMutableArray array];
	for (id d in (NSArray *)raw) {
		MHQueueItem *i = [MHQueueItem itemWithDictionary:d];
		if (i)
			[out addObject:i];
	}
	return out;
}

- (NSArray *)dictionariesFrom:(NSArray *)items
{
	NSMutableArray *out = [NSMutableArray array];
	for (MHQueueItem *i in items)
		[out addObject:[i dictionaryRepresentation]];
	return out;
}

- (NSArray *)defaultPlaylist
{
	MHQueueItem *b = [[MHQueueItem alloc] init];
	b.sourceId = MHBriefingSourceId;
	b.title = @"每日科技早报";
	b.enabled = YES;
	return @[b];
}

- (void)save
{
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *dir = [MHPlaylistPath stringByDeletingLastPathComponent];
	if (![fm fileExistsAtPath:dir])
		[fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
	NSDictionary *d = @{
		@"homePlaylist": [self dictionariesFrom:_homePlaylist],
		@"alarmPlaylist": [self dictionariesFrom:_alarmPlaylist]
	};
	[d writeToFile:MHPlaylistPath atomically:YES];
	[[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0644}
		ofItemAtPath:MHPlaylistPath error:NULL];
	MHLog(@"playlists.plist 已保存 home=%lu alarm=%lu",
		(unsigned long)[_homePlaylist count], (unsigned long)[_alarmPlaylist count]);
	[[NSNotificationCenter defaultCenter] postNotificationName:MHPlaylistDidChangeNotification
		object:self];
}

#pragma mark - 增量发现

// 在 items 里找 sourceId，找不到返回 NSNotFound。
static NSUInteger MHIndexOfSource(NSArray *items, NSString *sourceId)
{
	for (NSUInteger i = 0; i < [items count]; i++) {
		MHQueueItem *it = items[i];
		if ([it.sourceId isEqualToString:sourceId])
			return i;
	}
	return NSNotFound;
}

- (void)syncWithSources:(NSArray *)sources
           briefingDate:(NSString *)date
       briefingDuration:(NSInteger)durationSec
{
	if (sources == nil)
		sources = @[];

	// 以 home 为「主顺序」驱动两套队列：两套都要补齐同一个源集合。
	NSMutableArray *home = [_homePlaylist mutableCopy];
	NSMutableArray *alarm = [_alarmPlaylist mutableCopy];

	// 1) briefing 永远首位。
	if (MHIndexOfSource(home, MHBriefingSourceId) == NSNotFound) {
		MHQueueItem *b = [[MHQueueItem alloc] init];
		b.sourceId = MHBriefingSourceId;
		b.title = @"每日科技早报";
		b.enabled = YES;
		[home insertObject:b atIndex:0];
	} else {
		// 提到首位（用户可能手动挪过，但契约要求 briefing 首位）。
		NSUInteger idx = MHIndexOfSource(home, MHBriefingSourceId);
		if (idx != 0) {
			MHQueueItem *b = home[idx];
			[home removeObjectAtIndex:idx];
			[home insertObject:b atIndex:0];
		}
	}
	if (MHIndexOfSource(alarm, MHBriefingSourceId) == NSNotFound) {
		MHQueueItem *b = [[MHQueueItem alloc] init];
		b.sourceId = MHBriefingSourceId;
		b.title = @"每日科技早报";
		b.enabled = YES;
		[alarm insertObject:b atIndex:0];
	} else {
		NSUInteger idx = MHIndexOfSource(alarm, MHBriefingSourceId);
		if (idx != 0) {
			MHQueueItem *b = alarm[idx];
			[alarm removeObjectAtIndex:idx];
			[alarm insertObject:b atIndex:0];
		}
	}

	// 2) 更新 briefing 展示元信息。
	for (NSMutableArray *list in @[home, alarm]) {
		NSUInteger bi = MHIndexOfSource(list, MHBriefingSourceId);
		if (bi != NSNotFound) {
			MHQueueItem *b = list[bi];
			if ([date length] > 0)
				b.latestTitle = [NSString stringWithFormat:@"%@ 科技早报", date];
			if (durationSec > 0)
				b.durationSec = durationSec;
		}
	}

	// 3) 发现新 feed 源，两套队列都追加（保持既有顺序）。
	for (MHFeedSource *src in sources) {
		if (![src isKindOfClass:[MHFeedSource class]])
			continue;
		NSString *key = [src sourceKey];
		if (MHIndexOfSource(home, key) == NSNotFound) {
			MHQueueItem *i = [[MHQueueItem alloc] init];
			i.sourceId = key;
			i.title = src.name;
			i.enabled = src.enabled;   // 云端禁用则默认不启用
			[home addObject:i];
		} else {
			// 源名变化时刷新展示名（不影响排序/开关）。
			MHQueueItem *i = home[MHIndexOfSource(home, key)];
			if ([src.name length] > 0)
				i.title = src.name;
		}
		if (MHIndexOfSource(alarm, key) == NSNotFound) {
			MHQueueItem *i = [[MHQueueItem alloc] init];
			i.sourceId = key;
			i.title = src.name;
			i.enabled = src.enabled;
			[alarm addObject:i];
		} else {
			MHQueueItem *i = alarm[MHIndexOfSource(alarm, key)];
			if ([src.name length] > 0)
				i.title = src.name;
		}
	}

	_homePlaylist = home;
	_alarmPlaylist = alarm;
	[self save];
}

#pragma mark - 编辑

- (void)setEnabled:(BOOL)enabled forSource:(NSString *)sourceId alarm:(BOOL)alarm
{
	NSMutableArray *list = [(alarm ? _alarmPlaylist : _homePlaylist) mutableCopy];
	NSUInteger idx = MHIndexOfSource(list, sourceId);
	if (idx == NSNotFound)
		return;
	MHQueueItem *i = list[idx];
	i.enabled = enabled;
	if (alarm) _alarmPlaylist = list; else _homePlaylist = list;
	[self save];
}

- (void)moveSourceFrom:(NSInteger)from to:(NSInteger)to alarm:(BOOL)alarm
{
	NSMutableArray *list = [(alarm ? _alarmPlaylist : _homePlaylist) mutableCopy];
	if (from < 0 || from >= (NSInteger)[list count])
		return;
	if (to < 0) to = 0;
	if (to >= (NSInteger)[list count]) to = [list count] - 1;
	// briefing 恒首位：不允许把别的项挪到它前面。
	if (from == 0 || to == 0) {
		// 只允许 briefing 与自身交换（即不动），保证 briefing 首位。
		MHQueueItem *first = list[0];
		if (![first isBriefing])
			return;
		if (from != 0 && to == 0)
			return;
	}
	MHQueueItem *item = list[from];
	[list removeObjectAtIndex:from];
	[list insertObject:item atIndex:to];
	if (alarm) _alarmPlaylist = list; else _homePlaylist = list;
	[self save];
}

- (void)setAlarmOrderFromHome
{
	// 用首页顺序重建闹钟顺序：briefing 首位，其余按 home 顺序；
	// 保留闹钟侧每个源自己的 enabled 开关（按 sourceId 对齐）。
	NSMutableArray *out = [NSMutableArray array];
	for (MHQueueItem *h in _homePlaylist) {
		MHQueueItem *copy = [[MHQueueItem alloc] init];
		copy.sourceId = h.sourceId;
		copy.title = h.title;
		copy.durationSec = h.durationSec;
		copy.latestTitle = h.latestTitle;
		// 闹钟侧原有开关优先，没有则跟随首页。
		NSUInteger ai = MHIndexOfSource(_alarmPlaylist, h.sourceId);
		if (ai != NSNotFound)
			copy.enabled = ((MHQueueItem *)_alarmPlaylist[ai]).enabled;
		else
			copy.enabled = h.enabled;
		[out addObject:copy];
	}
	_alarmPlaylist = out;
	[self save];
}

- (NSArray *)enabledItemsAlarm:(BOOL)alarm
{
	NSMutableArray *out = [NSMutableArray array];
	for (MHQueueItem *i in (alarm ? _alarmPlaylist : _homePlaylist))
		if (i.enabled)
			[out addObject:i];
	return out;
}

- (NSArray *)enabledSourceIdsAlarm:(BOOL)alarm
{
	NSMutableArray *out = [NSMutableArray array];
	for (MHQueueItem *i in [self enabledItemsAlarm:alarm])
		[out addObject:i.sourceId];
	return out;
}

- (NSArray *)alarmPlaylistDictionary
{
	NSMutableArray *out = [NSMutableArray array];
	for (MHQueueItem *i in _alarmPlaylist) {
		[out addObject:@{
			@"sourceId": i.sourceId ?: @"",
			@"enabled": @(i.enabled),
			@"title": i.title ?: @""
		}];
	}
	return out;
}

@end
