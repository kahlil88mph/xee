#include <tgmath.h>
#import "XeeCollisionPanel.h"
#import "XeeDestinationList.h"
#import "XeeRenamePanel.h"
#import "XeeController.h"
#import "XeeControllerImageActions.h"
#import "XeeControllerNavigationActions.h"
#import "XeeDelegate.h"
#import "XeeView.h"
#import "XeeImage.h"
#import "XeeImageSource.h"
#import "XeeStatusBar.h"
#import "XeeSegmentedItem.h"
#import "XeeClipboardSource.h"
#import "XeePropertiesController.h"
#import "XeeApplicationName.h"
#import "XeeMoveTool.h"
#import "XeeCropTool.h"
#import "XeePasswordPanel.h"
#import "XeeStringAdditions.h"
#import "XeePrefKeys.h"
#import "XeeControllerFileActions.h"
#import "XeeThumbnailStrip.h"

extern CGFloat XeeZoomLevels[];
extern NSInteger XeeNumberOfZoomLevels;

NSString *const XeeFrontImageDidChangeNotification = @"XeeFrontImageDidChangeNotification";
NSString *const XeeSetStatusBarHiddenNotification = @"XeeSetStatusBarHiddenNotification";

static NSMutableArray *controllers = nil;

// XeeController

@implementation XeeController
@synthesize zoom;
@synthesize image = currimage;

- (id)init
{
	if (self = [super init]) {
		source = nil;
		currimage = nil;

		zoom = 1;
		touchrotation = 0;
		touchrotateleftpoint = touchrotaterightpoint = 0;
		blocked = awake = autofullscreen = NO;
		drawer_mode = XeeNoMode;

		movetool = nil;
		croptool = nil;

		toolbaritems = nil;
		toolbaridentifiers = nil;
		undo = [[NSUndoManager alloc] init];
		fileundo = [[NSUndoManager alloc] init];

		infullscreen = NO;

		slideshowtimer = nil;

		copiedcgimage = NULL;

		tasks = [[NSMutableArray alloc] init];
		nibobjects = [[NSMutableArray alloc] init];

		renamepanel = nil;
		collisionpanel = nil;
		passwordpanel = nil;
		delaypanel = nil;

		[controllers addObject:self];
	}
	return self;
}

- (void)dealloc
{
	CGImageRelease(copiedcgimage);

	[[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)awakeFromNib
{
	if (awake)
		return;
	awake = YES;

	[self setupSplitView];

	movetool = (XeeMoveTool *)[XeeMoveTool toolForView:imageview];
	[imageview setTool:movetool];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(setStatusBarHiddenNotification:)
												 name:XeeSetStatusBarHiddenNotification
											   object:nil];

	[[NSNotificationCenter defaultCenter] addObserver:self
											 selector:@selector(refreshImageNotification:)
												 name:XeeRefreshImageNotification
											   object:nil];

	NSToolbar *toolbar = [[NSToolbar alloc] initWithIdentifier:@"BrowserToolbar"];
	toolbar.delegate = self;
	toolbar.displayMode = NSToolbarDisplayModeIconOnly;
	toolbar.allowsUserCustomization = YES;
	toolbar.autosavesConfiguration = YES;
	[self setupToolbarItems];
	window.toolbar = toolbar;

	[window setCollectionBehavior:[window collectionBehavior] | NSWindowCollectionBehaviorFullScreenPrimary];

	[self setStatusBarHidden:[[NSUserDefaults standardUserDefaults] boolForKey:XeeHideStatusBarKey]];
	[self setThumbnailStripShown:[[NSUserDefaults standardUserDefaults] boolForKey:XeeShowThumbnailsKey]];

	[self updateWindowPosition];
}

- (void)dismantle
{
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:nil];

	[maindelegate controllerWillExit:self];

	[source setDelegate:nil];
	[source stop];

	// kill slideshow timer
	[slideshowtimer invalidate];
	slideshowtimer = nil;

	statusbar = nil; // inhibit useless updates
	[self setImage:nil];

	// Release the window's nib objects, this controller among them. -dismantle runs
	// from -performSelector:afterDelay:, which keeps self alive until it returns.
	nibobjects = nil;
}

- (void)adoptNibObjects:(NSArray *)objects
{
	[nibobjects addObjectsFromArray:objects];
}

- (void)windowWillClose:(NSNotification *)notification
{
	if ([notification object] != window)
		return;
	[self performSelector:@selector(dismantle) withObject:nil afterDelay:0];
}

- (void)windowDidBecomeMain:(NSNotification *)notification
{
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];
	[statusbar setNeedsDisplay:YES];
}

- (void)windowDidResignMain:(NSNotification *)notification
{
	[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:nil];
	[statusbar setNeedsDisplay:YES];
}

- (void)windowDidMove:(NSNotification *)notification
{
	if ([notification object] != window || infullscreen)
		return;
	[self updateWindowPosition];
}

- (void)windowDidResize:(NSNotification *)notification
{
	if ([notification object] != window || infullscreen)
		return;
	[self updateWindowPosition];
}

- (void)windowWillMiniaturize:(NSNotification *)notification
{
	if ([notification object] != window)
		return;
	[imageview copyGLtoQuartz];
	[window setOpaque:NO]; // required to make the Quartz underlay and the window shadow appear correctly
}

- (void)windowDidMiniaturize:(NSNotification *)notification
{
	if ([notification object] != window)
		return;
	[window setOpaque:YES];
}

- (NSUndoManager *)windowWillReturnUndoManager:(NSNotification *)notification
{
	// Image edits only last while their image is shown, so they are always the more recent.
	if ([undo canUndo])
		return undo;
	if ([fileundo canUndo])
		return fileundo;
	if ([undo canRedo])
		return undo;
	return fileundo;
}

- (void)setStatusBarHiddenNotification:(NSNotification *)notification
{
	if (infullscreen) {
		// Full screen hides the status bar; apply the setting on the way out.
		statusbarhiddenbeforefullscreen = [[notification object] boolValue];
		return;
	}
	[self setStatusBarHidden:[[notification object] boolValue]];
	[self setZoom:zoom]; // well, better than not doing it, I guess
}

- (void)refreshImageNotification:(NSNotification *)notification
{
	[imageview invalidate];
}

- (void)scrollWheel:(NSEvent *)event
{
	if ([[NSUserDefaults standardUserDefaults] integerForKey:XeeScrollWheelFunctionKey] == 0) {
		if ([self isCropping])
			return;

		CGFloat deltay = [event deltaY];
		if (deltay == 0)
			return;

		if (IsSmoothScrollEvent(event)) {
			static const NSTimeInterval delay = 0.25;
			static NSTimeInterval prevtime = 0;
			NSTimeInterval currtime = [event timestamp];

			static CGFloat lastdistance = 0;
			static CGFloat distance = 0;

			if (currtime - prevtime > delay) {
				lastdistance = 0;
				distance = -deltay;

				if (deltay < 0) {
					[source skip:1];
					distance += 1;
				} else
					[source skip:-1];
			} else {
				int oldpos = floor(distance / 4);
				distance -= deltay;
				int pos = floor(distance / 4);

				if (oldpos != pos)
					[source skip:pos - oldpos];
			}

			prevtime = currtime;
		} else {
			if (deltay < 0)
				[source skip:1];
			else
				[source skip:-1];
		}
	}
}

