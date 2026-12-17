#import "PPQualityMenuView.h"
#import "PPTheme.h"
#import <QuartzCore/QuartzCore.h>

@interface PPQualityMenuView ()
@property (nonatomic, strong) NSArray *qualities;
@property (nonatomic, assign) NSInteger current;
@end

@implementation PPQualityMenuView

- (instancetype)initWithQualities:(NSArray *)qualities current:(NSInteger)current {
    self = [super initWithFrame:CGRectZero];
    if (self) {
        _qualities = [qualities copy] ?: @[];
        _current = current;
    }
    return self;
}

- (void)show {
    UIWindow *window = [[UIApplication sharedApplication] keyWindow];
    if (window == nil) return;
    self.frame = window.bounds;
    self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.18];

    UIControl *dim = [[UIControl alloc] initWithFrame:self.bounds];
    dim.backgroundColor = [UIColor clearColor];
    [dim addTarget:self action:@selector(dismiss) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:dim];

    CGFloat rowH = 36.0;
    CGFloat panelW = 118.0;
    CGFloat panelH = rowH * (CGFloat)[_qualities count] + 8.0;
    UIView *panel = [[UIView alloc] initWithFrame:CGRectMake((self.bounds.size.width - panelW) / 2.0,
                                                             (self.bounds.size.height - panelH) / 2.0,
                                                             panelW, panelH)];
    panel.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.97];
    panel.layer.cornerRadius = 7.0;
    panel.layer.borderWidth = 0.5;
    panel.layer.borderColor = [PPTheme separatorColor].CGColor;
    panel.clipsToBounds = YES;
    [self addSubview:panel];

    for (NSUInteger i = 0; i < [_qualities count]; i++) {
        NSInteger qn = [[_qualities objectAtIndex:i] integerValue];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(0.0, 4.0 + rowH * (CGFloat)i, panelW, rowH);
        row.tag = qn;
        NSString *label = (qn == 64) ? @"720P" : (qn == 16 ? @"360P" : [NSString stringWithFormat:@"Q%ld", (long)qn]);
        [row setTitle:label forState:UIControlStateNormal];
        row.titleLabel.font = [PPTheme fontOfSize:13.0];
        [row setTitleColor:(qn == _current ? [PPTheme pinkColor] : [PPTheme textColor]) forState:UIControlStateNormal];
        [row addTarget:self action:@selector(rowTapped:) forControlEvents:UIControlEventTouchUpInside];
        if (qn == _current) {
            UIImage *check = [UIImage imageNamed:@"player_check_pink"];
            if (check != nil) [row setImage:check forState:UIControlStateNormal];
        }
        [panel addSubview:row];
        if (i + 1 < [_qualities count]) {
            UIView *line = [[UIView alloc] initWithFrame:CGRectMake(10.0, 4.0 + rowH * (CGFloat)(i + 1), panelW - 20.0, 0.5)];
            line.backgroundColor = [PPTheme separatorColor];
            [panel addSubview:line];
        }
    }
    [window addSubview:self];
}

- (void)rowTapped:(UIButton *)sender {
    NSInteger qn = sender.tag;
    [self dismiss];
    if (self.onSelect != nil) self.onSelect(qn);
}

- (void)dismiss {
    [self removeFromSuperview];
}

@end
