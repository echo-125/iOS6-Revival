#import "ModuleDetailViewController.h"
#import "Settings.h"
#import "WeatherStyle.h"
#import "TemperatureChartView.h"
#import "SunArcView.h"

@interface ModuleDetailViewController ()
@property (nonatomic, copy) NSString *moduleIdent;
@property (nonatomic, strong) WeatherReport *report;
@property (nonatomic, strong) UITableView *tableView;
@end

@implementation ModuleDetailViewController

- (id)initWithModule:(NSString *)identifier report:(WeatherReport *)report {
	self = [super init];
	if (self) {
		_moduleIdent = [identifier copy];
		self.report = report;
	}
	return self;
}

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];

	// 标题
	NSString *title = [Settings displayNameForModule:self.moduleIdent];
	self.navigationItem.title = title;

	self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemDone
		                     target:self
		                     action:@selector(close)];

	[self buildBackground];

	_tableView = [[UITableView alloc] initWithFrame:self.view.bounds
	                                         style:UITableViewStylePlain];
	_tableView.backgroundColor = [UIColor clearColor];
	_tableView.backgroundView = nil;
	_tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
	_tableView.dataSource = self;
	_tableView.delegate = self;
	_tableView.rowHeight = 44.0;
	_tableView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
	[self.view addSubview:_tableView];

	// 图表改用 tableHeaderView：不参与 cell 复用。
	// 之前放 section 0 的单行里，图表 cell 被复用成普通行，
	// 结果图表被画进了每一行（真机截图上文字和曲线叠在一起）。
	[self setupChartHeader];
}

- (void)setupChartHeader {
	if ([self.moduleIdent isEqualToString:kModuleDetails]) return;   // 详情页没有图表

	CGFloat W = self.view.bounds.size.width;

	if ([self.moduleIdent isEqualToString:kModuleSunArc]) {
		UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 180)];
		header.backgroundColor = [UIColor clearColor];
		SunArcView *arc = [[SunArcView alloc] initWithFrame:CGRectMake(10, 14, W - 20, 150)];
		[arc updateWithReport:self.report];
		[header addSubview:arc];
		_tableView.tableHeaderView = header;
		return;
	}

	UIView *header = [[UIView alloc] initWithFrame:CGRectMake(0, 0, W, 210)];
	header.backgroundColor = [UIColor clearColor];

	UILabel *cap = [[UILabel alloc] initWithFrame:CGRectMake(14, 10, W - 28, 16)];
	[WeatherStyle styleCaptionLabel:cap size:12.0];
	cap.text = @"每小时温度与降水概率";
	cap.textColor = [UIColor colorWithWhite:1.0 alpha:0.7];
	[header addSubview:cap];

	TemperatureChartView *chart = [[TemperatureChartView alloc]
		initWithFrame:CGRectMake(8, 30, W - 16, 172)];
	chart.showsPrecipitation = YES;
	[chart setHourlyData:self.report.hourly];
	[header addSubview:chart];

	_tableView.tableHeaderView = header;
}

- (NSString *)currentModule {
	return self.moduleIdent;
}

- (void)buildBackground {
	// 用和主界面相近的渐变，保持视觉连续
	CGFloat top[3], bottom[3];
	[WeatherReport colorsForCondition:self.report.condition
	                            isDay:self.report.isDay
	                              top:top
	                           bottom:bottom];
	UIColor *tc = [UIColor colorWithRed:top[0] green:top[1] blue:top[2] alpha:1.0];
	UIColor *bc = [UIColor colorWithRed:bottom[0] green:bottom[1] blue:bottom[2] alpha:1.0];
	[WeatherStyle applyGradientToView:self.view top:tc bottom:bc];
}

- (void)didReceiveMemoryWarning {
	[super didReceiveMemoryWarning];
	// 视图不可见时释放图表缓存（tableHeaderView 上的绘制产物）。
	if (self.view.window == nil) {
		_tableView.tableHeaderView = nil;
		_tableView.dataSource = nil;
		_tableView.delegate = nil;
		_tableView = nil;
	}
}

- (void)close {
	[self dismissViewControllerAnimated:YES completion:nil];
}

