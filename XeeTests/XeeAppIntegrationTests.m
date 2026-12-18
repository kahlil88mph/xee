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
#import "XeePasswordPanel.h"
#import "XeePrefKeys.h"
#import "XeeRenamePanel.h"
#import "XeeStringAdditions.h"
#import "XeeTypes.h"
#import "XeeControllerFileActions.h"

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
	for (;;) {
		// Drain per iteration, as the app's event loop does after each event; the
		// condition gets its own pool because reading a __weak variable autoreleases.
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

static BOOL SameColor(NSColor *a, NSColor *b)
{
	NSColor *x = [a colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
	NSColor *y = [b colorUsingColorSpace:[NSColorSpace sRGBColorSpace]];
	if (!x || !y)
		return NO;
	return fabs([x redComponent] - [y redComponent]) < 0.01 && fabs([x greenComponent] - [y greenComponent]) < 0.01 &&
		   fabs([x blueComponent] - [y blueComponent]) < 0.01 && fabs([x alphaComponent] - [y alphaComponent]) < 0.01;
}

static void CollectColorWells(NSView *view, NSMutableArray *wells)
{
	if ([view isKindOfClass:[NSColorWell class]] && ![wells containsObject:view])
		[wells addObject:view];
	if ([view isKindOfClass:[NSTabView class]]) {
		for (NSTabViewItem *item in [(NSTabView *)view tabViewItems])
			CollectColorWells([item view], wells);
	}
	for (NSView *subview in [view subviews])
		CollectColorWells(subview, wells);
}

@interface XeeAppIntegrationTests : XCTestCase {
	NSString *folder;
	BOOL passwordAnswered;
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

- (void)testNativeFullScreen
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	NSWindow *window = [controller window];
	NSView *statusbar = [controller valueForKey:@"statusbar"];
	NSView *imageview = [controller valueForKey:@"imageview"];
	BOOL statushidden = [statusbar isHidden];
	NSRect frame = [window frame];

	XCTAssertTrue([window collectionBehavior] & NSWindowCollectionBehaviorFullScreenPrimary);

	// Toggling is ignored while a transition runs, so wait for each one to finish.
	__block BOOL entered = NO, exited = NO;
	NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
	id enterobserver = [center addObserverForName:NSWindowDidEnterFullScreenNotification object:window queue:nil
										   usingBlock:^(NSNotification *note) { entered = YES; }];
	id exitobserver = [center addObserverForName:NSWindowDidExitFullScreenNotification object:window queue:nil
										  usingBlock:^(NSNotification *note) { exited = YES; }];

	// The same window goes full screen, showing only the image.
	[controller fullScreen:nil];
	XCTAssertTrue(WaitFor(10, ^{ return entered; }));
	XCTAssertTrue([window styleMask] & NSWindowStyleMaskFullScreen);
	XCTAssertTrue([controller isFullscreen]);
	XCTAssertTrue(NSEqualSizes([window frame].size, [[window screen] frame].size));
	NSApplicationPresentationOptions proposed = NSApplicationPresentationFullScreen | NSApplicationPresentationAutoHideMenuBar | NSApplicationPresentationAutoHideDock;
	XCTAssertEqual([controller window:window willUseFullScreenPresentationOptions:proposed], proposed | NSApplicationPresentationAutoHideToolbar);
	XCTAssertTrue([statusbar isHidden]);
	XCTAssertFalse([[imageview valueForKey:@"drawresize"] boolValue]);
	XCTAssertEqual([imageview window], window);
	XCTAssertFalse([controller validateAction:@selector(toggleStatusBar:)]);

	// Sheets still attach to the window in full screen.
	XCTAssertTrue([controller validateAction:@selector(copyFile:)]);

	[controller fullScreen:nil];
	XCTAssertTrue(WaitFor(10, ^{ return exited; }));
	[center removeObserver:enterobserver];
	[center removeObserver:exitobserver];
	XCTAssertFalse([window styleMask] & NSWindowStyleMaskFullScreen);
	XCTAssertFalse([controller isFullscreen]);
	XCTAssertEqual([statusbar isHidden], statushidden);
	XCTAssertEqualWithAccuracy(NSMidX([window frame]), NSMidX(frame), 2);
	XCTAssertEqualWithAccuracy(NSMidY([window frame]), NSMidY(frame), 2);

	[self closeController:controller];
}

- (void)testStatusBarToggleResizesImageArea
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	NSView *statusbar = [controller valueForKey:@"statusbar"];
	NSView *split = [controller valueForKey:@"splitview"];
	NSView *imageview = [controller valueForKey:@"imageview"];
	BOOL wasHidden = [statusbar isHidden];

	[controller setStatusBarHidden:NO];
	CGFloat shown = [split frame].size.height;
	XCTAssertGreaterThan(NSMinY([split frame]), NSMaxY([statusbar frame]) - 1);

	[controller setStatusBarHidden:YES];
	XCTAssertTrue([statusbar isHidden]);
	XCTAssertEqualWithAccuracy([split frame].size.height, shown + [statusbar frame].size.height + 1, 0.5);
	XCTAssertEqualWithAccuracy(NSMinY([split frame]), 0, 0.5);
	XCTAssertEqualWithAccuracy([imageview frame].size.height, [split frame].size.height, 0.5);

	[controller setStatusBarHidden:wasHidden];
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

- (void)testColorDefaultsAreKeyedArchives
{
	NSArray *keys = @[ XeeDefaultImageBackgroundKey, XeeWindowBackgroundKey, XeeFullScreenBackgroundKey ];
	for (NSString *key in keys)
		XCTAssertNotNil(XeeColorForDefaultsKey(key), @"%@", key);
}

- (void)testMigratesOldColorDefaults
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSString *key = XeeWindowBackgroundKey;
	id saved = [[defaults persistentDomainForName:[[NSBundle mainBundle] bundleIdentifier]] objectForKey:key];

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
	NSColor *red = [NSColor colorWithCalibratedRed:1 green:0 blue:0 alpha:1]; // Xee 2.x color wells saved calibrated colors
	[defaults setObject:[NSArchiver archivedDataWithRootObject:red] forKey:key];
#pragma clang diagnostic pop
	XCTAssertNil(XeeColorForDefaultsKey(key));
	XeeMigrateColorDefaults(@[ key ]);
	XCTAssertTrue(SameColor(XeeColorForDefaultsKey(key), red), @"migrated to %@", XeeColorForDefaultsKey(key));

	[defaults setObject:[@"garbage" dataUsingEncoding:NSUTF8StringEncoding] forKey:key];
	XeeMigrateColorDefaults(@[ key ]);
	XCTAssertNotNil(XeeColorForDefaultsKey(key), @"unreadable data should fall back to the registered default");

	if (saved)
		[defaults setObject:saved forKey:key];
	else
		[defaults removeObjectForKey:key];
}

- (void)testPreferencesColorWellsShowSavedColors
{
	[maindelegate preferences:nil];
	NSWindow *prefs = [maindelegate valueForKey:@"prefswindow"];
	XCTAssertTrue([prefs isVisible]);

	NSMutableArray *wells = [NSMutableArray array];
	CollectColorWells([prefs contentView], wells);
	XCTAssertEqual([wells count], 3);

	for (NSColorWell *well in wells) {
		NSString *keypath = [[well infoForBinding:NSValueBinding] objectForKey:NSObservedKeyPathKey];
		NSString *key = [keypath substringFromIndex:[@"values." length]];
		NSColor *stored = XeeColorForDefaultsKey(key);
		XCTAssertNotNil(stored, @"%@", key);
		XCTAssertTrue(SameColor([well color], stored), @"%@ shows %@, defaults hold %@", key, [well color], stored);
	}
	[prefs orderOut:nil];
}

- (void)testSlideshowDelaySheet
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	[controller setCustomSlideshowDelay:nil];
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)([[controller window] attachedSheet] != nil); }));
	[controller delayPanelCancel:nil];
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)([[controller window] attachedSheet] == nil); }));

	// A second round reuses the panel loaded from the nib the first time.
	[controller setCustomSlideshowDelay:nil];
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)([[controller window] attachedSheet] != nil); }));
	[controller delayPanelCancel:nil];
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)([[controller window] attachedSheet] == nil); }));

	[self closeController:controller];
}

