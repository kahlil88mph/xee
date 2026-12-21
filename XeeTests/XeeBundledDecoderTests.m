//
//  XeeBundledDecoderTests.m
//  XeeTests
//
//  The bundled WebP (libwebp) and AVIF (libavif with dav1d) decoders, which Xee uses
//  where ImageIO can't read those formats. Each test decodes a file in Fixtures/
//  with the bundled decoder directly and, where this Mac's ImageIO reads the format
//  too, checks that both give the same pixels.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeImage.h"
#import "XeeImageIOLoader.h"
#import "XeeWebPLoader.h"
#import "XeeAVIFLoader.h"

static NSData *Fixture(NSString *name)
{
	NSBundle *bundle = [NSBundle bundleForClass:NSClassFromString(@"XeeBundledDecoderTests")];
	NSString *path = [[bundle resourcePath] stringByAppendingPathComponent:[@"Fixtures" stringByAppendingPathComponent:name]];
	return [NSData dataWithContentsOfFile:path];
}

// Premultiplied sRGB RGBA8 pixels of an image, so different decoders compare byte for byte.
static NSData *RenderRGBA(CGImageRef image, size_t width, size_t height)
{
	NSMutableData *pixels = [NSMutableData dataWithLength:width * height * 4];
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate([pixels mutableBytes], width, height, 8, width * 4, space,
												 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	CGContextSetBlendMode(context, kCGBlendModeCopy);
	CGContextSetInterpolationQuality(context, kCGInterpolationNone);
	CGContextDrawImage(context, CGRectMake(0, 0, width, height), image);
	CGContextRelease(context);
	return pixels;
}

// The largest difference in any channel; -1 if the sizes differ.
static int MaxDifference(CGImageRef a, CGImageRef b)
{
	size_t width = CGImageGetWidth(a), height = CGImageGetHeight(a);
	if (width != CGImageGetWidth(b) || height != CGImageGetHeight(b))
		return -1;
	const uint8_t *pa = [RenderRGBA(a, width, height) bytes], *pb = [RenderRGBA(b, width, height) bytes];
	int maxdiff = 0;
	for (size_t i = 0; i < width * height * 4; i++)
		maxdiff = MAX(maxdiff, abs((int)pa[i] - (int)pb[i]));
	return maxdiff;
}

// The RGBA (premultiplied) of one pixel, counted from the top left.
static void PixelAt(CGImageRef image, int x, int y, int rgba[4])
{
	size_t width = CGImageGetWidth(image), height = CGImageGetHeight(image);
	const uint8_t *p = (const uint8_t *)[RenderRGBA(image, width, height) bytes] + (y * width + x) * 4;
	for (int i = 0; i < 4; i++)
		rgba[i] = p[i];
}

@interface XeeBundledDecoderTests : XCTestCase
@end

@implementation XeeBundledDecoderTests

- (XeeImage *)decode:(NSString *)name withClass:(Class)class
{
	NSData *data = Fixture(name);
	XCTAssertNotNil(data, @"missing fixture %@", name);
	XeeImage *image = [[[class alloc] initWithHandle:[CSMemoryHandle memoryHandleForReadingData:data]] autorelease];
	XCTAssertNotNil(image, @"%@ didn't open", name);
	for (int i = 0; image && [image needsLoading] && i < 1000; i++)
		[image runLoader];
	XCTAssertFalse([image failed], @"%@ failed to load", name);
	XCTAssertTrue([image loaded], @"%@ didn't finish loading", name);
	return image;
}

// ImageIO's decode of a frame, or NULL where this system's ImageIO can't read the file.
- (CGImageRef)createReference:(NSString *)name frame:(size_t)frame properties:(NSDictionary **)properties CF_RETURNS_RETAINED
{
	CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)Fixture(name), NULL);
	if (!source)
		return NULL;
	CGImageRef image = CGImageSourceCreateImageAtIndex(source, frame, NULL);
	if (properties)
		*properties = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, frame, NULL) autorelease];
	CFRelease(source);
	return image;
}

- (void)checkFrame:(size_t)frame of:(XeeImage *)image name:(NSString *)name tolerance:(int)tolerance
{
	CGImageRef reference = [self createReference:name frame:frame properties:NULL];
	if (!reference)
		return; // nothing to compare with on this system
	CGImageRef decoded = [image createCGImage];
	XCTAssertTrue(decoded != NULL, @"%@ frame %zu: no image", name, frame);
	if (decoded) {
		int diff = MaxDifference(decoded, reference);
		XCTAssertGreaterThanOrEqual(diff, 0, @"%@ frame %zu: size differs from ImageIO's", name, frame);
		XCTAssertLessThanOrEqual(diff, tolerance, @"%@ frame %zu: pixels differ from ImageIO's by %d", name, frame, diff);
		CGImageRelease(decoded);
	}
	CGImageRelease(reference);
}

