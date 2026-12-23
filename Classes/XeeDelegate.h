#import <Cocoa/Cocoa.h>
#import "XeeFSRef.h"

extern NSString *XeeRefreshImageNotification;
@class XeeController, XeeKeyboardShortcuts, XeePropertiesController, CSAction;

@class XeeUpdater;

@interface XeeDelegate : NSObject <NSApplicationDelegate> {
	XeeUpdater *updater; // nil unless this build is configured for updates
	NSMutableArray *nibobjects; // top-level objects of the Preferences and Properties nibs

	NSNib *browsernib;
	BOOL filesopened;

	NSString *openediconset;

	CSAction *actions[20];

	NSMutableDictionary *controllers;

	IBOutlet NSMenu *openmenu;
	IBOutlet NSMenu *editmenu;
	IBOutlet NSMenu *viewmenu;
	IBOutlet NSMenu *sortmenu;
	IBOutlet NSMenu *slideshowmenu;
	IBOutlet NSMenu *antialiasmenu;
	IBOutlet NSMenuItem *copyitem;
	IBOutlet NSMenuItem *pasteitem;
	IBOutlet NSMenuItem *cropitem;
	IBOutlet NSMenuItem *statusitem;
	IBOutlet NSMenuItem *runslidesitem;
	IBOutlet NSMenuItem *otherdelayitem;

	IBOutlet NSWindow *prefswindow;
	IBOutlet NSTabView *prefstabs;
	IBOutlet NSTabViewItem *formattab;

	IBOutlet NSColorWell *imagewell;
	IBOutlet NSColorWell *windowwell;
	IBOutlet NSColorWell *fullscreenwell;

	IBOutlet NSWindow *iconwindow;
	IBOutlet NSTextField *iconfield;

	IBOutlet XeeController *windowcontroller;

	IBOutlet XeePropertiesController *properties;
}

- (void)awakeFromNib;

- (void)applicationDidFinishLaunching:(NSNotification *)notification;

- (BOOL)application:(NSApplication *)app openFile:(NSString *)filename;
- (IBAction)openDocument:(id)sender;

- (void)menuNeedsUpdate:(NSMenu *)menu;
- (BOOL)menuHasKeyEquivalent:(NSMenu *)menu
					forEvent:(NSEvent *)event
					  target:(id *)target
					  action:(SEL *)action;

- (void)buildOpenMenu:(NSMenu *)menu;
- (void)addApplicationsToOpenMenu:(NSMenu *)menu forFile:(NSString *)filename;
- (void)updateDefaultEditorItem;
- (NSString *)defaultEditor;
+ (NSArray<NSURL *> *)applicationsForOpeningFile:(NSString *)filename;
+ (NSString *)displayNameOfApplication:(NSString *)app;
- (void)setDefaultEditor:(NSString *)app;
- (IBAction)setDefaultEditorFromMenu:(id)sender;

- (void)updateEditMenu:(NSMenu *)menu;
- (void)updateViewMenu:(NSMenu *)menu;
- (void)updateSortMenu:(NSMenu *)menu;
- (void)updateSlideshowMenu:(NSMenu *)menu;

- (BOOL)validateMenuItem:(NSMenuItem *)item;

- (IBAction)preferences:(id)sender;
- (IBAction)paste:(id)sender;
- (IBAction)getInfo:(id)sender;
- (IBAction)keyboardShortcuts:(id)sender;
- (IBAction)openBugReport:(id)sender;
- (IBAction)openHomePage:(id)sender;

- (IBAction)installIconSet:(id)sender;
- (void)windowWillClose:(NSNotification *)notification;

- (IBAction)setAntialiasing:(id)sender;
- (IBAction)setUpscaling:(id)sender;

- (IBAction)alwaysFullscreenStub:(id)sender;
- (IBAction)loopImagesStub:(id)sender;
- (IBAction)randomOrderStub:(id)sender;
- (IBAction)rememberZoomStub:(id)sender;
- (IBAction)rememberFocusStub:(id)sender;

- (XeeController *)controllerForDirectory:(XeeFSRef *)directory;
- (void)controllerWillExit:(XeeController *)controller;

- (BOOL)xeeFocus;
- (XeeController *)focusedController;
- (NSArray<NSString *> *)iconNames;
- (XeePropertiesController *)propertiesController;
- (CSAction *__strong *)copyAndMoveActions NS_RETURNS_INNER_POINTER;

@end

@interface XeeApplication : NSApplication {
}

- (void)sendEvent:(NSEvent *)event;

@end

extern XeeDelegate *maindelegate;
