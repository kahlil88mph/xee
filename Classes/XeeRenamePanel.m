#import "XeeRenamePanel.h"
#import "XeeImage.h"
#import "XeeControllerFileActions.h"
#import "XeeStringAdditions.h"

@implementation XeeRenamePanel

- (void)run:(NSWindow *)window filename:(NSString *)filename
		  delegate:(id)delegate
	didEndSelector:(SEL)selector
{
	enddelegate = delegate;
	endselector = selector;

	[namefield setStringValue:filename];

	if (window) {
		sheet = YES;
		[window beginSheet:self completionHandler:nil];
	} else {
		sheet = NO;
		[self makeKeyAndOrderFront:nil];
	}

	[self makeFirstResponder:namefield];
	[[namefield currentEditor] setSelectedRange:NSMakeRange(0, [[filename stringByDeletingPathExtension] length])];
}

- (void)cancelClick:(id)sender
{
	[self endWithReturnCode:0 filename:nil];
}

- (void)renameClick:(id)sender
{
	[self endWithReturnCode:1 filename:[namefield stringValue]];
}

- (void)endWithReturnCode:(int)res filename:(NSString *)newname
{
	if (sheet)
		[[self sheetParent] endSheet:self];
	[self orderOut:nil];

	// -(void)renamePanelEnd:(XeeRenamePanel *)panel returnCode:(int)res filename:(NSString *)newname
	void (*end)(id, SEL, id, int, NSString *) = (void (*)(id, SEL, id, int, NSString *))[enddelegate methodForSelector:endselector];
	end(enddelegate, endselector, self, res, newname);
}

@end
