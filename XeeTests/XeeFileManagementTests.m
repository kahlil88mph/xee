//
//  XeeFileManagementTests.m
//  XeeTests
//
//  Renaming, trashing, copying and moving files, and undoing them.
//
//  This file is compiled without ARC. Each test ends with every trashed file put back, so
//  nothing is left in the Trash.
//

#import <XCTest/XCTest.h>
#import <ImageIO/ImageIO.h>
#import "XeeController.h"
#import "XeeControllerFileActions.h"
#import "XeeControllerImageActions.h"
#import "XeeDelegate.h"
#import "XeeImage.h"
#import "XeeFileSource.h"
#import "XeeFileOperations.h"
#import "XeeDestinationList.h"

static NSData *FileTestPNG(int width, int height)
{
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, width, height, 8, 0, space, kCGImageAlphaPremultipliedLast);
	CGColorSpaceRelease(space);
	CGContextSetRGBFillColor(context, 0.2, 0.5, 0.8, 1);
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

static BOOL FileWaitFor(NSTimeInterval timeout, BOOL (^condition)(void))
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

@interface XeeFileManagementTests : XCTestCase {
	NSString *folder;
}
@end

@implementation XeeFileManagementTests

- (void)setUp
{
	// Resolved, so paths compare equal to the ones Xee reports.
	NSString *base = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByResolvingSymlinksInPath].path;
	folder = [[base stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
	[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
}

- (void)tearDown
{
	[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
	[folder release];
	folder = nil;
}

- (NSString *)write:(NSString *)name size:(int)side
{
	NSString *path = [folder stringByAppendingPathComponent:name];
	[[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:NULL];
	[FileTestPNG(side, side) writeToFile:path atomically:YES];
	return path;
}

- (XeeController *)open:(NSString *)path
{
	XCTAssertTrue([(id)[NSApp delegate] application:NSApp openFile:path]);
	__block XeeController *controller = nil;
	FileWaitFor(10, ^{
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
	FileWaitFor(0.3, ^{ return NO; });
}

// Undoing a copy trashes the copy. Remove those from the Trash: tiny test pictures, found by
// name and bytes.
- (void)removeTrashedCopiesNamed:(NSString *)prefix of:(NSString *)original
{
	NSData *bytes = [NSData dataWithContentsOfFile:original];
	NSString *trash = [NSHomeDirectory() stringByAppendingPathComponent:@".Trash"];
	for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:trash error:NULL]) {
		NSString *path = [trash stringByAppendingPathComponent:name];
		if ([name hasPrefix:prefix] && [[NSData dataWithContentsOfFile:path] isEqual:bytes])
			[[NSFileManager defaultManager] removeItemAtPath:path error:NULL];
	}
}

- (BOOL)waitForCurrentName:(NSString *)name in:(XeeController *)controller
{
	return FileWaitFor(5, ^{
		return [[[controller imageSource] descriptiveNameOfCurrentImage] isEqual:name];
	});
}

- (void)testTrashUndoAndRedo
{
	NSString *a = [self write:@"a.png" size:4];
	[self write:@"b.png" size:5];
	XeeController *controller = [self open:a];
	XeeFileSource *source = (XeeFileSource *)[controller imageSource];
	NSUndoManager *undo = [[controller window] undoManager];

	NSError *error = nil;
	XCTAssertTrue([source deleteCurrentImageWithError:&error], @"%@", error);
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:a]);
	XCTAssertTrue([self waitForCurrentName:@"b.png" in:controller]);

	undo = [[controller window] undoManager];
	XCTAssertTrue([undo canUndo]);
	XCTAssertEqualObjects([undo undoActionName], @"Move to Trash");
	[undo undo];
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:a]);
	XCTAssertTrue([self waitForCurrentName:@"a.png" in:controller], @"the restored image is shown again");
	XCTAssertEqual([source numberOfImages], 2);

	XCTAssertTrue([undo canRedo]);
	[undo redo];
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:a]);
	[undo undo];
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:a]);

	[self close:controller];
}

- (void)testMoveOverAnotherFileUndoesBoth
{
	NSString *a = [self write:@"a.png" size:4];
	[self write:@"b.png" size:5];
	NSString *other = [self write:@"dest/a.png" size:7];
	NSData *mine = [NSData dataWithContentsOfFile:a], *theirs = [NSData dataWithContentsOfFile:other];
	XeeController *controller = [self open:a];

	// What the collision panel's Replace does: the replaced file goes to the Trash.
	[controller transferCurrentImageTo:other mode:XeeMoveMode];
	XCTAssertFalse([[NSFileManager defaultManager] fileExistsAtPath:a]);
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], mine);
	XCTAssertTrue([self waitForCurrentName:@"b.png" in:controller]);

	NSUndoManager *undo = [[controller window] undoManager];
	XCTAssertEqualObjects([undo undoActionName], @"Move");
	[undo undo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:a], mine);
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], theirs, @"the replaced file is back");
	XCTAssertTrue([self waitForCurrentName:@"a.png" in:controller]);

	[undo redo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], mine);
	[undo undo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], theirs);

	[self close:controller];
}

