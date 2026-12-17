#import <Foundation/Foundation.h>

@interface PPVideoPageInfo : NSObject
@property (nonatomic, assign, readonly) NSInteger pageIndex;
@property (nonatomic, assign, readonly) long long cid;
@property (nonatomic, assign, readonly) long long duration;
@property (nonatomic, copy, readonly) NSString *part;
@end

@interface PPVideoViewInfo : NSObject
@property (nonatomic, assign, readonly) long long aid;
@property (nonatomic, assign, readonly) long long cid;
@property (nonatomic, assign, readonly) NSTimeInterval duration;
@property (nonatomic, assign, readonly) long long pubdate;
@property (nonatomic, assign, readonly) long long ctime;
@property (nonatomic, copy, readonly) NSString *bvid;
@property (nonatomic, copy, readonly) NSString *title;
@property (nonatomic, copy, readonly) NSString *pic;
@property (nonatomic, copy, readonly) NSString *desc;
@property (nonatomic, copy, readonly) NSString *ownerName;
@property (nonatomic, copy, readonly) NSString *ownerFace;
@property (nonatomic, assign, readonly) long long ownerMid;
@property (nonatomic, assign, readonly) long long viewCount;
@property (nonatomic, assign, readonly) long long likeCount;
@property (nonatomic, assign, readonly) long long coinCount;
@property (nonatomic, assign, readonly) long long favoriteCount;
@property (nonatomic, assign, readonly) long long replyCount;
@property (nonatomic, copy, readonly) NSArray *pages;
@end

@interface PPVideoPlayRouteResult : NSObject
@property (nonatomic, copy, readonly) NSString *routeName;
@property (nonatomic, copy, readonly) NSString *endpointPath;
@property (nonatomic, assign, readonly) NSInteger requestedQN;
@property (nonatomic, assign, readonly) NSInteger httpStatus;
@property (nonatomic, assign, readonly) NSInteger apiCode;
@property (nonatomic, copy, readonly) NSString *message;
@property (nonatomic, copy, readonly) NSString *format;
@property (nonatomic, assign, readonly) NSInteger quality;
@property (nonatomic, copy, readonly) NSArray *acceptQualities;
@property (nonatomic, assign, readonly) NSInteger durlCount;
@property (nonatomic, assign, readonly) long long firstSize;
@property (nonatomic, assign, readonly) BOOL isMP4;
@property (nonatomic, copy, readonly) NSArray *candidateURLs;
@property (nonatomic, assign, readonly) NSInteger videoCodecid;
@property (nonatomic, copy, readonly) NSArray *availableCodecs;

- (NSString *)compactSummary;
@end

@interface PPVideoAPI : NSObject

+ (instancetype)sharedAPI;
- (PPVideoViewInfo *)viewInfoForBVID:(NSString *)bvid error:(NSError **)error;
- (NSArray *)probePlayUrlsWithAid:(long long)aid
                              bvid:(NSString *)bvid
                               cid:(long long)cid
                                qn:(NSInteger)qn
                             error:(NSError **)error;
- (NSArray *)relatedVideosForBVID:(NSString *)bvid error:(NSError **)error;
+ (BOOL)isPlayableRoute:(PPVideoPlayRouteResult *)result;
- (PPVideoPlayRouteResult *)playableRouteFromResults:(NSArray *)results
                                      preferredOrder:(NSArray *)routeNames
                                           excluding:(NSSet *)excludedRouteNames;
@end
