#import "PPQueryCodec.h"
#import <CommonCrypto/CommonDigest.h>
#import <Security/Security.h>
#include <string.h>
#include <stdlib.h>

static NSString *PPParameterStringValue(id value) {
    if ([value isKindOfClass:[NSString class]]) {
        return value;
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        return [value stringValue];
    }
    return [value description];
}

static NSString *PPRemoveWBICharacters(NSString *value) {
    if ([value length] == 0) {
        return @"";
    }
    NSMutableString *filtered = [NSMutableString stringWithCapacity:[value length]];
    for (NSUInteger index = 0; index < [value length]; index++) {
        unichar character = [value characterAtIndex:index];
        if (character == '!' || character == '\'' || character == '(' ||
            character == ')' || character == '*') {
            continue;
        }
        [filtered appendFormat:@"%C", character];
    }
    return filtered;
}

NSString *PPPercentEncodeRFC3986(NSString *value) {
    if ([value length] == 0) {
        return @"";
    }
    const char *bytes = [value UTF8String];
    if (bytes == NULL) {
        return @"";
    }
    static const char hex[] = "0123456789ABCDEF";
    NSUInteger length = strlen(bytes);
    char *buffer = (char *)malloc(length * 3 + 1);
    if (buffer == NULL) {
        return @"";
    }
    NSUInteger out = 0;
    for (NSUInteger index = 0; index < length; index++) {
        unsigned char c = (unsigned char)bytes[index];
        BOOL unreserved = ((c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') ||
                           (c >= '0' && c <= '9') || c == '-' || c == '.' ||
                           c == '_' || c == '~');
        if (unreserved) {
            buffer[out++] = (char)c;
        } else {
            buffer[out++] = '%';
            buffer[out++] = hex[(c >> 4) & 0x0F];
            buffer[out++] = hex[c & 0x0F];
        }
    }
    buffer[out] = '\0';
    NSString *encoded = [NSString stringWithUTF8String:buffer];
    free(buffer);
    return encoded ? encoded : @"";
}

NSString *PPQueryStringFromParameters(NSDictionary *parameters, BOOL filterWBICharacters) {
    if ([parameters count] == 0) {
        return @"";
    }
    NSArray *keys = [[parameters allKeys] sortedArrayUsingSelector:@selector(compare:)];
    NSMutableArray *parts = [NSMutableArray arrayWithCapacity:[keys count]];
    for (NSString *key in keys) {
        NSString *rawValue = PPParameterStringValue([parameters objectForKey:key]);
        if (filterWBICharacters) {
            rawValue = PPRemoveWBICharacters(rawValue);
        }
        NSString *encodedKey = PPPercentEncodeRFC3986(PPParameterStringValue(key));
        NSString *encodedValue = PPPercentEncodeRFC3986(rawValue);
        [parts addObject:[NSString stringWithFormat:@"%@=%@", encodedKey, encodedValue]];
    }
    return [parts componentsJoinedByString:@"&"];
}

NSString *PPMD5Hex(NSString *string) {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding];
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    CC_MD5([data bytes], (CC_LONG)[data length], digest);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_MD5_DIGEST_LENGTH * 2];
    for (NSUInteger index = 0; index < CC_MD5_DIGEST_LENGTH; index++) {
        [hex appendFormat:@"%02x", digest[index]];
    }
    return hex;
}

NSString *PPBase64EncodeData(NSData *data) {
    static const char table[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    NSUInteger length = [data length];
    if (length == 0) {
        return @"";
    }
    NSMutableString *result = [NSMutableString stringWithCapacity:((length + 2) / 3) * 4];
    for (NSUInteger index = 0; index < length; index += 3) {
        NSUInteger remaining = length - index;
        unsigned int a = bytes[index];
        unsigned int b = remaining > 1 ? bytes[index + 1] : 0;
        unsigned int c = remaining > 2 ? bytes[index + 2] : 0;
        [result appendFormat:@"%c", table[(a >> 2) & 0x3F]];
        [result appendFormat:@"%c", table[((a & 0x03) << 4) | ((b >> 4) & 0x0F)]];
        [result appendFormat:@"%c", remaining > 1 ? table[((b & 0x0F) << 2) | ((c >> 6) & 0x03)] : '='];
        [result appendFormat:@"%c", remaining > 2 ? table[c & 0x3F] : '='];
    }
    return result;
}

NSData *PPRandomBytes(NSUInteger length) {
    NSMutableData *data = [NSMutableData dataWithLength:length];
    if (length == 0) {
        return data;
    }
    if (SecRandomCopyBytes(kSecRandomDefault, length, [data mutableBytes]) != 0) {
        unsigned char *bytes = (unsigned char *)[data mutableBytes];
        for (NSUInteger index = 0; index < length; index++) {
            bytes[index] = (unsigned char)(arc4random() & 0xFF);
        }
    }
    return data;
}

NSString *PPRandomBase64String(NSUInteger minBytes, NSUInteger maxBytes) {
    if (maxBytes < minBytes) {
        return @"";
    }
    NSUInteger span = maxBytes - minBytes + 1;
    NSUInteger length = minBytes;
    if (span > 0) {
        length += (NSUInteger)(arc4random() % span);
    }
    return PPBase64EncodeData(PPRandomBytes(length));
}

NSString *PPRandomHexToken(NSUInteger byteLength) {
    NSData *data = PPRandomBytes(byteLength);
    const unsigned char *bytes = (const unsigned char *)[data bytes];
    NSMutableString *hex = [NSMutableString stringWithCapacity:byteLength * 2];
    for (NSUInteger index = 0; index < byteLength; index++) {
        [hex appendFormat:@"%02x", bytes[index]];
    }
    return hex;
}
