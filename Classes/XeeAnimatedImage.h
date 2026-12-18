#import "XeeMultiImage.h"

@class XeeCGImage;

/// An image that may be an animation whose frames are decoded as they play, one at a
/// time, into a single subimage (so a long animation doesn't sit in memory).
///
/// A subclass's loader calls -setAnimationWithFirstFrame:delays:loopCount: once it
/// has the first frame, and implements -createImageForFrame:. Until then, or if it
/// never does, the image behaves like any XeeMultiImage.
@interface XeeAnimatedImage : XeeMultiImage {
	NSArray<NSNumber *> *framedelays;
	NSInteger loopcount, loopsdone, animframe;
	XeeCGImage *animimage;
	NSTimer *animtimer;
}

/// Makes this image an animation showing `first`. `delays` holds each frame's delay in
/// seconds; `loops` is how many times to play (0 for forever). Call from the loader.
- (void)setAnimationWithFirstFrame:(XeeCGImage *)first
							delays:(NSArray<NSNumber *> *)delays
						 loopCount:(NSInteger)loops;

/// Decodes a frame, as an image XeeCGImage can show (8-bit grey or RGB). Subclasses
/// implement this; it's called on the main thread while the animation plays.
- (CGImageRef)createImageForFrame:(NSInteger)frame CF_RETURNS_RETAINED;

@property (readonly) BOOL isAnimation;

/// Browsers play delays under 11 ms at 100 ms; so does Xee.
+ (NSTimeInterval)normalizedDelay:(NSTimeInterval)delay;

@end

/// An image of 8-bit premultiplied ARGB pixels, in that byte order, which is Xee's own
/// (alpha ignored if `alpha` is NO), in `space` or sRGB if that is NULL or not RGB.
/// The pixels are copied.
CGImageRef XeeCreateImageFromARGB(const void *pixels, size_t width, size_t height, size_t bytesperrow,
								  BOOL alpha, CGColorSpaceRef space) CF_RETURNS_RETAINED;

/// `cgimage` itself if XeeCGImage can show it, else a copy drawn into 8-bit ARGB.
CGImageRef XeeCreateDisplayableImage(CGImageRef cgimage) CF_RETURNS_RETAINED;
