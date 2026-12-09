#import "KMToast.h"

#import "KMUITheme.h"

static const CGFloat kKMToastHeight = 34.0;
static const CGFloat kKMToastMaxWidth = 280.0;
static const CGFloat kKMToastMinWidth = 76.0;
static const CGFloat kKMToastHorizontalPadding = 14.0;
static const CGFloat kKMToastTabBarHeight = 49.0;
static const CGFloat kKMToastMiniGap = 16.0;
static const CGFloat kKMToastKeyboardGap = 12.0;
static const NSTimeInterval kKMToastDuration = 1.6;

static UIColor *KMToastColor(CGFloat r, CGFloat g, CGFloat b) {
	return [UIColor colorWithRed:(r / 255.0) green:(g / 255.0) blue:(b / 255.0) alpha:1.0];
}

@interface KMToast ()
@property (nonatomic, strong) UIView *containerView;
@property (nonatomic, strong) UIView *innerView;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) NSTimer *dismissTimer;
@property (nonatomic, copy) NSString *currentMessage;
@property (nonatomic, assign) BOOL showing;
@property (nonatomic, assign) BOOL keyboardVisible;
@property (nonatomic, assign) CGFloat keyboardTopY;
@end

@implementation KMToast

+ (instancetype)shared {
	static KMToast *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMToast alloc] init];
	});
	return shared;
}

+ (void)showMessage:(NSString *)message {
	[[self shared] showMessage:message];
}

- (instancetype)init {
	self = [super init];
	if (self) {
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleKeyboardWillShow:)
													 name:UIKeyboardWillShowNotification
												   object:nil];
		[[NSNotificationCenter defaultCenter] addObserver:self
												 selector:@selector(handleKeyboardWillHide:)
													 name:UIKeyboardWillHideNotification
												   object:nil];
	}
	return self;
}

- (void)dealloc {
	[self.dismissTimer invalidate];
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (UIView *)toastView {
	return self.containerView;
}

- (void)ensureViewsCreated {
	if (self.containerView != nil) {
		return;
	}
	UIColor *borderColor = KMToastColor(0x4B, 0x52, 0x5E); // #4B525E
	UIColor *bgColor = KMToastColor(0x1D, 0x20, 0x26);     // #1D2026

	self.containerView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 120.0, kKMToastHeight)];
	self.containerView.opaque = YES;
	self.containerView.backgroundColor = borderColor;
	self.containerView.userInteractionEnabled = NO;

	self.innerView = [[UIView alloc] initWithFrame:CGRectMake(1.0, 1.0, 118.0, kKMToastHeight - 2.0)];
	self.innerView.opaque = YES;
	self.innerView.backgroundColor = bgColor;
	self.innerView.userInteractionEnabled = NO;
	[self.containerView addSubview:self.innerView];

	self.messageLabel = [[UILabel alloc] initWithFrame:CGRectMake(kKMToastHorizontalPadding - 1.0, 0.0,
																  118.0 - (kKMToastHorizontalPadding - 1.0) * 2.0,
																  kKMToastHeight - 2.0)];
	self.messageLabel.opaque = YES;
	self.messageLabel.backgroundColor = bgColor;
	self.messageLabel.font = [UIFont boldSystemFontOfSize:13.0];
	self.messageLabel.textColor = [UIColor whiteColor];
	self.messageLabel.textAlignment = NSTextAlignmentCenter;
	self.messageLabel.lineBreakMode = NSLineBreakByTruncatingTail;
	self.messageLabel.numberOfLines = 1;
	self.messageLabel.userInteractionEnabled = NO;
	[self.innerView addSubview:self.messageLabel];
}

- (UIWindow *)targetWindow {
	UIApplication *app = [UIApplication sharedApplication];
	UIWindow *win = [app keyWindow];
	if (win != nil) {
		return win;
	}
	NSArray *windows = [app windows];
	return ([windows count] > 0) ? [windows objectAtIndex:0] : nil;
}

- (void)showMessage:(NSString *)message {
	if (![message isKindOfClass:[NSString class]]) {
		return;
	}
	NSString *trimmed = [message stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if ([trimmed length] == 0) {
		return;
	}

	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{
			[self showMessageOnMainThread:trimmed];
		});
		return;
	}
	[self showMessageOnMainThread:trimmed];
}

