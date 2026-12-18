//
//  XeeModernFormatTests.m
//  XeeTests
//
//  Formats Xee reads through ImageIO: HEIF, animated PNG and HEIC sequences, and
//  the file types that decide what a folder or archive shows.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import <XADMaster/CSMemoryHandle.h>
#import "XeeImage.h"
#import "XeeImageIOLoader.h"
#import "XeePNGLoader.h"
#import "XeeDirectorySource.h"
#import "XeeFSRef.h"

static const int FrameSize = 16;

// A solid image of one colour, 8-bit sRGB with alpha.
static CGImageRef CreateSolidImage(uint8_t r, uint8_t g, uint8_t b) CF_RETURNS_RETAINED;
static CGImageRef CreateSolidImage(uint8_t r, uint8_t g, uint8_t b)
{
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, FrameSize, FrameSize, 8, 0, space,
												 kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	CGContextSetRGBFillColor(context, r / 255.0, g / 255.0, b / 255.0, 1);
	CGContextFillRect(context, CGRectMake(0, 0, FrameSize, FrameSize));
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return image;
}

// Encodes red, green and blue frames with ImageIO; nil if it can't write the type here.
static NSData *MakeAnimation(CFStringRef type, CFStringRef dictkey, CFStringRef delaykey, CFStringRef loopkey, int loops)
{
	NSMutableData *data = [NSMutableData data];
	CGImageDestinationRef dest = CGImageDestinationCreateWithData((CFMutableDataRef)data, type, 3, NULL);
	if (!dest)
		return nil;
	CGImageDestinationSetProperties(dest, (CFDictionaryRef)@{ (NSString *)dictkey: @{ (NSString *)loopkey: @(loops) } });
	const uint8_t colours[3][3] = { { 255, 0, 0 }, { 0, 255, 0 }, { 0, 0, 255 } };
	for (int i = 0; i < 3; i++) {
		CGImageRef frame = CreateSolidImage(colours[i][0], colours[i][1], colours[i][2]);
		CGImageDestinationAddImage(dest, frame, (CFDictionaryRef)@{ (NSString *)dictkey: @{ (NSString *)delaykey: @0.05 } });
		CGImageRelease(frame);
	}
	BOOL ok = CGImageDestinationFinalize(dest);
	CFRelease(dest);
	return ok ? data : nil;
}

static NSData *MakeStill(CFStringRef type)
{
	NSMutableData *data = [NSMutableData data];
	CGImageDestinationRef dest = CGImageDestinationCreateWithData((CFMutableDataRef)data, type, 1, NULL);
	if (!dest)
		return nil;
	CGImageRef image = CreateSolidImage(255, 0, 0);
	CGImageDestinationAddImage(dest, image, NULL);
	CGImageRelease(image);
	BOOL ok = CGImageDestinationFinalize(dest);
	CFRelease(dest);
	return ok ? data : nil;
}

// The colour at the centre of what the image currently shows.
static void CentreColour(XeeImage *image, int rgb[3])
{
	rgb[0] = rgb[1] = rgb[2] = -1;
	CGImageRef cgimage = [image createCGImage];
	if (!cgimage)
		return;
	uint8_t pixel[4] = { 0 };
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
	CGColorSpaceRelease(space);
	size_t w = CGImageGetWidth(cgimage), h = CGImageGetHeight(cgimage);
	CGContextDrawImage(context, CGRectMake(-(CGFloat)(w / 2), -(CGFloat)(h / 2), w, h), cgimage);
	CGContextRelease(context);
	CGImageRelease(cgimage);
	for (int i = 0; i < 3; i++)
		rgb[i] = pixel[i];
}

// Red, green or blue (0, 1, 2) if the image shows one of the test frames, else -1.
static int FrameColour(XeeImage *image)
{
	int rgb[3];
	CentreColour(image, rgb);
	for (int i = 0; i < 3; i++)
		if (rgb[i] > 200 && rgb[(i + 1) % 3] < 50 && rgb[(i + 2) % 3] < 50)
			return i;
	return -1;
}

@interface XeeModernFormatTests : XCTestCase
@end

