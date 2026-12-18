//
//  XeeAppIntegrationTests.m
//  XeeTests
//
//  Drives the running app (the test bundle is hosted in Xee.app) through code
//  paths that used to call Carbon or other removed APIs: full screen, the
//  slideshow timer, moving files to the Trash, reading images from the
//  pasteboard, trackpad scroll detection and date formatting.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import "XeeClipboardSource.h"
#import "XeeController.h"
#import "XeeControllerNavigationActions.h"
#import "XeeDelegate.h"
#import "XeeFileSource.h"
#import "XeeImage.h"
#import "XeePrefKeys.h"
#import "XeeStringAdditions.h"
#import "XeeTypes.h"

@interface XeeController (XeeTestAccess)
- (void)slideshowStep:(NSTimer *)timer;
@end

static NSData *TestImageData(CFStringRef type, int width, int height)
{
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	CGContextSetRGBFillColor(context, 0.2, 0.5, 0.8, 1);
	CGContextFillRect(context, CGRectMake(0, 0, width, height));
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);

	NSMutableData *data = [NSMutableData data];
	CGImageDestinationRef dest = CGImageDestinationCreateWithData((CFMutableDataRef)data, type, 1, NULL);
	CGImageDestinationAddImage(dest, image, NULL);
	CGImageDestinationFinalize(dest);
	CFRelease(dest);
	CGImageRelease(image);
	return data;
}

// Runs the main run loop until the condition holds or the timeout passes.
static BOOL WaitFor(NSTimeInterval timeout, BOOL (^condition)(void))
{
	NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];
	while (!condition()) {
		if ([deadline timeIntervalSinceNow] < 0)
			return NO;
		[[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
	}
	return YES;
}

static XeeController *ControllerShowingFile(NSString *name)
{
	for (NSWindow *window in [NSApp windows]) {
		id delegate = [window delegate];
		if ([delegate isKindOfClass:[XeeController class]] && [window isVisible] &&
			[[window title] isEqual:name])
			return delegate;
	}
	return nil;
}

@interface XeeAppIntegrationTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeAppIntegrationTests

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

- (XeeController *)openTestImages
{
	NSString *name = [NSString stringWithFormat:@"xee-test-%@.png", [[NSUUID UUID] UUIDString]];
	NSString *first = [folder stringByAppendingPathComponent:name];
	[TestImageData(kUTTypePNG, 64, 48) writeToFile:first atomically:YES];
	[TestImageData(kUTTypePNG, 32, 32) writeToFile:[folder stringByAppendingPathComponent:@"zz-second.png"] atomically:YES];

	XCTAssertTrue([(id)[NSApp delegate] application:NSApp openFile:first]);
	__block XeeController *controller = nil;
	WaitFor(10, ^{
		controller = ControllerShowingFile(name);
		return (BOOL)(controller && [controller image] && ![[controller image] needsLoading]);
	});
	XCTAssertNotNil(controller, @"no window opened for %@", name);
	return controller;
}

- (void)closeController:(XeeController *)controller
{
	[[controller window] performClose:nil];
	WaitFor(2, ^{ return (BOOL)![[controller window] isVisible]; });
}

- (void)testFullScreenSetsPresentationOptions
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	[controller fullScreen:nil];
	XCTAssertTrue(WaitFor(5, ^{ return [controller isFullscreen]; }));
	NSApplicationPresentationOptions options = [NSApp presentationOptions];
	XCTAssertTrue(options & NSApplicationPresentationHideDock);
	XCTAssertTrue(options & NSApplicationPresentationAutoHideMenuBar);

	[controller fullScreen:nil];
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)![controller isFullscreen]; }));
	XCTAssertEqual([NSApp presentationOptions], NSApplicationPresentationDefault);

	[self closeController:controller];
}

