#import "LMDiagnostics.h"
#import <mach/mach.h>

static NSString *const kLMLogPath = @"/var/mobile/lumone_m2.log";
static const unsigned long long kLMMaxLogBytes = 262144ULL; // 256 KB

@interface LMDiagnostics ()
@property (nonatomic, strong) dispatch_queue_t logQueue;
@end

@implementation LMDiagnostics

+ (instancetype)shared {
	static LMDiagnostics *shared = nil;
	static dispatch_once_t onceToken;
	dispatch_once(&onceToken, ^{
		shared = [[LMDiagnostics alloc] init];
	});
	return shared;
}

- (instancetype)init {
	self = [super init];
	if (self) {
		_logQueue = dispatch_queue_create("com.lumone.ios6.diaglog", NULL);
	}
	return self;
}

- (NSString *)logPath {
	return kLMLogPath;
}

- (void)resetLog {
	dispatch_async(self.logQueue, ^{
		[@"" writeToFile:kLMLogPath atomically:YES encoding:NSUTF8StringEncoding error:NULL];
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
			// Logging must never be the reason the app dies. A full data partition
			// turns -writeData: into an NSException (NSFileHandle raises rather
			// than returning an error), and this runs on the hot path of every
			// player and proxy event.
			@try {
				NSString *line = [NSString stringWithFormat:@"[%.3f] %@\n", ts, message];
				NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
				if (data == nil) return;
				NSDictionary *attrs = [[NSFileManager defaultManager]
					attributesOfItemAtPath:kLMLogPath error:NULL];
				unsigned long long existingSize = [[attrs objectForKey:NSFileSize] unsignedLongLongValue];
				if (existingSize >= kLMMaxLogBytes) {
					NSString *resetLine = [NSString stringWithFormat:
						@"[%.3f] [log truncated at 256KB]\n%@", ts, line];
					[[resetLine dataUsingEncoding:NSUTF8StringEncoding]
						writeToFile:kLMLogPath atomically:YES];
					return;
				}
				NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:kLMLogPath];
				if (handle == nil) {
					[data writeToFile:kLMLogPath atomically:YES];
				} else {
					@try {
						[handle seekToEndOfFile];
						[handle writeData:data];
					} @finally {
						[handle closeFile];
					}
				}
			} @catch (__unused NSException *e) {
				// Dropped on purpose: no channel is left to report it.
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
