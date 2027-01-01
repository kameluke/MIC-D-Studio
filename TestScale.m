#define main appEntry
#import "Viewer.m"
#undef main
int main(){@autoreleasepool{
for(int w=320;w<=640;w*=2){
W=w;H=w*3/4;
NSMutableData *src=[NSMutableData dataWithLength:W*H*3];memset(src.mutableBytes,135,src.length);
NSBitmapImageRep *original=image(src);
ScalePlate *plate=[[ScalePlate alloc]initWithScale:0.5 width:W height:H];
NSBitmapImageRep *out=[plate composite:original];if(!out||memcmp(original.bitmapData,src.bytes,src.length))return 1;
for(NSString *ext in @[@"png",@"tiff"]){
NSData *data=[ext isEqual:@"png"]?[out representationUsingType:NSBitmapImageFileTypePNG properties:@{}]:out.TIFFRepresentation;
NSBitmapImageRep *decoded=[NSBitmapImageRep imageRepWithData:data];if(decoded.pixelsWide!=W||decoded.pixelsHigh!=H)return 2;
int longest=0;for(int j=0;j<H;j++){int run=0;for(int i=0;i<W;i++){
uint8_t value=decoded.bitmapData[decoded.bytesPerRow*j+i*decoded.bitsPerPixel/8];
if(j<H-plate.height-plate.margin&&value!=135)return 3;
if(value>=250)run++;else run=0;longest=MAX(run,longest);}}
NSLog(@"%@ %d • %.2f um = %d px",ext,W,plate.um,longest);if(longest!=(W==640?100:40))return 4;
}}return 0;}}
