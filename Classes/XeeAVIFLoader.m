#import "XeeAVIFLoader.h"
#import "XeeImageIOLoader.h"
#import "XeeCGImage.h"

#include "libavif/include/avif/avif.h"

// The EXIF orientation matching an image's irot (anticlockwise quarter turns, applied
// first) and imir (mirror: axis 0 flips top and bottom, axis 1 left and right) boxes.
// libavif has the same table internally, but doesn't export it.
static int XeeEXIFOrientationForAVIF(const avifImage *image)
{
	int angle = (image->transformFlags & AVIF_TRANSFORM_IROT) ? image->irot.angle & 3 : 0;
	int mirror = (image->transformFlags & AVIF_TRANSFORM_IMIR) ? 1 + (image->imir.axis & 1) : 0;
	static const int orientations[4][3] = {
		// no mirror, top-bottom, left-right
		{ 1, 4, 2 }, // no turn
		{ 8, 5, 7 }, // 90 degrees anticlockwise
		{ 3, 2, 4 }, // 180 degrees
		{ 6, 7, 5 }, // 270 degrees anticlockwise
	};
	return orientations[angle][mirror];
}

@implementation XeeAVIFImage {
	NSData *filedata; // the decoder reads from this
	avifDecoder *decoder;
	CGColorSpaceRef colorspace;
	BOOL hasalpha;
	NSArray<NSNumber *> *delays;
	NSInteger loops;
}

+ (NSArray *)fileTypes
{
	return @[ @"avif", @"avifs", @"public.avif", @"public.avis" ];
}

+ (BOOL)isAVIF:(NSData *)block
{
	// An ISO media file starts with an ftyp box: size, "ftyp", major brand, minor
	// version, then compatible brands to the end of the box.
	const uint8_t *bytes = [block bytes];
	NSUInteger length = [block length];
	if (length < 16 || memcmp(bytes + 4, "ftyp", 4) != 0)
		return NO;
	NSUInteger boxsize = (NSUInteger)bytes[0] << 24 | bytes[1] << 16 | bytes[2] << 8 | bytes[3];
	if (boxsize < 16 || boxsize > length)
		boxsize = length;
	for (NSUInteger pos = 8; pos + 4 <= boxsize; pos += 4) {
		if (pos == 12)
			continue; // minor version, not a brand
		if (memcmp(bytes + pos, "avif", 4) == 0 || memcmp(bytes + pos, "avis", 4) == 0)
			return YES;
	}
	return NO;
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes
{
	// ImageIO decodes AVIF from macOS 13 on; it gets those files after this class declines.
	// The hidden default XeePreferBundledDecoders makes this decoder take the file anyway,
	// to try it on systems that don't need it.
	return [self isAVIF:block] && (![XeeImageIOImage canDecodeType:@"public.avif"] ||
		[[NSUserDefaults standardUserDefaults] boolForKey:@"XeePreferBundledDecoders"]);
}

- (void)dealloc
{
	if (decoder)
		avifDecoderDestroy(decoder);
	CGColorSpaceRelease(colorspace);
}

static CGColorSpaceRef XeeCreateColorSpaceForAVIF(const avifImage *image)
{
	if (image->icc.size) {
		CFDataRef icc = CFDataCreate(kCFAllocatorDefault, image->icc.data, image->icc.size);
		CGColorSpaceRef space = CGColorSpaceCreateWithICCData(icc);
		CFRelease(icc);
		if (space)
			return space;
	}
	switch (image->colorPrimaries) {
		case AVIF_COLOR_PRIMARIES_SMPTE432:
			return CGColorSpaceCreateWithName(kCGColorSpaceDisplayP3);
		case AVIF_COLOR_PRIMARIES_BT2020:
			return CGColorSpaceCreateWithName(kCGColorSpaceITUR_2020);
		default:
			return CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	}
}

- (SEL)initLoader
{
	CSHandle *handle = [self handle];
	[handle seekToFileOffset:0];
	filedata = [handle remainingFileContents];
	if (!filedata)
		return NULL;

	decoder = avifDecoderCreate();
	if (!decoder)
		return NULL;
	// Show what browsers show: files that bend the rules a little still open.
	decoder->strictFlags = AVIF_STRICT_DISABLED;
	decoder->maxThreads = (int)MIN([[NSProcessInfo processInfo] activeProcessorCount], 8);
	decoder->ignoreXMP = AVIF_TRUE;

	if (avifDecoderSetIOMemory(decoder, [filedata bytes], [filedata length]) != AVIF_RESULT_OK)
		return NULL;
	if (avifDecoderParse(decoder) != AVIF_RESULT_OK)
		return NULL;

	width = decoder->image->width;
	height = decoder->image->height;
	hasalpha = decoder->alphaPresent;

	NSMutableArray *framedelays = [NSMutableArray arrayWithCapacity:decoder->imageCount];
	for (int i = 0; i < decoder->imageCount; i++) {
		avifImageTiming timing;
		double duration = avifDecoderNthImageTiming(decoder, i, &timing) == AVIF_RESULT_OK ? timing.duration : 0;
		[framedelays addObject:@([XeeAnimatedImage normalizedDelay:duration])];
	}
	delays = framedelays;
	// A repetition count n means n + 1 plays.
	loops = decoder->repetitionCount >= 0 ? decoder->repetitionCount + 1 : 0;

	[self setFormat:decoder->imageCount > 1 ? @"AVIF sequence" : @"AVIF"];
	[self setDepthRGB:decoder->image->depth alpha:hasalpha floating:NO];

	return @selector(loadFirstFrame);
}

- (SEL)loadFirstFrame
{
	CGImageRef cgimage = [self createImageForFrame:0];
	XeeCGImage *image = cgimage ? [[XeeCGImage alloc] initWithCGImage:cgimage] : nil;
	CGImageRelease(cgimage);
	if (!image)
		return NULL;
	[image setDepthRGB:decoder->image->depth alpha:hasalpha floating:NO];
	[image setCorrectOrientation:XeeEXIFOrientationForAVIF(decoder->image)];

	if (decoder->imageCount > 1) {
		[self setAnimationWithFirstFrame:image delays:delays loopCount:loops];
	} else {
		[self addSubImage:image];
		[image setCompleted];
		// A still image needs the decoder no longer.
		avifDecoderDestroy(decoder);
		decoder = NULL;
		filedata = nil;
	}

	loaded = YES;
	return NULL;
}

- (CGImageRef)createImageForFrame:(NSInteger)frame
{
	if (!decoder || avifDecoderNthImage(decoder, (uint32_t)frame) != AVIF_RESULT_OK)
		return NULL;

	avifImage *image = decoder->image;
	if (!colorspace)
		colorspace = XeeCreateColorSpaceForAVIF(image);

	// Xee shows 8 bits per channel; deeper AVIFs are reduced here.
	avifRGBImage rgb;
	avifRGBImageSetDefaults(&rgb, image);
	rgb.format = AVIF_RGB_FORMAT_ARGB; // Xee's own byte order
	rgb.depth = 8;
	rgb.alphaPremultiplied = AVIF_TRUE;
	rgb.maxThreads = decoder->maxThreads;
	if (avifRGBImageAllocatePixels(&rgb) != AVIF_RESULT_OK)
		return NULL;

	CGImageRef result = NULL;
	if (avifImageYUVToRGB(image, &rgb) == AVIF_RESULT_OK)
		result = XeeCreateImageFromARGB(rgb.pixels, rgb.width, rgb.height, rgb.rowBytes, hasalpha, colorspace);
	avifRGBImageFreePixels(&rgb);
	return result;
}

@end
