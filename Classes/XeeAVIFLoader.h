#import "XeeAnimatedImage.h"

/// AVIF, still and image sequences, through the bundled libavif and dav1d. Only used
/// where ImageIO can't decode AVIF itself (before macOS 13).
@interface XeeAVIFImage : XeeAnimatedImage

+ (NSArray<NSString *> *)fileTypes;
+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes;
/// Whether the block starts like an AVIF file (an ISO media file with an avif or avis brand).
+ (BOOL)isAVIF:(NSData *)block;

@end
