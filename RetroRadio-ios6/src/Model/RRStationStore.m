#import "RRStationStore.h"
#import "RRStation.h"
#import "RRPreferences.h"

NSString *const RRStationStoreDidChangeNotification = @"RRStationStoreDidChangeNotification";
static NSString *const kRRStoreFilename = @"store.plist";
static const NSUInteger kRRMaxRecents = 50;

@interface RRStationStore () {
	NSMutableArray *_favorites;
	NSMutableArray *_recents;
	NSMutableArray *_customStations;
	NSArray *_seedStations;
}
@end

@implementation RRStationStore

+ (instancetype)sharedStore {
	static RRStationStore *sStore = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sStore = [[RRStationStore alloc] init];
		[sStore loadSeeds];
		[sStore loadFromDisk];
	});
	return sStore;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_favorites = [NSMutableArray array];
		_recents = [NSMutableArray array];
		_customStations = [NSMutableArray array];
		_seedStations = @[];
	}
	return self;
}

- (NSArray *)seedStations { return _seedStations; }
- (NSArray *)favorites { return [_favorites copy]; }
- (NSArray *)recents { return [_recents copy]; }
- (NSArray *)customStations { return [_customStations copy]; }

- (NSString *)storePath {
	return [RRAppSupportDir stringByAppendingPathComponent:kRRStoreFilename];
}

- (void)loadSeeds {
	NSString *path = [[NSBundle mainBundle] pathForResource:@"seed_stations" ofType:@"json"];
	if (!path) return;
	NSData *d = [NSData dataWithContentsOfFile:path];
	if (!d) return;
	id obj = [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL];
	if (![obj isKindOfClass:[NSArray class]]) return;
	NSMutableArray *list = [NSMutableArray array];
	for (id item in (NSArray *)obj) {
		if ([item isKindOfClass:[NSDictionary class]]) {
			RRStation *s = [RRStation stationWithDictionary:item];
			if (s) [list addObject:s];
		}
	}
	_seedStations = [RRStationStore deduplicateStations:list];
}

- (void)notifyChanged {
	dispatch_async(dispatch_get_main_queue(), ^{
		[[NSNotificationCenter defaultCenter] postNotificationName:RRStationStoreDidChangeNotification object:self];
	});
}

- (NSArray *)deserializeList:(id)raw {
	if (![raw isKindOfClass:[NSArray class]]) return @[];
	NSMutableArray *out = [NSMutableArray array];
	for (id item in (NSArray *)raw) {
		if ([item isKindOfClass:[NSDictionary class]]) {
			RRStation *s = [RRStation stationWithDictionary:item];
			if (s) [out addObject:s];
		}
	}
	return [RRStationStore deduplicateStations:out];
}

- (NSArray *)serializeList:(NSArray *)list {
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[list count]];
	for (RRStation *s in list) {
		[out addObject:[s dictionaryRepresentation]];
	}
	return out;
}

- (void)loadFromDisk {
	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
	NSDictionary *dict = [NSDictionary dictionaryWithContentsOfFile:[self storePath]];
	if ([dict isKindOfClass:[NSDictionary class]]) {
		_favorites = [[self deserializeList:dict[@"favorites"]] mutableCopy];
		_recents = [[self deserializeList:dict[@"recents"]] mutableCopy];
		_customStations = [[self deserializeList:dict[@"customStations"]] mutableCopy];
	}
	[self notifyChanged];
}

- (void)saveToDisk {
	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:RRAppSupportDir withIntermediateDirectories:YES attributes:nil error:NULL];
	NSDictionary *dict = @{
		@"favorites": [self serializeList:_favorites],
		@"recents": [self serializeList:_recents],
		@"customStations": [self serializeList:_customStations]
	};
	[dict writeToFile:[self storePath] atomically:YES];
}

