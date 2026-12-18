//
//  XeePNGLoaderTests.m
//  XeeTests
//
//  Decodes generated PNGs of every color type, bit depth and interlace mode
//  with XeePNGImage (bundled libpng) and with ImageIO, and checks that both
//  produce the same pixels.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeePNGLoader.h"

// Color types, as numbered by the PNG specification.
enum {
	PNGGray = 0,
	PNGRGB = 2,
	PNGPalette = 3,
	PNGGrayAlpha = 4,
	PNGRGBA = 6,
};

static const int TestWidth = 37, TestHeight = 23; // odd sizes exercise partial bytes and Adam7 edges

#pragma mark - PNG writer

static uint32_t CRC32(const uint8_t *bytes, size_t length, uint32_t crc)
{
	crc = ~crc;
	for (size_t i = 0; i < length; i++) {
		crc ^= bytes[i];
		for (int k = 0; k < 8; k++)
			crc = (crc >> 1) ^ (0xedb88320 & (0 - (crc & 1)));
	}
	return ~crc;
}

static void AppendUInt32BE(NSMutableData *data, uint32_t value)
{
	uint8_t bytes[4] = { value >> 24, value >> 16, value >> 8, value };
	[data appendBytes:bytes length:4];
}

static void AppendChunk(NSMutableData *png, const char *type, NSData *payload)
{
	AppendUInt32BE(png, (uint32_t)[payload length]);
	NSMutableData *body = [NSMutableData dataWithBytes:type length:4];
	[body appendData:payload];
	[png appendData:body];
	AppendUInt32BE(png, CRC32([body bytes], [body length], 0));
}

// A zlib stream made of stored (uncompressed) deflate blocks.
static NSData *ZlibStored(NSData *raw)
{
	NSMutableData *out = [NSMutableData dataWithBytes:"\x78\x01" length:2];
	const uint8_t *bytes = [raw bytes];
	NSUInteger length = [raw length], pos = 0;
	do {
		NSUInteger n = MIN(length - pos, 65535);
		uint8_t header[5] = { pos + n == length ? 1 : 0, n & 0xff, n >> 8, ~n & 0xff, (~n >> 8) & 0xff };
		[out appendBytes:header length:5];
		[out appendBytes:bytes + pos length:n];
		pos += n;
	} while (pos < length);

	uint32_t a = 1, b = 0;
	for (NSUInteger i = 0; i < length; i++) {
		a = (a + bytes[i]) % 65521;
		b = (b + a) % 65521;
	}
	AppendUInt32BE(out, (b << 16) | a);
	return out;
}

static int ChannelCount(int colortype)
{
	switch (colortype) {
		case PNGGray: return 1;
		case PNGRGB: return 3;
		case PNGPalette: return 1;
		case PNGGrayAlpha: return 2;
		default: return 4;
	}
}

// Deterministic, varied sample values that cover the full range of the bit depth.
static unsigned SampleValue(int x, int y, int c, int bitdepth, int palettesize)
{
	unsigned v = (unsigned)(x * 7 + y * 13 + c * 29 + (x * y) % 5);
	if (palettesize)
		return v % palettesize;
	unsigned max = (1u << bitdepth) - 1;
	if (bitdepth == 16)
		return (v * 2731u) & max;
	return (v * 37u) & max;
}

static void AppendRow(NSMutableData *raw, int y, const int *xs, int count, int colortype, int bitdepth, int palettesize)
{
	uint8_t filter = 0;
	[raw appendBytes:&filter length:1];
	int channels = ChannelCount(colortype);
	if (bitdepth < 8) {
		int bitpos = 0;
		uint8_t byte = 0;
		for (int i = 0; i < count; i++) {
			unsigned v = SampleValue(xs[i], y, 0, bitdepth, palettesize);
			byte |= v << (8 - bitdepth - bitpos);
			bitpos += bitdepth;
			if (bitpos == 8) {
				[raw appendBytes:&byte length:1];
				byte = 0;
				bitpos = 0;
			}
		}
		if (bitpos)
			[raw appendBytes:&byte length:1];
	} else {
		for (int i = 0; i < count; i++) {
			for (int c = 0; c < channels; c++) {
				unsigned v = SampleValue(xs[i], y, c, bitdepth, palettesize);
				if (bitdepth == 16) {
					uint8_t two[2] = { v >> 8, v };
					[raw appendBytes:two length:2];
				} else {
					uint8_t one = v;
					[raw appendBytes:&one length:1];
				}
			}
		}
	}
}

