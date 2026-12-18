#import "XeeAnimatedImage.h"

@interface XeeImageIOImage : XeeAnimatedImage {
	CGImageSourceRef source;
	int current_image;

	// Animations (APNG, animated WebP and AVIF, HEIC sequences) decode their frames
	// from this source over the whole file, which outlives the loader.
	CGImageSourceRef animsource;
}

/// Whether ImageIO decodes this type identifier on the running system.
+ (BOOL)canDecodeType:(NSString *)uti;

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
