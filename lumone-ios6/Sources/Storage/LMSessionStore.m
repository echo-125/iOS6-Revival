#import "LMSessionStore.h"
#import "LMCrypto.h"
#import "LMDiagnostics.h"
#import "LMStoragePaths.h"
#include <fcntl.h>
#include <unistd.h>
#include <errno.h>

static const NSInteger kLMSessionSchemaVersion = 1;

NSString *const kLMSessionDidExpireNotification = @"LMSessionDidExpireNotification";

static NSError *LMSessionError(NSString *message) {
	return [NSError errorWithDomain:@"com.lumone.ios6.session"
							   code:1
						   userInfo:@{NSLocalizedDescriptionKey: (message ?: @"session error")}];
}

@interface LMSessionStore ()
@property (nonatomic, strong) dispatch_queue_t lockQueue;
@property (nonatomic, strong) NSMutableDictionary *cookies;
@property (nonatomic, copy) NSString *deviceId;
@property (nonatomic, strong) NSMutableDictionary *profile;
@property (nonatomic, copy) NSString *filePath;
@property (nonatomic, assign) BOOL sessionExpired;
@property (nonatomic, assign) CFAbsoluteTime lastExpireNotifyAt;
@property (nonatomic, assign) NSInteger schemaVersion;
@end

@implementation LMSessionStore

+ (instancetype)shared {
	static LMSessionStore *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[LMSessionStore alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_lockQueue = dispatch_queue_create("com.lumone.ios6.session", NULL);
		_cookies = [NSMutableDictionary dictionary];
		_profile = [NSMutableDictionary dictionary];
		// Single source of truth: LMStoragePaths owns every path. Never build one here.
		_filePath = [[LMStoragePaths shared] sessionFilePath];
		[[NSFileManager defaultManager] createDirectoryAtPath:[_filePath stringByDeletingLastPathComponent]
							  withIntermediateDirectories:YES
											   attributes:nil
													error:NULL];
		[self loadLocked];
		if (_schemaVersion != kLMSessionSchemaVersion) {
			_schemaVersion = kLMSessionSchemaVersion;
			[self saveLocked];
		}
	}
	return self;
}

- (NSString *)sessionFilePath {
	return self.filePath;
}

- (void)reloadFromDisk {
	dispatch_sync(self.lockQueue, ^{
		[self loadLocked];
	});
}

- (void)loadLocked {
	NSData *data = [NSData dataWithContentsOfFile:self.filePath];
	if (data != nil) {
		id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
		if ([parsed isKindOfClass:[NSDictionary class]]) {
			id rawCookies = [parsed objectForKey:@"cookies"];
			if ([rawCookies isKindOfClass:[NSDictionary class]]) {
				[self.cookies removeAllObjects];
				for (id key in rawCookies) {
					id val = [rawCookies objectForKey:key];
					if ([key isKindOfClass:[NSString class]] && [val isKindOfClass:[NSString class]]) {
						if ([(NSString *)val length] > 0) {
							[self.cookies setObject:val forKey:key];
						}
					}
				}
			}
			id rawDevice = [parsed objectForKey:@"device_id"];
			if ([rawDevice isKindOfClass:[NSString class]] && [(NSString *)rawDevice length] == 52) {
				self.deviceId = rawDevice;
			}
			id rawProfile = [parsed objectForKey:@"profile"];
			if ([rawProfile isKindOfClass:[NSDictionary class]]) {
				[self.profile setDictionary:rawProfile];
			}
			id rawSchema = [parsed objectForKey:@"schema_version"];
			if ([rawSchema isKindOfClass:[NSNumber class]]) {
				_schemaVersion = [(NSNumber *)rawSchema integerValue];
			}
		}
	}
	if ([self.deviceId length] != 52) {
		self.deviceId = [LMCrypto newDeviceId];
		[self saveLocked];
	}
}

