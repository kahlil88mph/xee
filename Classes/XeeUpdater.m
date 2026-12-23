#import "XeeUpdater.h"

#import <Sparkle/Sparkle.h>

@implementation XeeUpdater {
	SPUStandardUpdaterController *controller;
}

+ (BOOL)isConfiguredInInfo:(NSDictionary *)info
{
	NSString *feed = [info objectForKey:@"SUFeedURL"], *key = [info objectForKey:@"SUPublicEDKey"];
	return [feed isKindOfClass:[NSString class]] && [[[NSURL URLWithString:feed] host] length] &&
		   [key isKindOfClass:[NSString class]] && [key length];
}

+ (instancetype)updaterWithApplicationMenu:(NSMenu *)menu
{
	if (![self isConfiguredInInfo:[[NSBundle mainBundle] infoDictionary]])
		return nil;

	XeeUpdater *updater = [[self alloc] init];
	updater->controller = [[SPUStandardUpdaterController alloc] initWithStartingUpdater:YES updaterDelegate:nil userDriverDelegate:nil];

	NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Check for Updates…", @"Application menu item")
												  action:@selector(checkForUpdates:)
										   keyEquivalent:@""];
	[item setTarget:updater->controller];
	[menu insertItem:item atIndex:MIN(1, [menu numberOfItems])];
	return updater;
}

@end
