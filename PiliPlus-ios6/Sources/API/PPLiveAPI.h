#import <Foundation/Foundation.h>
@class LNKResponse;
@class LNKMediaResponse;
@class LNKMediaStream;

// Read-only live list item (v1.3.2 live PoC).
@interface PPLiveRoomItem : NSObject
@property (nonatomic, assign) long long roomId;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *uname;
@property (nonatomic, copy) NSString *cover;
@property (nonatomic, copy) NSString *face;
@property (nonatomic, copy) NSString *areaName;
@property (nonatomic, copy) NSString *parentAreaName;
@property (nonatomic, copy) NSString *link;
@property (nonatomic, assign) long long online;
@property (nonatomic, assign) NSInteger areaId;
@property (nonatomic, assign) NSInteger parentAreaId;
@property (nonatomic, assign) NSInteger currentQN;
@property (nonatomic, assign) NSInteger liveStatus;
@property (nonatomic, copy) NSArray *acceptQuality;
@end

// One codec entry from playurl_info.playurl.stream[].format[].codec[].
@interface PPLiveStreamEndpoint : NSObject
@property (nonatomic, copy) NSString *protocolName; // http_stream / http_hls
@property (nonatomic, copy) NSString *formatName;   // flv / ts / fmp4
@property (nonatomic, copy) NSString *codecName;    // avc / hevc
@property (nonatomic, assign) NSInteger currentQN;
@property (nonatomic, copy) NSArray *acceptQN;      // NSNumber
@property (nonatomic, copy) NSArray *urls;          // full URL strings, CDN order
@end

@interface PPLivePlayInfo : NSObject
@property (nonatomic, assign) NSInteger apiCode;
@property (nonatomic, assign) NSInteger httpStatus;
@property (nonatomic, assign) NSInteger liveStatus;
@property (nonatomic, assign) NSInteger requestedQN;
@property (nonatomic, assign) long long roomId;
@property (nonatomic, copy) NSString *message;
@property (nonatomic, copy) NSString *platform;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *uname;
@property (nonatomic, copy) NSString *areaName;
@property (nonatomic, copy) NSString *parentAreaName;
@property (nonatomic, assign) long long online;
@property (nonatomic, strong) NSArray *streams; // PPLiveStreamEndpoint
- (PPLiveStreamEndpoint *)endpointWithProtocol:(NSString *)protocolName format:(NSString *)formatName codec:(NSString *)codecName;
- (NSArray *)availableQNForProtocol:(NSString *)protocolName format:(NSString *)formatName codec:(NSString *)codecName;
@end

@interface PPLiveAPI : NSObject
+ (instancetype)sharedAPI;

// Real live feed (app-signed /xlive/app-interface/v2/index/feed, fallback
// room/v1/room/get_user_recommend). Read-only, anonymous or active account.
- (NSArray *)liveFeedPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
// Minimal read-only room metadata (H5 info: title, uname, face, area, cover, live status).
- (PPLiveRoomItem *)roomMetadataForRoomId:(long long)roomId error:(NSError **)error;
// Round-robin across distinct parent areas first, then fill from the rest.
- (NSArray *)selectDiverseRooms:(NSArray *)rooms count:(NSInteger)count;

// Raw getRoomPlayInfo (no WBI required today; params mirror the original app).
- (PPLivePlayInfo *)playInfoForRoom:(long long)roomId
                           platform:(NSString *)platform
                                 qn:(NSInteger)qn
                              error:(NSError **)error;

// Small raw fetch via the control client (playlists). Returns the LNKResponse
// so callers can see statusCode / finalURL (redirect detection) / headers.
- (NSData *)fetchDataForURL:(NSString *)url
                    headers:(NSDictionary *)headers
                    timeout:(NSTimeInterval)timeout
                   response:(LNKResponse **)outResponse
                      error:(NSError **)error;

// Media-client stream (segment pass-through for the live proxy).
- (LNKMediaStream *)mediaStreamForURL:(NSString *)url
                              headers:(NSDictionary *)headers
                              timeout:(NSTimeInterval)timeout
                       connectTimeout:(NSTimeInterval)connectTimeout
                          bufferBytes:(NSUInteger)bufferBytes
                           onResponse:(void (^)(LNKMediaResponse *response))onResponse
                               onData:(void (^)(NSData *chunk))onData
                           onComplete:(void (^)(NSError *error))onComplete;
@end
