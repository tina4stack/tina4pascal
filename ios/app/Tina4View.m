#import "Tina4View.h"
#import "tina4.h"
#import <MobileCoreServices/MobileCoreServices.h>
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

@interface Tina4View () <UIImagePickerControllerDelegate,
                         UINavigationControllerDelegate,
                         UIDocumentPickerDelegate,
                         AVCaptureMetadataOutputObjectsDelegate,
                         AVAudioPlayerDelegate>
@property (strong, nonatomic) CADisplayLink *fling;
@property (strong, nonatomic) NSTimer *caret;
@property (strong, nonatomic) CADisplayLink *pump;   // redraws while HTTP is in flight
@property (strong, nonatomic) CADisplayLink *sheepLink;  // ThreePascal demo: drives the walking ram every frame
// Set only by -tick when it invalidates the previous animation bounds. It lets
// drawRect select the engine's region painter without ever using it for a
// scroll/layout/input repaint that happened to be coalesced with that frame.
@property (assign, nonatomic) BOOL animationRegionPending;
// native <barcode-scanner>: one AVCaptureSession with a metadata (QR/barcode)
// output + a preview layer, positioned over the engine's scanner box each frame.
@property (strong, nonatomic) AVCaptureSession *scanSession;
@property (strong, nonatomic) AVCaptureVideoPreviewLayer *scanPreview;
@property (strong, nonatomic) UIView *scanView;
@property (assign, nonatomic) int scanIndex;
@property (assign, nonatomic) BOOL scanStarting;
@property (assign, nonatomic) NSTimeInterval scanLastAt;
// native <camera-view> (embed kind 4): a live preview with NO decoder — the
// un-decoded sibling of the scanner, for a monitor/feed. Same overlay model.
@property (strong, nonatomic) AVCaptureSession *camSession;
@property (strong, nonatomic) AVCaptureVideoPreviewLayer *camPreview;
@property (strong, nonatomic) UIView *camView;
@property (assign, nonatomic) int camIndex;
@property (assign, nonatomic) BOOL camStarting;
@property (copy,   nonatomic) NSString *camFacing;
// native <video> overlays, keyed by source URL. Each is a full AVPlayerViewController
// (native play/pause/scrub/fullscreen controls), positioned over the engine's black
// poster box each frame (see -syncVideos:).
@property (strong, nonatomic) NSMutableDictionary<NSString *, AVPlayerViewController *> *videoControllers;
@property (strong, nonatomic) NSMutableDictionary<NSString *, id> *videoLoopObservers;
@property (strong, nonatomic) NSMutableDictionary<NSString *, NSNumber *> *videoFlags;   // bit0 controls·1 autoplay·2 loop·3 muted
// native <recorder>: mic capture to an AAC .m4a in the temp dir
@property (strong, nonatomic) AVAudioRecorder *audioRecorder;
@property (strong, nonatomic) NSString *audioRecPath;
@property (strong, nonatomic) NSTimer *levelTimer;   // E1: drives the live VU meter while recording
// engine-drawn <audio controls>: one AVAudioPlayer for the clip the user toggled,
// with a display link pushing the elapsed fraction back so the bar advances.
@property (strong, nonatomic) AVAudioPlayer *audioPlayer;
@property (strong, nonatomic) NSString *audioSrc;          // src currently loaded (for resume)
@property (strong, nonatomic) CADisplayLink *audioTick;    // progress pump while playing
@property (strong, nonatomic) UITapGestureRecognizer *canvasTap;
@end

@implementation Tina4View

// The HTML renderer is the primary interactive surface. Native media views
// are the only subviews that should consume touches; stale/transparent helper
// subviews must not create dead regions over the canvas.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    if (hit == self) return self;
    if ((self.scanView && (hit == self.scanView || [hit isDescendantOfView:self.scanView])) ||
        (self.camView && (hit == self.camView || [hit isDescendantOfView:self.camView])))
        return hit;
    for (NSString *src in self.videoControllers) {
        UIView *video = self.videoControllers[src].view;
        if (hit == video || [hit isDescendantOfView:video]) return hit;
    }
    return self;
}

void tina4_ios_open_url(const char *url) {
    if (url == NULL || url[0] == '\0') return;
    NSString *value = [NSString stringWithUTF8String:url];
    if (value.length == 0) return;
    NSURL *target = [NSURL URLWithString:value];
    if (!target) return;
    NSLog(@"[Tina4Link] request %@", value);
    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIApplication sharedApplication] openURL:target
                                           options:@{}
                                 completionHandler:^(BOOL opened) {
            NSLog(@"[Tina4Link] %@ %@", opened ? @"opened" : @"rejected", value);
        }];
    });
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.contentMode = UIViewContentModeRedraw;   // redraw on resize/rotate
        // native results that change the page (App Store purchases) ask for a repaint
        [[NSNotificationCenter defaultCenter] addObserverForName:@"Tina4Redraw" object:nil
            queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *n) { [self setNeedsDisplay]; }];
        self.multipleTouchEnabled = NO;
        self.clipsToBounds = YES;                      // keep video views inside the view
        self.canvasTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(canvasTapRecognized:)];
        self.canvasTap.cancelsTouchesInView = YES;
        [self addGestureRecognizer:self.canvasTap];
        _videoControllers = [NSMutableDictionary dictionary];
        _videoLoopObservers = [NSMutableDictionary dictionary];
        _videoFlags = [NSMutableDictionary dictionary];
        // a playback audio session so <video> actually starts (even muted)
        [[AVAudioSession sharedInstance] setCategory:AVAudioSessionCategoryPlayback
                                                error:nil];
        [[AVAudioSession sharedInstance] setActive:YES error:nil];
        // the engine paints the safe area; the status-bar / home-indicator strips
        // outside it show this colour — match the page background (--paper)
        self.backgroundColor = [UIColor colorWithRed:0.984 green:0.980 blue:0.969 alpha:1.0];
        [[NSNotificationCenter defaultCenter] addObserver:self
                                                 selector:@selector(tina4LocationReady:)
                                                     name:@"Tina4LocationReady"
                                                   object:nil];
        // ThreePascal demo: drive the walking ram continuously (the scene renders
        // in pure software into the drawRect context, so we just need a steady
        // vsync-paced setNeedsDisplay).
        // (sheep demo display-link disabled — rendering the HTML shadow test instead)
    }
    return self;
}

