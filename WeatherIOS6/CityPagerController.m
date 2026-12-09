#import "CityPagerController.h"
#import "WeatherViewController.h"
#import "WeatherService.h"
#import "CityStore.h"
#import "CityListController.h"
#import "SettingsViewController.h"
#import "Settings.h"
#import "WeatherStyle.h"
#import "LocationService.h"

@interface CityPagerController () <UIScrollViewDelegate, LocationServiceDelegate> {
	CGFloat _pageWidth;
}
@property (nonatomic, strong) UIScrollView *scroll;
@property (nonatomic, strong) UIPageControl *pageControl;
@property (nonatomic, strong) UIButton *listButton;
@property (nonatomic, strong) UIButton *settingsButton;
@property (nonatomic, strong) NSMutableDictionary *controllers; // index -> WeatherViewController
@property (nonatomic, assign) CGFloat bottomBarHeight;
// 当前定位城市（首页显示，不写入 CityStore）
@property (nonatomic, strong) City *locationCity;
@property (nonatomic, strong) LocationService *locationService;
@property (nonatomic, strong) UIView *statusOverlay;
// 自动刷新定时器（间隔来自 Settings.autoRefreshMinutes，0 = 关闭）
@property (nonatomic, strong) NSTimer *autoRefreshTimer;
@end

@implementation CityPagerController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];
	self.controllers = [NSMutableDictionary dictionary];

	_pageWidth = self.view.bounds.size.width;

	// 翻页滚动视图（iOS 6 用 UIScrollView paging，没有 UICollectionView）
	_scroll = [[UIScrollView alloc] initWithFrame:self.view.bounds];
	_scroll.pagingEnabled = YES;
	_scroll.showsHorizontalScrollIndicator = NO;
	_scroll.showsVerticalScrollIndicator = NO;
	_scroll.delegate = self;
	_scroll.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	_scroll.backgroundColor = [UIColor blackColor];
	[self.view addSubview:_scroll];

	// 底部控件浮在列表上方，必须给列表留出等高的底部内边距，
	// 否则滚到底部时 7 日预报的最后一行会被圆点和按钮压住（实测已发生）。
	const CGFloat kBottomBarHeight = 44.0;
	CGFloat H = self.view.bounds.size.height;

	// 底部条：一条极淡的深色渐变，让白点和按钮在亮背景上也能看清
	UIView *bottomBar = [[UIView alloc] initWithFrame:
		CGRectMake(0, H - kBottomBarHeight, self.view.bounds.size.width, kBottomBarHeight)];
	bottomBar.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	bottomBar.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.28];
	bottomBar.userInteractionEnabled = NO;
	[self.view addSubview:bottomBar];

	self.bottomBarHeight = kBottomBarHeight;

	// 底部城市圆点
	_pageControl = [[UIPageControl alloc] initWithFrame:
		CGRectMake(0, H - 30, self.view.bounds.size.width, 20)];
	_pageControl.autoresizingMask = UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleWidth;
	_pageControl.defersCurrentPageDisplay = YES;
	[self stylePageControl];
	[self.view addSubview:_pageControl];

	// 右下角两个按钮：城市列表 + 设置
	_listButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_listButton.frame = CGRectMake(self.view.bounds.size.width - 50, H - 38, 40, 32);
	_listButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
	UIImage *img = [self listIconImage];
	[_listButton setImage:img forState:UIControlStateNormal];
	[_listButton addTarget:self action:@selector(showCityList) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_listButton];

	_settingsButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_settingsButton.frame = CGRectMake(self.view.bounds.size.width - 92, H - 38, 40, 32);
	_settingsButton.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleTopMargin;
	[_settingsButton setImage:[self gearIconImage] forState:UIControlStateNormal];
	[_settingsButton addTarget:self action:@selector(showSettings) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:_settingsButton];

	[self rebuildPages];

	// 启动后异步定位。定位期间先让第 0 页显示"正在定位"，
	// 避免用户先看到北京再跳广州（那是很明显的观感缺陷）。
	// 手动指定首页城市时不需要等定位，也就不该显示提示层。
	Settings *st = [Settings shared];
	BOOL needLocating = st.showCurrentLocationFirst && !st.useManualHomeCity;
	if (needLocating) {
		self.statusOverlay = [self buildLocatingHint];
		[self.view addSubview:self.statusOverlay];
	}
	[self refreshCurrentLocation];

	// 自动刷新：按设置里的间隔定时刷新当前可见页。
	[[NSNotificationCenter defaultCenter] addObserver:self
	                                         selector:@selector(settingsDidChangeForRefresh:)
	                                             name:kSettingsDidChangeNotification
	                                           object:nil];
	[self resetAutoRefreshTimer];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
	[self stopAutoRefreshTimer];
}