- (void)saveLocked {
	NSDictionary *payload = @{
		@"schema_version": @(kLMSessionSchemaVersion),
		@"cookies": [self.cookies copy],
		@"device_id": self.deviceId ?: @"",
		@"profile": [self.profile copy],
	};
	NSError *error = nil;
	NSData *data = [NSJSONSerialization dataWithJSONObject:payload
												   options:NSJSONWritingPrettyPrinted
													 error:&error];
	if (data == nil) {
		[[LMDiagnostics shared] log:@"session: encode failed: %@", error];
		return;
	}
	// writeToFile:atomically: creates a temp file with default (world-readable)
	// permissions and the rename keeps them, so the session cookie jar was
	// readable by any process on the device. Write a 0600 temp file explicitly
	// and rename it into place: atomic *and* private.
	NSString *path = self.filePath;
	NSString *parent = [path stringByDeletingLastPathComponent];
	NSFileManager *fm = [NSFileManager defaultManager];
	[fm createDirectoryAtPath:parent withIntermediateDirectories:YES
					attributes:@{NSFilePosixPermissions: @0700} error:NULL];
	[fm setAttributes:@{NSFilePosixPermissions: @0700} ofItemAtPath:parent error:NULL];

	NSString *tmpPath = [path stringByAppendingString:@".tmp"];
	int fd = open([tmpPath fileSystemRepresentation], O_WRONLY | O_CREAT | O_TRUNC, 0600);
	if (fd < 0) {
		[[LMDiagnostics shared] log:@"session: open failed (%d) at %@", errno, tmpPath];
		return;
	}
	const uint8_t *bytes = (const uint8_t *)[data bytes];
	size_t remaining = (size_t)[data length];
	BOOL writeOK = YES;
	while (remaining > 0) {
		ssize_t written = write(fd, bytes, remaining);
		if (written <= 0) {
			if (errno == EINTR) continue;
			writeOK = NO;
			break;
		}
		bytes += written;
		remaining -= (size_t)written;
	}
	// fsync before the rename so a power loss cannot leave an empty session file.
	if (writeOK) fsync(fd);
	close(fd);
	if (!writeOK) {
		unlink([tmpPath fileSystemRepresentation]);
		[[LMDiagnostics shared] log:@"session: write failed at %@", path];
		return;
	}
	if (rename([tmpPath fileSystemRepresentation], [path fileSystemRepresentation]) != 0) {
		unlink([tmpPath fileSystemRepresentation]);
		[[LMDiagnostics shared] log:@"session: rename failed (%d) at %@", errno, path];
		return;
	}
	_schemaVersion = kLMSessionSchemaVersion;
}

#pragma mark - Legacy session migration

- (NSString *)legacySessionFilePath {
	return [[LMStoragePaths shared] legacySessionFilePath];
}

- (BOOL)hasLegacySession {
	return [[NSFileManager defaultManager] fileExistsAtPath:[self legacySessionFilePath]];
}

- (BOOL)archiveLegacySessionWithoutImporting:(NSError **)error {
	NSString *legacy = [self legacySessionFilePath];
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:legacy]) {
		return YES;
	}
	NSString *backup = [legacy stringByAppendingString:@".legacy.bak"];
	[fm removeItemAtPath:backup error:NULL];
	if (![fm moveItemAtPath:legacy toPath:backup error:error]) {
		[[LMDiagnostics shared] log:@"session: legacy archive failed"];
		return NO;
	}
	[[LMDiagnostics shared] log:@"session: legacy archived without import -> %@", backup];
	return YES;
}

- (BOOL)migrateLegacySession:(NSError **)error {
	NSString *legacy = [self legacySessionFilePath];
	NSFileManager *fm = [NSFileManager defaultManager];
	if (![fm fileExistsAtPath:legacy]) {
		return YES;
	}
	NSData *data = [NSData dataWithContentsOfFile:legacy options:0 error:error];
	if (data == nil) {
		return NO;
	}
	id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:error];
	if (![parsed isKindOfClass:[NSDictionary class]]) {
		if (error != NULL && *error == nil) {
			*error = LMSessionError(@"legacy session is not a JSON object");
		}
		return NO;
	}
	NSDictionary *dict = (NSDictionary *)parsed;
	__block NSInteger imported = 0;
	dispatch_sync(self.lockQueue, ^{
		id rawCookies = [dict objectForKey:@"cookies"];
		if ([rawCookies isKindOfClass:[NSDictionary class]]) {
			for (id key in rawCookies) {
				id val = [rawCookies objectForKey:key];
				if (![key isKindOfClass:[NSString class]] || ![val isKindOfClass:[NSString class]]) {
					continue;
				}
				if ([(NSString *)val length] == 0) {
					continue;
				}
				if ([self.cookies objectForKey:key] == nil) {
					[self.cookies setObject:val forKey:key];
					imported++;
				}
			}
		}
		id dev = [dict objectForKey:@"device_id"];
		if ([dev isKindOfClass:[NSString class]] && [(NSString *)dev length] == 52 &&
			[self.deviceId length] != 52) {
			self.deviceId = dev;
		}
		id prof = [dict objectForKey:@"profile"];
		if ([prof isKindOfClass:[NSDictionary class]] && [self.profile count] == 0) {
			[self.profile setDictionary:prof];
		}
		[self saveLocked];
	});
	NSString *backup = [legacy stringByAppendingString:@".legacy.bak"];
	[fm removeItemAtPath:backup error:NULL];
	BOOL moved = [fm moveItemAtPath:legacy toPath:backup error:error];
	[[LMDiagnostics shared] log:@"session: legacy migrated (imported=%ld moved=%d)",
		(long)imported, moved];
	return moved;
}

