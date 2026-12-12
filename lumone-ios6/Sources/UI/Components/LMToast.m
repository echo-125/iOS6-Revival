#import "LMToast.h"
#import "LMTheme.h"

@implementation LMToast

+ (void)showMessage:(NSString *)message {
	if ([message length] == 0) return;
	UIWindow *window = [[UIApplication sharedApplication] keyWindow];
	if (window == nil) return;
	CGSize screen = window.bounds.size;
	UIFont *font = LMFontSub();
	CGFloat padding = 14.0;
	CGSize textSize = [message sizeWithFont:font
		constrainedToSize:CGSizeMake(screen.width - 80.0, 200.0)
		lineBreakMode:NSLineBreakByWordWrapping];
	CGFloat w = textSize.width + padding * 2.0;
	CGFloat h = textSize.height + padding;

	UIView *toast = [[UIView alloc] initWithFrame:
		CGRectMake((screen.width - w) / 2.0, screen.height - 140.0, w, h)];
	toast.backgroundColor = LMColorChip();
	toast.opaque = YES;

	UIImageView *background = [[UIImageView alloc] initWithFrame:toast.bounds];
	background.image = LMImageCardFilled(8.0, LMColorChip(), LMColorLineStrong());
	background.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	background.opaque = YES;
	[toast addSubview:background];

	UILabel *label = [[UILabel alloc] initWithFrame:
		CGRectMake(8.0, 2.0, w - 16.0, h - 4.0)];
	label.backgroundColor = LMColorChip();
	label.opaque = YES;
	label.textColor = LMColorTextPrimary();
	label.font = font;
	label.textAlignment = NSTextAlignmentCenter;
	label.numberOfLines = 0;
	label.text = message;
	[toast addSubview:label];

	[window addSubview:toast];
	[UIView animateWithDuration:2.0 delay:0.2 options:UIViewAnimationOptionCurveEaseIn
		animations:^{ toast.alpha = 0.0; }
		completion:^(BOOL finished) { [toast removeFromSuperview]; }];
}

@end