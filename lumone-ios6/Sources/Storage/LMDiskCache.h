#import <Foundation/Foundation.h>

// A tiny TTL disk cache: one JSON file per key under Library/Caches/lumone/<name>/.
// Each file carries schema_version + saved_at; reads past TTL or with a different
// schema return nil. Writes are atomic. `uidTag` partitions entries per account.
@interface LMDiskCache : NSObject

- (instancetype)initWithName:(NSString *)name ttl:(NSTimeInterval)ttl;

@property (nonatomic, copy) NSString *uidTag; // e.g. the logged-in uid
@property (nonatomic, readonly, copy) NSString *directory;
@property (nonatomic, readonly) NSTimeInterval ttl;

// Returns the cached payload (any JSON-able object), or nil on miss/expiry.
- (id)objectForKey:(NSString *)key;
- (void)setObject:(id)object forKey:(NSString *)key;
- (void)removeObjectForKey:(NSString *)key;
- (void)clear;

@end
