#import <Foundation/Foundation.h>

// Central URL-scheme routing. `lmone://alarm`, `lmone://autotest`, `lmone://ping`.
@interface LMRouter : NSObject

+ (BOOL)isLumoneURL:(NSURL *)url;
// Returns the lowercase host when the scheme is `lmone`, else nil.
+ (NSString *)routeForURL:(NSURL *)url;

@end