- (void)beginGestureWithEvent:(NSEvent *)event
{
	touchrotation = 0;
	touchrotateleftpoint = 45;
	touchrotaterightpoint = -45;
}

- (void)endGestureWithEvent:(NSEvent *)event
{
}

- (void)magnifyWithEvent:(NSEvent *)event
{
	CGFloat delta = [event magnification];
	CGFloat newzoom = zoom * (delta + 1.0);
	[self setZoom:newzoom];
}

- (void)rotateWithEvent:(NSEvent *)event
{
	touchrotation += [event deltaZ];

	if (touchrotation > touchrotateleftpoint) {
		touchrotateleftpoint += 80;
		touchrotaterightpoint += 80;
		[self rotateCCW:nil];
	} else if (touchrotation < touchrotaterightpoint) {
		touchrotateleftpoint -= 80;
		touchrotaterightpoint -= 80;
		[self rotateCW:nil];
	}
}

- (void)swipeWithEvent:(NSEvent *)event
{
	CGFloat x = [event deltaX];
	if (x > 0) {
		[self skipPrev:nil];
	} else if (x < 0) {
		[self skipNext:nil];
	}
}

- (void)xeeImageSource:(XeeImageSource *)msgsource imageDidChange:(XeeImage *)image
{
	NSString *title = [source windowTitle];
	if (title) {
		[window setTitle:title];
	} else {
		[window setTitle:XeeApplicationName()];
	}

	NSString *filename = [source windowRepresentedFilename];
	if (filename)
		[window setRepresentedFilename:filename];

	[self setImage:image];
	[self updateStatusBar];
	[thumbstrip showCurrentImage];
}

- (void)xeeImageSource:(XeeImageSource *)source imageListDidChange:(NSInteger)num
{
	[self updateStatusBar];
	[thumbstrip reloadImages];
}

- (NSString *)xeeImageSourceDemandsPassword:(XeeImageSource *)source
{
	if (!passwordpanel) {
		NSNib *nib = [[NSNib alloc] initWithNibNamed:@"PasswordPanel" bundle:nil];
		[nib instantiateWithOwner:self keepingTopLevelObjectsIn:nibobjects];
	}

	//[source setActionsBlocked:YES];

	return [passwordpanel runModalForPasswordWindow:window];
}

- (void)xeeView:(XeeView *)view imageDidChange:(XeeImage *)image
{
	[self updateStatusBar]; // should this be handled by PropertiesDidChange?
}

- (void)xeeView:(XeeView *)view imageSizeDidChange:(XeeImage *)image
{
	NSSize newsize = NSMakeSize(zoom * (float)[currimage width], zoom * (float)[currimage height]);
	[self setImageSize:newsize];

	[imageview setTool:movetool];
	[imageview setFocus:NSMakePoint(0, 0)];
	[imageview setNeedsDisplay:YES];
	//[self updateStatusBar]; // should do a PropertiesDidChange too!
}

- (void)xeeView:(XeeView *)view imagePropertiesDidChange:(XeeImage *)image
{
	if ([[NSApplication sharedApplication] mainWindow] == window)
		[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];

	NSString *title = [source windowTitle];
	if (title) {
		[window setTitle:title];
	} else {
		[window setTitle:XeeApplicationName()];
	}

	NSString *filename = [source windowRepresentedFilename];
	if (filename)
		[window setRepresentedFilename:filename];

	[self updateStatusBar];
}

- (XeeImageSource *)imageSource
{
	return source;
}

- (NSWindow *)window
{
	return window;
}



- (XeeFSRef *)currentRef
{
	return [currimage ref];
}

- (NSString *)currentFilename // should probably be removed
{
	return [currimage filename];
}

- (NSArray *)currentProperties
{
	if (!currimage)
		return nil;

	NSMutableArray *proparray = [NSMutableArray array];

	[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
											  NSLocalizedString(@"Image properties", @"Image properties section title")
													   identifier:@"common.image"
												  labelsAndValues:
													  NSLocalizedString(@"Image width", @"Image width property label"),
													  @([currimage width]),
													  NSLocalizedString(@"Image height", @"Image height property label"),
													  @([currimage height]),
													  NSLocalizedString(@"File format", @"File format property label"),
													  [currimage format],
													  NSLocalizedString(@"Colour format", @"Colour format property label"),
													  [currimage depth],
													  nil]];

	NSRect crop = [currimage croppingRect];
	if ([self isCropping]) {
		NSRect currcrop = [croptool croppingRect];

		[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
												  NSLocalizedString(@"Cropping properties", @"Cropping properties section title")
														   identifier:@"common.cropping"
													  labelsAndValues:
														  NSLocalizedString(@"Full image width", @"Full image width property label"),
														  @([currimage fullWidth]),
														  NSLocalizedString(@"Full image height", @"Full image height property label"),
														  @([currimage fullHeight]),
														  NSLocalizedString(@"Current crop width", @"Current crop width property label"),
														  [NSNumber numberWithInt:currcrop.size.width],
														  NSLocalizedString(@"Current crop height", @"Current crop height property label"),
														  [NSNumber numberWithInt:currcrop.size.height],
														  NSLocalizedString(@"Cropping left", @"Cropping left property label"),
														  [NSNumber numberWithInt:crop.origin.x + currcrop.origin.x],
														  NSLocalizedString(@"Cropping right", @"Cropping right property label"),
														  [NSNumber numberWithInt:[currimage fullWidth] - currcrop.size.width - crop.origin.x - currcrop.origin.x],
														  NSLocalizedString(@"Cropping top", @"Cropping top property label"),
														  [NSNumber numberWithInt:crop.origin.y + currcrop.origin.y],
														  NSLocalizedString(@"Cropping bottom", @"Cropping bottom property label"),
														  [NSNumber numberWithInt:[currimage fullHeight] - currcrop.size.height - crop.origin.y - currcrop.origin.y],
														  nil]];
	} else if (crop.size.width != [currimage fullWidth] || crop.size.height != [currimage fullHeight]) {
		[proparray addObject:[XeePropertyItem subSectionItemWithLabel:
												  NSLocalizedString(@"Cropping properties", @"Cropping properties section title")
														   identifier:@"common.cropping"
													  labelsAndValues:
														  NSLocalizedString(@"Full image width", @"Full image width property label"),
														  @([currimage fullWidth]),
														  NSLocalizedString(@"Full image height", @"Full image height property label"),
														  @([currimage fullHeight]),
														  NSLocalizedString(@"Cropping left", @"Cropping left property label"),
														  [NSNumber numberWithInt:crop.origin.x],
														  NSLocalizedString(@"Cropping right", @"Cropping right property label"),
														  [NSNumber numberWithInt:[currimage fullWidth] - crop.size.width - crop.origin.x],
														  NSLocalizedString(@"Cropping top", @"Cropping top property label"),
														  [NSNumber numberWithInt:crop.origin.y],
														  NSLocalizedString(@"Cropping bottom", @"Cropping bottom property label"),
														  [NSNumber numberWithInt:[currimage fullHeight] - crop.size.height - crop.origin.y],
														  nil]];
	}

	XeeFSRef *ref = [currimage ref];
	NSDictionary *attrs = [currimage attributes];
	if (ref && attrs) {
		NSString *filename = [currimage filename];
		XeePropertyItem *item;

		[proparray addObject:item = [XeePropertyItem subSectionItemWithLabel:
														 NSLocalizedString(@"File properties", @"File properties section title")
																  identifier:@"common.file"
															 labelsAndValues:
																 NSLocalizedString(@"File name", @"File name property label"),
																 [filename lastPathComponent],
																 NSLocalizedString(@"Full path", @"Full path property label"),
																 filename,
																 NSLocalizedString(@"File size", @"File size property label"), //	55.92 kB (57264 bytes)
																 [NSString stringWithFormat:
																			   NSLocalizedString(@"%@ (%qu bytes)", @"File size property value (%@ is shortened filesize, %qu is exact)"),
																			   XeeDescribeSize([currimage fileSize]), [currimage fileSize]],
																 NSLocalizedString(@"Modification date", @"Modification date property label"),
																 [attrs fileModificationDate],
																 NSLocalizedString(@"Creation date", @"Creation date property label"),
																 [attrs fileCreationDate],
																 nil]];

		NSMutableArray *fileprops = [item value];

		// Check for futaba timestamp name
		NSString *namepart = [[filename lastPathComponent] stringByDeletingPathExtension];
		NSInteger len = [namepart length];

		if (len == 10 || len == 13 || len == 17) {
			BOOL matches = YES;
			for (int i = 0; i < len; i++) {
				unichar c = [namepart characterAtIndex:i];
				if (i < 13 && !(c >= '0' || c <= '9')) {
					matches = NO;
				}
				if (i >= 13 && !((c >= '0' && c <= '9') || (c >= 'a' || c <= 'f') || (c >= 'A' || c <= 'F'))) {
					matches = NO;
				}
			}

			if (matches) {
				int seconds = [[namepart substringToIndex:10] intValue];
				if (seconds > 1000000000) {
					[fileprops addObject:[XeePropertyItem itemWithLabel:
															  NSLocalizedString(@"Futaba timestamp", @"Futaba timestamp property label")
																  value:[NSDate dateWithTimeIntervalSince1970:seconds]]];
				}
			}
		}
	}

	[proparray addObjectsFromArray:[currimage properties]];

	return proparray;
}

