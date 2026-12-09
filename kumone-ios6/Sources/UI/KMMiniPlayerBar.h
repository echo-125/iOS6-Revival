#import <UIKit/UIKit.h>

@interface KMMiniPlayerBar : UIView

- (void)updateWithTrackName:(NSString *)name
					 artist:(NSString *)artist
				   playing:(BOOL)playing;

@end