- (NSDictionary *)temporarilyReplaceCookies:(NSDictionary *)replacement {
	__block NSDictionary *previous = nil;
	dispatch_sync(self.lockQueue, ^{
		previous = [self.cookies copy];
		[self.cookies removeAllObjects];
		if ([replacement isKindOfClass:[NSDictionary class]]) {
			for (id key in replacement) {
				id val = [replacement objectForKey:key];
				if ([key isKindOfClass:[NSString class]] && [val isKindOfClass:[NSString class]] &&
					[(NSString *)val length] > 0) {
					[self.cookies setObject:val forKey:key];
				}
			}
		}
	});
	return previous ?: @{};
}

- (void)restoreCookiesSnapshot:(NSDictionary *)snapshot {
	dispatch_sync(self.lockQueue, ^{
		[self.cookies removeAllObjects];
		if ([snapshot isKindOfClass:[NSDictionary class]]) {
			[self.cookies setDictionary:snapshot];
		}
	});
}

- (void)purgeTestCookies {
	dispatch_sync(self.lockQueue, ^{
		NSMutableArray *victims = [NSMutableArray array];
		for (id key in [self.cookies allKeys]) {
			if ([key isKindOfClass:[NSString class]] && [(NSString *)key hasPrefix:@"lumone_"]) {
				[victims addObject:key];
			}
		}
		if ([victims count] > 0) {
			[self.cookies removeObjectsForKeys:victims];
			[self saveLocked];
		}
	});
}

#pragma mark - Cookies / profile

- (BOOL)loggedIn {
	__block BOOL result = NO;
	dispatch_sync(self.lockQueue, ^{
		NSString *musicU = [self.cookies objectForKey:@"MUSIC_U"];
		result = ([musicU isKindOfClass:[NSString class]] && [musicU length] > 0);
	});
	return result;
}

- (NSString *)uid {
	__block NSString *result = @"";
	dispatch_sync(self.lockQueue, ^{
		id raw = [self.profile objectForKey:@"userId"];
		if ([raw isKindOfClass:[NSNumber class]]) {
			result = [(NSNumber *)raw stringValue];
		} else if ([raw isKindOfClass:[NSString class]]) {
			result = raw;
		}
	});
	return result ?: @"";
}

- (NSString *)nickname {
	__block NSString *result = @"";
	dispatch_sync(self.lockQueue, ^{
		id raw = [self.profile objectForKey:@"nickname"];
		if ([raw isKindOfClass:[NSString class]]) {
			result = raw;
		}
	});
	return result ?: @"";
}

- (NSString *)avatarUrl {
	__block NSString *result = @"";
	dispatch_sync(self.lockQueue, ^{
		id raw = [self.profile objectForKey:@"avatarUrl"];
		if ([raw isKindOfClass:[NSString class]]) {
			result = raw;
		}
	});
	return result ?: @"";
}

- (NSDictionary *)cookiesSnapshot {
	__block NSDictionary *copy = nil;
	dispatch_sync(self.lockQueue, ^{
		copy = [self.cookies copy];
	});
	return copy ?: @{};
}

