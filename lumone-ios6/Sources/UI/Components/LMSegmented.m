#import "LMSegmented.h"
#import "LMTheme.h"

@implementation LMSegmented {
	NSArray *_titles;
	NSMutableArray *_labels;
	UIView *_underline;
	NSInteger _selected;
}

- (instancetype)initWithTitles:(NSArray *)titles {
	self = [super initWithFrame:CGRectZero];
	if (self) {
		_titles = [titles copy];
		_selected = 0;
		_labels = [NSMutableArray array];
		self.backgroundColor = LMColorRaised();
		self.opaque = YES;
		self.frame = CGRectMake(0, 0, kLMScreenWidth, 32.0);
		for (NSUInteger i = 0; i < [_titles count]; i++) {
			UILabel *l = [[UILabel alloc] init];
			l.backgroundColor = LMColorRaised();
			l.opaque = YES;
			l.textAlignment = NSTextAlignmentCenter;
			l.font = LMFontSection();
			l.text = [_titles objectAtIndex:i];
			[self addSubview:l];
			[_labels addObject:l];
		}
		_underline = [[UIView alloc] init];
		_underline.backgroundColor = LMColorAccent();
		_underline.opaque = YES;
		[self addSubview:_underline];
		[self layoutLabels];
	}
	return self;
}

- (void)layoutSubviews {
	[super layoutSubviews];
	[self layoutLabels];
}

- (void)layoutLabels {
	CGFloat w = self.bounds.size.width / MAX((CGFloat)[_titles count], 1.0);
	for (NSUInteger i = 0; i < [_labels count]; i++) {
		UILabel *l = [_labels objectAtIndex:i];
		l.frame = CGRectMake(w * i, 0, w, 30.0);
		BOOL sel = ((NSInteger)i == _selected);
		l.textColor = sel ? LMColorTextPrimary() : LMColorTextSecondary();
	}
	_underline.frame = CGRectMake(w * _selected + 6.0, 30.0, w - 12.0, 2.0);
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
	if (selectedIndex < 0 || selectedIndex >= (NSInteger)[_labels count]) return;
	_selected = selectedIndex;
	[self layoutLabels];
}

- (NSInteger)selectedIndex {
	return _selected;
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
	UITouch *touch = [touches anyObject];
	CGPoint p = [touch locationInView:self];
	CGFloat w = self.bounds.size.width / MAX((CGFloat)[_titles count], 1.0);
	NSInteger idx = (NSInteger)(p.x / w);
	if (idx < 0) idx = 0;
	if (idx >= (NSInteger)[_labels count]) idx = (NSInteger)[_labels count] - 1;
	self.selectedIndex = idx;
	if (self.onSelect) self.onSelect(idx);
}

@end
