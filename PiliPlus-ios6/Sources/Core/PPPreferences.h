#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PPCDNMode) {
    PPCDNModeAuto = 0,
    PPCDNModeAli = 1,
    PPCDNModeTencent = 2,
    PPCDNModeHuawei = 3,
    PPCDNModeOverseas = 4,
    PPCDNModeAkamai = 5
};

// Settings shared by the whole app. Only the two settings allowed by the
// v0.3.5 contract live here: list layout and manual CDN preference.
@interface PPPreferences : NSObject

+ (instancetype)sharedPreferences;

@property (nonatomic, assign) BOOL doubleColumn;
@property (nonatomic, assign) PPCDNMode cdnMode;

+ (NSArray *)orderedCDNModes;
+ (NSString *)displayNameForCDNMode:(PPCDNMode)mode;
+ (NSString *)rewriteHostForCDNMode:(PPCDNMode)mode;
// Only rewrites upos-* hosts. mcdn and Akamai URLs are returned untouched.
+ (NSString *)applyCDNPreferenceToURLString:(NSString *)urlString mode:(PPCDNMode)mode;
+ (NSArray *)applyCDNPreferenceToCandidates:(NSArray *)candidates mode:(PPCDNMode)mode;

@end
