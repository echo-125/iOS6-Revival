#import <Foundation/Foundation.h>

// On-device evidence: structured log lines to a file, plus resident-memory
// sampling. The device has no ps/top/vm_stat and task_for_pid is denied, so
// RSS is measured from inside the process with MACH_TASK_BASIC_INFO.
@interface KMDiagnostics : NSObject

+ (instancetype)shared;

// Appends a timestamped line to /var/mobile/kumone_m2.log asynchronously.
- (void)log:(NSString *)format, ... NS_FORMAT_FUNCTION(1, 2);
// Blocks until pending async log lines are written to disk.
- (void)flush;
// Starts a fresh log file, discarding the previous run.
- (void)resetLog;
// Full path of the log file, for SSH retrieval.
- (NSString *)logPath;

// Resident set size of this process, in bytes.
- (uint64_t)residentBytes;
// Resident set size in megabytes, for logging.
- (double)residentMegabytes;
// Logs "<label> rss=<x>MB (<y>KB)".
- (void)logResidentWithLabel:(NSString *)label;

@end