- (void)canvasTapRecognized:(UITapGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateRecognized) return;
    CGPoint p = [gesture locationInView:self];
    UIEdgeInsets s = self.safeAreaInsets;
    int opened = tina4_open_link_at(p.x - s.left, p.y - s.top);
    NSLog(@"[Tina4Link] gesture hit-test x=%.1f y=%.1f opened=%d", p.x - s.left, p.y - s.top, opened);
    if (opened) {
        [self setNeedsDisplay];
        return;
    }
    int r = tina4_touch(1, p.x - s.left, p.y - s.top);
    NSLog(@"[Tina4Touch] gesture tap x=%.1f y=%.1f result=%d", p.x - s.left, p.y - s.top, r);
    [self setNeedsDisplay];
    if (r != TINA_SHOW_KBD && tina4_focus_kind() == 0) [self hideKeyboard];
}

- (void)tina4LocationReady:(NSNotification *)note {
    [self setNeedsDisplay];
}

- (void)dealloc {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                      name:@"Tina4LocationReady"
                                                    object:nil];
}

- (void)sheepTick { [self setNeedsDisplay]; }

- (void)loadHTML:(NSString *)html {
    // resolve a relative <img src="assets/…"> against the app bundle (where the
    // project's assets are bundled) — the iOS analogue of Android's asset base.
    tina4_set_asset_base([[NSBundle mainBundle] resourcePath].UTF8String);
    // app data (the key-value store) lives in Application Support: kept across
    // launches and updates, backed up, never shown in the Files app.
    NSString *data = [NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory,
                                                          NSUserDomainMask, YES) firstObject];
    if (data) tina4_set_data_dir(data.UTF8String);
    tina4_set_html(html.UTF8String);
    [self setNeedsDisplay];
}

// ---- drawing -----------------------------------------------------------

- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    // Keep content out from under the status bar / notch / home indicator:
    // shift the engine's origin into the safe area and hand it the inset size.
    // (Touches are un-inset by the same amount in -send:touches:.)
    UIEdgeInsets s = self.safeAreaInsets;
    tina4_set_safe_area(s.top, s.right, s.bottom, s.left);
    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx, s.left, s.top);
    // A drawRect context is top-left / y-down and in POINTS, matching the
    // engine's CSS-px space — so hand it points and density 1.
    int w = (int)(self.bounds.size.width  - s.left - s.right);
    int h = (int)(self.bounds.size.height - s.top  - s.bottom);
    // UIKit retains pixels outside a setNeedsDisplayInRect: region. Use the
    // matching engine paint path only for an animation region we scheduled
    // ourselves. A coalesced full invalidation (scroll/layout/input) must keep
    // using TinaFrame, even if it arrived alongside a previous animation tick.
    if (self.animationRegionPending && !CGRectContainsRect(rect, self.bounds))
        tina4_frame_region(ctx, w, h, 1.0f);
    else
        tina4_frame(ctx, w, h, 1.0f);
    self.animationRegionPending = NO;
    CGContextRestoreGState(ctx);
    // overlay/position native <video> players over their poster boxes. Do this
    // OFF the drawRect pass — mutating the layer tree (addSublayer) inside
    // drawRect is unreliable — so hop to the next main-loop turn.
    dispatch_async(dispatch_get_main_queue(), ^{ [self syncVideos:s]; [self syncScanner:s]; [self syncCamera:s]; });
    // keep animating on-screen time-driven content (<lottie>) without needing a
    // fling — the display link paces itself and -tick repaints only the animated
    // region (setNeedsDisplayInRect).
    if (tina4_anim_active() && !self.fling) [self startFling];
    // autofocus: the engine parses on the first frame, so poll here
    if (tina4_wants_keyboard()) [self showKeyboard];
    // a frame may have kicked off remote <img> downloads — keep repainting until
    // they arrive (no touch needed on page load).
    if (tina4_ios_images_pending() > 0) [self startPump];
}

// ---- native <video> overlays ------------------------------------------
// The engine lays out each <video> as a sized black poster box and reports its
// screen rect + source. We keep one AVPlayerLayer per source, position it over
// the poster (offset into the safe area like the engine's content), and reuse
// it across frames so scrolling just repositions — no reload.