#pragma mark - Recognising files

- (void)testSignatures
{
	for (NSString *name in @[ @"test.webp", @"alpha.webp", @"anim.webp" ]) {
		XCTAssertTrue([XeeWebPImage isWebP:Fixture(name)], @"%@", name);
		XCTAssertFalse([XeeAVIFImage isAVIF:Fixture(name)], @"%@", name);
	}
	for (NSString *name in @[ @"white_1x1.avif", @"colors-animated-8bpc.avif", @"abc_color_irot_alpha_irot.avif" ]) {
		XCTAssertTrue([XeeAVIFImage isAVIF:Fixture(name)], @"%@", name);
		XCTAssertFalse([XeeWebPImage isWebP:Fixture(name)], @"%@", name);
	}

	// HEIC is an ISO media file too, but not AVIF.
	NSMutableData *heic = [NSMutableData dataWithBytes:"\0\0\0\x18" "ftypheic\0\0\0\0mif1heic" length:24];
	XCTAssertFalse([XeeAVIFImage isAVIF:heic]);
	XCTAssertFalse([XeeAVIFImage isAVIF:[NSData dataWithBytes:"\0\0\0\x08" "ftyp" length:8]]);
}

- (void)testImageIOIsPreferredWhereItCanDecode
{
	// The bundled decoders step aside for ImageIO, which handles WebP from macOS 11
	// and AVIF from 13; before that they open these files.
	BOOL imageioWebP = [XeeImageIOImage canDecodeType:@"org.webmproject.webp"];
	BOOL imageioAVIF = [XeeImageIOImage canDecodeType:@"public.avif"];
	XCTAssertEqual([XeeWebPImage canOpenFile:@"test.webp" firstBlock:Fixture(@"test.webp") attributes:nil], !imageioWebP);
	XCTAssertEqual([XeeAVIFImage canOpenFile:@"a.avif" firstBlock:Fixture(@"white_1x1.avif") attributes:nil], !imageioAVIF);

	NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	for (NSString *name in @[ @"test.webp", @"white_1x1.avif" ]) {
		NSString *path = [folder stringByAppendingPathComponent:name];
		[Fixture(name) writeToFile:path atomically:NO];
		XeeImage *image = [XeeImage imageForFilename:path];
		BOOL imageio = [name hasSuffix:@"webp"] ? imageioWebP : imageioAVIF;
		XCTAssertTrue([image isKindOfClass:imageio ? [XeeImageIOImage class] : ([name hasSuffix:@"webp"] ? [XeeWebPImage class] : [XeeAVIFImage class])],
					  @"%@ opened with %@", name, [image class]);
	}

	// XeePreferBundledDecoders hands the files to the bundled decoders regardless.
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	[defaults setBool:YES forKey:@"XeePreferBundledDecoders"];
	XeeImage *webp = [XeeImage imageForFilename:[folder stringByAppendingPathComponent:@"test.webp"]];
	XeeImage *avif = [XeeImage imageForFilename:[folder stringByAppendingPathComponent:@"white_1x1.avif"]];
	[defaults removeObjectForKey:@"XeePreferBundledDecoders"];
	XCTAssertTrue([webp isKindOfClass:[XeeWebPImage class]], @"opened with %@", [webp class]);
	XCTAssertTrue([avif isKindOfClass:[XeeAVIFImage class]], @"opened with %@", [avif class]);

	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];

	NSDictionary *types = [XeeImage fileTypeDictionary];
	for (NSString *extension in @[ @"webp", @"avif", @"avifs" ])
		XCTAssertNotNil([types objectForKey:extension], @".%@ files would be skipped in folders", extension);
}

#pragma mark - WebP

- (void)testWebPLossy
{
	XeeImage *image = [self decode:@"test.webp" withClass:[XeeWebPImage class]];
	XCTAssertEqualObjects([image format], @"WebP");
	XCTAssertEqual([image width], 128);
	XCTAssertEqual([image height], 128);
	XCTAssertFalse([image animated]);
	XCTAssertFalse([image transparent]);
	[self checkFrame:0 of:image name:@"test.webp" tolerance:1];
}

