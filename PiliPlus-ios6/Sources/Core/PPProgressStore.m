#import "PPProgressStore.h"

static NSString * const PPProgressPIDKey = @"PiliPlusIOS6";
static const NSUInteger PPProgressMaxEntries = 200;

static dispatch_queue_t PPProgressSaveQueue(void) {
    static dispatch_queue_t queue = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        queue = dispatch_queue_create("com.piliplus.ios6.progress.save", DISPATCH_QUEUE_SERIAL);
    });
    return queue;
}

@implementation PPProgressStore {
    NSMutableDictionary *_entries;
    NSString *_path;
}

+ (instancetype)sharedStore {
    static PPProgressStore *shared = nil;
    @synchronized (self) {
        if (shared == nil) shared = [[PPProgressStore alloc] init];
    }
    return shared;
}

- (NSString *)path {
    if (_path != nil) return _path;
    NSArray *directories = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
    if ([directories count] == 0) return nil;
    NSString *directory = [[directories objectAtIndex:0] stringByAppendingPathComponent:PPProgressPIDKey];
    [[NSFileManager defaultManager] createDirectoryAtPath:directory
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    _path = [[directory stringByAppendingPathComponent:@"PPProgress.plist"] copy];
    return _path;
}

- (id)init {
    self = [super init];
    if (self) {
        NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:[self path]];
        _entries = [disk isKindOfClass:[NSDictionary class]] ? [disk mutableCopy] : [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (NSString *)keyForBvid:(NSString *)bvid cid:(long long)cid {
    if ([bvid length] == 0 || cid <= 0) return nil;
    return [NSString stringWithFormat:@"%@|%lld", bvid, cid];
}

- (NSTimeInterval)resumePositionForBvid:(NSString *)bvid cid:(long long)cid {
    NSString *key = [self keyForBvid:bvid cid:cid];
    if (key == nil) return 0.0;
    NSTimeInterval result = 0.0;
    @synchronized (self) {
        NSDictionary *entry = [_entries objectForKey:key];
        if ([entry isKindOfClass:[NSDictionary class]]) {
            NSTimeInterval position = [[entry objectForKey:@"progress"] doubleValue];
            NSTimeInterval duration = [[entry objectForKey:@"duration"] doubleValue];
            if (position >= 3.0 && (duration <= 0.0 || position < duration - 3.0)) result = position;
        }
    }
    return result;
}

- (BOOL)setPosition:(NSTimeInterval)position
           duration:(NSTimeInterval)duration
              bvid:(NSString *)bvid
                cid:(long long)cid {
    NSString *key = [self keyForBvid:bvid cid:cid];
    if (key == nil) return NO;
    BOOL atEnd = (duration > 0.0 && position >= duration - 3.0);
    NSTimeInterval safePosition = atEnd ? 0.0 : MAX(0.0, position);
    @synchronized (self) {
        NSDictionary *entry = @{
            @"progress": @(safePosition),
            @"duration": @(MAX(0.0, duration)),
            @"updated": @([[NSDate date] timeIntervalSince1970])
        };
        [_entries setObject:entry forKey:key];
        if ([_entries count] > PPProgressMaxEntries) {
            NSArray *keys = [[_entries allKeys] sortedArrayUsingComparator:^NSComparisonResult(id obj1, id obj2) {
                NSDictionary *a = [_entries objectForKey:obj1];
                NSDictionary *b = [_entries objectForKey:obj2];
                double ta = [[a objectForKey:@"updated"] doubleValue];
                double tb = [[b objectForKey:@"updated"] doubleValue];
                if (ta < tb) return NSOrderedAscending;
                if (ta > tb) return NSOrderedDescending;
                return NSOrderedSame;
            }];
            NSUInteger removeCount = [keys count] - PPProgressMaxEntries;
            for (NSUInteger i = 0; i < removeCount; i++) {
                [_entries removeObjectForKey:[keys objectAtIndex:i]];
            }
        }
        [self saveLocked];
    }
    return !atEnd;
}

- (void)removePositionForBvid:(NSString *)bvid cid:(long long)cid {
    NSString *key = [self keyForBvid:bvid cid:cid];
    if (key == nil) return;
    @synchronized (self) {
        [_entries removeObjectForKey:key];
        [self saveLocked];
    }
}

- (void)clearAll {
    @synchronized (self) {
        [_entries removeAllObjects];
        [self saveLocked];
    }
}

- (NSUInteger)entryCount {
    @synchronized (self) {
        return [_entries count];
    }
}

- (void)saveLocked {
    NSString *path = [self path];
    if (path == nil) return;
    NSDictionary *snapshot = [_entries copy];
    // Never write the progress plist on the main thread from a periodic time
    // callback; a slow flash write could otherwise stall playback controls.
    dispatch_async(PPProgressSaveQueue(), ^{
        @autoreleasepool {
            (void)[snapshot writeToFile:path atomically:YES];
        }
    });
}

@end