// AVPlayerItem became ready (or failed) — start playback for its controller.
- (void)observeValueForKeyPath:(NSString *)keyPath ofObject:(id)object
                        change:(NSDictionary *)change context:(void *)context {
    if (![keyPath isEqualToString:@"status"] || ![object isKindOfClass:[AVPlayerItem class]]) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    AVPlayerItem *item = (AVPlayerItem *)object;
    if (item.status == AVPlayerItemStatusReadyToPlay) {
        for (NSString *src in self.videoControllers) {
            AVPlayerViewController *vc = self.videoControllers[src];
            if (vc.player.currentItem == item) {
                // autoplay only when the <video> has the `autoplay` attribute
                if ((self.videoFlags[src].intValue & 2) != 0) [vc.player play];
                break;
            }
        }
    } else if (item.status == AVPlayerItemStatusFailed) {
        NSLog(@"[tina4] video item failed: %@", item.error);
    }
}

- (void)syncVideos:(UIEdgeInsets)s {
    int n = tina4_embed_count();
    NSMutableSet<NSString *> *live = [NSMutableSet set];
    for (int i = 0; i < n; i++) {
        if (tina4_embed_kind(i) >= 2) continue;   // video/audio only — not scanner/3d/camera/iframe
        char buf[2048];
        int len = tina4_embed_src(i, buf, (int)sizeof(buf));
        if (len <= 0) continue;
        NSString *src = [NSString stringWithUTF8String:buf];
        float x = 0, y = 0, w = 0, h = 0;
        tina4_embed_rect(i, &x, &y, &w, &h);
        if (w <= 0 || h <= 0) continue;
        [live addObject:src];

        AVPlayerViewController *vc = self.videoControllers[src];
        if (!vc) {
            // a local file path (the <recorder> hands back a temp-dir .m4a) needs
            // fileURLWithPath; only http(s)/other schemes go through URLWithString
            NSURL *url = [src hasPrefix:@"/"] ? [NSURL fileURLWithPath:src]
                                              : [NSURL URLWithString:src];
            if (!url) continue;
            int flags = tina4_embed_flags(i);   // 1 controls·2 autoplay·4 loop·8 muted
            BOOL wantControls = (flags & 1) != 0;
            BOOL wantLoop     = (flags & 4) != 0;
            BOOL wantMuted    = (flags & 8) != 0;
            self.videoFlags[src] = @(flags);
            AVPlayer *player = [AVPlayer playerWithURL:url];
            player.muted = wantMuted;           // honor the `muted` attribute
            player.allowsExternalPlayback = NO; // keep video on-device (don't AirPlay it away)
            vc = [[AVPlayerViewController alloc] init];
            vc.player = player;
            vc.showsPlaybackControls = wantControls;   // honor the `controls` attribute
            vc.videoGravity = AVLayerVideoGravityResizeAspect;
            vc.view.backgroundColor = [UIColor blackColor];
            if (self.host) [self.host addChildViewController:vc];
            [self addSubview:vc.view];
            if (self.host) [vc didMoveToParentViewController:self.host];
            self.videoControllers[src] = vc;
            // autoplay happens on the status→ready KVO (below) only if `autoplay`
            [player.currentItem addObserver:self forKeyPath:@"status"
                                    options:NSKeyValueObservingOptionNew context:NULL];
            // loop: rewind on end, only if the `loop` attribute is present
            if (wantLoop) {
                __weak AVPlayer *wplayer = player;
                id obs = [[NSNotificationCenter defaultCenter]
                    addObserverForName:AVPlayerItemDidPlayToEndTimeNotification
                                object:player.currentItem
                                 queue:[NSOperationQueue mainQueue]
                            usingBlock:^(NSNotification *note) {
                                [wplayer seekToTime:kCMTimeZero];
                                [wplayer play];
                            }];
                self.videoLoopObservers[src] = obs;
            }
        }
        // reposition to track scroll (no implicit animation)
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        vc.view.frame = CGRectMake(x + s.left, y + s.top, w, h);
        [CATransaction commit];
    }
    // tear down controllers whose <video> is no longer laid out
    NSMutableArray<NSString *> *dead = [NSMutableArray array];
    for (NSString *src in self.videoControllers)
        if (![live containsObject:src]) [dead addObject:src];
    for (NSString *src in dead) {
        AVPlayerViewController *vc = self.videoControllers[src];
        [vc.player pause];
        @try { [vc.player.currentItem removeObserver:self forKeyPath:@"status"]; } @catch (__unused id e) {}
        [vc willMoveToParentViewController:nil];
        [vc.view removeFromSuperview];
        [vc removeFromParentViewController];
        id obs = self.videoLoopObservers[src];
        if (obs) [[NSNotificationCenter defaultCenter] removeObserver:obs];
        [self.videoLoopObservers removeObjectForKey:src];
        [self.videoControllers removeObjectForKey:src];
        [self.videoFlags removeObjectForKey:src];
    }
}

// ---- native <barcode-scanner> (AVFoundation live scan) ----------------
// The engine lays out the scanner as a black box (embed kind 2) and reports its
// rect + requested symbologies. We run one AVCaptureSession with a metadata
// output, show a live preview over the box, and on a decode call
// tina4_scan_result(index, value, format) — the engine fires onscan + fills the
// element named by result="#id". iOS does QR/EAN/Code128 natively (no zbar).

