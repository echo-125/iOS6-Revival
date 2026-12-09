#import <UIKit/UIKit.h>

// Zero-dependency ISO/IEC 18004 QR Code encoder for iOS 6 (where CoreImage's
// CIQRCodeGenerator does not exist). Supports Byte mode up to Version 10 (EC-M),
// covering NetEase login URLs (~73 bytes -> Version 5).
@interface KMQRCodeGenerator : NSObject

// Renders `text` (UTF-8) as a crisp opaque black-on-white square UIImage of
// `pixelSize` x `pixelSize` pixels (scale 1.0). Returns nil if `text` is empty
// or exceeds supported capacity (> 213 UTF-8 bytes).
+ (UIImage *)qrImageForString:(NSString *)text pixelSize:(CGFloat)pixelSize;

// Exposed for unit/autotest inspection: counts dark pixels (R < 128) in `image`.
+ (NSUInteger)darkPixelCountInImage:(UIImage *)image totalPixels:(NSUInteger *)totalOut;

@end
