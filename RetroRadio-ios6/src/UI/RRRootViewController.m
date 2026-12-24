#import "RRRootViewController.h"
#import "RRLogger.h"
#import "RRAudioEngine.h"
#import "RRStation.h"

@interface RRRootViewController () {
	UILabel *_statusLabel;
	UILabel *_titleLabel;
	UILabel *_metaLabel;
	NSArray *_seeds;
}
@end

@implementation RRRootViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor colorWithRed:0.15 green:0.17 blue:0.20 alpha:1.0];

	NSString *path = [[NSBundle mainBundle] pathForResource:@"seed_stations" ofType:@"json"];
	if (path) {
		NSData *d = [NSData dataWithContentsOfFile:path];
		id arr = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
		if ([arr isKindOfClass:[NSArray class]]) {
			NSMutableArray *list = [NSMutableArray array];
			for (NSDictionary *dict in arr) {
				RRStation *s = [RRStation stationWithDictionary:dict];
				if (s) [list addObject:s];
			}
			_seeds = list;
		}
	}

	CGRect b = self.view.bounds;
	_titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 110, b.size.width - 40, 36)];
	_titleLabel.backgroundColor = [UIColor clearColor];
	_titleLabel.opaque = NO;
	_titleLabel.textAlignment = NSTextAlignmentCenter;
	_titleLabel.font = [UIFont boldSystemFontOfSize:24.0];
	_titleLabel.textColor = [UIColor whiteColor];
	_titleLabel.text = @"RetroRadio";
	[self.view addSubview:_titleLabel];

	_statusLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 156, b.size.width - 40, 22)];
	_statusLabel.backgroundColor = [UIColor clearColor];
	_statusLabel.opaque = NO;
	_statusLabel.textAlignment = NSTextAlignmentCenter;
	_statusLabel.font = [UIFont systemFontOfSize:13.0];
	_statusLabel.textColor = [UIColor colorWithWhite:0.78 alpha:1.0];
	_statusLabel.text = @"M1 Audio Relay Ready";
	[self.view addSubview:_statusLabel];

	_metaLabel = [[UILabel alloc] initWithFrame:CGRectMake(20, 188, b.size.width - 40, 44)];
	_metaLabel.backgroundColor = [UIColor clearColor];
	_metaLabel.opaque = NO;
	_metaLabel.textAlignment = NSTextAlignmentCenter;
	_metaLabel.numberOfLines = 2;
	_metaLabel.font = [UIFont systemFontOfSize:12.0];
	_metaLabel.textColor = [UIColor colorWithRed:0.45 green:0.78 blue:1.0 alpha:1.0];
	_metaLabel.text = @"";
	[self.view addSubview:_metaLabel];

	UIButton *playBtn = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	playBtn.frame = CGRectMake(80, 260, 160, 44);
	[playBtn setTitle:@"Play / Pause" forState:UIControlStateNormal];
	[playBtn addTarget:self action:@selector(onPlay) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:playBtn];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:RRAudioEngineStateDidChangeNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:RRAudioEngineMetadataDidChangeNotification object:nil];
	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(refresh) name:RRAudioEngineStationDidChangeNotification object:nil];
}

- (void)dealloc {
	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)onPlay {
	RRAudioEngine *e = [RRAudioEngine sharedEngine];
	if (e.currentStation) {
		[e togglePlayPause];
	} else if ([_seeds count] > 0) {
		[e playStation:_seeds[0] inPlaylist:_seeds];
	}
}

- (void)refresh {
	RRAudioEngine *e = [RRAudioEngine sharedEngine];
	_titleLabel.text = e.currentStation ? e.currentStation.name : @"RetroRadio";
	_statusLabel.text = [NSString stringWithFormat:@"%@ · RSS %.1f MB", [e stateDisplayText], RRMegabytesRSS()];
	_metaLabel.text = e.currentStreamTitle ?: @"";
}

@end