// 设置变更时若刷新间隔变了，重建定时器。
- (void)settingsDidChangeForRefresh:(NSNotification *)note {
	[self resetAutoRefreshTimer];
}

- (void)stopAutoRefreshTimer {
	[self.autoRefreshTimer invalidate];
	self.autoRefreshTimer = nil;
}

- (void)resetAutoRefreshTimer {
	[self stopAutoRefreshTimer];
	NSInteger minutes = [Settings shared].autoRefreshMinutes;
	if (minutes <= 0) return;  // 0 = 关闭
	self.autoRefreshTimer = [NSTimer scheduledTimerWithTimeInterval:minutes * 60.0
	                                                        target:self
	                                                      selector:@selector(autoRefreshFired)
	                                                      userInfo:nil
	                                                       repeats:YES];
}

- (void)autoRefreshFired {
	// 只刷新当前可见页，避免多城市同时请求被数据源限流。
	NSInteger sel = [[CityStore sharedStore] selectedIndex];
	[self loadPageAtIndex:sel force:YES];
}

// 定位中的提示层：半透明盖住当前页，定位完成后移除
- (UIView *)buildLocatingHint {
	CGFloat H = self.view.bounds.size.height;
	UIView *hint = [[UIView alloc] initWithFrame:CGRectMake(0, 0, self.view.bounds.size.width, H)];
	hint.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.55];
	hint.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

	UIActivityIndicatorView *sp = [[UIActivityIndicatorView alloc]
		initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
	sp.center = CGPointMake(self.view.bounds.size.width / 2.0, H / 2.0 - 24);
	[sp startAnimating];
	[hint addSubview:sp];

	UILabel *label = [[UILabel alloc] initWithFrame:
		CGRectMake(20, H / 2.0 + 4, self.view.bounds.size.width - 40, 40)];
	label.text = @"正在定位…";
	label.textAlignment = NSTextAlignmentCenter;
	label.numberOfLines = 2;
	label.textColor = [UIColor whiteColor];
	label.backgroundColor = [UIColor clearColor];
	label.font = [UIFont fontWithName:@"HelveticaNeue" size:16.0];
	if (label.font == nil) label.font = [UIFont systemFontOfSize:16.0];
	label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[hint addSubview:label];

	return hint;
}

- (void)removeLocatingHint {
	if (self.statusOverlay == nil) return;
	UIView *v = self.statusOverlay;
	self.statusOverlay = nil;
	[UIView animateWithDuration:0.2 animations:^{
		v.alpha = 0.0;
	} completion:^(BOOL finished) {
		[v removeFromSuperview];
	}];
}

#pragma mark - 定位（需求 1：首页显示我的位置）

