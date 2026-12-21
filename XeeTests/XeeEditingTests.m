//
//  XeeEditingTests.m
//  XeeTests
//
//  Lossless rotation and saving, orientation, and the metadata shown in the info panel.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import "XeeController.h"
#import "XeeControllerImageActions.h"
#import "XeeDelegate.h"
#import "XeeImage.h"
#import "XeeImageSource.h"
#import "XeeProperties.h"
#import "XeeFileOperations.h"
#import "XeeImageMetadata.h"

static BOOL EditWaitFor(NSTimeInterval timeout, BOOL (^condition)(void))
{
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
	for (;;) {
		BOOL done;
		@autoreleasepool {
			done = condition();
		}
		if (done)
			return YES;
		if ([deadline timeIntervalSinceNow] < 0)
			return NO;
		@autoreleasepool {
			[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
		}
	}
}

// A width x height picture, blue with a red top-left quarter, as a CGImage.
static CGImageRef EditTestImage(int width, int height)
{
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaNoneSkipLast);
	CGColorSpaceRelease(space);
	CGContextSetRGBFillColor(context, 0, 0, 1, 1);
	CGContextFillRect(context, CGRectMake(0, 0, width, height));
	CGContextSetRGBFillColor(context, 1, 0, 0, 1);
	CGContextFillRect(context, CGRectMake(0, height / 2, width / 2, height / 2)); // Core Graphics is bottom-up
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return image;
}

// Writes the picture in a format, with an orientation in its EXIF (and XMP, for JPEG).
static BOOL EditWriteImage(NSString *path, CFStringRef type, int orientation)
{
	CGImageRef image = EditTestImage(64, 32);
	CGImageDestinationRef dest = CGImageDestinationCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], type, 1, NULL);
	if (!dest) {
		CGImageRelease(image);
		return NO;
	}
	CGMutableImageMetadataRef metadata = CGImageMetadataCreateMutable();
	CGImageMetadataSetValueWithPath(metadata, NULL, CFSTR("tiff:Orientation"), (CFTypeRef)[NSString stringWithFormat:@"%d", orientation]);
	CGImageMetadataSetValueWithPath(metadata, NULL, CFSTR("exif:PixelXDimension"), CFSTR("64"));
	NSDictionary *props = @{ (NSString *)kCGImagePropertyOrientation : @(orientation),
							 (NSString *)kCGImageDestinationLossyCompressionQuality : @0.95 };
	CGImageDestinationAddImageAndMetadata(dest, image, metadata, (CFDictionaryRef)props);
	BOOL ok = CGImageDestinationFinalize(dest);
	CFRelease(metadata);
	CFRelease(dest);
	CGImageRelease(image);
	return ok;
}

// The file's pixel size and orientation, and the colour at a point (0..1 across and down, as shown
// without orientation applied).
static NSDictionary *EditFileProperties(NSString *path)
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	if (!source)
		return nil;
	NSDictionary *props = [(NSDictionary *)CGImageSourceCopyPropertiesAtIndex(source, 0, NULL) autorelease];
	CFRelease(source);
	return props;
}

static BOOL EditIsRedAt(NSString *path, CGFloat fx, CGFloat fy)
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
	CFRelease(source);
	size_t w = CGImageGetWidth(image), h = CGImageGetHeight(image);
	uint8_t pixel[4] = { 0 };
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space, kCGImageAlphaNoneSkipLast);
	CGColorSpaceRelease(space);
	// Draw so the wanted pixel lands on the 1x1 context.
	CGFloat px = floor(fx * (w - 1)), py = floor(fy * (h - 1));
	CGContextDrawImage(context, CGRectMake(-px, -(h - 1 - py), w, h), image);
	CGContextRelease(context);
	CGImageRelease(image);
	return pixel[0] > 180 && pixel[2] < 80;
}