@implementation XeeModernFormatTests {
	NSString *folder;
}

- (void)setUp
{
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (void)tearDown
{
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
	folder = nil;
}

- (XeeImage *)loadData:(NSData *)data name:(NSString *)name
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	[data writeToFile:path atomically:NO];
	XeeImage *image = [XeeImage imageForFilename:path];
	for (int i = 0; image && [image needsLoading] && i < 1000; i++)
		[image runLoader];
	return image;
}

- (void)testFoldersListEveryImageIOFormatByExtension
{
	// Folders and archives match files by extension: each format ImageIO decodes
	// must be listed that way, not only by type identifier.
	NSDictionary *types = [XeeImage fileTypeDictionary];
	for (NSString *extension in @[ @"tif", @"tiff", @"heic", @"heif", @"bmp", @"tga", @"dng", @"cr2", @"exr" ])
		XCTAssertNotNil([types objectForKey:extension], @".%@ files would be skipped in folders", extension);

	for (NSString *uti in CFBridgingRelease(CGImageSourceCopyTypeIdentifiers())) {
		NSArray *extensions = CFBridgingRelease(UTTypeCopyAllTagsWithClass((CFStringRef)uti, kUTTagClassFilenameExtension));
		for (NSString *extension in extensions)
			XCTAssertNotNil([types objectForKey:[extension lowercaseString]], @"%@ (.%@) missing", uti, extension);
	}
}

- (void)testFolderShowsImageIOFiles
{
	NSData *tiff = MakeStill(kUTTypeTIFF), *bmp = MakeStill(kUTTypeBMP), *heic = MakeStill(CFSTR("public.heic"));
	XCTAssertNotNil(tiff);
	XCTAssertNotNil(bmp);
	[tiff writeToFile:[folder stringByAppendingPathComponent:@"a.tif"] atomically:NO];
	[bmp writeToFile:[folder stringByAppendingPathComponent:@"b.BMP"] atomically:NO];
	if (heic)
		[heic writeToFile:[folder stringByAppendingPathComponent:@"c.heic"] atomically:NO];
	[MakeStill(kUTTypePNG) writeToFile:[folder stringByAppendingPathComponent:@"d.png"] atomically:NO];
	[@"not an image" writeToFile:[folder stringByAppendingPathComponent:@"e.txt"] atomically:NO encoding:NSUTF8StringEncoding error:NULL];

	XeeDirectorySource *source = [[[XeeDirectorySource alloc] initWithDirectory:[XeeFSRef refForPath:folder]] autorelease];
	[source start];
	XCTAssertEqual([source numberOfImages], heic ? 4 : 3);
	[source stop];
}

- (void)testHEIC
{
	NSData *heic = MakeStill(CFSTR("public.heic"));
	if (!heic)
		return; // this Mac can't encode HEIC (no hardware encoder); nothing to test with

	XeeImage *image = [self loadData:heic name:@"still.heic"];
	XCTAssertTrue([image isKindOfClass:[XeeImageIOImage class]]);
	XCTAssertFalse([image failed]);
	XCTAssertEqualObjects([image format], @"HEIC");
	XCTAssertEqual([image width], FrameSize);
	XCTAssertEqual([image height], FrameSize);
	XCTAssertFalse([image animated]);
	XCTAssertEqual(FrameColour(image), 0);
}

- (void)testStillPNGStaysWithLibpng
{
	NSData *png = MakeStill(kUTTypePNG);
	XCTAssertTrue([XeePNGImage canOpenFile:@"still.png" firstBlock:png attributes:nil]);
}

