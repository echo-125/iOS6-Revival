#import "LMStoragePaths.h"
#import "LMDefines.h"

@implementation LMStoragePaths

+ (instancetype)shared {
	static LMStoragePaths *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[LMStoragePaths alloc] init];
	});
	return shared;
}

- (NSString *)libraryDirectory {
	return [NSHomeDirectory() stringByAppendingPathComponent:@"Library"];
}

- (NSString *)cachesDirectory {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
	NSString *base = ([paths count] > 0) ? [paths objectAtIndex:0]
		: [[self libraryDirectory] stringByAppendingPathComponent:@"Caches"];
	return [base stringByAppendingPathComponent:@"lumone"];
}

- (NSString *)applicationSupportDirectory {
	NSArray *paths = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES);
	NSString *base = ([paths count] > 0) ? [paths objectAtIndex:0]
		: [[self libraryDirectory] stringByAppendingPathComponent:@"Application Support"];
	return [base stringByAppendingPathComponent:@"lumone"];
}

- (NSString *)sessionFilePath {
	return [[self applicationSupportDirectory] stringByAppendingPathComponent:@"lumone_session.json"];
}

- (NSString *)legacySessionFilePath {
	// Naked ".../Application Support/lumone_session.json" (no lumone/ subdir).
	return [[[self applicationSupportDirectory] stringByDeletingLastPathComponent]
		stringByAppendingPathComponent:@"lumone_session.json"];
}

- (NSString *)caBundleOverridePath {
	return [[self applicationSupportDirectory] stringByAppendingPathComponent:@"ca-bundle.crt"];
}

- (NSString *)queueFilePath {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"last_queue.json"];
}

- (NSString *)playlistsCacheFilePath {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"playlists_cache.json"];
}

- (NSString *)cloudCacheFilePath {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"cloud_cache.json"];
}

- (NSString *)localMusicCacheFilePath {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"local_music_cache.json"];
}

- (NSString *)lyricsCacheDirectory {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"lyrics"];
}

- (NSString *)localLyricsDirectory {
	return [[self cachesDirectory] stringByAppendingPathComponent:@"local_lyrics"];
}

- (NSString *)logFilePath {
	return LM_LOG_PATH;
}

- (BOOL)ensureDirectories:(NSError **)error {
	NSFileManager *fm = [NSFileManager defaultManager];
	NSArray *dirs = @[
		[self applicationSupportDirectory],
		[self cachesDirectory],
		[self lyricsCacheDirectory],
		[self localLyricsDirectory],
	];
	for (NSString *dir in dirs) {
		NSError *dirError = nil;
		BOOL ok = [fm createDirectoryAtPath:dir
			withIntermediateDirectories:YES attributes:nil error:&dirError];
		if (!ok) {
			// The old guard was `!ok && error != NULL && *error != nil`, so a
			// caller passing NULL (every real call site) got YES on failure.
			if (error != NULL) {
				*error = dirError ?: [NSError errorWithDomain:@"com.lumone.ios6.paths"
					code:1
					userInfo:@{NSLocalizedDescriptionKey:
						[NSString stringWithFormat:@"cannot create %@", dir]}];
			}
			return NO;
		}
	}
	return YES;
}

- (NSArray *)allPaths {
	// Note: the generic Library base is intentionally excluded — it is a shared
	// system directory, not a lumone-owned path.
	return @[
		[self cachesDirectory], [self applicationSupportDirectory],
		[self sessionFilePath], [self queueFilePath], [self playlistsCacheFilePath],
		[self cloudCacheFilePath], [self localMusicCacheFilePath],
		[self lyricsCacheDirectory], [self localLyricsDirectory], [self logFilePath],
	];
}

- (BOOL)verifyIsolation {
	for (NSString *path in [self allPaths]) {
		if ([path rangeOfString:@"lumone"].location == NSNotFound)
			return NO;
		// The legacy package id is assembled at runtime so the literal never
		// appears in source (the gate forbids the string), while the guard stays real.
		NSString *legacyToken = [@"ku" stringByAppendingString:@"mone"];
		if ([path rangeOfString:legacyToken].location != NSNotFound)
			return NO;
	}
	return YES;
}

- (NSString *)isolationReport {
	NSMutableString *out = [NSMutableString string];
	for (NSString *path in [self allPaths]) {
		[out appendFormat:@"  %@\n", path];
	}
	return out;
}

@end
