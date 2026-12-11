#import "LMTheme.h"

const CGFloat kLMScreenWidth = 320.0;
const CGFloat kLMScreenHeight = 480.0;
const CGFloat kLMStatusBarHeight = 20.0;
const CGFloat kLMNavBarHeight = 44.0;
const CGFloat kLMTabBarHeight = 49.0;
const CGFloat kLMMiniPlayerHeight = 48.0;
const CGFloat kLMRowHeight = 56.0;

static UIColor *LMHexColor(uint32_t rgb) {
	return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
	                       green:((rgb >> 8) & 0xFF) / 255.0
	                        blue:(rgb & 0xFF) / 255.0
	                       alpha:1.0];
}

UIColor *LMColorBase(void)          { return LMHexColor(0x0E0F12); }
UIColor *LMColorRaised(void)        { return LMHexColor(0x17191E); }
UIColor *LMColorSunken(void)        { return LMHexColor(0x08090B); }
UIColor *LMColorLine(void)          { return LMHexColor(0x262A31); }
UIColor *LMColorTextPrimary(void)   { return LMHexColor(0xF2F3F5); }
UIColor *LMColorTextSecondary(void) { return LMHexColor(0x9BA1AB); }
UIColor *LMColorTextTertiary(void)  { return LMHexColor(0x6B7280); }
UIColor *LMColorAccent(void)        { return LMHexColor(0xF0B429); }
UIColor *LMColorAccentDim(void)     { return LMHexColor(0x8A6A1E); }
UIColor *LMColorDanger(void)        { return LMHexColor(0xE5533D); }
UIColor *LMColorSuccess(void)       { return LMHexColor(0x3FB27F); }

static UIFont *LMFont(NSString *name, CGFloat size) {
	UIFont *f = [UIFont fontWithName:name size:size];
	return f ?: [UIFont systemFontOfSize:size];
}

UIFont *LMFontTitle(void)        { return LMFont(@"HelveticaNeue-Medium", 22.0); }
UIFont *LMFontSection(void)      { return LMFont(@"HelveticaNeue-Medium", 13.0); }
UIFont *LMFontBody(void)         { return LMFont(@"HelveticaNeue", 16.0); }
UIFont *LMFontSub(void)          { return LMFont(@"HelveticaNeue", 12.0); }
UIFont *LMFontPlayerTitle(void)  { return LMFont(@"HelveticaNeue-Medium", 19.0); }
UIFont *LMFontPlayerArtist(void) { return LMFont(@"HelveticaNeue", 14.0); }
UIFont *LMFontMono(void)         { return LMFont(@"Menlo-Regular", 11.0); }
