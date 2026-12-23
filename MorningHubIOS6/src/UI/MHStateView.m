#import "MHStateView.h"

#import <QuartzCore/QuartzCore.h>
#import "MHStyle.h"

@interface MHStateView ()
@property (nonatomic, assign, readwrite) MHStateViewMode mode;
@property (nonatomic, strong) UIView *card;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *messageLabel;
@property (nonatomic, strong) UIButton *primaryButton;
@property (nonatomic, strong) UIButton *secondaryButton;
@end

@implementation MHStateView

- (id)initWithFrame:(CGRect)frame
{
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = MHColorPageDark;
		self.opaque = YES;
		self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

		_card = [[UIView alloc] initWithFrame:CGRectZero];
		_card.backgroundColor = MHColorCardDark;
		_card.opaque = YES;
		_card.layer.borderColor = MHColorBorderDark.CGColor;
		_card.layer.borderWidth = 1.0;
		[self addSubview:_card];

		_spinner = [[UIActivityIndicatorView alloc]
			initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleGray];
		_spinner.hidesWhenStopped = YES;
		[_card addSubview:_spinner];

		_titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_titleLabel.font = MHFontBold(16.0);
		_titleLabel.textColor = MHColorTextTitle;
		_titleLabel.textAlignment = NSTextAlignmentCenter;
		_titleLabel.numberOfLines = 2;
		_titleLabel.backgroundColor = MHColorCardDark;
		_titleLabel.opaque = YES;
		[_card addSubview:_titleLabel];

		_messageLabel = [[UILabel alloc] initWithFrame:CGRectZero];
		_messageLabel.font = MHFontRegular(13.5);
		_messageLabel.textColor = MHColorTextMuted;
		_messageLabel.textAlignment = NSTextAlignmentCenter;
		_messageLabel.numberOfLines = 0;
		_messageLabel.backgroundColor = MHColorCardDark;
		_messageLabel.opaque = YES;
		[_card addSubview:_messageLabel];

		_primaryButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_primaryButton.titleLabel.font = MHFontBold(14.5);
		[_primaryButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
		[_card addSubview:_primaryButton];

		_secondaryButton = [UIButton buttonWithType:UIButtonTypeCustom];
		_secondaryButton.titleLabel.font = MHFontRegular(14.0);
		[_secondaryButton setTitleColor:MHColorAccent forState:UIControlStateNormal];
		[_card addSubview:_secondaryButton];
	}
	return self;
}

- (void)configureMode:(MHStateViewMode)mode
                title:(NSString *)title
              message:(NSString *)message
         primaryTitle:(NSString *)primaryTitle
        primaryTarget:(id)primaryTarget
        primaryAction:(SEL)primaryAction
       secondaryTitle:(NSString *)secondaryTitle
      secondaryTarget:(id)secondaryTarget
      secondaryAction:(SEL)secondaryAction
{
	_mode = mode;

	if (mode == MHStateViewModeLoading) {
		[_spinner startAnimating];
	} else {
		[_spinner stopAnimating];
	}

	_titleLabel.text = title ?: @"";
	_titleLabel.textColor = (mode == MHStateViewModeError) ? MHColorRedLight : MHColorTextTitle;
	_messageLabel.text = message ?: @"";

	[_primaryButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
	if ([primaryTitle length] > 0 && primaryTarget != nil && primaryAction != NULL) {
		[_primaryButton setTitle:primaryTitle forState:UIControlStateNormal];
		[_primaryButton addTarget:primaryTarget action:primaryAction
			forControlEvents:UIControlEventTouchUpInside];
		_primaryButton.hidden = NO;
	} else {
		_primaryButton.hidden = YES;
	}

	[_secondaryButton removeTarget:nil action:NULL forControlEvents:UIControlEventAllEvents];
	if ([secondaryTitle length] > 0 && secondaryTarget != nil && secondaryAction != NULL) {
		[_secondaryButton setTitle:secondaryTitle forState:UIControlStateNormal];
		[_secondaryButton addTarget:secondaryTarget action:secondaryAction
			forControlEvents:UIControlEventTouchUpInside];
		_secondaryButton.hidden = NO;
	} else {
		_secondaryButton.hidden = YES;
	}

	[self setNeedsLayout];
}

- (void)layoutSubviews
{
	[super layoutSubviews];

	CGFloat w = self.bounds.size.width;
	CGFloat h = self.bounds.size.height;
	if (w <= 0 || h <= 0)
		return;

	CGFloat cardW = MIN(w - 32.0, 288.0);
	CGFloat innerW = cardW - 32.0;
	CGFloat y = 20.0;

	if (_mode == MHStateViewModeLoading) {
		_spinner.frame = CGRectMake(floorf((cardW - 20.0) * 0.5), y, 20.0, 20.0);
		y += 28.0;
	}

	CGSize titleSz = [_titleLabel.text sizeWithFont:_titleLabel.font
		constrainedToSize:CGSizeMake(innerW, 48.0)
		lineBreakMode:NSLineBreakByWordWrapping];
	CGFloat titleH = MAX(20.0, ceilf(titleSz.height));
	_titleLabel.frame = CGRectMake(16.0, y, innerW, titleH);
	y += titleH + 8.0;

	if ([_messageLabel.text length] > 0) {
		CGSize msgSz = [_messageLabel.text sizeWithFont:_messageLabel.font
			constrainedToSize:CGSizeMake(innerW, 120.0)
			lineBreakMode:NSLineBreakByWordWrapping];
		CGFloat msgH = ceilf(msgSz.height);
		_messageLabel.frame = CGRectMake(16.0, y, innerW, msgH);
		_messageLabel.hidden = NO;
		y += msgH + 14.0;
	} else {
		_messageLabel.hidden = YES;
		y += 6.0;
	}

	if (!_primaryButton.hidden) {
		CGFloat btnW = innerW;
		CGFloat btnH = 38.0;
		_primaryButton.frame = CGRectMake(16.0, y, btnW, btnH);
		[_primaryButton setBackgroundImage:[MHStyle blueButtonImageWithSize:
			CGSizeMake(btnW, btnH) radius:8.0] forState:UIControlStateNormal];
		y += btnH + 8.0;
	}

	if (!_secondaryButton.hidden) {
		CGFloat btnW = innerW;
		CGFloat btnH = 36.0;
		_secondaryButton.frame = CGRectMake(16.0, y, btnW, btnH);
		[_secondaryButton setBackgroundImage:[MHStyle darkButtonImageWithSize:
			CGSizeMake(btnW, btnH) radius:8.0 border:MHColorBorderStrong]
			forState:UIControlStateNormal];
		y += btnH + 8.0;
	}

	CGFloat cardH = y + 12.0;
	CGFloat cardY = floorf(MAX(20.0, (h - cardH) * 0.42));
	_card.frame = CGRectMake(floorf((w - cardW) * 0.5), cardY, cardW, cardH);
}

@end
