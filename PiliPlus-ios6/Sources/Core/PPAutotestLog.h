#ifndef PPAUTOTESTLOG_H
#define PPAUTOTESTLOG_H
#import <Foundation/Foundation.h>
#ifdef __cplusplus
extern "C" {
#endif
// Single serialized append path for every debug logger that writes to
// /var/mobile/PiliPlusIOS6.log, so concurrent phase/detail/proxy/runner
// writes cannot tear the autotest: DONE / summary lines.
void PPATLogAppend(NSString *line);
void PPATLogFlush(void);
#ifdef __cplusplus
}
#endif
#endif
