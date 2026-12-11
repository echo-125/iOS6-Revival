#import <Foundation/Foundation.h>

// A provider-agnostic song. Identity is (provider, providerTrackID); `globalKey`
// is the single key used by the queue, caches and lyrics across platforms.
@interface LMTrack : NSObject

@property (nonatomic, copy)   NSString *provider;        // @"netease", @"local", ...
@property (nonatomic, copy)   NSString *providerTrackID; // platform-local id

@property (nonatomic, assign) long long trackId;         // legacy convenience (NetEase)
@property (nonatomic, copy)   NSString *trackIdString;
@property (nonatomic, copy)   NSString *name;
@property (nonatomic, copy)   NSString *artist;
@property (nonatomic, copy)   NSString *album;
@property (nonatomic, assign) NSInteger durationMs;
@property (nonatomic, copy)   NSString *coverPath;
@property (nonatomic, copy)   NSString *coverLargePath;
@property (nonatomic, assign) BOOL isCloud;
@property (nonatomic, assign) BOOL noCopyright;

@property (nonatomic, assign) BOOL isLocal;
@property (nonatomic, strong) NSURL *localAssetURL;
@property (nonatomic, strong) NSNumber *localPersistentID;

- (NSString *)globalKey;
- (BOOL)hasValidIdentifier;

+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary;
// Parses a NetEase upstream song object (ar/al/dt/… or cloud simpleSong shape).
+ (instancetype)trackWithUpstreamDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryRepresentation;

@end
