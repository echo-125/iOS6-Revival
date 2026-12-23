#import "MHQRScannerViewController.h"

#import <AVFoundation/AVFoundation.h>
#import <AudioToolbox/AudioToolbox.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <QuartzCore/QuartzCore.h>
#import <stdlib.h>
#import <string.h>

#import "MHLog.h"
#import "MHStyle.h"
#import "quirc.h"

@interface MHQRScannerViewController () <AVCaptureVideoDataOutputSampleBufferDelegate> {
	struct quirc *_quirc;
	struct quirc_code *_qrCode;
	struct quirc_data *_qrData;
	int _lastWidth;
	int _lastHeight;
	BOOL _didDeliver;
	BOOL _sessionConfigured;
}

@property (nonatomic, strong) AVCaptureSession *captureSession;
@property (nonatomic, strong) AVCaptureVideoDataOutput *videoOutput;
@property (nonatomic, strong) AVCaptureVideoPreviewLayer *previewLayer;
@property (nonatomic, strong) AVCaptureDevice *videoDevice;
@property (nonatomic, strong) dispatch_queue_t sampleQueue;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UIButton *torchButton;
@property (nonatomic, strong) UIView *maskTop;
@property (nonatomic, strong) UIView *maskBottom;
@property (nonatomic, strong) UIView *maskLeft;
@property (nonatomic, strong) UIView *maskRight;
@property (nonatomic, strong) NSArray *cornerViews;   // 8 条 L 型蓝色折角
@property (nonatomic, assign) BOOL torchOn;

@end

static NSString *MHQRUnescape(NSString *s)
{
	if (![s isKindOfClass:[NSString class]])
		return nil;
	NSString *plusFixed = [s stringByReplacingOccurrencesOfString:@"+" withString:@" "];
	CFStringRef out = CFURLCreateStringByReplacingPercentEscapesUsingEncoding(
		NULL, (__bridge CFStringRef)plusFixed, CFSTR(""), kCFStringEncodingUTF8);
	return out ? (__bridge_transfer NSString *)out : plusFixed;
}

