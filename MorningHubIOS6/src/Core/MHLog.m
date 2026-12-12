#import "MHLog.h"

#import <mach/mach.h>
#include <stdio.h>

NSString *const MHLogPath = @"/var/mobile/MorningHub.log";

void MHLog(NSString *fmt, ...)
{
	va_list args;
	va_start(args, fmt);
	NSString *line = [[NSString alloc] initWithFormat:fmt arguments:args];
	va_end(args);

	NSDateFormatter *df = [[NSDateFormatter alloc] init];
	[df setDateFormat:@"yyyy-MM-dd HH:mm:ss"];
	NSString *full = [NSString stringWithFormat:@"%@ %@\n", [df stringFromDate:[NSDate date]], line];
	NSData *data = [full dataUsingEncoding:NSUTF8StringEncoding];

	NSFileHandle *fh = [NSFileHandle fileHandleForWritingAtPath:MHLogPath];
	if (fh == nil) {
		[[NSFileManager defaultManager] createFileAtPath:MHLogPath contents:data attributes:nil];
	} else {
		[fh seekToEndOfFile];
		[fh writeData:data];
		[fh closeFile];
	}
	fprintf(stderr, "%s", [line UTF8String]);
}

void MHLogReset(void)
{
	[[NSFileManager defaultManager] removeItemAtPath:MHLogPath error:NULL];
}

NSString *MHLogTail(NSUInteger lines)
{
	NSString *all = [NSString stringWithContentsOfFile:MHLogPath
		encoding:NSUTF8StringEncoding error:NULL];
	if (all == nil)
		return @"";

	NSArray *parts = [all componentsSeparatedByString:@"\n"];
	if ([parts count] <= lines)
		return all;

	NSRange tail = NSMakeRange([parts count] - lines, lines);
	return [[parts subarrayWithRange:tail] componentsJoinedByString:@"\n"];
}

long long MHRSSBytes(void)
{
	struct mach_task_basic_info info;
	mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
	if (task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
		(task_info_t)&info, &count) != KERN_SUCCESS)
		return -1;
	return (long long)info.resident_size;
}
