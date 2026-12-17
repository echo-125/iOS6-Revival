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
@property (nonatomic, assign) NSInteger defaultQuality;      // 64=720P (default), 16=360P
@property (nonatomic, assign) BOOL autoPlayNext;             // default YES
@property (nonatomic, assign) BOOL autoResume;               // default YES
@property (nonatomic, assign) NSInteger routePreference;     // 0 auto/TV-first, 1 TV-first, 2 Web-first
@property (nonatomic, assign) float defaultSpeed;            // 0.75/1.0/1.25/1.5
@property (nonatomic, assign) NSInteger doubleTapSeekSeconds;// 5/10/15/20
@property (nonatomic, assign) NSInteger imageCacheLimitMB;   // 32/64/128/256
@property (nonatomic, assign) NSInteger videoCacheLimitMB;   // 64/128/256/512

+ (NSArray *)orderedCDNModes;
+ (NSString *)displayNameForCDNMode:(PPCDNMode)mode;
+ (NSString *)rewriteHostForCDNMode:(PPCDNMode)mode;
// Only rewrites upos-* hosts. mcdn and Akamai URLs are returned untouched.
+ (NSString *)applyCDNPreferenceToURLString:(NSString *)urlString mode:(PPCDNMode)mode;
+ (NSArray *)applyCDNPreferenceToCandidates:(NSArray *)candidates mode:(PPCDNMode)mode;

@end