- (AVMetadataObjectType)fmtName:(AVMetadataObjectType)t { return t; }

- (NSArray<AVMetadataObjectType> *)metaTypesFor:(NSString *)formats
                                       available:(NSArray<AVMetadataObjectType> *)avail {
    NSString *f = [formats lowercaseString];
    if (f.length == 0) return avail;                 // '' = every supported symbology
    NSMutableArray *want = [NSMutableArray array];
    void (^add)(NSString *, AVMetadataObjectType) = ^(NSString *key, AVMetadataObjectType t){
        if ([f containsString:key] && [avail containsObject:t]) [want addObject:t];
    };
    add(@"qr",      AVMetadataObjectTypeQRCode);
    add(@"ean13",   AVMetadataObjectTypeEAN13Code);
    add(@"ean8",    AVMetadataObjectTypeEAN8Code);
    add(@"code128", AVMetadataObjectTypeCode128Code);
    add(@"code39",  AVMetadataObjectTypeCode39Code);
    add(@"code93",  AVMetadataObjectTypeCode93Code);
    add(@"upce",    AVMetadataObjectTypeUPCECode);
    add(@"pdf417",  AVMetadataObjectTypePDF417Code);
    add(@"aztec",   AVMetadataObjectTypeAztecCode);
    add(@"datamatrix", AVMetadataObjectTypeDataMatrixCode);
    return want.count ? want : avail;
}

- (void)setupScannerForIndex:(int)idx {
    if (self.scanStarting || self.scanSession) return;
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (st == AVAuthorizationStatusNotDetermined) {
        self.scanStarting = YES;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.scanStarting = NO;
                if (granted) { [self setNeedsDisplay]; }   // re-enter syncScanner with access
            });
        }];
        return;
    }
    if (st != AVAuthorizationStatusAuthorized) return;      // denied — leave the black box

    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev) return;
    NSError *err = nil;
    AVCaptureDeviceInput *in = [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err];
    if (!in) return;
    AVCaptureSession *sess = [[AVCaptureSession alloc] init];
    if ([sess canAddInput:in]) [sess addInput:in]; else return;
    AVCaptureMetadataOutput *out = [[AVCaptureMetadataOutput alloc] init];
    if ([sess canAddOutput:out]) [sess addOutput:out]; else return;
    [out setMetadataObjectsDelegate:self queue:dispatch_get_main_queue()];
    char fb[256] = {0}; tina4_embed_formats(idx, fb, (int)sizeof(fb));
    out.metadataObjectTypes = [self metaTypesFor:[NSString stringWithUTF8String:fb]
                                       available:out.availableMetadataObjectTypes];

    AVCaptureVideoPreviewLayer *prev = [AVCaptureVideoPreviewLayer layerWithSession:sess];
    prev.videoGravity = AVLayerVideoGravityResizeAspectFill;
    UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
    v.backgroundColor = [UIColor blackColor];
    v.clipsToBounds = YES;
    [v.layer addSublayer:prev];
    [self addSubview:v];
    self.scanSession = sess; self.scanPreview = prev; self.scanView = v; self.scanIndex = idx;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [sess startRunning]; });
}

- (void)applyTorch:(BOOL)on {
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];
    if (!dev || !dev.hasTorch || !dev.isTorchAvailable) return;
    if (dev.torchMode == (on ? AVCaptureTorchModeOn : AVCaptureTorchModeOff)) return;
    if ([dev lockForConfiguration:NULL]) {
        @try { dev.torchMode = on ? AVCaptureTorchModeOn : AVCaptureTorchModeOff; }
        @catch (__unused id e) {}
        [dev unlockForConfiguration];
    }
}

- (void)teardownScanner {
    if (!self.scanSession) return;
    [self applyTorch:NO];
    AVCaptureSession *sess = self.scanSession;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [sess stopRunning]; });
    [self.scanView removeFromSuperview];
    self.scanView = nil; self.scanPreview = nil; self.scanSession = nil; self.scanIndex = -1;
}

- (void)syncScanner:(UIEdgeInsets)s {
    int n = tina4_embed_count();
    int found = -1; float x = 0, y = 0, w = 0, h = 0;
    for (int i = 0; i < n; i++) {
        if (tina4_embed_kind(i) == 2) { found = i; tina4_embed_rect(i, &x, &y, &w, &h); break; }
    }
    if (found < 0) { [self teardownScanner]; return; }
    if (w <= 0 || h <= 0) return;
    if (!self.scanSession) { [self setupScannerForIndex:found]; }
    self.scanIndex = found;
    if (!self.scanView) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.scanView.frame = CGRectMake(x + s.left, y + s.top, w, h);
    self.scanPreview.frame = self.scanView.bounds;
    [CATransaction commit];
    [self applyTorch:(tina4_embed_flags(found) & 1) != 0];   // torch attribute → flash
}

// ---- native <camera-view> (live preview, no decoder) ------------------
// The engine lays out the camera-view as a black box (embed kind 4) and reports
// its rect + `facing` (front/back). We run one AVCaptureSession with just a
// camera input + preview layer (no metadata output), positioned over the box.