- (void)testRenameSheet
{
	XeeController *controller = [self openTestImages];
	if (!controller)
		return;

	[controller renameFileFromMenu:nil];
	__block XeeRenamePanel *panel = nil;
	XCTAssertTrue(WaitFor(5, ^{
		panel = (XeeRenamePanel *)[[controller window] attachedSheet];
		return [panel isKindOfClass:[XeeRenamePanel class]];
	}));
	[[panel valueForKey:@"namefield"] setStringValue:@"renamed.png"];
	[panel renameClick:nil];

	NSString *renamed = [folder stringByAppendingPathComponent:@"renamed.png"];
	XCTAssertTrue(WaitFor(5, ^{ return [[NSFileManager defaultManager] fileExistsAtPath:renamed]; }));
	XCTAssertTrue(WaitFor(5, ^{ return [[[controller window] title] isEqual:@"renamed.png"]; }),
				  @"window still shows %@", [[controller window] title]);
	XCTAssertTrue(WaitFor(5, ^{ return (BOOL)([[controller window] attachedSheet] == nil); }));
	[self closeController:controller];
}

- (void)answerPasswordPanel:(NSTimer *)timer
{
	for (NSWindow *window in [NSApp windows]) {
		if ([window isKindOfClass:[XeePasswordPanel class]] && [window isVisible]) {
			[[window valueForKey:@"passwordfield"] setStringValue:@"secret"];
			[(XeePasswordPanel *)window openClick:nil];
			passwordAnswered = YES;
			[timer invalidate];
			return;
		}
	}
}

