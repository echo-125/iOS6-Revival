#import "PPProcessMetrics.h"
#import <mach/mach.h>
#import <mach/task_info.h>

static uint64_t PPProcessCPUtimeMicros(void) {
    struct task_thread_times_info info;
    mach_msg_type_number_t count = TASK_THREAD_TIMES_INFO_COUNT;
    kern_return_t result = task_info(mach_task_self(), TASK_THREAD_TIMES_INFO,
        (task_info_t)&info, &count);
    if (result != KERN_SUCCESS) return 0;
    uint64_t userMicros = (uint64_t)info.user_time.seconds * 1000000ULL + info.user_time.microseconds;
    uint64_t systemMicros = (uint64_t)info.system_time.seconds * 1000000ULL + info.system_time.microseconds;
    return userMicros + systemMicros;
}

@implementation PPProcessMetrics

+ (unsigned long long)residentBytes {
    mach_task_basic_info_data_t info;
    mach_msg_type_number_t count = MACH_TASK_BASIC_INFO_COUNT;
    kern_return_t result = task_info(mach_task_self(), MACH_TASK_BASIC_INFO,
        (task_info_t)&info, &count);
    return result == KERN_SUCCESS ? (unsigned long long)info.resident_size : 0;
}

+ (double)residentMegabytes {
    return (double)[self residentBytes] / (1024.0 * 1024.0);
}

+ (double)cpuPercent {
    static uint64_t previousMicros = 0;
    static NSTimeInterval previousWall = 0.0;
    @synchronized (self) {
        uint64_t currentMicros = PPProcessCPUtimeMicros();
        NSTimeInterval currentWall = CFAbsoluteTimeGetCurrent();
        if (previousWall <= 0.0 || currentMicros < previousMicros) {
            previousMicros = currentMicros;
            previousWall = currentWall;
            return 0.0;
        }
        NSTimeInterval elapsed = currentWall - previousWall;
        uint64_t delta = currentMicros - previousMicros;
        previousMicros = currentMicros;
        previousWall = currentWall;
        if (elapsed <= 0.0) return 0.0;
        return ((double)delta / 1000000.0) / elapsed * 100.0;
    }
}

@end