- (AVCaptureDevice *)cameraForFacing:(NSString *)facing {
    AVCaptureDevicePosition pos = [[facing lowercaseString] isEqualToString:@"front"]
        ? AVCaptureDevicePositionFront : AVCaptureDevicePositionBack;
    AVCaptureDevice *dev = [AVCaptureDevice defaultDeviceWithDeviceType:AVCaptureDeviceTypeBuiltInWideAngleCamera
                                                             mediaType:AVMediaTypeVideo
                                                              position:pos];
    if (!dev) dev = [AVCaptureDevice defaultDeviceWithMediaType:AVMediaTypeVideo];  // fallback
    return dev;
}

- (void)setupCameraForIndex:(int)idx facing:(NSString *)facing {
    if (self.camStarting || self.camSession) return;
    AVAuthorizationStatus st = [AVCaptureDevice authorizationStatusForMediaType:AVMediaTypeVideo];
    if (st == AVAuthorizationStatusNotDetermined) {
        self.camStarting = YES;
        [AVCaptureDevice requestAccessForMediaType:AVMediaTypeVideo completionHandler:^(BOOL granted) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.camStarting = NO;
                if (granted) { [self setNeedsDisplay]; }   // re-enter syncCamera with access
            });
        }];
        return;
    }
    if (st != AVAuthorizationStatusAuthorized) return;      // denied — leave the black box

    AVCaptureDevice *dev = [self cameraForFacing:facing];
    if (!dev) return;
    NSError *err = nil;
    AVCaptureDeviceInput *in = [AVCaptureDeviceInput deviceInputWithDevice:dev error:&err];
    if (!in) return;
    AVCaptureSession *sess = [[AVCaptureSession alloc] init];
    if ([sess canAddInput:in]) [sess addInput:in]; else return;

    AVCaptureVideoPreviewLayer *prev = [AVCaptureVideoPreviewLayer layerWithSession:sess];
    prev.videoGravity = AVLayerVideoGravityResizeAspectFill;
    UIView *v = [[UIView alloc] initWithFrame:CGRectZero];
    v.backgroundColor = [UIColor blackColor];
    v.clipsToBounds = YES;
    [v.layer addSublayer:prev];
    [self addSubview:v];
    self.camSession = sess; self.camPreview = prev; self.camView = v;
    self.camIndex = idx; self.camFacing = facing;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [sess startRunning]; });
}

- (void)teardownCamera {
    if (!self.camSession) return;
    AVCaptureSession *sess = self.camSession;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{ [sess stopRunning]; });
    [self.camView removeFromSuperview];
    self.camView = nil; self.camPreview = nil; self.camSession = nil;
    self.camIndex = -1; self.camFacing = nil;
}

- (void)syncCamera:(UIEdgeInsets)s {
    int n = tina4_embed_count();
    int found = -1; float x = 0, y = 0, w = 0, h = 0;
    for (int i = 0; i < n; i++) {
        if (tina4_embed_kind(i) == 4) { found = i; tina4_embed_rect(i, &x, &y, &w, &h); break; }
    }
    if (found < 0) { [self teardownCamera]; return; }
    if (w <= 0 || h <= 0) return;
    // facing lives in the embed's "formats" slot (set by the engine for kind 4)
    char fb[32] = {0}; tina4_embed_formats(found, fb, (int)sizeof(fb));
    NSString *facing = [NSString stringWithUTF8String:fb];
    if (facing.length == 0) facing = @"back";
    // a facing change restarts the session on the other camera
    if (self.camSession && self.camFacing && ![self.camFacing isEqualToString:facing]) [self teardownCamera];
    if (!self.camSession) { [self setupCameraForIndex:found facing:facing]; }
    self.camIndex = found;
    if (!self.camView) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.camView.frame = CGRectMake(x + s.left, y + s.top, w, h);
    self.camPreview.frame = self.camView.bounds;
    [CATransaction commit];
}

- (void)captureOutput:(AVCaptureOutput *)output
    didOutputMetadataObjects:(NSArray<__kindof AVMetadataObject *> *)objs
              fromConnection:(AVCaptureConnection *)connection {
    if (objs.count == 0) return;
    AVMetadataMachineReadableCodeObject *m =
        (AVMetadataMachineReadableCodeObject *)objs.firstObject;
    if (![m isKindOfClass:[AVMetadataMachineReadableCodeObject class]]) return;
    NSString *val = m.stringValue;
    if (val.length == 0) return;
    NSTimeInterval now = CACurrentMediaTime();
    if (now - self.scanLastAt < 1.5) return;               // debounce repeated reads
    self.scanLastAt = now;
    tina4_scan_result(self.scanIndex, (char *)val.UTF8String, (char *)m.type.UTF8String);
    [self setNeedsDisplay];                                 // relayout to show result="#id"
}

// ---- touch → engine ----------------------------------------------------

