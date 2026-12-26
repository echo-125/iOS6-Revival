#import <UIKit/UIKit.h>
#import "AppDelegate.h"
#include <stdio.h>

static void RRUncaughtExceptionHandler(NSException *exception) {
    const char *path = "/var/mobile/retroradio.log";
    FILE *f = fopen(path, "a");
    if (f) {
        const char *name = [[exception name] UTF8String];
        const char *reason = [[exception reason] UTF8String];
        fprintf(f, "UNCAUGHT EXCEPTION name=%s reason=%s\n", name ? name : "(nil)", reason ? reason : "(nil)");
        for (NSString *frame in [exception callStackSymbols]) {
            const char *s = [frame UTF8String];
            if (s) fprintf(f, "  %s\n", s);
        }
        fflush(f);
        fclose(f);
    }
}

int main(int argc, char *argv[]) {
	NSSetUncaughtExceptionHandler(&RRUncaughtExceptionHandler);
	@autoreleasepool {
		return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
	}
}