// Adds an XMP packet giving an orientation after the JPEG's other APPn segments, as editors
// such as Lightroom or exiftool leave one.
static BOOL EditAddXMPOrientation(NSString *path, int orientation)
{
	NSMutableData *jpeg = [NSMutableData dataWithContentsOfFile:path];
	const uint8_t *b = [jpeg bytes];
	NSUInteger pos = 2;
	while (pos + 4 < [jpeg length] && b[pos] == 0xff && b[pos + 1] >= 0xe0 && b[pos + 1] <= 0xef)
		pos += 2 + ((b[pos + 2] << 8) | b[pos + 3]);
	NSString *packet = [NSString stringWithFormat:
		@"<?xpacket begin='' id='W5M0MpCehiHzreSzNTczkc9d'?><x:xmpmeta xmlns:x='adobe:ns:meta/'><rdf:RDF xmlns:rdf='http://www.w3.org/1999/02/22-rdf-syntax-ns#'>"
		@"<rdf:Description rdf:about='' xmlns:tiff='http://ns.adobe.com/tiff/1.0/' tiff:Orientation='%d'/></rdf:RDF></x:xmpmeta><?xpacket end='w'?>", orientation];
	NSMutableData *segment = [NSMutableData data];
	const char *ident = "http://ns.adobe.com/xap/1.0/";
	NSData *body = [packet dataUsingEncoding:NSUTF8StringEncoding];
	NSUInteger length = 2 + strlen(ident) + 1 + [body length];
	uint8_t header[4] = { 0xff, 0xe1, (uint8_t)(length >> 8), (uint8_t)length };
	[segment appendBytes:header length:4];
	[segment appendBytes:ident length:strlen(ident) + 1];
	[segment appendData:body];
	[jpeg replaceBytesInRange:NSMakeRange(pos, 0) withBytes:[segment bytes] length:[segment length]];
	return [jpeg writeToFile:path atomically:YES];
}

@interface XeeEditingTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeEditingTests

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

- (XeeController *)open:(NSString *)path
{
	XCTAssertTrue([(id)[NSApp delegate] application:NSApp openFile:path]);
	__block XeeController *controller = nil;
	EditWaitFor(10, ^{
		for (NSWindow *window in [NSApp windows]) {
			id delegate = [window delegate];
			if ([delegate isKindOfClass:[XeeController class]] && [window isVisible] && [[window title] isEqual:[path lastPathComponent]])
				controller = delegate;
		}
		return (BOOL)(controller && [controller image] && ![[controller image] needsLoading]);
	});
	XCTAssertNotNil(controller, @"no window opened for %@", path);
	return controller;
}

- (void)close:(XeeController *)controller
{
	[[controller window] close];
	EditWaitFor(0.3, ^{ return NO; });
}

- (void)testJPEGOpensTurnedAsItsOrientationSays
{
	NSString *path = [folder stringByAppendingPathComponent:@"turned.jpg"];
	XCTAssertTrue(EditWriteImage(path, kUTTypeJPEG, 6)); // 6: turn clockwise to view
	XeeController *controller = [self open:path];
	XeeImage *image = [controller image];
	XCTAssertEqual([image width], 32);
	XCTAssertEqual([image height], 64);
	XCTAssertFalse([image isTransformed], @"shown as the file asks is not a change");
	XCTAssertFalse([controller validateAction:@selector(save:)]);
	[self close:controller];
}