- (void)send:(int)action touches:(NSSet<UITouch *> *)touches {
    CGPoint p = [[touches anyObject] locationInView:self];
    UIEdgeInsets s = self.safeAreaInsets;   // match the drawRect inset
    NSLog(@"[Tina4Touch] action=%d x=%.1f y=%.1f safeTop=%.1f", action, p.x - s.left, p.y - s.top, s.top);
    if (action == 1) {
        int opened = tina4_open_link_at(p.x - s.left, p.y - s.top);
        NSLog(@"[Tina4Link] hit-test x=%.1f y=%.1f opened=%d", p.x - s.left, p.y - s.top, opened);
        if (opened) {
            [self setNeedsDisplay];
            return;
        }
    }
    int r = tina4_touch(action, p.x - s.left, p.y - s.top);
    if (r == TINA_SHOW_KBD)      [self showKeyboard];
    else if (r == TINA_FLING)    [self startFling];
    else if (r == TINA_PICK_FILE)[self pickFile];
    else if (r == TINA_CAPTURE)  [self capturePhoto];
    else if (r == TINA_RECORD_START) [self startRecording];
    else if (r == TINA_RECORD_STOP)  [self stopRecording];
    else if (r == TINA_AUDIO_TOGGLE) [self toggleAudio];
    // deterministic keyboard: up only while a text field is focused
    if (r != TINA_SHOW_KBD && tina4_focus_kind() == 0) [self hideKeyboard];
    [self setNeedsDisplay];
    // On touch-DOWN paint synchronously so the :active press colour actually
    // shows: a quick tap's down+up would otherwise coalesce into one frame and
    // the pressed state would never render.
    if (action == 0) [self.layer displayIfNeeded];
    // a tap may have kicked off an HTTP request (onclick → Http:Get); keep
    // redrawing until the async reply is pumped in, so it isn't "stuck" on
    // Loading until the next touch.
    if (tina4_http_pending() > 0) [self startPump];
}

// ---- HTTP pump: light redraw loop while a request is in flight ---------
- (void)startPump {
    if (self.pump) return;
    self.pump = [CADisplayLink displayLinkWithTarget:self selector:@selector(pumpTick)];
    if (@available(iOS 15.0, *)) self.pump.preferredFrameRateRange = CAFrameRateRangeMake(8, 15, 12);
    else self.pump.preferredFramesPerSecond = 12;
    [self.pump addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)stopPump { [self.pump invalidate]; self.pump = nil; }
- (void)pumpTick {
    [self setNeedsDisplay];               // drawRect drains HttpPump + repaints
    if (tina4_http_pending() == 0 && tina4_ios_images_pending() == 0) [self stopPump];
}

- (void)touchesBegan:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self stopFling]; [self send:0 touches:t]; }
- (void)touchesMoved:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self send:2 touches:t]; }
- (void)touchesEnded:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e { [self send:1 touches:t]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)t withEvent:(UIEvent *)e {
    if (self.canvasTap.state != UIGestureRecognizerStateRecognized) [self send:1 touches:t];
}

// ---- momentum + caret --------------------------------------------------

- (void)startFling {
    [self stopFling];
    self.fling = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick)];
    [self.fling addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}
- (void)stopFling { [self.fling invalidate]; self.fling = nil; }
// The display link that keeps both fling momentum AND <lottie> animation going.
// tina4_tick() returns 0 idle · 1 animation-only · 2 fling (content moving). For an
// animation-only frame, invalidate ONLY the animated region so drawRect: repaints
// just that rect and the layer retains the rest (partial redraw = the iOS win).
- (void)tick {
    int t = tina4_tick();
    if (t == 0) { [self stopFling]; return; }
    float r[4];
    if (t == 1 && tina4_anim_region(&r[0], &r[1], &r[2], &r[3])) {
        self.animationRegionPending = YES;
        UIEdgeInsets s = self.safeAreaInsets;         // region is in engine points; un-inset
        // inflate to match TinaFrameRegion's AA/shadow padding
        [self setNeedsDisplayInRect:CGRectInset(CGRectMake(r[0] + s.left, r[1] + s.top, r[2], r[3]), -4, -4)];
    } else {
        self.animationRegionPending = NO;
        [self setNeedsDisplay];                       // fling / no confined region → full
    }
}

- (void)startCaret {
    [self stopCaret];
    self.caret = [NSTimer scheduledTimerWithTimeInterval:0.5 target:self
        selector:@selector(blink) userInfo:nil repeats:YES];
}
- (void)stopCaret { [self.caret invalidate]; self.caret = nil; }
- (void)blink { if (tina4_blink_caret()) [self setNeedsDisplay]; else [self stopCaret]; }

// ---- keyboard ----------------------------------------------------------

- (BOOL)canBecomeFirstResponder { return YES; }
- (void)showKeyboard { if (![self isFirstResponder]) [self becomeFirstResponder]; [self startCaret]; }
- (void)hideKeyboard { if ([self isFirstResponder]) [self resignFirstResponder]; [self stopCaret]; }

- (BOOL)resignFirstResponder { tina4_blur(); [self stopCaret]; [self setNeedsDisplay]; return [super resignFirstResponder]; }

// UIKeyInput: feed characters to the engine
- (BOOL)hasText { return YES; }
- (void)insertText:(NSString *)text {
    if ([text isEqualToString:@"\n"]) {
        if (tina4_focus_kind() == 2) {
            tina4_key(10);                       // textarea: newline
        } else {                                 // text field: the Return key = Next
            if (tina4_focus_next() == 0) [self hideKeyboard];
            else [self reloadInputViews];        // re-read returnKeyType for the new field
        }
    } else {
        NSUInteger n = text.length, i = 0;
        while (i < n) {
            unichar c = [text characterAtIndex:i++];
            tina4_key((int)c);
        }
    }
    [self setNeedsDisplay];
}
- (void)deleteBackward { tina4_key(8); [self setNeedsDisplay]; }

