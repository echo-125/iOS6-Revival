#import "KMAlbum.h"

@implementation KMAlbum

+ (instancetype)albumWithUpstreamDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	KMAlbum *album = [[KMAlbum alloc] init];
	id rawId = [dictionary objectForKey:@"id"];
	album.albumId = [rawId respondsToSelector:@selector(longLongValue)] ? [rawId longLongValue] : 0;
	if (album.albumId <= 0) {
		return nil;
	}
	id rawName = [dictionary objectForKey:@"name"];
	album.name = [rawName isKindOfClass:[NSString class]] ? rawName : @"";

	NSString *cover = @"";
	for (NSString *key in @[@"picUrl", @"cover"]) {
		id val = [dictionary objectForKey:key];
		if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
			cover = val;
			break;
		}
	}
	album.coverPath = cover;

	NSString *artistName = @"";
	id rawArtist = [dictionary objectForKey:@"artist"];
	if ([rawArtist isKindOfClass:[NSDictionary class]]) {
		id n = [rawArtist objectForKey:@"name"];
		if ([n isKindOfClass:[NSString class]]) {
			artistName = n;
		}
	}
	if ([artistName length] == 0) {
		id rawArtists = [dictionary objectForKey:@"artists"];
		if ([rawArtists isKindOfClass:[NSArray class]]) {
			NSMutableArray *parts = [NSMutableArray array];
			for (id item in (NSArray *)rawArtists) {
				if ([item isKindOfClass:[NSDictionary class]]) {
					id n = [item objectForKey:@"name"];
					if ([n isKindOfClass:[NSString class]] && [(NSString *)n length] > 0) {
						[parts addObject:n];
					}
				}
			}
			artistName = [parts componentsJoinedByString:@" / "];
		}
	}
	album.artistName = artistName;

	id rawSize = [dictionary objectForKey:@"size"];
	album.trackCount = [rawSize respondsToSelector:@selector(integerValue)] ? [rawSize integerValue] : 0;

	id rawTime = [dictionary objectForKey:@"publishTime"];
	long long ms = [rawTime respondsToSelector:@selector(longLongValue)] ? [rawTime longLongValue] : 0;
	if (ms > 0) {
		NSDate *date = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)ms / 1000.0];
		NSCalendar *cal = [NSCalendar currentCalendar];
		NSDateComponents *comp = [cal components:NSYearCalendarUnit fromDate:date];
		album.publishYear = [NSString stringWithFormat:@"%ld", (long)[comp year]];
	} else {
		album.publishYear = @"";
	}

	return album;
}

@end
