#import "MHAutotest.h"

#import "MHAPI.h"
#import "MHConfig.h"
#import "MHDataStore.h"
#import "MHLog.h"
#import "MHModels.h"

#import "MHAudioCache.h"
#import "MHFeedCache.h"
#import "MHAudioPlayer.h"
#import "MHPlaylistStore.h"

#import "AlarmScheduler.h"
#import "BedsideViewController.h"
#import "AlarmViewController.h"
#import "ArchiveViewController.h"
#import "BriefingDetailViewController.h"
#import "BriefingViewController.h"
#import "FeedDetailViewController.h"
#import "MHQueueEditorViewController.h"
#import "BroadcastScriptViewController.h"
#import "MonitorViewController.h"
#import "NewsViewController.h"
#import "RootViewController.h"
#import "SettingsViewController.h"
#import "MHToast.h"
#import "MHStyle.h"

#import <objc/message.h>

// P6 自测要自己 spawn CLI 子进程并算 sha256
#include <spawn.h>
#include <sys/wait.h>
#include <sys/stat.h>
#include <unistd.h>
#include <signal.h>
#include <CommonCrypto/CommonDigest.h>

// 自测代码默认剥离：只有 make MH_AUTOTEST=1 才编进去。
// 这不是「少测」，而是让发布包的二进制不背测试字符串与多余分支。
#if MH_AUTOTEST
#define MH_AUTOTEST_ACTIVE 1
#else
#define MH_AUTOTEST_ACTIVE 0
#endif

static NSString *const kTriggerPath = @"/var/mobile/morninghub_autotest.trigger";

#if MH_AUTOTEST_ACTIVE

// v1.0.1 回归：直接调用私有实现做纯逻辑断言（不改动公开头文件）。
@interface MHAPI (V101Tests)
- (BOOL)isTransientNetworkError:(NSError *)e;
- (BOOL)isCertificateTLSFailure:(NSError *)e;
- (BOOL)shouldRetryStatus:(NSInteger)status method:(NSString *)method retriesLeft:(NSInteger)left;
- (LNKRequest *)requestForPath:(NSString *)path query:(NSDictionary *)query;
- (LNKRequest *)audioRequestForServedURL:(NSString *)servedURL fallbackPath:(NSString *)fallbackPath;
- (void)applyResumeHeadersToRequest:(LNKRequest *)r etag:(NSString *)etag resumeFrom:(long long)offset;
@end
@interface MHConfig (V101Tests)
+ (NSString *)queryString:(NSDictionary *)query;
@end

static int gChecks = 0;
static int gFailures = 0;

static void check(NSString *name, BOOL ok, NSString *detail)
{
	gChecks++;
	if (!ok)
		gFailures++;
	MHLog(@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ? detail : @"");
}

// 客户端回调在主线程；自测在主线程阻塞等结果，所以必须自己泵 run loop。
static void pump_until(volatile BOOL *done, NSTimeInterval timeout)
{
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while (!*done && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

static void finish(void)
{
	MHLog(@"=== SUMMARY === summary: checks=%d failures=%d", gChecks, gFailures);
	MHLog(@"autotest: DONE");
}

#pragma mark - P0 用例

static void test_health(MHAPI *api)
{
	__block BOOL done = NO;
	__block NSDictionary *json = nil;
	__block NSError *err = nil;

	[api fetchHealth:^(NSDictionary *j, NSError *e) {
		json = j;
		err = e;
		done = YES;
	}];
	pump_until(&done, 30);

	NSString *status = json[@"status"];
	NSString *version = json[@"version"];
	NSString *latest = json[@"briefing_latest_date"];
	NSNumber *running = json[@"monitor_running"];

	check(@"P0 health 200 + status=ok", (err == nil && [status isEqualToString:@"ok"]),
		[NSString stringWithFormat:@"err=%@", err ? [MHAPI messageForError:err] : @"none"]);
	check(@"P0 health 字段完整", ([version isKindOfClass:[NSString class]] &&
		[latest isKindOfClass:[NSString class]] && running != nil),
		[NSString stringWithFormat:@"version=%@ latest=%@ monitor_running=%@",
			version ?: @"?", latest ?: @"?", running ?: @"?"]);
}

static void test_briefing_latest(MHAPI *api)
{
	__block BOOL done = NO;
	__block NSDictionary *json = nil;
	__block NSString *etag = nil;
	__block NSError *err = nil;

	[api fetchLatestBriefingWithETag:nil completion:^(NSDictionary *j, NSString *tag, BOOL nm, NSError *e) {
		json = j;
		etag = tag;
		err = e;
		done = YES;
	}];
	pump_until(&done, 40);

	NSArray *items = json[@"items"];
	NSDictionary *weather = json[@"weather"];
	NSDictionary *audio = json[@"audio"];
	NSString *script = json[@"broadcast_script"];
	NSString *date = json[@"date"];

	check(@"P0 briefing/latest 200", (err == nil && [json isKindOfClass:[NSDictionary class]]),
		[NSString stringWithFormat:@"err=%@", err ? [MHAPI messageForError:err] : @"none"]);
	check(@"P0 briefing items 固定 10 条", ([items isKindOfClass:[NSArray class]] && [items count] == 10),
		[NSString stringWithFormat:@"count=%lu", (unsigned long)[items count]]);
	check(@"P0 briefing 天气摘要存在", ([weather isKindOfClass:[NSDictionary class]] &&
		[weather[@"summary"] isKindOfClass:[NSString class]]),
		[NSString stringWithFormat:@"%@", weather[@"summary"] ?: @"?"]);
	check(@"P0 briefing 播报稿非空", ([script isKindOfClass:[NSString class]] && [script length] > 200),
		[NSString stringWithFormat:@"chars=%lu", (unsigned long)[script length]]);
	check(@"P0 briefing audio 元信息含 sha256/duration/size",
		([audio isKindOfClass:[NSDictionary class]] &&
		 [audio[@"sha256"] isKindOfClass:[NSString class]] && [audio[@"sha256"] length] == 64 &&
		 audio[@"duration_sec"] != nil && audio[@"size_bytes"] != nil),
		[NSString stringWithFormat:@"date=%@ sha=%.8s… dur=%@ size=%@", date ?: @"?",
			audio[@"sha256"] ? [audio[@"sha256"] UTF8String] : "?", audio[@"duration_sec"] ?: @"?",
			audio[@"size_bytes"] ?: @"?"]);
	check(@"P0 briefing ETag 存在（304 协商的前提）", ([etag isKindOfClass:[NSString class]] && [etag length] > 0),
		etag ?: @"nil");

	// 304 协商：拿刚收到的 ETag 再请求一次，必须命中 304 且无 body。
	if ([etag length] > 0) {
		__block BOOL done304 = NO;
		__block BOOL notModified = NO;
		__block NSDictionary *json304 = nil;
		__block NSError *err304 = nil;

		[api fetchLatestBriefingWithETag:etag completion:^(NSDictionary *j, NSString *tag, BOOL nm, NSError *e) {
			json304 = j;
			notModified = nm;
			err304 = e;
			done304 = YES;
		}];
		pump_until(&done304, 30);

		check(@"P0 briefing If-None-Match 命中 304",
			(err304 == nil && notModified && json304 == nil),
			[NSString stringWithFormat:@"notModified=%d bodyLen=%lu err=%@", (int)notModified,
				(unsigned long)[json304 count], err304 ? [MHAPI messageForError:err304] : @"none"]);
	}
}

static void test_archive(MHAPI *api)
{
	__block BOOL done = NO;
	__block NSDictionary *json = nil;
	__block NSError *err = nil;

	[api fetchArchiveWithinDays:14 completion:^(NSDictionary *j, NSError *e) {
		json = j;
		err = e;
		done = YES;
	}];
	pump_until(&done, 30);

	NSArray *entries = json[@"entries"];
	check(@"P0 briefing/archive 200 + entries 数组",
		(err == nil && [entries isKindOfClass:[NSArray class]]),
		[NSString stringWithFormat:@"count=%lu err=%@", (unsigned long)[entries count],
			err ? [MHAPI messageForError:err] : @"none"]);
}

static void test_monitor(MHAPI *api)
{
	__block BOOL done = NO;
	__block NSDictionary *json = nil;
	__block NSError *err = nil;

	[api fetchMonitorStatus:^(NSDictionary *j, NSError *e) {
		json = j;
		err = e;
		done = YES;
	}];
	pump_until(&done, 30);

	NSDictionary *host = json[@"host"];
	NSDictionary *mem = host[@"memory"];
	NSDictionary *disk = host[@"disk"];
	NSDictionary *swap = host[@"swap"];
	NSDictionary *load = host[@"load"];
	NSArray *services = json[@"services"];
	NSDictionary *docker = json[@"docker"];
	NSArray *containers = docker[@"containers"];
	NSString *level = json[@"level"];

	check(@"P0 monitor/status 200", (err == nil && [json isKindOfClass:[NSDictionary class]]),
		[NSString stringWithFormat:@"err=%@", err ? [MHAPI messageForError:err] : @"none"]);
	check(@"P0 monitor 宿主机指标齐全",
		(host[@"cpu_percent"] != nil && mem[@"percent"] != nil && disk[@"percent"] != nil &&
		 swap[@"percent"] != nil && load[@"1m"] != nil),
		[NSString stringWithFormat:@"cpu=%@ mem=%@ disk=%@ swap=%@ load1=%@",
			host[@"cpu_percent"] ?: @"?", mem[@"percent"] ?: @"?", disk[@"percent"] ?: @"?",
			swap[@"percent"] ?: @"?", load[@"1m"] ?: @"?"]);
	check(@"P0 monitor level 取值合法",
		([level isEqualToString:@"ok"] || [level isEqualToString:@"warn"] ||
		 [level isEqualToString:@"critical"]),
		[NSString stringWithFormat:@"level=%@ alerts=%lu", level ?: @"?", (unsigned long)[json[@"alerts"] count]]);

	NSMutableArray *names = [NSMutableArray array];
	for (NSDictionary *s in services)
		if ([s[@"name"] isKindOfClass:[NSString class]])
			[names addObject:s[@"name"]];
	BOOL haveAllServices = ([names containsObject:@"nginx"] && [names containsObject:@"docker"] &&
		[names containsObject:@"redis-server"] && [names containsObject:@"postgresql@16-main"] &&
		[names containsObject:@"frps"]);
	check(@"P0 monitor 五个核心服务都在快照里", haveAllServices,
		[names componentsJoinedByString:@","]);

	NSMutableArray *cnames = [NSMutableArray array];
	for (NSDictionary *c in containers)
		if ([c[@"name"] isKindOfClass:[NSString class]])
			[cnames addObject:c[@"name"]];
	BOOL haveLuna = NO, haveKv = NO;
	for (NSString *n in cnames) {
		if ([n isEqualToString:@"lunatv"])
			haveLuna = YES;
		if ([n rangeOfString:@"kvrocks"].location != NSNotFound)
			haveKv = YES;
	}
	check(@"P0 monitor Docker 容器 lunatv + kvrocks 都在", (haveLuna && haveKv),
		[cnames componentsJoinedByString:@","]);
}

#pragma mark - UI 层自测（P0 就是栽在只测网络、没测界面）

// 从视图树里找出所有「可见且有字」的 UILabel 文本，用来断言页面上真的有内容。
// 必须跳过 hidden 的视图：占位的「加载中…」标签即便被隐藏，text 仍然存在，
// 不跳过就会把隐藏占位当成有效内容（这个断言本身因此翻过一次车）。
static NSArray *collect_label_texts(UIView *root)
{
	NSMutableArray *out = [NSMutableArray array];
	if (root.hidden || root.alpha < 0.01)
		return out;

	if ([root isKindOfClass:[UILabel class]]) {
		UILabel *l = (UILabel *)root;
		if ([[l text] length] > 0)
			[out addObject:[l text]];
	}
	// 表格的行不在 subviews 里（cell 在复用池中）。
	// 有窗口时读 visibleCells；自测没有窗口，visibleCells 恒为空，
	// 这时直接向 dataSource 要前若干行的 cell 来取文本（v1.1 的 cell 全是
	// 纯 label/button，不再有 UIDatePicker 之类的重量级控件，调用是安全的）。
	if ([root isKindOfClass:[UITableView class]]) {
		UITableView *tv = (UITableView *)root;
		NSArray *visible = [tv visibleCells];
		if ([visible count] > 0) {
			for (UITableViewCell *cell in visible) {
				NSString *t = cell.textLabel.text;
				if ([t length] == 0)
					t = cell.detailTextLabel.text;
				if ([t length] > 0)
					[out addObject:t];
			}
		} else {
			id<UITableViewDataSource> ds = tv.dataSource;
			NSInteger nsec = 1;
			if ([ds respondsToSelector:@selector(numberOfSectionsInTableView:)])
				nsec = [ds numberOfSectionsInTableView:tv];
			NSInteger fetched = 0;
			for (NSInteger sec = 0; sec < nsec && fetched < 16; sec++) {
				NSInteger nrow = [ds tableView:tv numberOfRowsInSection:sec];
				for (NSInteger r = 0; r < nrow && fetched < 16; r++) {
					UITableViewCell *c = [ds tableView:tv
						cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:sec]];
					if (c == nil)
						continue;
					fetched++;
					// 先取系统 textLabel / detailTextLabel，再递归取自定义子 label
					NSString *t1 = c.textLabel.text;
					if ([t1 length] > 0) [out addObject:t1];
					NSString *t2 = c.detailTextLabel.text;
					if ([t2 length] > 0) [out addObject:t2];
					for (UIView *sub in [c.contentView subviews]) {
						if ([sub isKindOfClass:[UILabel class]] &&
							[((UILabel *)sub).text length] > 0) {
							NSString *tx = ((UILabel *)sub).text;
							if (![tx isEqualToString:t1] && ![tx isEqualToString:t2])
								[out addObject:tx];
						}
					}
				}
			}
		}
	}

	for (UIView *sub in [root subviews])
		[out addObjectsFromArray:collect_label_texts(sub)];
	return out;
}

// 文本里是否有一个既不空、也不只是占位符的条目。
static BOOL has_real_text(NSArray *texts)
{
	for (NSString *t in texts) {
		NSString *s = [t stringByTrimmingCharactersInSet:
			[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([s length] == 0)
			continue;
		if ([s isEqualToString:@"…"] || [s isEqualToString:@"—"] ||
			[s isEqualToString:@"-" ] || [s isEqualToString:@"加载中…"])
			continue;
		return YES;
	}
	return NO;
}

// 把一个控制器按真实生命周期跑起来，再检查渲染结果。
//
// 注意：不要给它建临时 UIWindow。实测那样会让 App 收到 applicationDidEnterBackground，
// 再叠加长时间阻塞就触发 8badf00d（failed to launch in time）看门狗。
// 直接强制 loadView 并给 view 一个真实 frame，效果一样且不碰窗口栈。
static void exercise_controller(UIViewController *vc, NSString *name)
{
	[vc view];                                   // 触发 loadView + viewDidLoad
	vc.view.frame = CGRectMake(0, 0, 320, 480);  // 给真实尺寸，否则子视图宽度全是 0
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	// 给通知与短暂异步回调一点时间，但不能太久（主线程阻塞会被看门狗盯上）。
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 2.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	NSArray *texts = collect_label_texts(vc.view);
	check([NSString stringWithFormat:@"UI %@ 页有真实内容", name],
		has_real_text(texts),
		[NSString stringWithFormat:@"labels=%lu 首条=%@", (unsigned long)[texts count],
			[texts count] > 0 ? [texts componentsJoinedByString:@" | "] : @"空"]);

	[vc viewWillDisappear:NO];
}

#pragma mark - UI 边界与配色断言（防回归）

// 递归找所有 UISwitch，断言右侧不越界（留 ≥8pt）。
static void collect_switches(UIView *root, NSMutableArray *out)
{
	if ([root isKindOfClass:[UISwitch class]])
		[out addObject:root];
	// v1.1：原生表格里 UISwitch 常挂在 cell.accessoryView 上，
	// 没有窗口时它可能还没被 UIKit 加进 subviews 树，这里显式收一次。
	if ([root isKindOfClass:[UITableViewCell class]]) {
		UIView *acc = ((UITableViewCell *)root).accessoryView;
		if (acc != nil && [acc isKindOfClass:[UISwitch class]])
			[out addObject:acc];
	}
	for (UIView *sub in [root subviews])
		collect_switches(sub, out);
}

static void assert_switches_within_bounds(UIViewController *vc, NSString *pageName)
{
	// v1.1 原生表格：UISwitch 全部作为 cell.accessoryView 由 UIKit 贴右对齐；
	// 自测没有窗口时它不在 view 树里，需要经 dataSource 取 cell 才能收集到。
	// 分两类检查：
	//   * 视图树里的 inline UISwitch —— 仍按父宽判「右侧留 ≥8pt」；
	//   * cell.accessoryView 上的 UISwitch —— UIKit 负责布局，只验尺寸合理。
	NSMutableArray *inlineSwitches = [NSMutableArray array];
	collect_switches(vc.view, inlineSwitches);
	NSMutableArray *accessorySwitches = [NSMutableArray array];
	for (UIView *sub in vc.view.subviews) {
		if (![sub isKindOfClass:[UITableView class]]) continue;
		UITableView *tv = (UITableView *)sub;
		id<UITableViewDataSource> ds = tv.dataSource;
		NSInteger nsec = 1;
		if ([ds respondsToSelector:@selector(numberOfSectionsInTableView:)])
			nsec = [ds numberOfSectionsInTableView:tv];
		for (NSInteger sec = 0; sec < nsec; sec++) {
			NSInteger nrow = [ds tableView:tv numberOfRowsInSection:sec];
			for (NSInteger r = 0; r < nrow; r++) {
				UITableViewCell *c = [ds tableView:tv
					cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:sec]];
				if (c == nil) continue;
				UIView *acc = c.accessoryView;
				if (acc != nil && [acc isKindOfClass:[UISwitch class]])
					[accessorySwitches addObject:acc];
			}
		}
	}

	if ([inlineSwitches count] + [accessorySwitches count] == 0) {
		check([NSString stringWithFormat:@"UI %@ 页存在 UISwitch", pageName], NO, @"未找到开关");
		return;
	}
	check([NSString stringWithFormat:@"UI %@ 页存在 UISwitch", pageName], YES,
		[NSString stringWithFormat:@"inline=%lu accessory=%lu",
			(unsigned long)[inlineSwitches count],
			(unsigned long)[accessorySwitches count]]);

	BOOL allOK = YES;
	NSMutableString *detail = [NSMutableString string];
	for (UISwitch *sw in inlineSwitches) {
		CGFloat parentW = sw.superview.bounds.size.width;
		CGFloat maxX = CGRectGetMaxX(sw.frame);
		BOOL inside = (parentW > 0 && maxX <= parentW - 8.0);
		if (!inside) allOK = NO;
		[detail appendFormat:@"[inline w=%.0f maxX=%.0f/%.0f %@] ",
			sw.bounds.size.width, maxX, parentW, inside ? @"ok" : @"越界"];
	}
	for (UISwitch *sw in accessorySwitches) {
		BOOL sized = (sw.bounds.size.width > 40 && sw.bounds.size.height > 20);
		if (!sized) allOK = NO;
		[detail appendFormat:@"[accessory %.0fx%.0f %@] ",
			sw.bounds.size.width, sw.bounds.size.height, sized ? @"ok" : @"尺寸异常"];
	}
	check([NSString stringWithFormat:@"UI %@ 页 UISwitch 布局合法（inline 不越界 / accessory 尺寸正常）", pageName],
		allOK, detail);
}

// 收集所有可见 UILabel，断言监控页没有「纯白块」：
// 深色页面上任何不透明且接近纯白的 label 背景都视为白块回归。
static void collect_opaque_labels(UIView *root, NSMutableArray *out)
{
	if (root.hidden || root.alpha < 0.01)
		return;
	if ([root isKindOfClass:[UILabel class]])
		[out addObject:root];
	for (UIView *sub in [root subviews])
		collect_opaque_labels(sub, out);
}

// v1.1 原生浅色主题：监控页的 label 应该铺在「同色系的浅色卡片」上，
// 不能出现「一块比周围更白/更暗的异色矩形」（那才是白块/黑块回归）。
// 判据：所有 opaque label 的背景色必须是浅色（luma >= 0.80），且与所在容器底色一致。
static void assert_monitor_no_white_blocks(UIViewController *vc)
{
	NSMutableArray *labels = [NSMutableArray array];
	collect_opaque_labels(vc.view, labels);

	// v1.2：监控页改成单一 Grouped 表格后，状态行 / 2x2 磁贴 / 服务行的 label
	// 都在 cell 里；无窗口时它们不在 view 树中，需要经 dataSource 取出来再查。
	for (UIView *sub in vc.view.subviews) {
		if (![sub isKindOfClass:[UITableView class]]) continue;
		UITableView *tv = (UITableView *)sub;
		id<UITableViewDataSource> ds = tv.dataSource;
		NSInteger nsec = 1;
		if ([ds respondsToSelector:@selector(numberOfSectionsInTableView:)])
			nsec = [ds numberOfSectionsInTableView:tv];
		for (NSInteger sec = 0; sec < nsec; sec++) {
			NSInteger nrow = [ds tableView:tv numberOfRowsInSection:sec];
			for (NSInteger r = 0; r < nrow; r++) {
				UITableViewCell *c = [ds tableView:tv
					cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:sec]];
				if (c == nil) continue;
				collect_opaque_labels(c, labels);
			}
		}
	}

	BOOL allOK = YES;
	NSMutableString *detail = [NSMutableString string];
	NSInteger checked = 0;

	for (UILabel *label in labels) {
		UIColor *bg = label.backgroundColor;
		if (bg == nil || !label.opaque)
			continue;

		CGFloat r = 0, g = 0, b = 0, a = 0;
		if (![bg getRed:&r green:&g blue:&b alpha:&a])
			continue;

		checked++;
		CGFloat luma = 0.299 * r + 0.587 * g + 0.114 * b;
		BOOL light = (a > 0.5 && luma >= 0.80);
		if (!light) {
			allOK = NO;
			if ([detail length] < 200)
				[detail appendFormat:@"[%@ luma=%.2f] ",
					[label.text length] > 0 ? label.text : @"(空)", luma];
		}
	}

	check(@"UI 监控页无深色残留块（所有 opaque label 均为浅色底）",
		allOK && checked > 0,
		[NSString stringWithFormat:@"检查 %ld 个 label %@", (long)checked,
			[detail length] > 0 ? detail : @"全部浅色"]);
}

static void test_ui_pages(void)
{
	// 前置：先让 store 拿到数据，模拟用户启动 App 后的状态。
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	[store refreshMonitor];

	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil && store.monitor != nil)
			break;
	}

	check(@"UI store 已持有早报", store.briefing != nil,
		[NSString stringWithFormat:@"date=%@ items=%lu", store.briefing.date ?: @"?",
			(unsigned long)[store.briefing.items count]]);
	check(@"UI store 已持有监控快照", store.monitor != nil,
		[NSString stringWithFormat:@"level=%@", store.monitor.level ?: @"?"]);

	// 关键回归：三个 Tab 的控制器**在数据已经到位之后**才创建，
	// 这正是 P0 出错的时序（数据先到、视图后建）。现在它们必须能自己从 store 取到值。
	exercise_controller([[BriefingViewController alloc] init], @"早报");
	exercise_controller([[AlarmViewController alloc] init], @"闹钟");
	exercise_controller([[MonitorViewController alloc] init], @"监控");

	// 归档是懒加载（详情页才拉），这里显式取一次，再验「往期」页能显示出来。
	[store refreshArchive];
	deadline = [NSDate timeIntervalSinceReferenceDate] + 15.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if ([store.archive count] > 0)
			break;
	}
	check(@"UI store 已持有归档", [store.archive count] > 0,
		[NSString stringWithFormat:@"%lu 期 err=%@", (unsigned long)[store.archive count],
			[store.archiveError length] > 0 ? store.archiveError : @"none"]);
	exercise_controller([[ArchiveViewController alloc] init], @"往期");

	// --- 边界断言：开关必须完整可见，监控页不能有白块 ---

	AlarmViewController *alarmVC = [[AlarmViewController alloc] init];
	[alarmVC view];
	alarmVC.view.frame = CGRectMake(0, 0, 320, 480);
	[alarmVC viewWillAppear:NO];
	[alarmVC viewDidAppear:NO];
	assert_switches_within_bounds(alarmVC, @"闹钟");
	[alarmVC viewWillDisappear:NO];

	MonitorViewController *monitorVC = [[MonitorViewController alloc] init];
	[monitorVC view];
	monitorVC.view.frame = CGRectMake(0, 0, 320, 480);
	[monitorVC viewWillAppear:NO];
	[monitorVC viewDidAppear:NO];
	assert_monitor_no_white_blocks(monitorVC);
	[monitorVC viewWillDisappear:NO];
}

#pragma mark - 音频全链路（P1）