static NSString *MHQRTrim(NSString *s)
{
	if (![s isKindOfClass:[NSString class]])
		return @"";
	return [s stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *MHQRFirstString(NSDictionary *dict, NSArray *keys)
{
	for (NSString *k in keys) {
		id v = dict[k];
		if ([v isKindOfClass:[NSString class]]) {
			NSString *t = MHQRTrim(v);
			if ([t length] > 0)
				return t;
		}
	}
	return nil;
}

static NSString *MHQRStripQuotes(NSString *s)
{
	NSString *t = MHQRTrim(s);
	if ([t length] >= 2) {
		unichar first = [t characterAtIndex:0];
		unichar last = [t characterAtIndex:[t length] - 1];
		if ((first == '"' && last == '"') || (first == '\'' && last == '\''))
			return MHQRTrim([t substringWithRange:NSMakeRange(1, [t length] - 2)]);
	}
	return t;
}

static NSDictionary *MHQRParseKeyValuePairs(NSString *query, BOOL unescape)
{
	NSMutableDictionary *rawMap = [NSMutableDictionary dictionary];
	NSArray *parts = [query componentsSeparatedByCharactersInSet:
		[NSCharacterSet characterSetWithCharactersInString:@"&\r\n"]];
	for (NSString *part in parts) {
		NSString *line = MHQRTrim(part);
		if ([line length] == 0 || [line hasPrefix:@"#"])
			continue;
		if ([line hasPrefix:@"export "])
			line = MHQRTrim([line substringFromIndex:7]);
		NSRange eq = [line rangeOfString:@"="];
		if (eq.location == NSNotFound || eq.location == 0)
			continue;
		NSString *k = MHQRTrim([line substringToIndex:eq.location]);
		NSString *v = [line substringFromIndex:eq.location + 1];
		if (unescape) {
			k = MHQRUnescape(k) ?: k;
			v = MHQRUnescape(v) ?: v;
		}
		v = MHQRStripQuotes(v);
		if ([k length] > 0 && [v length] > 0)
			rawMap[[k lowercaseString]] = v;
	}
	return rawMap;
}

@implementation MHQRScannerViewController

+ (NSDictionary *)parseConfigPayload:(NSString *)raw
{
	NSString *trimmed = MHQRTrim(raw);
	if ([trimmed length] == 0)
		return nil;

	NSMutableDictionary *result = [NSMutableDictionary dictionary];

	// 1) JSON 对象：{ "apiKey": "...", "baseURL": "...", "adminApiKey": "..." }
	if ([trimmed hasPrefix:@"{"] && [trimmed hasSuffix:@"}"]) {
		NSData *data = [trimmed dataUsingEncoding:NSUTF8StringEncoding];
		if (data != nil) {
			id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
			if ([obj isKindOfClass:[NSDictionary class]]) {
				NSDictionary *d = (NSDictionary *)obj;
				NSString *apiKey = MHQRFirstString(d, @[@"apiKey", @"api_key", @"API_KEY", @"key", @"token"]);
				NSString *adminKey = MHQRFirstString(d, @[@"adminApiKey", @"admin_api_key", @"ADMIN_API_KEY", @"adminKey", @"admin_key"]);
				NSString *baseURL = MHQRFirstString(d, @[@"baseURL", @"base_url", @"BASE_URL", @"url", @"server"]);
				if ([apiKey length] > 0)
					result[@"apiKey"] = apiKey;
				if ([adminKey length] > 0)
					result[@"adminApiKey"] = adminKey;
				if ([baseURL length] > 0)
					result[@"baseURL"] = baseURL;
				return [result count] > 0 ? result : nil;
			}
		}
	}

	// 2) URL scheme（如 morninghub://config?api_key=...&base_url=...）
	NSRange schemeRange = [trimmed rangeOfString:@"://"];
	if (schemeRange.location != NSNotFound) {
		NSURL *url = [NSURL URLWithString:trimmed];
		NSString *query = [url query];
		if ([query length] > 0) {
			NSDictionary *kv = MHQRParseKeyValuePairs(query, YES);
			NSString *apiKey = MHQRFirstString(kv, @[@"apikey", @"api_key", @"key", @"token"]);
			NSString *adminKey = MHQRFirstString(kv, @[@"adminapikey", @"admin_api_key", @"adminkey", @"admin_key"]);
			NSString *baseURL = MHQRFirstString(kv, @[@"baseurl", @"base_url", @"url", @"server"]);
			if ([apiKey length] > 0)
				result[@"apiKey"] = apiKey;
			if ([adminKey length] > 0)
				result[@"adminApiKey"] = adminKey;
			if ([baseURL length] > 0)
				result[@"baseURL"] = baseURL;
			return [result count] > 0 ? result : nil;
		}
		// 没有 query 的纯 URL（如普通网页链接）不能当作 API Key
		return nil;
	}

	// 3) query 串（api_key=...&base_url=...）或多行 .env（API_KEY=...）
	if ([trimmed rangeOfString:@"="].location != NSNotFound &&
		([trimmed rangeOfString:@"\n"].location != NSNotFound ||
		 [trimmed rangeOfString:@"&"].location != NSNotFound ||
		 [trimmed hasPrefix:@"API_KEY="] || [trimmed hasPrefix:@"api_key="] ||
		 [trimmed hasPrefix:@"apiKey="] || [trimmed hasPrefix:@"KEY="] ||
		 [trimmed hasPrefix:@"key="] || [trimmed hasPrefix:@"ADMIN_API_KEY="] ||
		 [trimmed hasPrefix:@"admin_api_key="] || [trimmed hasPrefix:@"BASE_URL="] ||
		 [trimmed hasPrefix:@"base_url="] || [trimmed hasPrefix:@"export "])) {
		BOOL isQuery = ([trimmed rangeOfString:@"\n"].location == NSNotFound &&
			[trimmed rangeOfString:@"&"].location != NSNotFound);
		NSDictionary *kv = MHQRParseKeyValuePairs(trimmed, isQuery);
		NSString *apiKey = MHQRFirstString(kv, @[@"apikey", @"api_key", @"key", @"token"]);
		NSString *adminKey = MHQRFirstString(kv, @[@"adminapikey", @"admin_api_key", @"adminkey", @"admin_key"]);
		NSString *baseURL = MHQRFirstString(kv, @[@"baseurl", @"base_url", @"url", @"server"]);
		if ([apiKey length] > 0)
			result[@"apiKey"] = apiKey;
		if ([adminKey length] > 0)
			result[@"adminApiKey"] = adminKey;
		if ([baseURL length] > 0)
			result[@"baseURL"] = baseURL;
		if ([result count] > 0)
			return result;
	}

	// 4) 纯 API Key：单行、不含空白字符
	NSRange ws = [trimmed rangeOfCharacterFromSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
	if (ws.location == NSNotFound) {
		result[@"apiKey"] = trimmed;
		return result;
	}

	return nil;
}

- (id)init
{
	self = [super init];
	if (self) {
		self.title = @"扫描二维码";
		_quirc = quirc_new();
		// quirc_code 与 quirc_data 合计约 13 KB，放堆上避免占用线程栈。
		_qrCode = (struct quirc_code *)calloc(1, sizeof(struct quirc_code));
		_qrData = (struct quirc_data *)calloc(1, sizeof(struct quirc_data));
		_sampleQueue = dispatch_queue_create("com.he2000.morninghub.qr", DISPATCH_QUEUE_SERIAL);
	}
	return self;
}

- (void)dealloc
{
	[self setTorchEnabled:NO];
	if (_videoOutput != nil) {
		[_videoOutput setSampleBufferDelegate:nil queue:NULL];
		_videoOutput = nil;
	}
	if (_captureSession != nil && _captureSession.isRunning)
		[_captureSession stopRunning];
	if (_previewLayer != nil)
		[_previewLayer removeFromSuperlayer];
	if (_quirc != NULL) {
		quirc_destroy(_quirc);
		_quirc = NULL;
	}
	if (_qrCode != NULL) {
		free(_qrCode);
		_qrCode = NULL;
	}
	if (_qrData != NULL) {
		free(_qrData);
		_qrData = NULL;
	}
}

- (BOOL)shouldAutorotate
{
	return NO;
}

- (NSUInteger)supportedInterfaceOrientations
{
	return UIInterfaceOrientationMaskPortrait;
}

- (void)viewDidLoad
{
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor blackColor];

	[MHStyle applyDarkStyleToNavigationBar:self.navigationController.navigationBar];
	self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc]
		initWithBarButtonSystemItem:UIBarButtonSystemItemCancel
		target:self
		action:@selector(cancelTapped:)];

	[self setupOverlayUI];
	[self setupCaptureSession];
}