- (void)testLosslessJPEGSave
{
	NSString *path = [folder stringByAppendingPathComponent:@"save.jpg"];
	XCTAssertTrue(EditWriteImage(path, kUTTypeJPEG, 1));
	[[NSFileManager defaultManager] setAttributes:@{ NSFilePosixPermissions : @0640 } ofItemAtPath:path error:NULL];
	id identity = nil;
	[[NSURL fileURLWithPath:path] getResourceValue:&identity forKey:NSURLFileResourceIdentifierKey error:NULL];
	[identity retain];
	XCTAssertTrue(EditIsRedAt(path, 0, 0));

	XeeController *controller = [self open:path];
	[controller rotate180:nil];
	XCTAssertTrue([[controller image] isTransformed]);
	XCTAssertTrue([controller validateAction:@selector(save:)]);
	[controller save:nil];
	XCTAssertTrue(EditWaitFor(10, ^{ return (BOOL)(EditIsRedAt(path, 1, 1) && ![controller validateAction:@selector(save:)]); }),
				  @"the saved file is turned and Save is done");

	NSDictionary *props = EditFileProperties(path);
	XCTAssertEqual([[props objectForKey:(NSString *)kCGImagePropertyPixelWidth] intValue], 64);
	XCTAssertEqual([[props objectForKey:(NSString *)kCGImagePropertyOrientation] intValue] ?: 1, 1);
	XCTAssertFalse(EditIsRedAt(path, 0, 0));

	id after = nil;
	[[NSURL fileURLWithPath:path] getResourceValue:&after forKey:NSURLFileResourceIdentifierKey error:NULL];
	XCTAssertEqualObjects(after, identity, @"still the same file");
	XCTAssertEqual([[[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL] objectForKey:NSFilePosixPermissions] intValue], 0640);
	XCTAssertEqualObjects([[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL], @[ @"save.jpg" ], @"no leftovers");
	XCTAssertEqualObjects([[controller imageSource] descriptiveNameOfCurrentImage], @"save.jpg", @"still shown");
	[identity release];
	[self close:controller];
}

- (void)testSavingATurnedJPEGResetsEXIFAndXMPOrientation
{
	NSString *path = [folder stringByAppendingPathComponent:@"xmp.jpg"];
	XCTAssertTrue(EditWriteImage(path, kUTTypeJPEG, 6));
	XCTAssertTrue(EditAddXMPOrientation(path, 6));
	NSData *before = [NSData dataWithContentsOfFile:path];
	XCTAssertTrue([[[[NSString alloc] initWithData:before encoding:NSISOLatin1StringEncoding] autorelease] containsString:@"tiff:Orientation"]);

	// Shown turned already; turning it once more and saving bakes both turns into the pixels.
	XeeController *controller = [self open:path];
	[controller rotateCW:nil];
	[controller save:nil];
	XCTAssertTrue(EditWaitFor(10, ^{ return (BOOL)![controller validateAction:@selector(save:)]; }));
	XCTAssertTrue(EditWaitFor(5, ^{ return (BOOL)![[NSData dataWithContentsOfFile:path] isEqual:before]; }));

	NSDictionary *props = EditFileProperties(path);
	XCTAssertEqual([[props objectForKey:(NSString *)kCGImagePropertyPixelWidth] intValue], 64);
	XCTAssertEqual([[props objectForKey:(NSString *)kCGImagePropertyOrientation] intValue], 1);
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	CGImageMetadataRef metadata = CGImageSourceCopyMetadataAtIndex(source, 0, NULL);
	NSString *xmporient = [(NSString *)CGImageMetadataCopyStringValueWithPath(metadata, NULL, CFSTR("tiff:Orientation")) autorelease];
	XCTAssertEqualObjects(xmporient, @"1");
	if (metadata)
		CFRelease(metadata);
	CFRelease(source);
	// 6 then a further quarter turn clockwise: half a turn from the stored pixels.
	XCTAssertTrue(EditIsRedAt(path, 1, 1));
	[self close:controller];
}

- (void)saveTurnOf:(NSString *)name type:(CFStringRef)type
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	XCTAssertTrue(EditWriteImage(path, type, 1), @"%@", name);
	NSData *pixelsbefore = nil;
	{
		CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
		CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
		pixelsbefore = [(NSData *)CGDataProviderCopyData(CGImageGetDataProvider(image)) autorelease];
		CGImageRelease(image);
		CFRelease(source);
	}

	XeeController *controller = [self open:path];
	XCTAssertFalse([controller validateAction:@selector(save:)]);
	[controller rotateCW:nil];
	XCTAssertTrue([controller validateAction:@selector(save:)], @"%@", name);
	[controller save:nil];
	XCTAssertTrue(EditWaitFor(10, ^{ return (BOOL)([EditFileProperties(path)[(NSString *)kCGImagePropertyOrientation] intValue] == 6); }), @"%@", name);
	XCTAssertTrue(EditWaitFor(5, ^{ return (BOOL)![controller validateAction:@selector(save:)]; }));

	// Only the tag changed: the stored pixels are the same.
	CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], NULL);
	CGImageRef image = CGImageSourceCreateImageAtIndex(source, 0, NULL);
	NSData *pixelsafter = [(NSData *)CGDataProviderCopyData(CGImageGetDataProvider(image)) autorelease];
	CGImageRelease(image);
	CFRelease(source);
	XCTAssertEqualObjects(pixelsafter, pixelsbefore, @"%@", name);
	XCTAssertEqual([[controller image] width], 32, @"still shown turned after reloading");

	// Cropped, it can't be saved this way.
	[controller rotateCW:nil];
	[[controller image] setCroppingRect:NSMakeRect(0, 0, 10, 10)];
	XCTAssertFalse([controller validateAction:@selector(save:)]);
	[self close:controller];
}

