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
@property (nonatomic, assign) NSInteger landscapeSkinStyle; // 0=Marantz 1=WalnutTube 2=Braun 3=Shortwave

+ (instancetype)sharedPreferences;
- (void)loadFromDisk;
- (void)saveToDisk;

@end
