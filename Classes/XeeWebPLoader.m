#import "XeeWebPLoader.h"
#import "XeeImageIOLoader.h"
#import "XeeCGImage.h"

#include "libwebp/src/webp/demux.h"

@implementation XeeWebPImage {
	NSData *filedata; // the decoder reads from this
	WebPAnimDecoder *decoder;
	NSInteger decodedframe; // the frame the decoder last produced, -1 for none
	CGColorSpaceRef colorspace;
	BOOL hasalpha;
	NSInteger framecount;
	NSArray<NSNumber *> *delays;
	NSInteger loops;
}

+ (NSArray *)fileTypes
{
	return @[ @"webp", @"org.webmproject.webp" ];
}

+ (BOOL)isWebP:(NSData *)block
{
	const uint8_t *bytes = [block bytes];
	return [block length] >= 12 && memcmp(bytes, "RIFF", 4) == 0 && memcmp(bytes + 8, "WEBP", 4) == 0;
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes
{
	// ImageIO decodes WebP from macOS 11 on; it gets those files after this class declines.
	// The hidden default XeePreferBundledDecoders makes this decoder take the file anyway,
	// to try it on systems that don't need it.
	return [self isWebP:block] && (![XeeImageIOImage canDecodeType:@"org.webmproject.webp"] ||
		[[NSUserDefaults standardUserDefaults] boolForKey:@"XeePreferBundledDecoders"]);
}

- (void)dealloc
{
	if (decoder)
		WebPAnimDecoderDelete(decoder);
	CGColorSpaceRelease(colorspace);
}

- (SEL)initLoader
{
	CSHandle *handle = [self handle];
	[handle seekToFileOffset:0];
	filedata = [handle remainingFileContents];
	if (![XeeWebPImage isWebP:filedata])
		return NULL;

	WebPData webpdata = { [filedata bytes], [filedata length] };
	WebPAnimDecoderOptions options;
	if (!WebPAnimDecoderOptionsInit(&options))
		return NULL;
	// The animation decoder only gives (premultiplied) RGBA or BGRA; BGRA is turned into
	// Xee's ARGB by reversing each pixel's bytes.
	options.color_mode = MODE_bgrA;
	options.use_threads = 0;
	decoder = WebPAnimDecoderNew(&webpdata, &options);
	if (!decoder)
		return NULL;
	decodedframe = -1;

	WebPAnimInfo info;
	if (!WebPAnimDecoderGetInfo(decoder, &info))
		return NULL;
	width = info.canvas_width;
	height = info.canvas_height;
	framecount = info.frame_count;
	loops = info.loop_count; // 0 is forever, as Xee counts

	const WebPDemuxer *demux = WebPAnimDecoderGetDemuxer(decoder);
	uint32_t flags = WebPDemuxGetI(demux, WEBP_FF_FORMAT_FLAGS);
	hasalpha = (flags & ALPHA_FLAG) != 0;

	WebPChunkIterator chunk;
	if ((flags & ICCP_FLAG) && WebPDemuxGetChunk(demux, "ICCP", 1, &chunk)) {
		CFDataRef icc = CFDataCreate(kCFAllocatorDefault, chunk.chunk.bytes, chunk.chunk.size);
		colorspace = CGColorSpaceCreateWithICCData(icc);
		CFRelease(icc);
		WebPDemuxReleaseChunkIterator(&chunk);
	}

	NSMutableArray *framedelays = [NSMutableArray arrayWithCapacity:framecount];
	WebPIterator iter;
	if (WebPDemuxGetFrame(demux, 1, &iter)) {
		do {
			[framedelays addObject:@([XeeAnimatedImage normalizedDelay:iter.duration / 1000.0])];
		} while (WebPDemuxNextFrame(&iter));
		WebPDemuxReleaseIterator(&iter);
	}
	delays = framedelays;

	[self setFormat:@"WebP"];
	[self setDepthRGB:8 alpha:hasalpha floating:NO];

	return @selector(loadFirstFrame);
}

- (SEL)loadFirstFrame
{
	CGImageRef cgimage = [self createImageForFrame:0];
	XeeCGImage *image = cgimage ? [[XeeCGImage alloc] initWithCGImage:cgimage] : nil;
	CGImageRelease(cgimage);
	if (!image)
		return NULL;
	[image setDepthRGB:8 alpha:hasalpha floating:NO];

	if (framecount > 1 && [delays count] == (NSUInteger)framecount) {
		[self setAnimationWithFirstFrame:image delays:delays loopCount:loops];
	} else {
		[self addSubImage:image];
		[image setCompleted];
		// A still image needs the decoder no longer.
		WebPAnimDecoderDelete(decoder);
		decoder = NULL;
		filedata = nil;
	}

	loaded = YES;
	return NULL;
}

- (CGImageRef)createImageForFrame:(NSInteger)frame
{
	if (!decoder)
		return NULL;

	// Frames build on the ones before them, so going back means starting over.
	if (frame <= decodedframe) {
		WebPAnimDecoderReset(decoder);
		decodedframe = -1;
	}

	uint8_t *pixels = NULL;
	while (decodedframe < frame) {
		int timestamp;
		if (!WebPAnimDecoderGetNext(decoder, &pixels, &timestamp))
			return NULL;
		decodedframe++;
	}
	if (!pixels)
		return NULL;

	NSUInteger count = (NSUInteger)width * height;
	NSMutableData *argb = [NSMutableData dataWithBytes:pixels length:count * 4];
	uint32_t *words = [argb mutableBytes];
	for (NSUInteger i = 0; i < count; i++)
		words[i] = OSSwapInt32(words[i]);
	return XeeCreateImageFromARGB(words, width, height, width * 4, hasalpha, colorspace);
}

@end