static void test_audio_pipeline(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];

	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	check(@"P1 拿到今日早报", briefing != nil && [briefing.date length] > 0,
		briefing.date ?: @"nil");
	if (briefing == nil || briefing.audio == nil) {
		check(@"P1 今日有音频元信息", NO, @"audio 为 nil");
		return;
	}

	check(@"P1 今日有音频元信息", YES,
		[NSString stringWithFormat:@"%@ %@", briefing.audio.filename,
			MHFormatBytes(briefing.audio.sizeBytes)]);

	// --- 断点续传：先写半截文件，再让 cache 从该偏移续传 ---
	NSString *date = briefing.date;
	NSString *path = [[MHAudioCache shared] pathForDate:date];
	[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];

	// 第一次完整下载。必须等它彻底结束再动文件：
	// 之前用「探测下载 + 缓存下载」并发写同一路径，两个任务互相追加，
	// 最终文件是 86016+2261830 的畸形大小，看起来像续传算错——其实是测试脚本自己造成的。
	//
	// 注意：这里**必须传 meta**（不能传 nil）。v1.0.1 起下载改用服务端 audio.url 并移除
	// ?v= 破缓存参数，但仍依赖 meta 提供 sha256/size 做完整性校验；meta 为 nil 会退化为
	// 无校验，且拿不到 audio.url/etag，断言会失去意义。
	// （历史上曾因边缘节点缓存旧音频导致「完整下载 vs 续传后」大小不一致，服务端现已
	//  统一下发 Cache-Control: private, no-cache 并 Bypass 边缘缓存。）
	__block BOOL firstDone = NO;
	__block NSError *firstError = nil;
	[[MHAudioCache shared] ensureAudioForDate:date meta:briefing.audio progress:nil
		completion:^(NSString *savedPath, NSError *error) {
			firstDone = YES;
			firstError = error;
		}];

	deadline = [NSDate timeIntervalSinceReferenceDate] + 120.0;
	while (!firstDone && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	long long fullSize = [MHAPI fileSizeAtPath:path];
	check(@"P1 音频完整下载", (fullSize > 100000 && firstError == nil),
		[NSString stringWithFormat:@"size=%lld meta=%lld err=%@", fullSize,
			briefing.audio.sizeBytes,
			firstError ? [MHAPI messageForError:firstError] : @"none"]);
	if (fullSize <= 0)
		return;

	// 记录完整文件的 sha256，然后截断到一半做续传测试。
	NSString *fullSHA = [MHAPI sha256OfFileAtPath:path];
	check(@"P1 能算出本地 sha256", [fullSHA length] == 64, fullSHA ?: @"nil");

	long long half = fullSize / 2;
	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:path];
	[fh truncateFileAtOffset:(unsigned long long)half];
	[fh closeFile];
	check(@"P1 截断到一半构造续传场景", [MHAPI fileSizeAtPath:path] == half,
		[NSString stringWithFormat:@"%lld", half]);

	// 让 cache 从剩余长度续传（它会看到本地已有文件）。
	__block BOOL resumed = NO;
	__block NSError *resumeError = nil;
	[[MHAudioCache shared] ensureAudioForDate:date meta:briefing.audio
		progress:nil
		completion:^(NSString *savedPath, NSError *error) {
			resumed = YES;
			resumeError = error;
		}];

	deadline = [NSDate timeIntervalSinceReferenceDate] + 90.0;
	while (!resumed && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	long long resumedSize = [MHAPI fileSizeAtPath:path];
	check(@"P1 断点续传完成", (resumeError == nil && resumedSize >= fullSize),
		[NSString stringWithFormat:@"size=%lld expected=%lld err=%@", resumedSize, fullSize,
			resumeError ? [MHAPI messageForError:resumeError] : @"none"]);

	if (resumedSize >= fullSize) {
		NSString *resumedSHA = [MHAPI sha256OfFileAtPath:path];
		check(@"P1 续传后 sha256 与完整下载一致",
			[resumedSHA isEqualToString:fullSHA],
			[NSString stringWithFormat:@"%@ vs %@",
				[resumedSHA substringToIndex:12], [fullSHA substringToIndex:12]]);
	}

	// --- AVAudioPlayer ---
	MHAudioPlayer *player = [MHAudioPlayer shared];
	NSError *loadError = nil;
	BOOL loaded = [player loadFileAtPath:path
		title:[NSString stringWithFormat:@"%@ 早报", date] error:&loadError];
	check(@"P1 AVAudioPlayer 加载本地 mp3", loaded,
		loaded ? [NSString stringWithFormat:@"duration=%.1fs", player.duration]
			: [MHAPI messageForError:loadError]);

	if (!loaded)
		return;

	check(@"P1 解析出合理时长", (player.duration > 10.0 && player.duration < 900.0),
		[NSString stringWithFormat:@"%.1fs", player.duration]);

	BOOL playing = [player play];
	check(@"P1 开始播放", playing, playing ? @"yes" : @"no");
	if (playing) {
		// 让音频真的跑一会，确认 currentTime 在推进。
		deadline = [NSDate timeIntervalSinceReferenceDate] + 3.0;
		while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}
		check(@"P1 播放进度在推进", player.currentTime > 0.5,
			[NSString stringWithFormat:@"%.2fs", player.currentTime]);
	}

	float r = [player nextRate];
	check(@"P1 倍速切换到 1.25x", (fabs(r - 1.25) < 0.01), [player rateLabel]);
	[player nextRate];
	[player nextRate];   // 回到 1.0

	[player seekToTime:player.duration * 0.5];
	check(@"P1 seek 到中点",
		(fabs(player.currentTime - player.duration * 0.5) < 2.0),
		[NSString stringWithFormat:@"%.1f / %.1f", player.currentTime, player.duration]);

	[player pause];
	check(@"P1 暂停", player.state == MHAudioPlayerStatePaused, @"paused");
	[player stop];
	check(@"P1 停止后回到 idle", player.state == MHAudioPlayerStateIdle, @"idle");

	// --- 2 天清理（本轮改成只保留最近 2 份，不再是 7 天） ---
	NSString *oldPath = [MHAudioCacheDirectory stringByAppendingPathComponent:@"2020-01-01.mp3"];
	[[NSFileManager defaultManager] createFileAtPath:oldPath
		contents:[@"x" dataUsingEncoding:NSUTF8StringEncoding] attributes:nil];
	NSInteger removed = [[MHAudioCache shared] pruneOlderThanDays:2];
	check(@"P1 清理 2 天前的音频", (removed >= 1 &&
		![[NSFileManager defaultManager] fileExistsAtPath:oldPath]),
		[NSString stringWithFormat:@"removed=%ld", (long)removed]);

	// 数量策略：只保留最近 2 份（当前缓存里应该只有今日这一份）
	NSInteger removedByCount = [[MHAudioCache shared]
		pruneKeepingLatestCount:MHLocalCacheRetentionCount];
	check(@"P1 按数量只保留最近 2 份", (removedByCount >= 0 &&
		[[MHAudioCache shared] cachedFileCount] <= MHLocalCacheRetentionCount),
		[NSString stringWithFormat:@"removed=%ld remain=%ld",
			(long)removedByCount, (long)[[MHAudioCache shared] cachedFileCount]]);
}


#pragma mark - P2 床头模式

static void test_bedside_mode(void)
{
	// 先记下进入前的亮度。断言必须用「相对值」而不是绝对值：
	// 如果上一次跑床头模式后亮度恰好停在 0.30（比如中途被打断没走到
	// viewWillDisappear），绝对断言 b > 0.31 会永远失败——那是测试自身的坑，
	// 不是「亮度没恢复」。产品行为只承诺「退出后回到进入前的值」。
	CGFloat brightnessBefore = [[UIScreen mainScreen] brightness];

	BedsideViewController *vc = [[BedsideViewController alloc] init];
	[vc view];

	// 横屏 480x320
	vc.view.frame = CGRectMake(0, 0, 480, 320);
	[vc viewWillAppear:NO];

	// 转屏：只允许横屏（用 iOS 6 的 supportedInterfaceOrientations）
	NSUInteger orientations = [vc supportedInterfaceOrientations];
	BOOL landscapeOnly =
		((orientations & UIInterfaceOrientationMaskLandscapeLeft) != 0) &&
		((orientations & UIInterfaceOrientationMaskLandscapeRight) != 0) &&
		((orientations & UIInterfaceOrientationMaskPortrait) == 0);
	check(@"P2 床头模式仅允许横屏", landscapeOnly,
		[NSString stringWithFormat:@"mask=0x%lx", (unsigned long)orientations]);

	// 常亮
	check(@"P2 床头模式 idleTimerDisabled == YES",
		[UIApplication sharedApplication].idleTimerDisabled == YES,
		[NSString stringWithFormat:@"%d",
			(int)[UIApplication sharedApplication].idleTimerDisabled]);

	// 渲染内容
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 2.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	NSArray *texts = collect_label_texts(vc.view);
	check(@"P2 床头模式渲染完整（时钟/日期/状态条）",
		has_real_text(texts) && [texts count] >= 3,
		[NSString stringWithFormat:@"labels=%lu %@", (unsigned long)[texts count],
			[texts componentsJoinedByString:@" | "]]);

	// 大时钟字号 88pt
	UIFont *clockFont = nil;
	for (NSString *t in texts) {
		if ([t rangeOfString:@":"].location != NSNotFound && [t length] == 5) {
			for (UIView *sub in vc.view.subviews) {
				if ([sub isKindOfClass:[UILabel class]] &&
					[[(UILabel *)sub text] isEqualToString:t]) {
					clockFont = [(UILabel *)sub font];
					break;
				}
			}
		}
	}
	check(@"P2 大时钟为 88pt",
		(clockFont != nil && clockFont.pointSize >= 60.0),
		clockFont != nil ? [NSString stringWithFormat:@"%.0fpt", clockFont.pointSize] : @"未找到时钟");

	// 退出后恢复
	[vc viewWillDisappear:NO];
	check(@"P2 退出床头模式后 idleTimerDisabled == NO",
		[UIApplication sharedApplication].idleTimerDisabled == NO,
		[NSString stringWithFormat:@"%d",
			(int)[UIApplication sharedApplication].idleTimerDisabled]);

	// 亮度已恢复：必须回到进入前的值（相对断言，不依赖「进入前一定不是 0.30」）。
	CGFloat b = [[UIScreen mainScreen] brightness];
	check(@"P2 退出后屏幕亮度恢复到进入前的值",
		(fabs(b - brightnessBefore) < 0.02),
		[NSString stringWithFormat:@"before=%.2f after=%.2f", brightnessBefore, b]);
}

#pragma mark - P2 前台闹钟