- (void)testWebPLosslessWithAlpha
{
	XeeImage *image = [self decode:@"alpha.webp" withClass:[XeeWebPImage class]];
	XCTAssertEqual([image width], 16);
	XCTAssertEqual([image height], 12);
	XCTAssertTrue([image transparent]);

	CGImageRef decoded = [image createCGImage];
	int left[4], right[4];
	PixelAt(decoded, 2, 5, left);
	PixelAt(decoded, 13, 5, right);
	CGImageRelease(decoded);
	XCTAssertEqual(left[0], 255);
	XCTAssertEqual(left[2], 0);
	XCTAssertEqual(left[3], 255);
	XCTAssertEqual(right[0], 0);
	XCTAssertEqualWithAccuracy(right[2], 128, 1); // premultiplied blue
	XCTAssertEqual(right[3], 128);
	[self checkFrame:0 of:image name:@"alpha.webp" tolerance:0];
}

- (void)testAnimatedWebP
{
	XeeImage *image = [self decode:@"anim.webp" withClass:[XeeWebPImage class]];
	XCTAssertTrue([image animated]);
	XCTAssertEqual([image frames], 3);

	// Frames in any order: going back restarts the decoder.
	const int channel[3] = { 0, 1, 2 };
	for (NSNumber *n in @[ @0, @2, @1, @0, @2 ]) {
		NSInteger frame = [n integerValue];
		[image setFrame:frame];
		XCTAssertEqual([image frame], frame);
		CGImageRef decoded = [image createCGImage];
		int rgba[4];
		PixelAt(decoded, 8, 6, rgba);
		CGImageRelease(decoded);
		XCTAssertEqual(rgba[channel[frame]], 255, @"frame %ld", (long)frame);
		XCTAssertEqual(rgba[channel[(frame + 1) % 3]], 0, @"frame %ld", (long)frame);
		[self checkFrame:frame of:image name:@"anim.webp" tolerance:0];
	}

	// Played once, it stops on the last frame.
	[image setFrame:0];
	[image setAnimating:YES];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
	while ([image animating] && [deadline timeIntervalSinceNow] > 0) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
		}
	}
	XCTAssertFalse([image animating]);
	XCTAssertEqual([image frame], 2);
}

- (void)testTruncatedWebPFails
{
	NSData *whole = Fixture(@"test.webp");
	NSData *half = [whole subdataWithRange:NSMakeRange(0, [whole length] / 2)];
	XeeImage *image = [[[XeeWebPImage alloc] initWithHandle:[CSMemoryHandle memoryHandleForReadingData:half]] autorelease];
	for (int i = 0; image && [image needsLoading] && i < 1000; i++)
		[image runLoader];
	XCTAssertTrue(image == nil || [image failed] || ![image loaded]);
}

#pragma mark - AVIF

- (void)testAVIFStill
{
	XeeImage *image = [self decode:@"white_1x1.avif" withClass:[XeeAVIFImage class]];
	XCTAssertEqualObjects([image format], @"AVIF");
	XCTAssertEqual([image width], 1);
	XCTAssertEqual([image height], 1);
	XCTAssertFalse([image animated]);

	CGImageRef decoded = [image createCGImage];
	int rgba[4];
	PixelAt(decoded, 0, 0, rgba);
	CGImageRelease(decoded);
	for (int i = 0; i < 4; i++)
		XCTAssertGreaterThanOrEqual(rgba[i], 252); // YUV to RGB rounding
}

- (void)testAVIFSequence
{
	NSString *name = @"colors-animated-8bpc.avif";
	XeeImage *image = [self decode:name withClass:[XeeAVIFImage class]];
	XCTAssertEqualObjects([image format], @"AVIF sequence");
	XCTAssertTrue([image animated]);
	XCTAssertEqual([image frames], 5);
	for (NSNumber *n in @[ @0, @3, @1, @4, @2 ]) {
		[image setFrame:[n integerValue]];
		XCTAssertEqual([image frame], [n integerValue]);
		[self checkFrame:[n unsignedIntegerValue] of:image name:name tolerance:2];
	}
}

- (void)testAVIFRotationAndAlpha
{
	NSString *name = @"abc_color_irot_alpha_irot.avif";
	XeeImage *image = [self decode:name withClass:[XeeAVIFImage class]];
	XCTAssertTrue([image transparent]);

	NSDictionary *properties = nil;
	CGImageRef reference = [self createReference:name frame:0 properties:&properties];
	if (reference) {
		// ImageIO, like Xee, decodes the stored pixels and reports the rotation separately.
		NSNumber *orientation = [properties objectForKey:(NSString *)kCGImagePropertyOrientation];
		XCTAssertEqual([image correctOrientation], orientation ? [orientation intValue] : 1);
		XCTAssertNotEqual([image correctOrientation], 1, @"the file is rotated");
		CGImageRelease(reference);
		// Compare the stored pixels: by default Xee shows them turned as the file says.
		[image setOrientation:XeeNoTransformation];
		[self checkFrame:0 of:image name:name tolerance:2];
	}
}

@end
