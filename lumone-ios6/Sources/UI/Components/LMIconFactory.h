#import <UIKit/UIKit.h>

typedef NS_ENUM(NSInteger, LMIcon) {
	LMIconTabDiscover = 0,
	LMIconTabSearch,
	LMIconTabLocal,
	LMIconTabMe,
	LMIconPlay,
	LMIconPause,
	LMIconNext,
	LMIconPrev,
	LMIconHeart,
	LMIconHeartFilled,
	LMIconQueue,
	LMIconMore,
	LMIconBack,
	LMIconSource,
	LMIconAlarm,
	LMIconShuffle,
	LMIconRepeat,
	LMIconRepeatOne,
	LMIconTrash,
	LMIconChevronDown,
	LMIconClose,
	LMIconCalendar,
	LMIconRadio,
	LMIconPulse,
	LMIconRadar,
	LMIconCloud,
	LMIconSearch,
	LMIconLyrics,
	LMIconScan,
	LMIconQuality,
	LMIconStorage,
	LMIconInfo,
	LMIconAccount,
	LMIconPlus,
	LMIconMinus,
	LMIconNote,
};

// One-time CoreGraphics icon rasterisation, cached by (icon, colour, size).
// Icons are drawn paths; no rounded-corner/shadow layer effects are used.
@interface LMIconFactory : NSObject
+ (UIImage *)icon:(LMIcon)icon color:(UIColor *)color size:(CGFloat)size;
@end