- (void)testPasswordPanelOpensEncryptedArchive
{
	NSString *png = [folder stringByAppendingPathComponent:@"inside.png"];
	[TestImageData(kUTTypePNG, 50, 20) writeToFile:png atomically:YES];
	NSString *zip = [folder stringByAppendingPathComponent:@"locked.zip"];
	NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/usr/bin/zip" arguments:@[ @"-q", @"-j", @"-P", @"secret", zip, png ]];
	[task waitUntilExit];
	XCTAssertEqual([task terminationStatus], 0);
	[[NSFileManager defaultManager] removeItemAtPath:png error:NULL];

	passwordAnswered = NO;
	NSTimer *timer = [NSTimer timerWithTimeInterval:0.2 target:self selector:@selector(answerPasswordPanel:) userInfo:nil repeats:YES];
	[[NSRunLoop currentRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
	[[NSRunLoop currentRunLoop] addTimer:timer forMode:NSModalPanelRunLoopMode];

	XCTAssertTrue([(id)[NSApp delegate] application:NSApp openFile:zip]);
	__block XeeController *controller = nil;
	BOOL loaded = WaitFor(15, ^{
		for (NSWindow *window in [NSApp windows]) {
			XeeController *candidate = (XeeController *)[window delegate];
			if ([candidate isKindOfClass:[XeeController class]] && [window isVisible] && [candidate image] &&
				![[candidate image] needsLoading] && [[candidate image] width] == 50)
				controller = candidate;
		}
		return (BOOL)(controller != nil);
	});
	[timer invalidate];

	XCTAssertTrue(passwordAnswered, @"the password panel never appeared");
	XCTAssertTrue(loaded, @"the encrypted image didn't load");
	if (controller)
		[self closeController:controller];
}

- (void)testClosedWindowsAreFreed
{
	// Each window's controller keeps its nib objects (itself included) until the
	// window closes. Check that closing really frees the controller, its window and
	// its image, so nothing leaks per window.
	for (int round = 0; round < 4; round++) {
		__weak XeeController *weakController = nil;
		__weak NSWindow *weakWindow = nil;
		__weak XeeImage *weakImage = nil;

		@autoreleasepool {
			XeeController *controller = [self openTestImages];
			if (!controller)
				return;
			weakController = controller;
			weakWindow = [controller window];
			weakImage = [controller image];
			XCTAssertNotNil(weakImage);
			[self closeController:controller];
		}

		XCTAssertTrue(WaitFor(5, ^{ return (BOOL)(weakController == nil); }), @"round %d: controller was not freed", round);
		XCTAssertTrue(WaitFor(5, ^{ return (BOOL)(weakImage == nil); }), @"round %d: image was not freed", round);
		XCTAssertTrue(WaitFor(5, ^{ return (BOOL)(weakWindow == nil); }), @"round %d: window was not freed", round);

		// A fresh folder each round, so each image opens a new window.
		[[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
		[folder release];
		folder = [[NSTemporaryDirectory() stringByAppendingPathComponent:[[NSUUID UUID] UUIDString]] retain];
		[[NSFileManager defaultManager] createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
	}
}

@end