- (NSInteger)indexOfStation:(RRStation *)station inArray:(NSArray *)arr {
	if (!station) return NSNotFound;
	NSString *key = [station normalizedURLKey];
	if ([key length] == 0) return NSNotFound;
	for (NSUInteger i = 0; i < [arr count]; i++) {
		RRStation *cand = arr[i];
		if ([[cand normalizedURLKey] isEqualToString:key]) {
			return (NSInteger)i;
		}
	}
	return NSNotFound;
}

- (BOOL)isFavorite:(RRStation *)station {
	return ([self indexOfStation:station inArray:_favorites] != NSNotFound);
}

- (BOOL)addFavorite:(RRStation *)station {
	if (!station || [station.streamURL length] == 0) return NO;
	if ([self isFavorite:station]) return NO;
	[_favorites insertObject:[station copy] atIndex:0];
	[self saveToDisk];
	[self notifyChanged];
	return YES;
}

- (void)removeFavorite:(RRStation *)station {
	NSInteger idx = [self indexOfStation:station inArray:_favorites];
	if (idx != NSNotFound) {
		[_favorites removeObjectAtIndex:(NSUInteger)idx];
		[self saveToDisk];
		[self notifyChanged];
	}
}

- (void)toggleFavorite:(RRStation *)station {
	if ([self isFavorite:station]) {
		[self removeFavorite:station];
	} else {
		[self addFavorite:station];
	}
}

- (void)moveFavoriteFromIndex:(NSUInteger)fromIdx toIndex:(NSUInteger)toIdx {
	if (fromIdx >= [_favorites count] || toIdx >= [_favorites count] || fromIdx == toIdx) return;
	RRStation *item = _favorites[fromIdx];
	[_favorites removeObjectAtIndex:fromIdx];
	[_favorites insertObject:item atIndex:toIdx];
	[self saveToDisk];
	[self notifyChanged];
}

- (void)recordRecent:(RRStation *)station {
	if (!station || [station.streamURL length] == 0) return;
	NSInteger idx = [self indexOfStation:station inArray:_recents];
	if (idx != NSNotFound) {
		[_recents removeObjectAtIndex:(NSUInteger)idx];
	}
	[_recents insertObject:[station copy] atIndex:0];
	while ([_recents count] > kRRMaxRecents) {
		[_recents removeLastObject];
	}
	[self saveToDisk];
	[self notifyChanged];
}

- (void)removeRecentAtIndex:(NSUInteger)index {
	if (index >= [_recents count]) return;
	[_recents removeObjectAtIndex:index];
	[self saveToDisk];
	[self notifyChanged];
}

- (NSInteger)importStations:(NSArray *)stations intoFavorites:(BOOL)intoFav {
	NSInteger added = 0;
	for (RRStation *s in stations) {
		if (![s isKindOfClass:[RRStation class]] || [s.streamURL length] == 0) continue;
		if ([self indexOfStation:s inArray:_customStations] == NSNotFound) {
			[_customStations addObject:[s copy]];
		}
		if (intoFav && [self indexOfStation:s inArray:_favorites] == NSNotFound) {
			[_favorites addObject:[s copy]];
			added++;
		}
	}
	if (added > 0 || [stations count] > 0) {
		[self saveToDisk];
		[self notifyChanged];
	}
	return added;
}

- (void)clearAllUserData {
	[_favorites removeAllObjects];
	[_recents removeAllObjects];
	[_customStations removeAllObjects];
	[self saveToDisk];
	[self notifyChanged];
}

+ (NSArray *)deduplicateStations:(NSArray *)stations {
	NSMutableSet *seen = [NSMutableSet set];
	NSMutableArray *out = [NSMutableArray arrayWithCapacity:[stations count]];
	for (RRStation *s in stations) {
		if (![s isKindOfClass:[RRStation class]]) continue;
		NSString *key = [s normalizedURLKey];
		if ([key length] == 0 || [seen containsObject:key]) continue;
		[seen addObject:key];
		[out addObject:s];
	}
	return out;
}

@end
