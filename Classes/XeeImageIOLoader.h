#import "XeeMultiImage.h"


@class XeeCGImage;

@interface XeeImageIOImage : XeeMultiImage {
	CGImageSourceRef source;
	int current_image;

	// Animated images (APNG, animated WebP and AVIF, HEIC sequences) are decoded
	// one frame at a time into a single subimage, from their own image source
	// that outlives the loader.
	CGImageSourceRef animsource;
	NSArray<NSNumber *> *framedelays;
	NSInteger loopcount, loopsdone, animframe;
	XeeCGImage *animimage;
	NSTimer *animtimer;
}

+ (NSArray<NSString *> *)fileTypes;
+ (BOOL)canOpenFile:(NSString *)name
		 firstBlock:(NSData *)block
		 attributes:(NSDictionary *)attributes;

- (SEL)initLoader;
- (void)deallocLoader;
- (SEL)loadImage;
- (SEL)loadThumbnail;
- (SEL)loadAnimation;

/// The delay before the next frame, in seconds, from a frame's ImageIO properties,
/// or nil if the frame has none (so the image isn't an animation).
+ (NSNumber *)frameDelayFromProperties:(NSDictionary *)cgproperties;

- (void)setDepthForImage:(XeeImage *)image
			  properties:(NSDictionary *)properties;
- (NSString *)formatForType:(NSString *)type;

- (NSArray *)convertCGProperties:(NSDictionary *)cgproperties;
- (NSArray *)convertCGPropertyValues:(NSDictionary *)cgproperties
					   imageIOBundle:(NSBundle *)imageio;

@end
