#import <Foundation/Foundation.h>
@class LNKTask;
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
@property (nonatomic, copy) NSString *liveStartTimeText;   // e.g. "2026-12-18 21:00:00"
@property (nonatomic, assign) long long liveStartTimestamp; // unix seconds, 0 when unknown
@end

// One tag entry from the home tag bar or the "all areas" page
// (area_entrance_v3 list item / getAreaList area_list item).
@interface PPLiveTagItem : NSObject
@property (nonatomic, assign) NSInteger areaId;       // area_v2_id / id
@property (nonatomic, assign) NSInteger parentAreaId; // area_v2_parent_id / parent_id
@property (nonatomic, copy) NSString *title;          // title / name
@property (nonatomic, copy) NSString *pic;            // icon URL (area list page only)
@end

// One parent (big) category from /xlive/app-interface/v2/index/getAreaList.
@interface PPLiveAreaGroup : NSObject
@property (nonatomic, assign) NSInteger parentId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSArray *tags;            // PPLiveTagItem
@end

// One sort tab from second/getList "new_tags".
@interface PPLiveSortTag : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *sortType;
@end

// One page of /xlive/app-interface/v2/second/getList.
@interface PPLiveSecondPage : NSObject
@property (nonatomic, copy) NSArray *rooms;           // PPLiveRoomItem
@property (nonatomic, assign) NSInteger count;
@property (nonatomic, assign) BOOL hasMore;
@property (nonatomic, copy) NSArray *sortTags;        // PPLiveSortTag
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
// Logged-in followed live rooms (/xlive/web-ucenter/user/following).
- (NSArray *)followedLiveRoomsPage:(NSInteger)page hasMore:(BOOL *)hasMore error:(NSError **)error;
// Home tag bar entries. Tries the server's area_entrance_v3 card (feed) and
// falls back to the original app's built-in default tag set when the card is
// absent (anonymous sessions never receive it).
- (NSArray *)defaultTagsWithError:(NSError **)error;
// defaultTags with area ids filled in. The server's area_entrance_v3 entries
// sometimes carry id 0 for both fields, in which case the sub-area name is
// resolved through the cached getAreaList map.
- (NSArray *)resolvedDefaultTagsWithError:(NSError **)error;
// All big categories with their sub tags (/xlive/app-interface/v2/index/getAreaList).
- (NSArray *)areaGroupsWithError:(NSError **)error;
// Sub-areas of one big category (/room/v1/Area/getList?parent_id=).
- (NSArray *)tagsForParentArea:(NSInteger)parentAreaId error:(NSError **)error;
// One page of a category live list (/xlive/app-interface/v2/second/getList).
- (PPLiveSecondPage *)secondPageForParentArea:(NSInteger)parentAreaId
                                          area:(NSInteger)areaId
                                      sortType:(NSString *)sortType
                                          page:(NSInteger)page
                                         error:(NSError **)error;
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
// v1.4.1 (review P1-01): same call, routed to the dedicated live LNKClient when
// available (falls back to the shared media client when the A/B marker exists).
- (NSData *)fetchDataForURL:(NSString *)url
                    headers:(NSDictionary *)headers
                    timeout:(NSTimeInterval)timeout
                   response:(LNKResponse **)outResponse
                      error:(NSError **)error
            usingLiveClient:(BOOL)useLiveClient;
// Async variant returning an LNKTask so concurrent CDN probes can cancel losers.
- (LNKTask *)fetchDataAsyncForURL:(NSString *)url
                          headers:(NSDictionary *)headers
                          timeout:(NSTimeInterval)timeout
                  usingLiveClient:(BOOL)useLiveClient
                       completion:(void (^)(NSData *data, LNKResponse *response, NSError *error))completion;

// Media-client stream (segment pass-through for the live proxy).
- (LNKMediaStream *)mediaStreamForURL:(NSString *)url
                              headers:(NSDictionary *)headers
                              timeout:(NSTimeInterval)timeout
                       connectTimeout:(NSTimeInterval)connectTimeout
                          bufferBytes:(NSUInteger)bufferBytes
                           onResponse:(void (^)(LNKMediaResponse *response))onResponse
                               onData:(void (^)(NSData *chunk))onData
                           onComplete:(void (^)(NSError *error))onComplete
                      usingLiveClient:(BOOL)useLiveClient;
- (LNKMediaStream *)mediaStreamForURL:(NSString *)url
                              headers:(NSDictionary *)headers
                              timeout:(NSTimeInterval)timeout
                       connectTimeout:(NSTimeInterval)connectTimeout
                          bufferBytes:(NSUInteger)bufferBytes
                           onResponse:(void (^)(LNKMediaResponse *response))onResponse
                               onData:(void (^)(NSData *chunk))onData
                           onComplete:(void (^)(NSError *error))onComplete;
@end