- (BOOL)isFullscreen
{
	return infullscreen;
}

- (void)setImageSource:(XeeImageSource *)newsource
{
	if (source == newsource)
		return;

	[source setDelegate:nil];
	[source stop];

	source = newsource;
	[source setDelegate:self];
	[source setFileUndoManager:fileundo];
	[thumbstrip setImageSource:source];
	[source start];
	//[source pickCurrentImage];

	[self setDrawerEnableState];
}

- (void)setImage:(XeeImage *)image
{
	if (image != currimage) {
		currimage = image;
	}

	if (currimage) {
		[currimage setFrame:0];
		[currimage resetTransformations];
		[imageview setTool:movetool];
		[imageview setImage:currimage];
		[self setStandardImageSize];
	} else {
		[imageview setImage:nil];
	}

	NSWindow *keywin = [[NSApplication sharedApplication] mainWindow];
	if (keywin == window) {
		[[NSNotificationCenter defaultCenter] postNotificationName:XeeFrontImageDidChangeNotification object:self];
	}

	[self updateStatusBar];

	[undo removeAllActions];
}

- (void)setZoom:(CGFloat)newzoom
{
	if (!currimage)
		return;

	NSSize newsize = NSMakeSize(floor(newzoom * (CGFloat)[currimage width] + 0.5), floor(newzoom * (CGFloat)[currimage height] + 0.5));
	[self setImageSize:newsize];

	zoom = newzoom;
	[[NSUserDefaults standardUserDefaults] setFloat:zoom forKey:@"savedZoom"];

	[self updateStatusBar];
}

- (void)setFrame:(NSInteger)frame
{
	if (!currimage)
		return;
	if (frame == [currimage frame])
		return;
	if ([currimage frames] == 0)
		return;

	if (frame < 0) {
		frame = 0;
	}
	if (frame >= [currimage frames]) {
		frame = [currimage frame] - 1;
	}

	[imageview setTool:movetool];
	[currimage setFrame:frame];
}

- (void)updateWindowPosition
{
	NSRect windowframe = [window frame];
	window_focus_x = windowframe.origin.x + windowframe.size.width / 2;
	window_focus_y = windowframe.origin.y + windowframe.size.height / 2;
}

- (void)setImageSize:(NSSize)size
{
	[self setImageSize:size resetFocus:NO];
}

- (void)setImageSize:(NSSize)size resetFocus:(BOOL)reset
{
	[imageview setImageSize:size];
	if (reset) {
		[imageview setFocus:NSMakePoint(0, 0)];
	}

	if ([self isResizeBlocked]) {
		return;
	}

	if (infullscreen) {
		return;
	}

	NSRect screenframe = [self availableScreenSpace];
	NSRect windowframe = [window frame];
	NSSize viewsize = [imageview bounds].size;
	NSSize minsize = [self minViewSize];

	// Retina Support
	NSScreen *currentScreen = [imageview.window screen];
	if ([currentScreen respondsToSelector:@selector(backingScaleFactor)]) {
		CGFloat scaleFactor = [currentScreen backingScaleFactor];
		size.width /= scaleFactor;
		size.height /= scaleFactor;
	}

	if (size.width < minsize.width) {
		size.width = minsize.width;
	}
	if (size.height < minsize.height) {
		size.height = minsize.height;
	}

	NSInteger borderwidth = windowframe.size.width - viewsize.width;
	NSInteger borderheight = windowframe.size.height - viewsize.height;
	NSInteger win_width = size.width + borderwidth;
	NSInteger win_height = size.height + borderheight;

	if (win_width > screenframe.size.width)
		win_width = screenframe.size.width;
	if (win_height > screenframe.size.height)
		win_height = screenframe.size.height;

	NSInteger focus_x = window_focus_x;
	NSInteger focus_y = window_focus_y;
	NSInteger win_x = window_focus_x - win_width / 2;
	NSInteger win_y = window_focus_y - win_height / 2;

	if (win_x < screenframe.origin.x)
		win_x = screenframe.origin.x;
	if (win_y < screenframe.origin.y)
		win_y = screenframe.origin.y;
	if (win_x + win_width > screenframe.origin.x + screenframe.size.width)
		win_x = screenframe.origin.x + screenframe.size.width - win_width;
	if (win_y + win_height > screenframe.origin.y + screenframe.size.height)
		win_y = screenframe.origin.y + screenframe.size.height - win_height;

	//	int width=win_width-borderwidth;
	//	int height=win_height-borderheight;
	//	[imageview setFocus:focus];

	[window setFrame:NSMakeRect(win_x, win_y, win_width, win_height) display:YES];
	//[window invalidateCursorRectsForView:imageview]; // just to make sure

	if (reset)
		[imageview setFocus:NSMakePoint(0, 0)];

	window_focus_x = focus_x; // make sure we remember the old position
	window_focus_y = focus_y;
}