- (void)testCopyUndoAndRedo
{
	NSString *a = [self write:@"a.png" size:4];
	NSString *destfolder = [folder stringByAppendingPathComponent:@"dest"];
	[[NSFileManager defaultManager] createDirectoryAtPath:destfolder withIntermediateDirectories:NO attributes:nil error:NULL];
	NSString *other = [self write:@"dest/a.png" size:7];
	NSData *theirs = [NSData dataWithContentsOfFile:other];
	XeeController *controller = [self open:a];

	[controller transferCurrentImageTo:other mode:XeeCopyMode];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], [NSData dataWithContentsOfFile:a]);
	NSUndoManager *undo = [[controller window] undoManager];
	XCTAssertEqualObjects([undo undoActionName], @"Copy");

	// Undo trashes the copy and puts back the file it replaced; redo trashes that again.
	[undo undo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], theirs);
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:a], @"the original stays");
	[undo redo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], [NSData dataWithContentsOfFile:a]);
	[undo undo];
	XCTAssertEqualObjects([NSData dataWithContentsOfFile:other], theirs);

	[self removeTrashedCopiesNamed:@"a" of:a];

	[self close:controller];
}

- (void)testRenameUndoAndChangingCase
{
	NSString *a = [self write:@"a.png" size:4];
	XeeController *controller = [self open:a];
	XeeFileSource *source = (XeeFileSource *)[controller imageSource];

	NSError *error = nil;
	XCTAssertTrue([source renameCurrentImageTo:@"c.png" error:&error], @"%@", error);
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:[folder stringByAppendingPathComponent:@"c.png"]]);
	XCTAssertTrue([self waitForCurrentName:@"c.png" in:controller]);

	NSUndoManager *undo = [[controller window] undoManager];
	XCTAssertEqualObjects([undo undoActionName], @"Rename");
	[undo undo];
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:a]);
	XCTAssertTrue([self waitForCurrentName:@"a.png" in:controller]);

	// Only the case changes: on a case-insensitive volume the "other" file is itself.
	XCTAssertTrue([source renameCurrentImageTo:@"A.png" error:&error], @"%@", error);
	XCTAssertTrue([[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL] containsObject:@"A.png"]);
	XCTAssertTrue([self waitForCurrentName:@"A.png" in:controller]);

	[self close:controller];
}

- (void)testImageEditsComeBeforeFileUndo
{
	NSString *a = [self write:@"a.png" size:4];
	[self write:@"b.png" size:5];
	XeeController *controller = [self open:a];
	NSUndoManager *fileundo = [controller valueForKey:@"fileundo"];
	NSUndoManager *imageundo = [controller valueForKey:@"undo"];

	[controller transferCurrentImageTo:[self write:@"x/ignored" size:1] mode:XeeCopyMode];
	XCTAssertEqual([[controller window] undoManager], fileundo);

	[controller rotateCW:nil];
	XCTAssertEqual([[controller window] undoManager], imageundo, @"the rotation is undone first");
	[imageundo undo];
	XCTAssertEqual([[controller window] undoManager], fileundo, @"then the copy");
	[fileundo undo];
	XCTAssertTrue([[NSFileManager defaultManager] fileExistsAtPath:[folder stringByAppendingPathComponent:@"x/ignored"]], @"the replaced file came back");
	[self removeTrashedCopiesNamed:@"ignored" of:a];

	[self close:controller];
}

- (void)testOpenWithListsViewersAndEditorsOnce
{
	NSString *a = [self write:@"a.png" size:4];
	NSArray *apps = [XeeDelegate applicationsForOpeningFile:a];
	NSMutableArray *names = [NSMutableArray array];
	NSMutableSet *identifiers = [NSMutableSet set];
	for (NSURL *app in apps) {
		[names addObject:[XeeDelegate displayNameOfApplication:[app path]]];
		NSString *identifier = [[NSBundle bundleWithURL:app] bundleIdentifier];
		XCTAssertFalse([identifiers containsObject:identifier], @"%@ twice", identifier);
		if (identifier)
			[identifiers addObject:identifier];
	}
	XCTAssertTrue([identifiers containsObject:@"com.apple.Preview"], @"%@", names);
	XCTAssertFalse([identifiers containsObject:[[NSBundle mainBundle] bundleIdentifier]]);
	XCTAssertEqualObjects(names, [names sortedArrayUsingSelector:@selector(localizedStandardCompare:)]);
	for (NSString *name in names)
		XCTAssertFalse([name hasSuffix:@".app"], @"%@", name);

	// After the apps come Other... and the default editor submenu.
	NSMenu *menu = [[[NSMenu alloc] init] autorelease];
	[(id)[NSApp delegate] addApplicationsToOpenMenu:menu forFile:a];
	NSArray *titles = [[menu itemArray] valueForKey:@"title"];
	XCTAssertTrue([titles containsObject:@"Preview"], @"%@", titles);
	XCTAssertEqualObjects([titles objectAtIndex:[titles count] - 2], @"Other\u2026");
	XCTAssertNotNil([[menu itemAtIndex:[menu numberOfItems] - 1] submenu]);
}