- (void)refreshCurrentLocation {
	Settings *st = [Settings shared];

	// 需求 2：手动指定首页城市时，不走定位，直接用指定的城市
	if (st.useManualHomeCity && [st.manualHomeCityName length] > 0) {
		City *c = [City cityWithName:st.manualHomeCityName
		                    latitude:st.manualHomeCityLat
		                   longitude:st.manualHomeCityLon];
		c.isCurrentLocation = YES;   // 占用首页那个位置
		self.locationCity = c;
		[self rebuildPages];
		[self removeLocatingHint];
		NSInteger n = (NSInteger)[[self cities] count];
		if (n > 0) {
			_pageControl.numberOfPages = n;
			_pageControl.currentPage = 0;
			[_scroll setContentOffset:CGPointMake(0, 0) animated:NO];
			[self loadPageAtIndex:0 force:YES];
		}
		return;
	}

	if (!st.showCurrentLocationFirst) {
		// 关掉了定位页：清掉并重建
		if (self.locationCity != nil) {
			self.locationCity = nil;
			[self rebuildPages];
			[self removeLocatingHint];
		}
		return;
	}

	// 已有定位结果就不重复定位（除非手动刷新）
	if (self.locationCity != nil) return;

	self.locationService = [[LocationService alloc] init];
	self.locationService.delegate = self;
	[self.locationService startLocating];
}

- (void)locationService:(LocationService *)service
      didLocateWithName:(NSString *)name
              latitude:(double)lat
             longitude:(double)lon
               precise:(BOOL)precise {
	City *c = [City cityWithName:name latitude:lat longitude:lon];
	c.isCurrentLocation = YES;
	// 精细地名：name 里可能已含"广州市 · 天河区"，拆不出更细的就保持原样
	c.cityName = name;
	self.locationCity = c;

	NSLog(@"[WeatherIOS6] 定位完成: %@ (%.3f, %.3f) precise=%d",
	      name, lat, lon, (int)precise);

	// 插到第一页并切过去。
	// 顺序很重要：先 rebuildPages（此时 cities 已含定位城市），
	// 再设置 contentOffset —— 反过来的话会被 rebuildPages 内部的复位覆盖。
	[self rebuildPages];
	[self removeLocatingHint];

	NSInteger pageCount = (NSInteger)[[self cities] count];
	if (pageCount > 0) {
		_pageControl.numberOfPages = pageCount;
		_pageControl.currentPage = 0;
		[_scroll setContentOffset:CGPointMake(0, 0) animated:NO];
		[[CityStore sharedStore] selectIndex:0];
		// 定位页是新建的控制器，必须显式请求数据
		[self loadPageAtIndex:0 force:YES];
	}
}

- (void)locationService:(LocationService *)service didFailWithError:(NSError *)error {
	NSLog(@"[WeatherIOS6] 定位失败: %@", [error localizedDescription]);
	// 定位失败也不留遮罩，让用户正常看已保存的城市
	[self removeLocatingHint];
	// 定位失败不影响其他城市；用户仍可手动添加城市，不做弹窗打扰。
}

- (UIImage *)gearIconImage {
	// 齿轮：矢量绘制（外圈 + 8 齿 + 内孔）
	CGFloat s = 22.0;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGFloat cx = s / 2.0, cy = s / 2.0;
	CGFloat rOuter = s * 0.40;
	CGFloat rInner = s * 0.26;
	CGFloat rHole = s * 0.13;

	CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.85].CGColor);

	// 8 个齿
	for (NSInteger i = 0; i < 8; i++) {
		CGFloat ang = (CGFloat)i / 8.0 * 2.0 * M_PI;
		CGFloat tw = s * 0.085;
		CGPoint p0 = CGPointMake(cx + cos(ang) * rInner, cy + sin(ang) * rInner);
		CGPoint p1 = CGPointMake(cx + cos(ang) * rOuter, cy + sin(ang) * rOuter);
		CGContextSetLineWidth(ctx, tw * 2.0);
		CGContextSetLineCap(ctx, kCGLineCapRound);
		CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.85].CGColor);
		CGContextMoveToPoint(ctx, p0.x, p0.y);
		CGContextAddLineToPoint(ctx, p1.x, p1.y);
		CGContextStrokePath(ctx);
	}

	// 外环
	CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.85].CGColor);
	CGContextFillEllipseInRect(ctx, CGRectMake(cx - rInner, cy - rInner, rInner * 2, rInner * 2));
	// 内孔
	CGContextSetBlendMode(ctx, kCGBlendModeClear);
	CGContextFillEllipseInRect(ctx, CGRectMake(cx - rHole, cy - rHole, rHole * 2, rHole * 2));

	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return img;
}

