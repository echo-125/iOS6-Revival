//
// MHQRScannerViewController.h —— iOS 6 原生相机二维码扫描器。
//
// iOS 6 没有 AVCaptureMetadataOutput（iOS 7+）与 CIDetectorTypeQRCode（iOS 8+），
// 因此直接从 AVCaptureVideoDataOutput 读取 Y 亮度平面，交由内嵌的纯 C 库
// quirc（ISC 许可）进行离线解码。
//

#import <UIKit/UIKit.h>

@class MHQRScannerViewController;

@protocol MHQRScannerDelegate <NSObject>
- (void)qrScanner:(MHQRScannerViewController *)scanner didScanString:(NSString *)payload;
- (void)qrScannerDidCancel:(MHQRScannerViewController *)scanner;
@end

@interface MHQRScannerViewController : UIViewController

@property (nonatomic, weak) id<MHQRScannerDelegate> delegate;

// 解析二维码内容，支持：
//   1) 纯 API Key 字符串（单行无空白）
//   2) JSON（apiKey / api_key / API_KEY / key，可选 baseURL / adminApiKey）
//   3) URL / query（morninghub://config?api_key=... 或 api_key=...&base_url=...）
//   4) 多行 KEY=VALUE（如 .env 片段）
// 返回字典包含非空的 @"apiKey"、以及可选 @"baseURL" / @"adminApiKey"；无法解析返回 nil。
+ (NSDictionary *)parseConfigPayload:(NSString *)raw;

@end
