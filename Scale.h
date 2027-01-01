#import <CoreText/CoreText.h>
// Match display and export by composing a small, native-pixel RGBA badge once.
static double barLength(double scale, int width) {
  if (scale <= 0 || !isfinite(scale))
    return 0;
  double target = width * scale * .24, unit = pow(10, floor(log10(target)));
  return unit * (target >= 5 * unit ? 5 : target >= 2 * unit ? 2 : 1);
}
@interface ScalePlate : NSObject
@property NSData *rgba;
@property NSImage *preview;
@property NSInteger width, height, margin;
@property double um, cal;
@property int w, h;
@end
@implementation ScalePlate
- (instancetype)initWithScale:(double)scale
                        width:(int)width
                       height:(int)height {
  if (!(self = [super init]) || scale <= 0 || !isfinite(scale))
    return nil;
  _cal = scale;
  _w = width;
  _h = height;
  _um = barLength(scale, width);
  BOOL big = width >= 640;
  _margin = big ? 14 : 8;
  CGFloat line = _um / scale, pad = big ? 10 : 7, thick = big ? 4 : 3,
          fontSize = big ? 15 : 11;
  _height = big ? 43 : 32;
  NSString *label = S(@"%.5g µm", _um);
  CTFontRef font =
      CTFontCreateWithName(CFSTR("Helvetica-Bold"), fontSize, NULL);
  CGColorRef white = CGColorCreateGenericRGB(1, 1, 1, 1);
  CTLineRef text = CTLineCreateWithAttributedString(
      (__bridge CFAttributedStringRef)[[NSAttributedString alloc]
          initWithString:label
              attributes:@{
                (__bridge NSString *)kCTFontAttributeName : (__bridge id)font,
                (__bridge NSString *)
                kCTForegroundColorAttributeName : (__bridge id)white
              }]);
  CGFloat tw = CTLineGetTypographicBounds(text, NULL, NULL, NULL);
  _width = ceil(MAX(line, tw) + 2 * pad);
  NSMutableData *data = [NSMutableData dataWithLength:_width * _height * 4];
  CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
  CGContextRef g = CGBitmapContextCreate(
      data.mutableBytes, _width, _height, 8, _width * 4, space,
      kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
  CGColorSpaceRelease(space);
  CGPathRef path = CGPathCreateWithRoundedRect(
      CGRectMake(0, 0, _width, _height), 5, 5, NULL);
  CGContextSetRGBFillColor(g, 0.025, 0.035, 0.055, .84);
  CGContextAddPath(g, path);
  CGContextFillPath(g);
  CGPathRelease(path);
  CGContextSetRGBFillColor(g, 1, 1, 1, 1);
  CGContextFillRect(
      g, CGRectMake(floor((_width - line) / 2), pad - 1, line, thick));
  CGContextSetTextPosition(g, round((_width - tw) / 2), big ? 21 : 15);
  CTLineDraw(text, g);
  CGImageRef snapshot = CGBitmapContextCreateImage(g);
  _preview = [[NSImage alloc] initWithCGImage:snapshot
                                         size:NSMakeSize(_width, _height)];
  CGImageRelease(snapshot);
  CGContextRelease(g);
  CFRelease(text);
  CFRelease(font);
  CGColorRelease(white);
  _rgba = data;
  return self;
}
- (NSBitmapImageRep *)composite:(NSBitmapImageRep *)frame {
  if (!frame || frame.pixelsWide != _w || frame.pixelsHigh != _h || _w != W ||
      _h != H || _width + _margin > W || _height + _margin > H)
    return nil;
  NSBitmapImageRep *out = image([NSData dataWithBytesNoCopy:frame.bitmapData
                                                     length:W * H * 3
                                               freeWhenDone:NO]);
  const uint8_t *p = _rgba.bytes;
  for (int y = 0; y < _height; y++) {
    uint8_t *d = out.bitmapData +
                 (H - _height - _margin + y) * out.bytesPerRow + 3 * _margin;
    for (int x = 0; x < _width; x++, d += 3, p += 4)
      for (int i = 0; i < 3; i++)
        d[i] = MIN(255, p[i] + (d[i] * (255 - p[3]) + 127) / 255);
  }
  return out;
}
@end
