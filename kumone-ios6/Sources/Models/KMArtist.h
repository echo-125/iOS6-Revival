#import <Foundation/Foundation.h>

@interface KMArtist : NSObject

@property (nonatomic, assign) long long artistId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, assign) NSInteger albumSize;
@property (nonatomic, assign) NSInteger musicSize;

+ (instancetype)artistWithUpstreamDictionary:(NSDictionary *)dictionary;

@end
