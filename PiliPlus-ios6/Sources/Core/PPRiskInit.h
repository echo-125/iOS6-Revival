#import <Foundation/Foundation.h>

@interface PPRiskInit : NSObject

@property (nonatomic, assign, readonly, getter=isActivated) BOOL activated;
@property (nonatomic, copy, readonly) NSString *buvidSource;

+ (instancetype)sharedInitializer;
- (BOOL)initializeIfNeededWithError:(NSError **)error;

@end
