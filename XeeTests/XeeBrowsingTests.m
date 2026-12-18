//
//  XeeBrowsingTests.m
//  XeeTests
//
//  Browsing and window behaviour: the destination sidebar that replaced the drawer.
//
//  This file is compiled without ARC.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import "XeeController.h"
#import "XeeControllerFileActions.h"
#import "XeeDelegate.h"
#import "XeeImage.h"
#import "XeeDestinationList.h"

static NSData *BrowsingTestPNG(int width, int height)
{
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	CGContextSetRGBFillColor(context, 0.8, 0.4, 0.1, 1);
	CGContextFillRect(context, CGRectMake(0, 0, width, height));
	CGImageRef image = CGBitmapContextCreateImage(context);
	CGContextRelease(context);

	NSMutableData *data = [NSMutableData data];
	CGImageDestinationRef dest = CGImageDestinationCreateWithData((CFMutableDataRef)data, kUTTypePNG, 1, NULL);
	CGImageDestinationAddImage(dest, image, NULL);
	CGImageDestinationFinalize(dest);
	CFRelease(dest);
	CGImageRelease(image);
	return data;
}

static BOOL BrowsingWaitFor(NSTimeInterval timeout, BOOL (^condition)(void))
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

@interface XeeBrowsingTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeBrowsingTests

- (void)setUp
{
	folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (void)tearDown
{
	[[NSUserDefaults standardUserDefaults] removeObjectForKey:@"sidebarWidth"];
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
	folder = nil;
}

- (XeeController *)openImageNamed:(NSString *)name size:(NSSize)size
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	[BrowsingTestPNG(size.width, size.height) writeToFile:path atomically:YES];
	XCTAssertTrue([(id)[NSApp delegate] application:NSApp openFile:path]);

	__block XeeController *controller = nil;
	BrowsingWaitFor(10, ^{
		for (NSWindow *window in [NSApp windows]) {
			id delegate = [window delegate];
			if ([delegate isKindOfClass:[XeeController class]] && [window isVisible] && [[window title] isEqual:name])
				controller = delegate;
		}
		return (BOOL)(controller && [controller image] && ![[controller image] needsLoading]);
	});
	XCTAssertNotNil(controller, @"no window opened for %@", name);
	return controller;
}

- (void)closeController:(XeeController *)controller
{
	[[controller window] performClose:nil];
	BrowsingWaitFor(2, ^{ return (BOOL)![[controller window] isVisible]; });
}

- (void)testSidebarOpensBesideTheImage
{
	XeeController *controller = [self openImageNamed:@"sidebar.png" size:NSMakeSize(400, 300)];
	if (!controller)
		return;

	NSWindow *window = [controller window];
	NSView *imageview = [controller valueForKey:@"imageview"];
	NSView *sidebar = [controller valueForKey:@"sidebarview"];
	NSSegmentedControl *seg = [controller valueForKey:@"drawerseg"];
	NSView *table = [controller valueForKey:@"destinationtable"];

	XCTAssertFalse([controller isSidebarOpen]);
	XCTAssertNil([sidebar window]);
	NSSize imagesize = [imageview frame].size;
	CGFloat windowwidth = [window frame].size.width;

	// Copy opens the sidebar in copy mode, widening the window and leaving the image alone.
	[controller copyFile:nil];
	XCTAssertTrue([controller isSidebarOpen]);
	XCTAssertEqual([sidebar window], window);
	XCTAssertEqual([seg selectedSegment], 0);
	XCTAssertEqual([window firstResponder], table);
	XCTAssertEqualWithAccuracy([imageview frame].size.width, imagesize.width, 1);
	XCTAssertEqualWithAccuracy([imageview frame].size.height, imagesize.height, 1);
	CGFloat sidebarwidth = [sidebar frame].size.width;
	XCTAssertGreaterThanOrEqual(sidebarwidth, 156);
	XCTAssertEqualWithAccuracy([window frame].size.width, windowwidth + sidebarwidth + 1, 2);
	XCTAssertGreaterThanOrEqual(NSMinX([sidebar frame]), NSMaxX([imageview frame]));

	// Move with the sidebar open switches modes without closing it.
	[controller moveFile:nil];
	XCTAssertTrue([controller isSidebarOpen]);
	XCTAssertEqual([seg selectedSegment], 1);

	// Resizing the window changes the image area; the sidebar keeps its width.
	NSRect frame = [window frame];
	frame.size.width += 80;
	[window setFrame:frame display:YES];
	XCTAssertEqualWithAccuracy([sidebar frame].size.width, sidebarwidth, 1);
	XCTAssertEqualWithAccuracy([imageview frame].size.width, imagesize.width + 80, 2);
	frame.size.width -= 80;
	[window setFrame:frame display:YES];

	// Move again in move mode closes it, and the window shrinks back.
	[controller moveFile:nil];
	XCTAssertFalse([controller isSidebarOpen]);
	XCTAssertNil([sidebar window]);
	XCTAssertEqualWithAccuracy([window frame].size.width, windowwidth, 2);
	XCTAssertEqualWithAccuracy([imageview frame].size.width, imagesize.width, 1);
	XCTAssertNotEqual([window firstResponder], table);

	// Escape (cancel) closes an open sidebar before it closes the window.
	[controller copyFile:nil];
	XCTAssertTrue([controller isSidebarOpen]);
	[controller cancel:nil];
	XCTAssertFalse([controller isSidebarOpen]);
	XCTAssertTrue([window isVisible]);

	// The close button in the sidebar closes it too.
	[controller copyFile:nil];
	NSButton *close = [controller valueForKey:@"closebutton"];
	[close performClick:nil];
	XCTAssertFalse([controller isSidebarOpen]);

	[self closeController:controller];
}

- (void)testSidebarRemembersItsWidth
{
	XeeController *controller = [self openImageNamed:@"width.png" size:NSMakeSize(500, 300)];
	if (!controller)
		return;

	NSSplitView *split = [controller valueForKey:@"splitview"];
	NSView *sidebar = [controller valueForKey:@"sidebarview"];

	[controller copyFile:nil];
	XCTAssertTrue([controller isSidebarOpen]);
	CGFloat width = [split bounds].size.width;
	[split setPosition:width - 260 - [split dividerThickness] ofDividerAtIndex:0];
	XCTAssertEqualWithAccuracy([sidebar frame].size.width, 260, 1);

	// Dragging is limited to the sidebar's minimum and maximum widths.
	[split setPosition:width - 20 ofDividerAtIndex:0];
	XCTAssertGreaterThanOrEqual([sidebar frame].size.width, 155);
	[split setPosition:width - 260 - [split dividerThickness] ofDividerAtIndex:0];

	[controller cancel:nil];
	XCTAssertEqualWithAccuracy([[NSUserDefaults standardUserDefaults] floatForKey:@"sidebarWidth"], 260, 1);

	[controller copyFile:nil];
	XCTAssertEqualWithAccuracy([sidebar frame].size.width, 260, 1);
	[controller cancel:nil];

	[self closeController:controller];
}

@end
