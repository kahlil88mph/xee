#import <Cocoa/Cocoa.h>

@class XeeController;

@interface XeePasswordPanel : NSWindow {
	BOOL sheet;
	IBOutlet __weak XeeController *controller; // owns this panel
	IBOutlet NSSecureTextField *passwordfield;
}

- (NSString *)runModalForPasswordWindow:(NSWindow *)window;

- (IBAction)cancelClick:(id)sender;
- (IBAction)openClick:(id)sender;

@end