- (void)setStandardImageSize
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSSize maxsize = [self maxViewSize];

	BOOL shrink = [defaults boolForKey:XeeShrinkToFitKey];
	BOOL enlarge = [defaults boolForKey:XeeEnlargeToFitKey];
	BOOL remember = [defaults boolForKey:XeeRememberZoomKey];
	BOOL rememberfocus = [defaults boolForKey:XeeRememberFocusKey];
	CGFloat savedzoom = [defaults floatForKey:XeeSavedZoomKey];

	CGFloat imgWidthInPoints = (CGFloat)[currimage width];
	CGFloat imgHeightInPoints = (CGFloat)[currimage height];

	// Retina Support
	NSScreen *currentScreen = [imageview.window screen];
	if ([currentScreen respondsToSelector:@selector(backingScaleFactor)]) {
		CGFloat scaleFactor = [currentScreen backingScaleFactor];
		imgWidthInPoints /= scaleFactor;
		imgHeightInPoints /= scaleFactor;
	}

	CGFloat horiz_zoom = maxsize.width / imgWidthInPoints;
	CGFloat vert_zoom = maxsize.height / imgHeightInPoints;

	CGFloat min_zoom = fmin(horiz_zoom, vert_zoom);

	if (remember) {
		zoom = savedzoom;
	} else {
		zoom = 1;
	}

	if (shrink && min_zoom < zoom) {
		zoom = min_zoom;
	}
	if (enlarge && min_zoom > zoom) {
		zoom = min_zoom;
	}

	NSSize newsize = NSMakeSize(zoom * (CGFloat)[currimage width], zoom * (CGFloat)[currimage height]);

	[self setImageSize:newsize resetFocus:!rememberfocus];
}

@synthesize resizeBlocked = blocked;

- (void)setResizeBlockFromSender:(id)sender
{
	if (sender && [sender isKindOfClass:[NSToolbarItem class]])
		[self setResizeBlock:YES];
	else
		[self setResizeBlock:NO];
}

- (BOOL)isResizeBlocked
{
	switch ([[NSUserDefaults standardUserDefaults] integerForKey:@"windowResizing"]) {
		case 1:
			return blocked;
		case 2:
			return YES;
		default:
			return NO;
	}
}

- (NSSize)maxViewSize
{
	if (infullscreen) {
		return [imageview bounds].size;
	} else if ([self isResizeBlocked]) {
		return [imageview bounds].size;
	} else {
		NSSize screensize = [self availableScreenSpace].size;
		NSSize windowsize = [window frame].size;
		NSSize viewsize = [imageview bounds].size;

		return NSMakeSize(screensize.width - windowsize.width + viewsize.width, screensize.height - windowsize.height + viewsize.height);
	}
}

- (NSSize)minViewSize
{
	NSSize size = NSMakeSize(256, 128);

	if ([self isSidebarOpen]) {
		// Keep every destination visible: the list's rows plus the mode switch above it.
		NSScrollView *scroll = [destinationtable enclosingScrollView];
		CGFloat rowheight = [destinationtable rowHeight] + [destinationtable intercellSpacing].height;
		CGFloat listheight = [destinationtable numberOfRows] * rowheight + 2;
		CGFloat chrome = [sidebarview bounds].size.height - [scroll frame].size.height;
		if (size.height < listheight + chrome) {
			size.height = listheight + chrome;
		}
	}
	return size;
}

- (NSRect)availableScreenSpace
{
	// The sidebar is part of the window, so the window border already accounts for it.
	return [[window screen] visibleFrame];
}

//
// Sidebar
//

#define XeeSidebarMinWidth 156.0
#define XeeSidebarMaxWidth 600.0
#define XeeSidebarWidthKey @"sidebarWidth"

- (void)setupSplitView
{
	// The window nib holds the image view and the destination list separately: put both
	// in a split view that takes the image view's place, with the list hidden at first.
	NSView *content = [imageview superview];
	splitview = [[NSSplitView alloc] initWithFrame:[imageview frame]];
	[splitview setVertical:YES];
	[splitview setDividerStyle:NSSplitViewDividerStyleThin];
	[splitview setAutoresizingMask:[imageview autoresizingMask]];
	[splitview setDelegate:self];
	[content addSubview:splitview positioned:NSWindowBelow relativeTo:imageview];

	[imageview removeFromSuperview];
	[imageview setFrame:[splitview bounds]];
	[imageview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
	[splitview addSubview:imageview];

	[sidebarview setAutoresizingMask:NSViewHeightSizable];

	sidebarwidth = [[NSUserDefaults standardUserDefaults] floatForKey:XeeSidebarWidthKey];
	if (sidebarwidth < XeeSidebarMinWidth || sidebarwidth > XeeSidebarMaxWidth) {
		sidebarwidth = 200;
	}
}

- (BOOL)isSidebarOpen
{
	return sidebarview && [sidebarview superview] == splitview;
}

- (BOOL)isInNativeFullScreen
{
	return ([window styleMask] & NSWindowStyleMaskFullScreen) != 0;
}

- (void)openSidebar
{
	if ([self isSidebarOpen] || !splitview) {
		return;
	}

	CGFloat extra = sidebarwidth + [splitview dividerThickness];

	// Widen the window so the image keeps its size, as the drawer did, moving it left
	// if it would run off the screen.
	if (![self isInNativeFullScreen] && ![window isZoomed]) {
		NSRect frame = [window frame];
		NSRect visible = [[window screen] visibleFrame];
		frame.size.width += extra;
		if (NSMaxX(frame) > NSMaxX(visible)) {
			frame.origin.x = NSMaxX(visible) - frame.size.width;
		}
		if (frame.origin.x < visible.origin.x) {
			frame.size.width -= visible.origin.x - frame.origin.x;
			frame.origin.x = visible.origin.x;
		}
		[window setFrame:frame display:NO];
	}

	NSRect bounds = [splitview bounds];
	[sidebarview setFrame:NSMakeRect(0, 0, sidebarwidth, bounds.size.height)];
	[splitview addSubview:sidebarview];
	[splitview adjustSubviews];
	[splitview setPosition:bounds.size.width - extra ofDividerAtIndex:0];

	[imageview setNextKeyView:destinationtable];
	[destinationtable setNextKeyView:imageview];
	[window makeFirstResponder:destinationtable];
	[window display];
}

- (IBAction)closeSidebar:(id)sender
{
	if (![self isSidebarOpen]) {
		return;
	}

	sidebarwidth = [sidebarview frame].size.width;
	[[NSUserDefaults standardUserDefaults] setFloat:sidebarwidth forKey:XeeSidebarWidthKey];

	CGFloat extra = sidebarwidth + [splitview dividerThickness];

	if ([window firstResponder] == destinationtable) {
		[window makeFirstResponder:imageview];
	}
	[sidebarview removeFromSuperview];
	[imageview setNextKeyView:nil];
	[splitview adjustSubviews];

	if (![self isInNativeFullScreen] && ![window isZoomed]) {
		NSRect frame = [window frame];
		frame.size.width = fmax(frame.size.width - extra, [window minSize].width);
		[window setFrame:frame display:YES];
	}
}

- (CGFloat)splitView:(NSSplitView *)view constrainMinCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
	return fmax(proposed, [view bounds].size.width - XeeSidebarMaxWidth - [view dividerThickness]);
}

