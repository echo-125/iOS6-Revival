#import "RRLogger.h"
#include <mach/mach.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const RRLogFilePath = @"/var/mobile/retroradio.log";
static const long long kRRMaxLogBytes = 1024 * 1024; // 1 MB cap

unsigned long long RRBytesRSS(void) {
	struct task_basic_info info;
	mach_msg_type_number_t count = TASK_BASIC_INFO_COUNT;
	kern_return_t kr = task_info(mach_task_self(), TASK_BASIC_INFO, (task_info_t)&info, &count);
	if (kr != KERN_SUCCESS) {
		return 0;
	}
	return (unsigned long long)info.resident_size;
}

double RRMegabytesRSS(void) {
	return (double)RRBytesRSS() / (1024.0 * 1024.0);
}

@interface RRLogger () {
	dispatch_queue_t _queue;
	NSDateFormatter *_formatter;
}
@end

@implementation RRLogger

+ (instancetype)sharedLogger {
	static RRLogger *sInstance = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		sInstance = [[RRLogger alloc] init];
	});
	return sInstance;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_queue = dispatch_queue_create("com.example.retroradio.logger", DISPATCH_QUEUE_SERIAL);
		_formatter = [[NSDateFormatter alloc] init];
		[_formatter setDateFormat:@"yyyy-MM-dd HH:mm:ss.SSS"];
		[_formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
		[self ensureLogWritable];
	}
	return self;
}

- (void)ensureLogWritable {
	const char *p = [RRLogFilePath fileSystemRepresentation];
	if (access(p, W_OK) != 0) {
		FILE *f = fopen(p, "a");
		if (f) {
			fclose(f);
			chmod(p, 0666);
		}
	}
}

- (void)logLine:(NSString *)line {
	if (!line) return;
	NSString *copied = [line copy];
	dispatch_async(_queue, ^{
		const char *p = [RRLogFilePath fileSystemRepresentation];
		struct stat st;
		if (stat(p, &st) == 0 && st.st_size > kRRMaxLogBytes) {
			FILE *tf = fopen(p, "w");
			if (tf) fclose(tf);
		}
		NSString *ts = [_formatter stringFromDate:[NSDate date]];
		NSString *entry = [NSString stringWithFormat:@"[%@] %@\n", ts, copied];
		FILE *f = fopen(p, "a");
		if (f) {
			NSData *d = [entry dataUsingEncoding:NSUTF8StringEncoding];
			if (d && [d length] > 0) {
				fwrite([d bytes], 1, [d length], f);
			}
			fclose(f);
		}
	});
}

- (void)logFormat:(NSString *)fmt, ... {
	if (!fmt) return;
	va_list ap;
	va_start(ap, fmt);
	NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
	va_end(ap);
	[self logLine:s];
}

@end
