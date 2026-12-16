#import <Foundation/Foundation.h>

// Local-only resume positions (F068). Keeps at most 200 (bvid, cid) entries.
@interface PPProgressStore : NSObject

+ (instancetype)sharedStore;

- (NSTimeInterval)resumePositionForBvid:(NSString *)bvid cid:(long long)cid;
// Returns YES when the position was accepted. Positions within three seconds
// of the end are treated as completed and do not produce a resume hint.
- (BOOL)setPosition:(NSTimeInterval)position
           duration:(NSTimeInterval)duration
              bvid:(NSString *)bvid
                cid:(long long)cid;
- (void)removePositionForBvid:(NSString *)bvid cid:(long long)cid;
- (void)clearAll;
- (NSUInteger)entryCount;

@end
