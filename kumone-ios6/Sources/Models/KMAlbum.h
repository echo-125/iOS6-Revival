#import <Foundation/Foundation.h>

@interface KMAlbum : NSObject

@property (nonatomic, assign) long long albumId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *artistName;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, assign) NSInteger trackCount;
@property (nonatomic, copy) NSString *publishYear;

+ (instancetype)albumWithUpstreamDictionary:(NSDictionary *)dictionary;

@end
