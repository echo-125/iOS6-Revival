#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, PPCDNMode) {
    PPCDNModeAuto = 0,
    PPCDNModeAli = 1,
    PPCDNModeTencent = 2,
    PPCDNModeHuawei = 3,
    PPCDNModeOverseas = 4,
    PPCDNModeAkamai = 5
};

// v1.2.0: per-channel single/double column layout targets. Each home
// sub-page (recommend/hot/ranking/weekly) and the search results list has
// its own independent persisted switch.
typedef NS_ENUM(NSInteger, PPLayoutChannel) {
    PPLayoutChannelRecommend = 0,
    PPLayoutChannelHot = 1,
    PPLayoutChannelRanking = 2,
    PPLayoutChannelWeekly = 3,
    PPLayoutChannelSearch = 4,
    PPLayoutChannelCount = 5
};

// Settings shared by the whole app.
// v1.2.0 factory defaults: 360P (qn=16), video accel cache 256 MB, image disk
// cache 128 MB. Variable-speed playback and its default-speed key are removed.
@interface PPPreferences : NSObject

+ (instancetype)sharedPreferences;

@property (nonatomic, assign) PPCDNMode cdnMode;
@property (nonatomic, assign) NSInteger defaultQuality;      // 16=360P (default), 64=720P
@property (nonatomic, assign) BOOL autoPlayNext;             // default YES
@property (nonatomic, assign) BOOL autoResume;               // default YES
@property (nonatomic, assign) NSInteger routePreference;     // 0 auto/TV-first, 1 TV-first, 2 Web-first
@property (nonatomic, assign) NSInteger doubleTapSeekSeconds;// 5/10/15/20
@property (nonatomic, assign) NSInteger imageCacheLimitMB;   // 32/64/128/256, default 128
@property (nonatomic, assign) NSInteger videoCacheLimitMB;   // 64/128/256/512, default 256
// v1.4.0: independent live-list layout switch (factory default ON / double
// column, matching the original PiliPlus live page density).
@property (nonatomic, assign) BOOL liveDoubleColumn;
// v1.4.0: live default quality. 0 = 最低可用画质 (factory default, recommended),
// otherwise one of 250 (超清) / 400 (蓝光) / 10000 (原画).
@property (nonatomic, assign) NSInteger liveDefaultQuality;
// Lightweight local preferences (NSUserDefaults only).
@property (nonatomic, assign) NSInteger defaultStartupTab;     // 0=首页 1=搜索 2=动态 3=我的, default 0
@property (nonatomic, assign) BOOL rememberLastHomeChannel;    // default NO
@property (nonatomic, assign) NSInteger lastHomeChannel;       // 0..4, default 0
@property (nonatomic, assign) BOOL incognitoMode;              // default NO (skip heartbeat/history report)
@property (nonatomic, assign) BOOL backgroundAudioOnEnter;     // default NO (VOD only)
+ (NSArray *)liveQualityOptions;          // NSNumber qn, 0 first
+ (NSString *)displayNameForLiveQuality:(NSInteger)qn;
+ (NSString *)displayNameForStartupTab:(NSInteger)tabIndex;

// v1.2.0: per-channel layout persistence. Reading falls back to the legacy
// global PPLayoutDoubleColumn key (migration), then to single column (NO).
- (BOOL)isDoubleColumnForChannel:(PPLayoutChannel)channel;
- (void)setDoubleColumn:(BOOL)doubleColumn forChannel:(PPLayoutChannel)channel;
+ (NSString *)displayNameForLayoutChannel:(PPLayoutChannel)channel;

+ (NSArray *)orderedCDNModes;
+ (NSString *)displayNameForCDNMode:(PPCDNMode)mode;
+ (NSString *)rewriteHostForCDNMode:(PPCDNMode)mode;
// Only rewrites upos-* hosts. mcdn and Akamai URLs are returned untouched.
+ (NSString *)applyCDNPreferenceToURLString:(NSString *)urlString mode:(PPCDNMode)mode;
+ (NSArray *)applyCDNPreferenceToCandidates:(NSArray *)candidates mode:(PPCDNMode)mode;

@end