static NSData *MakePNG(int colortype, int bitdepth, BOOL interlaced, int palettesize, BOOL graypalette, BOOL transparency)
{
	NSMutableData *png = [NSMutableData dataWithBytes:"\x89PNG\r\n\x1a\n" length:8];

	NSMutableData *ihdr = [NSMutableData data];
	AppendUInt32BE(ihdr, TestWidth);
	AppendUInt32BE(ihdr, TestHeight);
	uint8_t rest[5] = { bitdepth, colortype, 0, 0, interlaced ? 1 : 0 };
	[ihdr appendBytes:rest length:5];
	AppendChunk(png, "IHDR", ihdr);

	if (colortype == PNGPalette) {
		NSMutableData *plte = [NSMutableData data];
		for (int i = 0; i < palettesize; i++) {
			uint8_t g = (uint8_t)(i * 255 / MAX(palettesize - 1, 1));
			uint8_t rgb[3] = { g, graypalette ? g : (uint8_t)(255 - g), graypalette ? g : (uint8_t)((i * 97) & 0xff) };
			[plte appendBytes:rgb length:3];
		}
		AppendChunk(png, "PLTE", plte);
	}
	if (transparency) {
		NSMutableData *trns = [NSMutableData data];
		if (colortype == PNGPalette) {
			for (int i = 0; i < palettesize; i++) {
				uint8_t a = (uint8_t)((i * 53) & 0xff);
				[trns appendBytes:&a length:1];
			}
		} else if (colortype == PNGGray) {
			unsigned key = SampleValue(3, 4, 0, bitdepth, 0);
			uint8_t two[2] = { key >> 8, key };
			[trns appendBytes:two length:2];
		} else if (colortype == PNGRGB) {
			for (int c = 0; c < 3; c++) {
				unsigned key = SampleValue(3, 4, c, bitdepth, 0);
				uint8_t two[2] = { key >> 8, key };
				[trns appendBytes:two length:2];
			}
		}
		AppendChunk(png, "tRNS", trns);
	}

	NSMutableData *raw = [NSMutableData data];
	int xs[TestWidth];
	if (interlaced) {
		static const int x0[7] = { 0, 4, 0, 2, 0, 1, 0 }, y0[7] = { 0, 0, 4, 0, 2, 0, 1 };
		static const int dx[7] = { 8, 8, 4, 4, 2, 2, 1 }, dy[7] = { 8, 8, 8, 4, 4, 2, 2 };
		for (int pass = 0; pass < 7; pass++) {
			int count = 0;
			for (int x = x0[pass]; x < TestWidth; x += dx[pass])
				xs[count++] = x;
			if (!count)
				continue;
			for (int y = y0[pass]; y < TestHeight; y += dy[pass])
				AppendRow(raw, y, xs, count, colortype, bitdepth, palettesize);
		}
	} else {
		for (int x = 0; x < TestWidth; x++)
			xs[x] = x;
		for (int y = 0; y < TestHeight; y++)
			AppendRow(raw, y, xs, TestWidth, colortype, bitdepth, palettesize);
	}
	AppendChunk(png, "IDAT", ZlibStored(raw));
	AppendChunk(png, "IEND", [NSData data]);
	return png;
}

#pragma mark - Rendering

