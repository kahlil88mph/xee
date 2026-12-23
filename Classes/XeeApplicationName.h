#import <Cocoa/Cocoa.h>

// The app's name as set in Config/App.xcconfig.
NSString *XeeApplicationName(void);

// The nibs and their translations say "Xee". These put the app's real name in its place, so
// renaming the app takes one setting. They do nothing while the app is called Xee.
NSString *XeeStringWithName(NSString *string, NSString *name);
void XeeApplyNameToMenu(NSMenu *menu, NSString *name);
void XeeApplyNameToWindow(NSWindow *window, NSString *name);
