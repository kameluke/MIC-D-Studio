// MIC-D Studio • experimental OV511+ QVGA capture, GPL-2.0-or-later
// Register and packet reference: Linux drivers/media/usb/gspca/ov519.c
// https://codebrowser.dev/linux/linux/drivers/media/usb/gspca/ov519.c.html
#import <Cocoa/Cocoa.h>
#import <IOUSBHost/IOUSBHost.h>
#import <stdatomic.h>
#import <unistd.h>
#define S(...) [NSString stringWithFormat:__VA_ARGS__]
#define UI(...)                                                                \
  dispatch_async(dispatch_get_main_queue(), ^{                                 \
    __VA_ARGS__;                                                               \
  })
static atomic_bool stop;
static atomic_int requested;
static NSString *shutterString(double seconds) {
  if (seconds <= 0)
    return @"—";
  double den = 1 / seconds;
  return den < 10 ? S(@"約 1/%.1f 秒", den) : S(@"約 1/%.0f 秒", den);
}
static void fail(NSString *s) {
  @throw [NSException exceptionWithName:@"MICD" reason:s userInfo:nil];
}
static NSString *err(NSError *e) {
  return S(@"%@  0x%08x  %@", e.domain, (unsigned)e.code,
           e.localizedFailureReason ?: e.localizedDescription);
}
static io_service_t findMic(const char *type) {
  io_iterator_t it = 0;
  IOServiceGetMatchingServices(0, IOServiceMatching(type), &it);
  io_service_t s = 0;
  while (it && (s = IOIteratorNext(it))) {
    CFMutableDictionaryRef p = NULL;
    IORegistryEntryCreateCFProperties(s, &p, 0, 0);
    NSDictionary *d = CFBridgingRelease(p);
    if ([d[@"idVendor"] intValue] == 1449 &&
        [d[@"idProduct"] intValue] == 42257 &&
        [d[@"bInterfaceNumber"] intValue] == 0)
      break;
    IOObjectRelease(s);
  }
  if (it)
    IOObjectRelease(it);
  return s;
}
static IOUSBHostInterface *usb;
static int reg(int index, int value) {
  usleep(250);
  BOOL rd = value < 0;
  NSError *e = nil;
  NSUInteger n = 0;
  IOUSBDeviceRequest req = {rd ? 0xc0 : 0x40, rd ? 3 : 2, 0, index, 1};
  NSMutableData *d = [NSMutableData dataWithLength:1];
  uint8_t *p = d.mutableBytes;
  *p = value;
  if (![usb sendDeviceRequest:req
                         data:d
             bytesTransferred:&n
            completionTimeout:0.75
                        error:&e] ||
      n != 1)
    fail(S(@"USB %@ 0x%02x  %@", rd ? @"read" : @"write", index, err(e)));
  return *p;
}
static void wr(int a, int b) { reg(a, b); }
static int rd(int a) { return reg(a, -1); }
static BOOL ack(int cmd) {
  wr(0x40, cmd);
  for (int j = 0; j < 30; j++) {
    int v = rd(0x40);
    if (!v || (v & 1))
      return !(v & 2);
  }
  return NO;
}
static int sensor(int a, int b) {
  for (int j = 0; j < 5; j++) {
    if (b < 0) {
      wr(0x43, a);
      if (ack(3) && ack(5)) {
        int v = rd(0x45);
        wr(0x40, 5);
        return v;
      }
    } else {
      wr(0x42, a);
      wr(0x45, b);
      if (ack(1))
        return 0;
    }
    wr(0x40, 16);
    usleep(3000);
  }
  fail(S(@"センサー応答なし  I²C 0x%02x", a));
  return -1;
}
static int get(int a) { return sensor(a, -1); }
static void set(int a, int b) { sensor(a, b); }
static void mask(int a, int bits, int b) {
  set(a, (get(a) & ~bits) | (b & bits));
}
static void sequence(const uint16_t *pairs, BOOL chip) {
  while (*pairs) {
    int v = *pairs++;
    if (chip)
      set(v >> 8, v & 255);
    else
      wr(v >> 8, v & 255);
  }
}
static inline unsigned char clip(int x) {
  return x < 0 ? 0 : x > 255 ? 255 : x;
}
static int W = 640, H = 480;
static NSData *decode(NSData *data) {
  if (data.length < W * H * 3 / 2)
    return nil;
  const unsigned char *p = data.bytes;
  NSMutableData *rgb = [NSMutableData dataWithLength:W * H * 3];
  unsigned char *q = rgb.mutableBytes;
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++) {
      int uv = 384 * ((y / 16) * (W / 16) + x / 16) + 8 * ((y / 2) % 8) +
               (x / 2) % 8;
      int lum = 384 * ((y / 8) * (W / 32) + x / 32) + 128 + 64 * ((x / 8) % 4) +
                8 * (y % 8) + x % 8;
      int u = p[uv] - 128, v = p[uv + 64] - 128, l = p[lum];
      *q++ = clip(l + 1.402 * v);
      *q++ = clip(l - .344 * u - .714 * v);
      *q++ = clip(l + 1.772 * u);
    }
  return rgb;
}
static NSBitmapImageRep *image(NSData *rgb) {
  NSBitmapImageRep *b =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:W
                                              pixelsHigh:H
                                           bitsPerSample:8
                                         samplesPerPixel:3
                                                hasAlpha:NO
                                                isPlanar:NO
                                          colorSpaceName:NSDeviceRGBColorSpace
                                             bytesPerRow:W * 3
                                            bitsPerPixel:24];
  memcpy(b.bitmapData, rgb.bytes, W * H * 3);
  return b;
}
#import "Auto.h"
#import "Media.h"
#import "Style.h"
@interface Viewer : NSObject <NSApplicationDelegate, NSWindowDelegate> {
  NSWindow *window;
  NSTextField *status, *empty, *stats;
  Scope *view;
  NSButton *record, *lapse, *flipX, *flipY, *bar, *measure, *apply;
  NSTextField *known, *measureInfo;
  NSSlider *light, *red, *blue, *contrast;
  NSPopUpButton *mode, *format, *interval, *shutter;
  NSTextField *speed;
  double exposure;
  NSData *source;
  Movie *movie;
  NSURL *folder;
  double first, nextShot, spacing;
  int shots;
  BOOL closing, finalizing;
  NSButton *start, *save, *check;
  NSTextView *log;
  NSBitmapImageRep *latest;
  BOOL busy;
  NSButton *continuous, *once;
  double lastAuto, shotOrigin;
  NSFileHandle *csv;
  NSArray<ActionButton *> *tabs;
  NSArray<NSTextField *> *readouts;
  NSTextField *captureLabel, *videoDetail, *message, *foot;
  NSButton *burn, *clearScale;
  ScalePlate *sessionPlate;
}
@end
@implementation Viewer
- (ActionButton *)action:(NSString *)title
                    icon:(NSString *)symbol
                   style:(int)style
                    rect:(NSRect)rect
                     sel:(SEL)sel {
  ActionButton *b = [[ActionButton alloc] initWithFrame:rect];
  b.bordered = NO;
  b.title = title;
  b.target = self;
  b.action = sel;
  b.style = style;
  b.symbol = symbol;
  [window.contentView addSubview:b];
  return b;
}
- (void)tile:(NSRect)rect color:(int)color radius:(int)radius {
  NSView *back = [[NSView alloc] initWithFrame:rect];
  back.wantsLayer = YES;
  back.layer.backgroundColor = tone(color).CGColor;
  back.layer.cornerRadius = radius;
  [window.contentView addSubview:back];
}
- (void)symbol:(NSString *)name x:(int)x y:(int)y {
  NSImageView *icon =
      [[NSImageView alloc] initWithFrame:NSMakeRect(x, y, 20, 20)];
  icon.image = glyph(name, 15);
  icon.contentTintColor = tone(0x78e3d4);
  [window.contentView addSubview:icon];
}
- (void)tab:(NSButton *)sender {
  if (movie || folder || finalizing)
    return;
  NSInteger i = sender.tag;
  for (ActionButton *b in tabs) {
    b.state = b == sender;
    b.needsDisplay = YES;
  }
  format.hidden = save.hidden = i != 0;
  record.hidden = videoDetail.hidden = i != 1;
  interval.hidden = lapse.hidden = i != 2;
  captureLabel.stringValue = (@[ @"保存形式", @"動画形式", @"保存間隔" ])[i];
}
- (void)lockCapture:(BOOL)lock {
  for (ActionButton *b in tabs)
    b.enabled = !lock || b.state;
  burn.enabled = !lock && view.plate != nil;
  apply.enabled = clearScale.enabled = !lock;
  bar.enabled = !lock && view.scale > 0;
}
- (void)exportChange:(id)sender {
  if (burn.state) {
    bar.state = 1;
    view.bar = YES;
    view.needsDisplay = YES;
  }
  [self note:burn.state ? @"スケールバー付きで保存します"
                        : @"スケールバーなしで保存します"];
}
- (void)details:(id)sender {
  NSAlert *a = [NSAlert new];
  a.messageText = @"接続と撮影のログ";
  NSScrollView *sc =
      [[NSScrollView alloc] initWithFrame:NSMakeRect(0, 0, 495, 250)];
  sc.hasVerticalScroller = YES;
  sc.documentView = log;
  log.frame = NSMakeRect(0, 0, 470, MAX(250, log.frame.size.height));
  a.accessoryView = sc;
  [a addButtonWithTitle:@"閉じる"];
  [a addButtonWithTitle:@"ログをコピー"];
  [a beginSheetModalForWindow:window
            completionHandler:^(NSModalResponse r) {
              if (r == NSAlertSecondButtonReturn)
                [self copyLog:nil];
            }];
}
- (void)refreshValues {
  NSArray *sl = @[ light, contrast, red, blue ];
  for (int i = 0; i < 4; i++) {
    NSSlider *s = sl[i];
    NSTextField *t = readouts[i];
    t.stringValue = i ? S(@"%.2f", s.doubleValue) : S(@"%+.0f", s.doubleValue);
  }
}

