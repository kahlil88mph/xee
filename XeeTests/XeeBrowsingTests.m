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
#import "XeeGraphicsStuff.h"
#import "XeeDirectorySource.h"
#import "XeeFSRef.h"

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

// Stands in for AppKit's dragging info when a test drops a pasteboard onto a view.
@interface XeeFakeDrop : NSObject {
@public
	NSPasteboard *pboard;
	NSPoint location;
}
@end

@implementation XeeFakeDrop
- (NSPasteboard *)draggingPasteboard
{
	return pboard;
}
- (NSPoint)draggingLocation
{
	return location;
}
- (NSPoint)draggedImageLocation
{
	return location;
}
@end

// A source delegate that counts the image changes it hears about.
@interface XeeCountingDelegate : NSObject <XeeImageSourceDelegate> {
@public
	int changes;
}
@end

@implementation XeeCountingDelegate
- (void)xeeImageSource:(XeeImageSource *)source imageListDidChange:(NSInteger)num
{
}
- (void)xeeImageSource:(XeeImageSource *)source imageDidChange:(XeeImage *)newimage
{
	changes++;
}
@end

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

- (void)testDroppingFoldersOnTheDestinationList
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	id saveddefaults = [[defaults objectForKey:@"destinations"] retain];
	NSArray *savedlist = [[XeeDestinationView defaultArray] copy];

	XeeController *controller = [self openImageNamed:@"drop.png" size:NSMakeSize(300, 300)];
	if (!controller) {
		[saveddefaults release];
		[savedlist release];
		return;
	}
	[controller copyFile:nil];
	XeeDestinationView *table = [controller valueForKey:@"destinationtable"];

	NSString *a = [folder stringByAppendingPathComponent:@"Folder A"];
	NSString *b = [folder stringByAppendingPathComponent:@"Folder B"];
	[[NSFileManager defaultManager] createDirectoryAtPath:a withIntermediateDirectories:NO attributes:nil error:NULL];
	[[NSFileManager defaultManager] createDirectoryAtPath:b withIntermediateDirectories:NO attributes:nil error:NULL];

	XeeFakeDrop *drop = [[[XeeFakeDrop alloc] init] autorelease];
	drop->pboard = [NSPasteboard pasteboardWithUniqueName];
	drop->location = [table convertPoint:NSMakePoint(10, NSMidY([table rectOfRow:0])) toView:nil];

	// A plain file is refused: only folders can be destinations.
	[drop->pboard clearContents];
	[drop->pboard writeObjects:@[ [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"drop.png"]] ]];
	XCTAssertEqual([table draggingEntered:(id)drop], NSDragOperationNone);
	[table draggingExited:(id)drop];

	// Two folders from the Finder go to the top of the list, in order.
	[drop->pboard clearContents];
	[drop->pboard writeObjects:@[ [NSURL fileURLWithPath:a], [NSURL fileURLWithPath:b] ]];
	XCTAssertEqual([table draggingEntered:(id)drop], NSDragOperationMove);
	XCTAssertTrue([table performDragOperation:(id)drop]);
	NSInteger ai = [XeeDestinationView findDestination:a];
	NSInteger bi = [XeeDestinationView findDestination:b];
	XCTAssertNotEqual(ai, NSNotFound);
	XCTAssertEqual(bi, ai + 1);
	XCTAssertEqualObjects([[defaults objectForKey:@"destinations"] objectAtIndex:ai], a);

	// A destination dragged within the list moves to where it is dropped: here, the end.
	[drop->pboard clearContents];
	[drop->pboard setString:a forType:@"cx.c3.xee.destination-path"];
	drop->location = [table convertPoint:NSMakePoint(10, NSMaxY([table bounds]) - 1) toView:nil];
	XCTAssertEqual([table draggingEntered:(id)drop], NSDragOperationMove);
	XCTAssertTrue([table performDragOperation:(id)drop]);
	XCTAssertEqual([XeeDestinationView findDestination:a], (NSInteger)[[XeeDestinationView defaultArray] count] - 1);
	XCTAssertLessThan([XeeDestinationView findDestination:b], [XeeDestinationView findDestination:a]);

	// The saved list loads back in the same order.
	NSArray *before = [[[XeeDestinationView defaultArray] valueForKey:@"path"] copy];
	[[XeeDestinationView defaultArray] removeAllObjects];
	[XeeDestinationView loadArray];
	XCTAssertEqualObjects([[XeeDestinationView defaultArray] valueForKey:@"path"], before);
	[before release];

	[drop->pboard releaseGlobally];
	[controller cancel:nil];
	[self closeController:controller];

	[[XeeDestinationView defaultArray] setArray:savedlist];
	if (saveddefaults)
		[defaults setObject:saveddefaults forKey:@"destinations"];
	else
		[defaults removeObjectForKey:@"destinations"];
	[XeeDestinationView updateTables];
	[saveddefaults release];
	[savedlist release];
}