// Draws an image into an sRGB RGBA8 premultiplied bitmap so that both decoders'
// output can be compared byte by byte.
static NSData *RenderRGBA(CGImageRef image)
{
	size_t bytesperrow = TestWidth * 4;
	NSMutableData *pixels = [NSMutableData dataWithLength:bytesperrow * TestHeight];
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate([pixels mutableBytes], TestWidth, TestHeight, 8, bytesperrow, space,
												 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	CGContextSetBlendMode(context, kCGBlendModeCopy);
	CGContextSetInterpolationQuality(context, kCGInterpolationNone);
	CGContextDrawImage(context, CGRectMake(0, 0, TestWidth, TestHeight), image);
	CGContextRelease(context);
	return pixels;
}

#pragma mark - Tests

@interface XeePNGLoaderTests : XCTestCase
@end

@implementation XeePNGLoaderTests

- (void)checkColorType:(int)colortype bitDepth:(int)bitdepth paletteSize:(int)palettesize grayPalette:(BOOL)graypalette transparency:(BOOL)transparency
{
	for (int interlaced = 0; interlaced <= 1; interlaced++) {
		NSString *name = [NSString stringWithFormat:@"type %d, %d-bit%@%@%@", colortype, bitdepth,
													 graypalette ? @", gray palette" : @"",
													 transparency ? @", tRNS" : @"",
													 interlaced ? @", interlaced" : @""];
		NSData *png = MakePNG(colortype, bitdepth, interlaced, palettesize, graypalette, transparency);

		// Reference decode with ImageIO.
		CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)png, NULL);
		CGImageRef reference = source ? CGImageSourceCreateImageAtIndex(source, 0, NULL) : NULL;
		if (source)
			CFRelease(source);
		XCTAssertTrue(reference != NULL, @"%@: ImageIO could not decode the test image", name);
		if (!reference)
			continue;

		// Decode with Xee's libpng loader.
		XeePNGImage *image = [[[XeePNGImage alloc] initWithHandle:[CSMemoryHandle memoryHandleForReadingData:png]] autorelease];
		XCTAssertNotNil(image, @"%@: XeePNGImage failed to open the image", name);
		for (int i = 0; image && [image needsLoading] && i < 1000; i++)
			[image runLoader];
		XCTAssertFalse([image failed], @"%@: XeePNGImage failed to load the image", name);
		XCTAssertEqual([image width], TestWidth, @"%@", name);
		XCTAssertEqual([image height], TestHeight, @"%@", name);
		CGImageRef decoded = [image createCGImage];
		XCTAssertTrue(decoded != NULL, @"%@: no CGImage from XeePNGImage", name);
		if (!decoded) {
			CGImageRelease(reference);
			continue;
		}

		const uint8_t *a = [RenderRGBA(decoded) bytes], *b = [RenderRGBA(reference) bytes];
		int maxdiff = 0, worst = 0;
		for (int i = 0; i < TestWidth * TestHeight * 4; i++) {
			int diff = abs((int)a[i] - (int)b[i]);
			if (diff > maxdiff) {
				maxdiff = diff;
				worst = i;
			}
		}
		// 8-bit and smaller samples must match exactly. 16-bit samples are reduced
		// to 8 bits differently (Xee truncates with png_set_strip_16, ImageIO
		// rounds), and premultiplying by alpha can add another step.
		int tolerance = bitdepth == 16 ? 2 : 0;
		XCTAssertLessThanOrEqual(maxdiff, tolerance, @"%@: pixel (%d,%d) channel %d differs: Xee %d, ImageIO %d", name,
								 (worst / 4) % TestWidth, (worst / 4) / TestWidth, worst % 4, a[worst], b[worst]);

		CGImageRelease(decoded);
		CGImageRelease(reference);
	}
}

- (void)testGrayscale
{
	for (int depth = 1; depth <= 16; depth *= 2)
		[self checkColorType:PNGGray bitDepth:depth paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGGray bitDepth:8 paletteSize:0 grayPalette:NO transparency:YES];
	[self checkColorType:PNGGray bitDepth:16 paletteSize:0 grayPalette:NO transparency:YES];
}

- (void)testRGB
{
	[self checkColorType:PNGRGB bitDepth:8 paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGRGB bitDepth:16 paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGRGB bitDepth:8 paletteSize:0 grayPalette:NO transparency:YES];
}

- (void)testAlpha
{
	[self checkColorType:PNGGrayAlpha bitDepth:8 paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGGrayAlpha bitDepth:16 paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGRGBA bitDepth:8 paletteSize:0 grayPalette:NO transparency:NO];
	[self checkColorType:PNGRGBA bitDepth:16 paletteSize:0 grayPalette:NO transparency:NO];
}

- (void)testPalette
{
	for (int depth = 1; depth <= 8; depth *= 2) {
		int size = MIN(1 << depth, 200);
		[self checkColorType:PNGPalette bitDepth:depth paletteSize:size grayPalette:NO transparency:NO];
		[self checkColorType:PNGPalette bitDepth:depth paletteSize:size grayPalette:NO transparency:YES];
		// An all-gray palette takes the loader's palette-to-grayscale path.
		[self checkColorType:PNGPalette bitDepth:depth paletteSize:size grayPalette:YES transparency:NO];
	}
}

@end
