#import "MHToast.h"

#import "MHStyle.h"

static const NSTimeInterval kMHToastDefaultDuration = 1.6;
static const CGFloat kMHToastHeight = 34.0;
static const CGFloat kMHToastHPadding = 16.0;
static const CGFloat kMHToastBottomInset = 96.0;

static UIView *gToastView = nil;
static NSString *gToastMessage = nil;

@implementation MHToast

+ (void)show:(NSString *)message
{
	[self show:message duration:kMHToastDefaultDuration];
}

+ (void)show:(NSString *)message duration:(NSTimeInterval)duration
{
	if (![NSThread isMainThread]) {
		NSString *copy = [message copy];
		dispatch_async(dispatch_get_main_queue(), ^{
			[self show:copy duration:duration];
		});
		return;
	}

	if ([message length] == 0)
		return;

	gToastMessage = [message copy];

	UIWindow *window = [[UIApplication sharedApplication] keyWindow];
	if (window == nil) {
		// 自测等场景下可能还没有 keyWindow，退到第一个 window。
		NSArray *windows = [[UIApplication sharedApplication] windows];
		if ([windows count] > 0)
			window = windows[0];
	}
	if (window == nil)
		return;

	// 同一时刻只留一个：旧的先撤掉，避免堆叠。
	if (gToastView != nil) {
		[gToastView removeFromSuperview];
		gToastView = nil;
	}

	CGRect bounds = window.bounds;

	// 文案先量宽度，胶囊宽度跟着文字走（最多贴到左右 20pt 边距）。
	UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
	label.font = MHFontMedium(13.0);
	label.text = message;
	label.textAlignment = NSTextAlignmentCenter;
	label.textColor = MHColorTextPrimaryDark;
	label.backgroundColor = [UIColor clearColor];
	label.opaque = NO;

	CGSize textSize = [label sizeThatFits:CGSizeMake(bounds.size.width - 80, kMHToastHeight)];
	CGFloat maxW = bounds.size.width - 40;
	CGFloat boxW = textSize.width + kMHToastHPadding * 2;
	if (boxW > maxW)
		boxW = maxW;
	if (boxW < 88)
		boxW = 88;

	CGFloat boxH = kMHToastHeight;
	CGRect frame = CGRectMake((bounds.size.width - boxW) / 2.0,
		bounds.size.height - kMHToastBottomInset - boxH, boxW, boxH);

	UIView *box = [[UIView alloc] initWithFrame:frame];
	box.opaque = NO;
	box.backgroundColor = [UIColor clearColor];
	box.userInteractionEnabled = NO;

	// 底图一次性烘焙（半透明深色 + 细描边），不做 runtime 圆角/阴影。
	UIImageView *bg = [[UIImageView alloc] initWithFrame:box.bounds];
	bg.image = [MHStyle cardImageWithSize:frame.size radius:boxH / 2.0
		topColor:MHColorHexAlpha(0x1B2430, 0.94)
		bottomColor:MHColorHexAlpha(0x11161E, 0.94)
		border:MHColorHexAlpha(0x3B4A5E, 0.95) borderWidth:1];
	bg.opaque = NO;
	bg.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[box addSubview:bg];

	label.frame = box.bounds;
	label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[box addSubview:label];

	box.alpha = 0.0;
	[window addSubview:box];
	gToastView = box;

	[UIView animateWithDuration:0.18 animations:^{
		box.alpha = 1.0;
	}];

	// 用 performSelector 而不是 GCD 计时：iOS 6 上 block 版 afterDelay 没有，
	// 这个调用和 run loop 的默认模式配合得更好（滚动列表时也会照常触发）。
	[NSObject cancelPreviousPerformRequestsWithTarget:self
		selector:@selector(fadeOutCurrentToast) object:nil];
	[self performSelector:@selector(fadeOutCurrentToast)
		withObject:nil afterDelay:duration];
}

+ (void)fadeOutCurrentToast
{
	if (gToastView == nil)
		return;

	UIView *box = gToastView;
	gToastView = nil;

	[UIView animateWithDuration:0.28 animations:^{
		box.alpha = 0.0;
	} completion:^(BOOL finished) {
		[box removeFromSuperview];
	}];
}

+ (BOOL)isShowing
{
	return (gToastView != nil && gToastView.superview != nil);
}

+ (NSString *)lastMessage
{
	return gToastMessage;
}

+ (void)resetLastMessage
{
	gToastMessage = nil;
}

@end