- (void)testAPNG
{
	NSData *apng = MakeAnimation(kUTTypePNG, kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime, kCGImagePropertyAPNGLoopCount, 1);
	XCTAssertNotNil(apng);
	XCTAssertFalse([XeePNGImage canOpenFile:@"anim.png" firstBlock:apng attributes:nil], @"libpng would show only the first frame");

	XeeImage *image = [self loadData:apng name:@"anim.png"];
	XCTAssertTrue([image isKindOfClass:[XeeImageIOImage class]]);
	XCTAssertFalse([image failed]);
	XCTAssertEqualObjects([image format], @"APNG");
	XCTAssertTrue([image animated]);
	XCTAssertEqual([image frames], 3);
	XCTAssertEqual([image width], FrameSize);

	// Frames decode on demand, in any order.
	XCTAssertEqual(FrameColour(image), 0);
	[image setFrame:2];
	XCTAssertEqual([image frame], 2);
	XCTAssertEqual(FrameColour(image), 2);
	[image setFrame:1];
	XCTAssertEqual(FrameColour(image), 1);
	[image setFrame:0];

	// Plays through once (the file's loop count) and stops on the last frame.
	[image setAnimating:YES];
	XCTAssertTrue([image animating]);
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
	while ([image animating] && [deadline timeIntervalSinceNow] > 0) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
		}
	}
	XCTAssertFalse([image animating], @"a one-loop animation should stop");
	XCTAssertEqual([image frame], 2);
	XCTAssertEqual(FrameColour(image), 2);
}

- (void)testLoopingAnimationKeepsGoingUntilStopped
{
	NSData *apng = MakeAnimation(kUTTypePNG, kCGImagePropertyPNGDictionary, kCGImagePropertyAPNGDelayTime, kCGImagePropertyAPNGLoopCount, 0);
	XeeImage *image = [self loadData:apng name:@"loop.png"];
	XCTAssertTrue([image animated]);

	[image setAnimating:YES];
	NSMutableSet *seen = [NSMutableSet set];
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:1];
	NSInteger wraps = 0, last = [image frame];
	while ([deadline timeIntervalSinceNow] > 0) {
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
		}
		if ([image frame] < last)
			wraps++;
		last = [image frame];
		[seen addObject:@(last)];
	}
	XCTAssertTrue([image animating]);
	XCTAssertEqual([seen count], 3u);
	XCTAssertGreaterThanOrEqual(wraps, 2, @"0.15 s loop should wrap several times a second");

	[image setAnimating:NO];
	XCTAssertFalse([image animating]);
	NSInteger stopped = [image frame];
	[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
	XCTAssertEqual([image frame], stopped);
}

- (void)testHEICSequence
{
	NSData *heics = MakeAnimation(CFSTR("public.heics"), kCGImagePropertyHEICSDictionary, kCGImagePropertyHEICSDelayTime, kCGImagePropertyHEICSLoopCount, 0);
	if (!heics)
		return; // no HEVC encoder on this Mac

	XeeImage *image = [self loadData:heics name:@"anim.heics"];
	XCTAssertTrue([image isKindOfClass:[XeeImageIOImage class]]);
	XCTAssertFalse([image failed]);
	XCTAssertEqualObjects([image format], @"HEIC sequence");
	XCTAssertTrue([image animated]);
	XCTAssertEqual([image frames], 3);
	[image setFrame:2];
	XCTAssertEqual(FrameColour(image), 2);
}

- (void)testFrameDelays
{
	// (Dictionary literals are kept out of the assertion macros: their commas split macro arguments.)
	NSDictionary *webp = @{ @"{WebP}": @{ @"UnclampedDelayTime": @0.04, @"DelayTime": @0.1 } };
	NSDictionary *heics = @{ @"{HEICS}": @{ @"UnclampedDelayTime": @0, @"DelayTime": @0.2 } };
	NSDictionary *gif = @{ @"{GIF}": @{ @"DelayTime": @0 } };
	NSDictionary *tiff = @{ @"{TIFF}": @{ @"Orientation": @1 }, @"PixelWidth": @5 };
	XCTAssertEqualObjects([XeeImageIOImage frameDelayFromProperties:webp], @0.04);
	XCTAssertEqualObjects([XeeImageIOImage frameDelayFromProperties:heics], @0.2);
	XCTAssertEqualObjects([XeeImageIOImage frameDelayFromProperties:gif], @0.1, @"zero delays play at 10 fps, as in browsers");
	XCTAssertNil([XeeImageIOImage frameDelayFromProperties:tiff]);
}

@end
