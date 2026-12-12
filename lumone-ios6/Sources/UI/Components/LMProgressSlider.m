#import "LMProgressSlider.h"
#import "LMTheme.h"

@implementation LMProgressSlider {
	double _duration;
	double _currentTime;
	BOOL _dragging;
	double _dragValue;
}

- (id)initWithFrame:(CGRect)frame {
	self = [super initWithFrame:frame];
	if (self) {
		self.backgroundColor = LMColorSunken();
		self.opaque = YES;
		_duration = 0.0;
		_currentTime = 0.0;
	}
	return self;
}

- (BOOL)dragging { return _dragging; }
- (double)duration { return _duration; }
- (double)currentTime { return _currentTime; }

- (void)setDuration:(double)duration {
	_duration = duration > 0.0 ? duration : 0.0;
	[self setNeedsDisplay];
}

- (void)setCurrentTime:(double)currentTime {
	if (_dragging) return;
	_currentTime = currentTime;
	[self setNeedsDisplay];
}

- (void)setCurrentTime:(double)currentTime animated:(BOOL)animated {
	(void)animated;
	[self setCurrentTime:currentTime];
}

- (void)drawRect:(CGRect)rect {
	(void)rect;
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGFloat w = self.bounds.size.width;
	CGFloat h = self.bounds.size.height;
	CGFloat midY = h / 2.0;
	CGFloat r = 6.0;
	CGFloat trackW = (w > r * 2.0) ? (w - r * 2.0) : 0.0;
	[LMColorLine() setFill];
	CGContextFillRect(ctx, CGRectMake(r, midY - 1.5, trackW, 3.0));
	double cur = _dragging ? _dragValue : _currentTime;
	CGFloat progress = (_duration > 0.0) ? (CGFloat)(cur / _duration) : 0.0;
	if (progress < 0.0) progress = 0.0;
	if (progress > 1.0) progress = 1.0;
	[LMColorAccent() setFill];
	CGContextFillRect(ctx, CGRectMake(r, midY - 1.5, trackW * progress, 3.0));
	CGFloat cx = r + trackW * progress;
	CGContextFillEllipseInRect(ctx, CGRectMake(cx - r, midY - r, r * 2.0, r * 2.0));
}

- (void)updateDrag:(CGPoint)p {
	CGFloat w = self.bounds.size.width;
	CGFloat r = 6.0;
	CGFloat trackW = (w > r * 2.0) ? (w - r * 2.0) : 1.0;
	CGFloat ratio = (p.x - r) / trackW;
	if (ratio < 0.0) ratio = 0.0;
	if (ratio > 1.0) ratio = 1.0;
	_dragValue = ratio * _duration;
	[self setNeedsDisplay];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event {
	_dragging = YES;
	[self updateDrag:[[touches anyObject] locationInView:self]];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event {
	[self updateDrag:[[touches anyObject] locationInView:self]];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event {
	[self updateDrag:[[touches anyObject] locationInView:self]];
	_dragging = NO;
	_currentTime = _dragValue;
	if (self.onSeek) self.onSeek(_dragValue);
	[self setNeedsDisplay];
}

- (void)touchesCancelled:(NSSet *)touches withEvent:(UIEvent *)event {
	_dragging = NO;
	[self setNeedsDisplay];
}

@end
