#import <AVFoundation/AVFoundation.h>
static double now(void) { return NSProcessInfo.processInfo.systemUptime; }
static NSString *stamp(void) {
  NSDateFormatter *f = [NSDateFormatter new];
  f.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
  f.dateFormat = @"yyyyMMdd-HHmmss-SSS";
  return [f stringFromDate:NSDate.date];
}
@interface Movie : NSObject
@property AVAssetWriter *writer;
@property AVAssetWriterInput *input;
@property AVAssetWriterInputPixelBufferAdaptor *adaptor;
@property double origin;
@property NSInteger frames;
@end
@implementation Movie
- (instancetype)initWithURL:(NSURL *)url error:(NSError **)e {
  if ((self = [super init])) {
    _writer = [[AVAssetWriter alloc] initWithURL:url
                                        fileType:AVFileTypeMPEG4
                                           error:e];
    if (!_writer)
      return nil;
    _input = [AVAssetWriterInput
        assetWriterInputWithMediaType:AVMediaTypeVideo
                       outputSettings:@{
                         AVVideoCodecKey : AVVideoCodecTypeH264,
                         AVVideoWidthKey : @(W),
                         AVVideoHeightKey : @(H),
                         AVVideoCompressionPropertiesKey : @{
                           AVVideoAverageBitRateKey : @3000000,
                           AVVideoAllowFrameReorderingKey : @NO
                         }
                       }];
    _input.expectsMediaDataInRealTime = YES;
    _adaptor = [AVAssetWriterInputPixelBufferAdaptor
        assetWriterInputPixelBufferAdaptorWithAssetWriterInput:_input
                                   sourcePixelBufferAttributes:@{
                                     (NSString *)
                                     kCVPixelBufferPixelFormatTypeKey :
                                         @(kCVPixelFormatType_32BGRA),
                                     (NSString *)kCVPixelBufferWidthKey : @(W),
                                     (NSString *)kCVPixelBufferHeightKey : @(H)
                                   }];
    if (![_writer canAddInput:_input])
      return nil;
    [_writer addInput:_input];
    if (![_writer startWriting]) {
      *e = _writer.error;
      return nil;
    }
    [_writer startSessionAtSourceTime:kCMTimeZero];
  }
  return self;
}
- (BOOL)push:(NSBitmapImageRep *)b at:(double)t {
  if (_writer.status != AVAssetWriterStatusWriting)
    return NO;
  if (!_input.readyForMoreMediaData)
    return YES;
  CVPixelBufferRef pb = NULL;
  if (!_adaptor.pixelBufferPool ||
      CVPixelBufferPoolCreatePixelBuffer(NULL, _adaptor.pixelBufferPool, &pb))
    return NO;
  CVPixelBufferLockBaseAddress(pb, 0);
  for (int y = 0; y < H; y++) {
    uint8_t *d = (uint8_t *)CVPixelBufferGetBaseAddress(pb) +
                 y * CVPixelBufferGetBytesPerRow(pb),
            *p = b.bitmapData + y * b.bytesPerRow;
    for (int x = 0; x < W; x++, p += 3) {
      *d++ = p[2];
      *d++ = p[1];
      *d++ = p[0];
      *d++ = 255;
    }
  }
  CVPixelBufferUnlockBaseAddress(pb, 0);
  if (!_frames)
    _origin = t;
  BOOL ok =
      [_adaptor appendPixelBuffer:pb
             withPresentationTime:CMTimeMakeWithSeconds(t - _origin, 60000)];
  CVPixelBufferRelease(pb);
  if (ok)
    _frames++;
  return ok;
}
- (void)finish:(void (^)(NSString *))handler {
  if (!_frames || _writer.status != AVAssetWriterStatusWriting) {
    NSString *why = _writer.error.localizedDescription ?: @"映像がありません";
    [_writer cancelWriting];
    handler(why);
    return;
  }
  [_writer endSessionAtSourceTime:CMTimeMakeWithSeconds(
                                      MAX(.1, now() - _origin), 60000)];
  [_input markAsFinished];
  [_writer finishWritingWithCompletionHandler:^{
    UI(handler(self.writer.status==AVAssetWriterStatusCompleted?nil:self.writer.error.localizedDescription?:@"録画エラー"););
  }];
}
@end
// Coordinates use the original image pixels even after a window resize.
#import "Scale.h"
@interface Scope : NSView
@property ScalePlate *plate;
@property NSImage *picture;
@property NSPoint a, b;
@property double scale;
@property BOOL measure, bar;
@property(copy) void (^changed)(void);
@end
@implementation Scope
- (BOOL)isFlipped {
  return YES;
}
- (NSRect)area {
  CGFloat s = MIN(self.bounds.size.width / W, self.bounds.size.height / H);
  return NSMakeRect((self.bounds.size.width - W * s) / 2,
                    (self.bounds.size.height - H * s) / 2, W * s, H * s);
}
- (NSPoint)pos:(NSEvent *)e {
  NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
  NSRect r = self.area;
  return NSMakePoint(MIN(W, MAX(0, (p.x - r.origin.x) * W / r.size.width)),
                     MIN(H, MAX(0, (p.y - r.origin.y) * H / r.size.height)));
}
- (void)mouseDown:(NSEvent *)e {
  if (!_picture || !_measure)
    return;
  _a = _b = [self pos:e];
  self.changed();
  self.needsDisplay = YES;
}
- (void)mouseDragged:(NSEvent *)e {
  if (!_picture || !_measure)
    return;
  _b = [self pos:e];
  self.changed();
  self.needsDisplay = YES;
}
- (double)dist {
  return hypot(_a.x - _b.x, _a.y - _b.y);
}
- (NSString *)value {
  return _scale > 0 ? S(@"%.2f µm", self.dist * _scale)
                    : S(@"%.1f px", self.dist);
}
- (void)drawRect:(NSRect)rect {
  [[NSColor colorWithWhite:.045 alpha:1] setFill];
  NSRectFill(self.bounds);
  if (!_picture)
    return;
  NSRect r = self.area;
  [_picture drawInRect:r
              fromRect:NSZeroRect
             operation:NSCompositingOperationCopy
              fraction:1
        respectFlipped:YES
                 hints:nil];
  [NSGraphicsContext saveGraphicsState];
  [NSBezierPath clipRect:r];
  CGFloat s = r.size.width / W;
  if (_measure && self.dist > 0) {
    NSPoint a = {r.origin.x + _a.x * s, r.origin.y + _a.y * s},
            b = {r.origin.x + _b.x * s, r.origin.y + _b.y * s};
    NSBezierPath *line = [NSBezierPath bezierPath];
    [line moveToPoint:a];
    [line lineToPoint:b];
    [NSColor.blackColor setStroke];
    line.lineWidth = 4;
    [line stroke];
    [NSColor.systemYellowColor setStroke];
    line.lineWidth = 2;
    [line stroke];
    for (NSValue *v in
         @[ [NSValue valueWithPoint:a], [NSValue valueWithPoint:b] ]) {
      NSPoint p = v.pointValue;
      [NSColor.systemYellowColor setFill];
      [[NSBezierPath
          bezierPathWithOvalInRect:NSMakeRect(p.x - 4, p.y - 4, 8, 8)] fill];
    }
    [self.value
           drawAtPoint:NSMakePoint(MIN(NSMaxX(r) - 100, MAX(NSMinX(r), b.x)),
                                   MAX(NSMinY(r), b.y - 23))
        withAttributes:@{
          NSFontAttributeName : [NSFont boldSystemFontOfSize:14],
          NSForegroundColorAttributeName : NSColor.whiteColor,
          NSBackgroundColorAttributeName : NSColor.blackColor
        }];
  }
  if (_bar && _plate) {
    [_plate.preview drawInRect:NSMakeRect(r.origin.x + s * _plate.margin,
                                          NSMaxY(r) - s * (_plate.height +
                                                           _plate.margin),
                                          s * _plate.width, s * _plate.height)
                      fromRect:NSZeroRect
                     operation:NSCompositingOperationSourceOver
                      fraction:1
                respectFlipped:YES
                         hints:nil];
  }
  [NSGraphicsContext restoreGraphicsState];
}
@end
