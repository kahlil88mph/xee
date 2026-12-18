#import "XeeAnimatedImage.h"

/// WebP, still and animated, through the bundled libwebp. Only used where ImageIO
/// can't decode WebP itself (before macOS 11).
@interface XeeWebPImage : XeeAnimatedImage

+ (NSArray<NSString *> *)fileTypes;
+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes;
/// Whether the block starts like a WebP file, whatever decodes it.
+ (BOOL)isWebP:(NSData *)block;

@end
