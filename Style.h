static NSColor *tone(int x) {
  return [NSColor colorWithSRGBRed:((x >> 16) & 255) / 255.
                             green:((x >> 8) & 255) / 255.
                              blue:(x & 255) / 255.
                             alpha:1];
}
static NSImage *glyph(NSString *name, CGFloat size) {
  NSImage *icon = [NSImage imageWithSystemSymbolName:name
                            accessibilityDescription:nil];
  return [icon imageWithSymbolConfiguration:
                   [NSImageSymbolConfiguration
                       configurationWithPointSize:size
                                           weight:NSFontWeightMedium]];
}
@interface ActionButton : NSButton
@property int style;
@property NSString *symbol;
@end
@implementation ActionButton
- (void)setTitle:(NSString *)s {
  [super setTitle:s];
  self.needsDisplay = YES;
}
- (void)setEnabled:(BOOL)v {
  [super setEnabled:v];
  self.needsDisplay = YES;
}
- (void)drawRect:(NSRect)dirty {
  BOOL primary = _style == 1, rec = _style == 2, tab = _style == 3,
       selected = tab && self.state;
  NSColor *ink = primary    ? tone(0x062426)
                 : rec      ? NSColor.whiteColor
                 : selected ? tone(0x72eed7)
                 : tab      ? tone(0xa5afbf)
                            : tone(0xe7eaf1);
  NSColor *fill = primary    ? tone(0x68e1ce)
                  : rec      ? tone(0xd64156)
                  : selected ? tone(0x224846)
                  : tab      ? NSColor.clearColor
                             : tone(0x303946);
  if (!self.enabled) {
    fill = tone(0x29323c);
    ink = tone(0x8994a6);
  }
  if (self.highlighted)
    fill = [fill blendedColorWithFraction:.14 ofColor:NSColor.whiteColor];
  [fill setFill];
  [[NSBezierPath bezierPathWithRoundedRect:self.bounds
                                   xRadius:tab ? 8 : 10
                                   yRadius:tab ? 8 : 10] fill];
  NSDictionary *attr = @{
    NSFontAttributeName : [NSFont systemFontOfSize:primary || rec ? 14 : 12
                                            weight:NSFontWeightSemibold],
    NSForegroundColorAttributeName : ink
  };
  NSSize sz = [self.title sizeWithAttributes:attr];
  NSImage *im = glyph(_symbol ?: @"", primary || rec ? 15 : 13);
  CGFloat x = round(
      (self.bounds.size.width - sz.width - (im ? im.size.width + 6 : 0)) / 2);
  if (im) {
    NSImage *mark =
        [NSImage imageWithSize:im.size
                       flipped:NO
                drawingHandler:^BOOL(NSRect r) {
                  [im drawInRect:r];
                  [ink set];
                  NSRectFillUsingOperation(r, NSCompositingOperationSourceIn);
                  return YES;
                }];
    [mark drawInRect:NSMakeRect(
                         x,
                         round((self.bounds.size.height - im.size.height) / 2),
                         im.size.width, im.size.height)
              fromRect:NSZeroRect
             operation:NSCompositingOperationSourceOver
              fraction:1
        respectFlipped:YES
                 hints:nil];
    x += im.size.width + 6;
  }
  [self.title
         drawAtPoint:NSMakePoint(
                         x, round((self.bounds.size.height - sz.height) / 2))
      withAttributes:attr];
}
@end
