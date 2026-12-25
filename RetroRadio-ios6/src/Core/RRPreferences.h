#import <Foundation/Foundation.h>

extern NSString *const RRAppSupportDir;
extern NSString *const RRCachesDir;

@interface RRPreferences : NSObject

@property (nonatomic, assign) BOOL verifiedOnly;
@property (nonatomic, copy)   NSString *activeAPINode;
@property (nonatomic, copy)   NSString *customM3UURL;
@property (nonatomic, copy)   NSString *chineseCategory;
@property (nonatomic, assign) BOOL autoSelectFastestNode;
@property (nonatomic, assign) NSInteger sleepTimerMinutes;

+ (instancetype)sharedPreferences;
- (void)loadFromDisk;
- (void)saveToDisk;

@end