- (void)showSettings {
	SettingsViewController *vc = [[SettingsViewController alloc] initWithStyle:UITableViewStyleGrouped];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
	__weak CityPagerController *weakSelf = self;
	vc.onClose = ^{
		// 设置可能改了模块顺序/单位/首页城市，都要生效
		CityPagerController *strongSelf = weakSelf;
		if (strongSelf == nil) return;
		[strongSelf reloadAllCities];
		// 首页城市可能从「自动定位」改成「手动指定」，需要重新走一遍
		strongSelf.locationCity = nil;
		[strongSelf refreshCurrentLocation];
	};
	[nav setModalTransitionStyle:UIModalTransitionStyleCoverVertical];
	[self presentViewController:nav animated:YES completion:nil];
}

- (void)stylePageControl {
	// iOS 6 的 page control 白点配深底
	_pageControl.pageIndicatorTintColor = nil; // 默认样式即可
	_pageControl.currentPageIndicatorTintColor = nil;
}

- (UIImage *)listIconImage {
	// 三条横线（列表图标），矢量绘制
	CGFloat s = 22.0;
	UIGraphicsBeginImageContextWithOptions(CGSizeMake(s, s), NO, 0.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1.0 alpha:0.85].CGColor);
	CGContextSetLineWidth(ctx, 2.0);
	CGContextSetLineCap(ctx, kCGLineCapRound);
	for (NSInteger i = 0; i < 3; i++) {
		CGFloat y = 4.0 + i * 7.0;
		CGContextMoveToPoint(ctx, 3.0, y);
		CGContextAddLineToPoint(ctx, s - 3.0, y);
	}
	CGContextStrokePath(ctx);
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	return img;
}

#pragma mark - 页面管理

- (NSArray *)cities {
	// 需求 1：首页显示「我的位置」。
	// 定位城市不写进 CityStore（它是易变的），而是运行时拼在最前面，
	// 这样用户增删城市不会影响定位页。
	NSArray *stored = [[CityStore sharedStore] cities];
	if ([Settings shared].showCurrentLocationFirst && self.locationCity != nil) {
		NSMutableArray *list = [NSMutableArray arrayWithObject:self.locationCity];
		// 如果用户手动加过同名城市，避免重复
		for (City *c in stored) {
			if (![c.name isEqualToString:self.locationCity.name]) {
				[list addObject:c];
			}
		}
		return list;
	}
	return stored;
}

- (void)rebuildPages {
	NSArray *cities = [self cities];
	NSInteger n = (NSInteger)[cities count];
	if (n == 0) return;

	_pageWidth = self.view.bounds.size.width;

	// 清掉不在范围内的旧控制器
	NSMutableArray *toRemove = [NSMutableArray array];
	for (NSNumber *key in [self.controllers allKeys]) {
		if ([key integerValue] >= n) [toRemove addObject:key];
	}
	for (NSNumber *key in toRemove) {
		WeatherViewController *vc = [self.controllers objectForKey:key];
		[vc willMoveToParentViewController:nil];
		[vc.view removeFromSuperview];
		[vc removeFromParentViewController];
		[self.controllers removeObjectForKey:key];
	}

	// 布局每一页
	for (NSInteger i = 0; i < n; i++) {
		City *city = [cities objectAtIndex:i];
		WeatherViewController *vc = [self.controllers objectForKey:@(i)];
		if (vc == nil) {
			vc = [[WeatherViewController alloc] init];
			// 每个页面自带 WeatherService，不在这里注入。
			[self addChildViewController:vc];
			[self.controllers setObject:vc forKey:@(i)];
		}
		// 城市可能改名/改坐标（搜索添加后），每次都同步
		vc.city = city;
		vc.bottomOverlayHeight = self.bottomBarHeight;
		vc.view.frame = CGRectMake(i * _pageWidth, 0, _pageWidth, self.view.bounds.size.height);
		if (vc.view.superview == nil) {
			[_scroll addSubview:vc.view];
		} else {
			vc.view.frame = CGRectMake(i * _pageWidth, 0, _pageWidth, self.view.bounds.size.height);
		}
	}

	_scroll.contentSize = CGSizeMake(n * _pageWidth, self.view.bounds.size.height);
	_pageControl.numberOfPages = n;

	NSInteger sel = [[CityStore sharedStore] selectedIndex];
	if (sel < 0 || sel >= n) sel = 0;
	_pageControl.currentPage = sel;
	_scroll.contentOffset = CGPointMake(sel * _pageWidth, 0);

	// 只请求当前页（省流量，且避免 5 个城市同时请求被限流）
	[self loadPageAtIndex:sel force:NO];
}