- (CGFloat)splitView:(NSSplitView *)view constrainMaxCoordinate:(CGFloat)proposed ofSubviewAt:(NSInteger)index
{
	return fmin(proposed, [view bounds].size.width - XeeSidebarMinWidth - [view dividerThickness]);
}

//
// Thumbnail strip
//

- (BOOL)isThumbnailStripShown
{
	return thumbstrip && [thumbstrip superview] != nil;
}

- (void)setThumbnailStripShown:(BOOL)shown
{
	if (shown == [self isThumbnailStripShown] || !splitview) {
		return;
	}

	if (!thumbstrip) {
		thumbstrip = [[XeeThumbnailStrip alloc] initWithFrame:NSMakeRect(0, 0, [splitview frame].size.width, [XeeThumbnailStrip stripHeight])];
		[thumbstrip setTarget:self];
		[thumbstrip setAction:@selector(thumbnailClicked:)];
		[thumbstrip setImageSource:source];
	}

	CGFloat height = [XeeThumbnailStrip stripHeight];
	BOOL resizewindow = !infullscreen && ![window isZoomed];

	if (shown) {
		// Grow the window downwards so the image keeps its size, as the sidebar does.
		if (resizewindow) {
			NSRect frame = [window frame];
			NSRect visible = [[window screen] visibleFrame];
			frame.origin.y -= height;
			frame.size.height += height;
			if (frame.origin.y < visible.origin.y) {
				frame.origin.y = visible.origin.y;
				frame.size.height = fmin(frame.size.height, NSMaxY(visible) - frame.origin.y);
			}
			[window setFrame:frame display:NO];
		}
		[[splitview superview] addSubview:thumbstrip];
		[self layoutMainArea];
		[thumbstrip reloadImages];
	} else {
		if ([window firstResponder] == [thumbstrip collectionView]) {
			[window makeFirstResponder:imageview];
		}
		[thumbstrip removeFromSuperview];
		[self layoutMainArea];
		if (resizewindow) {
			NSRect frame = [window frame];
			frame.origin.y += height;
			frame.size.height = fmax(frame.size.height - height, [window minSize].height);
			[window setFrame:frame display:YES];
		}
	}
}

- (IBAction)toggleThumbnails:(id)sender
{
	BOOL shown = ![self isThumbnailStripShown];
	[self setThumbnailStripShown:shown];
	[[NSUserDefaults standardUserDefaults] setBool:shown forKey:XeeShowThumbnailsKey];
}

- (void)thumbnailClicked:(XeeThumbnailStrip *)strip
{
	NSInteger index = [strip clickedIndex];
	[window makeFirstResponder:imageview]; // keep the arrow keys for browsing
	if (index != NSNotFound && index != [source indexOfCurrentImage]) {
		[source pickImageAtIndex:index];
	}
}

- (BOOL)splitView:(NSSplitView *)view canCollapseSubview:(NSView *)subview
{
	return NO;
}

- (BOOL)splitView:(NSSplitView *)view shouldAdjustSizeOfSubview:(NSView *)subview
{
	// When the window resizes, the image takes up the change and the sidebar keeps its width.
	return subview != sidebarview;
}

- (void)displayErrorMessage:(NSString *)title text:(NSString *)text
{
	NSAlert *alert = [[NSAlert alloc] init];

	[alert setMessageText:title];
	[alert setInformativeText:text];
	[alert setAlertStyle:NSAlertStyleCritical];
	[alert addButtonWithTitle:NSLocalizedString(@"OK", "OK button")];

	[self performSelector:@selector(displayAlert:) withObject:alert afterDelay:0];
}

- (void)displayPossibleError:(NSError *)error
{
	if (error) {
		NSAlert *alert = [NSAlert alertWithError:error];
		[alert setAlertStyle:NSAlertStyleCritical];

		[self performSelector:@selector(displayAlert:) withObject:alert afterDelay:0];
	}
}

- (void)displayAlert:(NSAlert *)alert
{
	[alert beginSheetModalForWindow:window
				  completionHandler:^(NSModalResponse returnCode){
					  // do nothing
				  }];
}

- (void)detachBackgroundTaskWithMessage:(NSString *)message selector:(SEL)selector target:(id)target object:(id)object
{
	NSDictionary *task = [NSDictionary dictionaryWithObjectsAndKeys:
										   message, @"message",
										   [NSValue valueWithPointer:selector], @"selector",
										   target, @"target",
										   object, @"object",
										   nil];
	[tasks addObject:task];

	[NSThread detachNewThreadSelector:@selector(detachBackgroundTask:) toTarget:self withObject:task];

	[self updateStatusBar];
}

- (void)detachBackgroundTask:(NSDictionary *)task
{
	@autoreleasepool {
		@try {
			// Task selectors take one object and return nothing.
			id target = [task objectForKey:@"target"];
			SEL selector = [[task objectForKey:@"selector"] pointerValue];
			void (*run)(id, SEL, id) = (void (*)(id, SEL, id))[target methodForSelector:selector];
			run(target, selector, [task objectForKey:@"object"]);
		} @catch (NSException *e) {
			NSLog(@"Error performing task \"%@\": %@", [task objectForKey:@"message"], e);
		}

		[tasks performSelectorOnMainThread:@selector(removeObject:) withObject:task waitUntilDone:YES];
		[self performSelectorOnMainThread:@selector(updateStatusBar) withObject:nil waitUntilDone:NO];
	}
}

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar itemForItemIdentifier:(NSString *)identifier willBeInsertedIntoToolbar:(BOOL)flag
{
	return [toolbaritems objectForKey:identifier];
}

- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar
{
	return toolbaridentifiers;
}

- (NSArray *)toolbarDefaultItemIdentifiers:(NSToolbar *)toolbar
{
	return [NSArray arrayWithObjects:
						@"skip", @"end", @"zoom", @"anim", NSToolbarFlexibleSpaceItemIdentifier, @"auto", @"rotate",
						nil];
}

- (void)setupToolbarItems
{
	NSArray *items = [self makeToolbarItems];
	if (!items)
		return;

	NSEnumerator *enumerator;
	NSToolbarItem *item;

	NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithCapacity:[items count]];
	enumerator = [items objectEnumerator];
	while (item = [enumerator nextObject])
		[dict setObject:item forKey:[item itemIdentifier]];
	toolbaritems = [NSDictionary dictionaryWithDictionary:dict];

	NSMutableArray *array = [NSMutableArray arrayWithCapacity:[items count] + 3];
	enumerator = [items objectEnumerator];
	while (item = [enumerator nextObject])
		[array addObject:[item itemIdentifier]];
	[array addObject:NSToolbarSeparatorItemIdentifier];
	[array addObject:NSToolbarSpaceItemIdentifier];
	[array addObject:NSToolbarFlexibleSpaceItemIdentifier];
	toolbaridentifiers = [NSArray arrayWithArray:array];
}