- (void)note:(NSString *)s {
  NSLog(@"%@", s);
  UI(if (![s hasPrefix:@"EC "]) message.stringValue = s; [log.textStorage
         appendAttributedString:
             [[NSAttributedString alloc]
                 initWithString:[s stringByAppendingString:@"\n"]
                     attributes:@{
                       NSFontAttributeName :
                           [NSFont monospacedSystemFontOfSize:11 weight:0],
                       NSForegroundColorAttributeName : NSColor.labelColor
                     }]];
     [log scrollRangeToVisible:NSMakeRange(log.string.length, 0)];);
}
- (void)correct:(double)alpha {
  if (!source)
    return;
  Settings a = estimate(source.bytes, W * H);
  light.doubleValue += (a.light - light.doubleValue) * alpha;
  contrast.doubleValue += (a.contrast - contrast.doubleValue) * alpha;
  red.doubleValue += (a.red - red.doubleValue) * alpha;
  blue.doubleValue += (a.blue - blue.doubleValue) * alpha;
}
- (void)autoMode:(id)sender {
  if (sender == once)
    continuous.state = 0;
  if (sender == once || continuous.state) {
    [self correct:1];
    [self render];
  }
  [self note:continuous.state ? @"連続AUTO：補正値をフレームごとに調整します。"
                              : @"補正値を固定しました。"];
}
- (void)refreshIntervals:(id)sender {
  BOOL fast = [mode.titleOfSelectedItem hasPrefix:@"320"];
  interval.autoenablesItems = NO;
  for (int k = 1; k <= 5; k++)
    [interval itemAtIndex:k].enabled = fast || periods[k] > .67;
  if (!interval.selectedItem.enabled)
    [interval selectItemAtIndex:0];
  interval.toolTip =
      fast ? @"最速は約0.2秒。0.5秒は約0.4秒と0.6秒が交互になります。"
           : @"最速は約0.67秒。フレームの到着により間隔は変動します。";
  [interval itemAtIndex:0].title = fast ? @"最速 0.2秒" : @"最速 0.67秒";
}