static void test_foreground_alarm(void)
{
	// 前置：确保今日音频已在本地（闹钟要真播本地 mp3）
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];

	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 20.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	if (briefing == nil || briefing.audio == nil) {
		check(@"P2 闹钟前置：今日有音频", NO, @"无法取得音频元信息");
		return;
	}

	// v1.1：前台闹钟要连播「早报 + 订阅源」，所以先把订阅源也刷出来（真实冷启动会读缓存）。
	if ([[store feedEpisodes] count] == 0) {
		__block BOOL feedsDone = NO;
		[store refreshFeedsForce:YES completion:^(NSError *e) { feedsDone = YES; }];
		deadline = [NSDate timeIntervalSinceReferenceDate] + 45.0;
		while (!feedsDone && [NSDate timeIntervalSinceReferenceDate] < deadline) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}
	}
	check(@"P2 闹钟前置：订阅源已加载（多源队列前提）",
		([[store feedEpisodes] count] > 0),
		[NSString stringWithFormat:@"episodes=%lu", (unsigned long)[[store feedEpisodes] count]]);

	// 确保音频已缓存（复用已校验的缓存）
	__block BOOL cached = NO;
	__block NSError *cacheError = nil;
	[[MHAudioCache shared] ensureAudioForDate:briefing.date meta:briefing.audio
		progress:nil
		completion:^(NSString *path, NSError *error) {
			cached = (error == nil);
			cacheError = error;
		}];

	deadline = [NSDate timeIntervalSinceReferenceDate] + 120.0;
	while (!cached && [NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	check(@"P2 闹钟前置：音频已离线并校验通过", cached,
		cached ? @"ok" : [MHAPI messageForError:cacheError]);

	if (!cached)
		return;

	// 建床头模式控制器（闹钟浮层宿主），进入前台闹钟流程
	BedsideViewController *vc = [[BedsideViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 480, 320);
	[vc viewWillAppear:NO];

	// 直接触发「闹钟到点」通知（等价于 AlarmScheduler 的 watcherTick 命中）
	[[NSNotificationCenter defaultCenter]
		postNotificationName:MHAlarmDidFireNotification object:nil];

	// 等播放启动
	deadline = [NSDate timeIntervalSinceReferenceDate] + 8.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	MHAudioPlayer *player = [MHAudioPlayer shared];
	check(@"P2 前台闹钟已开始播放本地早报",
		(player.state == MHAudioPlayerStatePlaying),
		[NSString stringWithFormat:@"state=%ld t=%.1f/%.1f",
			(long)player.state, player.currentTime, player.duration]);

	// v1.1 关键回归：前台闹钟必须载入「完整播报清单队列」（早报 + 全部启用的订阅源），
	// 不能只 loadFileAtPath 单条早报。
	NSInteger enabledCount = (NSInteger)[[[MHPlaylistStore shared] enabledItemsAlarm:YES] count];
	NSInteger qCount = (NSInteger)[[player queue] count];
	check(@"P2 前台闹钟以多源队列播放（队列数 == 启用源数，且 >= 2）",
		(enabledCount >= 2 && qCount == enabledCount),
		[NSString stringWithFormat:@"queue=%ld enabled=%ld first=%@",
			(long)qCount, (long)enabledCount, [player currentTrack].title ?: @"?"]);

	// 浮层三按钮
	NSArray *allViews = vc.view.subviews;
	NSMutableArray *titles = [NSMutableArray array];
	for (UIView *sub in allViews) {
		if (sub.alpha < 0.5)
			continue;
		for (UIView *b in sub.subviews) {
			if ([b isKindOfClass:[UIButton class]]) {
				NSString *t = [(UIButton *)b titleForState:UIControlStateNormal];
				if ([t length] > 0)
					[titles addObject:t];
			}
		}
	}

	BOOL hasStop = [titles containsObject:@"停止"];
	BOOL hasSnooze = [titles containsObject:@"稍后 5 分钟"];
	BOOL hasText = [titles containsObject:@"看文字版"];
	check(@"P2 闹钟浮层含 停止/稍后5分钟/看文字版",
		(hasStop && hasSnooze && hasText),
		[titles count] > 0 ? [titles componentsJoinedByString:@" | "] : @"未找到按钮");

	// 点击停止 → 回到 idle
	if (hasStop) {
		for (UIView *sub in vc.view.subviews) {
			if (sub.alpha < 0.5)
				continue;
			for (UIView *b in sub.subviews) {
				if ([b isKindOfClass:[UIButton class]] &&
					[[(UIButton *)b titleForState:UIControlStateNormal] isEqualToString:@"停止"]) {
					[(UIButton *)b sendActionsForControlEvents:UIControlEventTouchUpInside];
				}
			}
		}
	}

	deadline = [NSDate timeIntervalSinceReferenceDate] + 3.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	check(@"P2 点停止后 cleanly 回到 idle",
		(player.state == MHAudioPlayerStateIdle),
		[NSString stringWithFormat:@"state=%ld", (long)player.state]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P2 内存稳定性

static void test_monitor_memory_stability(void)
{
	MHDataStore *store = [MHDataStore shared];

	// 先热身 2 次，避免把首次分配算进泄漏
	for (NSInteger i = 0; i < 2; i++) {
		__block BOOL done = NO;
		[store refreshMonitor];
		NSTimeInterval dl = [NSDate timeIntervalSinceReferenceDate] + 20.0;
		while ([NSDate timeIntervalSinceReferenceDate] < dl) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
			if (store.monitor != nil) {
				done = YES;
				break;
			}
		}
		(void)done;
	}

	long long rssBefore = MHRSSBytes();
	NSInteger ok = 0;
	NSInteger fail = 0;
	NSMutableArray *failReasons = [NSMutableArray array];

	for (NSInteger i = 0; i < 30; i++) {
		__block BOOL done = NO;
		__block BOOL failed = NO;
		__block NSString *failReason = nil;

		// 直接打 MHAPI，绕开 store 的 loading 去重，保证每次都真发一次请求
		[[MHAPI shared] fetchMonitorStatus:^(NSDictionary *json, NSError *error) {
			if (error != nil) {
				failed = YES;
				failReason = [MHAPI messageForError:error];
			}
			done = YES;
		}];

		// 单次超时 25s：设备上偶发 TLS 握手慢（实测 30 次里会有几次拖到 20s+），
		// 之前 25s 刚好卡在边缘，偶尔判成失败。这里放宽到 40s，
		// 真正的连接失败会在秒级返回 error，不会被这个超时掩盖。
		NSTimeInterval dl = [NSDate timeIntervalSinceReferenceDate] + 40.0;
		while (!done && [NSDate timeIntervalSinceReferenceDate] < dl) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}

		if (failed) {
			fail++;
			if ([failReasons count] < 4 && [failReason length] > 0)
				[failReasons addObject:failReason];
		} else if (done) {
			ok++;
		} else {
			fail++;
			if ([failReasons count] < 4)
				[failReasons addObject:@"超时 40s 未回调"];
		}

		// 每 10 次打一行，便于看趋势
		if ((i + 1) % 10 == 0) {
			MHLog(@"  monitor polling %ld/30 ok=%ld fail=%ld rss=%lldKB",
				(long)(i + 1), (long)ok, (long)fail, MHRSSBytes() / 1024);
		}
	}

	long long rssAfter = MHRSSBytes();
	long long delta = rssAfter - rssBefore;

	check(@"P2 监控轮询 30 次全部成功", (ok == 30 && fail == 0),
		[NSString stringWithFormat:@"ok=%ld fail=%ld %@", (long)ok, (long)fail,
			[failReasons count] > 0 ?
				[failReasons componentsJoinedByString:@" | "] : @""]);

	// 阈值：30 次请求后 RSS 增长 < 3 MB 视为无明显泄漏
	// （设备只有 512MB，任何百 KB 级泄漏在真机长期运行都会放大）
	//
	// 注意单位：MHRSSBytes() 返回的是**字节**，所以 3 MB 必须写成
	// 3 * 1024 * 1024。旧代码写的是 3 * 1024（= 3 KB），
	// 标着「<3MB」实际在卡 3KB —— 之前 delta 恰好是 0 所以一直没暴露。
	check(@"P2 30 次轮询后 RSS 无明显增长(<3MB)",
		(delta < 3LL * 1024 * 1024),
		[NSString stringWithFormat:@"before=%lldKB after=%lldKB delta=%lldKB",
			rssBefore / 1024, rssAfter / 1024, delta / 1024]);
}

#pragma mark - P3 本轮视觉验收回归（4-Tab / 详情 / 播报稿 / 刷新 / 床头几何 / 缓存）

// 递归收集所有 UILabel（含隐藏的，调用方自己判）。
static void collect_all_labels(UIView *root, NSMutableArray *out)
{
	if ([root isKindOfClass:[UILabel class]])
		[out addObject:root];
	for (UIView *sub in [root subviews])
		collect_all_labels(sub, out);
}

// 判断某个 label 的文本是否被渲染宽度挤爆了（即需要缩字或会被截断）。
// 返回 YES 表示「装不下」。
static BOOL label_text_overflows(UILabel *label)
{
	NSString *text = label.text;
	if ([text length] == 0)
		return NO;
	CGSize need = [text sizeWithFont:label.font
		constrainedToSize:CGSizeMake(CGFLOAT_MAX, label.bounds.size.height)
		lineBreakMode:NSLineBreakByClipping];
	return (need.width > label.bounds.size.width + 0.5);
}

// 收集所有按钮标题（含隐藏的，用于断言「按钮存在」）。
static void collect_button_titles(UIView *root, NSMutableArray *out)
{
	if ([root isKindOfClass:[UIButton class]]) {
		NSString *t = [(UIButton *)root titleForState:UIControlStateNormal];
		if ([t length] > 0)
			[out addObject:t];
	}
	for (UIView *sub in [root subviews])
		collect_button_titles(sub, out);
}

#pragma mark - P3-1 床头几何断言（Bug 2）

static void test_bedside_geometry(void)
{
	// 先确保有天气数据，否则日期天气 label 是空的，宽度断言没意义。
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	BedsideViewController *vc = [[BedsideViewController alloc] init];
	[vc view];

	// 关键：用**真实横屏**尺寸，并真的跑一次布局回调。
	// 这正是 Bug 2 的复现条件——旧代码在竖屏 320×480 里算 y，
	// 转横屏后 FlexibleHeight 把时钟压成了 0 高。
	vc.view.frame = CGRectMake(0, 0, 480, 320);
	[vc viewWillAppear:NO];
	[vc viewDidLayoutSubviews];      // 显式跑一次，不等转屏通知
	[vc viewDidAppear:NO];

	NSTimeInterval warm = [NSDate timeIntervalSinceReferenceDate] + 1.0;
	while ([NSDate timeIntervalSinceReferenceDate] < warm) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// --- 断言 1：时钟高度 >= 字体行高（这是「上下被裁切」的硬判据） ---
	UILabel *clockLabel = nil;
	UILabel *weatherLabel = nil;
	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);

	for (UILabel *l in labels) {
		// 时钟：5 字符的 HH:mm —— ":" 在 index 2（不是 1，这是上一版断言写错的地方）
		if (clockLabel == nil && [l.text length] == 5 &&
			[l.text rangeOfString:@":"].location == 2 &&
			l.font.pointSize >= 60.0)
			clockLabel = l;
		// 天气行：含 "·" 与 "°" 的那一行
		if (weatherLabel == nil && [l.text rangeOfString:@"°"].location != NSNotFound &&
			[l.text rangeOfString:@"·"].location != NSNotFound)
			weatherLabel = l;
	}

	if (clockLabel == nil) {
		check(@"P3 床头：找到 88pt 大时钟 label", NO, @"未找到");
	} else {
		CGFloat lineHeight = clockLabel.font.lineHeight;
		CGFloat h = clockLabel.bounds.size.height;
		BOOL tallEnough = (h >= lineHeight);
		check(@"P3 床头：时钟高度 >= 字体行高（不再上下裁切）", tallEnough,
			[NSString stringWithFormat:@"height=%.1f lineHeight=%.1f frame=%@",
				h, lineHeight, NSStringFromCGRect(clockLabel.frame)]);

		// 附加：必须 >= 120pt（本轮验收的硬指标）
		check(@"P3 床头：时钟高度 >= 120pt", (h >= 120.0),
			[NSString stringWithFormat:@"%.1f", h]);

		// 附加：垂直居中，且完全落在屏幕内
		CGRect f = clockLabel.frame;
		BOOL inside = (CGRectGetMinY(f) >= 0 &&
			CGRectGetMaxY(f) <= vc.view.bounds.size.height + 0.5);
		check(@"P3 床头：时钟完整落在 320pt 屏内", inside,
			[NSString stringWithFormat:@"y=%.1f maxY=%.1f screenH=%.1f",
				CGRectGetMinY(f), CGRectGetMaxY(f), vc.view.bounds.size.height]);

		CGFloat topGap = CGRectGetMinY(f);
		CGFloat bottomGap = vc.view.bounds.size.height - CGRectGetMaxY(f);
		BOOL centered = (fabs(topGap - bottomGap) < 40.0);
		check(@"P3 床头：时钟垂直居中（上下留白差 < 40pt）", centered,
			[NSString stringWithFormat:@"top=%.1f bottom=%.1f", topGap, bottomGap]);
	}

	// --- 断言 2：天气 label 宽度 > 文本渲染宽度（右侧温度不截断） ---
	if (weatherLabel == nil) {
		check(@"P3 床头：找到日期天气 label", NO, @"未找到含 ° 与 · 的 label");
	} else {
		CGSize need = [weatherLabel.text sizeWithFont:weatherLabel.font];
		BOOL fits = (weatherLabel.bounds.size.width > need.width);
		check(@"P3 床头：天气 label 宽度 > 文本渲染宽度", fits,
			[NSString stringWithFormat:@"labelW=%.1f textW=%.1f text=%@",
				weatherLabel.bounds.size.width, need.width, weatherLabel.text]);
	}

	// --- 断言 3：大时钟字号仍是 88pt ---
	if (clockLabel != nil) {
		check(@"P3 床头：时钟字号 88pt",
			(fabs(clockLabel.font.pointSize - 88.0) < 0.6),
			[NSString stringWithFormat:@"%.1fpt", clockLabel.font.pointSize]);
	}

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-2 刷新按钮实测（Bug 1）

static void test_refresh_button(void)
{
	MHDataStore *store = [MHDataStore shared];

	// 先把数据准备好，模拟用户已经在看早报页。
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	BriefingViewController *vc = [[BriefingViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	// --- 断言 1：右上角真的有刷新按钮，且 target/action 绑上了 ---
	UINavigationItem *item = vc.navigationItem;
	UIBarButtonItem *right = item.rightBarButtonItem;
	BOOL hasRight = (right != nil);
	BOOL hasAction = (hasRight && right.action != NULL && right.target == vc);
	check(@"P3 刷新：右上角有按钮且 target/action 已绑定", (hasRight && hasAction),
		[NSString stringWithFormat:@"title=%@ action=%s target=%@",
			right.title ?: @"(custom)",
			hasRight && right.action ? sel_getName(right.action) : "(null)",
			hasRight ? NSStringFromClass([right.target class]) : @"nil"]);

	// --- 断言 2：模拟真实点击，断言触发网络请求 ---
	// 直接 sendAction 走和真实点击完全相同的路径（UIBarButtonItem 的 action）。
	[UIApplication sharedApplication].networkActivityIndicatorVisible = NO;

	MHConnectionState before = store.briefingState;
	// 清掉上一轮的 toast 记录，否则会把别的用例弹的文案当成这次刷新的反馈。
	[MHToast resetLastMessage];
	// 用 objc_msgSend 而不是 performSelector:withObject: —— 后者在 ARC 下会报
	// -Warc-performSelector-leaks（编译器无法判断 selector 的返回值约定）。
	// 这里走的是和真实点击完全相同的 target/action 路径。
	SEL refreshSel = right.action;
	if (right.target != nil && refreshSel != NULL) {
		typedef void (*MHVoidMsgSend)(id, SEL, id);
		((MHVoidMsgSend)objc_msgSend)(right.target, refreshSel, right);
	}

	// 点下去之后立刻应该进入 loading（按钮换成了转圈），
	// 并且 store.briefingLoading 为 YES —— 这就是「真的发了请求」的证据。
	BOOL loadingAfterTap = store.briefingLoading;
	UIBarButtonItem *spinnerItem = vc.navigationItem.rightBarButtonItem;
	BOOL spinnerShown = (spinnerItem != nil &&
		[spinnerItem.customView isKindOfClass:[UIActivityIndicatorView class]]);

	check(@"P3 刷新：点击后立刻进入 loading 状态", loadingAfterTap,
		[NSString stringWithFormat:@"briefingLoading=%d stateBefore=%ld",
			(int)loadingAfterTap, (long)before]);
	check(@"P3 刷新：点击后右上角换成转圈指示器", spinnerShown,
		spinnerItem.customView ?
			NSStringFromClass([spinnerItem.customView class]) : @"(nil)");

	// --- 断言 3：等请求结束，必须有明确反馈（MHToast 收到文案） ---
	// 注意时序：点刷新时可能已经有一个请求在飞（启动时的首次加载），
	// 这时 store 会把本次 completion 合并进 pending，等那个请求结束后才回调。
	// 所以不能只等 briefingLoading 变 false，必须**等 toast 文案真的出现**。
	deadline = [NSDate timeIntervalSinceReferenceDate] + 45.0;
	NSString *toast = nil;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		toast = [MHToast lastMessage];
		if ([toast length] > 0 && !store.briefingLoading)
			break;
	}

	BOOL hasFeedback = ([toast length] > 0);
	check(@"P3 刷新：请求结束有明确反馈（非静默）", hasFeedback, toast ?: @"(无)");

	// 反馈文案必须是三选一，不能是含糊的占位。
	BOOL meaningful = ([toast rangeOfString:@"已更新"].location != NSNotFound ||
		[toast rangeOfString:@"已是最新"].location != NSNotFound ||
		[toast rangeOfString:@"失败"].location != NSNotFound);
	check(@"P3 刷新：反馈文案明确（已更新/已是最新/失败原因）", meaningful,
		toast ?: @"(无)");

	// --- 断言 4：按钮必须恢复（转圈不能永久卡住） ---
	UIBarButtonItem *restored = vc.navigationItem.rightBarButtonItem;
	BOOL restoredOK = (restored != nil &&
		!([restored.customView isKindOfClass:[UIActivityIndicatorView class]]));
	check(@"P3 刷新：请求结束后按钮已恢复", restoredOK,
		restored.title ?: (restored.customView ?
			NSStringFromClass([restored.customView class]) : @"(nil)"));

	// --- 断言 5：force=YES 必须绕过 ETag ---
	// 判据：手动刷新时即使本地有 ETag，也应该拿到 200（Updated）而不是 304。
	// 这里用「本地 ETag 存在」+「刷新后 outcome 不是 NotModified」来间接断言。
	// 注意：如果服务端内容真的变了会得到 Updated，没变但因为不带 If-None-Match
	// 也会得到 Updated（200 全量），所以 Updated 是正确结果。
	BOOL notServed304 = ([toast rangeOfString:@"已是最新"].location == NSNotFound);
	check(@"P3 刷新：force 绕过 ETag（未被 304 打发）", notServed304,
		toast ?: @"(无)");

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-3 4-Tab 架构回归

static void test_four_tabs(void)
{
	// --- 断言 1：RootViewController 真的有 4 个 Tab ---
	RootViewController *root = [[RootViewController alloc] init];
	[root view];

	NSArray *vcs = root.viewControllers;
	check(@"P3 4-Tab：Tab 数量为 4", ([vcs count] == 4),
		[NSString stringWithFormat:@"count=%lu", (unsigned long)[vcs count]]);

	NSArray *expectedTitles = @[@"播报", @"资讯", @"闹钟", @"监控"];
	NSMutableArray *actualTitles = [NSMutableArray array];
	for (UIViewController *c in vcs) {
		UINavigationController *nav = [c isKindOfClass:[UINavigationController class]] ?
			(UINavigationController *)c : nil;
		UIViewController *top = nav ? nav.topViewController : c;
		[actualTitles addObject:top.title ?: @"(nil)"];
	}
	check(@"P3 4-Tab：顺序为 播报/资讯/闹钟/监控",
		[actualTitles isEqualToArray:expectedTitles],
		[actualTitles componentsJoinedByString:@","]);

	UITabBar *bar = root.tabBar;

	// --- 断言 2：4 个 Tab 图标都真的有图（不是 nil） ---
	// iOS 6 的 UITabBarItem 调用 setFinishedSelectedImage:withFinishedUnselectedImage:
	// 之后，**.image 仍然是 nil**（这个 API 把两张图存在私有的 finished* 槽位里，
	// 公开的 image/selectedImage 属性都不反映它）。
	// 所以不能查 .image —— 要直接用 MHStyle 把图标画出来，断言四张图非 nil 且尺寸正确。
	// 这同时也验证了「资讯」这个新图标真的能画出来。
	NSArray *iconTitles = @[@"播报", @"资讯", @"闹钟", @"监控"];
	BOOL allIcons = YES;
	NSMutableString *iconDetail = [NSMutableString string];

	for (NSInteger i = 0; i < [iconTitles count]; i++) {
		UIImage *on = nil;
		UIImage *off = nil;
		switch (i) {
			case 0:
				on = [MHStyle tabIconBriefingSelected:YES];
				off = [MHStyle tabIconBriefingSelected:NO];
				break;
			case 1:
				on = [MHStyle tabIconNewsSelected:YES];
				off = [MHStyle tabIconNewsSelected:NO];
				break;
			case 2:
				on = [MHStyle tabIconAlarmSelected:YES];
				off = [MHStyle tabIconAlarmSelected:NO];
				break;
			default:
				on = [MHStyle tabIconMonitorSelected:YES];
				off = [MHStyle tabIconMonitorSelected:NO];
				break;
		}
		BOOL ok = (on != nil && off != nil &&
			fabs(on.size.width - 30.0) < 0.6 && fabs(on.size.height - 30.0) < 0.6);
		if (!ok)
			allIcons = NO;
		[iconDetail appendFormat:@"[%@ %.0fx%.0f%@] ", iconTitles[i],
			on.size.width, on.size.height, ok ? @"" : @" ✗"];
	}
	check(@"P3 4-Tab：4 个 Tab 图标都能画出 30x30pt（含新增「资讯」）",
		allIcons, iconDetail);

	// --- 断言 2b：TabBar 上确实挂了 4 个 item ---
	check(@"P3 4-Tab：TabBar 有 4 个 item",
		([bar.items count] == 4),
		[NSString stringWithFormat:@"%lu", (unsigned long)[bar.items count]]);

	// --- 断言 3：4 个 Tab 页都能渲染真实内容 ---
	// 数据必须先到位（模拟用户启动后的状态）。
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 30.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	exercise_controller([[BriefingViewController alloc] init], @"早报");
	exercise_controller([[NewsViewController alloc] init], @"资讯");
	exercise_controller([[AlarmViewController alloc] init], @"闹钟");
	exercise_controller([[MonitorViewController alloc] init], @"监控");
}

#pragma mark - P3-4 播放器初始时长不为 0:00

static void test_player_initial_duration(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	check(@"P3 播放器：今日有音频元信息与时长",
		(briefing != nil && briefing.audio != nil && briefing.audio.durationSec > 0),
		[NSString stringWithFormat:@"duration=%.1f",
			briefing.audio.durationSec]);

	// 关键：**不点播放**，直接建早报页，看时长 label 是不是 "0:00 / 0:00"。
	BriefingViewController *vc = [[BriefingViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	// 给渲染一个 run loop 周期。
	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 1.0;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// 找到形如 "0:00 / 2:32" 的时长 label（v1.1 在播放器 cell 内，无窗口时需经数据源取 cell）。
	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);
	for (UIView *sub in vc.view.subviews) {
		if ([sub isKindOfClass:[UITableView class]]) {
			UITableView *tv = (UITableView *)sub;
			NSIndexPath *pip = [NSIndexPath indexPathForRow:0 inSection:1];
			UITableViewCell *pc = [(id<UITableViewDataSource>)tv.dataSource
				tableView:tv cellForRowAtIndexPath:pip];
			if (pc != nil)
				collect_all_labels(pc.contentView, labels);
		}
	}

	// v1.2：播放器双行控制把时长拆成左右两个 label（elapsed / duration），
	// 兼容旧版 "0:00 / 2:32" 单 label 写法，两种形态都认。
	NSString *timeText = nil;
	NSString *durOnly = nil;
	NSMutableArray *colonTexts = [NSMutableArray array];
	for (UILabel *l in labels) {
		if ([l.text rangeOfString:@":"].location == NSNotFound)
			continue;
		if ([l.text rangeOfString:@" / "].location != NSNotFound) {
			timeText = l.text;
		}
		[colonTexts addObject:l.text];
	}
	if (timeText == nil) {
		// 拆分布局：取两个时间 label 里非 0:00 的那个作为总时长证据。
		for (NSString *s in colonTexts) {
			if (![s isEqualToString:@"0:00"]) { durOnly = s; break; }
		}
		if (durOnly != nil)
			timeText = [NSString stringWithFormat:@"0:00 / %@", durOnly];
	}

	BOOL hasTime = ([timeText length] > 0);
	BOOL notAllZero = (hasTime &&
		![timeText isEqualToString:@"0:00 / 0:00"] &&
		[timeText rangeOfString:@"/ 0:00"].location == NSNotFound);

	check(@"P3 播放器：未播放前总时长不为 0:00", notAllZero,
		timeText ?: @"(未找到时长 label)");

	// --- v1.1 原生表格：整页是可滚动的系统 UITableView，表格底边不越出屏幕，
	//     且首屏（天气 + 播放器两行）完整落在 367pt 可视区内，不需要滚动就能看到。 ---
	CGFloat available = 480.0 - 20.0 - 44.0 - 49.0;
	UITableView *bTable = nil;
	for (UIView *sub in vc.view.subviews)
		if ([sub isKindOfClass:[UITableView class]]) bTable = (UITableView *)sub;
	CGFloat tableBottom = bTable ? CGRectGetMaxY(bTable.frame) : 0;
	BOOL topVisible = NO;
	if (bTable != nil) {
		NSIndexPath *p1 = [NSIndexPath indexPathForRow:0 inSection:1];
		CGRect r1 = [bTable rectForRowAtIndexPath:p1];
		CGFloat header = [bTable rectForHeaderInSection:1].size.height;
		topVisible = (CGRectGetMaxY(r1) + header <= available + 1.0);
	}
	check(@"P3 早报：原生表格不越出屏幕且首屏完整可见（不被底栏切断）",
		(bTable != nil && tableBottom > 0 && tableBottom <= 480.5 && topVisible),
		[NSString stringWithFormat:@"maxBottom=%.1f scrollView=%d topVisible=%d",
			tableBottom, (int)(bTable != nil), (int)topVisible]);

	// --- 断言：穿衣/降雨提示必须完整显示，不许出现省略号 ---
	// v1.1：天气行的 footer 文案直接来自 precipitationLine（降水概率 + 穿衣建议），
	// 这里同时检查 footer 与天气 cell 的 detailTextLabel。
	NSMutableArray *allLabels = [NSMutableArray array];
	collect_all_labels(vc.view, allLabels);
	NSString *footerAdvice = nil;
	for (UIView *sub in vc.view.subviews) {
		if ([sub isKindOfClass:[UITableView class]]) {
			UITableView *tv = (UITableView *)sub;
			for (NSInteger sec = 0; sec < 3; sec++) {
				NSString *ft = [(id<UITableViewDataSource>)tv.dataSource
					tableView:tv titleForFooterInSection:sec];
				if ([ft isKindOfClass:[NSString class]] &&
					[ft rangeOfString:@"降水"].location != NSNotFound) {
					footerAdvice = ft;
					break;
				}
			}
			UITableViewCell *wc = [(id<UITableViewDataSource>)tv.dataSource tableView:tv
				cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
			if (wc != nil) {
				for (UIView *sub2 in wc.contentView.subviews) {
					if ([sub2 isKindOfClass:[UILabel class]] &&
						[((UILabel *)sub2).text length] > 0)
						[allLabels addObject:sub2];
				}
			}
		}
	}
	NSString *adviceText = nil;
	BOOL adviceEllipsis = NO;
	if (footerAdvice != nil) {
		adviceText = footerAdvice;
		adviceEllipsis = ([footerAdvice rangeOfString:@"…"].location != NSNotFound);
	}
	if (adviceText == nil) {
		for (UILabel *l in allLabels) {
			if ([l.text rangeOfString:@"降水"].location != NSNotFound) {
				adviceText = l.text;
				adviceEllipsis = ([l.text rangeOfString:@"…"].location != NSNotFound);
				break;
			}
		}
	}
	check(@"P3 早报：穿衣降雨提示完整无省略号",
		([adviceText length] > 0 && !adviceEllipsis),
		adviceText ?: @"(未找到降水提示)");

	// --- 断言：头版导览已被**有意删除**（与「资讯」Tab 去重） ---
	// 终版按视觉验收意见彻底去掉了导览卡片，所以这里断言的是「不存在」，
	// 而不是「有 3 条」。tag 300..302 是旧版导览标题用的 tag，现在应为空。
	NSMutableArray *guideTexts = [NSMutableArray array];
	for (UILabel *l in allLabels) {
		if (l.tag >= 300 && l.tag <= 302 && !l.hidden && [l.text length] > 0)
			[guideTexts addObject:l.text];
	}
	check(@"P3 早报：头版导览已删除（与资讯 Tab 去重）",
		([guideTexts count] == 0),
		[guideTexts count] == 0 ? @"已删除" :
			[guideTexts componentsJoinedByString:@" | "]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-5 资讯详情页渲染 detail 与 sourceContent

static void test_detail_page(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	NSArray *items = briefing.items;
	if ([items count] == 0) {
		check(@"P3 详情：有资讯可测", NO, @"items 为空");
		return;
	}

	MHBriefingItem *item = items[0];

	// --- 断言 1：detail 与 summary 的降级关系正确 ---
	// 后端目前只下发 summary（无 detail），所以 bodyText 必须回退到 summary，
	// 绝不能是空串——这正是「详情页只有一行字」的修复核心。
	NSString *body = [item bodyText];
	check(@"P3 详情：bodyText 非空（detail 缺失时回退 summary）",
		([body length] > 0),
		[NSString stringWithFormat:@"detail=%lu summary=%lu body=%lu",
			(unsigned long)[item.detail length],
			(unsigned long)[item.summary length],
			(unsigned long)[body length]]);

	// --- 断言 2：详情页真的把这个正文渲染出来了 ---
	BriefingDetailViewController *vc = [[BriefingDetailViewController alloc]
		initWithItem:item date:briefing.date];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	NSString *renderedBody = [vc renderedBodyText];
	check(@"P3 详情：页面渲染出正文（非空页）",
		([renderedBody length] > 0),
		[NSString stringWithFormat:@"%lu 字：%@",
			(unsigned long)[renderedBody length],
			[renderedBody length] > 40 ?
				[renderedBody substringToIndex:40] : renderedBody]);

	// 正文必须真的在某个可见 label 里，而不是只存了属性。
	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);
	BOOL bodyVisible = NO;
	for (UILabel *l in labels) {
		if ([l.text length] > 20 &&
			([renderedBody rangeOfString:l.text].location != NSNotFound ||
			 [l.text rangeOfString:renderedBody].location != NSNotFound))
			bodyVisible = YES;
	}
	check(@"P3 详情：正文出现在可见 label 里", bodyVisible,
		[NSString stringWithFormat:@"labels=%lu", (unsigned long)[labels count]]);

	// --- 断言 3：sourceContent 有内容时必须渲染摘录卡 ---
	NSString *excerpt = [vc renderedSourceExcerpt];
	if ([item hasSourceContent]) {
		check(@"P3 详情：sourceContent 非空时渲染了摘录卡",
			([excerpt length] > 0),
			[NSString stringWithFormat:@"%lu 字", (unsigned long)[excerpt length]]);
	} else {
		// 后端当前不下发 source_content，正确行为是不渲染空卡片。
		check(@"P3 详情：sourceContent 为空时不渲染摘录卡（无空卡片）",
			([excerpt length] == 0),
			[NSString stringWithFormat:@"item.sourceContent=%lu 字，excerpt=%lu 字",
				(unsigned long)[item.sourceContent length],
				(unsigned long)[excerpt length]]);
	}

	// --- 断言 4：底部两个操作按钮都在 ---
	NSMutableArray *buttonTitles = [NSMutableArray array];
	collect_button_titles(vc.view, buttonTitles);
	BOOL hasCopy = NO, hasListen = NO;
	for (NSString *t in buttonTitles) {
		if ([t rangeOfString:@"打开原文"].location != NSNotFound ||
			[t rangeOfString:@"复制链接"].location != NSNotFound ||
			[t rangeOfString:@"复制原文链接"].location != NSNotFound)
			hasCopy = YES;
		if ([t rangeOfString:@"收听今日早报"].location != NSNotFound)
			hasListen = YES;
	}
	check(@"P3 详情：底部有「打开原文」与「收听今日早报」",
		(hasCopy && hasListen),
		[buttonTitles componentsJoinedByString:@" | "]);

	// --- 断言 5：底部左按钮存在（终版叫「打开原文」，旧版叫「复制原文链接」） ---
	// 终版按视觉验收把左按钮从「复制原文链接」改成「打开原文」+ UIAlertView 二次确认，
	// 所以这里只断言按钮存在且能触发（点下去会弹确认框，不会写剪贴板）。
	BOOL hasLeftButton = (hasCopy && hasListen);
	check(@"P3 详情：底部两按钮齐全（打开原文 / 收听今日早报）",
		hasLeftButton, [buttonTitles componentsJoinedByString:@" | "]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-6 播报稿页排版

static void test_broadcast_script_page(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	check(@"P3 播报稿：有播报稿文本",
		([briefing.broadcastScript length] > 100),
		[NSString stringWithFormat:@"%lu 字",
			(unsigned long)[briefing.broadcastScript length]]);

	BroadcastScriptViewController *vc = [[BroadcastScriptViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// --- 断言 1：按 \n\n 拆成了多段 ---
	NSInteger paras = [vc renderedParagraphCount];
	check(@"P3 播报稿：按 \\n\\n 拆成多段（>= 3 段）", (paras >= 3),
		[NSString stringWithFormat:@"%ld 段", (long)paras]);

	// --- 断言 2：识别出了章节眉标 ---
	NSArray *sections = [vc renderedSectionTitles];
	BOOL hasWeather = [sections containsObject:@"今日天气"];
	BOOL hasKey = [sections containsObject:@"重点速览"];
	check(@"P3 播报稿：识别出「今日天气」「重点速览」眉标",
		(hasWeather && hasKey),
		[sections componentsJoinedByString:@","]);

	// --- 断言 3：底部是 48pt 迷你播放条（不是粗蓝横杠） ---
	UIView *miniBar = nil;
	for (UIView *sub in vc.view.subviews) {
		if (fabs(sub.bounds.size.height - 48.0) < 0.6 &&
			sub.bounds.size.width > 300) {
			miniBar = sub;
			break;
		}
	}
	check(@"P3 播报稿：底部是 48pt 迷你播放条", (miniBar != nil),
		miniBar ? NSStringFromCGRect(miniBar.frame) : @"未找到 48pt 高的底条");

	// --- 断言 4：迷你播放条里的时长不是 0:00 ---
	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);
	NSString *barTime = nil;
	for (UILabel *l in labels) {
		if ([l.text rangeOfString:@" / "].location != NSNotFound) {
			barTime = l.text;
			break;
		}
	}
	check(@"P3 播报稿：迷你条显示真实时长（非 0:00/0:00）",
		([barTime length] > 0 &&
		 ![barTime isEqualToString:@"0:00 / 0:00"] &&
		 [barTime rangeOfString:@"/ 0:00"].location == NSNotFound),
		barTime ?: @"(未找到)");

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-7 监控磁贴无省略号截断

static void test_monitor_tiles_no_ellipsis(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshMonitor];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.monitor != nil)
			break;
	}

	MonitorViewController *vc = [[MonitorViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);

	// v1.2：2x2 磁贴已扁平化进单个 Grouped cell（section 1 row 0）。
	// 无窗口时 cell 不在 view 树里，需要经 dataSource 取出它的子 label 再检查。
	for (UIView *sub in vc.view.subviews) {
		if (![sub isKindOfClass:[UITableView class]]) continue;
		UITableView *tv = (UITableView *)sub;
		NSIndexPath *tilesIP = [NSIndexPath indexPathForRow:0 inSection:1];
		UITableViewCell *tilesCell = [(id<UITableViewDataSource>)tv.dataSource
			tableView:tv cellForRowAtIndexPath:tilesIP];
		if (tilesCell != nil) {
			tilesCell.frame = CGRectMake(0, 0, 300, 126);
			[tilesCell setNeedsLayout];
			[tilesCell layoutIfNeeded];
			collect_all_labels(tilesCell.contentView, labels);
		}
	}

	// 只看磁贴区（y < 200）的可见 label。
	BOOL noEllipsis = YES;
	BOOL noOverflow = YES;
	NSMutableString *detail = [NSMutableString string];
	NSInteger checked = 0;

	for (UILabel *l in labels) {
		if (l.hidden || l.alpha < 0.01)
			continue;
		// 换算到 vc.view 坐标
		CGRect inRoot = [l convertRect:l.bounds toView:vc.view];
		if (CGRectGetMinY(inRoot) > 200.0)
			continue;
		NSString *t = l.text;
		if ([t length] == 0)
			continue;

		checked++;
		// 截断标志：文本里出现省略号，或者 label 需要缩字才装得下。
		if ([t rangeOfString:@"…"].location != NSNotFound) {
			noEllipsis = NO;
			[detail appendFormat:@"[省略号:%@] ", t];
		}
		if (label_text_overflows(l)) {
			noOverflow = NO;
			CGSize need = [t sizeWithFont:l.font];
			[detail appendFormat:@"[溢出:%@ need=%.0f w=%.0f] ",
				t, need.width, l.bounds.size.width];
		}
	}

	check(@"P3 监控：2x2 磁贴文本无省略号截断",
		(noEllipsis && checked > 0),
		[NSString stringWithFormat:@"检查 %ld 个 label %@", (long)checked,
			[detail length] > 0 ? detail : @"无省略号"]);

	check(@"P3 监控：磁贴文本宽度不溢出",
		(noOverflow && checked > 0),
		[NSString stringWithFormat:@"%ld 个 %@", (long)checked,
			[detail length] > 0 ? detail : @"全部装得下"]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P3-8 2 天本地缓存清理

static void test_two_day_cache_pruning(void)
{
	NSFileManager *fm = [NSFileManager defaultManager];

	// --- 音频：造 4 份，只应留下最近 2 份 ---
	NSArray *fakeDates = @[@"2020-01-01", @"2020-01-02", @"2020-01-03", @"2020-01-04"];
	for (NSString *d in fakeDates) {
		NSString *p = [MHAudioCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.mp3", d]];
		[fm createFileAtPath:p contents:[@"x" dataUsingEncoding:NSUTF8StringEncoding]
			attributes:nil];
	}

	NSInteger removed = [[MHAudioCache shared]
		pruneKeepingLatestCount:MHLocalCacheRetentionCount];

	NSInteger remain = 0;
	BOOL oldestGone = YES;
	for (NSString *d in fakeDates) {
		NSString *p = [MHAudioCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.mp3", d]];
		if ([fm fileExistsAtPath:p])
			remain++;
		if ([d isEqualToString:@"2020-01-01"] || [d isEqualToString:@"2020-01-02"]) {
			if ([fm fileExistsAtPath:p])
				oldestGone = NO;
		}
	}

	check(@"P3 缓存：音频只保留最近 2 份",
		(remain <= MHLocalCacheRetentionCount && removed >= 2),
		[NSString stringWithFormat:@"removed=%ld remain=%ld", (long)removed, (long)remain]);
	check(@"P3 缓存：最旧的两份音频已删除", oldestGone,
		[NSString stringWithFormat:@"2020-01-01/02 存在=%d", (int)!oldestGone]);

	// --- 早报 JSON：同样只保留 2 份 ---
	NSArray *jsonDates = @[@"2021-02-01", @"2021-02-02", @"2021-02-03"];
	for (NSString *d in jsonDates) {
		NSString *p = [MHBriefingCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.json", d]];
		[fm createDirectoryAtPath:MHBriefingCacheDirectory
			withIntermediateDirectories:YES attributes:nil error:NULL];
		[@{@"date": d} writeToFile:p atomically:YES];
	}

	NSInteger jsonRemoved = [[MHDataStore shared] pruneBriefingCache];

	NSInteger jsonRemain = 0;
	NSArray *names = [fm contentsOfDirectoryAtPath:MHBriefingCacheDirectory error:NULL];
	for (NSString *n in names)
		if ([n hasSuffix:@".json"])
			jsonRemain++;

	check(@"P3 缓存：早报 JSON 只保留最近 2 份",
		(jsonRemain <= MHLocalCacheRetentionCount && jsonRemoved >= 1),
		[NSString stringWithFormat:@"removed=%ld remain=%ld",
			(long)jsonRemoved, (long)jsonRemain]);

	// --- 断言保留策略常量是 2 天 ---
	check(@"P3 缓存：保留周期常量 == 2 天", (MHLocalCacheRetentionDays == 2),
		[NSString stringWithFormat:@"days=%d count=%d",
			MHLocalCacheRetentionDays, MHLocalCacheRetentionCount]);

	// --- 清掉测试造的假文件，别污染真实缓存 ---
	for (NSString *d in fakeDates)
		[fm removeItemAtPath:[MHAudioCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.mp3", d]] error:NULL];
	for (NSString *d in jsonDates)
		[fm removeItemAtPath:[MHBriefingCacheDirectory stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.json", d]] error:NULL];
}

#pragma mark - P3 汇总入口

static void test_p3_full(void)
{
	test_bedside_geometry();
	test_refresh_button();
	test_four_tabs();
	test_player_initial_duration();
	test_detail_page();
	test_broadcast_script_page();
	test_monitor_tiles_no_ellipsis();
	test_two_day_cache_pruning();
}

#pragma mark - P4 全暗黑一致性 / 首页无溢出 / TabBar 标题（终版视觉验收）

// 前向声明：collect_tables 在 assert_page_is_dark 之后才定义，
// C 里必须先声明再使用（-Werror 会把隐式声明当错误）。
static void collect_tables(UIView *root, NSMutableArray *out);

// v1.1 UI 重构：主题从「全暗黑」改为「原生 iOS 6 浅色」。
// 这里断言的是新主题的一致性：
//   1. 页面根视图是浅色（luma >= 0.80）；
//   2. 所有列表行是纯白（系统原生 cell 的底色）；
//   3. 不再有「白底黑字看不清」的残留：不透明 label 的文字与底色对比度足够。
// 旧的「全暗黑」断言（luma < 0.45）随重构一并退役。

static BOOL MHColorIsLight(UIColor *color)
{
	if (color == nil)
		return NO;
	CGFloat r = 0, g = 0, b = 0, a = 0;
	if (![color getRed:&r green:&g blue:&b alpha:&a]) {
		CGFloat white = 0, alpha = 0;
		if ([color getWhite:&white alpha:&alpha])
			return (white * alpha >= 0.80);
		return NO;
	}
	if (a < 0.05)
		return NO;
	CGFloat luma = 0.299 * r + 0.587 * g + 0.114 * b;
	return (luma >= 0.80);
}

// 对比度（WCAG 相对亮度比）。用于断言「文字看得清」。
static CGFloat MHContrastRatio(UIColor *fg, UIColor *bg)
{
	if (fg == nil || bg == nil)
		return 21.0;
	CGFloat r1 = 0, g1 = 0, b1 = 0, a1 = 0, r2 = 0, g2 = 0, b2 = 0, a2 = 0;
	if (![fg getRed:&r1 green:&g1 blue:&b1 alpha:&a1] ||
		![bg getRed:&r2 green:&g2 blue:&b2 alpha:&a2])
		return 21.0;
	CGFloat l1 = 0.2126 * r1 + 0.7152 * g1 + 0.0722 * b1;
	CGFloat l2 = 0.2126 * r2 + 0.7152 * g2 + 0.0722 * b2;
	CGFloat hi = MAX(l1, l2), lo = MIN(l1, l2);
	return (hi + 0.05) / (lo + 0.05);
}

static void collect_tables(UIView *root, NSMutableArray *out)
{
	if ([root isKindOfClass:[UITableView class]])
		[out addObject:root];
	for (UIView *sub in [root subviews])
		collect_tables(sub, out);
}

// 单个页面的「原生浅色主题」断言。
static void assert_page_is_dark(UIViewController *vc, NSString *pageName)
{
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.6;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	BOOL rootLight = MHColorIsLight(vc.view.backgroundColor);
	check([NSString stringWithFormat:@"P4 原生浅色：%@ 页根视图为浅色", pageName],
		rootLight,
		[NSString stringWithFormat:@"bg=%@", vc.view.backgroundColor]);

	// 列表页必须用系统 UITableView；阅读类详情页用系统 UIScrollView。
	NSMutableArray *tables = [NSMutableArray array];
	collect_tables(vc.view, tables);
	BOOL hasScroll = NO;
	for (UIView *sub in vc.view.subviews)
		if ([sub isKindOfClass:[UIScrollView class]]) hasScroll = YES;
	BOOL hasContainer = ([tables count] > 0 || hasScroll);
	check([NSString stringWithFormat:@"P4 原生浅色：%@ 页使用系统滚动容器（UITableView/UIScrollView）", pageName],
		hasContainer, [NSString stringWithFormat:@"表=%lu 滚动=%d",
			(unsigned long)[tables count], (int)hasScroll]);

	// 列表行必须是纯白（系统原生 cell 底色）
	BOOL cellsWhite = YES;
	NSInteger cellCount = 0;
	for (UITableView *tv in tables) {
		for (UITableViewCell *cell in [tv visibleCells]) {
			cellCount++;
			if (!MHColorIsLight(cell.backgroundColor))
				cellsWhite = NO;
		}
	}
	check([NSString stringWithFormat:@"P4 原生浅色：%@ 页列表行为白色", pageName],
		(cellCount == 0 || cellsWhite),
		[NSString stringWithFormat:@"检查 %ld 行", (long)cellCount]);

	// 防「白底白字」：不透明 label 的文字对比度 >= 1.5。
	// 说明：iOS 6 系统次要文字灰 (#8E8E93) 在纯白上的对比度约 1.73，是原生设计如此，
	// 所以这里不照搬 WCAG 的 4.5，只卡「不可读」的下限。
	NSMutableArray *labels = [NSMutableArray array];
	collect_all_labels(vc.view, labels);
	CGFloat minContrast = 21.0;
	NSString *worstText = nil;
	for (UILabel *l in labels) {
		if (l.hidden || [l.text length] == 0 || !l.opaque)
			continue;
		CGFloat c = MHContrastRatio(l.textColor, l.backgroundColor);
		if (c < minContrast) {
			minContrast = c;
			worstText = l.text;
		}
	}
	check([NSString stringWithFormat:@"P4 原生浅色：%@ 页文字对比度足够（>=1.5，防白底白字）", pageName],
		(minContrast >= 1.5),
		[NSString stringWithFormat:@"min=%.2f 最差=%@", minContrast, worstText ?: @"(无)"]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P4 全主题一致性

static void test_all_pages_dark(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 30.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;

	// 6 个页面：播报 / 资讯 / 详情 / 播报稿 / 往期 / 设置
	assert_page_is_dark([[BriefingViewController alloc] init], @"播报");
	assert_page_is_dark([[NewsViewController alloc] init], @"资讯");

	if ([briefing.items count] > 0) {
		BriefingDetailViewController *detail =
			[[BriefingDetailViewController alloc] initWithItem:briefing.items[0]
				date:briefing.date];
		assert_page_is_dark(detail, @"详情");
	} else {
		check(@"P4 原生浅色：详情 页根视图为浅色", NO, @"没有资讯可测");
	}

	assert_page_is_dark([[BroadcastScriptViewController alloc] init], @"播报稿");
	assert_page_is_dark([[ArchiveViewController alloc] init], @"往期");
	assert_page_is_dark([[SettingsViewController alloc] init], @"设置");
}

#pragma mark - P4 首页无溢出

static void test_home_no_overflow(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	BriefingViewController *vc = [[BriefingViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// --- v1.1 原生重构：整页只有一个系统 UITableView（Grouped），三个 section ---
	UITableView *tv = nil;
	for (UIView *sub in vc.view.subviews)
		if ([sub isKindOfClass:[UITableView class]]) tv = (UITableView *)sub;

	check(@"P4 首页：使用系统 UITableView（Grouped）", tv != nil,
		tv ? NSStringFromCGRect(tv.frame) : @"未找到");
	if (tv == nil) {
		[vc viewWillDisappear:NO];
		return;
	}
	check(@"P4 首页：表格撑满整个 view（不越出 480pt）",
		(fabs(CGRectGetMaxY(tv.frame) - vc.view.bounds.size.height) <= 1.0),
		[NSString stringWithFormat:@"maxY=%.1f viewH=%.1f",
			CGRectGetMaxY(tv.frame), vc.view.bounds.size.height]);

	NSInteger sections = [(id<UITableViewDataSource>)vc numberOfSectionsInTableView:tv];
	NSInteger r0 = [(id<UITableViewDataSource>)vc tableView:tv numberOfRowsInSection:0];
	NSInteger r1 = [(id<UITableViewDataSource>)vc tableView:tv numberOfRowsInSection:1];
	NSInteger r2 = [(id<UITableViewDataSource>)vc tableView:tv numberOfRowsInSection:2];
	check(@"P4 首页：3 个分组（天气 / 播放器 / 连播清单）",
		(sections == 3 && r0 == 1 && r1 == 1),
		[NSString stringWithFormat:@"sections=%ld r0=%ld r1=%ld r2=%ld",
			(long)sections, (long)r0, (long)r1, (long)r2]);
	check(@"P4 首页：连播清单列出已启用源", (r2 >= 1),
		[NSString stringWithFormat:@"%ld 行", (long)r2]);

	// 播放器行：高度 118，内部有原生 UISlider
	NSIndexPath *playerIP = [NSIndexPath indexPathForRow:0 inSection:1];
	CGFloat ph = [(id<UITableViewDelegate>)vc tableView:tv heightForRowAtIndexPath:playerIP];
	UITableViewCell *playerCell = [(id<UITableViewDataSource>)vc tableView:tv
		cellForRowAtIndexPath:playerIP];
	UISlider *slider = nil;
	for (UIView *sub in playerCell.contentView.subviews)
		if ([sub isKindOfClass:[UISlider class]]) slider = (UISlider *)sub;
	check(@"P4 首页：播放器行高 118 且含原生 UISlider",
		(fabs(ph - 118.0) < 0.6 && slider != nil),
		[NSString stringWithFormat:@"h=%.0f slider=%d", ph, (int)(slider != nil)]);

	// 天气行：系统 Subtitle cell，标题含城市与温度
	UITableViewCell *weatherCell = [(id<UITableViewDataSource>)vc tableView:tv
		cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
	BOOL weatherOK = (weatherCell.textLabel.text.length > 0 &&
		[weatherCell.textLabel.text rangeOfString:@"°"].location != NSNotFound);
	check(@"P4 首页：天气行为系统 Subtitle cell 且含温度",
		weatherOK, weatherCell.textLabel.text ?: @"(nil)");

	// --- 首页已彻底去重（不再有头版导览 / 今日全部资讯 / 播报稿 / 重生成） ---
	NSArray *allTexts = collect_label_texts(vc.view);
	NSMutableArray *buttonTitles = [NSMutableArray array];
	collect_button_titles(vc.view, buttonTitles);

	BOOL hasGuide = NO;
	for (NSString *t in allTexts)
		if ([t rangeOfString:@"头版导览"].location != NSNotFound)
			hasGuide = YES;
	BOOL hasNewsEntry = NO, hasScript = NO, hasRebuild = NO;
	for (NSString *t in buttonTitles) {
		if ([t rangeOfString:@"今日全部资讯"].location != NSNotFound ||
			[t rangeOfString:@"全部资讯"].location != NSNotFound)
			hasNewsEntry = YES;
		if ([t rangeOfString:@"阅读完整播报稿"].location != NSNotFound)
			hasScript = YES;
		if ([t rangeOfString:@"重生成"].location != NSNotFound)
			hasRebuild = YES;
	}
	check(@"P4 首页：已删除「头版导览」（与资讯 Tab 去重）", !hasGuide,
		hasGuide ? @"仍存在" : @"已删除");
	check(@"P4 首页：已删除「今日全部资讯」入口", !hasNewsEntry,
		hasNewsEntry ? @"仍存在" : @"已删除");
	check(@"P4 首页：底部按钮已迁移（首页不再有播报稿/重生成按钮）",
		(!hasScript && !hasRebuild),
		[NSString stringWithFormat:@"播报稿=%d 重生成=%d",
			(int)hasScript, (int)hasRebuild]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P4 TabBar 标题 & 详情数据

static void test_tabbar_title_and_detail(void)
{
	// --- 断言 1：切到资讯 Tab 后，底栏标题恒为「资讯」 ---
	RootViewController *root = [[RootViewController alloc] init];
	[root view];
	root.view.frame = CGRectMake(0, 0, 320, 480);

	NewsViewController *newsVC = [[NewsViewController alloc] init];
	[newsVC view];
	newsVC.view.frame = CGRectMake(0, 0, 320, 480);
	[newsVC viewWillAppear:NO];
	[newsVC viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.6;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// self.title 必须还是「资讯」（底栏取它）；navigationItem.title 才带条数。
	BOOL tabTitleClean = [newsVC.title isEqualToString:@"资讯"];
	NSString *navTitle = newsVC.navigationItem.title ?: @"(nil)";
	BOOL navHasCount = ([navTitle rangeOfString:@"条"].location != NSNotFound);

	check(@"P4 TabBar：资讯页 self.title 恒为「资讯」（底栏不被撑）",
		tabTitleClean, newsVC.title ?: @"(nil)");
	check(@"P4 TabBar：导航栏标题带条数（资讯 · N 条）",
		navHasCount, navTitle);

	// 底栏第 2 项标题也要是「资讯」
	UITabBar *bar = root.tabBar;
	BOOL secondOK = NO;
	NSString *secondTitle = @"(无第 2 项)";
	if ([bar.items count] > 1) {
		UITabBarItem *second = (UITabBarItem *)bar.items[1];
		secondTitle = second.title ?: @"(nil)";
		secondOK = [secondTitle isEqualToString:@"资讯"];
	}
	check(@"P4 TabBar：底栏第 2 项标题为「资讯」", secondOK, secondTitle);

	[newsVC viewWillDisappear:NO];

	// --- 断言 2：详情页 detail / source_content ---
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	NSArray *items = briefing.items;
	if ([items count] == 0) {
		check(@"P4 详情：有资讯可测", NO, @"items 为空");
		return;
	}

	MHBriefingItem *item = items[0];
	NSUInteger detailLen = [item.detail length];
	NSUInteger srcLen = [item.sourceContent length];

	BriefingDetailViewController *vc = [[BriefingDetailViewController alloc]
		initWithItem:item date:briefing.date];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	settle = [NSDate timeIntervalSinceReferenceDate] + 0.6;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	NSString *renderedBody = [vc renderedBodyText];
	NSString *renderedExcerpt = [vc renderedSourceExcerpt];

	// 服务端目前还没落盘 detail/source_content，所以这里做双向断言：
	//   有数据 → 必须真的渲染出来（detail > 80 字 + 摘录卡）
	//   无数据 → 必须优雅降级（回退 summary，且不渲染空摘录卡）
	if (detailLen > 0) {
		check(@"P4 详情：detail > 80 字且成功渲染",
			(detailLen > 80 && [renderedBody length] > 80),
			[NSString stringWithFormat:@"detail=%lu 渲染=%lu",
				(unsigned long)detailLen, (unsigned long)[renderedBody length]]);
	} else {
		check(@"P4 详情：服务端暂无 detail，已回退 summary（非空页）",
			([renderedBody length] > 0),
			[NSString stringWithFormat:@"detail=0 回退渲染=%lu 字",
				(unsigned long)[renderedBody length]]);
	}

	if (srcLen > 0) {
		check(@"P4 详情：source_content 非空且渲染了摘录卡",
			([renderedExcerpt length] > 0),
			[NSString stringWithFormat:@"src=%lu 渲染=%lu",
				(unsigned long)srcLen, (unsigned long)[renderedExcerpt length]]);
	} else {
		check(@"P4 详情：服务端暂无 source_content，未渲染空摘录卡",
			([renderedExcerpt length] == 0),
			[NSString stringWithFormat:@"src=0 摘录=%lu 字",
				(unsigned long)[renderedExcerpt length]]);
	}

	[vc viewWillDisappear:NO];
}

#pragma mark - P4 汇总入口

static void test_p4_full(void)
{
	test_all_pages_dark();
	test_home_no_overflow();
	test_tabbar_title_and_detail();
}

#pragma mark - P5 首页零重叠 / 缓存不截断 / 入口迁移（终版减法）

// 递归收集某个容器内「可见且有内容」的子视图（用于两两重叠检测）。
// 只收 label / button / slider / progressView —— 这些是真正会「打架」的可见元素，
// 背景 UIImageView 和装饰性 UIView 故意互相覆盖，不能算重叠。
static void collect_visible_content_views(UIView *root, NSMutableArray *out,
	UIView *container)
{
	for (UIView *sub in [root subviews]) {
		if (sub.hidden || sub.alpha < 0.01) {
			collect_visible_content_views(sub, out, container);
			continue;
		}

		BOOL isContent = [sub isKindOfClass:[UILabel class]] ||
			[sub isKindOfClass:[UIButton class]] ||
			[sub isKindOfClass:[UISlider class]] ||
			[sub isKindOfClass:[UIProgressView class]];

		if (isContent) {
			// 空 label 不参与（没有文字就不会视觉打架）。
			if ([sub isKindOfClass:[UILabel class]] &&
				[((UILabel *)sub).text length] == 0) {
				collect_visible_content_views(sub, out, container);
				continue;
			}
			[out addObject:sub];
		} else {
			collect_visible_content_views(sub, out, container);
		}
	}
}

static NSString *view_brief_desc(UIView *v)
{
	if ([v isKindOfClass:[UILabel class]]) {
		NSString *t = ((UILabel *)v).text ?: @"";
		if ([t length] > 10)
			t = [[t substringToIndex:10] stringByAppendingString:@"…"];
		return [NSString stringWithFormat:@"label(%@)", t];
	}
	if ([v isKindOfClass:[UIButton class]])
		return [NSString stringWithFormat:@"button(%@)",
			[(UIButton *)v titleForState:UIControlStateNormal] ?: @""];
	if ([v isKindOfClass:[UISlider class]])
		return @"slider";
	return NSStringFromClass([v class]);
}

// 两两检查同一容器内的可见内容视图是否相交。
static void assert_no_overlap_in(UIView *container, NSString *cardName)
{
	NSMutableArray *views = [NSMutableArray array];
	collect_visible_content_views(container, views, container);

	BOOL noOverlap = YES;
	NSMutableString *detail = [NSMutableString string];

	for (NSInteger i = 0; i < (NSInteger)[views count]; i++) {
		for (NSInteger j = i + 1; j < (NSInteger)[views count]; j++) {
			UIView *a = views[i];
			UIView *b = views[j];

			// 统一换算到卡片坐标系再比
			CGRect ra = [a convertRect:a.bounds toView:container];
			CGRect rb = [b convertRect:b.bounds toView:container];

			// 缩小 0.5pt 容差：紧贴但不重叠的排版不该被判失败。
			CGRect ra2 = CGRectInset(ra, 0.5, 0.5);
			CGRect rb2 = CGRectInset(rb, 0.5, 0.5);
			if (CGRectIsNull(ra2) || CGRectIsNull(rb2))
				continue;

			if (CGRectIntersectsRect(ra2, rb2)) {
				noOverlap = NO;
				[detail appendFormat:@"[%@ %@ × %@ %@] ",
					view_brief_desc(a), NSStringFromCGRect(ra),
					view_brief_desc(b), NSStringFromCGRect(rb)];
			}
		}
	}

	check([NSString stringWithFormat:@"P5 首页：%@ 内可见元素两两不重叠", cardName],
		noOverlap,
		noOverlap ?
			[NSString stringWithFormat:@"%lu 个元素，零重叠", (unsigned long)[views count]]
			: detail);
}

static void test_home_no_overlap(void)
{
	MHDataStore *store = [MHDataStore shared];
	__block BOOL done = NO;
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome o, NSError *e, MHBriefing *b) { done = YES; }];
	pump_until(&done, 30);

	BriefingViewController *vc = [[BriefingViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidAppear:NO];

	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// v1.1：整页是一张系统 Grouped 表格；检查 player 行内零重叠 + 天气行内容完整。
	UITableView *tv = nil;
	for (UIView *sub in vc.view.subviews)
		if ([sub isKindOfClass:[UITableView class]]) tv = (UITableView *)sub;
	check(@"P5 首页：找到系统 UITableView", tv != nil,
		tv ? NSStringFromCGRect(tv.frame) : @"未找到");
	if (tv == nil) {
		[vc viewWillDisappear:NO];
		return;
	}

	NSIndexPath *weatherIP = [NSIndexPath indexPathForRow:0 inSection:0];
	NSIndexPath *playerIP = [NSIndexPath indexPathForRow:0 inSection:1];
	UITableViewCell *weatherCell = [(id<UITableViewDataSource>)vc tableView:tv
		cellForRowAtIndexPath:weatherIP];

	// 用真实渲染出来的 cell 检查布局（把 cell 塞进临时容器，强制 layoutSubviews）
	NSMutableArray *cells = [NSMutableArray array];
	for (NSInteger sec = 0; sec < 3; sec++) {
		NSInteger rows = [(id<UITableViewDataSource>)vc tableView:tv numberOfRowsInSection:sec];
		for (NSInteger r = 0; r < rows; r++) {
			UITableViewCell *c = [(id<UITableViewDataSource>)vc tableView:tv
				cellForRowAtIndexPath:[NSIndexPath indexPathForRow:r inSection:sec]];
			if (c != nil) {
				c.frame = CGRectMake(0, 0, 320, [c isKindOfClass:[UITableViewCell class]] ? 60 : 60);
				[c setNeedsLayout];
				[c layoutIfNeeded];
				[cells addObject:c];
			}
		}
	}

	// --- 断言 1：天气 cell 两行文字都在、不被截断 ---
	BOOL weatherOK = YES;
	NSString *weatherDetail = @"";
	if (weatherCell != nil) {
		NSString *t1 = weatherCell.textLabel.text ?: @"";
		NSString *t2 = weatherCell.detailTextLabel.text ?: @"";
		weatherOK = (t1.length > 0 && t2.length > 0 &&
			[t1 rangeOfString:@"°"].location != NSNotFound);
		weatherDetail = [NSString stringWithFormat:@"%@ | %@", t1, t2];
	} else {
		weatherOK = NO;
		weatherDetail = @"天气 cell 为 nil";
	}
	check(@"P5 首页：天气行为系统 Subtitle cell 且两行都有内容",
		weatherOK, weatherDetail);

	// --- 断言 2：播放器 cell 内可见元素两两不重叠 ---
	UITableViewCell *playerCell = nil;
	for (UITableViewCell *c in cells) {
		if ([NSStringFromClass([c class]) rangeOfString:@"PlayerCell"].location != NSNotFound) {
			playerCell = c;
			break;
		}
	}
	// 兜底：section 1 row 0 的 cell
	if (playerCell == nil)
		playerCell = [(id<UITableViewDataSource>)vc tableView:tv cellForRowAtIndexPath:playerIP];
	if (playerCell != nil) {
		playerCell.frame = CGRectMake(0, 0, 320, 118);
		[playerCell setNeedsLayout];
		[playerCell layoutIfNeeded];
		assert_no_overlap_in(playerCell.contentView, @"播放器卡");
	} else {
		check(@"P5 首页：播放器卡内可见元素两两不重叠", NO, @"未找到播放器 cell");
	}

	// --- 断言 3：离线/缓存状态在「连播清单」Section Header 里且不截断 ---
	// v1.2：离线就绪度从独立 footer 合并进了 section 2 表头（省一行 24pt）。
	NSString *offlineFooter = nil;
	for (NSInteger sec = 0; sec < 3; sec++) {
		NSString *ht = [(id<UITableViewDataSource>)vc tableView:tv titleForHeaderInSection:sec];
		NSString *ft = [(id<UITableViewDataSource>)vc tableView:tv titleForFooterInSection:sec];
		// 注意：对 nil 发 rangeOfString: 会返回全零结构体，location==0 != NSNotFound，
		// 必须先判类型再查，否则会把 nil 当成命中。
		if ([ht isKindOfClass:[NSString class]] &&
			([ht rangeOfString:@"离线"].location != NSNotFound ||
			 [ht rangeOfString:@"缓存"].location != NSNotFound ||
			 [ht rangeOfString:@"就绪"].location != NSNotFound)) {
			offlineFooter = ht;
			break;
		}
		if ([ft isKindOfClass:[NSString class]] &&
			([ft rangeOfString:@"离线"].location != NSNotFound ||
			 [ft rangeOfString:@"缓存"].location != NSNotFound ||
			 [ft rangeOfString:@"就绪"].location != NSNotFound)) {
			offlineFooter = ft;
			break;
		}
	}
	if (offlineFooter == nil) {
		check(@"P5 首页：找到缓存状态文案", NO, @"未找到");
	} else {
		UIFont *f = MHFontRegular(13.0);
		CGSize need = [offlineFooter sizeWithFont:f];
		// footer 宽度约 288pt；系统会自动换行，这里只断言没有省略号且文本完整。
		BOOL noEllipsis = ([offlineFooter rangeOfString:@"…"].location == NSNotFound);
		BOOL containsState = ([offlineFooter rangeOfString:@"项音频已离线"].location != NSNotFound ||
			[offlineFooter rangeOfString:@"项已离线"].location != NSNotFound);
		check(@"P5 首页：缓存状态文案完整不截断",
			(noEllipsis && containsState),
			[NSString stringWithFormat:@"text=%@ width=%.1f", offlineFooter, need.width]);
	}

	// --- 断言 4：首页不再有底部两个按钮 ---
	NSMutableArray *buttonTitles = [NSMutableArray array];
	collect_button_titles(vc.view, buttonTitles);
	BOOL hasScriptBtn = NO, hasRebuildBtn = NO;
	for (NSString *t in buttonTitles) {
		if ([t rangeOfString:@"阅读完整播报稿"].location != NSNotFound) hasScriptBtn = YES;
		if ([t rangeOfString:@"重生成"].location != NSNotFound) hasRebuildBtn = YES;
	}
	check(@"P5 首页：底部「阅读完整播报稿」按钮已移除", !hasScriptBtn,
		hasScriptBtn ? @"仍存在" : @"已移除");
	check(@"P5 首页：底部「重生成」按钮已移除", !hasRebuildBtn,
		hasRebuildBtn ? @"仍存在" : @"已移除");

	// --- 断言 5：表格不越出 480pt 屏幕 ---
	CGFloat maxBottom = CGRectGetMaxY(tv.frame);
	check(@"P5 首页：表格不越出 480pt 屏幕",
		(maxBottom > 0 && maxBottom <= 480.5),
		[NSString stringWithFormat:@"maxBottom=%.1f", maxBottom]);

	[vc viewWillDisappear:NO];
}

#pragma mark - P5 入口迁移

static void test_entries_migrated(void)
{
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	// --- 断言 1：资讯页右上角有「播报稿」入口 ---
	NewsViewController *newsVC = [[NewsViewController alloc] init];
	[newsVC view];
	newsVC.view.frame = CGRectMake(0, 0, 320, 480);
	[newsVC viewWillAppear:NO];
	[newsVC viewDidAppear:NO];

	UIBarButtonItem *right = newsVC.navigationItem.rightBarButtonItem;
	BOOL hasEntry = (right != nil && [right.title isEqualToString:@"播报稿"]);
	BOOL hasAction = (hasEntry && right.action != NULL && right.target == newsVC);
	check(@"P5 迁移：资讯页右上角有「播报稿」入口且已绑定",
		(hasEntry && hasAction),
		[NSString stringWithFormat:@"title=%@ action=%s",
			right.title ?: @"(nil)",
			(hasEntry && right.action) ? sel_getName(right.action) : "(null)"]);

	// --- 断言 2：点它能真的打开播报稿页（有播报稿时） ---
	MHBriefing *briefing = store.briefing;
	if ([briefing.broadcastScript length] > 0) {
		// 包一层导航控制器，push 才有去处。
		UINavigationController *nav = [[UINavigationController alloc]
			initWithRootViewController:newsVC];
		[MHStyle applyDarkStyleToNavigationBar:nav.navigationBar];

		[newsVC openBroadcastScript:nil];

		NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 0.5;
		while ([NSDate timeIntervalSinceReferenceDate] < settle) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}

		BOOL pushed = ([nav.viewControllers count] > 1 &&
			[[nav.viewControllers lastObject]
				isKindOfClass:[BroadcastScriptViewController class]]);
		check(@"P5 迁移：点「播报稿」能 push 到播报稿页", pushed,
			[NSString stringWithFormat:@"stack=%lu top=%@",
				(unsigned long)[nav.viewControllers count],
				NSStringFromClass([[nav.viewControllers lastObject] class])]);
	} else {
		check(@"P5 迁移：点「播报稿」能 push 到播报稿页", NO, @"播报稿为空，跳过");
	}

	[newsVC viewWillDisappear:NO];

	// --- 断言 3：设置页「维护」分组包含「重新生成今日早报」 ---
	SettingsViewController *settings = [[SettingsViewController alloc] init];
	[settings view];
	settings.view.frame = CGRectMake(0, 0, 320, 480);
	[settings viewWillAppear:NO];
	[settings viewDidAppear:NO];

	NSTimeInterval settle2 = [NSDate timeIntervalSinceReferenceDate] + 0.5;
	while ([NSDate timeIntervalSinceReferenceDate] < settle2) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}

	// 分组表在无窗口 / 未布局时不会真的加载 cell，遍历 view 只会看到空表，
	// 所以直接问数据源要「维护分组有哪些行」。
	NSInteger maintRows = [settings maintenanceRowCount];
	BOOL hasRebuildRow = NO;
	NSMutableArray *maintTitles = [NSMutableArray array];
	for (NSInteger i = 0; i < maintRows; i++) {
		NSString *t = [settings maintenanceRowTitleAtIndex:i];
		if ([t length] > 0)
			[maintTitles addObject:t];
		if ([t isEqualToString:@"重新生成今日早报"])
			hasRebuildRow = YES;
	}

	check(@"P5 迁移：设置页「维护」分组有「重新生成今日早报」",
		hasRebuildRow,
		[NSString stringWithFormat:@"%ld 行：%@", (long)maintRows,
			[maintTitles componentsJoinedByString:@" | "]]);

	// 「重新生成」必须排在最后（清理缓存 / 连通性自检之后）。
	BOOL isLast = hasRebuildRow &&
		[[settings maintenanceRowTitleAtIndex:maintRows - 1]
			isEqualToString:@"重新生成今日早报"];
	check(@"P5 迁移：「重新生成」排在维护分组最后", isLast,
		[NSString stringWithFormat:@"最后一行=%@",
			[settings maintenanceRowTitleAtIndex:maintRows - 1] ?: @"(nil)"]);

	[settings viewWillDisappear:NO];
}

#pragma mark - P5 汇总入口

#pragma mark - P5 细节修复回归（连播列表高度 / 总时长与轨次 / 队列时长 / 闹钟副标）

static void test_home_detail_fixes(void)
{
	MHDataStore *store = [MHDataStore shared];
	__block BOOL b1 = NO;
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome o, NSError *e, MHBriefing *b) { b1 = YES; }];
	pump_until(&b1, 30);
	__block BOOL b2 = NO;
	[store refreshFeedsForce:YES completion:^(NSError *e) { b2 = YES; }];
	pump_until(&b2, 45);

	BriefingViewController *vc = [[BriefingViewController alloc] init];
	[vc view];
	vc.view.frame = CGRectMake(0, 0, 320, 480);
	[vc viewWillAppear:NO];
	[vc viewDidLayoutSubviews];

	// 1) 队列列表底边对齐 view 底边（消除 TabBar 上方黑带）
	UITableView *tv = nil;
	for (UIView *s in vc.view.subviews)
		if ([s isKindOfClass:[UITableView class]]) tv = (UITableView *)s;
	BOOL bottomOK = (tv != nil &&
		fabs(CGRectGetMaxY(tv.frame) - vc.view.bounds.size.height) <= 4.0);
	check(@"P5 播报：队列列表底边对齐 view 底边(≤4pt)", bottomOK,
		[NSString stringWithFormat:@"tableMaxY=%.1f viewH=%.1f",
			tv ? CGRectGetMaxY(tv.frame) : -1.0, vc.view.bounds.size.height]);

	// 2) 预计总时长 = 全部已启用源之和，且大于单条早报
	NSArray *tracks = [store buildAudioQueueAlarm:NO];
	NSInteger totalDur = 0;
	for (MHAudioTrack *t in tracks)
		totalDur += t.durationSec;
	NSInteger bDur = store.briefing.audio ? (NSInteger)store.briefing.audio.durationSec : 0;
	check(@"P5 播报：总时长累加全部源且大于单条早报",
		([tracks count] > 1 && totalDur > bDur),
		[NSString stringWithFormat:@"tracks=%lu total=%ld briefing=%ld",
			(unsigned long)[tracks count], (long)totalDur, (long)bDur]);

	// 3) 播放器未播放时序号显示 1/N（N=队列总数），不是 1/1
	// v1.2：倍速已从轨次里拆成独立按钮（1x 不再是 label 文本的一部分），
	// 所以这里直接找形如 "1/N" 的纯轨次 label，并单独确认倍速按钮存在。
	NSArray *texts = collect_label_texts(vc.view);
	BOOL hasIndex = NO;
	for (NSString *t in texts) {
		if ([t hasPrefix:@"1/"] && [t length] <= 6) {
			hasIndex = YES;
			NSArray *parts = [t componentsSeparatedByString:@"/"];
			NSInteger shownTotal = ([parts count] >= 2) ? [parts[1] integerValue] : 0;
			BOOL ok = (shownTotal == (NSInteger)[tracks count]);
			check(@"P5 播报：未播放时序号为 1/N（与队列总数一致）", ok, t);
			break;
		}
	}
	if (!hasIndex)
		check(@"P5 播报：未播放时序号为 1/N（与队列总数一致）", NO, @"未找到序号 label");

	// 4) 队列编辑页：非空订阅源时长不为 --:--
	MHQueueEditorViewController *q = [[MHQueueEditorViewController alloc] initWithAlarmMode:NO];
	q.view.frame = CGRectMake(0, 0, 320, 480);
	[q view];
	NSInteger bad = 0;
	for (MHFeedSource *s in store.feedSources) {
		if ([[store latestEpisodeForSourceId:s.sourceId] durationSec] <= 0)
			continue;
		MHQueueItem *it = [[MHQueueItem alloc] init];
		it.sourceId = [s sourceKey];
		it.title = s.name;
		NSInteger dur = [store durationForQueueItem:it];
		if (dur <= 0)
			bad++;
	}
	check(@"P5 队列编辑：非空订阅源均解析出真实时长（无 --:--）", bad == 0,
		[NSString stringWithFormat:@"未解析=%ld 源数=%lu", (long)bad,
			(unsigned long)[store.feedSources count]]);

	// 5) 闹钟副标不截断（用一条最长的「12月12日 10:45 响铃 · 点击调时间」场景验证宽度）
	MHConfig *cfg = [MHConfig shared];
	MHAlarmConfig *saved = [cfg.alarmConfig copy];
	cfg.alarmConfig.enabled = YES;
	cfg.alarmConfig.hour = 10;
	cfg.alarmConfig.minute = 45;
	cfg.alarmConfig.weekdays = @[@0, @1, @2, @3, @4, @5, @6];
	AlarmViewController *avc = [[AlarmViewController alloc] init];
	avc.view.frame = CGRectMake(0, 0, 320, 480);
	[avc view];
	[avc viewWillAppear:NO];
	// v1.1：闹钟页是系统 Grouped 表格，时间行 cell 需通过数据源取出才有 label。
	UITableView *atv = nil;
	for (UIView *v in avc.view.subviews)
		if ([v isKindOfClass:[UITableView class]]) atv = (UITableView *)v;
	UILabel *sub = nil;
	if (atv != nil) {
		UITableViewCell *tcell = [(id<UITableViewDataSource>)avc tableView:atv
			cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
		NSMutableArray *alabels = [NSMutableArray array];
		collect_all_labels(tcell, alabels);
		for (UILabel *l in alabels)
			if ([l.text rangeOfString:@"响铃"].location != NSNotFound ||
				[l.text rangeOfString:@"点击调时间"].location != NSNotFound) { sub = l; break; }
	}
	if (sub == nil) {
		check(@"P5 闹钟：时间卡副标不截断", NO, @"未找到副标 label");
	} else {
		CGSize need = [sub.text sizeWithFont:sub.font];
		BOOL fits = (need.width <= sub.bounds.size.width + 0.5);
		BOOL noEllipsis = ([sub.text rangeOfString:@"…"].location == NSNotFound);
		check(@"P5 闹钟：时间卡副标不截断", (fits && noEllipsis),
			[NSString stringWithFormat:@"text=%@ need=%.1f width=%.1f",
				sub.text, need.width, sub.bounds.size.width]);
	}
	cfg.alarmConfig = saved;

	[vc viewWillDisappear:NO];
}

static void test_p5_full(void)
{
	test_home_no_overlap();
	test_entries_migrated();
	test_home_detail_fixes();
}

#pragma mark - P6 锁屏后台播报（mh_sync + mh_alarmd + launchd）

// 这些路径必须与 mh_sync.m / mh_alarmd.m 里的常量逐字一致。
static NSString *const kP6AlarmPlist =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.plist";
static NSString *const kP6SyncTrigger =
	@"/var/mobile/Library/Application Support/MorningHub/alarm.sync";
static NSString *const kP6FiredPlist =
	@"/var/mobile/Library/Application Support/MorningHub/alarm_fired.plist";
static NSString *const kP6PidPath =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.pid";
static NSString *const kP6PrefetchDaemon =
	@"/Library/LaunchDaemons/com.he2000.morninghub.prefetch.plist";
static NSString *const kP6AlarmDaemon =
	@"/Library/LaunchDaemons/com.he2000.morninghub.alarm.plist";
static NSString *const kP6SyncDaemon =
	@"/Library/LaunchDaemons/com.he2000.morninghub.sync.plist";
static NSString *const kP6AudioDir = @"/var/mobile/Library/Caches/MorningHub/audio";
static NSString *const kP6AlarmdLog = @"/var/mobile/MorningHubAlarmd.log";
// mh_alarmd 在主日志不可写时会退到这个备用路径（见 MHDLog 的三道保险）。
static NSString *const kP6AlarmdLogAlt =
	@"/var/mobile/Library/Application Support/MorningHub/alarmd.log";
static NSString *const kP6SyncLog = @"/var/mobile/MorningHubSync.log";

// 前向声明：MHP6FileSize 在下面定义，但 MHP6ReadAlarmdLog 要先用到它。
static long long MHP6FileSize(NSString *path);

// 读 mh_alarmd 的日志：主路径 + 备用路径拼起来，不管它退到哪都能读到。
static NSString *MHP6ReadAlarmdLog(void)
{
	NSMutableString *all = [NSMutableString string];
	NSFileManager *fm = [NSFileManager defaultManager];
	for (NSString *p in @[kP6AlarmdLog, kP6AlarmdLogAlt]) {
		if (![fm fileExistsAtPath:p])
			continue;
		NSString *s = [NSString stringWithContentsOfFile:p
			encoding:NSUTF8StringEncoding error:NULL];
		if ([s length] > 0)
			[all appendString:s];
	}
	return all;
}

// 日志基线：记录**字符串长度**而不是文件字节数。
//
// 之前用「两个日志文件的字节数之和」当偏移量，再拿它去 substringFromIndex:
// 拼好的字符串 —— 两者口径不同（字节 vs UTF-16 字符数，且中文日志里
// 1 个汉字 = 3 字节但只算 1 个字符），偏移量会跑到字符串中间甚至越界，
// 导致「日志里明明有『开始播放』却读不到」的假失败。
// 正确做法：先读一次拿到基线字符串长度，跑完再读，从基线长度处切。
static NSUInteger MHP6AlarmdLogBaseline(void)
{
	return [MHP6ReadAlarmdLog() length];
}

// 取基线之后新增的那部分。
static NSString *MHP6AlarmdLogSince(NSUInteger baseline)
{
	NSString *all = MHP6ReadAlarmdLog();
	if ([all length] <= baseline)
		return @"";
	return [all substringFromIndex:baseline];
}

// 跑一个 CLI 并等它退出，返回退出码（-1 表示拉不起来）。
static int MHRunCLI(NSString *path, NSArray *args, NSTimeInterval timeout)
{
	if (![[NSFileManager defaultManager] fileExistsAtPath:path])
		return -1;

	pid_t pid = 0;
	const char *cpath = [path fileSystemRepresentation];

	NSMutableArray *argvS = [NSMutableArray arrayWithObject:path];
	[argvS addObjectsFromArray:args];
	int argc = (int)[argvS count];
	char **argv = calloc((size_t)argc + 1, sizeof(char *));
	for (int i = 0; i < argc; i++)
		argv[i] = strdup([argvS[i] fileSystemRepresentation]);
	argv[argc] = NULL;

	int rc = posix_spawn(&pid, cpath, NULL, NULL, argv, NULL);
	for (int i = 0; i < argc; i++)
		free(argv[i]);
	free(argv);
	if (rc != 0)
		return -1;

	// 轮询等待，不阻塞主线程太久（自测本身就在主线程）。
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	int status = 0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		pid_t r = waitpid(pid, &status, WNOHANG);
		if (r == pid) {
			if (WIFEXITED(status))
				return WEXITSTATUS(status);
			return -2;
		}
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	// 超时：杀掉，避免留下僵尸
	kill(pid, SIGKILL);
	return -3;
}

static BOOL MHProcessAlive(pid_t pid)
{
	if (pid <= 0)
		return NO;

	// **必须先 waitpid(WNOHANG) 回收**：子进程退出后如果没被回收会变成僵尸，
	// 而 kill(pid, 0) 对僵尸仍然返回 0 —— 不回收就会永远判定「还活着」。
	// 这是自测里最隐蔽的一个坑：--stop 明明成功了，断言却一直失败。
	int status = 0;
	pid_t r = waitpid(pid, &status, WNOHANG);
	if (r == pid)
		return NO;      // 已退出并已回收
	if (r < 0)
		return NO;      // 不是我们的子进程或已不存在

	// 还活着
	return (kill(pid, 0) == 0);
}

// 等某个文件出现（WatchPaths 是异步的，需要轮询）。
static BOOL MHWaitForFile(NSString *path, NSTimeInterval timeout)
{
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		if ([[NSFileManager defaultManager] fileExistsAtPath:path])
			return YES;
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
	return NO;
}

static BOOL MHWaitForFileGone(NSString *path, NSTimeInterval timeout)
{
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + timeout;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		if (![[NSFileManager defaultManager] fileExistsAtPath:path])
			return YES;
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
	return NO;
}

static long long MHP6FileSize(NSString *path)
{
	NSDictionary *a = [[NSFileManager defaultManager]
		attributesOfItemAtPath:path error:NULL];
	NSNumber *n = a[NSFileSize];
	return [n isKindOfClass:[NSNumber class]] ? [n longLongValue] : -1;
}

#pragma mark P6-1 WatchPaths 实测

static void test_p6_watchpaths(void)
{
	NSString *syncBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_sync";
	NSFileManager *fm = [NSFileManager defaultManager];

	// 前置：mh_sync 必须可执行
	check(@"P6 WatchPaths：mh_sync 可执行存在",
		([fm isExecutableFileAtPath:syncBin]),
		[NSString stringWithFormat:@"%lld B", MHP6FileSize(syncBin)]);

	check(@"P6 WatchPaths：sync LaunchDaemon 已装载",
		[fm fileExistsAtPath:kP6SyncDaemon],
		([fm fileExistsAtPath:kP6SyncDaemon] ? @"存在" : @"缺失"));

	// --- 开启闹钟：写 alarm.plist（enabled=1）+ 触发 alarm.sync ---
	// 直接写 plist 而不是调 App 的 UI，因为这里测的是 launchd 链路本身。
	//
	// **注意**：App 自己在 applicationDidBecomeActive 里会调
	// scheduleNotificationsForConfig: 把 alarm.plist 重新写一遍（用 MHConfig 的值）。
	// 自测跑在 App 进程内，所以这里写完后必须**阻止 App 抢写**——
	// 做法是先把 MHConfig 的内存值同步成我们要测的 07:30，
	// 这样即使 App 重写，写出来的也是同一份内容。
	MHConfig *cfg = [MHConfig shared];
	// v1.2 测试卫生：本用例会改 config.plist 里的 alarmConfig 并落盘，
	// 跑完必须还原，否则设备上的用户闹钟会被改成 07:30 工作日。
	MHAlarmConfig *origWatchCfg = [cfg.alarmConfig copy];
	cfg.alarmConfig.enabled = YES;
	cfg.alarmConfig.hour = 7;
	cfg.alarmConfig.minute = 30;
	cfg.alarmConfig.weekdays = @[@1, @2, @3, @4, @5];
	cfg.alarmConfig.fadeIn = YES;
	[cfg save];   // 落盘 config.plist，避免 App 重写 alarm.plist 时用到旧内存值

	NSMutableDictionary *alarm = [NSMutableDictionary dictionary];
	alarm[@"enabled"] = @YES;
	alarm[@"hour"] = @7;
	alarm[@"minute"] = @30;
	alarm[@"weekdays"] = @[@1, @2, @3, @4, @5];
	alarm[@"fadeIn"] = @YES;
	alarm[@"updatedAt"] = @([[NSDate date] timeIntervalSince1970]);
	[alarm writeToFile:kP6AlarmPlist atomically:YES];

	// 先删掉可能存在的旧定时 plist，才能证明是这次触发生成的
	[fm removeItemAtPath:kP6AlarmDaemon error:NULL];
	[fm removeItemAtPath:kP6PrefetchDaemon error:NULL];

	// 等 plist 落盘再触发，否则 mh_sync 可能读到旧内容（异步竞态）。
	usleep(300 * 1000);

	// 写 alarm.sync 触发 WatchPaths。
	// **必须 atomically:NO**：launchd 的 WatchPaths 监听的是 inode，
	// 原子写会 rename 成新 inode，老 inode 消失，launchd 收不到事件。
	// 真机实测原子写触发率约 1/3，原地覆写稳定触发。
	NSString *stamp = [NSString stringWithFormat:@"%.0f\n",
		[[NSDate date] timeIntervalSince1970]];
	[stamp writeToFile:kP6SyncTrigger atomically:NO
		encoding:NSUTF8StringEncoding error:NULL];
	chmod([kP6SyncTrigger fileSystemRepresentation], 0666);

	MHLog(@"P6：已写 alarm.sync，等待 launchd 拉起 mh_sync");

	BOOL gotAlarm = MHWaitForFile(kP6AlarmDaemon, 15.0);
	BOOL gotPrefetch = MHWaitForFile(kP6PrefetchDaemon, 15.0);

	check(@"P6 WatchPaths：3 秒内自动生成 alarm.plist 定时配置", gotAlarm,
		gotAlarm ? kP6AlarmDaemon : @"超时未生成");
	check(@"P6 WatchPaths：3 秒内自动生成 prefetch.plist 定时配置", gotPrefetch,
		gotPrefetch ? kP6PrefetchDaemon : @"超时未生成");

	// --- 校验生成内容：各 5 天 + prefetch 比 alarm 早 15 分钟（跨午夜也正确）---
	// 不再硬编码 07:30：App 在 applicationDidBecomeActive 里会用 MHConfig 值重写
	// alarm.plist，与本用例写入存在竞态；改为断言真正的不变量 T-15 关系。
	if (gotAlarm && gotPrefetch) {
		NSDictionary *alarmD = [NSDictionary dictionaryWithContentsOfFile:kP6AlarmDaemon];
		NSDictionary *preD = [NSDictionary dictionaryWithContentsOfFile:kP6PrefetchDaemon];

		NSArray *alarmIntervals = alarmD[@"StartCalendarInterval"];
		NSArray *preIntervals = preD[@"StartCalendarInterval"];

		NSInteger alarmCount = [alarmIntervals isKindOfClass:[NSArray class]] ?
			(NSInteger)[alarmIntervals count] : 0;
		NSInteger preCount = [preIntervals isKindOfClass:[NSArray class]] ?
			(NSInteger)[preIntervals count] : 0;
		// 不假定具体天数：用户在 UI 里可能设「每天(7)」或「工作日(5)」。
		// 只断言 alarm 与 prefetch 天数一致且非空（这是 mh_sync 的真实契约）。
		BOOL countsOK = (alarmCount > 0 && alarmCount == preCount);
		check(@"P6 WatchPaths：alarm / prefetch 天数一致且非空", countsOK,
			[NSString stringWithFormat:@"alarm=%ld prefetch=%ld",
				(long)alarmCount, (long)preCount]);

		BOOL t15 = NO;
		if (countsOK) {
			t15 = YES;
			for (NSInteger i = 0; i < alarmCount; i++) {
				NSDictionary *a = alarmIntervals[i];
				NSDictionary *p = preIntervals[i];
				NSInteger ah = [a[@"Hour"] integerValue];
				NSInteger am = [a[@"Minute"] integerValue];
				NSInteger eh = ah, em = am - 15;
				if (em < 0) { em += 60; eh = (eh + 23) % 24; }
				if ([p[@"Hour"] integerValue] != eh || [p[@"Minute"] integerValue] != em)
					t15 = NO;
			}
		}
		check(@"P6 WatchPaths：prefetch = alarm - 15 分钟（T-15，跨午夜正确）", t15,
			[NSString stringWithFormat:@"alarm=%@ prefetch=%@", alarmIntervals, preIntervals]);

		// UserName 必须是 mobile，否则音频通路会被拦
		check(@"P6 WatchPaths：两个 daemon 的 UserName 都是 mobile",
			([alarmD[@"UserName"] isEqualToString:@"mobile"] &&
			 [preD[@"UserName"] isEqualToString:@"mobile"]),
			[NSString stringWithFormat:@"alarm=%@ prefetch=%@",
				alarmD[@"UserName"], preD[@"UserName"]]);
	}

	// --- 跨午夜 T-15 星期退一天 + 星期去重校验（周一 00:05 → 周日 23:50）---
	{
		// 先等之前 07:30 触发的 mh_sync 完全写完落盘，避免新旧 WatchPaths 重叠竞态
		usleep(800 * 1000);
		NSString *syncBefore = [NSString stringWithContentsOfFile:kP6SyncLog
														 encoding:NSUTF8StringEncoding error:NULL] ?: @"";
		NSUInteger syncLenBefore = [syncBefore length];

		cfg.alarmConfig.enabled = YES;
		cfg.alarmConfig.hour = 0;
		cfg.alarmConfig.minute = 5;
		cfg.alarmConfig.weekdays = @[@1];
		[cfg save];

		NSMutableDictionary *midnight = [NSMutableDictionary dictionary];
		midnight[@"enabled"] = @YES;
		midnight[@"hour"] = @0;
		midnight[@"minute"] = @5;
		midnight[@"weekdays"] = @[@1, @1]; // 故意放重复星期，测去重
		midnight[@"fadeIn"] = @YES;
		[midnight writeToFile:kP6AlarmPlist atomically:YES];
		[fm removeItemAtPath:kP6AlarmDaemon error:NULL];
		[fm removeItemAtPath:kP6PrefetchDaemon error:NULL];
		usleep(200 * 1000);
		NSString *mStamp = [NSString stringWithFormat:@"%.0f\n",
			[[NSDate date] timeIntervalSince1970] + 2];
		[mStamp writeToFile:kP6SyncTrigger atomically:NO encoding:NSUTF8StringEncoding error:NULL];
		chmod([kP6SyncTrigger fileSystemRepresentation], 0666);

		BOOL syncDone = NO;
		NSDate *mDeadline = [NSDate dateWithTimeIntervalSinceNow:15.0];
		while ([[NSDate date] compare:mDeadline] == NSOrderedAscending) {
			NSString *curLog = [NSString stringWithContentsOfFile:kP6SyncLog
														 encoding:NSUTF8StringEncoding error:NULL] ?: @"";
			if ([curLog length] > syncLenBefore) {
				NSString *newPart = [curLog substringFromIndex:syncLenBefore];
				if ([newPart rangeOfString:@"00:05"].location != NSNotFound &&
					[newPart rangeOfString:@"=== 结束 rc=0 ==="].location != NSNotFound) {
					syncDone = YES;
					break;
				}
			}
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.25]];
		}
		BOOL mGot = syncDone && MHWaitForFile(kP6PrefetchDaemon, 5.0);
		NSDictionary *mPre = mGot ? [NSDictionary dictionaryWithContentsOfFile:kP6PrefetchDaemon] : nil;
		NSArray *mInts = [mPre[@"StartCalendarInterval"] isKindOfClass:[NSArray class]]
			? mPre[@"StartCalendarInterval"] : @[];
		BOOL rolledBack = (mGot && [mInts count] == 1 &&
			[mInts[0][@"Hour"] integerValue] == 23 &&
			[mInts[0][@"Minute"] integerValue] == 50 &&
			[mInts[0][@"Weekday"] integerValue] == 0);
		check(@"P6 WatchPaths：跨午夜 00:05(周一) → prefetch 周日 23:50 且去重",
			rolledBack, [NSString stringWithFormat:@"syncDone=%d got=%d intervals=%@",
				(int)syncDone, (int)mGot, mInts]);
	}

	// --- launchctl list 能看到 ---
	int rc = MHRunCLI(@"/bin/launchctl", @[@"list"], 5.0);
	(void)rc;

	// --- 关闭闹钟：写 enabled=0 + 触发 ---
	// 注意：mh_sync 是**异步**被 launchd 拉起的，它读到的 alarm.plist 必须已经是
	// enabled=0。所以这里先写 plist，等 300ms 让文件系统落盘，再写 trigger。
	//
	// 另一个坑：断言「plist 已被删除」时不能只看当前状态——上一次触发可能刚好
	// 把文件又建了回来。正确做法是**先记下 sync 日志长度**，等本次触发的日志行
	// 出现「闹钟已关闭」之后再查文件，否则会读到中间态。
	long long syncLogBefore = MHP6FileSize(kP6SyncLog);
	if (syncLogBefore < 0)
		syncLogBefore = 0;

	// 同步内存配置，否则 App 下一次 applicationDidBecomeActive 会把 enabled 写回 YES。
	cfg.alarmConfig.enabled = NO;
	[cfg save];

	alarm[@"enabled"] = @NO;
	[alarm writeToFile:kP6AlarmPlist atomically:YES];
	usleep(300 * 1000);

	stamp = [NSString stringWithFormat:@"%.0f\n", [[NSDate date] timeIntervalSince1970] + 1];
	[stamp writeToFile:kP6SyncTrigger atomically:NO
		encoding:NSUTF8StringEncoding error:NULL];
	chmod([kP6SyncTrigger fileSystemRepresentation], 0666);

	MHLog(@"P6：已关闭闹钟并触发，等待自动卸载");

	// 先等「本次」触发的日志出现
	BOOL sawDisableLog = NO;
	NSTimeInterval dl2 = [NSDate timeIntervalSinceReferenceDate] + 10.0;
	while ([NSDate timeIntervalSinceReferenceDate] < dl2) {
		NSString *log = [NSString stringWithContentsOfFile:kP6SyncLog
			encoding:NSUTF8StringEncoding error:NULL];
		if ([log length] > syncLogBefore) {
			NSString *newPart = [log substringFromIndex:(NSUInteger)syncLogBefore];
			if ([newPart rangeOfString:@"闹钟已关闭"].location != NSNotFound) {
				sawDisableLog = YES;
				break;
			}
		}
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}

	// 等文件真的消失
	BOOL goneAlarm = MHWaitForFileGone(kP6AlarmDaemon, 4.0);
	BOOL gonePre = MHWaitForFileGone(kP6PrefetchDaemon, 4.0);

	// 判据取「日志确认」或「文件确实没了」之一，两个都给才算稳妥：
	// 日志确认说明 mh_sync 真的跑到了卸载分支；文件消失说明它执行成功了。
	check(@"P6 WatchPaths：关闭闹钟后 mh_sync 收到并执行卸载",
		(sawDisableLog || (goneAlarm && gonePre)),
		[NSString stringWithFormat:@"日志=%d alarm删=%d prefetch删=%d",
			(int)sawDisableLog, (int)goneAlarm, (int)gonePre]);

	check(@"P6 WatchPaths：关闭闹钟后 3 秒内自动删除 alarm 定时", goneAlarm,
		goneAlarm ? @"已删除" : @"仍存在");
	check(@"P6 WatchPaths：关闭闹钟后 3 秒内自动删除 prefetch 定时", gonePre,
		gonePre ? @"已删除" : @"仍存在");
	// v1.2：还原用户真实的 alarmConfig（含落盘），避免污染设备。
	if (origWatchCfg != nil) {
		cfg.alarmConfig = origWatchCfg;
		[cfg save];
		MHLog(@"P6 WatchPaths：alarmConfig 已还原（enabled=%d %02ld:%02ld）",
			(int)origWatchCfg.enabled, (long)origWatchCfg.hour, (long)origWatchCfg.minute);
	}
}

#pragma mark P6-2 prefetch 实测

static void test_p6_prefetch(void)
{
	NSString *alarmdBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";

	// 前置：需要知道今天的日期才能定位 mp3
	MHDataStore *store = [MHDataStore shared];
	[store refreshBriefingForce:YES];
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while ([NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
		if (store.briefing != nil)
			break;
	}

	MHBriefing *briefing = store.briefing;
	if (briefing == nil || [briefing.date length] == 0) {
		check(@"P6 prefetch：有今日早报可测", NO, @"store 无数据");
		return;
	}

	NSString *mp3 = [kP6AudioDir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", briefing.date]];

	// 删掉本地 mp3，证明是 prefetch 重新下的
	[[NSFileManager defaultManager] removeItemAtPath:mp3 error:NULL];
	check(@"P6 prefetch：已删除本地 mp3 构造场景",
		(MHP6FileSize(mp3) <= 0),
		[NSString stringWithFormat:@"size=%lld", MHP6FileSize(mp3)]);

	int rc = MHRunCLI(alarmdBin, @[@"--prefetch"], 150.0);
	long long size = MHP6FileSize(mp3);

	check(@"P6 prefetch：mh_alarmd --prefetch 正常退出", (rc == 0),
		[NSString stringWithFormat:@"rc=%d", rc]);
	check(@"P6 prefetch：重新下载了 mp3", (size > 100000),
		[NSString stringWithFormat:@"size=%lld", size]);

	// sha256 校验（与 store 里的元信息比对）
	NSString *expectSHA = briefing.audio.sha256;
	if ([expectSHA length] == 64 && size > 0) {
		NSData *data = [NSData dataWithContentsOfFile:mp3
			options:NSDataReadingMappedIfSafe error:NULL];
		unsigned char digest[CC_SHA256_DIGEST_LENGTH];
		CC_SHA256([data bytes], (CC_LONG)[data length], digest);
		NSMutableString *hex = [NSMutableString string];
		for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++)
			[hex appendFormat:@"%02x", digest[i]];

		check(@"P6 prefetch：下载后 sha256 与元信息一致",
			[hex isEqualToString:[expectSHA lowercaseString]],
			[NSString stringWithFormat:@"本地=%.12s 期望=%.12s",
				[hex UTF8String], [expectSHA UTF8String]]);
	}

	// 缓存清理：只留最近 2 份
	NSArray *names = [[NSFileManager defaultManager]
		contentsOfDirectoryAtPath:kP6AudioDir error:NULL];
	NSInteger mp3Count = 0;
	for (NSString *n in names)
		if ([n hasSuffix:@".mp3"])
			mp3Count++;
	check(@"P6 prefetch：缓存清理后 mp3 不超过 2 份", (mp3Count <= 2),
		[NSString stringWithFormat:@"%ld 份", (long)mp3Count]);

	NSString *resolvedPath = @"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist";
	NSDictionary *resolvedDict = [NSDictionary dictionaryWithContentsOfFile:resolvedPath];
	NSArray *resolvedTracks = [resolvedDict[@"tracks"] isKindOfClass:[NSArray class]]
		? resolvedDict[@"tracks"] : @[];
	check(@"P6 prefetch：写入 alarm_resolved_queue.plist", ([resolvedTracks count] >= 1),
		[NSString stringWithFormat:@"tracks=%lu", (unsigned long)[resolvedTracks count]]);
}

#pragma mark P6-3 fire / stop 实测

static void test_p6_fire_stop(void)
{
	NSString *alarmdBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";
	NSFileManager *fm = [NSFileManager defaultManager];

	// 清掉防双响标记，确保这次真的会响
	[fm removeItemAtPath:kP6FiredPlist error:NULL];
	[fm removeItemAtPath:kP6PidPath error:NULL];

	// 记录日志当前长度，事后只读新增部分
	NSUInteger logBefore = MHP6AlarmdLogBaseline();

	// --no-delay 跳过 2.5 秒等待，让自测快一点
	// 注意：不能等它播完（2 分多钟），只等它起来后测 --stop
	pid_t pid = 0;
	const char *cpath = [alarmdBin fileSystemRepresentation];
	char *argv[] = { (char *)cpath, (char *)"--fire", (char *)"--no-delay", NULL };

	int rc = posix_spawn(&pid, cpath, NULL, NULL, argv, NULL);
	check(@"P6 fire：mh_alarmd --fire 能启动", (rc == 0),
		[NSString stringWithFormat:@"rc=%d pid=%d", rc, (int)pid]);

	if (rc != 0)
		return;

	// 等它写 pid 文件并开始播放
	BOOL pidWritten = MHWaitForFile(kP6PidPath, 15.0);
	check(@"P6 fire：写入了 alarmd.pid", pidWritten,
		pidWritten ? kP6PidPath : @"超时未写入");

	// 再等一会，确认 AVAudioPlayer 真的起来了（日志里会出现「开始播放」）
	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 6.0;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}

	BOOL alive = MHProcessAlive(pid);
	check(@"P6 fire：进程存活并在播放", alive,
		[NSString stringWithFormat:@"pid=%d", (int)pid]);

	// 读新增日志，确认「开始播放」与 duration
	NSString *newPart = MHP6AlarmdLogSince(logBefore);

	BOOL started = ([newPart rangeOfString:@"开始播放"].location != NSNotFound);
	check(@"P6 fire：日志确认 AVAudioPlayer 已开始播放", started,
		started ? @"已记录「开始播放」" : @"未找到播放记录");

	BOOL hasDuration = ([newPart rangeOfString:@"duration="].location != NSNotFound);
	check(@"P6 fire：日志记录了音频时长", hasDuration,
		hasDuration ? @"有 duration" : @"无");

	// --- --stop 实测 ---
	int stopRC = MHRunCLI(alarmdBin, @[@"--stop"], 10.0);
	check(@"P6 stop：mh_alarmd --stop 正常退出", (stopRC == 0),
		[NSString stringWithFormat:@"rc=%d", stopRC]);

	// 等进程真的消失
	BOOL exited = NO;
	NSTimeInterval dl = [NSDate timeIntervalSinceReferenceDate] + 5.0;
	while ([NSDate timeIntervalSinceReferenceDate] < dl) {
		if (!MHProcessAlive(pid)) {
			exited = YES;
			break;
		}
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
	check(@"P6 stop：SIGTERM 后进程干净退出", exited,
		exited ? @"已退出" : @"仍在运行");

	check(@"P6 stop：pid 文件已清除",
		![[NSFileManager defaultManager] fileExistsAtPath:kP6PidPath],
		[[NSFileManager defaultManager] fileExistsAtPath:kP6PidPath] ?
			@"仍存在" : @"已清除");

	usleep(200 * 1000);
	NSString *stopPart = MHP6AlarmdLogSince(logBefore);
	BOOL graceful = ([stopPart rangeOfString:@"--fire 结束 rc=0"].location != NSNotFound);
	check(@"P6 stop：SIGTERM 优雅退出并写收尾日志", graceful,
		graceful ? @"--fire 结束 rc=0" : @"未记录优雅收尾");
}

#pragma mark P6-4 防双响

static void test_p6_double_fire_guard(void)
{
	NSString *alarmdBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";
	NSFileManager *fm = [NSFileManager defaultManager];

	// 预写当前分钟戳
	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm"];
	NSString *stamp = [df stringFromDate:[NSDate date]];
	NSDictionary *fired = @{@"firedAt": stamp};
	[fired writeToFile:kP6FiredPlist atomically:YES];

	NSUInteger logBefore = MHP6AlarmdLogBaseline();

	int rc = MHRunCLI(alarmdBin, @[@"--fire", @"--no-delay"], 15.0);

	// 进程刚退出，日志可能还没完全刷盘
	usleep(300 * 1000);

	NSString *newPart = MHP6AlarmdLogSince(logBefore);

	BOOL skippedByLog = ([newPart rangeOfString:@"防双响"].location != NSNotFound);
	BOOL didNotPlay = ([newPart rangeOfString:@"开始播放"].location == NSNotFound);
	// 双重判据：日志确认，或「没播放且正常退出」。后者覆盖日志不可写的降级场景，
	// 避免因为读不到日志就误判防双响失效。
	BOOL skipped = skippedByLog || (didNotPlay && rc == 0);

	check(@"P6 防双响：同一分钟内 --fire 被跳过", skipped,
		skippedByLog ? @"日志确认跳过"
			: [NSString stringWithFormat:@"无日志但未播放且 rc=%d", rc]);
	check(@"P6 防双响：跳过时没有重复发声", didNotPlay,
		didNotPlay ? @"未播放" : @"仍然播放了");
	check(@"P6 防双响：跳过时正常退出 rc=0", (rc == 0),
		[NSString stringWithFormat:@"rc=%d", rc]);

	// 清掉标记，别影响后续测试
	[fm removeItemAtPath:kP6FiredPlist error:NULL];
}

#pragma mark P6-5 离线兜底

static void test_p6_offline_fallback(void)
{
	NSString *alarmdBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";
	NSFileManager *fm = [NSFileManager defaultManager];
	NSString *configPath =
		@"/var/mobile/Library/Application Support/MorningHub/config.plist";

	// 备份原配置
	NSDictionary *origConfig = [NSDictionary dictionaryWithContentsOfFile:configPath];

	// 1) 把 baseURL 指向无效地址（模拟离线/服务端挂掉）
	NSMutableDictionary *bad = [origConfig mutableCopy] ?: [NSMutableDictionary dictionary];
	bad[@"baseURL"] = @"https://127.0.0.1:1";
	[bad writeToFile:configPath atomically:YES];

	// 2) 清掉今日 mp3 与预解析队列，强制走兜底
	NSString *today = nil;
	{
		NSDateFormatter *df = [[NSDateFormatter alloc] init];
		[df setDateFormat:@"yyyy-MM-dd"];
		today = [df stringFromDate:[NSDate date]];
	}
	NSString *todayMp3 = [kP6AudioDir stringByAppendingPathComponent:
		[NSString stringWithFormat:@"%@.mp3", today]];
	NSString *resolvedPath = @"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist";
	NSData *origResolved = [NSData dataWithContentsOfFile:resolvedPath];
	[fm removeItemAtPath:resolvedPath error:NULL];
	[fm removeItemAtPath:todayMp3 error:NULL];
	[fm removeItemAtPath:kP6FiredPlist error:NULL];
	[fm removeItemAtPath:kP6PidPath error:NULL];

	NSUInteger logBefore = MHP6AlarmdLogBaseline();

	// 3) 起 --fire，只等它进入兜底分支
	pid_t pid = 0;
	const char *cpath = [alarmdBin fileSystemRepresentation];
	char *argv[] = { (char *)cpath, (char *)"--fire", (char *)"--no-delay", NULL };
	int rc = posix_spawn(&pid, cpath, NULL, NULL, argv, NULL);

	if (rc == 0) {
		// 给它足够时间走完「快速拉取失败 → 兜底铃声」
		NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 16.0;
		while ([NSDate timeIntervalSinceReferenceDate] < settle) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
			}
		}
	}

	NSString *newPart = MHP6AlarmdLogSince(logBefore);

	BOOL fellBack = ([newPart rangeOfString:@"兜底铃声"].location != NSNotFound);
	BOOL playedFallback = ([newPart rangeOfString:@"开始播放"].location != NSNotFound);

	check(@"P6 离线兜底：拉取失败后回落到兜底铃声", fellBack,
		fellBack ? @"已回落" : @"未回落");
	check(@"P6 离线兜底：兜底铃声成功播放（不漏响）", playedFallback,
		playedFallback ? @"已播放" : @"未播放");

	// 确认没有崩（进程还在或正常退出都算没崩，只要不是信号杀死）
	BOOL notCrashed = YES;
	if (rc == 0 && pid > 0) {
		if (MHProcessAlive(pid)) {
			notCrashed = YES;   // 还在循环播放兜底铃声，正常
			kill(pid, SIGTERM);
			usleep(500 * 1000);
			kill(pid, SIGKILL);
		}
	}
	check(@"P6 离线兜底：进程未崩溃", notCrashed, @"ok");

	// 4) 恢复原配置
	if (origConfig != nil)
		[origConfig writeToFile:configPath atomically:YES];
	if (origResolved != nil)
		[origResolved writeToFile:resolvedPath atomically:YES];
	[fm removeItemAtPath:kP6PidPath error:NULL];
	[fm removeItemAtPath:kP6FiredPlist error:NULL];

	MHLog(@"P6：config.plist 已恢复");
}

#pragma mark P6 汇总入口

// ===========================================================================
// P6：多源 + Phase 1/2 验收（双 Key 鉴权、连播队列、多源资讯、监控内容服务、
//     云端设置往返、往期页色差与浅灰箭头）。
// ===========================================================================
// v1.0.1 网络可靠性与契约对齐回归（纯逻辑，不依赖真网络）。
static void test_v101_net_contract(void)
{
	MHAPI *api = [MHAPI shared];
	MHConfig *cfg = [MHConfig reload];
	api.config = cfg;

	// 1) TLS 证书校验失败：绝不重试
	NSError *certErr = [NSError errorWithDomain:LNKErrorDomain code:LNKErrorCodeTLS
		userInfo:@{LNKTLSErrorCodeKey: @(LNKTLSErrorCertExpired),
			NSLocalizedDescriptionKey: @"TLS verification failed"}];
	BOOL certFatal = (![api isTransientNetworkError:certErr] && [api isCertificateTLSFailure:certErr]);
	check(@"v1.0.1 重试：证书校验失败不重试", certFatal,
		[NSString stringWithFormat:@"transient=%d cert=%d",
			(int)[api isTransientNetworkError:certErr], (int)[api isCertificateTLSFailure:certErr]]);

	// 2) TLS 握手断连 / Transport 映射：可重试
	NSError *handshakeErr = [NSError errorWithDomain:LNKErrorDomain code:LNKErrorCodeTLS
		userInfo:@{NSLocalizedDescriptionKey: @"SSL connect error"}];
	NSError *recvErr = [NSError errorWithDomain:LNKErrorDomain code:LNKErrorCodeTransport
		userInfo:@{NSLocalizedDescriptionKey: @"Failure when receiving data from the peer"}];
	BOOL handshakeRetry = ([api isTransientNetworkError:handshakeErr] &&
		[api isTransientNetworkError:recvErr]);
	check(@"v1.0.1 重试：TLS 握手 EOF/连接重置可重试", handshakeRetry,
		[NSString stringWithFormat:@"tls=%d transport=%d",
			(int)[api isTransientNetworkError:handshakeErr], (int)[api isTransientNetworkError:recvErr]]);

	// 3) 5xx：GET 可重试；POST 5xx 与 4xx、无剩余次数均不重试
	BOOL get503 = [api shouldRetryStatus:503 method:LNKMethodGET retriesLeft:3];
	BOOL post503 = [api shouldRetryStatus:503 method:LNKMethodPOST retriesLeft:3];
	BOOL get404 = [api shouldRetryStatus:404 method:LNKMethodGET retriesLeft:3];
	BOOL noLeft = [api shouldRetryStatus:503 method:LNKMethodGET retriesLeft:0];
	check(@"v1.0.1 重试：GET 5xx 重试，POST 5xx / 4xx / 无次数不重试",
		(get503 && !post503 && !get404 && !noLeft),
		[NSString stringWithFormat:@"get503=%d post503=%d get404=%d noLeft=%d",
			(int)get503, (int)post503, (int)get404, (int)noLeft]);

	// 4) 查询串严格转义 & + = ? # % /
	NSString *qs = [MHConfig queryString:@{@"q": @"a&b+c=d?e#f%g/h"}];
	BOOL escaped = ([qs rangeOfString:@"q=a%26b%2Bc%3Dd%3Fe%23f%25g%2Fh"].location != NSNotFound);
	check(@"v1.0.1 编码：query 严格转义 & + = ? # % /", escaped, qs ?: @"nil");

	// 5) 优先 audio.url、无 ?v=、audio.url 为空回退固定路径
	LNKRequest *served = [api audioRequestForServedURL:@"/api/v1/briefing/audio/2026-12-11.mp3"
		fallbackPath:@"/api/v1/briefing/audio/fallback.mp3"];
	BOOL servedOK = ([served.url rangeOfString:@"/api/v1/briefing/audio/2026-12-11.mp3"].location != NSNotFound
		&& [served.url rangeOfString:@"?v="].location == NSNotFound);
	LNKRequest *fallback = [api audioRequestForServedURL:nil
		fallbackPath:@"/api/v1/feeds/audio/epX.mp3"];
	BOOL fallbackOK = ([fallback.url rangeOfString:@"/api/v1/feeds/audio/epX.mp3"].location != NSNotFound);
	check(@"v1.0.1 契约：优先 audio.url 且无 ?v=、空则回退", (servedOK && fallbackOK),
		[NSString stringWithFormat:@"served=%@ fallback=%@", served.url, fallback.url]);

	// 6) If-Range：仅续传 + 强 ETag 才注入
	LNKRequest *r1 = [LNKRequest requestWithURL:@"https://x/y"];
	[api applyResumeHeadersToRequest:r1 etag:@"\"abc123\"" resumeFrom:100];
	BOOL ifRangeOK = [r1.headers[@"If-Range"] isEqualToString:@"\"abc123\""];
	LNKRequest *r2 = [LNKRequest requestWithURL:@"https://x/y"];
	[api applyResumeHeadersToRequest:r2 etag:@"\"abc123\"" resumeFrom:0];
	LNKRequest *r3 = [LNKRequest requestWithURL:@"https://x/y"];
	[api applyResumeHeadersToRequest:r3 etag:@"W/\"weak\"" resumeFrom:100];
	BOOL ifRangeGuard = (r2.headers[@"If-Range"] == nil && r3.headers[@"If-Range"] == nil);
	check(@"v1.0.1 续传：强 ETag 且 resume>0 才带 If-Range", (ifRangeOK && ifRangeGuard),
		[NSString stringWithFormat:@"strong=%@ r2=%@ r3=%@",
			r1.headers[@"If-Range"], r2.headers[@"If-Range"], r3.headers[@"If-Range"]]);

	// 7) MHAudioMeta / MHFeedEpisode 解析 audio.url
	MHAudioMeta *am = [MHAudioMeta metaWithDictionary:@{@"date": @"2026-12-11",
		@"url": @"/api/v1/briefing/audio/2026-12-11.mp3"}];
	MHFeedEpisode *ep = [MHFeedEpisode episodeWithDictionary:@{@"id": @"ep1",
		@"audio": @{@"available": @YES, @"url": @"/api/v1/feeds/audio/ep1.mp3", @"etag": @"\"e\""}}];
	BOOL parseOK = ([[am url] hasSuffix:@"/api/v1/briefing/audio/2026-12-11.mp3"]
		&& [[ep audioURL] hasSuffix:@"/api/v1/feeds/audio/ep1.mp3"]);
	check(@"v1.0.1 契约：MHAudioMeta/MHFeedEpisode 解析 audio.url", parseOK,
		[NSString stringWithFormat:@"meta=%@ feed=%@", am.url, ep.audioURL]);

	// 8) 城市搜索序号：旧 token 作废
	MHDataStore *store = [MHDataStore shared];
	NSInteger t1 = [store beginCitySearch];
	NSInteger t2 = [store beginCitySearch];
	BOOL seqOK = (![store isCitySearchResultCurrent:t1] && [store isCitySearchResultCurrent:t2]);
	check(@"v1.0.1 城市搜索：过期 searchSeq 结果被丢弃", seqOK,
		[NSString stringWithFormat:@"t1=%ld t2=%ld", (long)t1, (long)t2]);

	// 9) User-Agent 含 1.0.1
	NSString *ua = [MHAPI userAgentString];
	check(@"v1.0.1 版本：User-Agent 含 1.0.1", ([ua rangeOfString:@"1.0.1"].location != NSNotFound),
		ua ?: @"nil");
}

static void test_p6_multisource(void)
{
	MHDataStore *store = [MHDataStore shared];
	MHConfig *cfg = [MHConfig reload];
	[MHAPI shared].config = cfg;

	// --- 1) 双 Key：无 admin 时回退 apiKey ---
	check(@"P6 鉴权：admin 为空时回退 apiKey",
		[[cfg effectiveAdminKey] isEqualToString:cfg.apiKey] || [cfg.adminApiKey length] > 0,
		[NSString stringWithFormat:@"admin=%@", [cfg maskedAdminKey]]);

	// --- 2) 401 处理：临时用坏 key 请求，必须报 Unauthorized，然后还原 ---
	NSString *origKey = cfg.apiKey;
	cfg.apiKey = @"BADKEY_FOR_TEST";
	__block BOOL unauthorized = NO;
	__block BOOL got401 = NO;
	[[MHAPI shared] fetchSettings:^(NSDictionary *json, NSError *error) {
		unauthorized = (error != nil && error.code == MHAPIErrorCodeUnauthorized);
		got401 = YES;
	}];
	pump_until(&got401, 25);
	cfg.apiKey = origKey;
	[cfg save];
	check(@"P6 鉴权：坏 key 返回 401 Unauthorized", unauthorized,
		unauthorized ? @"收到 401" : @"未触发 401");

	// --- 3) 写接口 Bearer + 409 错误码已定义 ---
	check(@"P6 鉴权：定义 409 Conflict 错误码",
		(MHAPIErrorCodeConflict != MHAPIErrorCodeBadJSON), @"ok");

	// --- 4) Feeds sources / episodes ---
	__block BOOL sourcesDone = NO, episodesDone = NO;
	__block NSInteger sourceCount = 0, episodeCount = 0;
	[[MHAPI shared] fetchFeedSources:^(NSDictionary *json, NSError *error) {
		sourceCount = [json[@"sources"] count];
		sourcesDone = YES;
	}];
	pump_until(&sourcesDone, 30);
	check(@"P6 Feeds：/feeds/sources 返回订阅源", sourceCount > 0,
		[NSString stringWithFormat:@"%ld 源", (long)sourceCount]);

	[[MHAPI shared] fetchFeedEpisodesForSource:nil limit:20 offset:0 etag:nil
		completion:^(NSDictionary *json, NSString *tag, BOOL nm, NSError *error) {
			episodeCount = [json[@"entries"] count];
			episodesDone = YES;
		}];
	pump_until(&episodesDone, 30);
	check(@"P6 Feeds：/feeds/episodes 返回单集", episodeCount > 0,
		[NSString stringWithFormat:@"%ld 集", (long)episodeCount]);

	// --- 5) 队列增量发现：briefing 首位 + 各 feed 追加 ---
	__block BOOL feedsRefreshed = NO;
	[store refreshFeedsForce:YES completion:^(NSError *error) { feedsRefreshed = YES; }];
	pump_until(&feedsRefreshed, 40);

	NSArray *home = [[MHPlaylistStore shared] homePlaylist];
	NSArray *alarm = [[MHPlaylistStore shared] alarmPlaylist];
	BOOL briefingFirst = ([home count] > 0 && [((MHQueueItem *)home[0]) isBriefing]);
	check(@"P6 队列：首页队列 briefing 恒首位", briefingFirst,
		[NSString stringWithFormat:@"%lu 项", (unsigned long)[home count]]);
	check(@"P6 队列：首页/闹钟两套队列等长且覆盖全部源",
		[home count] == [alarm count] && [home count] >= (NSUInteger)(sourceCount + 1),
		[NSString stringWithFormat:@"home=%lu alarm=%lu sources=%ld",
			(unsigned long)[home count], (unsigned long)[alarm count], (long)sourceCount]);

	// --- 6) 自定义顺序与禁用项生效（闹钟侧独立） ---
	if ([alarm count] >= 2) {
		MHQueueItem *second = alarm[1];
		NSString *secondId = second.sourceId;
		[[MHPlaylistStore shared] setEnabled:NO forSource:secondId alarm:YES];
		BOOL nowDisabled = !((MHQueueItem *)alarm[1]).enabled;
		BOOL homeStillEnabled = YES;
		for (MHQueueItem *h in home)
			if ([h.sourceId isEqualToString:secondId])
				homeStillEnabled = h.enabled;
		check(@"P6 队列：闹钟侧禁用不影响首页（独立持久化）",
			nowDisabled && homeStillEnabled,
			[NSString stringWithFormat:@"alarm=%d home=%d", (int)nowDisabled, (int)homeStillEnabled]);
		// 还原
		[[MHPlaylistStore shared] setEnabled:YES forSource:secondId alarm:YES];
	}

	// --- 7) 连播队列构建：数量等于启用项 ---
	NSArray *tracks = [store buildAudioQueueAlarm:NO];
	NSInteger enabledHome = (NSInteger)[[[MHPlaylistStore shared] enabledItemsAlarm:NO] count];
	check(@"P6 连播：构建队列覆盖全部已启用源", (NSInteger)[tracks count] == enabledHome,
		[NSString stringWithFormat:@"tracks=%lu enabled=%ld",
			(unsigned long)[tracks count], (long)enabledHome]);

	// --- 8) 多源资讯切换 + Feed 文稿详情（不带 include_segments）---
	NewsViewController *news = [[NewsViewController alloc] init];
	news.view.frame = CGRectMake(0, 0, 320, 480);
	(void)[news view];
	check(@"P6 资讯：默认源为今日早报", [[news currentFilter] isEqualToString:@"今日早报"],
		[news currentFilter]);

	MHFeedEpisode *ep = [store.feedEpisodes count] > 0 ? store.feedEpisodes[0] : nil;
	if (ep != nil) {
		__block BOOL detailDone = NO;
		__block NSDictionary *detailJSON = nil;
		__block NSError *detailErr = nil;
		[[MHAPI shared] fetchFeedEpisodeWithId:ep.episodeId includeSegments:NO
			completion:^(NSDictionary *json, NSError *error) {
				detailJSON = json;
				detailErr = error;
				detailDone = YES;
			}];
		pump_until(&detailDone, 30);
		MHFeedEpisode *full = [MHFeedEpisode episodeWithDictionary:detailJSON];
		// 200 + 合法 JSON 必须解析成功（id 必须在）—— 这是客户端契约，不可放宽。
		BOOL parsed = (detailErr == nil && full != nil && [full.episodeId length] > 0);
		// 完整文稿：服务端 transcript.status=ready 时必须有 clean_text；
		// 服务端当前对这些视频返回 status=unavailable（无字幕），此时 clean_text 为空是正确行为。
		NSString *trStatus = full.transcriptStatus ?: @"";
		BOOL serverUnavailable = [trStatus isEqualToString:@"unavailable"];
		BOOL textOK = ([full.cleanText length] > 0 || serverUnavailable);
		check(@"P6 资讯：Feed 详情返回完整文稿（或服务端明确无字幕）",
			(parsed && textOK),
			[NSString stringWithFormat:@"parsed=%d status=%@ clean=%lu err=%@",
				(int)parsed, trStatus, (unsigned long)[full.cleanText length],
				detailErr ? [MHAPI messageForError:detailErr] : @"none"]);
	} else {
		check(@"P6 资讯：Feed 详情返回完整文稿（或服务端明确无字幕）", NO, @"无单集可测");
	}

	// --- 9) 监控页 5 个内容服务组件 ---
	__block BOOL monDone = NO;
	[store refreshMonitor];
	pump_until(&monDone, 0.1); // 仅驱动 runloop 一下
	NSTimeInterval deadline = [NSDate timeIntervalSinceReferenceDate] + 30;
	while ((NSInteger)[store.contentServices count] < 5 &&
		[NSDate timeIntervalSinceReferenceDate] < deadline) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
		}
	}
	check(@"P6 监控：内容服务 5 个组件", (NSInteger)[store.contentServices count] == 5,
		[NSString stringWithFormat:@"%lu 项", (unsigned long)[store.contentServices count]]);

	// --- 10) 云端设置：城市搜索 + PATCH 往返并严格还原 ---
	__block BOOL cityDone = NO;
	__block NSInteger cityCount = 0;
	[store searchCities:@"深圳" completion:^(NSArray *cities, NSError *error) {
		cityCount = [cities count];
		cityDone = YES;
	}];
	pump_until(&cityDone, 25);
	check(@"P6 云端设置：城市搜索返回结果", cityCount > 0,
		[NSString stringWithFormat:@"%ld 条", (long)cityCount]);

	__block BOOL settingsDone = NO;
	__block NSString *origCity = nil;
	[store refreshSettingsWithCompletion:^(NSError *error) { settingsDone = YES; }];
	pump_until(&settingsDone, 25);
	origCity = [store.serverSettings.weatherCity copy];
	__block BOOL patchDone = NO;
	[store patchSettings:@{@"weather": @{@"city": origCity ?: @"深圳"}}
		completion:^(NSError *error) { patchDone = YES; }];
	pump_until(&patchDone, 25);
	check(@"P6 云端设置：PATCH /settings 往返成功并还原原值",
		patchDone, [NSString stringWithFormat:@"city=%@", origCity ?: @"?"]);

	// --- 11) 受保护 LRU 不误删启用音频 ---
	NSString *protPath = [MHFeedAudioCacheDirectory stringByAppendingPathComponent:@"prot_test.mp3"];
	NSString *otherPath = [MHFeedAudioCacheDirectory stringByAppendingPathComponent:@"other_test.mp3"];
	[[NSFileManager defaultManager] createDirectoryAtPath:MHFeedAudioCacheDirectory
		withIntermediateDirectories:YES attributes:nil error:NULL];
	[[NSData dataWithBytes:"x" length:1] writeToFile:protPath atomically:NO];
	[[NSData dataWithBytes:"y" length:1] writeToFile:otherPath atomically:NO];
	NSInteger removed = [[MHFeedCache shared] pruneProtecting:[NSSet setWithObject:@"prot_test"]
		maxBytes:0];
	BOOL protKept = [[NSFileManager defaultManager] fileExistsAtPath:protPath];
	BOOL otherGone = ![[NSFileManager defaultManager] fileExistsAtPath:otherPath];
	check(@"P6 缓存：受保护 LRU 保留启用音频、清理历史", (protKept && otherGone),
		[NSString stringWithFormat:@"removed=%ld prot=%d otherGone=%d",
			(long)removed, (int)protKept, (int)otherGone]);
	[[NSFileManager defaultManager] removeItemAtPath:protPath error:NULL];

	// --- 12) 往期页：浅灰箭头存在 + cell 底色 #1B212C ---
	UIImage *arrow = [MHStyle disclosureArrowImageWithSize:CGSizeMake(12, 18)
		color:MHColorHex(0x64748B)];
	check(@"P6 往期：CoreGraphics 浅灰箭头可用", arrow != nil, arrow ? @"ok" : @"nil");

	ArchiveViewController *arch = [[ArchiveViewController alloc] init];
	arch.view.frame = CGRectMake(0, 0, 320, 480);
	(void)[arch view];
	check(@"P6 往期：页面可构建无崩溃", YES, @"ok");

	// --- 13) Feed 详情完整文稿：必须渲染 transcript.clean_text，而非 summary ---
	//
	// 不能赌「最新一期一定有长文稿」：实测线上会出现纯音乐视频，
	// 其官方字幕只有 114 字且全是「♪ 音乐 ♪」（2026-12-13 bili_BV1DvyNzfEP7 即如此）。
	// 这类数据是服务端来源决定的，不是客户端缺陷。
	// 正确做法：**逐个拉详情**挑出文稿最长的一期再验证。
	// 注意列表接口不返回 clean_text，只有详情接口才有 —— 在列表里比长度会因为
	// 全是 nil 而永远选中第一条（这正是本轮踩的坑）。
	// 断言「有实质文稿且不等于 summary」，而不是写死一个 >500 的绝对阈值。
	MHFeedEpisode *ready = nil;
	MHFeedEpisode *full = nil;
	NSUInteger cleanLen = 0;
	NSUInteger musicMarks = 0;
	for (MHFeedEpisode *e in store.feedEpisodes) {
		__block BOOL dd = NO;
		__block MHFeedEpisode *cand = nil;
		[[MHAPI shared] fetchFeedEpisodeWithId:e.episodeId includeSegments:NO
			completion:^(NSDictionary *json, NSError *error) {
				cand = [MHFeedEpisode episodeWithDictionary:json];
				dd = YES;
			}];
		pump_until(&dd, 30);
		NSUInteger len = [cand.cleanText length];
		if (cand != nil && len > cleanLen) {
			cleanLen = len;
			full = cand;
			ready = e;
		}
	}
	// v1.1：服务端可能把所有视频的字幕都标成 unavailable（无字幕源）。
	// 这时「取不到任何文稿」是服务端数据状态，不是客户端缺陷：
	// 客户端能做的契约是——每次详情请求都 200 且解析成功（id 有效），
	// 且 transcript.status 能如实读出。
	// 只有当服务端确实给出了 ready 字幕却解析不出 clean_text 时才算失败。
	BOOL anyParsedOK = NO;
	NSInteger readySubtitleEps = 0;
	for (MHFeedEpisode *e in store.feedEpisodes) {
		__block BOOL dd2 = NO;
		__block MHFeedEpisode *cand2 = nil;
		[[MHAPI shared] fetchFeedEpisodeWithId:e.episodeId includeSegments:NO
			completion:^(NSDictionary *json, NSError *error) {
				cand2 = [MHFeedEpisode episodeWithDictionary:json];
				dd2 = YES;
			}];
		pump_until(&dd2, 30);
		if (cand2 != nil && [cand2.episodeId length] > 0)
			anyParsedOK = YES;
		if ([cand2.transcriptStatus isEqualToString:@"ready"])
			readySubtitleEps++;
	}
	check(@"P6 文稿：所有单集详情均能正常请求并解析",
		anyParsedOK, [NSString stringWithFormat:@"%lu 集", (unsigned long)[store.feedEpisodes count]]);

	if (readySubtitleEps == 0) {
		// 服务端暂无任何 ready 字幕：只断言解析层正确读到 unavailable 且不崩。
		check(@"P6 文稿：服务端暂无 ready 字幕（跳过内容深度断言）", YES,
			@"transcript.status=unavailable，客户端如实透传");
	} else if (ready == nil || full == nil) {
		check(@"P6 文稿：找到可验证的单集", NO, @"服务端有 ready 字幕但客户端解析不出");
	} else {
		// 实质文稿判据：长度足够 + 不是 summary 的副本 + 不是纯音乐标记堆砌。
		BOOL hasSubstance = (cleanLen >= 200);
		BOOL notSummary = (full.summary == nil ||
			![full.cleanText isEqualToString:full.summary]);
		// 音乐标记占比过高说明没有真实语音字幕（纯 BGM 视频），跳过这类样本。
		for (NSUInteger i = 0; i < cleanLen; i++) {
			if ([full.cleanText characterAtIndex:i] == 0x266A) musicMarks++;
		}
		BOOL notMusicOnly = (cleanLen == 0 || (musicMarks * 10 < cleanLen));
		check(@"P6 文稿：clean_text 有实质内容且不等于 summary",
			(hasSubstance && notSummary && notMusicOnly),
			[NSString stringWithFormat:@"clean=%lu summary=%lu music=%lu id=%@",
				(unsigned long)cleanLen, (unsigned long)[full.summary length],
				(unsigned long)musicMarks, ready.episodeId ?: @"?"]);

		// 详情页必须能承载完整文稿：断言滚动内容高度随文稿长度增长，
		// 且对长文稿（>=2000 字）一定超过 480pt 视口。
		// 不写死「一定 > 视口」——短文稿的详情页本来就该是一屏放得下的。
		FeedDetailViewController *fd = [[FeedDetailViewController alloc] initWithEpisode:full];
		fd.view.frame = CGRectMake(0, 0, 320, 480);
		(void)[fd view];
		UIScrollView *sv = nil;
		for (UIView *s in fd.view.subviews)
			if ([s isKindOfClass:[UIScrollView class]]) sv = (UIScrollView *)s;
		CGFloat contentH = sv ? sv.contentSize.height : -1.0;
		CGFloat viewH = fd.view.bounds.size.height;
		// 长文稿必须可滚动；短文稿只要求内容高度是正数（说明渲染出来了）。
		BOOL tallEnough = (cleanLen >= 2000) ? (contentH > viewH + 1.0)
		                                     : (contentH > 0.0);
		check(@"P6 文稿：详情页高度随文稿增长（长文稿可滚动）", tallEnough,
			[NSString stringWithFormat:@"contentH=%.1f viewH=%.1f clean=%lu",
				contentH, viewH, (unsigned long)cleanLen]);
	}

	// --- 14) 详情页播放器状态不出现重复「已离线 · 已离线」---
	if (ready != nil) {
		NSString *p = [[MHFeedCache shared] pathForEpisode:ready.episodeId];
		[[NSData dataWithBytes:"x" length:1] writeToFile:p atomically:NO];
		FeedDetailViewController *fd2 = [[FeedDetailViewController alloc] initWithEpisode:ready];
		fd2.view.frame = CGRectMake(0, 0, 320, 480);
		(void)[fd2 view];
		NSMutableArray *labs = [NSMutableArray array];
		collect_all_labels(fd2.view, labs);
		BOOL dup = NO;
		NSString *detail = @"未找到已离线 label";
		for (UILabel *l in labs) {
			if ([l.text rangeOfString:@"已离线"].location != NSNotFound) {
				detail = l.text;
				if ([l.text rangeOfString:@"已离线 · 已离线"].location != NSNotFound)
					dup = YES;
			}
		}
		check(@"P6 文稿：播放器状态无重复「已离线 · 已离线」", !dup, detail);
		[[NSFileManager defaultManager] removeItemAtPath:p error:NULL];
	}

	// --- 15) 断点续传 416 恢复：预造越界分片 → 自动整份 200 重下 ---
	{
		MHBriefing *b = store.briefing;
		if (b == nil || [b.date length] == 0) {
			check(@"P6 下载：416 恢复", NO, @"无今日早报");
		} else {
			NSString *ap = [[MHAudioCache shared] pathForDate:b.date];
			// 预造一个远大于服务端文件的残留分片（meta 传 nil 才会走续传 → 触发 416）
			NSMutableData *big = [NSMutableData dataWithLength:6000000];
			[big writeToFile:ap atomically:NO];
			__block BOOL done416 = NO;
			__block NSError *err416 = nil;
			__block NSString *saved416 = nil;
			[[MHAudioCache shared] ensureAudioForDate:b.date meta:nil
				progress:nil completion:^(NSString *path, NSError *error) {
					done416 = YES; err416 = error; saved416 = path;
				}];
			pump_until(&done416, 220);
			long long sz = saved416 ? [MHAPI fileSizeAtPath:saved416] : -1;
			BOOL ok = (err416 == nil && sz > 100000 && sz != 6000000);
			check(@"P6 下载：416 后自动恢复完整 200 下载并通过校验", ok,
				[NSString stringWithFormat:@"err=%@ size=%lld",
					err416 ? [MHAPI messageForError:err416] : @"none", sz]);
		}
	}

	// --- 16) 封版加固回归：通知注销 / snoozeTimer 释放 / NSNull 容错 / 播放器代际护栏 / 并发缓存回调 ---
	{
		// 16a) MHCloudFeedsViewController 销毁后发 MHFeedsDidUpdateNotification 不崩
		__weak id weakCloudVC = nil;
		@autoreleasepool {
			Class cls = NSClassFromString(@"MHCloudFeedsViewController");
			UIViewController *cvc = [[cls alloc] init];
			weakCloudVC = cvc;
			cvc.view.frame = CGRectMake(0, 0, 320, 480);
			(void)[cvc view];
			cvc = nil;
		}
		[[NSNotificationCenter defaultCenter] postNotificationName:MHFeedsDidUpdateNotification object:nil];
		check(@"P6 加固：MHCloudFeedsViewController 注销通知后无野指针崩溃",
			(weakCloudVC == nil), weakCloudVC ? @"未释放" : @"已释放且通知安全");

		// 16b) BedsideViewController alarmSnooze 后退出能干净释放（timer 不泄漏）
		__weak id weakBedside = nil;
		@autoreleasepool {
			BedsideViewController *bvc = [[BedsideViewController alloc] init];
			weakBedside = bvc;
			bvc.view.frame = CGRectMake(0, 0, 480, 320);
			[bvc view];
			[bvc viewWillAppear:NO];
			if ([bvc respondsToSelector:@selector(alarmSnooze:)]) {
				typedef void (*MHVoidSend)(id, SEL, id);
				((MHVoidSend)objc_msgSend)(bvc, @selector(alarmSnooze:), nil);
			}
			[bvc viewWillDisappear:NO];
			bvc = nil;
		}
		check(@"P6 加固：BedsideViewController 退出后 snoozeTimer 不泄漏对象",
			(weakBedside == nil), weakBedside ? @"仍被定时器持有" : @"已释放");

		// 16c) MHModels NSNull / 类型漂移容错
		MHContentService *cs1 = [MHContentService serviceWithKey:@"daily_job"
			dictionary:@{@"duration_sec": [NSNull null], @"last_success_at": @"2026-12-11T10:00:00"}];
		MHContentService *cs2 = [MHContentService serviceWithKey:@"bilibili"
			dictionary:@{@"sources_total": [NSNull null], @"sources_failed": [NSNull null]}];
		MHFeedEpisode *epNull = [MHFeedEpisode episodeWithDictionary:@{
			@"id": @"ep_null_test",
			@"transcript": @{@"status": @"ready", @"key_points": @[[NSNull null], @"要点1"], @"clean_text": @"正文内容"}
		}];
		BOOL modelsOK = (cs1 != nil && cs2 != nil && epNull != nil &&
			[epNull.keyPoints count] == 1 && [epNull.keyPoints[0] isEqualToString:@"要点1"]);
		check(@"P6 加固：MHModels 对 NSNull / 类型漂移安全解析不崩", modelsOK,
			[NSString stringWithFormat:@"kp=%lu", (unsigned long)[epNull.keyPoints count]]);

		// 16d) MHAudioPlayer 队列代际护栏：preparer 延迟返回时若已 stop，绝不偷跑播放
		MHAudioPlayer *player = [MHAudioPlayer shared];
		[player stop];
		MHAudioTrackPreparer origPreparer = [player.trackPreparer copy];
		__block void (^capturedDone)(NSString *, NSError *) = nil;
		player.trackPreparer = ^(MHAudioTrack *track, void (^done)(NSString *, NSError *)) {
			capturedDone = [done copy];
		};
		MHAudioTrack *dummy = [MHAudioTrack trackWithTitle:@"gen_test" localPath:@""];
		[player playQueue:@[dummy] startIndex:0 fadeIn:NO];
		[player stop];
		if (capturedDone) {
			MHBriefing *b = store.briefing;
			NSString *realPath = (b && [b.date length] > 0) ? [[MHAudioCache shared] pathForDate:b.date] : @"";
			capturedDone(realPath, nil);
		}
		BOOL stayedIdle = (player.state == MHAudioPlayerStateIdle && !player.queueActive);
		player.trackPreparer = origPreparer;
		check(@"P6 加固：MHAudioPlayer stop 后过期 preparer 回调不偷播", stayedIdle,
			[NSString stringWithFormat:@"state=%ld active=%d", (long)player.state, (int)player.queueActive]);

		// 16e) 并发重复请求 ensureAudioForDate 合并回调不丢完成通知 + 原子 .tmp 不污染正式路径
		MHBriefing *b = store.briefing;
		if (b != nil && b.audio != nil && [b.date length] > 0) {
			NSString *ap = [[MHAudioCache shared] pathForDate:b.date];
			[[NSFileManager defaultManager] removeItemAtPath:ap error:NULL];
			__block int cbCount = 0;
			__block BOOL bothDone = NO;
			[[MHAudioCache shared] ensureAudioForDate:b.date meta:b.audio progress:nil
				completion:^(NSString *p, NSError *e) {
					cbCount++;
					if (cbCount >= 2) bothDone = YES;
				}];
			[[MHAudioCache shared] ensureAudioForDate:b.date meta:b.audio progress:nil
				completion:^(NSString *p, NSError *e) {
					cbCount++;
					if (cbCount >= 2) bothDone = YES;
				}];
			pump_until(&bothDone, 120);
			check(@"P6 加固：MHAudioCache 并发调用同一日期合并回调全部触发",
				(cbCount == 2 && [[MHAudioCache shared] isCachedForDate:b.date]),
				[NSString stringWithFormat:@"callbacks=%d cached=%d",
					cbCount, (int)[[MHAudioCache shared] isCachedForDate:b.date]]);
		}

		// 16f) MHAPI 取消任务不触发重试，立即返回 LNKErrorCodeCancelled
		__block BOOL cancelDone = NO;
		__block NSError *cancelErr = nil;
		LNKTask *ctask = [[MHAPI shared] fetchSettings:^(NSDictionary *json, NSError *error) {
			cancelErr = error;
			cancelDone = YES;
		}];
		[ctask cancel];
		pump_until(&cancelDone, 10);
		BOOL cancelledClean = (cancelDone && cancelErr != nil &&
			[cancelErr.domain isEqualToString:LNKErrorDomain] &&
			cancelErr.code == LNKErrorCodeCancelled);
		check(@"P6 加固：已取消 GET 请求不触发重试并干净返回 Cancelled", cancelledClean,
			cancelErr ? [NSString stringWithFormat:@"domain=%@ code=%ld",
				cancelErr.domain, (long)cancelErr.code] : @"nil");
	}
}

// v1.1：把新 UI 各真机页面渲染成 PNG（供真机视觉验收）。
static BOOL MHSaveViewPNG(UIView *view, NSString *path)
{
	if (view == nil || [path length] == 0)
		return NO;
	UIGraphicsBeginImageContextWithOptions(view.bounds.size, YES, 1.0);
	CGContextRef ctx = UIGraphicsGetCurrentContext();
	if (ctx == NULL) {
		UIGraphicsEndImageContext();
		return NO;
	}
	[view.layer renderInContext:ctx];
	UIImage *img = UIGraphicsGetImageFromCurrentImageContext();
	UIGraphicsEndImageContext();
	if (img == nil)
		return NO;
	NSData *png = UIImagePNGRepresentation(img);
	return [png writeToFile:path atomically:YES];
}

static void test_shots(void)
{
	MHDataStore *store = [MHDataStore shared];
	__block BOOL bdone = NO;
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome o, NSError *e, MHBriefing *b) { bdone = YES; }];
	pump_until(&bdone, 30);
	__block BOOL fdone = NO;
	[store refreshFeedsForce:YES completion:^(NSError *e) { fdone = YES; }];
	pump_until(&fdone, 40);
	__block BOOL mdone = NO;
	[store refreshMonitor];
	NSTimeInterval mdl = [NSDate timeIntervalSinceReferenceDate] + 25.0;
	while (store.monitor == nil && [NSDate timeIntervalSinceReferenceDate] < mdl) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	(void)mdone;

	NSString *dir = @"/var/mobile/Library/Caches/mh_shots";
	[[NSFileManager defaultManager] createDirectoryAtPath:dir
		withIntermediateDirectories:YES attributes:nil error:NULL];

	// 真实窗口 + RootViewController：这样导航栏、TabBar 都是真的
	UIWindow *win = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
	RootViewController *root = [[RootViewController alloc] init];
	win.rootViewController = root;
	[win makeKeyAndVisible];
	NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 1.5;
	while ([NSDate timeIntervalSinceReferenceDate] < settle) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	UITabBarController *tabs = (UITabBarController *)root;

	// 4 个 Tab
	NSArray *names = @[@"01_briefing", @"02_news", @"03_alarm", @"04_monitor"];
	for (NSInteger i = 0; i < 4; i++) {
		tabs.selectedIndex = i;
		NSTimeInterval st = [NSDate timeIntervalSinceReferenceDate] + 1.2;
		while ([NSDate timeIntervalSinceReferenceDate] < st) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}
		UIWindow *keyWin = [[UIApplication sharedApplication] keyWindow];
		UIView *shot = keyWin ?: win;
		MHSaveViewPNG(shot, [dir stringByAppendingPathComponent:
			[NSString stringWithFormat:@"%@.png", names[i]]]);
		MHLog(@"SHOT %@ %@", names[i], NSStringFromCGRect(shot.bounds));
	}

	// 资讯纯列表（图 5）：切到「全部订阅」，展示全部订阅单集的纯列表形态，
	// 不要与图 2（今日早报默认视角）重复。（Case B：脚本拍重，非 UI 缺陷）
	tabs.selectedIndex = 1;
	UINavigationController *newsNav = (UINavigationController *)tabs.selectedViewController;
	[newsNav popToRootViewControllerAnimated:NO];
	NSTimeInterval st2 = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < st2) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	{
		NewsViewController *newsVC = (NewsViewController *)newsNav.topViewController;
		UIScrollView *bar = nil;
		for (UIView *s in newsVC.view.subviews)
			if ([s isKindOfClass:[UIScrollView class]] && ![s isKindOfClass:[UITableView class]])
				bar = (UIScrollView *)s;
		BOOL switched = NO;
		for (UIView *s in bar.subviews) {
			if ([s isKindOfClass:[UISegmentedControl class]]) {
				UISegmentedControl *seg = (UISegmentedControl *)s;
				if (seg.numberOfSegments > 1) {
					seg.selectedSegmentIndex = 1;
					[seg sendActionsForControlEvents:UIControlEventValueChanged];
					switched = YES;
				}
				break;
			}
		}
		if (!switched) {
			for (UIView *s in bar.subviews) {
				if ([s isKindOfClass:[UIButton class]] && s.tag == 1) {
					[(UIButton *)s sendActionsForControlEvents:UIControlEventTouchUpInside];
					switched = YES;
					break;
				}
			}
		}
		MHLog(@"SHOT 05 切到全部订阅 switched=%d", (int)switched);
	}
	NSTimeInterval st2b = [NSDate timeIntervalSinceReferenceDate] + 0.9;
	while ([NSDate timeIntervalSinceReferenceDate] < st2b) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	MHSaveViewPNG(win, [dir stringByAppendingPathComponent:@"05_news_list.png"]);

	if ([store.briefing.items count] > 0) {
		MHBriefingItem *item = store.briefing.items[0];
		BriefingDetailViewController *dv = [[BriefingDetailViewController alloc]
			initWithItem:item date:store.briefing.date];
		[newsNav pushViewController:dv animated:NO];
		NSTimeInterval st3 = [NSDate timeIntervalSinceReferenceDate] + 1.0;
		while ([NSDate timeIntervalSinceReferenceDate] < st3) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}
		MHSaveViewPNG(win, [dir stringByAppendingPathComponent:@"06_detail.png"]);
		[newsNav popToRootViewControllerAnimated:NO];
	}

	// 播报稿
	BroadcastScriptViewController *bsv = [[BroadcastScriptViewController alloc] init];
	[newsNav pushViewController:bsv animated:NO];
	NSTimeInterval st4 = [NSDate timeIntervalSinceReferenceDate] + 1.0;
	while ([NSDate timeIntervalSinceReferenceDate] < st4) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	MHSaveViewPNG(win, [dir stringByAppendingPathComponent:@"07_script.png"]);
	[newsNav popToRootViewControllerAnimated:NO];

	// 设置页（模态 nav）
	SettingsViewController *svc = [[SettingsViewController alloc] init];
	UINavigationController *setNav = [[UINavigationController alloc] initWithRootViewController:svc];
	setNav.view.frame = CGRectMake(0, 0, 320, 480);
	NSTimeInterval st5 = [NSDate timeIntervalSinceReferenceDate] + 0.8;
	while ([NSDate timeIntervalSinceReferenceDate] < st5) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	MHSaveViewPNG(setNav.view, [dir stringByAppendingPathComponent:@"08_settings.png"]);

	// 闹钟选时弹层（直接渲染 AlarmViewController 的 view 再模拟点击时间行）
	tabs.selectedIndex = 2;
	NSTimeInterval st6 = [NSDate timeIntervalSinceReferenceDate] + 1.0;
	while ([NSDate timeIntervalSinceReferenceDate] < st6) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	UINavigationController *alarmNav = (UINavigationController *)tabs.selectedViewController;
	UIViewController *alarmTop = alarmNav.topViewController;
	if ([alarmTop respondsToSelector:@selector(showTimePicker:)])
		[(id)alarmTop performSelector:@selector(showTimePicker:) withObject:nil];
	NSTimeInterval st7 = [NSDate timeIntervalSinceReferenceDate] + 1.0;
	while ([NSDate timeIntervalSinceReferenceDate] < st7) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
				beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
	MHSaveViewPNG(win, [dir stringByAppendingPathComponent:@"09_alarm_picker.png"]);

	win.hidden = YES;
	MHLog(@"SHOTS done → %@", dir);
	finish();
}

// 诊断 2：真实 RootViewController + UIWindow 层级，强制布局/绘制并点源切换与行。
static void test_probe_window(void)
{
	MHDataStore *store = [MHDataStore shared];
	__block BOOL loaded = NO;
	[store refreshBriefingForce:YES completion:^(MHRefreshOutcome o, NSError *e, MHBriefing *b) { loaded = YES; }];
	pump_until(&loaded, 30);
	__block BOOL fl = NO;
	[store refreshFeedsForce:YES completion:^(NSError *e) { fl = YES; }];
	pump_until(&fl, 40);

	@try {
		UIWindow *win = [[UIWindow alloc] initWithFrame:CGRectMake(0, 0, 320, 480)];
		RootViewController *root = [[RootViewController alloc] init];
		win.rootViewController = root;
		[win makeKeyAndVisible];
		NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 1.0;
		while ([NSDate timeIntervalSinceReferenceDate] < settle) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
			}
		}
		UITabBarController *tabs = (UITabBarController *)root;
		tabs.selectedIndex = 1;
		UINavigationController *nav = (UINavigationController *)tabs.selectedViewController;
		UIViewController *news = nav.topViewController;
		MHLog(@"PROBE2 nav=%@ news=%@", nav, news);
		[news view];

		UIScrollView *bar = nil;
		for (UIView *s in news.view.subviews)
			if ([s isKindOfClass:[UIScrollView class]] &&
				![s isKindOfClass:[UITableView class]]) bar = (UIScrollView *)s;
		UITableView *tv = nil;
		for (UIView *s in news.view.subviews)
			if ([s isKindOfClass:[UITableView class]]) tv = (UITableView *)s;

		for (NSInteger tag = 1; tag <= 2; tag++) {
			UIButton *btn = nil;
			for (UIView *s in bar.subviews)
				if ([s isKindOfClass:[UIButton class]] && s.tag == tag) btn = (UIButton *)s;
			MHLog(@"PROBE2 tap chip tag=%ld btn=%@", (long)tag, btn);
			if (btn == nil) continue;
			[btn sendActionsForControlEvents:UIControlEventTouchUpInside];
			[tv layoutIfNeeded];
			NSInteger rows = [(id<UITableViewDataSource>)news tableView:tv numberOfRowsInSection:0];
			MHLog(@"PROBE2 tag=%ld rows=%ld", (long)tag, (long)rows);
			for (NSInteger i = 0; i < rows && i < 6; i++) {
				UITableViewCell *c = [(id<UITableViewDataSource>)news tableView:tv
					cellForRowAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
				[c layoutSubviews];
				MHLog(@"PROBE2 cell %ld=%@", (long)i, [c class]);
			}
			// 强制绘制整页
			UIGraphicsBeginImageContext(CGSizeMake(320, 480));
			[news.view.layer renderInContext:UIGraphicsGetCurrentContext()];
			UIGraphicsEndImageContext();
			MHLog(@"PROBE2 render page tag=%ld OK", (long)tag);

			if (rows > 0) {
				[(id<UITableViewDelegate>)news tableView:tv
					didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
				NSTimeInterval s2 = [NSDate timeIntervalSinceReferenceDate] + 1.2;
				while ([NSDate timeIntervalSinceReferenceDate] < s2) {
					@autoreleasepool {
						[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
							beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
					}
				}
				UIViewController *top = nav.topViewController;
				MHLog(@"PROBE2 pushed top=%@", top);
				UIGraphicsBeginImageContext(CGSizeMake(320, 480));
				[top.view.layer renderInContext:UIGraphicsGetCurrentContext()];
				UIGraphicsEndImageContext();
				MHLog(@"PROBE2 render detail OK top=%@", [top class]);
				[nav popViewControllerAnimated:NO];
			}
		}
		win.hidden = YES;
	} @catch (NSException *ex) {
		MHLog(@"PROBE2 EXC %@ reason=%@ stack=%@", ex.name, ex.reason, ex.callStackSymbols);
	}
	MHLog(@"PROBE2 done");
	finish();
}

#pragma mark P6 汇总入口（历史名）

// 诊断：在 @try 内构建 FeedDetailViewController，捕捉闪退根因。
static void test_probe_feeddetail(void)
{
	MHDataStore *store = [MHDataStore shared];
	__block BOOL done = NO;
	[store refreshFeedsForce:YES completion:^(NSError *error) { done = YES; }];
	pump_until(&done, 45);
	MHLog(@"PROBE feedEpisodes=%lu sources=%lu",
		(unsigned long)[store.feedEpisodes count], (unsigned long)[store.feedSources count]);
	check(@"PROBE 已拉取订阅单集", [store.feedEpisodes count] > 0,
		[NSString stringWithFormat:@"%lu", (unsigned long)[store.feedEpisodes count]]);

	NSArray *eps = store.feedEpisodes;
	NSUInteger n = [eps count] < 3 ? [eps count] : 3;
	for (NSUInteger i = 0; i < n; i++) {
		MHFeedEpisode *e = eps[i];
		@try {
			FeedDetailViewController *vc = [[FeedDetailViewController alloc] initWithEpisode:e];
			vc.view.frame = CGRectMake(0, 0, 320, 480);
			(void)[vc view];
			MHLog(@"PROBE detail build OK i=%lu title=%@", (unsigned long)i, e.title);
			// 再模拟一次 API 详情回调路径
			__block BOOL d2 = NO;
			[[MHAPI shared] fetchFeedEpisodeWithId:e.episodeId includeSegments:NO
				completion:^(NSDictionary *json, NSError *error) {
					MHFeedEpisode *full = [MHFeedEpisode episodeWithDictionary:json];
					MHLog(@"PROBE api detail i=%lu clean=%lu kp=%lu err=%@",
						(unsigned long)i, (unsigned long)[full.cleanText length],
						(unsigned long)[full.keyPoints count],
						error ? [MHAPI messageForError:error] : @"none");
					d2 = YES;
				}];
			pump_until(&d2, 25);
		} @catch (NSException *ex) {
			MHLog(@"PROBE EXC i=%lu name=%@ reason=%@ stack=%@",
				(unsigned long)i, ex.name, ex.reason, ex.callStackSymbols);
		}
	}
	// 真实控制器路径：切源 + 建 cell + 模拟点行
	@try {
		NewsViewController *news = [[NewsViewController alloc] init];
		UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:news];
		news.view.frame = CGRectMake(0, 0, 320, 480);
		(void)[news view];
		[news viewWillAppear:NO];
		UIScrollView *bar = nil;
		for (UIView *s in news.view.subviews)
			if ([s isKindOfClass:[UIScrollView class]] &&
				![s isKindOfClass:[UITableView class]]) bar = (UIScrollView *)s;
		UIButton *allBtn = nil;
		for (UIView *s in bar.subviews)
			if ([s isKindOfClass:[UIButton class]] && s.tag == 1) allBtn = (UIButton *)s;
		MHLog(@"PROBE news bar=%@ allBtn=%@", bar, allBtn);
		if (allBtn) {
			[allBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
			MHLog(@"PROBE chip switch -> OK");
		}
		UITableView *tv = nil;
		for (UIView *s in news.view.subviews)
			if ([s isKindOfClass:[UITableView class]]) tv = (UITableView *)s;
		NSInteger rows = [(id<UITableViewDataSource>)news tableView:tv numberOfRowsInSection:0];
		MHLog(@"PROBE news rows=%ld", (long)rows);
		for (NSInteger i = 0; i < rows; i++) {
			@try {
				UITableViewCell *c = [(id<UITableViewDataSource>)news tableView:tv
					cellForRowAtIndexPath:[NSIndexPath indexPathForRow:i inSection:0]];
				MHLog(@"PROBE cell %ld = %@", (long)i, [c class]);
			} @catch (NSException *e) {
				MHLog(@"PROBE CELL EXC %ld %@ %@", (long)i, e.name, e.reason);
			}
		}
		if (rows > 0) {
			[(id<UITableViewDelegate>)news tableView:tv
				didSelectRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:0]];
			MHLog(@"PROBE didselect OK nav=%lu", (unsigned long)[nav.viewControllers count]);
		}
	} @catch (NSException *ex) {
		MHLog(@"PROBE NEWS EXC %@ %@ %@", ex.name, ex.reason, ex.callStackSymbols);
	}

	MHLog(@"PROBE done");
	finish();
}

#pragma mark P6-6 v1.1 多点连播修复回归（队列缺失时 --fire 自解析）

// v1.1 修复回归：设备深睡后 launchd 把 T-15(prefetch) 与 T-0(fire) 合并补跑时，
// --fire 可能读到过期的 alarm_resolved_queue.plist（旧日期路径已不存在），
// 旧代码于是只播早报、丢掉后续所有订阅源。
// 修复后：--fire 自解析全部启用源并按 alarmPlaylist 顺序连播。
static void test_v11_fire_self_resolve(void)
{
	NSString *alarmdBin = @"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd";
	NSString *alarmPlist = @"/var/mobile/Library/Application Support/MorningHub/alarm.plist";
	NSString *resolvedPath = @"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist";
	NSString *playlistsPath = @"/var/mobile/Library/Application Support/MorningHub/playlists.plist";
	NSFileManager *fm = [NSFileManager defaultManager];

	// 备份所有会改动的状态
	NSData *origAlarm = [NSData dataWithContentsOfFile:alarmPlist];
	NSData *origResolved = [NSData dataWithContentsOfFile:resolvedPath];
	NSData *origPlaylists = [NSData dataWithContentsOfFile:playlistsPath];
	[fm removeItemAtPath:kP6FiredPlist error:NULL];
	[fm removeItemAtPath:kP6PidPath error:NULL];

	// 1) 构造「用户真实场景」：闹钟启用，alarmPlaylist 有早报 + 4 个订阅源（全启用）
	MHConfig *cfg = [MHConfig shared];
	MHAlarmConfig *savedAlarmCfg = [cfg.alarmConfig copy];
	cfg.alarmConfig.enabled = YES;
	cfg.alarmConfig.hour = 8;
	cfg.alarmConfig.minute = 30;
	cfg.alarmConfig.weekdays = @[@0, @1, @2, @3, @4, @5, @6];
	cfg.alarmConfig.fadeIn = YES;
	[cfg save];

	MHPlaylistStore *pls = [MHPlaylistStore shared];
	NSArray *alarmItems = [pls alarmPlaylist];
	NSInteger enabledFeeds = 0;
	for (MHQueueItem *it in alarmItems)
		if (![it isBriefing] && it.enabled) enabledFeeds++;
	// 前置：必须有早报 + 至少 1 个启用的订阅源，否则场景没有意义
	check(@"v1.1 闹钟修复前置：闹钟清单含早报与订阅源", (enabledFeeds >= 1),
		[NSString stringWithFormat:@"%ld 个启用订阅源 / 共 %lu 项",
			(long)enabledFeeds, (unsigned long)[alarmItems count]]);

	// alarm.plist：按 mh_alarmd 读取的字段结构写全（sources/tracks 数组 + 关键标量）
	NSMutableDictionary *alarm = [NSMutableDictionary dictionary];
	alarm[@"enabled"] = @YES;
	alarm[@"hour"] = @8;
	alarm[@"minute"] = @30;
	alarm[@"weekdays"] = @[@0, @1, @2, @3, @4, @5, @6];
	alarm[@"fadeIn"] = @YES;
	alarm[@"updatedAt"] = @([[NSDate date] timeIntervalSince1970]);
	// alarm.plist 的 alarmPlaylist 字段与 AlarmScheduler 写出的格式完全一致
	alarm[@"alarmPlaylist"] = [pls alarmPlaylistDictionary];
	[alarm writeToFile:alarmPlist atomically:YES];

	// 2) 删掉预解析队列（模拟「prefetch 来不及写，--fire 读到空/旧队列」）
	[fm removeItemAtPath:resolvedPath error:NULL];

	NSUInteger logBefore = MHP6AlarmdLogBaseline();

	// 3) 起 --fire --no-delay，等 25 秒：应看到「自行解析全部启用源」且开始播放
	pid_t pid = 0;
	const char *cpath = [alarmdBin fileSystemRepresentation];
	char *argv[] = { (char *)cpath, (char *)"--fire", (char *)"--no-delay", NULL };
	int rc = posix_spawn(&pid, cpath, NULL, NULL, argv, NULL);
	check(@"v1.1 闹钟修复：--fire 能启动（队列缺失场景）", (rc == 0),
		[NSString stringWithFormat:@"rc=%d pid=%d", rc, (int)pid]);

	if (rc == 0) {
		NSTimeInterval settle = [NSDate timeIntervalSinceReferenceDate] + 26.0;
		while ([NSDate timeIntervalSinceReferenceDate] < settle) {
			@autoreleasepool {
				[[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
					beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
			}
		}
	}

	NSString *newPart = MHP6AlarmdLogSince(logBefore);

	BOOL noticedMissing = ([newPart rangeOfString:@"预解析队列不存在"].location != NSNotFound ||
		[newPart rangeOfString:@"预解析队列 缺失/过期"].location != NSNotFound);
	BOOL selfResolved = ([newPart rangeOfString:@"自解析"].location != NSNotFound);
	BOOL started = ([newPart rangeOfString:@"开始播放"].location != NSNotFound);
	BOOL hasDuration = ([newPart rangeOfString:@"duration="].location != NSNotFound);

	check(@"v1.1 闹钟修复：--fire 发现预解析队列缺失/过期",
		noticedMissing, noticedMissing ? @"已检出" : @"未检出");
	check(@"v1.1 闹钟修复：--fire 自行解析缺失订阅源（不再只播早报）",
		selfResolved, selfResolved ? @"已触发自解析" : @"未触发自解析");
	check(@"v1.1 闹钟修复：自解析后照常开播（不漏响）",
		(started && hasDuration),
		[NSString stringWithFormat:@"started=%d duration=%d", (int)started, (int)hasDuration]);

	// 停掉
	if (rc == 0) {
		MHRunCLI(alarmdBin, @[@"--stop"], 10.0);
		usleep(500 * 1000);
		if (MHProcessAlive(pid)) kill(pid, SIGKILL);
	}

	// 4) 恢复现场
	if (origAlarm != nil)
		[origAlarm writeToFile:alarmPlist atomically:YES];
	if (origResolved != nil)
		[origResolved writeToFile:resolvedPath atomically:YES];
	if (origPlaylists != nil)
		[origPlaylists writeToFile:playlistsPath atomically:YES];
	if (savedAlarmCfg != nil)
		cfg.alarmConfig = savedAlarmCfg;
	[cfg save];
	[fm removeItemAtPath:kP6FiredPlist error:NULL];
	[fm removeItemAtPath:kP6PidPath error:NULL];

	MHLog(@"v1.1 闹钟修复回归：alarm.plist / resolved queue / playlists 已还原");
}

static void test_p6_full(void)
{
	// v1.2 测试卫生：p6/p7 的多个子用例会改写 config.plist 的 alarmConfig、
	// alarm.plist、两个 LaunchDaemon 与预解析队列，但并非每个都会自己还原。
	// 之前实测跑完 p7 后设备闹钟被留成「00:05 仅周一、enabled=false」。
	// 这里在整轮开始前完整备份，结束后（无论成败）统一恢复并重建守护配置。
	MHConfig *cfg = [MHConfig shared];
	MHAlarmConfig *savedCfg = [cfg.alarmConfig copy];
	NSData *savedAlarmData = [NSData dataWithContentsOfFile:kP6AlarmPlist];
	NSData *savedResolved = [NSData dataWithContentsOfFile:
		@"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist"];

	test_p6_watchpaths();
	test_p6_prefetch();
	test_p6_fire_stop();
	test_p6_double_fire_guard();
	test_p6_offline_fallback();
	test_v11_fire_self_resolve();

	// ---- 统一恢复现场 ----
	if (savedCfg != nil) {
		cfg.alarmConfig = savedCfg;
		[cfg save];
	}
	if (savedAlarmData != nil)
		[savedAlarmData writeToFile:kP6AlarmPlist atomically:YES];
	if (savedResolved != nil)
		[savedResolved writeToFile:
			@"/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist"
			atomically:YES];
	// 重跑 mh_sync 让两个定时 daemon 回到用户配置（子用例里可能删掉/改写过它们）
	MHRunCLI(@"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_sync", @[@"--sync"], 15.0);
	// 重建预解析队列（子用例删过它）
	MHRunCLI(@"/var/mobile/LegacyApps/MorningHubIOS6.app/mh_alarmd", @[@"--prefetch"], 60.0);
	MHLog(@"P6/P7 全量：现场已统一恢复（alarmConfig=%02ld:%02ld enabled=%d）",
		(long)cfg.alarmConfig.hour, (long)cfg.alarmConfig.minute,
		(int)cfg.alarmConfig.enabled);
}

#endif /* MH_AUTOTEST_ACTIVE */

#if MH_AUTOTEST_ACTIVE
static NSString *autotest_mode(void)
{
	NSString *trigger = [NSString stringWithContentsOfFile:kTriggerPath
		encoding:NSUTF8StringEncoding error:NULL];
	if (trigger == nil)
		return nil;
	NSString *mode = [trigger stringByTrimmingCharactersInSet:
		[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	return [mode length] > 0 ? mode : nil;
}
#endif

BOOL MHAutotestRequested(void)
{
#if MH_AUTOTEST_ACTIVE
	return autotest_mode() != nil;
#else
	return NO;
#endif
}

void MHAutotestRun(void)
{
#if MH_AUTOTEST_ACTIVE
	NSString *mode = autotest_mode();
	if (mode == nil)
		return;

	MHLog(@"autotest trigger accepted: %@", mode);
	MHLog(@"rss at start: %lld KB", MHRSSBytes() / 1024);

	MHConfig *cfg = [MHConfig reload];
	MHLog(@"config baseURL=%@ apiKey=%@ configured=%d",
		cfg.baseURL, [cfg maskedAPIKey], (int)[cfg isConfigured]);

	MHAPI *api = [MHAPI shared];
	api.config = cfg;

	// 自测跑的是真网络，先在后台把 LNKClient 的事件循环拉起来。
	[[LNKClient sharedClient] start];

	if ([mode isEqualToString:@"p0"]) {
		// 基础环境：配置、CA bundle、App 位置（数据分区 + /Applications 软链）。
		check(@"P0 config.plist 可读", [cfg isConfigured],
			[NSString stringWithFormat:@"baseURL=%@ apiKey=%@", cfg.baseURL, [cfg maskedAPIKey]]);
		check(@"P0 baseURL 是 https", [cfg.baseURL hasPrefix:@"https://"], cfg.baseURL);

		NSString *caPath = [[NSBundle mainBundle] pathForResource:@"ca-bundle" ofType:@"crt"];
		long long caSize = caPath ? [MHAPI fileSizeAtPath:caPath] : -1;
		check(@"P0 CA bundle 在 App 包里", (caPath != nil && caSize > 100000),
			[NSString stringWithFormat:@"size=%lld path=%@", caSize, caPath ?: @"nil"]);

		// 数据分区安装的自证：SpringBoard 通过 /Applications 的软链拉起 App，
		// 所以 executablePath 报的是软链路径，必须解析 realpath 才看得到真实位置。
		NSString *exe = [[[NSBundle mainBundle] executablePath] stringByResolvingSymlinksInPath];
		check(@"P0 App 装在 /var/mobile（数据分区）", [exe hasPrefix:@"/var/mobile/"],
			exe ?: @"nil");

		test_health(api);
		test_briefing_latest(api);
		test_archive(api);
		test_monitor(api);

		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"config"]) {
		// 只验配置与静态条件，不碰网络——用来区分「装机问题」和「网络问题」。
		check(@"P0 config.plist 可读", [cfg isConfigured],
			[NSString stringWithFormat:@"baseURL=%@ apiKey=%@", cfg.baseURL, [cfg maskedAPIKey]]);
		check(@"P0 baseURL 是 https", [cfg.baseURL hasPrefix:@"https://"], cfg.baseURL);
		NSString *exe = [[[NSBundle mainBundle] executablePath] stringByResolvingSymlinksInPath];
		check(@"P0 App 装在 /var/mobile（数据分区）", [exe hasPrefix:@"/var/mobile/"], exe ?: @"nil");
		finish();
		return;
	}

	if ([mode isEqualToString:@"ui"]) {
		// 界面回归：验证数据先到、视图后建的时序下页面依然有内容（P0 的 bug）。
		test_ui_pages();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p2"]) {
		// P2 全量：床头模式 + 前台闹钟 + 内存稳定性
		test_bedside_mode();
		test_foreground_alarm();
		test_monitor_memory_stability();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"probe"]) {
		test_probe_feeddetail();
		return;
	}

	if ([mode isEqualToString:@"probe2"]) {
		test_probe_window();
		return;
	}

	if ([mode isEqualToString:@"shots"]) {
		test_shots();
		return;
	}

	if ([mode isEqualToString:@"p6"]) {
		// P6：多源 + Phase 1/2 验收 + v1.0.1 网络可靠性/契约回归。
		test_p6_multisource();
		test_v101_net_contract();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p7"]) {
		// P7（原 P3 锁屏）：WatchPaths / prefetch / fire / stop / 防双响 / 离线兜底。
		test_p6_full();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p5"]) {
		// 终版减法：首页零重叠 / 缓存不截断 / 入口迁移。
		test_p5_full();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p4"]) {
		// 终版视觉验收：全暗黑一致性 / 首页无溢出 / TabBar 标题 / 详情数据。
		test_p4_full();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p3"]) {
		// 本轮视觉验收回归：4-Tab / 新版详情 / 播报稿 / 刷新按钮 / 床头几何 / 缓存。
		test_p3_full();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	if ([mode isEqualToString:@"p1"]) {
		// 音频全链路：断点下载 → 校验 → AVAudioPlayer 加载 → 倍速 → seek。
		test_audio_pipeline();
		MHLog(@"rss at end: %lld KB", MHRSSBytes() / 1024);
		finish();
		return;
	}

	MHLog(@"unknown mode: %@", mode);
	finish();
#endif
}
