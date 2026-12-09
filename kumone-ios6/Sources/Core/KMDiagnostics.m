#import "KMDiagnostics.h"
#import <mach/mach.h>

static NSString *const kKMLogPath = @"/var/mobile/kumone_m2.log";
static const unsigned long long kKMMaxLogBytes = 262144ULL; // 256 KB

@interface KMDiagnostics ()
@property (nonatomic, strong) dispatch_queue_t logQueue;
@end

@implementation KMDiagnostics

+ (instancetype)shared {
	static KMDiagnostics *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[KMDiagnostics alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_logQueue = dispatch_queue_create("com.kumone.ios6.diaglog", NULL);
	}
	return self;
}

- (NSString *)logPath {
	return kKMLogPath;
}

- (void)resetLog {
	dispatch_async(self.logQueue, ^{
		[@"" writeToFile:kKMLogPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
	});
}

- (void)flush {
	dispatch_sync(self.logQueue, ^{});
}

- (void)log:(NSString *)format, ... {
	va_list args;
	va_start(args, format);
	NSString *message = [[NSString alloc] initWithFormat:format arguments:args];
	va_end(args);

	NSTimeInterval ts = [[NSDate date] timeIntervalSince1970];
	dispatch_async(self.logQueue, ^{
		@autoreleasepool {
			NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", ts, message];
			NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
			NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:kKMLogPath error:NULL];
			unsigned long long existingSize = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
			if (existingSize >= kKMMaxLogBytes) {
				NSString *resetLine = [NSString stringWithFormat:@"[%.3f] [log truncated at 256KB]\n%@", ts, line];
				[[resetLine dataUsingEncoding:NSUTF8StringEncoding] writeToFile:kKMLogPath atomically:YES];
				return;
			}
			NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kKMLogPath];
			if (handle == nil) {
				[data writeToFile:kKMLogPath atomically:YES];
			} else {
				[handle seekToEndOfFile];
				[handle writeData:data];
				[handle closeFile];
			}
		}
	});
}

- (uint64_t)residentBytes {
	mach_task_basic_info_data_t info;
	mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
	kern_return_t result = task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
		(task_info_t)&info, &count);
	if (result != KERN_SUCCESS) {
		return 0;
	}
	return (uint64_t)info.resident_size;
}

- (double)residentMegabytes {
	return (double)[self residentBytes] / (1024.0 * 1024.0);
}

- (void)logResidentWithLabel:(NSString *)label {
	uint64_t bytes = [self residentBytes];
	[self log:@"rss[%@] = %.2f MB (%llu KB)", label,
		(double)bytes / (1024.0 * 1024.0), (unsigned long long)(bytes / 1024)];
}

@end