#pragma mark - 数据

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
	return 1;   // 图表改到 tableHeaderView，列表只剩明细
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
	if ([self.moduleIdent isEqualToString:kModuleHourlyStrip] ||
	    [self.moduleIdent isEqualToString:kModuleHourlyChart]) {
		return (NSInteger)[self.report.hourly count];
	}
	if ([self.moduleIdent isEqualToString:kModuleDetails]) {
		return (NSInteger)[[self detailPairs] count];
	}
	if ([self.moduleIdent isEqualToString:kModuleSunArc]) {
		return (NSInteger)[self.report.daily count];
	}
	return 0;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
	static NSString *ident = @"DetailCell";
	UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:ident];
	if (cell == nil) {
		cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1
		                               reuseIdentifier:ident];
		cell.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
		cell.textLabel.textColor = [UIColor whiteColor];
		cell.detailTextLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
		cell.selectionStyle = UITableViewCellSelectionStyleNone;
		cell.textLabel.font = [UIFont fontWithName:@"HelveticaNeue" size:15.0];
		cell.detailTextLabel.font = [UIFont fontWithName:@"HelveticaNeue-Medium" size:15.0];
	}
	cell.textLabel.text = @"";
	cell.detailTextLabel.text = @"";

	Settings *st = [Settings shared];

	// 逐时明细
	if ([self.moduleIdent isEqualToString:kModuleHourlyStrip] ||
	    [self.moduleIdent isEqualToString:kModuleHourlyChart]) {
		NSInteger i = indexPath.row;
		if (i >= (NSInteger)[self.report.hourly count]) return cell;
		WeatherHour *h = [self.report.hourly objectAtIndex:i];

		cell.textLabel.text = (i == 0) ? @"现在" : h.timeLabel;
		NSMutableString *right = [NSMutableString string];
		[right appendString:[st formatTemperature:h.temperature]];
		[right appendFormat:@"   %@", [WeatherReport textForCondition:h.condition]];
		if (h.precipChance >= 20) {
			[right appendFormat:@"   %ld%%", (long)h.precipChance];
		}
		cell.detailTextLabel.text = right;
		return cell;
	}

	// 详情指标
	if ([self.moduleIdent isEqualToString:kModuleDetails]) {
		NSArray *pairs = [self detailPairs];
		if (indexPath.row < (NSInteger)[pairs count]) {
			NSArray *p = [pairs objectAtIndex:indexPath.row];
			cell.textLabel.text = [p objectAtIndex:0];
			cell.detailTextLabel.text = [p objectAtIndex:1];
		}
		return cell;
	}

	// 日出日落（逐日）
	if ([self.moduleIdent isEqualToString:kModuleSunArc]) {
		NSInteger i = indexPath.row;
		if (i >= (NSInteger)[self.report.daily count]) return cell;
		WeatherDay *d = [self.report.daily objectAtIndex:i];
		cell.textLabel.text = [NSString stringWithFormat:@"%@ %@", d.dayLabel, d.dateLabel];
		cell.detailTextLabel.text = [NSString stringWithFormat:@"%@  →  %@",
			[d.sunrise length] > 0 ? d.sunrise : @"--:--",
			[d.sunset length] > 0 ? d.sunset : @"--:--"];
		return cell;
	}

	return cell;
}

- (NSArray *)detailPairs {
	WeatherReport *r = self.report;
	Settings *st = [Settings shared];
	NSMutableArray *pairs = [NSMutableArray array];

	[pairs addObject:@[@"温度", [st formatTemperature:r.temperature]]];
	[pairs addObject:@[@"体感", [st formatTemperature:r.apparentTemperature]]];
	[pairs addObject:@[@"天气", r.conditionText ?: @"—"]];
	[pairs addObject:@[@"湿度", r.humidity >= 0
		? [NSString stringWithFormat:@"%ld%%", (long)r.humidity] : @"—"]];
	[pairs addObject:@[r.windDirection ?: @"风速", r.windSpeed > 0
		? [NSString stringWithFormat:@"%.0f km/h", r.windSpeed] : @"—"]];
	[pairs addObject:@[@"阵风", r.windGusts > 0
		? [NSString stringWithFormat:@"%.0f km/h", r.windGusts] : @"—"]];
	[pairs addObject:@[@"气压", r.pressure > 0
		? [NSString stringWithFormat:@"%.0f hPa", r.pressure] : @"—"]];
	[pairs addObject:@[@"能见度", r.visibility >= 0
		? [NSString stringWithFormat:@"%.1f km", r.visibility / 1000.0] : @"—"]];
	[pairs addObject:@[@"露点", r.dewPoint > -900
		? [st formatTemperature:r.dewPoint] : @"—"]];
	[pairs addObject:@[@"紫外线", r.uvIndex >= 0
		? [NSString stringWithFormat:@"%.1f", r.uvIndex] : @"—"]];
	[pairs addObject:@[@"空气质量", r.airQualityText ?: @"—"]];
	[pairs addObject:@[@"降水", [NSString stringWithFormat:@"%.1f mm", r.precipitation]]];
	[pairs addObject:@[@"日出", r.sunrise ?: @"—"]];
	[pairs addObject:@[@"日落", r.sunset ?: @"—"]];
	[pairs addObject:@[@"数据源", r.sourceName ?: @"—"]];
	[pairs addObject:@[@"更新时间", r.updateTime ?: @"—"]];

	return pairs;
}


@end