- (void)viewDidLayoutSubviews
{
	[super viewDidLayoutSubviews];
	if (_previewLayer != nil)
		_previewLayer.frame = self.view.bounds;

	CGFloat w = self.view.bounds.size.width;
	CGFloat h = self.view.bounds.size.height;
	CGFloat boxSize = MIN(w - 64.0, 220.0);
	CGFloat boxX = floorf((w - boxSize) * 0.5);
	CGFloat boxY = floorf(MAX(28.0, (h - boxSize) * 0.42));
	CGFloat boxRight = boxX + boxSize;
	CGFloat boxBottom = boxY + boxSize;

	_maskTop.frame = CGRectMake(0, 0, w, boxY);
	_maskBottom.frame = CGRectMake(0, boxBottom, w, MAX(0, h - boxBottom));
	_maskLeft.frame = CGRectMake(0, boxY, boxX, boxSize);
	_maskRight.frame = CGRectMake(boxRight, boxY, MAX(0, w - boxRight), boxSize);

	// 8 条纯 UIView 拼出四角加粗 L 型蓝色折角（零离屏渲染）。
	const CGFloat cl = 22.0;
	const CGFloat ct = 3.0;
	if ([_cornerViews count] == 8) {
		((UIView *)_cornerViews[0]).frame = CGRectMake(boxX, boxY, cl, ct);
		((UIView *)_cornerViews[1]).frame = CGRectMake(boxX, boxY, ct, cl);
		((UIView *)_cornerViews[2]).frame = CGRectMake(boxRight - cl, boxY, cl, ct);
		((UIView *)_cornerViews[3]).frame = CGRectMake(boxRight - ct, boxY, ct, cl);
		((UIView *)_cornerViews[4]).frame = CGRectMake(boxX, boxBottom - ct, cl, ct);
		((UIView *)_cornerViews[5]).frame = CGRectMake(boxX, boxBottom - cl, ct, cl);
		((UIView *)_cornerViews[6]).frame = CGRectMake(boxRight - cl, boxBottom - ct, cl, ct);
		((UIView *)_cornerViews[7]).frame = CGRectMake(boxRight - ct, boxBottom - cl, ct, cl);
	}

	_hintLabel.frame = CGRectMake(20.0, boxBottom + 18.0, w - 40.0, 44.0);
	_torchButton.frame = CGRectMake(floorf((w - 116.0) * 0.5), h - 58.0, 116.0, 36.0);
}

