#import <Cocoa/Cocoa.h>

#import "XeeFSRef.h"
#import "XeeImageSource.h"

typedef NS_ENUM(int, XeeDrawerMode) {
	XeeNoMode = 0,
	XeeMoveMode = 1,
	XeeCopyMode = 2
};


extern NSString *const XeeFrontImageDidChangeNotification;

@class XeeImage, XeeImageSource, XeeView, XeeDisplayWindow, XeeThumbnailStrip;
@class XeeCollisionPanel, XeeRenamePanel, XeePasswordPanel, XeeStatusBar,
	XeeDestinationView;
@class XeeMoveTool, XeeCropTool;

@interface XeeController
	: NSObject <XeeImageSourceDelegate, NSToolbarDelegate, NSWindowDelegate, NSSplitViewDelegate> {
	XeeImageSource *source;
	XeeImage *currimage;

	CGFloat zoom;
	CGFloat touchrotation, touchrotateleftpoint, touchrotaterightpoint;
	NSInteger window_focus_x, window_focus_y;
	BOOL blocked, awake, autofullscreen, delaysheet;
	XeeDrawerMode drawer_mode;

	XeeMoveTool *movetool;
	XeeCropTool *croptool;

	NSDictionary *toolbaritems;
	NSArray *toolbaridentifiers;
	NSUndoManager *undo;	  // image edits, forgotten when the image changes
	NSUndoManager *fileundo; // file operations, kept while browsing
	id batchrenamepanel;	 // while its sheet is up

	BOOL infullscreen, statusbarhiddenbeforefullscreen, thumbnailsshownbeforefullscreen;
	XeeThumbnailStrip *thumbstrip;

	NSTimer *slideshowtimer;
	int slideshowcount;

	CGImageRef copiedcgimage;

	NSMutableArray *tasks;
	NSMutableArray *nibobjects; // top-level objects of nibs this controller loaded, and of its own window nib

	IBOutlet NSWindow *window;
	IBOutlet XeeView *imageview;
	IBOutlet XeeStatusBar *statusbar;
	IBOutlet NSView *sidebarview; // the destination list, shown beside the image
	NSSplitView *splitview;
	CGFloat sidebarwidth;
	IBOutlet NSSegmentedControl *drawerseg;
	IBOutlet XeeDestinationView *destinationtable;
	IBOutlet NSButton *closebutton;
	IBOutlet XeeCollisionPanel *collisionpanel;
	IBOutlet XeeRenamePanel *renamepanel;
	IBOutlet XeePasswordPanel *passwordpanel;
	IBOutlet NSTextField *delayfield;
	IBOutlet NSPanel *delaypanel;
}

- (id)init;

- (void)windowWillClose:(NSNotification *)notification;
- (void)windowDidBecomeMain:(NSNotification *)notification;
- (void)windowDidResignMain:(NSNotification *)notification;
- (void)windowDidMove:(NSNotification *)notification;
- (void)windowDidResize:(NSNotification *)notification;
- (void)windowWillMiniaturize:(NSNotification *)notification;
- (void)windowDidMiniaturize:(NSNotification *)notification;
- (NSUndoManager *)windowWillReturnUndoManager:(NSNotification *)notification;
- (void)setStatusBarHiddenNotification:(NSNotification *)notification;
- (void)refreshImageNotification:(NSNotification *)notification;

- (void)scrollWheel:(NSEvent *)event;
- (void)beginGestureWithEvent:(NSEvent *)event;
- (void)endGestureWithEvent:(NSEvent *)event;
- (void)magnifyWithEvent:(NSEvent *)event;
- (void)rotateWithEvent:(NSEvent *)event;
- (void)swipeWithEvent:(NSEvent *)event;

- (void)xeeImageSource:(XeeImageSource *)msgsource
		imageDidChange:(XeeImage *)image;
- (void)xeeImageSource:(XeeImageSource *)source imageListDidChange:(NSInteger)num;
- (void)xeeView:(XeeView *)view imageDidChange:(XeeImage *)image;
- (void)xeeView:(XeeView *)view imageSizeDidChange:(XeeImage *)image;
- (void)xeeView:(XeeView *)view imagePropertiesDidChange:(XeeImage *)image;

- (NSWindow *)window;
// Takes ownership of the top-level objects of the nib that created this controller,
// including the controller itself; -dismantle lets them go when the window closes.
- (void)adoptNibObjects:(NSArray *)objects;
- (XeeImageSource *)imageSource;
- (XeeImage *)image;
- (BOOL)isSidebarOpen;
- (void)openSidebar;
- (IBAction)closeSidebar:(id)sender;

- (BOOL)isThumbnailStripShown;
- (void)setThumbnailStripShown:(BOOL)shown;
- (IBAction)toggleThumbnails:(id)sender;
- (XeeFSRef *)currentRef;
- (NSString *)currentFilename;
- (NSArray *)currentProperties;
- (BOOL)isFullscreen;
- (CGFloat)zoom;

- (void)setImageSource:(XeeImageSource *)newsource;
- (void)setImage:(XeeImage *)image;
- (void)setZoom:(CGFloat)newzoom;
- (void)setFrame:(NSInteger)frame;

@property (nonatomic) CGFloat zoom;
@property (readonly, getter=isFullscreen) BOOL fullscreen;
@property (nonatomic, strong) XeeImage *image;

- (void)updateWindowPosition;
- (void)setImageSize:(NSSize)size;
- (void)setImageSize:(NSSize)size resetFocus:(BOOL)reset;
- (void)setStandardImageSize;
- (void)setResizeBlock:(BOOL)block;
- (void)setResizeBlockFromSender:(id)sender;
- (BOOL)isResizeBlocked;
@property (nonatomic, getter=isResizeBlocked, setter=setResizeBlock:)
	BOOL resizeBlocked;
- (NSSize)maxViewSize;
- (NSSize)minViewSize;
- (NSRect)availableScreenSpace;

- (void)displayErrorMessage:(NSString *)title text:(NSString *)text;
- (void)displayPossibleError:(NSError *)error;
- (void)displayAlert:(NSAlert *)alert;

- (void)detachBackgroundTaskWithMessage:(NSString *)message
							   selector:(SEL)selector
								 target:(id)target
								 object:(id)object;
- (void)detachBackgroundTask:(NSDictionary *)task;

- (NSToolbarItem *)toolbar:(NSToolbar *)toolbar
		itemForItemIdentifier:(NSString *)identifier
	willBeInsertedIntoToolbar:(BOOL)flag;
- (NSArray *)toolbarAllowedItemIdentifiers:(NSToolbar *)toolbar;
- (void)setupToolbarItems;
- (NSArray *)makeToolbarItems;

- (BOOL)validateMenuItem:(NSMenuItem *)item;
- (BOOL)validateAction:(SEL)action;

- (void)updateStatusBar;
- (void)setStatusBarHidden:(BOOL)hidden;
- (BOOL)isStatusBarHidden;
@property (getter=isStatusBarHidden) BOOL statusBarHidden;
- (IBAction)toggleStatusBar:(id)sender;

- (void)setDrawerEnableState;

- (IBAction)fullScreen:(id)sender;
- (void)autoFullScreen;

- (IBAction)confirm:(id)sender;
- (IBAction)cancel:(id)sender;

@end

