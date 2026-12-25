#import "RRMiniPlayerBar.h"
#import "RRTheme.h"
#import "RRAudioEngine.h"
#import "RRStation.h"
#import "RRImageCache.h"

@interface RRMiniPlayerBar () {
    UIImageView *_bgView;
    UIImageView *_artView;
    UILabel *_titleLabel;
    UILabel *_subLabel;
    UIImageView *_ledView;
    UIButton *_playBtn;
    UIActivityIndicatorView *_spinner;
    NSString *_loadedIconURL;
    NSString *_loadedStationUUID;
    BOOL _showsPauseIcon;
    BOOL _showsPlayingLED;
    BOOL _showsLoadingSpinner;
    NSString *_loadingStageText;
}
@end

@implementation RRMiniPlayerBar

- (BOOL)isShowingPauseIcon { return _showsPauseIcon; }
- (BOOL)isShowingPlayingLED { return _showsPlayingLED; }
- (BOOL)isShowingLoadingSpinner { return _showsLoadingSpinner; }
- (NSString *)loadingStageText { return _loadingStageText; }

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        self.opaque = YES;
        self.clipsToBounds = YES;

        _bgView = [[UIImageView alloc] initWithFrame:self.bounds];
        _bgView.image = [RRTheme miniPlayerBackgroundImage];
        _bgView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_bgView];

        _artView = [[UIImageView alloc] initWithFrame:CGRectMake(8, 5, 36, 36)];
        _artView.backgroundColor = [UIColor clearColor];
        _artView.opaque = NO;
        _artView.image = [RRTheme vintageRadioArtworkOfSize:36.0];
        [self addSubview:_artView];

        _titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(52, 5, 196, 18)];
        _titleLabel.backgroundColor = [UIColor clearColor];
        _titleLabel.opaque = NO;
        _titleLabel.font = [UIFont boldSystemFontOfSize:13.0];
        _titleLabel.textColor = [UIColor whiteColor];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_titleLabel];

        _ledView = [[UIImageView alloc] initWithFrame:CGRectMake(250, 8, 10, 10)];
        _ledView.image = [RRTheme ledImageForState:3];
        _ledView.backgroundColor = [UIColor clearColor];
        [self addSubview:_ledView];

        _subLabel = [[UILabel alloc] initWithFrame:CGRectMake(52, 24, 206, 16)];
        _subLabel.backgroundColor = [UIColor clearColor];
        _subLabel.opaque = NO;
        _subLabel.font = [UIFont systemFontOfSize:11.0];
        _subLabel.textColor = [UIColor colorWithRed:0.60 green:0.82 blue:1.0 alpha:1.0];
        _subLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_subLabel];

        _playBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        _playBtn.frame = CGRectMake(272, 3, 40, 40);
        _playBtn.backgroundColor = [UIColor clearColor];
        [_playBtn setImage:[RRTheme miniPlayImagePlaying:NO] forState:UIControlStateNormal];
        [_playBtn addTarget:self action:@selector(onTogglePlay) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_playBtn];

        _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        _spinner.frame = CGRectMake(282, 13, 20, 20);
        _spinner.hidesWhenStopped = YES;
        _spinner.userInteractionEnabled = NO;
        [self addSubview:_spinner];

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onBarTap:)];
        [self addGestureRecognizer:tap];
    }
    return self;
}

- (void)onBarTap:(UITapGestureRecognizer *)gr {
    CGPoint p = [gr locationInView:self];
    if (p.x >= 266) return;
    if (self.onTapBar) self.onTapBar();
}

- (void)onTogglePlay {
    [[RRAudioEngine sharedEngine] togglePlayPause];
}

- (void)refreshFromEngine {
    RRAudioEngine *e = [RRAudioEngine sharedEngine];
    RRStation *st = e.currentStation;

    BOOL loading = [e isLoading];
    _showsLoadingSpinner = loading;
    _showsPlayingLED = [e isLivePlaying];
    _showsPauseIcon = [e isTransportPlaying];

    if (loading) {
        _ledView.image = [RRTheme ledImageForState:1];
    } else {
        _ledView.image = [RRTheme ledImageForState:(_showsPlayingLED ? 0 : 3)];
        BOOL busy = NO;
        if (busy) {
            [_playBtn setImage:nil forState:UIControlStateNormal];
            [_spinner startAnimating];
        } else {
            [_spinner stopAnimating];
            [_playBtn setImage:[RRTheme miniPlayImagePlaying:_showsPauseIcon] forState:UIControlStateNormal];
        }
    }

    if (!st) {
        _titleLabel.text = @"RetroRadio";
        _subLabel.text = @"Idle · 未选择电台";
        _loadingStageText = nil;
        _loadedIconURL = nil;
        _loadedStationUUID = nil;
        _artView.image = [RRTheme vintageRadioArtworkOfSize:36.0];
        return;
    }

    _titleLabel.text = st.name ?: @"RetroRadio";
    if (loading) {
        NSString *stage = ([e.loadingStageText length] > 0) ? e.loadingStageText : @"正在缓冲…";
        _loadingStageText = [stage copy];
        _subLabel.text = stage;
        _subLabel.textColor = [UIColor colorWithRed:1.0 green:0.82 blue:0.42 alpha:1.0];
        [_playBtn setImage:nil forState:UIControlStateNormal];
        [_spinner startAnimating];
    } else {
        _loadingStageText = nil;
        _subLabel.textColor = [UIColor colorWithRed:0.60 green:0.82 blue:1.0 alpha:1.0];
        [_spinner stopAnimating];
        if ([e.currentStreamTitle length] > 0) {
            _subLabel.text = e.currentStreamTitle;
        } else {
            _subLabel.text = [NSString stringWithFormat:@"%@ · %@", [e stateDisplayText], [st qualitySummary]];
        }
        [_playBtn setImage:[RRTheme miniPlayImagePlaying:_showsPauseIcon] forState:UIControlStateNormal];
    }

    NSString *iconURL = st.faviconURL ?: @"";
    NSString *uuid = st.stationUUID ?: [st normalizedURLKey];
    if (![_loadedStationUUID isEqualToString:uuid] || ![_loadedIconURL isEqualToString:iconURL]) {
        _loadedStationUUID = [uuid copy];
        _loadedIconURL = [iconURL copy];
        _artView.image = [RRTheme stationPlaceholderBadgeForKey:st.name ?: @"R" size:36.0];
        if ([iconURL length] > 0) {
            __weak RRMiniPlayerBar *weakSelf = self;
            [[RRImageCache sharedCache] loadIconForURL:iconURL size:36.0 completion:^(UIImage *image, NSString *urlString) {
                RRMiniPlayerBar *ss = weakSelf;
                if (ss && image && [ss->_loadedStationUUID isEqualToString:uuid] &&
                    [ss->_loadedIconURL isEqualToString:urlString]) {
                    ss->_artView.image = image;
                }
            }];
        }
    }
}

@end