- (void)viewDidAppear:(BOOL)animated
{
	[super viewDidAppear:animated];
	_didDeliver = NO;
	if (_sessionConfigured && _captureSession != nil && !_captureSession.isRunning) {
		dispatch_async(_sampleQueue, ^{
			if (!self.captureSession.isRunning)
				[self.captureSession startRunning];
		});
	}
}

- (void)viewWillDisappear:(BOOL)animated
{
	[super viewWillDisappear:animated];
	[self setTorchEnabled:NO];
	if (_captureSession != nil && _captureSession.isRunning) {
		dispatch_async(_sampleQueue, ^{
			if (self.captureSession.isRunning)
				[self.captureSession stopRunning];
		});
	}
}

#pragma mark - UI

- (UIView *)makeMaskView
{
	UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
	v.backgroundColor = [UIColor colorWithWhite:0 alpha:0.55];
	v.opaque = NO;
	v.userInteractionEnabled = NO;
	return v;
}

- (void)setupOverlayUI
{
	_maskTop = [self makeMaskView];
	_maskBottom = [self makeMaskView];
	_maskLeft = [self makeMaskView];
	_maskRight = [self makeMaskView];
	[self.view addSubview:_maskTop];
	[self.view addSubview:_maskBottom];
	[self.view addSubview:_maskLeft];
	[self.view addSubview:_maskRight];

	NSMutableArray *corners = [NSMutableArray arrayWithCapacity:8];
	for (NSInteger i = 0; i < 8; i++) {
		UIView *c = [[UIView alloc] initWithFrame:CGRectZero];
		c.backgroundColor = MHColorBlueLight;
		c.opaque = YES;
		c.userInteractionEnabled = NO;
		[self.view addSubview:c];
		[corners addObject:c];
	}
	_cornerViews = corners;

	_hintLabel = [[UILabel alloc] initWithFrame:CGRectMake(20.0, 316.0, 280.0, 44.0)];
	_hintLabel.backgroundColor = [UIColor clearColor];
	_hintLabel.textColor = [UIColor whiteColor];
	_hintLabel.font = [UIFont systemFontOfSize:13.5];
	_hintLabel.textAlignment = NSTextAlignmentCenter;
	_hintLabel.numberOfLines = 2;
	_hintLabel.text = @"将 API Key 二维码对准取景框\n支持纯文本 / JSON / URL / KEY=VALUE";
	[self.view addSubview:_hintLabel];

	_torchButton = [UIButton buttonWithType:UIButtonTypeCustom];
	_torchButton.frame = CGRectMake(102.0, 380.0, 116.0, 36.0);
	[_torchButton setTitle:@"打开手电筒" forState:UIControlStateNormal];
	[_torchButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
	_torchButton.titleLabel.font = [UIFont systemFontOfSize:13.5];
	_torchButton.backgroundColor = MHColorHexAlpha(0x000000, 0.55);
	_torchButton.layer.borderColor = MHColorHexAlpha(0xFFFFFF, 0.5).CGColor;
	_torchButton.layer.borderWidth = 1.0;
	[_torchButton addTarget:self action:@selector(toggleTorch:) forControlEvents:UIControlEventTouchUpInside];
	_torchButton.hidden = YES;
	[self.view addSubview:_torchButton];
}

#pragma mark - Camera

- (void)setupCaptureSession
{
	if (_quirc == NULL || _qrCode == NULL || _qrData == NULL) {
		_hintLabel.text = @"解码器初始化失败";
		return;
	}

	AVCaptureDevice *device = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
	if (device == nil) {
		_hintLabel.text = @"当前设备未检测到可用相机";
		return;
	}

	NSError *error = nil;
	AVCaptureDeviceInput *input = [AVCaptureDeviceInput deviceInputWithDevice:device error:&error];
	if (input == nil) {
		MHLog(@"QR 相机输入创建失败: %@", error.localizedDescription);
		_hintLabel.text = @"无法打开相机";
		return;
	}

	if ([device lockForConfiguration:NULL]) {
		if ([device isFocusModeSupported:AVCaptureFocusModeContinuousAutoFocus])
			device.focusMode = AVCaptureFocusModeContinuousAutoFocus;
		if ([device isExposureModeSupported:AVCaptureExposureModeContinuousAutoExposure])
			device.exposureMode = AVCaptureExposureModeContinuousAutoExposure;
		[device unlockForConfiguration];
	}

	AVCaptureSession *session = [[AVCaptureSession alloc] init];
	if ([session canSetSessionPreset:AVCaptureSessionPreset640x480]) {
		session.sessionPreset = AVCaptureSessionPreset640x480;
	} else if ([session canSetSessionPreset:AVCaptureSessionPresetMedium]) {
		session.sessionPreset = AVCaptureSessionPresetMedium;
	}

	if (![session canAddInput:input]) {
		_hintLabel.text = @"相机输入不可用";
		return;
	}
	[session addInput:input];

	AVCaptureVideoDataOutput *output = [[AVCaptureVideoDataOutput alloc] init];
	output.alwaysDiscardsLateVideoFrames = YES;
	// 420f/420v 的 plane 0 本身就是 8-bit 亮度灰度图，零色彩转换开销。
	output.videoSettings = @{
		(id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
	};
	[output setSampleBufferDelegate:self queue:_sampleQueue];

	if (![session canAddOutput:output]) {
		_hintLabel.text = @"无法创建视频数据输出";
		return;
	}
	[session addOutput:output];

	AVCaptureConnection *conn = [output connectionWithMediaType:AVMediaTypeVideo];
	if (conn != nil && [conn isVideoOrientationSupported])
		conn.videoOrientation = AVCaptureVideoOrientationPortrait;

	_videoDevice = device;
	_videoOutput = output;
	_captureSession = session;
	_sessionConfigured = YES;

	_previewLayer = [AVCaptureVideoPreviewLayer layerWithSession:session];
	_previewLayer.videoGravity = AVLayerVideoGravityResizeAspectFill;
	_previewLayer.frame = self.view.bounds;
	[self.view.layer insertSublayer:_previewLayer atIndex:0];

	_torchButton.hidden = ![device hasTorch];
}

#pragma mark - Actions

- (void)cancelTapped:(id)sender
{
	[self setTorchEnabled:NO];
	if ([self.delegate respondsToSelector:@selector(qrScannerDidCancel:)])
		[self.delegate qrScannerDidCancel:self];
}

- (void)toggleTorch:(id)sender
{
	[self setTorchEnabled:!_torchOn];
}

- (void)setTorchEnabled:(BOOL)enabled
{
	if (_videoDevice == nil || ![_videoDevice hasTorch])
		return;
	if ([_videoDevice lockForConfiguration:NULL]) {
		if (enabled && [_videoDevice isTorchModeSupported:AVCaptureTorchModeOn]) {
			_videoDevice.torchMode = AVCaptureTorchModeOn;
			_torchOn = YES;
		} else if (!enabled && [_videoDevice isTorchModeSupported:AVCaptureTorchModeOff]) {
			_videoDevice.torchMode = AVCaptureTorchModeOff;
			_torchOn = NO;
		}
		[_videoDevice unlockForConfiguration];
	}
	[_torchButton setTitle:(_torchOn ? @"关闭手电筒" : @"打开手电筒")
		forState:UIControlStateNormal];
}

#pragma mark - AVCaptureVideoDataOutputSampleBufferDelegate

- (void)captureOutput:(AVCaptureOutput *)captureOutput
	didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer
	fromConnection:(AVCaptureConnection *)connection
{
	if (_didDeliver || _quirc == NULL || _qrCode == NULL || _qrData == NULL)
		return;

	CVImageBufferRef imageBuffer = CMSampleBufferGetImageBuffer(sampleBuffer);
	if (imageBuffer == NULL)
		return;

	if (CVPixelBufferLockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess)
		return;

	size_t planeCount = CVPixelBufferGetPlaneCount(imageBuffer);
	uint8_t *src = NULL;
	size_t width = 0;
	size_t height = 0;
	size_t bytesPerRow = 0;

	if (planeCount > 0) {
		src = (uint8_t *)CVPixelBufferGetBaseAddressOfPlane(imageBuffer, 0);
		width = CVPixelBufferGetWidthOfPlane(imageBuffer, 0);
		height = CVPixelBufferGetHeightOfPlane(imageBuffer, 0);
		bytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(imageBuffer, 0);
	} else {
		src = (uint8_t *)CVPixelBufferGetBaseAddress(imageBuffer);
		width = CVPixelBufferGetWidth(imageBuffer);
		height = CVPixelBufferGetHeight(imageBuffer);
		bytesPerRow = CVPixelBufferGetBytesPerRow(imageBuffer);
	}

	if (src == NULL || width < 32 || height < 32 || bytesPerRow < width) {
		CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
		return;
	}

	int w = (int)width;
	int h = (int)height;
	if (w != _lastWidth || h != _lastHeight) {
		if (quirc_resize(_quirc, w, h) < 0) {
			CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);
			return;
		}
		_lastWidth = w;
		_lastHeight = h;
	}

	uint8_t *dst = quirc_begin(_quirc, NULL, NULL);
	for (int y = 0; y < h; y++) {
		memcpy(dst + (size_t)y * (size_t)w, src + (size_t)y * bytesPerRow, (size_t)w);
	}
	CVPixelBufferUnlockBaseAddress(imageBuffer, kCVPixelBufferLock_ReadOnly);

	quirc_end(_quirc);

	int count = quirc_count(_quirc);
	for (int i = 0; i < count; i++) {
		quirc_extract(_quirc, i, _qrCode);
		quirc_decode_error_t err = quirc_decode(_qrCode, _qrData);
		if (err == QUIRC_ERROR_DATA_ECC) {
			// ISO 18004:2015 镜像二维码兜底
			quirc_flip(_qrCode);
			err = quirc_decode(_qrCode, _qrData);
		}
		if (err != QUIRC_SUCCESS || _qrData->payload_len <= 0)
			continue;

		NSString *payload = [[NSString alloc] initWithBytes:_qrData->payload
			length:(NSUInteger)_qrData->payload_len
			encoding:NSUTF8StringEncoding];
		if (payload == nil) {
			payload = [[NSString alloc] initWithBytes:_qrData->payload
				length:(NSUInteger)_qrData->payload_len
				encoding:NSISOLatin1StringEncoding];
		}
		if ([payload length] == 0)
			continue;

		_didDeliver = YES;

		// 不在日志里打印明文 payload，避免泄露 API Key。
		MHLog(@"QR 解码成功: len=%lu", (unsigned long)[payload length]);

		__weak MHQRScannerViewController *weakSelf = self;
		dispatch_async(dispatch_get_main_queue(), ^{
			// 切回主队列停流，避免在视频回调队列直接 stopRunning 引起旧版 AVFoundation 偶发卡死。
			MHQRScannerViewController *ss = weakSelf;
			if (ss == nil)
				return;
			AudioServicesPlaySystemSound(kSystemSoundID_Vibrate);
			if (ss.captureSession != nil && ss.captureSession.isRunning)
				[ss.captureSession stopRunning];
			[ss setTorchEnabled:NO];
			if ([ss.delegate respondsToSelector:@selector(qrScanner:didScanString:)])
				[ss.delegate qrScanner:ss didScanString:payload];
		});
		break;
	}
}

@end
