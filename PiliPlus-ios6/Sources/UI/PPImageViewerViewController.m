#import "PPImageViewerViewController.h"
#import "PPImageView.h"
#import "PPTheme.h"

@implementation PPImageViewerViewController {
    UIScrollView *_scrollView;
    PPImageView *_imageView;
    NSString *_imageURL;
    UIActivityIndicatorView *_spinner;
}

- (instancetype)initWithImageURLStrings:(NSArray *)urlStrings startIndex:(NSInteger)startIndex {
    self = [super initWithNibName:nil bundle:nil];
    if (self) {
        if ([urlStrings count] > 0) {
            NSInteger index = MAX(0, MIN(startIndex, (NSInteger)[urlStrings count] - 1));
            _imageURL = [[urlStrings objectAtIndex:index] copy];
        }
        self.hidesBottomBarWhenPushed = YES;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"看图";
    self.view.backgroundColor = [UIColor blackColor];
    CGRect bounds = self.view.bounds;
    _scrollView = [[UIScrollView alloc] initWithFrame:bounds];
    _scrollView.backgroundColor = [UIColor blackColor];
    _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _scrollView.minimumZoomScale = 1.0;
    _scrollView.maximumZoomScale = 3.0;
    _scrollView.bouncesZoom = YES;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.delegate = self;
    [self.view addSubview:_scrollView];
    _imageView = [[PPImageView alloc] initWithFrame:bounds];
    _imageView.backgroundColor = [UIColor blackColor];
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.clipsToBounds = NO;
    [_scrollView addSubview:_imageView];
    _scrollView.contentSize = bounds.size;
    _spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhiteLarge];
    _spinner.center = CGPointMake(bounds.size.width/2.0, bounds.size.height/2.0);
    _spinner.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    [_spinner startAnimating];
    [self.view addSubview:_spinner];
    __weak PPImageViewerViewController *weakSelf = self;
    _imageView.onLoadingStateChanged = ^(BOOL loading) {
        PPImageViewerViewController *ss = weakSelf;
        if (ss == nil) return;
        if (loading) [ss->_spinner startAnimating]; else [ss->_spinner stopAnimating];
    };
    [_imageView setImageURLString:_imageURL width:640 height:0];

    UITapGestureRecognizer *single = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(singleTapped:)];
    UITapGestureRecognizer *doubleTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(doubleTapped:)];
    doubleTap.numberOfTapsRequired = 2;
    [single requireGestureRecognizerToFail:doubleTap];
    [_scrollView addGestureRecognizer:single];
    [_scrollView addGestureRecognizer:doubleTap];
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    (void)scrollView;
    return _imageView;
}

- (void)singleTapped:(UITapGestureRecognizer *)recognizer {
    (void)recognizer;
    if (self.navigationController != nil) [self.navigationController popViewControllerAnimated:YES];
    else [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)doubleTapped:(UITapGestureRecognizer *)recognizer {
    if (_scrollView.zoomScale > 1.1) {
        [_scrollView setZoomScale:1.0 animated:YES];
    } else {
        CGPoint point = [recognizer locationInView:_imageView];
        CGFloat zoom = 2.5;
        CGSize size = _scrollView.bounds.size;
        CGRect rect = CGRectMake(point.x - size.width / (2.0 * zoom), point.y - size.height / (2.0 * zoom),
                                 size.width / zoom, size.height / zoom);
        [_scrollView zoomToRect:rect animated:YES];
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    [_imageView cancelLoading];
}

@end