- (void)loadPageAtIndex:(NSInteger)index force:(BOOL)force {
	NSArray *cities = [self cities];
	if (index < 0 || index >= (NSInteger)[cities count]) return;

	WeatherViewController *vc = [self.controllers objectForKey:@(index)];
	if (vc == nil) return;

	City *city = [cities objectAtIndex:index];
	// 判断"是否已加载过这个城市"必须用实际渲染的数据（loadedCityName），
	// 不能用 vc.city —— rebuildPages 会先把 vc.city 同步成新值，
	// 用 vc.city 比较永远成立，定位城市插到第一页后旧数据就不会刷新。
	if (!force && [[vc loadedCityName] isEqualToString:city.name]) {
		return;
	}
	[vc loadForCity:city];
}

- (void)reloadCityAtIndex:(NSInteger)index animated:(BOOL)animated {
	[self rebuildModelAndReloadCurrent];
}

- (void)rebuildModelAndReloadCurrent {
	// 城市集合变了（增删/排序），整体重建页面布局
	[self rebuildPages];
	NSInteger sel = [[CityStore sharedStore] selectedIndex];
	[self loadPageAtIndex:sel force:YES];
}

- (void)reloadAllCities {
	[self rebuildPages];
	NSInteger sel = [[CityStore sharedStore] selectedIndex];
	[self loadPageAtIndex:sel force:YES];
}

#pragma mark - 交互

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
	NSInteger page = (NSInteger)round(scrollView.contentOffset.x / _pageWidth);
	if (page < 0) page = 0;
	NSInteger n = (NSInteger)[[self cities] count];
	if (page >= n) page = n - 1;

	_pageControl.currentPage = page;
	[[CityStore sharedStore] selectIndex:page];
	[self loadPageAtIndex:page force:NO];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
	[self scrollViewDidEndDecelerating:scrollView];
}

- (void)showCityList {
	CityListController *list = [[CityListController alloc] initWithStyle:UITableViewStyleGrouped];
	UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:list];

	// 用别家 UI 的手感：present 一个模态
	__weak CityPagerController *weakSelf = self;
	list.onClose = ^{
		[weakSelf rebuildPages];
		NSInteger sel = [[CityStore sharedStore] selectedIndex];
		[weakSelf loadPageAtIndex:sel force:YES];
	};

	[nav setModalPresentationStyle:UIModalPresentationFullScreen];
	[nav setModalTransitionStyle:UIModalTransitionStyleCoverVertical];
	[self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - 城市查找

// 按城市名找索引。必须用 isEqualToString:，不能用 == 比较指针——
// 城市对象来自不同地方（持久化反序列化 / 搜索结果 / 服务回调），
// 同名但不一定是同一个对象，== 会随机失败。
- (NSInteger)indexOfCityName:(NSString *)name {
	NSArray *cities = [self cities];
	for (NSInteger i = 0; i < (NSInteger)[cities count]; i++) {
		City *c = (City *)[cities objectAtIndex:i];
		if ([c.name isEqualToString:name]) return i;
	}
	return -1;
}

@end
