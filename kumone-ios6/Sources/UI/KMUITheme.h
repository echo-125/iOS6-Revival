#import <UIKit/UIKit.h>

// Shared metrics and opaque colours for the v1.0 native iOS 6 UI.
// Every view is laid out with frames + autoresizingMask (no Auto Layout),
// fixed row heights, opaque = YES everywhere, and zero cornerRadius / shadows.

extern const CGFloat kKMScreenWidth;       // 320
extern const CGFloat kKMScreenHeight;      // 480
extern const CGFloat kKMRowHeight;         // 52, fixed for every list
extern const CGFloat kKMBarHeight;         // 44
extern const CGFloat kKMListCoverSize;     // 40
extern const CGFloat kKMListCoverInset;    // 6
extern const CGFloat kKMListTextLeft;      // 56
extern const CGFloat kKMListDurationWidth; // 46
extern const CGFloat kKMPlayerCoverSize;   // 200
extern const CGFloat kKMQRCodeSize;        // 200
extern const CGFloat kKMMiniPlayerHeight;  // 46

// Opaque iOS 6 native palette.
UIColor *KMColorBackground(void);          // white for plain lists
UIColor *KMColorPlayerBackground(void);    // light iOS 6 chrome grey
UIColor *KMColorText(void);                // primary dark text
UIColor *KMColorSubText(void);             // secondary grey text
UIColor *KMColorHighlight(void);           // selection / now-playing tint
UIColor *KMColorSeparator(void);           // hairline row separator
UIColor *KMColorAccent(void);              // iOS 6 classic blue accent
UIColor *KMColorHeart(void);               // liked heart crimson

NSString *KMFormatDuration(NSInteger milliseconds);

// UIImageView subclass that prevents UIImageView from resetting opaque to NO
// when an image is assigned.
@interface KMImageView : UIImageView
@end
