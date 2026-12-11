#import <UIKit/UIKit.h>

// Dark Obsidian palette + Lumen Amber accent. Every colour is opaque; there is
// no clearColor anywhere in the UI. All metrics are fixed for 320x480.
extern const CGFloat kLMScreenWidth;
extern const CGFloat kLMScreenHeight;
extern const CGFloat kLMStatusBarHeight;
extern const CGFloat kLMNavBarHeight;
extern const CGFloat kLMTabBarHeight;
extern const CGFloat kLMMiniPlayerHeight;
extern const CGFloat kLMRowHeight;

UIColor *LMColorBase(void);
UIColor *LMColorRaised(void);
UIColor *LMColorSunken(void);
UIColor *LMColorLine(void);
UIColor *LMColorTextPrimary(void);
UIColor *LMColorTextSecondary(void);
UIColor *LMColorTextTertiary(void);
UIColor *LMColorAccent(void);
UIColor *LMColorAccentDim(void);
UIColor *LMColorDanger(void);
UIColor *LMColorSuccess(void);

UIFont *LMFontTitle(void);
UIFont *LMFontSection(void);
UIFont *LMFontBody(void);
UIFont *LMFontSub(void);
UIFont *LMFontPlayerTitle(void);
UIFont *LMFontPlayerArtist(void);
UIFont *LMFontMono(void);
