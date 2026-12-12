#import <UIKit/UIKit.h>
#import "LMBaseTableVC.h"

typedef NS_ENUM(NSInteger, LMTrackListSource) {
	LMTrackListSourcePlaylist = 0,
	LMTrackListSourceDaily,
	LMTrackListSourceCloud,
	LMTrackListSourceArtistHot,
	LMTrackListSourceAlbum,
	LMTrackListSourceIntelligence,
	LMTrackListSourcePersonalFM,
};

@interface LMTrackListVC : LMBaseTableVC
- (instancetype)initWithSource:(LMTrackListSource)source
					identifier:(NSString *)identifier
						 title:(NSString *)title;
- (instancetype)initWithSource:(LMTrackListSource)source
					identifier:(NSString *)identifier
						 title:(NSString *)title
					 coverPath:(NSString *)coverPath;
@end
