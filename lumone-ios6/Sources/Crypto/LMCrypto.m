#import "LMCrypto.h"

#import <CommonCrypto/CommonCryptor.h>
#import <CommonCrypto/CommonDigest.h>

static NSString *const kLMEAPIKey = @"e82ckenh8dichen8";
static NSString *const kLMEAPIAppVersion = @"3.1.17.204416";
static NSString *const kLMEAPIOSVersion = @"Microsoft-Windows-10-Professional-build-19045-64bit";

@implementation LMCrypto

+ (NSString *)decodedTag {
	// unshift("ofufbtf") -> each ASCII scalar minus 1 -> "netease"
	const char shifted[] = "ofufbtf";
	char buf[8] = {0};
	for (size_t i = 0; i < 7; i++) {
		buf[i] = (char)(shifted[i] - 1);
	}
	return [NSString stringWithUTF8String:buf];
}

+ (NSString *)webHost {
	// 0xA3 = 163
	return [NSString stringWithFormat:@"music.%d.com", 0xA3];
}

+ (NSString *)interfaceHost {
	return [NSString stringWithFormat:@"interface.music.%d.com", 0xA3];
}

+ (NSString *)cdnSuffix {
	// 0x7E = 126
	return [NSString stringWithFormat:@".music.%d.net", 0x7E];
}

+ (NSString *)eapiUserAgent {
	NSString *tag = [self decodedTag];
	NSString *first = [[tag substringToIndex:1] uppercaseString];
	NSString *clientName = [NSString stringWithFormat:@"%@%@Music", first, [tag substringFromIndex:1]];
	return [NSString stringWithFormat:@"%@ 9.0.90/5038 (iPhone; iOS 16.2; zh_CN)", clientName];
}

+ (NSString *)webUserAgent {
	return @"Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 "
		   @"(KHTML, like Gecko) Version/17.0 Safari/605.1.15";
}

+ (NSString *)eapiEncryptWithAPIPath:(NSString *)apiPath payload:(NSDictionary *)payload {
	if ([apiPath length] == 0 || payload == nil) {
		return nil;
	}
	NSError *jsonError = nil;
	NSData *jsonData = [NSJSONSerialization dataWithJSONObject:payload options:0 error:&jsonError];
	if (jsonData == nil || jsonError != nil) {
		return nil;
	}
	NSString *json = [[NSString alloc] initWithData:jsonData encoding:NSUTF8StringEncoding];
	if (json == nil) {
		return nil;
	}

	NSString *digest = [self md5HexOfString:
		[NSString stringWithFormat:@"nobody%@use%@md5forencrypt", apiPath, json]];
	NSString *plain = [NSString stringWithFormat:@"%@-36cd479b6b5-%@-36cd479b6b5-%@",
		apiPath, json, digest];

	NSData *plainData = [plain dataUsingEncoding:NSUTF8StringEncoding];
	NSUInteger blockSize = kCCBlockSizeAES128;
	NSUInteger paddedLength = ((plainData.length / blockSize) + 1) * blockSize;
	NSMutableData *padded = [NSMutableData dataWithData:plainData];
	NSUInteger padding = paddedLength - plainData.length;
	unsigned char padByte = (unsigned char)padding;
	for (NSUInteger i = 0; i < padding; i++) {
		[padded appendBytes:&padByte length:1];
	}

	NSMutableData *output = [NSMutableData dataWithLength:paddedLength];
	size_t written = 0;
	CCCryptorStatus status = CCCrypt(kCCEncrypt,
									 kCCAlgorithmAES128,
									 kCCOptionECBMode,
									 [kLMEAPIKey UTF8String],
									 [kLMEAPIKey lengthOfBytesUsingEncoding:NSUTF8StringEncoding],
									 NULL,
									 [padded bytes], [padded length],
									 [output mutableBytes], [output length],
									 &written);
	if (status != kCCSuccess) {
		return nil;
	}
	[output setLength:written];

	const unsigned char *bytes = (const unsigned char *)[output bytes];
	NSMutableString *hex = [NSMutableString stringWithCapacity:written * 2];
	for (size_t i = 0; i < written; i++) {
		[hex appendFormat:@"%02X", bytes[i]];
	}
	return hex;
}