- (void)testSavingATurnAsAnOrientationTag
{
	[self saveTurnOf:@"turn.png" type:kUTTypePNG];
	[self saveTurnOf:@"turn.tiff" type:kUTTypeTIFF];
	[self saveTurnOf:@"turn.heic" type:CFSTR("public.heic")];
}

- (void)testNoOrientationSavingWhenOrientationsAreIgnored
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	id saved = [[defaults persistentDomainForName:[[NSBundle mainBundle] bundleIdentifier]] objectForKey:@"useOrientation"];
	[defaults setBool:NO forKey:@"useOrientation"];
	NSString *path = [folder stringByAppendingPathComponent:@"ignored.png"];
	XCTAssertTrue(EditWriteImage(path, kUTTypePNG, 1));
	XeeController *controller = [self open:path];
	[controller rotateCW:nil];
	XCTAssertFalse([controller validateAction:@selector(save:)], @"the tag wouldn't show here");
	[self close:controller];
	if (saved)
		[defaults setObject:saved forKey:@"useOrientation"];
	else
		[defaults removeObjectForKey:@"useOrientation"];
}

- (void)testMetadataLabelsAndValues
{
	XCTAssertEqualObjects([XeeImageMetadata labelForKey:@"LensModel"], @"Lens Model");
	XCTAssertEqualObjects([XeeImageMetadata labelForKey:@"XResolution"], @"X Resolution");
	XCTAssertEqualObjects([XeeImageMetadata labelForKey:@"ISOSpeedLatitudeyyy"], @"ISO Speed Latitudeyyy");
	XCTAssertEqualObjects([XeeImageMetadata labelForKey:@"ISOSpeedRatings"], @"ISO");
	XCTAssertEqualObjects([XeeImageMetadata valueString:@0.004 forKey:@"ExposureTime"], @"1/250 s");
	XCTAssertEqualObjects([XeeImageMetadata valueString:@2 forKey:@"ExposureTime"], @"2 s");
	XCTAssertEqualObjects([XeeImageMetadata valueString:@2.8 forKey:@"FNumber"], @"f/2.8");
	XCTAssertEqualObjects([XeeImageMetadata valueString:@4.25 forKey:@"FocalLength"], @"4.25 mm");
	XCTAssertEqualObjects([XeeImageMetadata valueString:(@[ @100, @200 ]) forKey:@"ISOSpeedRatings"], @"100, 200");
	XCTAssertEqualObjects([XeeImageMetadata coordinate:37.775 reference:@"N"], @"37\u00B046\u203230.0\u2033 N");
	XCTAssertEqualObjects([XeeImageMetadata coordinate:122.99999 reference:@"W"], @"123\u00B00\u20320.0\u2033 W");
}

