#import <Foundation/Foundation.h>

@interface KMPlaylist : NSObject

@property (nonatomic, copy) NSString *playlistId;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, assign) NSInteger trackCount;
@property (nonatomic, copy) NSString *coverPath;
@property (nonatomic, copy) NSString *creatorName;
@property (nonatomic, assign) NSInteger specialType;

+ (instancetype)playlistWithDictionary:(NSDictionary *)dictionary;
- (NSDictionary *)dictionaryRepresentation;
+ (instancetype)playlistWithUpstreamDictionary:(NSDictionary *)dictionary;

- (BOOL)isDaily;
- (BOOL)isLikedSongsList;

@end