- (NSArray *)makeToolbarItems
{
	NSMutableArray *array = [NSMutableArray array];

	XeeSegmentedItem *navitool = [XeeSegmentedItem itemWithIdentifier:@"navi"
																label:NSLocalizedString(@"Navigation", @"Navigation toolbar segment title")
														 paletteLabel:NSLocalizedString(@"Navigation", @"Navigation toolbar segment title")
															 segments:4];
	[navitool setSegment:0 imageName:@"tool/first" longLabel:NSLocalizedString(@"First Image", @"First Image toolbar button label") action:@selector(skipFirst:)];
	[navitool setSegment:1 imageName:@"tool/prev" longLabel:NSLocalizedString(@"Previous Image", @"Previous Image toolbar button label") action:@selector(skipPrev:)];
	[navitool setSegment:2 imageName:@"tool/next" longLabel:NSLocalizedString(@"Next Image", @"Next Image toolbar button label") action:@selector(skipNext:)];
	[navitool setSegment:3 imageName:@"tool/last" longLabel:NSLocalizedString(@"Last Image", @"Last Image toolbar button label") action:@selector(skipLast:)];
	[navitool setupView];
	[array addObject:navitool];

	XeeSegmentedItem *skiptool = [XeeSegmentedItem itemWithIdentifier:@"skip"
																label:NSLocalizedString(@"Prev Next", @"Prev/Next toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Prev/Next", @"Prev/Next toolbar segment title")
															 segments:2];
	[skiptool setSegment:0 imageName:@"tool/prev" longLabel:NSLocalizedString(@"Previous Image", @"Previous Image toolbar button label") action:@selector(skipPrev:)];
	[skiptool setSegment:1 imageName:@"tool/next" longLabel:NSLocalizedString(@"Next Image", @"Next Image toolbar button label") action:@selector(skipNext:)];
	[skiptool setupView];
	[array addObject:skiptool];

	XeeSegmentedItem *endtool = [XeeSegmentedItem itemWithIdentifier:@"end"
															   label:NSLocalizedString(@"First Last", @"First/Last toolbar segment label")
														paletteLabel:NSLocalizedString(@"First/Last", @"First/Last toolbar segment title")
															segments:2];
	[endtool setSegment:0 imageName:@"tool/first" longLabel:NSLocalizedString(@"First Image", @"First Image toolbar button label") action:@selector(skipFirst:)];
	[endtool setSegment:1 imageName:@"tool/last" longLabel:NSLocalizedString(@"Last Image", @"Last Image toolbar button label") action:@selector(skipLast:)];
	[endtool setupView];
	[array addObject:endtool];

	XeeSegmentedItem *zoomtool = [XeeSegmentedItem itemWithIdentifier:@"zoom"
																label:NSLocalizedString(@"Zoom", @"Zoom toolbar segment title")
														 paletteLabel:NSLocalizedString(@"Zoom", @"Zoom toolbar segment title")
															 segments:4];
	[zoomtool setSegment:0 imageName:@"tool/zoomin" longLabel:NSLocalizedString(@"Zoom In", @"Zoom In toolbar button label") action:@selector(zoomIn:)];
	[zoomtool setSegment:1 imageName:@"tool/zoomout" longLabel:NSLocalizedString(@"Zoom Out", @"Zoom Out toolbar button label") action:@selector(zoomOut:)];
	[zoomtool setSegment:2 imageName:@"tool/zoomactual" longLabel:NSLocalizedString(@"Actual Size", @"Actual Size toolbar button label") action:@selector(zoomActual:)];
	[zoomtool setSegment:3 imageName:@"tool/zoomfit" longLabel:NSLocalizedString(@"Fit On Screen", @"Fit On Screen toolbar button label") action:@selector(zoomFit:)];
	[zoomtool setupView];
	[array addObject:zoomtool];

	XeeSegmentedItem *animtool = [XeeSegmentedItem itemWithIdentifier:@"anim"
																label:NSLocalizedString(@"Animation", @"Animation toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Animation And Frames", @"Animation toolbar segment title")
															 segments:3];
	[animtool setSegment:0 imageName:@"tool/anim" longLabel:NSLocalizedString(@"Toggle Animation", @"Toggle Animation toolbar button label") action:@selector(toggleAnimation:)];
	[animtool setSegment:1 imageName:@"tool/nextframe" longLabel:NSLocalizedString(@"Next Frame", @"Next Frame toolbar button label") action:@selector(frameSkipNext:)];
	[animtool setSegment:2 imageName:@"tool/prevframe" longLabel:NSLocalizedString(@"Previous Frame", @"Previous toolbar button label") action:@selector(frameSkipPrev:)];
	[animtool setupView];
	[array addObject:animtool];

	XeeSegmentedItem *autotool = [XeeSegmentedItem itemWithIdentifier:@"auto"
																label:NSLocalizedString(@"Auto Orientation", @"Auto orientation toolbar segment label")
														 paletteLabel:NSLocalizedString(@"Automatic Orientation", @"Auto orientation toolbar segment title")
															 segments:1];
	[autotool setSegment:0 imageName:@"tool/autorot" longLabel:NSLocalizedString(@"Automatic Orientation", @"Automatic Orientation toolbar button label") action:@selector(autoRotate:)];
	[autotool setupView];
	[array addObject:autotool];

	XeeSegmentedItem *rotatetool = [XeeSegmentedItem itemWithIdentifier:@"rotate"
																  label:NSLocalizedString(@"Rotation", @"Rotation segment label")
														   paletteLabel:NSLocalizedString(@"Rotation", @"Rotation toolbar segment title")
															   segments:3];
	[rotatetool setSegment:0 imageName:@"tool/cw" longLabel:NSLocalizedString(@"Rotate Clockwise", @"Rotate Clockwise toolbar button label") action:@selector(rotateCW:)];
	[rotatetool setSegment:1 imageName:@"tool/ccw" longLabel:NSLocalizedString(@"Rotate Counter-clockwise", @"Rotate Counter-clockwise toolbar button label") action:@selector(rotateCCW:)];
	[rotatetool setSegment:2 imageName:@"tool/flip" longLabel:NSLocalizedString(@"Rotate 180", @"Rotate 180 toolbar button label") action:@selector(rotate180:)];
	[rotatetool setupView];
	[array addObject:rotatetool];

	XeeSegmentedItem *croppingtool = [XeeToolItem itemWithIdentifier:@"crop"
															   label:NSLocalizedString(@"Crop", @"Cropping segment label")
														paletteLabel:NSLocalizedString(@"Crop Tool", @"Cropping toolbar segment title")
														   imageName:@"tool/crop"
														   longLabel:NSLocalizedString(@"Crop Tool", @"Crop Tool toolbar button label")
															  action:@selector(crop:)
													  activeSelector:@selector(isCropping)
															  target:self];
	[array addObject:croppingtool];

	XeeSegmentedItem *deletetool = [XeeSegmentedItem itemWithIdentifier:@"delete"
																  label:@""
														   paletteLabel:NSLocalizedString(@"Delete file", @"Delete file toolbar segment title")
															   segments:1];
	[deletetool setSegment:0
					 label:NSLocalizedString(@"Delete", @"Delete file toolbar button")
				 longLabel:NSLocalizedString(@"Delete file", @"Delete file toolbar button label")
					action:@selector(askAndDelete:)];
	[deletetool setupView];
	[array addObject:deletetool];

	XeeSegmentedItem *renametool = [XeeSegmentedItem itemWithIdentifier:@"rename"
																  label:@""
														   paletteLabel:NSLocalizedString(@"Rename file", @"Rename file toolbar segment title")
															   segments:1];
	[renametool setSegment:0
					 label:NSLocalizedString(@"Rename", @"Rename file toolbar button")
				 longLabel:NSLocalizedString(@"Rename file", @"Rename file toolbar button label")
					action:@selector(renameFileFromMenu:)];
	[renametool setupView];
	[array addObject:renametool];

	XeeSegmentedItem *copytool = [XeeSegmentedItem itemWithIdentifier:@"copy"
																label:@""
														 paletteLabel:NSLocalizedString(@"File Handling", @"Copy/move toolbar segment title")
															 segments:2];
	[copytool setSegment:0
				   label:NSLocalizedString(@"Copy file", @"Copy file toolbar button label")
			   longLabel:NSLocalizedString(@"Copy", @"Copy file toolbar button")
				  action:@selector(copyFile:)];
	[copytool setSegment:1
				   label:NSLocalizedString(@"Move file", @"Move file toolbar button label")
			   longLabel:NSLocalizedString(@"Move", @"Move file toolbar button")
				  action:@selector(moveFile:)];
	[copytool setupView];
	[array addObject:copytool];

	return array;
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
	if ([item action] == @selector(toggleThumbnails:)) {
		[item setState:[self isThumbnailStripShown] ? NSOnState : NSOffState];
	}
	return [self validateAction:[item action]];
}

