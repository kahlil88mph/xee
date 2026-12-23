#import "XeeApplicationName.h"

static NSString *const XeeNibName = @"Xee";

NSString *XeeApplicationName(void)
{
	return [[NSBundle mainBundle] objectForInfoDictionaryKey:(NSString *)kCFBundleNameKey] ?: XeeNibName;
}

NSString *XeeStringWithName(NSString *string, NSString *name)
{
	return [string stringByReplacingOccurrencesOfString:XeeNibName withString:name];
}

void XeeApplyNameToMenu(NSMenu *menu, NSString *name)
{
	if ([name isEqual:XeeNibName])
		return;
	[menu setTitle:XeeStringWithName([menu title], name)];
	for (NSMenuItem *item in [menu itemArray]) {
		[item setTitle:XeeStringWithName([item title], name)];
		if ([item submenu])
			XeeApplyNameToMenu([item submenu], name);
	}
}

static void XeeApplyNameToView(NSView *view, NSString *name)
{
	if ([view isKindOfClass:[NSTextField class]] && ![(NSTextField *)view isEditable])
		[(NSTextField *)view setStringValue:XeeStringWithName([(NSTextField *)view stringValue], name)];
	else if ([view isKindOfClass:[NSTabView class]]) // only the front tab's view is a subview
		for (NSTabViewItem *item in [(NSTabView *)view tabViewItems])
			XeeApplyNameToView([item view], name);
	for (NSView *subview in [view subviews])
		XeeApplyNameToView(subview, name);
}

void XeeApplyNameToWindow(NSWindow *window, NSString *name)
{
	if ([name isEqual:XeeNibName])
		return;
	[window setTitle:XeeStringWithName([window title], name)];
	XeeApplyNameToView([window contentView], name);
}