- (NSString *)cookieHeaderWithExtra:(NSDictionary *)extra {
	__block NSMutableDictionary *merged = nil;
	dispatch_sync(self.lockQueue, ^{
		merged = [self.cookies mutableCopy];
	});
	for (id key in extra) {
		if (![key isKindOfClass:[NSString class]]) {
			continue;
		}
		if ([merged objectForKey:key] == nil) {
			id val = [extra objectForKey:key];
			if ([val isKindOfClass:[NSString class]]) {
				[merged setObject:val forKey:key];
			}
		}
	}
	NSMutableArray *pairs = [NSMutableArray arrayWithCapacity:[merged count]];
	for (NSString *key in [[merged allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
		[pairs addObject:[NSString stringWithFormat:@"%@=%@", key, [merged objectForKey:key]]];
	}
	return [pairs componentsJoinedByString:@"; "];
}

- (void)absorbSetCookieHeadersFromResponse:(NSHTTPURLResponse *)response forURL:(NSURL *)url {
	if (response == nil || url == nil) {
		return;
	}
	NSDictionary *fields = [response allHeaderFields];
	if ([fields count] == 0) {
		return;
	}
	NSArray *parsed = [NSHTTPCookie cookiesWithResponseHeaderFields:fields forURL:url];
	if ([parsed count] == 0) {
		return;
	}
	NSMutableDictionary *incoming = [NSMutableDictionary dictionary];
	for (NSHTTPCookie *cookie in parsed) {
		NSString *name = [cookie name];
		NSString *val = [cookie value];
		if ([name length] > 0 && [val length] > 0 && ![val isEqualToString:@"\"\""]) {
			[incoming setObject:val forKey:name];
		}
	}
	if ([incoming count] > 0) {
		[self ingestCookies:incoming];
	}
}

- (void)absorbSetCookieValues:(NSArray *)values forURL:(NSURL *)url {
	(void)url;
	if ([values count] == 0) {
		return;
	}
	NSMutableDictionary *incoming = [NSMutableDictionary dictionary];
	for (id raw in values) {
		if (![raw isKindOfClass:[NSString class]]) {
			continue;
		}
		NSString *pair = [[(NSString *)raw componentsSeparatedByString:@";"] objectAtIndex:0];
		NSRange eq = [pair rangeOfString:@"="];
		if (eq.location == NSNotFound) {
			continue;
		}
		NSString *name = [[pair substringToIndex:eq.location]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		NSString *val = [[pair substringFromIndex:eq.location + 1]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([name length] > 0 && [val length] > 0 && ![val isEqualToString:@"\"\""]) {
			[incoming setObject:val forKey:name];
		}
	}
	if ([incoming count] > 0) {
		[self ingestCookies:incoming];
	}
}

- (void)ingestCookies:(NSDictionary *)cookies {
	if ([cookies count] == 0) {
		return;
	}
	__block BOOL hasMusicU = NO;
	dispatch_sync(self.lockQueue, ^{
		BOOL changed = NO;
		for (id key in cookies) {
			id val = [cookies objectForKey:key];
			if (![key isKindOfClass:[NSString class]] || ![val isKindOfClass:[NSString class]]) {
				continue;
			}
			NSString *trimmed = [(NSString *)val stringByTrimmingCharactersInSet:
				[NSCharacterSet whitespaceAndNewlineCharacterSet]];
			if ([trimmed length] == 0 || [trimmed isEqualToString:@"\"\""]) {
				continue;
			}
			if ([(NSString *)key isEqualToString:@"MUSIC_U"]) {
				hasMusicU = YES;
			}
			if (![[self.cookies objectForKey:key] isEqualToString:trimmed]) {
				[self.cookies setObject:trimmed forKey:key];
				changed = YES;
			}
		}
		if (changed) {
			[self saveLocked];
		}
	});
	if (hasMusicU) {
		[self clearSessionExpired];
	}
}

- (void)setProfileDictionary:(NSDictionary *)profile {
	dispatch_sync(self.lockQueue, ^{
		[self.profile removeAllObjects];
		if ([profile isKindOfClass:[NSDictionary class]]) {
			id uid = [profile objectForKey:@"userId"];
			if (uid != nil && uid != [NSNull null]) {
				[self.profile setObject:uid forKey:@"userId"];
			}
			id nick = [profile objectForKey:@"nickname"];
			if ([nick isKindOfClass:[NSString class]]) {
				[self.profile setObject:nick forKey:@"nickname"];
			}
			id avatar = [profile objectForKey:@"avatarUrl"];
			if ([avatar isKindOfClass:[NSString class]]) {
				[self.profile setObject:avatar forKey:@"avatarUrl"];
			}
		}
		[self saveLocked];
	});
}

- (void)markSessionExpired {
	__block BOOL shouldNotify = NO;
	dispatch_sync(self.lockQueue, ^{
		NSString *musicU = [self.cookies objectForKey:@"MUSIC_U"];
		if (![musicU isKindOfClass:[NSString class]] || [musicU length] == 0) {
			return;
		}
		CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
		BOOL firstExpire = !_sessionExpired;
		_sessionExpired = YES;
		if (firstExpire || self.lastExpireNotifyAt <= 0.0 || (now - self.lastExpireNotifyAt) >= 3.0) {
			self.lastExpireNotifyAt = now;
			shouldNotify = YES;
		}
	});
	if (shouldNotify) {
		[[LMDiagnostics shared] log:@"session: marked expired (HTTP/biz 301)"];
		dispatch_async(dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter] postNotificationName:kLMSessionDidExpireNotification
																object:self];
		});
	}
}

- (void)clearSessionExpired {
	__block BOOL cleared = NO;
	dispatch_sync(self.lockQueue, ^{
		if (_sessionExpired) {
			_sessionExpired = NO;
			cleared = YES;
		}
	});
	if (cleared) {
		dispatch_async(dispatch_get_main_queue(), ^{
			[[NSNotificationCenter defaultCenter] postNotificationName:kLMSessionDidExpireNotification
																object:self];
		});
	}
}

- (void)clearAuthentication {
	dispatch_sync(self.lockQueue, ^{
		[self.cookies removeAllObjects];
		[self.profile removeAllObjects];
		_sessionExpired = NO;
		self.lastExpireNotifyAt = 0.0;
		[self saveLocked];
	});
}

- (void)invalidate {
	[self clearAuthentication];
}

@end