- (void)showMessageOnMainThread:(NSString *)message {
	UIWindow *window = [self targetWindow];
	if (window == nil) {
		return;
	}

	[self.dismissTimer invalidate];
	self.dismissTimer = nil;

	[self ensureViewsCreated];
	self.currentMessage = message;
	self.messageLabel.text = message;
	self.showing = YES;

	[self layoutInWindow:window];
	if (self.containerView.superview != window) {
		[self.containerView removeFromSuperview];
		[window addSubview:self.containerView];
	}
	self.containerView.hidden = NO;
	[window bringSubviewToFront:self.containerView];

	self.dismissTimer = [NSTimer scheduledTimerWithTimeInterval:kKMToastDuration
														 target:self
													   selector:@selector(handleDismissTimer:)
													   userInfo:nil
														repeats:NO];
}

- (void)layoutInWindow:(UIWindow *)window {
	if (window == nil || self.containerView == nil) {
		return;
	}
	CGSize boundsSize = window.bounds.size;
	CGFloat winW = (boundsSize.width > 0.0) ? boundsSize.width : kKMScreenWidth;
	CGFloat winH = (boundsSize.height > 0.0) ? boundsSize.height : kKMScreenHeight;

	UIFont *font = self.messageLabel.font ?: [UIFont boldSystemFontOfSize:13.0];
	CGFloat maxTextW = kKMToastMaxWidth - (kKMToastHorizontalPadding * 2.0);
	CGSize textSize = [self.currentMessage sizeWithFont:font
									  constrainedToSize:CGSizeMake(maxTextW, 20.0)
										  lineBreakMode:NSLineBreakByTruncatingTail];
	CGFloat width = ceilf((float)textSize.width) + (kKMToastHorizontalPadding * 2.0);
	if (width < kKMToastMinWidth) {
		width = kKMToastMinWidth;
	}
	if (width > kKMToastMaxWidth) {
		width = kKMToastMaxWidth;
	}
	CGFloat maxAllowedWidth = MAX(60.0, winW - 24.0);
	if (width > maxAllowedWidth) {
		width = maxAllowedWidth;
	}

	CGFloat defaultBottom = winH - kKMToastTabBarHeight - kKMMiniPlayerHeight - kKMToastMiniGap;
	CGFloat bottomEdge = defaultBottom;
	if (self.keyboardVisible && self.keyboardTopY > 0.0 && self.keyboardTopY < winH) {
		bottomEdge = MIN(defaultBottom, self.keyboardTopY - kKMToastKeyboardGap);
	}
	CGFloat y = floorf((float)(bottomEdge - kKMToastHeight));
	if (y < 70.0) {
		y = 70.0;
	}
	CGFloat x = floorf((float)((winW - width) / 2.0));

	self.containerView.frame = CGRectMake(x, y, width, kKMToastHeight);
	self.innerView.frame = CGRectMake(1.0, 1.0, width - 2.0, kKMToastHeight - 2.0);
	CGFloat labelInset = kKMToastHorizontalPadding - 1.0;
	self.messageLabel.frame = CGRectMake(labelInset, 0.0,
										 MAX(10.0, (width - 2.0) - (labelInset * 2.0)),
										 kKMToastHeight - 2.0);
}

- (void)handleDismissTimer:(NSTimer *)timer {
	self.dismissTimer = nil;
	[self dismiss];
}

- (void)dismiss {
	if (![NSThread isMainThread]) {
		dispatch_async(dispatch_get_main_queue(), ^{
			[self dismiss];
		});
		return;
	}
	[self.dismissTimer invalidate];
	self.dismissTimer = nil;
	self.showing = NO;
	self.containerView.hidden = YES;
	[self.containerView removeFromSuperview];
}

- (void)handleKeyboardWillShow:(NSNotification *)notification {
	NSValue *frameVal = [[notification userInfo] objectForKey:UIKeyboardFrameEndUserInfoKey];
	if (![frameVal isKindOfClass:[NSValue class]]) {
		return;
	}
	CGRect kbFrame = [frameVal CGRectValue];
	self.keyboardVisible = YES;
	self.keyboardTopY = CGRectGetMinY(kbFrame);
	if (self.showing) {
		UIWindow *win = [self targetWindow];
		if (win != nil) {
			[self layoutInWindow:win];
		}
	}
}

- (void)handleKeyboardWillHide:(NSNotification *)notification {
	self.keyboardVisible = NO;
	self.keyboardTopY = 0.0;
	if (self.showing) {
		UIWindow *win = [self targetWindow];
		if (win != nil) {
			[self layoutInWindow:win];
		}
	}
}

@end