- (void)testSlideshowStepAdvances
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	NSInteger savedDelay = [[NSUserDefaults standardUserDefaults] integerForKey:XeeSlideshowDelayKey];
	[[NSUserDefaults standardUserDefaults] setInteger:1 forKey:XeeSlideshowDelayKey];
	[controller slideshowStep:nil]; // declares user activity, then moves to the next image
	[[NSUserDefaults standardUserDefaults] setInteger:savedDelay forKey:XeeSlideshowDelayKey];

	XCTAssertTrue(WaitFor(5, ^{ return [[[controller window] title] isEqual:@"zz-second.png"]; }),
				  @"slideshow stayed on %@", [[controller window] title]);
	[self closeController:controller];
}

- (void)testDeleteMovesFileToTrash
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	NSString *name = [[controller window] title];
	NSString *path = [folder stringByAppendingPathComponent:name];
	NSError *error = nil;
	XCTAssertTrue([(XeeFileSource *)[controller imageSource] deleteCurrentImageWithError:&error], @"%@", error);
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:path]);

	// Clean up the generated file from the Trash.
	NSURL *trash = [[NSFileManager defaultManager] URLForDirectory:NSTrashDirectory inDomain:NSUserDomainMask
												appropriateForURL:nil create:NO error:NULL];
	NSURL *trashed = [trash URLByAppendingPathComponent:name];
	XCTAssertTrue([trashed checkResourceIsReachableAndReturnError:NULL], @"%@ is not in the Trash", name);
	[[NSFileManager defaultManager] removeItemAtURL:trashed error:NULL];

	[self closeController:controller];
}

- (void)checkPasteboardType:(NSString *)pbtype imageType:(CFStringRef)imagetype
{
	NSPasteboard *pboard = [NSPasteboard pasteboardWithUniqueName];
	[pboard declareTypes:@[ pbtype ] owner:nil];
	[pboard setData:TestImageData(imagetype, 40, 30) forType:pbtype];

	XCTAssertTrue([XeeClipboardSource canInitWithPasteboard:pboard], @"%@", pbtype);
	XeeClipboardSource *source = [[[XeeClipboardSource alloc] initWithPasteboard:pboard] autorelease];
	XCTAssertNotNil(source, @"%@", pbtype);
	XeeImage *image = [source valueForKey:@"image"]; // the decoded clipboard image
	WaitFor(5, ^{
		if ([image needsLoading])
			[image runLoader];
		return (BOOL)![image needsLoading];
	});
	XCTAssertEqual([image width], 40, @"%@", pbtype);
	XCTAssertEqual([image height], 30, @"%@", pbtype);
	[pboard releaseGlobally];
}

- (void)testPasteboardImages
{
	[self checkPasteboardType:NSPasteboardTypeTIFF imageType:kUTTypeTIFF];
	[self checkPasteboardType:NSPasteboardTypePNG imageType:kUTTypePNG];

	NSPasteboard *pboard = [NSPasteboard pasteboardWithUniqueName];
	[pboard declareTypes:@[ NSPasteboardTypeString ] owner:nil];
	[pboard setString:@"not an image" forType:NSPasteboardTypeString];
	XCTAssertFalse([XeeClipboardSource canInitWithPasteboard:pboard]);
	[pboard releaseGlobally];
}

- (void)testSmoothScrollDetection
{
	CGEventRef pixel = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitPixel, 1, 5);
	CGEventRef line = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1);
	XCTAssertTrue(IsSmoothScrollEvent([NSEvent eventWithCGEvent:pixel]));
	XCTAssertFalse(IsSmoothScrollEvent([NSEvent eventWithCGEvent:line]));
	CFRelease(pixel);
	CFRelease(line);
}

- (void)testDescribeDate
{
	NSDateComponents *components = [[[NSDateComponents alloc] init] autorelease];
	components.year = 2024;
	components.month = 3;
	components.day = 5;
	components.hour = 14;
	components.minute = 7;
	NSDate *date = [[NSCalendar currentCalendar] dateFromComponents:components];
	XCTAssertEqualObjects(XeeDescribeDate(date), @"2024-03-05 14:07");
}

@end
