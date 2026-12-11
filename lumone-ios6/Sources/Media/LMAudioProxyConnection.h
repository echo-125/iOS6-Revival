#import <Foundation/Foundation.h>

@class LMAudioProxy;

// One local HTTP connection (one GET/HEAD + one Range). Its lifetime is
// independent of the resource session and of other connections to the same
// token. Closing it cancels exactly its own upstream LNKTask.
@interface LMAudioProxyConnection : NSObject

@property (nonatomic, readonly) NSUInteger connectionID;
@property (nonatomic, readonly, copy) NSString *token;
@property (nonatomic, readonly) unsigned long long bytesSent;
@property (nonatomic, readonly) BOOL cancelled;
@property (nonatomic, readonly, copy) NSString *cancelReason;
@property (nonatomic, readonly) NSInteger maxBufferedBytes;
@property (nonatomic, readonly) NSInteger pauseCount;
@property (nonatomic, readonly) NSInteger resumeCount;
@property (nonatomic, readonly) NSInteger upstreamStatus;
@property (nonatomic, readonly, copy) NSString *localRange;
@property (nonatomic, readonly, copy) NSString *contentRange;

- (instancetype)initWithFD:(int)fd
			  connectionID:(NSUInteger)connectionID
					 proxy:(LMAudioProxy *)proxy;

- (void)start;
- (void)shutdown;

@end
