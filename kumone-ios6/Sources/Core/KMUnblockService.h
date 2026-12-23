#import <Foundation/Foundation.h>

@class KMTrack;

@interface KMUnblockedResult : NSObject
@property (nonatomic, copy) NSString *urlString;
@property (nonatomic, copy) NSString *source; // "bodian", "migu", "kuwo", "kugou"
@property (nonatomic, copy) NSString *mime;   // "audio/mpeg" or "audio/mp4"
@property (nonatomic, assign) NSInteger bitrate;
@end

// Client-side gray-track unblocking.
// Runs Bodian (with Kuwo anti.s fallback), Migu, and Kugou concurrently under
// an 8 s overall timeout, enforces title/artist/duration matching, rejects
// FLAC/OGG/APE, and filters Kuwo's 11-second /nf/resource/ placeholder clip.
@interface KMUnblockService : NSObject

+ (void)resolveTrack:(KMTrack *)track
		  completion:(void (^)(KMUnblockedResult *result))completion;

// Exposed for verification / diagnostics.
+ (BOOL)matchesTrackName:(NSString *)name
				  artist:(NSString *)artist
			  durationMs:(NSInteger)durationMs
		  candidateTitle:(NSString *)candidateTitle
		 candidateArtist:(NSString *)candidateArtist
	 candidateDurationMs:(NSInteger)candidateDurationMs;

@end