- (BOOL)validateAction:(SEL)action
{
	NSInteger count = [source numberOfImages];
	NSInteger curr = [source indexOfCurrentImage];
	BOOL wrap = [[NSUserDefaults standardUserDefaults] boolForKey:XeeWrapImageBrowsingKey];

	if (action == @selector(toggleStatusBar:) || action == @selector(toggleThumbnails:))
		return ![self isFullscreen];

	else if (action == @selector(save:))
		return [undo canUndo] && currimage && ![currimage needsLoading] &&
			   ([currimage losslessSaveFlags] & (XeeCanOverwriteLosslesslyFlag | XeeNotActuallyLosslessFlag)) ==
				   XeeCanOverwriteLosslesslyFlag &&
			   [source canSaveCurrentImage];
	else if (action == @selector(saveAs:))
		return currimage && ![currimage needsLoading];
	else if (action == @selector(toggleAnimation:))
		return currimage && [currimage animated];
	else if (action == @selector(frameSkipNext:) ||
			 action == @selector(frameSkipPrev:))
		return currimage && [currimage frames] > 1;
	else if (action == @selector(zoomIn:))
		return currimage && zoom < XeeZoomLevels[XeeNumberOfZoomLevels - 1];
	else if (action == @selector(zoomOut:))
		return currimage && zoom > XeeZoomLevels[0];
	else if (action == @selector(zoomActual:))
		return currimage && zoom != 1;
	else if (action == @selector(zoomFit:))
		return currimage ? YES : NO; //eek, no proper validation
	else if (action == @selector(rotateCW:) ||
			 action == @selector(rotateCCW:) ||
			 action == @selector(rotate180:) ||
			 action == @selector(rotateActual:) ||
			 action == @selector(mirrorHorizontal:) ||
			 action == @selector(mirrorVertical:) ||
			 action == @selector(crop:))
		return currimage ? YES : NO;
	else if (action == @selector(autoRotate:))
		return currimage && [currimage correctOrientation] != XeeUnknownTransformation;

	else if (action == @selector(skipNext:) ||
			 action == @selector(skip10Forward:) ||
			 action == @selector(skip100Forward:) ||
			 action == @selector(skipLast:))
		return count > 1 && (curr != count - 1 || wrap);
	else if (action == @selector(skipPrev:) ||
			 action == @selector(skip10Back:) ||
			 action == @selector(skip100Back:) ||
			 action == @selector(skipFirst:))
		return count > 1 && (curr != 0 || wrap);
	else if (action == @selector(skipRandom:) ||
			 action == @selector(skipRandomPrev:))
		return count > 1;
	else if (action == @selector(setSortOrder:) || action == @selector(toggleSortReversed:))
		return [source canSort];

	else if (action == @selector(revealInFinder:))
		return [window representedFilename] ? YES : NO;
	else if (action == @selector(renameFileFromMenu:))
		return [source canRenameCurrentImage];
	else if (action == @selector(deleteFileFromMenu:) ||
			 action == @selector(askAndDelete:))
		return [source canDeleteCurrentImage];
	else if (action == @selector(printFileFromMenu:))
		return currimage ? YES : NO;
	else if (action == @selector(moveFile:))
		return [source canMoveCurrentImage];
	else if (action == @selector(copyFile:))
		return [source canCopyCurrentImage];
	else if (action == @selector(renameAllFiles:))
		return [source canBrowse] && [source canRenameCurrentImage] && [source numberOfImages] > 0 && [source pathOfImageAtIndex:0];
	else if (action == @selector(launchAppFromMenu:) || action == @selector(openWithOtherApplication:))
		return currimage && [currimage filename];
	else if (action == @selector(launchDefaultEditor:))
		return currimage && [currimage filename] && [maindelegate defaultEditor];
	else if (action == @selector(getInfo:))
		return currimage ? YES : NO;
	else
		return YES;
}

