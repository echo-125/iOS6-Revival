#import <Foundation/Foundation.h>

@interface RRStation : NSObject <NSCopying>

@property (nonatomic, copy)   NSString *stationUUID;
@property (nonatomic, copy)   NSString *name;
@property (nonatomic, copy)   NSString *streamURL;
@property (nonatomic, copy)   NSString *faviconURL;
@property (nonatomic, copy)   NSString *country;
@property (nonatomic, copy)   NSString *countryCode;
@property (nonatomic, copy)   NSString *language;
@property (nonatomic, copy)   NSString *codec;
@property (nonatomic, assign) NSInteger bitrate;
@property (nonatomic, copy)   NSString *tags;
@property (nonatomic, assign) BOOL hls;
@property (nonatomic, assign) BOOL lastCheckOK;
@property (nonatomic, assign) BOOL isSeed;
@property (nonatomic, copy)   NSString *province;
@property (nonatomic, copy)   NSString *category;
@property (nonatomic, copy)   NSArray  *altURLs;

+ (instancetype)stationWithDictionary:(NSDictionary *)dict;
+ (instancetype)stationWithRadioBrowserJSON:(NSDictionary *)json;
+ (instancetype)stationWithName:(NSString *)name url:(NSString *)url;

- (NSDictionary *)dictionaryRepresentation;
- (NSString *)normalizedURLKey;
- (NSString *)qualitySummary;
- (NSString *)subtitleSummary;

@end
