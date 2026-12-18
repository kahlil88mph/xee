#import <Cocoa/Cocoa.h>

@class XeeController;

@interface XeeRenamePanel : NSWindow {
	__weak id enddelegate;
	SEL endselector;
	BOOL sheet;

	IBOutlet __weak XeeController *controller; // owns this panel
	IBOutlet NSTextField *namefield;
}

- (void)run:(NSWindow *)window
		  filename:(NSString *)filename
		  delegate:(id)delegate
	didEndSelector:(SEL)selector;

- (IBAction)cancelClick:(id)sender;
- (IBAction)renameClick:(id)sender;
- (void)endWithReturnCode:(int)res filename:(NSString *)newname;

@end