- (void)testDarkAppearanceDetection
{
	NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 10, 10)] autorelease];
	[view setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameAqua]];
	XCTAssertFalse(XeeIsDarkAppearance(view));
	if (@available(macOS 10.14, *)) {
		[view setAppearance:[NSAppearance appearanceNamed:NSAppearanceNameDarkAqua]];
		XCTAssertTrue(XeeIsDarkAppearance(view));
	}
}

- (void)testOneFullScreenMenuItem
{
	// Xee's own Full Screen item; AppKit must not add a second "Enter Full Screen".
	__block NSInteger count = 0;
	__block void (^walk)(NSMenu *);
	walk = ^(NSMenu *menu) {
		[menu update];
		for (NSMenuItem *item in [menu itemArray]) {
			if ([item action] == @selector(fullScreen:) || [item action] == @selector(toggleFullScreen:))
				count++;
			if ([item submenu])
				walk([item submenu]);
		}
	};
	walk([NSApp mainMenu]);
	XCTAssertEqual(count, 1);
}

- (void)testDeletingTheOpenFolderDoesNotCrash
{
	NSString *sub = [folder stringByAppendingPathComponent:@"open"];
	[[NSFileManager defaultManager] createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
	[BrowsingTestPNG(20, 20) writeToFile:[sub stringByAppendingPathComponent:@"b.png"] atomically:YES];
	NSString *saved = folder;
	folder = sub;
	XeeController *controller = [self openImageNamed:@"a.png" size:NSMakeSize(30, 30)];
	folder = saved;
	if (!controller)
		return;

	// The folder disappears while its window is open: the window empties instead of crashing.
	[[NSFileManager defaultManager] removeItemAtPath:sub error:NULL];
	XCTAssertTrue(BrowsingWaitFor(5, ^{ return (BOOL)([controller image] == nil); }));
	BrowsingWaitFor(1, ^{ return NO; });

	[self closeController:controller];
}

- (void)testDeletingAFolderAfterItsWindowClosesDoesNotCrash
{
	NSString *sub = [folder stringByAppendingPathComponent:@"closed"];
	[[NSFileManager defaultManager] createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
	NSString *saved = folder;
	folder = sub;
	XeeController *controller = [self openImageNamed:@"c.png" size:NSMakeSize(30, 30)];
	folder = saved;
	if (!controller)
		return;

	// The window goes away, then its folder does, while the source may still be watching it.
	[self closeController:controller];
	[[NSFileManager defaultManager] removeItemAtPath:sub error:NULL];
	BrowsingWaitFor(1.5, ^{ return NO; });
}

- (void)testSourceOutlivingItsDelegateIgnoresFolderChanges
{
	NSString *sub = [folder stringByAppendingPathComponent:@"watched"];
	[[NSFileManager defaultManager] createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
	[BrowsingTestPNG(10, 10) writeToFile:[sub stringByAppendingPathComponent:@"x.png"] atomically:YES];

	XeeDirectorySource *source = [[XeeDirectorySource alloc] initWithDirectory:[XeeFSRef refForPath:sub]];
	XeeCountingDelegate *delegate = [[XeeCountingDelegate alloc] init];
	[source setDelegate:delegate];
	[source start];
	XCTAssertTrue(BrowsingWaitFor(5, ^{ return (BOOL)(delegate->changes > 0); }));

	// The delegate goes away first, as a window controller can, and the folder then changes.
	[delegate release];
	XCTAssertNil([source delegate]);
	[[NSFileManager defaultManager] removeItemAtPath:sub error:NULL];
	BrowsingWaitFor(1, ^{ return NO; });

	// A stopped source no longer watches its folder at all.
	[[NSFileManager defaultManager] createDirectoryAtPath:sub withIntermediateDirectories:NO attributes:nil error:NULL];
	XeeDirectorySource *stopped = [[XeeDirectorySource alloc] initWithDirectory:[XeeFSRef refForPath:sub]];
	XeeCountingDelegate *watcher = [[XeeCountingDelegate alloc] init];
	[stopped setDelegate:watcher];
	[stopped start];
	BrowsingWaitFor(0.5, ^{ return NO; });
	[stopped stop];
	int before = watcher->changes;
	[BrowsingTestPNG(10, 10) writeToFile:[sub stringByAppendingPathComponent:@"y.png"] atomically:YES];
	BrowsingWaitFor(1, ^{ return NO; });
	XCTAssertEqual(watcher->changes, before);
	XCTAssertEqual([stopped numberOfImages], 0);

	[stopped setDelegate:nil];
	[stopped release];
	[watcher release];
	[source release];
}

@end
