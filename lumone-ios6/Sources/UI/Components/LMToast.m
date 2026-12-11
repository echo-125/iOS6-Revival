#import "LMToast.h"
#import "LMTheme.h"
#import <QuartzCore/QuartzCore.h>

@implementation LMToast

+ (void)showMessage:(NSString *)message {
	if ([message length] == 0) return;
	UIWindow *window = [[UIApplication sharedApplication] keyWindow];
	if (window == nil) return;
	CGSize screen = window.bounds.size;
	UIFont *font = LMFontSub();
	CGFloat padding = 14.0;
	CGSize textSize = [message sizeWithFont:font constrainedToSize:CGSizeMake(screen.width - 80.0, 200.0)
		lineBreakMode:NSLineBreakByWordWrapping];
	CGFloat w = textSize.width + padding * 2.0;
	CGFloat h = textSize.height + padding;
	CGRect frame = CGRectMake((screen.width - w) / 2.0, screen.height - 140.0, w, h);

	UILabel *label = [[UILabel alloc] initWithFrame:frame];
	label.backgroundColor = LMColorRaised();
	label.opaque = YES;
	label.textColor = LMColorTextPrimary();
	label.font = font;
	label.textAlignment = NSTextAlignmentCenter;
	label.numberOfLines = 0;
	label.text = message;
	label.layer.borderColor = LMColorLine().CGColor;
	label.layer.borderWidth = 1.0;
	label.tag = 0x10A5701;
	[window addSubview:label];
	[UIView animateWithDuration:2.0 delay:0.2 options:UIViewAnimationOptionCurveEaseIn
		animations:^{ label.alpha = 0.0; } completion:^(BOOL finished) { [label removeFromSuperview]; }];
}

@end
