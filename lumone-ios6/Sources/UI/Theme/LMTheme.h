#import <UIKit/UIKit.h>

// Obsidian Studio palette: near-black surfaces and a warm amber accent. Every
// UIColor returned here is fully opaque. All metrics are fixed for 320x480.
extern const CGFloat kLMScreenWidth;
extern const CGFloat kLMScreenHeight;
extern const CGFloat kLMStatusBarHeight;
extern const CGFloat kLMNavBarHeight;
extern const CGFloat kLMTabBarHeight;
extern const CGFloat kLMMiniPlayerHeight;
extern const CGFloat kLMRowHeight;

UIColor *LMColorBase(void);              // #0B0C0F
UIColor *LMColorSurface(void);           // #15171D
UIColor *LMColorElevated(void);          // #1C2029
UIColor *LMColorPressed(void);           // #222633
UIColor *LMColorSunken(void);            // #08090C
UIColor *LMColorLine(void);              // #222630
UIColor *LMColorLineStrong(void);        // #242834
UIColor *LMColorTextPrimary(void);       // #F4F5F7
UIColor *LMColorTextSecondary(void);     // #8E95A5
UIColor *LMColorTextMuted(void);         // #585F70
UIColor *LMColorTextTime(void);          // #788092
UIColor *LMColorChevron(void);           // #5E6678
UIColor *LMColorAccent(void);            // #F2B43B
UIColor *LMColorAccentSurface(void);     // #261F12
UIColor *LMColorAccentTranslation(void); // #C8A252
UIColor *LMColorDanger(void);            // #EB5757
UIColor *LMColorSuccess(void);           // #3CC47C
UIColor *LMColorBadgeProxy(void);        // #38BDF8
UIColor *LMColorBar(void);               // #0D0E11
UIColor *LMColorMiniBar(void);           // #161920
UIColor *LMColorToolbar(void);           // #12141A
UIColor *LMColorChip(void);              // #181B22
UIColor *LMColorTabIdle(void);           // #687082
UIColor *LMColorLyricIdle(void);         // #5A6275
UIColor *LMColorHeartIdle(void);         // #7D8596
UIColor *LMColorSectionTitle(void);      // #848C9E

// Back-compat aliases used across older call sites.
UIColor *LMColorRaised(void);
UIColor *LMColorTextTertiary(void);
UIColor *LMColorAccentDim(void);

UIFont *LMFontTitle(void);        // 22 medium
UIFont *LMFontNavTitle(void);     // 18 medium
UIFont *LMFontSection(void);      // 13 medium
UIFont *LMFontBody(void);         // 16
UIFont *LMFontSub(void);          // 12
UIFont *LMFontCaption(void);      // 11
UIFont *LMFontPlayerTitle(void);  // 18 medium
UIFont *LMFontPlayerArtist(void); // 13
UIFont *LMFontMono(void);         // Courier New 11
// iOS 6 has no Menlo. Courier New is the only guaranteed monospace face on
// 6.x, and it keeps the tabular digits the clock and time readouts rely on.
// The bold variant is used above 20pt so large numerals keep their weight.
// Never returns nil: falls back to systemFontOfSize:.
UIFont *LMFontMonoSized(CGFloat size);
UIFont *LMFontLyricCurrent(void); // 17 medium
UIFont *LMFontLyricNormal(void);  // 14
UIFont *LMFontLyricTranslation(void); // 13

// One-time CoreGraphics rasterisation, cached by key. All card/capsule images
// are opaque (corners are the parent base colour) so scrolling never blends
// with clearColor. Card/capsule images are stretchable with cap insets.
UIImage *LMImageCard(CGFloat radius);
UIImage *LMImageCardFilled(CGFloat radius, UIColor *fill, UIColor *border);
UIImage *LMImageCardFilledOnCanvas(CGFloat radius, UIColor *fill, UIColor *border, UIColor *canvas);
UIImage *LMImageVerticalFade(CGFloat height, UIColor *color, BOOL bottomUp);
UIImage *LMImageCapsule(UIColor *fill, UIColor *border, CGFloat height);
UIImage *LMImagePlayCircle(BOOL pause, CGFloat diameter);
UIImage *LMImageChevron(CGFloat height);
UIImage *LMImagePlaceholderCover(CGFloat side, CGFloat radius);
UIImage *LMImageCircle(CGFloat diameter, UIColor *fill, UIColor *border);

// Canvas-aware variants: the bitmap corners are filled with the *destination*
// background colour, so a capsule on the local toolbar (#12141A) or a badge on
// the profile card (#15171D) has no black fringe. Cached separately by canvas.
UIImage *LMImageCapsuleOnCanvas(UIColor *fill, UIColor *border, CGFloat height, UIColor *canvas);
UIImage *LMImageCircleOnCanvas(CGFloat diameter, UIColor *fill, UIColor *border, UIColor *canvas);
UIImage *LMImagePlaceholderCoverOnCanvas(CGFloat side, CGFloat radius, UIColor *canvas);
// Dark amber toggle track with a sliding knob (no UISwitch white chrome).
UIImage *LMImageToggle(BOOL on, CGSize size, UIColor *canvas);

// Stable cache-key fragment for an opaque canvas colour.
NSString *LMColorCacheKey(UIColor *color);

// A small solid status dot with transparent corners (used on opaque pills).
UIImage *LMImageDot(CGFloat diameter, UIColor *color);

// Grouped-card backgrounds: rounded top / straight middle / rounded bottom, so
// a three-row settings group reads as one continuous card with inner hairlines.
typedef NS_ENUM(NSInteger, LMGroupCardPosition) {
	LMGroupCardTop = 0,
	LMGroupCardMiddle,
	LMGroupCardBottom,
};
UIImage *LMImageGroupCard(LMGroupCardPosition position);
UIImage *LMImageNavBackground(void);
UIImage *LMImageTabBarBackground(void);
UIImage *LMImageTabSelectionIndicator(void);

// Flat chrome: the nav bar loses its iOS6 gloss gradient, the tab bar loses the
// grey selected square. Titles are rendered left-aligned by LMNavController.
void LMApplyFlatNavBar(UINavigationBar *bar);
void LMApplyFlatTabBar(UITabBar *bar);
void LMApplyTabItemTitles(UITabBarItem *item);

// A 1px opaque hairline sized for the current screen scale.
UIView *LMSeparatorLine(CGFloat width, UIColor *color);