- (void)testDestinationListEditing
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	id savedpaths = [[defaults objectForKey:@"destinations"] retain];
	id savedbookmarks = [[defaults objectForKey:@"destinationBookmarks"] retain];
	NSArray *savedlist = [[XeeDestinationView defaultArray] copy];
	NSFileManager *fm = [NSFileManager defaultManager];

	XeeController *controller = [self open:[self write:@"a.png" size:4]];
	[controller copyFile:nil];
	XeeDestinationView *table = [controller valueForKey:@"destinationtable"];
	NSMutableArray *list = [XeeDestinationView defaultArray];

	// Add Folders: each once, at the end when no destination is chosen.
	NSString *a = [folder stringByAppendingPathComponent:@"Dest A"];
	NSString *c = [folder stringByAppendingPathComponent:@"Dest C"];
	[fm createDirectoryAtPath:a withIntermediateDirectories:NO attributes:nil error:NULL];
	[fm createDirectoryAtPath:c withIntermediateDirectories:NO attributes:nil error:NULL];
	NSUInteger before = [list count];
	[table addFolders:@[ a, a, c ] afterRow:-1];
	XCTAssertEqual([list count], before + 2);
	XCTAssertEqual([XeeDestinationView findDestination:a], (NSInteger)before);
	XCTAssertEqual([XeeDestinationView findDestination:c], (NSInteger)before + 1);
	XCTAssertEqual([[defaults arrayForKey:@"destinationBookmarks"] count], [list count]);

	// A folder renamed in the Finder: its destination follows, under the new name.
	NSString *b = [folder stringByAppendingPathComponent:@"Dest B"];
	XCTAssertTrue([fm moveItemAtPath:a toPath:b error:NULL]);
	NSInteger row = before + 1; // row 0 is "Choose a folder..."
	XCTAssertTrue([XeeFileOperations path:[table pathForRow:row] isSameFileAsPath:b], @"%@", [table pathForRow:row]);
	XCTAssertEqualObjects([[list objectAtIndex:before] objectForKey:@"filename"], @"Dest B");
	XCTAssertTrue([XeeFileOperations path:[[defaults arrayForKey:@"destinations"] objectAtIndex:before] isSameFileAsPath:b]);

	// The same for one renamed while Xee wasn't running: found when the list loads.
	NSString *d = [folder stringByAppendingPathComponent:@"Dest D"];
	XCTAssertTrue([fm moveItemAtPath:c toPath:d error:NULL]);
	[list removeAllObjects];
	[XeeDestinationView loadArray];
	XCTAssertTrue([XeeFileOperations path:[[list objectAtIndex:before + 1] objectForKey:@"path"] isSameFileAsPath:d]);
	XCTAssertEqualObjects([[list objectAtIndex:before + 1] objectForKey:@"filename"], @"Dest D");
	[table reloadData];

	// The Delete key removes the chosen destination.
	[table selectRowIndexes:[NSIndexSet indexSetWithIndex:before + 2] byExtendingSelection:NO];
	NSString *del = [NSString stringWithFormat:@"%C", (unichar)NSDeleteCharacter];
	NSEvent *key = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint modifierFlags:0 timestamp:0
								windowNumber:[[table window] windowNumber] context:nil characters:del charactersIgnoringModifiers:del isARepeat:NO keyCode:51];
	[table keyDown:key];
	XCTAssertEqual([list count], before + 1);
	XCTAssertEqualObjects([[list lastObject] objectForKey:@"filename"], @"Dest B");

	[controller cancel:nil];
	[self close:controller];

	[list setArray:savedlist];
	if (savedpaths)
		[defaults setObject:savedpaths forKey:@"destinations"];
	else
		[defaults removeObjectForKey:@"destinations"];
	if (savedbookmarks)
		[defaults setObject:savedbookmarks forKey:@"destinationBookmarks"];
	else
		[defaults removeObjectForKey:@"destinationBookmarks"];
	[XeeDestinationView updateTables];
	[savedpaths release];
	[savedbookmarks release];
	[savedlist release];
}

@end
