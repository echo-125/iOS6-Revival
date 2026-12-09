#import "KMUITheme.h"

const CGFloat kKMScreenWidth = 320.0;
const CGFloat kKMScreenHeight = 480.0;
const CGFloat kKMRowHeight = 52.0;
const CGFloat kKMBarHeight = 44.0;
const CGFloat kKMListCoverSize = 40.0;
const CGFloat kKMListCoverInset = 6.0;
const CGFloat kKMListTextLeft = 56.0;
const CGFloat kKMListDurationWidth = 46.0;
const CGFloat kKMPlayerCoverSize = 200.0;
const CGFloat kKMQRCodeSize = 200.0;
const CGFloat kKMMiniPlayerHeight = 46.0;

static UIColor *KMColorMake(CGFloat red, CGFloat green, CGFloat blue) {
	return [UIColor colorWithRed:red green:green blue:blue alpha:1.0];
}

UIColor *KMColorBackground(void) {
	return [UIColor whiteColor];
}

UIColor *KMColorPlayerBackground(void) {
	return KMColorMake(0.94, 0.94, 0.95);
}

UIColor *KMColorText(void) {
	return KMColorMake(0.10, 0.10, 0.12);
}

UIColor *KMColorSubText(void) {
	return KMColorMake(0.45, 0.45, 0.48);
}

UIColor *KMColorHighlight(void) {
	return KMColorMake(0.86, 0.91, 0.98);
}

UIColor *KMColorSeparator(void) {
	return KMColorMake(0.85, 0.85, 0.87);
}

UIColor *KMColorAccent(void) {
	return KMColorMake(0.11, 0.42, 0.80);
}

UIColor *KMColorHeart(void) {
	return KMColorMake(0.84, 0.18, 0.22);
}

NSString *KMFormatDuration(NSInteger milliseconds) {
	if (milliseconds <= 0) {
		return @"--:--";
	}
	NSInteger totalSeconds = milliseconds / 1000;
	NSInteger minutes = totalSeconds / 60;
	NSInteger seconds = totalSeconds % 60;
	return [NSString stringWithFormat:@"%ld:%02ld", (long)minutes, (long)seconds];
}

@implementation KMImageView

- (instancetype)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		[super setOpaque:YES];
	}
	return self;
}

- (void)setOpaque:(BOOL)opaque {
	[super setOpaque:YES];
}

- (void)setImage:(UIImage *)image {
	[super setImage:image];
	[super setOpaque:YES];
}

@end
