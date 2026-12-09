#import <Foundation/Foundation.h>

@interface KMTrack : NSObject

@property (nonatomic, assign) long long trackId;
@property (nonatomic, copy) NSString *trackIdString;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *artist;
@property (nonatomic, copy) NSString *album;
@property (nonatomic, assign) NSInteger durationMs;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, copy) NSString *coverLargePath;
@property (nonatomic, assign) BOOL isCloud;
@property (nonatomic, assign) BOOL noCopyright;

// Local iPod library track metadata (zero UIImage retained).
@property (nonatomic, assign) BOOL isLocal;
@property (nonatomic, strong) NSURL *localAssetURL;
@property (nonatomic, strong) NSNumber *localPersistentID;

- (BOOL)hasValidIdentifier;

// Flattened dictionary (used by last_queue.json persistence).
+ (instancetype)trackWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryRepresentation;

// Upstream NetEase dictionary (handles v3 ar/al/dt, legacy artists/album/duration,
// and cloud /v1/cloud/get items).
+ (instancetype)trackWithUpstreamDictionary:(NSDictionary *)dictionary;

@end
