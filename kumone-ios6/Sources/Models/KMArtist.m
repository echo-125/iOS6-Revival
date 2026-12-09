#import "KMArtist.h"

@implementation KMArtist

+ (instancetype)artistWithUpstreamDictionary:(NSDictionary *)dictionary {
	if (![dictionary isKindOfClass:[NSDictionary class]]) {
		return nil;
	}
	KMArtist *artist = [[KMArtist alloc] init];
	id rawId = [dictionary objectForKey:@"id"];
	artist.artistId = [rawId respondsToSelector:@selector(longLongValue)] ? [rawId longLongValue] : 0;
	if (artist.artistId <= 0) {
		return nil;
	}
	id rawName = [dictionary objectForKey:@"name"];
	artist.name = [rawName isKindOfClass:[NSString class]] ? rawName : @"";

	NSString *cover = @"";
	for (NSString *key in @[@"picUrl", @"cover", @"avatar", @"img1v1Url"]) {
		id val = [dictionary objectForKey:key];
		if ([val isKindOfClass:[NSString class]] && [(NSString *)val length] > 0) {
			cover = val;
			break;
		}
	}
	artist.coverPath = cover;

	id rawAlbumSize = [dictionary objectForKey:@"albumSize"];
	artist.albumSize = [rawAlbumSize respondsToSelector:@selector(integerValue)] ? [rawAlbumSize integerValue] : 0;

	id rawMusicSize = [dictionary objectForKey:@"musicSize"];
	artist.musicSize = [rawMusicSize respondsToSelector:@selector(integerValue)] ? [rawMusicSize integerValue] : 0;

	return artist;
}

@end