// textarea wants a return key that inserts a newline; a text field advances.
- (UIReturnKeyType)returnKeyType { return tina4_focus_kind() == 2 ? UIReturnKeyDefault : UIReturnKeyNext; }
- (UIKeyboardType)keyboardType { return UIKeyboardTypeDefault; }
- (UITextAutocorrectionType)autocorrectionType { return UITextAutocorrectionTypeNo; }

// ---- file + camera pickers --------------------------------------------

- (void)pickFile {
    UIDocumentPickerViewController *p = [[UIDocumentPickerViewController alloc]
        initWithDocumentTypes:@[(NSString *)kUTTypeItem] inMode:UIDocumentPickerModeImport];
    p.delegate = self;
    [self.host presentViewController:p animated:YES completion:nil];
}
- (void)documentPicker:(UIDocumentPickerViewController *)c
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    if (urls.count) [self setPickedFile:urls.firstObject.lastPathComponent];
}

- (void)capturePhoto {
    if (![UIImagePickerController isSourceTypeAvailable:UIImagePickerControllerSourceTypeCamera]) return;
    UIImagePickerController *p = [UIImagePickerController new];
    p.sourceType = UIImagePickerControllerSourceTypeCamera;
    p.delegate = self;
    [self.host presentViewController:p animated:YES completion:nil];
}
- (void)imagePickerController:(UIImagePickerController *)picker
    didFinishPickingMediaWithInfo:(NSDictionary<UIImagePickerControllerInfoKey,id> *)info {
    UIImage *img = info[UIImagePickerControllerOriginalImage];
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (!img) return;
    // The camera tags portrait shots with an EXIF orientation; our Core Graphics
    // canvas draws raw pixels and ignores it, so bake the rotation into the
    // pixels (draw upright) before saving.
    if (img.imageOrientation != UIImageOrientationUp) {
        UIGraphicsBeginImageContextWithOptions(img.size, NO, img.scale);
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
        UIImage *fixed = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        if (fixed) img = fixed;
    }
    NSString *dir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
    NSString *path = [dir stringByAppendingPathComponent:
        [NSString stringWithFormat:@"IMG_%.0f.jpg", [NSDate date].timeIntervalSince1970]];
    [UIImageJPEGRepresentation(img, 0.9) writeToFile:path atomically:YES];
    [self setPickedPhoto:path];
}
- (void)imagePickerControllerDidCancel:(UIImagePickerController *)picker {
    [picker dismissViewControllerAnimated:YES completion:nil];
}

- (void)setPickedFile:(NSString *)name { tina4_set_file(name.UTF8String); [self setNeedsDisplay]; }
- (void)setPickedPhoto:(NSString *)path { tina4_set_photo(path.UTF8String); [self setNeedsDisplay]; }

// ---- <recorder>: microphone capture -----------------------------------
// The engine fires TINA_RECORD_START when an idle <recorder> is tapped and
// TINA_RECORD_STOP on the next tap. We record to an AAC .m4a and hand the path
// back with tina4_set_recording (or '' if permission/record fails, which rolls
// the control back to idle). AVAudioSession is the iOS-only bit vs macOS.

// E1: a steady timer repaints the VU meter while recording — the normal render
// loop idles when there's no CSS animation, so the pushed level needs its own tick.
- (void)startLevelTimer {
    [self.levelTimer invalidate];
    self.levelTimer = [NSTimer timerWithTimeInterval:0.05 target:self
        selector:@selector(meterTick) userInfo:nil repeats:YES];
    // common modes so it keeps ticking during scrolling/touch tracking too
    [[NSRunLoop mainRunLoop] addTimer:self.levelTimer forMode:NSRunLoopCommonModes];
}
- (void)stopLevelTimer {
    [self.levelTimer invalidate]; self.levelTimer = nil;
    tina4_set_audio_level(0.0f); [self setNeedsDisplay];   // settle the bar to zero
}
- (void)meterTick {
    if (!self.audioRecorder) { [self stopLevelTimer]; return; }
    [self.audioRecorder updateMeters];
    float db = [self.audioRecorder averagePowerForChannel:0];  // ~ -160 (silence) .. 0 (max)
    float lvl = (db + 50.0f) / 50.0f;                          // map -50..0 dB → 0..1
    if (lvl < 0) lvl = 0; else if (lvl > 1) lvl = 1;
    tina4_set_audio_level(lvl);
    [self setNeedsDisplay];
}