- (void)updateStatusBar
{
	[statusbar setNeedsDisplay:YES];

	[statusbar removeAllCells];

	if ([source indexOfCurrentImage] == NSNotFound) {
		[statusbar addEntry:NSLocalizedString(@"No images available", @"Status bar message when no images are available")
				 imageNamed:@"message"];
		return;
	}

	if ([source canBrowse]) {
		[statusbar addEntry:
					   [NSString stringWithFormat:@"%ld/%ld", (long)[source indexOfCurrentImage] + 1, (long)[source numberOfImages]]
					  image:[source icon]];
	}

	if (currimage) {
		[statusbar addEntry:
					   [NSString stringWithFormat:@"%d%%", (int)(zoom * 100)]
				 imageNamed:@"zoom"];

		if ([currimage frames] > 1) {
			[statusbar addEntry:
						   [NSString stringWithFormat:@"%ld/%ld", (long)[currimage frame] + 1, (long)[currimage frames]]
					 imageNamed:@"frames"];
		}

		[statusbar addEntry:
					   [NSString stringWithFormat:@"%ldx%ld", (long)[currimage width], (long)[currimage height]]
				 imageNamed:@"size"];

		[statusbar addEntry:currimage.depth image:currimage.depthIcon];
	}

	[statusbar addEntry:XeeDescribeSize([source sizeOfCurrentImage]) imageNamed:@"filesize"];

	NSDate *date = [source dateOfCurrentImage];
	if (date) {
		[statusbar addEntry:XeeDescribeDate(date)];
	}

	if (currimage && [currimage filename]) {
		[statusbar addEntry:currimage.format image:currimage.icon];
	}

	if (!currimage) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Couldn't display file \"%@\".", @"Statusbar message when image loading fails to even identify a file"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"error"];
	} else if ([tasks count]) {
		[statusbar addEntry:[[tasks objectAtIndex:0] objectForKey:@"message"] imageNamed:@"message"];
	} else if ([currimage failed]) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Error loading image \"%@\".", @"Statusbar message when image loading fails"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"error"];
	} else if ([currimage needsLoading]) {
		[statusbar addEntry:[NSString stringWithFormat:
										  NSLocalizedString(@"Loading \"%@\"...", @"Statusbar message while loading"),
										  [source descriptiveNameOfCurrentImage]]
				 imageNamed:@"message"];
	} else if ([self isCropping]) {
		NSRect crop = [currimage croppingRect];
		NSRect currcrop = [croptool croppingRect];
		int left = crop.origin.x + currcrop.origin.x;
		int width = currcrop.size.width;
		int right = [currimage fullWidth] - currcrop.size.width - crop.origin.x - currcrop.origin.x;
		int top = crop.origin.y + currcrop.origin.y;
		int height = currcrop.size.height;
		int bottom = [currimage fullWidth] - currcrop.size.height - crop.origin.y - currcrop.origin.y;
		[statusbar addEntry:[NSString stringWithFormat:@"\u2194%d \u2195%d \u21f1%d,%d \u21f2%d,%d",
													   width, height, left, top, right, bottom]];
	} else {
		[statusbar addEntry:[source descriptiveNameOfCurrentImage]];
	}
}

- (void)setStatusBarHidden:(BOOL)hidden
{
	if (hidden == [statusbar isHidden]) {
		return;
	}

	// The separator line above the status bar goes with it.
	[statusbar setHidden:hidden];
	for (NSView *view in [[statusbar superview] subviews]) {
		if ([view isKindOfClass:[NSBox class]] && [(NSBox *)view boxType] == NSBoxSeparator) {
			[view setHidden:hidden];
		}
	}

	[self layoutMainArea];
	[imageview setDrawResizeCorner:hidden && !infullscreen];
}

- (void)layoutMainArea
{
	// From the bottom up: the status bar, the thumbnail strip, then the image and sidebar.
	NSView *main = splitview ? splitview : imageview;
	NSRect bounds = [[main superview] bounds];
	CGFloat y = [statusbar isHidden] ? 0 : [statusbar frame].size.height + 1;

	if ([self isThumbnailStripShown]) {
		CGFloat height = [XeeThumbnailStrip stripHeight];
		[thumbstrip setFrame:NSMakeRect(0, y, bounds.size.width, height)];
		y += height;
	}

	[main setFrame:NSMakeRect(0, y, bounds.size.width, fmax(bounds.size.height - y, 0))];
}

- (BOOL)isStatusBarHidden
{
	return [statusbar isHidden];
}

- (IBAction)toggleStatusBar:(id)sender
{
	BOOL newstate = ![statusbar isHidden];

	[[NSUserDefaults standardUserDefaults] setBool:newstate forKey:XeeHideStatusBarKey];

	[[NSNotificationCenter defaultCenter]
		postNotificationName:XeeSetStatusBarHiddenNotification
					  object:[NSNumber numberWithBool:newstate]];
}

- (void)setDrawerEnableState
{
	BOOL cancopy = [source canCopyCurrentImage];
	BOOL canmove = [source canMoveCurrentImage];

	if (cancopy && canmove) {
		[drawerseg setEnabled:YES forSegment:0];
		[drawerseg setEnabled:YES forSegment:1];
	} else if (cancopy) {
		[drawerseg setSelectedSegment:0];
		[drawerseg setEnabled:YES forSegment:0];
		[drawerseg setEnabled:NO forSegment:1];
	} else if (canmove) {
		[drawerseg setSelectedSegment:1];
		[drawerseg setEnabled:NO forSegment:0];
		[drawerseg setEnabled:YES forSegment:1];
	} else {
		[drawerseg setEnabled:NO forSegment:0];
		[drawerseg setEnabled:NO forSegment:1];
		[self closeSidebar:nil];
	}
}

- (IBAction)fullScreen:(id)sender
{
	[window toggleFullScreen:sender];
	autofullscreen = NO;
}

- (NSApplicationPresentationOptions)window:(NSWindow *)win willUseFullScreenPresentationOptions:(NSApplicationPresentationOptions)proposed
{
	// Only the image: the toolbar comes back with the menu bar.
	return proposed | NSApplicationPresentationAutoHideToolbar;
}

- (void)windowWillEnterFullScreen:(NSNotification *)notification
{
	infullscreen = YES;
	statusbarhiddenbeforefullscreen = [statusbar isHidden];
	[self setStatusBarHidden:YES];
	thumbnailsshownbeforefullscreen = [self isThumbnailStripShown];
	[self setThumbnailStripShown:NO];
	[imageview setDrawResizeCorner:NO]; // nothing to resize in full screen
	[[maindelegate propertiesController] setFullscreenMode:YES];
	[imageview invalidate];
}

- (void)windowDidEnterFullScreen:(NSNotification *)notification
{
	[self setStandardImageSize];
	[imageview setCursorShouldHide:YES];
}

- (void)windowWillExitFullScreen:(NSNotification *)notification
{
	[imageview setCursorShouldHide:NO];
}

- (void)windowDidExitFullScreen:(NSNotification *)notification
{
	[self leaveFullScreenState];
}

- (void)windowDidFailToEnterFullScreen:(NSWindow *)win
{
	[self leaveFullScreenState];
}

- (void)leaveFullScreenState
{
	infullscreen = NO;
	[self setStatusBarHidden:statusbarhiddenbeforefullscreen];
	[self setThumbnailStripShown:thumbnailsshownbeforefullscreen];
	[imageview setDrawResizeCorner:[statusbar isHidden]];
	[[maindelegate propertiesController] setFullscreenMode:NO];
	[imageview invalidate];
	[self setStandardImageSize];
}

- (void)autoFullScreen
{
	if ([[NSUserDefaults standardUserDefaults] boolForKey:XeeAutoFullscreenKey]) {
		[self fullScreen:nil];
		autofullscreen = YES;
	}
}

- (IBAction)confirm:(id)sender
{
	if ([self isCropping]) {
		[self crop:nil];
	}
}

- (IBAction)cancel:(id)sender
{
	if ([self isCropping]) {
		[imageview setTool:movetool];
	} else if (infullscreen) {
		if (autofullscreen) {
			[self dismantle];
		} else {
			[self fullScreen:nil];
		}
	} else if ([[maindelegate propertiesController] closeIfOpen]) {
		return;
	} else if ([self isSidebarOpen]) {
		[self closeSidebar:nil];
	} else {
		[[[NSApplication sharedApplication] keyWindow] performClose:nil];
	}
}

@end

