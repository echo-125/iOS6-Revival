//
// MHLog.h —— 落盘日志。设备上没有 ps / screencapture，
// 「App 有没有跑起来、跑到哪一步」只能靠它自己写的日志。
//

#import <Foundation/Foundation.h>

extern NSString *const MHLogPath;

void MHLog(NSString *fmt, ...) NS_FORMAT_FUNCTION(1, 2);
void MHLogReset(void);
NSString *MHLogTail(NSUInteger lines);
long long MHRSSBytes(void);
