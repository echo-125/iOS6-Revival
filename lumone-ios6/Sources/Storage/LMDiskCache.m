#import "LMDiskCache.h"
#import "LMStoragePaths.h"
#import "LMCrypto.h"
#import "LMDiagnostics.h"

static const NSInteger kLMDiskCacheSchemaVersion = 1;

@interface LMDiskCache ()
@property (nonatomic, copy) NSString *directory;
@property (nonatomic, assign) NSTimeInterval ttl;
@end

@implementation LMDiskCache

- (instancetype)initWithName:(NSString *)name ttl:(NSTimeInterval)ttl {
	self = [super init];
	if (self) {
		_ttl = ttl;
		_uidTag = @"";
		NSString *base = [[LMStoragePaths shared] cachesDirectory];
		_directory = [[base stringByAppendingPathComponent:(name ?: @"cache")] copy];
		[[NSFileManager defaultManager] createDirectoryAtPath:_directory
								  withIntermediateDirectories:YES
												   attributes:nil
														error:NULL];
	}
	return self;
}

- (NSString *)filePathForKey:(NSString *)key {
	NSString *seed = [NSString stringWithFormat:@"%@|%@", self.uidTag ?: @"", key ?: @""];
	NSString *name = [LMCrypto md5HexOfString:seed];
	return [self.directory stringByAppendingPathComponent:[name stringByAppendingString:@".json"]];
}

- (id)objectForKey:(NSString *)key {
	NSString *path = [self filePathForKey:key];
	NSData *data = [NSData dataWithContentsOfFile:path];
	if (data == nil) {
		return nil;
	}
	id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
	if (![parsed isKindOfClass:[NSDictionary class]]) {
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		return nil;
	}
	NSDictionary *envelope = (NSDictionary *)parsed;
	NSInteger schema = [[envelope objectForKey:@"schema_version"] integerValue];
	NSTimeInterval savedAt = [[envelope objectForKey:@"saved_at"] doubleValue];
	if (schema != kLMDiskCacheSchemaVersion) {
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		return nil;
	}
	if (self.ttl > 0 && ([[NSDate date] timeIntervalSince1970] - savedAt) > self.ttl) {
		[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
		return nil;
	}
	return [envelope objectForKey:@"payload"];
}

- (void)setObject:(id)object forKey:(NSString *)key {
	if (object == nil || [key length] == 0) {
		return;
	}
	NSDictionary *envelope = @{
		@"schema_version": @(kLMDiskCacheSchemaVersion),
		@"saved_at": @([[NSDate date] timeIntervalSince1970]),
		@"payload": object,
	};
	NSError *error = nil;
	NSData *data = [NSJSONSerialization dataWithJSONObject:envelope options:0 error:&error];
	if (data == nil) {
		[[LMDiagnostics shared] log:@"cache: encode failed (%@)", error];
		return;
	}
	if (![data writeToFile:[self filePathForKey:key] atomically:YES]) {
		[[LMDiagnostics shared] log:@"cache: write failed"];
	}
}

- (void)removeObjectForKey:(NSString *)key {
	[[NSFileManager defaultManager] removeItemAtPath:[self filePathForKey:key] error:NULL];
}

- (void)clear {
	[[NSFileManager defaultManager] removeItemAtPath:self.directory error:NULL];
	[[NSFileManager defaultManager] createDirectoryAtPath:self.directory
							  withIntermediateDirectories:YES attributes:nil error:NULL];
}

@end