// Writes a photo with camera details, a location, and XMP keywords, all in one metadata set.
static BOOL EditWritePhoto(NSString *path, CFStringRef type)
{
	CGImageRef image = EditTestImage(64, 32);
	CGImageDestinationRef dest = CGImageDestinationCreateWithURL((CFURLRef)[NSURL fileURLWithPath:path], type, 1, NULL);
	if (!dest) {
		CGImageRelease(image);
		return NO;
	}
	CGMutableImageMetadataRef metadata = CGImageMetadataCreateMutable();
	CGImageMetadataSetValueWithPath(metadata, NULL, CFSTR("dc:creator"), (CFArrayRef)@[ @"Test Photographer" ]);
	CGImageMetadataSetValueWithPath(metadata, NULL, CFSTR("xmp:Rating"), CFSTR("4"));
	// Rationals as strings, or they are rounded to whole numbers.
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifFNumber, CFSTR("28/10"));
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyExifDictionary, kCGImagePropertyExifExposureTime, CFSTR("1/250"));
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLatitude, (CFNumberRef)@37.775);
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLatitudeRef, CFSTR("N"));
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLongitude, (CFNumberRef)@122.4194);
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, kCGImagePropertyGPSLongitudeRef, CFSTR("W"));
	CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyGPSDictionary, kCGImagePropertyGPSAltitude, (CFNumberRef)@12);
	CGImageDestinationAddImageAndMetadata(dest, image, metadata, NULL);
	BOOL ok = CGImageDestinationFinalize(dest);
	CFRelease(metadata);
	CFRelease(dest);
	CGImageRelease(image);
	return ok;
}

// The item with this label in the section with this title, or nil.
static id EditProperty(NSArray *sections, NSString *title, NSString *label)
{
	for (XeePropertyItem *section in sections)
		if ([[section label] isEqual:title] && [[section value] isKindOfClass:[NSArray class]])
			for (XeePropertyItem *item in [section value])
				if ([[item label] isEqual:[label stringByAppendingString:@":"]]) // as shown
					return [item value];
	return nil;
}

- (void)checkMetadataOf:(NSString *)name type:(CFStringRef)type wholeSections:(BOOL)whole
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	XCTAssertTrue(EditWritePhoto(path, type), @"%@", name);
	XCTAssertNotNil(EditFileProperties(path)[(NSString *)kCGImagePropertyGPSDictionary], @"%@ was written with GPS", name);
	XeeController *controller = [self open:path];
	NSArray *sections = [[controller image] properties];
	NSString *position = EditProperty(sections, @"Location", @"Position");
	XCTAssertEqualObjects(position, @"37\u00B046\u203230.0\u2033 N, 122\u00B025\u20329.8\u2033 W", @"%@", name);
	XCTAssertEqualObjects(EditProperty(sections, @"Location", @"Coordinates"), @"37.775000, -122.419400");
	XCTAssertEqualObjects(EditProperty(sections, @"Location", @"Altitude"), @"12 m");
	if (whole) {
		XCTAssertEqualObjects(EditProperty(sections, @"EXIF", @"Aperture"), @"f/2.8");
		XCTAssertEqualObjects(EditProperty(sections, @"EXIF", @"Exposure Time"), @"1/250 s");
		XCTAssertEqualObjects(EditProperty(sections, @"XMP", @"Creator"), @"Test Photographer");
		XCTAssertEqualObjects(EditProperty(sections, @"XMP", @"Rating"), @"4");
		XCTAssertNotNil(EditProperty(sections, @"Image details", @"Color Profile"));
		XCTAssertNil(EditProperty(sections, @"Image details", @"Pixel Width"), @"shown in Xee's own section");
		XCTAssertNil(EditProperty(sections, @"XMP", @"Has XMP"));
		for (XeePropertyItem *section in sections)
			XCTAssertFalse([[section label] hasPrefix:@"{"], @"raw section name %@", [section label]);
	}
	[self close:controller];
}

- (void)testMetadataOfImageIOFormats
{
	[self checkMetadataOf:@"photo.heic" type:CFSTR("public.heic") wholeSections:YES];
}

- (void)testJPEGsShowTheirLocation
{
	// Xee's own JPEG loader keeps its EXIF sections and gains the location.
	[self checkMetadataOf:@"photo.jpg" type:kUTTypeJPEG wholeSections:NO];
}

@end