- (void)startRecording {
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryPlayAndRecord error:nil];
    [sess setActive:YES error:nil];
    // record only after the mic permission is granted (first run shows the prompt)
    [sess requestRecordPermission:^(BOOL granted) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!granted) { tina4_set_recording(""); [self setNeedsDisplay]; return; }
            NSString *dir = NSTemporaryDirectory();
            NSString *fn = [NSString stringWithFormat:@"tina4-rec-%.0f.m4a",
                            [[NSDate date] timeIntervalSince1970]];
            self.audioRecPath = [dir stringByAppendingPathComponent:fn];
            NSDictionary *settings = @{
                AVFormatIDKey: @(kAudioFormatMPEG4AAC),
                AVSampleRateKey: @44100.0,
                AVNumberOfChannelsKey: @1,
                AVEncoderAudioQualityKey: @(AVAudioQualityHigh) };
            NSError *err = nil;
            self.audioRecorder = [[AVAudioRecorder alloc]
                initWithURL:[NSURL fileURLWithPath:self.audioRecPath]
                settings:settings error:&err];
            self.audioRecorder.meteringEnabled = YES;   // E1: feed [data-vu] a live level
            if (!self.audioRecorder || err || ![self.audioRecorder record]) {
                self.audioRecorder = nil;
                tina4_set_recording("");   // failed → roll the <recorder> back to idle
            } else {
                [self startLevelTimer];    // E1: drive the live VU meter
            }
            [self setNeedsDisplay];
        });
    }];
}

- (void)stopRecording {
    [self stopLevelTimer];   // E1: stop the VU feed
    if (!self.audioRecorder) { tina4_set_recording(""); [self setNeedsDisplay]; return; }
    [self.audioRecorder stop];
    self.audioRecorder = nil;
    // leave the record session: PlayAndRecord routes playback to the quiet
    // earpiece, so switch to Playback (speaker) before the clip plays back
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryPlayback error:nil];
    [sess setActive:YES error:nil];
    NSString *path = self.audioRecPath;
    tina4_set_recording(path ? path.UTF8String : "");
    self.audioRecPath = nil;
    // The clip lands in the <audio id="rec" controls> element, which the engine
    // now draws as a real play/pause bar. The user taps ▶ to hear it — one
    // playback path (-toggleAudio), no black video surface to fight with.
    [self setNeedsDisplay];
}

// ---- engine-drawn <audio controls>: play / pause ----------------------
// The engine fires TINA_AUDIO_TOGGLE when the play/pause button is tapped and
// has already flipped the control's state. We read which way it flipped, drive
// an AVAudioPlayer, and push the elapsed fraction back each frame.
- (void)toggleAudio {
    char buf[2048] = {0};
    tina4_audio_src(buf, (int)sizeof(buf));
    NSString *src = [NSString stringWithUTF8String:buf];
    if (!tina4_audio_wantplay()) {                 // paused
        [self.audioPlayer pause];
        [self stopAudioTick];
        double dur = self.audioPlayer.duration; if (dur < 0.001) dur = 0.001;
        tina4_set_audio_progress(self.audioPlayer ? (float)(self.audioPlayer.currentTime / dur) : 0.0f, 0);
        [self setNeedsDisplay];
        return;
    }
    if (src.length == 0) { tina4_set_audio_progress(0.0f, 0); [self setNeedsDisplay]; return; }
    // route to the speaker (a prior record left the session in record mode)
    AVAudioSession *sess = [AVAudioSession sharedInstance];
    [sess setCategory:AVAudioSessionCategoryPlayback error:nil];
    [sess setActive:YES error:nil];
    if (!(self.audioPlayer && [self.audioSrc isEqualToString:src])) {   // load a new clip
        NSURL *url = [src hasPrefix:@"/"] ? [NSURL fileURLWithPath:src] : [NSURL URLWithString:src];
        NSError *perr = nil;
        self.audioPlayer = [[AVAudioPlayer alloc] initWithContentsOfURL:url error:&perr];
        if (!self.audioPlayer || perr) { self.audioSrc = nil; tina4_set_audio_progress(0.0f, 0); [self setNeedsDisplay]; return; }
        self.audioPlayer.delegate = self;
        self.audioSrc = src;
        [self.audioPlayer prepareToPlay];
    }
    [self.audioPlayer play];      // resumes from currentTime if the same clip was paused
    [self startAudioTick];
    [self setNeedsDisplay];
}

- (void)audioTickFire {
    if (!self.audioPlayer) { [self stopAudioTick]; return; }
    double dur = self.audioPlayer.duration; if (dur < 0.001) dur = 0.001;
    BOOL playing = self.audioPlayer.isPlaying;
    tina4_set_audio_progress((float)(self.audioPlayer.currentTime / dur), playing ? 1 : 0);
    [self setNeedsDisplay];
    if (!playing) [self stopAudioTick];
}

- (void)startAudioTick {
    if (self.audioTick) return;
    self.audioTick = [CADisplayLink displayLinkWithTarget:self selector:@selector(audioTickFire)];
    if (@available(iOS 15.0, *)) self.audioTick.preferredFrameRateRange = CAFrameRateRangeMake(6, 20, 15);
    else self.audioTick.preferredFramesPerSecond = 15;
    [self.audioTick addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)stopAudioTick { [self.audioTick invalidate]; self.audioTick = nil; }

// clip reached its end → reset the control to idle (progress full, not playing)
- (void)audioPlayerDidFinishPlaying:(AVAudioPlayer *)player successfully:(BOOL)flag {
    tina4_set_audio_progress(0.0f, 0);
    self.audioSrc = nil;                 // next play reloads from the top
    [self stopAudioTick];
    [self setNeedsDisplay];
}

@end