+ (NSDictionary *)eapiHeaderWithDeviceId:(NSString *)deviceId cookies:(NSDictionary *)cookies {
	NSTimeInterval now = [[NSDate date] timeIntervalSince1970];
	NSMutableDictionary *header = [NSMutableDictionary dictionary];
	[header setObject:kLMEAPIOSVersion forKey:@"osver"];
	[header setObject:(deviceId ?: @"") forKey:@"deviceId"];
	[header setObject:@"pc" forKey:@"os"];
	[header setObject:kLMEAPIAppVersion forKey:@"appver"];
	[header setObject:@"140" forKey:@"versioncode"];
	[header setObject:@"" forKey:@"mobilename"];
	[header setObject:[NSString stringWithFormat:@"%ld", (long)now] forKey:@"buildver"];
	[header setObject:@"1920x1080" forKey:@"resolution"];
	[header setObject:[self decodedTag] forKey:@"channel"];
	long long ms = (long long)(now * 1000.0);
	long sub = (long)((long long)(now * 1000000.0) % 1000);
	[header setObject:[NSString stringWithFormat:@"%lld_%04ld", ms, sub] forKey:@"requestId"];

	NSString *csrf = [cookies objectForKey:@"__csrf"];
	[header setObject:([csrf isKindOfClass:[NSString class]] ? csrf : @"") forKey:@"__csrf"];
	NSString *musicU = [cookies objectForKey:@"MUSIC_U"];
	if ([musicU isKindOfClass:[NSString class]] && [musicU length] > 0) {
		[header setObject:musicU forKey:@"MUSIC_U"];
	}
	NSString *nmtid = [cookies objectForKey:@"NMTID"];
	if ([nmtid isKindOfClass:[NSString class]] && [nmtid length] > 0) {
		[header setObject:nmtid forKey:@"NMTID"];
	}
	return header;
}

+ (NSString *)encodeForm:(NSDictionary *)fields {
	NSMutableArray *pairs = [NSMutableArray array];
	for (NSString *key in [[fields allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
		id raw = [fields objectForKey:key];
		NSString *value = [raw isKindOfClass:[NSString class]]
			? raw
			: [NSString stringWithFormat:@"%@", raw ?: @""];
		[pairs addObject:[NSString stringWithFormat:@"%@=%@", key, [self percentEscape:value]]];
	}
	return [pairs componentsJoinedByString:@"&"];
}

+ (NSString *)percentEscape:(NSString *)value {
	if ([value length] == 0) {
		return @"";
	}
	const char *utf8 = [value UTF8String];
	if (utf8 == NULL) {
		return @"";
	}
	NSUInteger length = strlen(utf8);
	NSMutableString *out = [NSMutableString stringWithCapacity:length];
	for (NSUInteger i = 0; i < length; i++) {
		unsigned char c = (unsigned char)utf8[i];
		BOOL safe = (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
					(c >= '0' && c <= '9') || c == '-' || c == '.' || c == '_' || c == '~';
		if (safe) {
			[out appendFormat:@"%c", c];
		} else {
			[out appendFormat:@"%%%02X", c];
		}
	}
	return out;
}

+ (NSString *)newDeviceId {
	NSMutableString *hex = [NSMutableString stringWithCapacity:52];
	const char *digits = "0123456789ABCDEF";
	for (NSUInteger i = 0; i < 52; i++) {
		[hex appendFormat:@"%c", digits[arc4random() % 16]];
	}
	return hex;
}

+ (NSString *)md5HexOfString:(NSString *)text {
	NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
	unsigned char digest[CC_MD5_DIGEST_LENGTH];
	CC_MD5([data bytes], (CC_LONG)[data length], digest);
	NSMutableString *hex = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
	for (int i = 0; i < CC_MD5_DIGEST_LENGTH; i++) {
		[hex appendFormat:@"%02x", digest[i]];
	}
	return hex;
}

+ (NSDictionary *)parseCookieString:(NSString *)raw {
	if (![raw isKindOfClass:[NSString class]] || [raw length] == 0) {
		return @{};
	}
	NSMutableDictionary *parsed = [NSMutableDictionary dictionary];
	NSArray *parts = [raw componentsSeparatedByString:@";;"];
	for (NSString *cookie in parts) {
		NSString *first = [[cookie componentsSeparatedByString:@";"] objectAtIndex:0];
		NSRange eq = [first rangeOfString:@"="];
		if (eq.location == NSNotFound) {
			continue;
		}
		NSString *name = [[first substringToIndex:eq.location]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		NSString *value = [[first substringFromIndex:eq.location + 1]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
		if ([name length] > 0 && [value length] > 0 && ![value isEqualToString:@"\"\""]) {
			[parsed setObject:value forKey:name];
		}
	}
	return parsed;
}

+ (NSString *)aes128ECBHexOfData:(NSData *)data key:(NSData *)key {
	if (data == nil || key == nil || [key length] != kCCKeySizeAES128) {
		return nil;
	}
	NSMutableData *padded = [NSMutableData dataWithData:data];
	NSUInteger padding = kCCBlockSizeAES128 - (data.length % kCCBlockSizeAES128);
	unsigned char padByte = (unsigned char)padding;
	for (NSUInteger i = 0; i < padding; i++) {
		[padded appendBytes:&padByte length:1];
	}
	NSMutableData *output = [NSMutableData dataWithLength:padded.length];
	size_t written = 0;
	CCCryptorStatus status = CCCrypt(kCCEncrypt, kCCAlgorithmAES128, kCCOptionECBMode,
		[key bytes], [key length], NULL,
		[padded bytes], [padded length],
		[output mutableBytes], [output length], &written);
	if (status != kCCSuccess) {
		return nil;
	}
	[output setLength:written];
	const unsigned char *bytes = (const unsigned char *)[output bytes];
	NSMutableString *hex = [NSMutableString stringWithCapacity:written * 2];
	for (size_t i = 0; i < written; i++) {
		[hex appendFormat:@"%02X", bytes[i]];
	}
	return hex;
}

@end