- (void)render {
  [self refreshValues];
  if (!source)
    return;
  NSBitmapImageRep *b = image(source);
  const uint8_t *p = source.bytes;
  uint8_t *out = b.bitmapData;
  uint8_t lut[3][256];
  double gain[] = {red.doubleValue, 1, blue.doubleValue};
  for (int c = 0; c < 3; c++)
    for (int k = 0; k < 256; k++)
      lut[c][k] = clip((k * gain[c] - 128) * contrast.doubleValue + 128 +
                       light.doubleValue);
  BOOL fx = flipX.state, fy = flipY.state;
  for (int y = 0; y < H; y++)
    for (int x = 0; x < W; x++) {
      int index = ((fy ? H - 1 - y : y) * W + (fx ? W - 1 - x : x)) * 3;
      for (int c = 0; c < 3; c++)
        *out++ = lut[c][p[index + c]];
    }
  latest = b;
  NSImage *im = [[NSImage alloc] initWithSize:NSMakeSize(W, H)];
  [im addRepresentation:b];
  view.picture = im;
  view.needsDisplay = YES;
}
- (void)changeExposure:(id)sender {
  atomic_store(&requested, (int)shutter.selectedItem.tag);
  speed.stringValue = @"切替中…";
}
- (void)publish:(NSData *)rgb count:(int)n seconds:(double)seconds {
  double t = now();
  UI(
      source = rgb; exposure = seconds;
      speed.stringValue = shutterString(seconds); once.enabled = YES;
      if (continuous.state)
          [self correct:n == 1 ? 1 : 1 - exp(-MAX(0, t - lastAuto) / 1.2)];
      lastAuto = t;[self render]; empty.hidden = YES; save.enabled = YES;
      if (n == 1) {
        status.stringValue = @"●  ライブ";
        first = t;
        record.enabled = lapse.enabled = YES;
      } stats.stringValue = S(@"%d × %d    /    %.1f fps    /    %d 枚", W, H,
                              (n - 1) / MAX(.01, t - first), n);
      if (movie &&
          ![movie push:(sessionPlate ? [sessionPlate composite:latest] : latest)
                    at:t]) {
        [self finish];
        [self note:@"録画を継続できません"];
      } if (folder && due(t, &nextShot, spacing, W == 320 ? .075 : .27)) {
        NSError *e = nil;
        NSURL *dest = [folder
            URLByAppendingPathComponent:S(@"%06d-%@.png", shots + 1, stamp())];
        if (![[(sessionPlate ? [sessionPlate composite:latest] : latest)
                representationUsingType:NSBitmapImageFileTypePNG
                             properties:@{}]
                writeToURL:dest
                   options:NSDataWritingWithoutOverwriting
                     error:&e]) {
          [self note:e.localizedDescription ?: @"連写保存エラー"];
          [self finish];
        } else {
          if (!shots)
            shotOrigin = t;
          shots++;
          NSString *row =
              S(@"%@,%.6f,%.3f,%.4f,%.4f,%.4f,%ld,%ld,%ld,%@\n",
                dest.lastPathComponent, t - shotOrigin, light.doubleValue,
                contrast.doubleValue, red.doubleValue, blue.doubleValue,
                (long)continuous.state, (long)flipX.state, (long)flipY.state,
                exposure > 0 ? S(@"%.7f", exposure) : @"");
          if (![csv writeData:[row dataUsingEncoding:NSUTF8StringEncoding]
                        error:&e]) {
            [self note:e.localizedDescription];
            [self finish];
            return;
          }
          lapse.title = S(@"終了  %d 枚", shots);
        }
      });
}
- (void)finish {
  if (folder) {
    [self note:S(@"間隔撮影  %d 枚を保存", shots)];
    folder = nil;
    [csv closeAndReturnError:NULL];
    csv = nil;
  }
  sessionPlate = nil;
  [self lockCapture:NO];
  lapse.title = @"間隔撮影を開始";
  interval.enabled = YES;
  record.title = @"録画を開始";
  record.enabled = lapse.enabled = busy && latest && !atomic_load(&stop);
  if (movie) {
    Movie *m = movie;
    movie = nil;
    finalizing = YES;
    record.enabled = NO;
    [m finish:^(NSString *error) {
      self->finalizing = NO;
      [self
          note:error
                   ?: S(@"動画保存  %@", m.writer.outputURL.lastPathComponent)];
      self->record.enabled =
          self->busy && self->latest && !self->folder && !atomic_load(&stop);
      if (self->closing)
        [NSApp replyToApplicationShouldTerminate:YES];
    }];
  }
}
- (void)capture:(NSButton *)sender {
  if (movie || folder) {
    [self finish];
    return;
  }
  BOOL isMovie = sender == record;
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  panel.canChooseFiles = NO;
  panel.canChooseDirectories = YES;
  panel.canCreateDirectories = YES;
  panel.prompt = @"ここに保存";
  [panel
      beginSheetModalForWindow:window
             completionHandler:^(NSModalResponse r) {
               if (r != NSModalResponseOK || !self->busy || atomic_load(&stop))
                 return;
               NSError *e = nil;
               NSURL *dest = [panel.URL
                   URLByAppendingPathComponent:S(@"MIC-D-%@%@", stamp(),
                                                 isMovie ? @".mp4" : @"")];
               if (isMovie) {
                 self->movie = [[Movie alloc] initWithURL:dest error:&e];
                 if (!self->movie) {
                   [self
                       note:e.localizedDescription ?: @"録画を開始できません"];
                   return;
                 }
                 self->record.title = @"● 録画停止";
                 self->lapse.enabled = NO;
               } else {
                 if (![NSFileManager.defaultManager createDirectoryAtURL:dest
                                             withIntermediateDirectories:NO
                                                              attributes:nil
                                                                   error:&e]) {
                   [self note:e.localizedDescription];
                   return;
                 }
                 self->spacing = periods[self->interval.indexOfSelectedItem];
                 NSURL *url = [dest URLByAppendingPathComponent:@"frames.csv"];
                 if (![[NSData data] writeToURL:url
                                        options:NSDataWritingWithoutOverwriting
                                          error:&e] ||
                     !(self->csv =
                           [NSFileHandle fileHandleForWritingToURL:url
                                                             error:&e]) ||
                     ![self->csv
                         writeData:[@"file,elapsed_s,brightness,contrast,red_"
                                    @"gain,blue_gain,auto,flip_x,flip_y,"
                                    @"estimated_exposure_s\n"
                                       dataUsingEncoding:NSUTF8StringEncoding]
                             error:&e]) {
                   [self note:e.localizedDescription];
                   return;
                 }
                 self->interval.enabled = NO;
                 self->folder = dest;
                 self->shots = 0;
                 self->nextShot = 0;
                 self->lapse.title = @"撮影終了";
                 self->record.enabled = NO;
               }
               self->sessionPlate = self->burn.state ? self->view.plate : nil;
               [self lockCapture:YES];
               [self note:S(@"保存先  %@", dest.path)];
             }];
}
- (void)photo:(id)sender {
  BOOL tif = format.indexOfSelectedItem == 1;
  NSBitmapImageRep *exported =
      burn.state ? [view.plate composite:latest] : latest;
  NSData *bytes =
      tif ? exported.TIFFRepresentation
          : [exported representationUsingType:NSBitmapImageFileTypePNG
                                   properties:@{}];
  if (!bytes)
    return;
  NSSavePanel *p = NSSavePanel.savePanel;
  p.nameFieldStringValue =
      S(@"MIC-D-%@%@.%@", stamp(), burn.state ? @"-scale" : @"",
        tif ? @"tiff" : @"png");
  [p beginSheetModalForWindow:window
            completionHandler:^(NSModalResponse r) {
              if (r == NSModalResponseOK) {
                NSError *e = nil;
                if (![bytes writeToURL:p.URL
                               options:NSDataWritingAtomic
                                 error:&e])
                  [self note:e.localizedDescription];
                else
                  [self note:S(@"保存済み  %@", p.URL.lastPathComponent)];
              }
            }];
}
- (void)adjust:(id)sender {
  if (sender != flipX && sender != flipY)
    continuous.state = 0;
  if (sender == flipX || sender == flipY) {
    view.b = view.a;
    [self updateDistance];
  }
  [self render];
}
- (void)reset:(id)sender {
  continuous.state = 0;
  red.doubleValue = blue.doubleValue = contrast.doubleValue = 1;
  light.doubleValue = 0;
  [self render];
}
- (void)balance:(id)sender {
  if (!source)
    return;
  const uint8_t *p = source.bytes;
  double c[] = {0, 0, 0};
  int count = 0;
  for (int i = 0; i < W * H; i++, p += 3)
    if (MIN(MIN(p[0], p[1]), p[2]) > 25 && MAX(MAX(p[0], p[1]), p[2]) < 255) {
      for (int j = 0; j < 3; j++)
        c[j] += p[j];
      count++;
    }
  if (count < 100) {
    [self note:@"白い視野にして、照明を調節してください"];
    return;
  }
  continuous.state = 0;
  red.doubleValue = c[1] / c[0];
  blue.doubleValue = c[1] / c[2];
  [self render];
}
- (void)updateDistance {
  measureInfo.stringValue =
      view.dist > 0
          ? view.value
          : (view.scale ? S(@"%.5g µm/px", view.scale) : @"画像上をドラッグ");
  view.needsDisplay = YES;
}
- (void)calibrate:(id)sender {
  if (sender == bar) {
    view.bar = bar.state;
    if (!bar.state)
      burn.state = 0;
    view.needsDisplay = YES;
    return;
  }
  if (sender == measure) {
    view.measure = measure.state;
    view.needsDisplay = YES;
    return;
  }
  if (sender == apply) {
    double length = known.doubleValue;
    if (!view.measure || view.dist < 2 || !isfinite(length) ||
        length < .000001 || length > 1e8) {
      [self note:@"目盛りをドラッグして、実長を µm で入力してください"];
      return;
    }
    view.scale = length / view.dist;
    view.plate = [[ScalePlate alloc] initWithScale:view.scale width:W height:H];
    burn.enabled = YES;
    burn.state = YES;
    foot.stringValue =
        S(@"バー  %.5g µm    /    %.5g µm/px", view.plate.um, view.scale);
    view.bar = YES;
    bar.enabled = YES;
    bar.state = 1;
    [self note:S(@"校正  %.6g µm/px  •  ズーム変更時は再校正してください",
                 view.scale)];
  } else {
    view.scale = 0; if (sender) [self note:@"校正を解除しました。"];
    view.plate = nil;
    burn.state = 0;
    burn.enabled = NO;
    foot.stringValue = @"目盛りをドラッグし、実長を入力して校正。";
    view.bar = NO;
    bar.enabled = NO;
    bar.state = 0;
  }
  view.b = view.a;
  [self updateDistance];
}
- (void)run:(BOOL)live {
  NSError *e = nil;
  BOOL touched = NO;
  int alt = 0, ep = 0, size = 0;
  @try {
    io_service_t s = findMic("IOUSBHostInterface");
    if (!s)
      fail(@"MIC-D が見つかりません。USB 接続を確認してください。");
    [self note:@"USB 05A9:A511   •   OV511+   /   Interface 0"];
    usb = [[IOUSBHostInterface alloc] initWithIOService:s
                                                options:0
                                                  queue:nil
                                                  error:&e
                                        interestHandler:nil];
    IOObjectRelease(s);
    if (!usb) {
      [self note:err(e)];
      fail(@"USB "
           @"を開けません。別のアプリで使用中の場合は閉じて再試行してください"
           @"。");
    }
    const IOUSBConfigurationDescriptor *c = usb.configurationDescriptor;
    if (!c)
      fail(@"USB 構成を取得できません");
    const uint8_t *p = (const uint8_t *)c;
    int a = -1;
    for (int j = 0;
         j + 2 <= c->wTotalLength && p[j] >= 2 && j + p[j] <= c->wTotalLength;
         j += p[j]) {
      if (p[j + 1] == 4 && p[j] >= 9)
        a = p[j + 2] == 0 ? p[j + 3] : -1;
      if (a > 0 && p[j + 1] == 5 && p[j] >= 7 && (p[j + 2] & 128) &&
          (p[j + 3] & 3) == 1) {
        int bytes = p[j + 4] + 256 * p[j + 5];
        if (bytes > size && bytes <= 1023) {
          size = bytes;
          ep = p[j + 2];
          alt = a;
        }
      }
    }
    [self
        note:S(@"USB open OK   •   alt %d   EP %02X   %d B/ms", alt, ep, size)];
    int idc = rd(0x5f);
    [self note:S(@"OV511+ custom ID   0x%02X", idc)];
    if (!live) {
      UI(status.stringValue = @"USB 通信を確認しました";);
      return;
    }
    if (size < 700)
      fail(@"非圧縮映像に必要な USB 帯域の設定がありません");
    touched = YES;
    sequence((uint16_t[]){0x507f, 0x5301, 0x507f, 0x5301, 0x503f, 0x5301,
                          0x503d, 0x20ff, 0x5200, 0x5202, 0x5200, 0x31ff,
                          0x7800, 0x7900, 0x4142, 0x4443, 0},
             NO);
    set(0x12, 128);
    usleep(160000);
    int hi = get(0x1c), lo = get(0x1d), ver = get(0x29) & 3, pid = get(10),
        rev = get(11);
    [self note:S(@"Sensor   MID %02X%02X   PID %02X%02X   COM_I %d", hi, lo,
                 pid, rev, ver)];
    if (hi != 0x7f || lo != 0xa2 || ver == 2 || (pid == 0x76 && rev >= 0x30) ||
        (ver == 1 && !(get(0x15) & 1)))
      fail(@"未対応の撮像センサーです。診断結果を確認してください。");
    BOOL old = ver == 3;
    if (old)
      sequence((uint16_t[]){0x10ff, 0x1606, 0x2824, 0x3881, 0x0f85, 0x1501,
                            0x201c, 0x232a, 0x2410, 0x258a, 0x26a2, 0x27c2,
                            0x2a04, 0x2cfe, 0x2d93, 0x3071, 0x3160, 0x3226,
                            0x3320, 0x3448, 0x1224, 0x0c24, 0x0d24, 0},
               YES);
    else
      sequence((uint16_t[]){0x0180, 0x0280, 0x03c0, 0x0660, 0x0c24,
                            0x0d24, 0x1224, 0x1301, 0x1484, 0x1501,
                            0x1603, 0x2018, 0x2180, 0x2280, 0x26a2,
                            0x27ea, 0x2822, 0x2a10, 0x2c88, 0x2d91,
                            0x2e80, 0x2f44, 0x6792, 0x6b00, 0},
               YES);
    if (![usb selectAlternateSetting:alt error:&e])
      fail(err(e));
    IOUSBHostPipe *pipe = [usb copyPipeWithAddress:ep error:&e];
    if (!pipe)
      fail(err(e));
    wr(0x30, size >> 5);
    sequence((uint16_t[]){0x1601, 0x1e01, 0x1f03, 0x1227, 0x131d, 0x1400,
                          0x1500, 0x1803, 0x1a27, 0x1b1d, 0x1c00, 0x1d00,
                          0x7806, 0x7900, 0x5008, 0x5000},
             NO);
    BOOL high = W == 640;
    if (high) {
      wr(0x12, 79);
      wr(0x13, 59);
      wr(0x1a, 79);
      wr(0x1b, 59);
    }
    mask(0x14, 32, high ? 0 : 32);
    if (!old) {
      mask(0x28, 32, 0);
      mask(0x2d, 64, 64);
      mask(0x67, 240, 176);
      mask(0x74, 32, 32);
    }
    mask(0x13, 32, 0);
    mask(0x12, 6, 4);
    set(17, high ? 9 : (old ? 2 : 10));
    set(23, old ? 56 : 47);
    set(24, old ? 218 : 207);
    set(25, 5);
    set(26, 245);
    int current = -1, divider = 0;
    BOOL meter = old;
    if (meter) {
      divider = 1 + (get(0x11) & 63);
      int skip = get(0x16);
      [self note:S(@"CLK ÷%d   FD %02X   COMB %02X", divider, skip, get(0x13))];
      meter = skip == 6 && divider == (high ? 10 : 3);
    }
    UI(shutter.enabled = meter;);
    double quantum = 2. * divider / (30. * 525.);
    wr(0x55, 1);
    wr(0x50, 0);
    [self note:@"OV511+   •   YUV 4:2:0   •   非圧縮"];
    int lastWait = 0, frames = 0, packets = 0, headers = 0, last = 0;
    NSMutableData *buf = nil;
    enum { N = 64, depth = 4 };
    NSMutableArray *pending = [NSMutableArray array];
    @try {
      while (!atomic_load(&stop)) {
        int target = atomic_load(&requested);
        if (meter && target != current) {
          if (target == 0) {
            mask(0x13, 1, 1);
          } else {
            int code = (int)clampD(round(1. / target / quantum), 1, 255);
            mask(0x13, 1, 0);
            set(0x10, code);
          }
          current = target;
        }

        @autoreleasepool {
          while (pending.count < depth) {
            NSMutableData *block = [usb ioDataWithCapacity:N * size error:&e];
            if (!block)
              fail(err(e));
            NSMutableData *meta = [NSMutableData
                dataWithLength:N * sizeof(IOUSBHostIsochronousTransaction)];
            IOUSBHostIsochronousTransaction *slots = meta.mutableBytes;
            for (int k = 0; k < N; k++) {
              slots[k].offset = k * size;
              slots[k].requestCount = size;
            }
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            if (![pipe enqueueIORequestWithData:block
                                transactionList:slots
                           transactionListCount:N
                               firstFrameNumber:0
                                        options:0
                                          error:&e
                              completionHandler:^(
                                  IOReturn r,
                                  IOUSBHostIsochronousTransaction *list) {
                                (void)meta.length;
                                (void)block.length;
                                dispatch_semaphore_signal(sem);
                              }])
              fail(err(e));
            [pending addObject:@[ block, meta, sem ]];
          }
          NSArray *batch = pending.firstObject;
          if (dispatch_semaphore_wait(
                  batch[2], dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC)))
            fail(@"USB timeout");
          [pending removeObjectAtIndex:0];
          NSData *data = batch[0];
          const IOUSBHostIsochronousTransaction *tx = [batch[1] bytes];
          for (int k = 0; k < N; k++) {
            int len = tx[k].completeCount;
            if (tx[k].status || len > size) {
              buf = nil;
              continue;
            }
            if (len < 2)
              continue;
            const uint8_t *q = (const uint8_t *)data.bytes + k * size;
            packets++;
            len--;
            if (len >= 9 && !memcmp(q, "\0\0\0\0\0\0\0\0", 8) && (q[8] & 8)) {
              headers++;
              if (q[8] & 128) {
                last = (int)buf.length;
                if (!frames && headers < 10)
                  [self note:S(@"%d x %d • %d", 8 * (q[9] + 1), 8 * (q[10] + 1),
                               last)];
                if (len >= 11 && q[9] == W / 8 - 1 && q[10] == H / 8 - 1 &&
                    last >= W * H * 3 / 2 && last <= W * H * 3 / 2 + size) {
                  NSData *rgb = decode(buf);
                  if (rgb)
                    lastWait = 0;
                  if (rgb && !frames)
                    [self
                        note:@"映像を受信しました。停止後も最後の画像を保存でき"
                             @"ます。"];
                  if (rgb) {
                    double seconds = 0;
                    if (meter) {
                      @try {
                        int ec = get(0x10);
                        seconds = ec * quantum;
                        if (!frames || frames == 2)
                          [self note:S(@"EC %d   %@", ec,
                                       shutterString(seconds))];
                      } @catch (NSException *exception) {
                        meter = NO;
                        UI(shutter.enabled = NO;);
                        [self note:@"露光を取得できませんでした"];
                      }
                    }
                    [self publish:rgb count:++frames seconds:seconds];
                  }
                }
                buf = nil;
                continue;
              }
              if (q[8] & 64)
                fail(@"圧縮フレームを検出しました。この試作版は非圧縮のみ対応で"
                     @"す"
                     @"。");
              buf = [NSMutableData data];
              q += 9;
              len -= 9;
            }
            if (buf && buf.length < W * H * 3 / 2 + size) {
              static const char zero[32] = {0};
              int prefix = len % 32;
              if (prefix)
                [buf appendBytes:q length:prefix];
              for (int x = prefix; x + 32 <= len; x += 32)
                if (memcmp(q + x, zero, 32))
                  [buf appendBytes:q + x length:32];
            }
          }
          if (++lastWait >= 95)
            fail(S(@"未受信  packets %d  headers %d  last %d B", packets,
                   headers, last));
        }
      }
    } @finally {
      [pipe abortWithError:NULL];
    }
    UI(status.stringValue = @"停止しました";);
  } @catch (NSException *ex) {
    [self note:ex.reason];
    UI(status.stringValue = @"通信を確認できませんでした";
       empty.stringValue = @"右下のログボタンで詳細を確認できます";);
  } @finally {
    if (touched) {
      @try {
        wr(0x50, 0x3d);
        wr(0x55, 0);
      } @catch (NSException *ex) {
      }
      [usb selectAlternateSetting:0 error:NULL];
    }
    [usb destroy];
    usb = nil;
    UI(busy = NO; shutter.enabled = NO; mode.enabled = YES;[self finish];
       start.enabled = check.enabled = YES;
       ((ActionButton *)start).symbol = @"play.fill";
       start.title = @"観察開始";);
  }
}
- (void)go:(NSButton *)sender {
  if (busy) {
    atomic_store(&stop, true);
    start.enabled = NO;
    return;
  }
  BOOL live = sender == start;
  atomic_store(&stop, false);
  busy = YES;
  check.enabled = NO;
  start.enabled = live;
  if (live) {
    ((ActionButton *)start).symbol = @"stop.fill";
    start.title = @"観察停止";
  }
  status.stringValue = @"接続中…";
  log.string = @"";
  empty.stringValue =
      live ? @"映像を受信しています…" : @"「観察開始」で映像を取り込みます";
  if (live) {
    int before = W;
    W = [mode.titleOfSelectedItem hasPrefix:@"320"] ? 320 : 640;
    H = W * 3 / 4;
    mode.enabled = NO;
    speed.stringValue = @"—";
    shutter.enabled = NO;
    for (NSMenuItem *option in shutter.itemArray)
      option.enabled =
          option.tag == 0 || (W == 640 ? (option.tag >= 4 && option.tag <= 800)
                                       : option.tag >= 12);
    if (!shutter.selectedItem.enabled)
      [shutter selectItemAtIndex:0];
    atomic_store(&requested, (int)shutter.selectedItem.tag);
    once.enabled = NO;
    [self refreshIntervals:nil];
    source = nil;
    view.picture = nil;
    view.needsDisplay = YES;
    if (before != W)
      [self calibrate:nil];
    else {
      view.b = view.a;
      [self updateDistance];
    }
    empty.hidden = NO;
    save.enabled = NO;
    latest = nil;
    stats.stringValue = S(@"%d × %d", W, H);
  }
  dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
    [self run:live];
  });
}
- (void)copyLog:(id)sender {
  [NSPasteboard.generalPasteboard clearContents];
  [NSPasteboard.generalPasteboard setString:log.string
                                    forType:NSPasteboardTypeString];
}
- (NSTextField *)label:(NSString *)s x:(int)x y:(int)y w:(int)w size:(int)size {
  NSTextField *t = [NSTextField labelWithString:s];
  t.frame = NSMakeRect(x, y, w, size + 8);
  t.font = [NSFont
      systemFontOfSize:size
                weight:size >= 14 ? NSFontWeightSemibold : NSFontWeightRegular];
  [window.contentView addSubview:t];
  return t;
}
- (NSButton *)btn:(NSString *)title x:(int)x y:(int)y w:(int)w sel:(SEL)sel {
  NSButton *b = [NSButton buttonWithTitle:title target:self action:sel];
  b.frame = NSMakeRect(x, y, w, 32);
  [window.contentView addSubview:b];
  return b;
}
- (NSButton *)box:(NSString *)title x:(int)x y:(int)y sel:(SEL)sel {
  NSButton *b = [NSButton checkboxWithTitle:title target:self action:sel];
  b.frame = NSMakeRect(x, y, 118, 23);
  [window.contentView addSubview:b];
  return b;
}
- (NSSlider *)slider:(NSString *)s
                   y:(int)y
                 min:(double)l
                 max:(double)r
                 val:(double)v {
  [self label:s x:777 y:y w:80 size:12];
  NSSlider *sl = [NSSlider sliderWithValue:v
                                  minValue:l
                                  maxValue:r
                                    target:self
                                    action:@selector(adjust:)];
  sl.frame = NSMakeRect(857, y, 150, 22);
  sl.continuous = YES;
  [window.contentView addSubview:sl];
  return sl;
}
- (NSPopUpButton *)menu:(NSArray *)list x:(int)x y:(int)y w:(int)w {
  NSPopUpButton *b =
      [[NSPopUpButton alloc] initWithFrame:NSMakeRect(x, y, w, 29)
                                 pullsDown:NO];
  [b addItemsWithTitles:list];
  [window.contentView addSubview:b];
  return b;
}
- (void)applicationDidFinishLaunching:(NSNotification *)notification {
  NSMenu *menu = [NSMenu new], *app = [NSMenu new];
  NSMenuItem *item = [NSMenuItem new];
  item.submenu = app;
  [menu addItem:item];
  [app addItemWithTitle:@"MIC-D Studio を終了"
                 action:@selector(terminate:)
          keyEquivalent:@"q"];
  NSMenuItem *edit = [NSMenuItem new];
  edit.submenu = [[NSMenu alloc] initWithTitle:@"編集"];
  [menu addItem:edit];
  [edit.submenu addItemWithTitle:@"コピー"
                          action:@selector(copy:)
                   keyEquivalent:@"c"];
  [edit.submenu addItemWithTitle:@"ペースト"
                          action:@selector(paste:)
                   keyEquivalent:@"v"];
  [edit.submenu addItemWithTitle:@"すべて選択"
                          action:@selector(selectAll:)
                   keyEquivalent:@"a"];
  NSApp.mainMenu = menu;
  window = [[NSWindow alloc]
      initWithContentRect:NSMakeRect(0, 0, 1080, 738)
                styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                          NSWindowStyleMaskMiniaturizable |
                          NSWindowStyleMaskResizable
                  backing:NSBackingStoreBuffered
                    defer:NO];
  window.title = @"MIC-D Studio  •  0.6.3";
  window.releasedWhenClosed = NO;
  window.contentMinSize = NSMakeSize(1080, 738);
  window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
  window.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
  window.backgroundColor = tone(0x0e131c);
  window.titlebarSeparatorStyle = NSTitlebarSeparatorStyleNone;
  [self tile:NSMakeRect(752, 0, 328, 738) color:0x191f29 radius:0];
  NSView *rail = window.contentView.subviews.lastObject;
  [self tile:NSMakeRect(768, 673, 296, 46) color:0x0e141e radius:12];
  for (int y = 0; y < 2; y++)
    [self tile:NSMakeRect(775, y ? 504 : 228, 282, 1) color:0x343b48 radius:0];
  NSImageView *brand =
      [[NSImageView alloc] initWithFrame:NSMakeRect(15, 673, 55, 55)];
  brand.image = NSApp.applicationIconImage;
  [window.contentView addSubview:brand];
  [self label:@"MIC-D Studio" x:77 y:687 w:158 size:20];
  status = [self label:@"接続確認" x:237 y:689 w:185 size:13];
  status.textColor = tone(0x77e1c8);
  stats = [self label:@"640 × 480" x:425 y:689 w:303 size:13];
  stats.alignment = NSTextAlignmentRight;
  stats.font = [NSFont monospacedDigitSystemFontOfSize:13
                                                weight:NSFontWeightMedium];
  stats.textColor = tone(0xb9c4d3);
  view = [[Scope alloc] initWithFrame:NSMakeRect(24, 132, 704, 528)];
  view.wantsLayer = YES;
  view.layer.cornerRadius = 13;
  view.layer.masksToBounds = YES;
  [window.contentView addSubview:view];
  __weak Viewer *weak = self;
  view.changed = ^{
    [weak updateDistance];
  };
  empty = [self label:@"「観察開始」で映像を取り込みます"
                    x:24
                    y:380
                    w:704
                 size:15];
  empty.textColor = NSColor.secondaryLabelColor;
  empty.alignment = NSTextAlignmentCenter;
  start = [self action:@"観察開始"
                  icon:@"play.fill"
                 style:1
                  rect:NSMakeRect(24, 57, 131, 43)
                   sel:@selector(go:)];
  [self label:@"解像度" x:183 y:90 w:135 size:11].textColor = tone(0x9caabd);
  mode = [self menu:@[ @"640 × 480", @"320 × 240" ] x:177 y:52 w:140];
  [self label:@"シャッター" x:344 y:90 w:138 size:11].textColor =
      tone(0x9caabd);
  shutter = [self menu:@[ @"AUTO" ] x:337 y:52 w:139];
  shutter.autoenablesItems = NO;
  shutter.enabled = NO;
  for (NSNumber *d in @[
         @4,   @5,   @8,   @10,   @12,   @15,   @20,   @25,  @30,  @40,
         @50,  @60,  @80,  @100,  @125,  @160,  @200,  @250, @320, @400,
         @500, @640, @800, @1000, @1250, @1600, @2000, @2500
       ]) {
    [shutter addItemWithTitle:S(@"1/%@ 秒", d)];
    shutter.lastItem.tag = d.integerValue;
  }
  shutter.target = self;
  shutter.action = @selector(changeExposure:);
  shutter.toolTip =
      @"目標露光時間。手動ではセンサーの自動ゲイン・色調整も固定されます。";
  [self label:@"推定露光時間" x:502 y:90 w:124 size:11].textColor =
      tone(0x9caabd);
  speed = [self label:@"—" x:502 y:54 w:135 size:16];
  speed.textColor = tone(0x77e1c8);
  check = [self action:@""
                  icon:@"arrow.clockwise"
                 style:0
                  rect:NSMakeRect(642, 57, 38, 42)
                   sel:@selector(go:)];
  check.toolTip = @"接続を再確認";
  [check setAccessibilityLabel:@"接続確認"];
  ActionButton *logs = [self action:@""
                               icon:@"list.bullet.rectangle"
                              style:0
                               rect:NSMakeRect(690, 57, 38, 42)
                                sel:@selector(details:)];
  logs.toolTip = @"接続と撮影のログ";
  [logs setAccessibilityLabel:@"診断ログ"];
  log = [[NSTextView alloc] initWithFrame:NSMakeRect(0, 0, 470, 250)];
  log.editable = NO;
  message = [self label:@"" x:25 y:17 w:701 size:12];
  message.textColor = tone(0xa0afbf);
  message.lineBreakMode = NSLineBreakByTruncatingMiddle;
  NSArray *names = @[ @"静止画", @"動画", @"間隔撮影" ],
          *icons = @[ @"camera.fill", @"video.fill", @"timer" ];
  NSMutableArray *items = [NSMutableArray array];
  for (int i = 0; i < 3; i++) {
    ActionButton *t =
        [self action:names[i]
                icon:icons[i]
               style:3
                rect:NSMakeRect(773 + i * 94, 678, i == 2 ? 98 : 94, 36)
                 sel:@selector(tab:)];
    t.tag = i;
    [items addObject:t];
  }
  tabs = items;
  captureLabel = [self label:@"保存形式" x:778 y:626 w:116 size:13];
  format = [self menu:@[ @"PNG", @"TIFF" ] x:892 y:622 w:169];
  interval = [self menu:@[
    @"最速", @"0.2 秒", @"0.4 秒", @"0.5 秒", @"0.6 秒", @"0.8 秒", @"1 秒",
    @"2 秒", @"5 秒", @"10 秒", @"30 秒", @"60 秒", @"300 秒", @"600 秒",
    @"3600 秒"
  ]
                      x:892
                      y:622
                      w:169];
  [interval selectItemAtIndex:0];
  mode.target = self;
  mode.action = @selector(refreshIntervals:);
  [self refreshIntervals:nil];
  videoDetail = [self label:@"MP4   /   H.264   •   無音"
                          x:865
                          y:626
                          w:189
                       size:13];
  videoDetail.alignment = NSTextAlignmentRight;
  NSRect shot = NSMakeRect(776, 563, 280, 44);
  save = [self action:@"静止画を保存"
                 icon:@"camera.fill"
                style:1
                 rect:shot
                  sel:@selector(photo:)];
  record = [self action:@"録画を開始"
                   icon:@"record.circle"
                  style:2
                   rect:shot
                    sel:@selector(capture:)];
  lapse = [self action:@"間隔撮影を開始"
                  icon:@"timer"
                 style:1
                  rect:shot
                   sel:@selector(capture:)];
  record.enabled = lapse.enabled = save.enabled = NO;
  [self tab:tabs.firstObject];
  burn = [self box:@"スケールバーを付けて保存"
                 x:777
                 y:524
               sel:@selector(exportChange:)];
  burn.frame = NSMakeRect(777, 524, 278, 23);
  burn.enabled = NO;
  burn.toolTip =
      @"下の「計測」で校正すると使用できます。距離の線は書き出しません。";
  [self symbol:@"slider.horizontal.3" x:775 y:465];
  [self label:@"画質" x:803 y:462 w:48 size:15];
  once = [self action:@"自動調整"
                 icon:@"wand.and.stars"
                style:0
                 rect:NSMakeRect(858, 459, 94, 32)
                  sel:@selector(autoMode:)];
  once.enabled = NO;
  continuous = [self box:@"連続AUTO" x:961 y:464 sel:@selector(autoMode:)];
  continuous.frame = NSMakeRect(961, 464, 110, 23);
  continuous.toolTip = @"明るさ、コントラスト、赤と青を自動調整します";
  light = [self slider:@"明るさ" y:420 min:-100 max:100 val:0];
  contrast = [self slider:@"コントラスト" y:388 min:.25 max:2 val:1];
  red = [self slider:@"赤" y:356 min:.4 max:2 val:1];
  blue = [self slider:@"青" y:324 min:.4 max:2 val:1];
  light.trackFillColor = tone(0x68d8c4);
  contrast.trackFillColor = tone(0x68d8c4);
  red.trackFillColor = tone(0xf48083);
  blue.trackFillColor = tone(0x7eabff);
  items = [NSMutableArray array];
  for (int i = 0; i < 4; i++) {
    NSTextField *v = [self label:@"" x:1010 y:420 - i * 32 w:45 size:12];
    v.alignment = NSTextAlignmentRight;
    v.font = [NSFont monospacedDigitSystemFontOfSize:12 weight:0];
    v.textColor = tone(0xbfcbdc);
    [items addObject:v];
  }
  readouts = items;
  [self refreshValues];
  [self action:@"白基準を取得"
          icon:@"eyedropper"
         style:0
          rect:NSMakeRect(776, 279, 148, 32)
           sel:@selector(balance:)]
      .toolTip = @"白い視野で押すとRGBの平均から補正します";
  [self action:@"リセット"
          icon:@"arrow.counterclockwise"
         style:0
          rect:NSMakeRect(932, 279, 124, 32)
           sel:@selector(reset:)];
  flipX = [self box:@"左右反転" x:777 y:242 sel:@selector(adjust:)];
  flipY = [self box:@"上下反転" x:928 y:242 sel:@selector(adjust:)];
  [self symbol:@"ruler" x:775 y:188];
  [self label:@"計測" x:803 y:185 w:66 size:15];
  measureInfo = [self label:@"" x:870 y:187 w:184 size:13];
  measureInfo.alignment = NSTextAlignmentRight;
  measureInfo.textColor = tone(0x77e1c8);
  measure = [self box:@"距離を測る" x:777 y:148 sel:@selector(calibrate:)];
  measure.state = 1;
  view.measure = YES;
  bar = [self box:@"バーを表示" x:928 y:148 sel:@selector(calibrate:)];
  bar.enabled = NO;
  known = [NSTextField textFieldWithString:@""];
  known.placeholderString = @"実長 (µm)";
  known.frame = NSMakeRect(778, 103, 110, 30);
  known.bezelStyle = NSTextFieldRoundedBezel;
  [window.contentView addSubview:known];
  apply = [self action:@"校正"
                  icon:@"scope"
                 style:0
                  rect:NSMakeRect(896, 102, 87, 32)
                   sel:@selector(calibrate:)];
  clearScale = [self action:@"解除"
                       icon:nil
                      style:0
                       rect:NSMakeRect(991, 102, 65, 32)
                        sel:@selector(calibrate:)];
  foot = [self label:@"目盛りをドラッグし、実長を入力して校正。"
                   x:778
                   y:65
                   w:280
                size:12];
  foot.textColor = tone(0xb2bccc);
  [self label:@"ズーム変更後は再校正してください。" x:778 y:39 w:280 size:12]
      .textColor = tone(0x9caabd);
  for (NSView *v in window.contentView.subviews) {
    v.autoresizingMask =
        v == rail    ? NSViewMinXMargin | NSViewHeightSizable
        : v == view  ? NSViewWidthSizable | NSViewHeightSizable
        : v == empty ? NSViewWidthSizable | NSViewMinYMargin | NSViewMaxYMargin
        : v.frame.origin.x >= 752 ? NSViewMinXMargin | NSViewMinYMargin
        : v == stats              ? NSViewMinXMargin | NSViewMinYMargin
        : v.frame.origin.y >= 660 ? NSViewMinYMargin
        : v == message            ? NSViewWidthSizable
                                  : NSViewMaxYMargin;
  }
  [self updateDistance];
  [window center];
  [window makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
  [self go:check];
}
- (NSApplicationTerminateReply)applicationShouldTerminate:(NSApplication *)app {
  atomic_store(&stop, true);
  if (movie)
    [self finish];
  if (finalizing) {
    closing = YES;
    return NSTerminateLater;
  }
  return NSTerminateNow;
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
  return YES;
}
@end
int main(int argc, char **argv) {
  @autoreleasepool {
    if (argc == 2 && !strcmp(argv[1], "--test")) {
      W = 320;
      H = 240;
      NSMutableData *input = [NSMutableData dataWithLength:115200];
      uint8_t *p = input.mutableBytes;
      for (int i = 0; i < 300; i++) {
        memset(p + i * 384, 128, 128);
        memset(p + i * 384 + 128, i % 256, 256);
      }
      NSData *rgb = decode(input);
      const uint8_t *pixels = rgb.bytes;
      for (int y = 0; y < 240; y++)
        for (int x = 0; x < 320; x++)
          for (int ch = 0; ch < 3; ch++)
            if (pixels[3 * (320 * y + x) + ch] != ((y / 8 * 10 + x / 32) % 256))
              return 1;
      NSData *data =
          [image(rgb) representationUsingType:NSBitmapImageFileTypePNG
                                   properties:@{}];
      NSBitmapImageRep *b = [NSBitmapImageRep imageRepWithData:data];
      if (b.pixelsWide != 320 || b.pixelsHigh != 240)
        return 2;
      NSLog(@"PASS YUV + PNG %lu", data.length);
      return 0;
    }
    NSApplication *a = NSApplication.sharedApplication;
    Viewer *v = [Viewer new];
    a.delegate = v;
    [a setActivationPolicy:NSApplicationActivationPolicyRegular];
    [a run];
    return 0;
  }
}
