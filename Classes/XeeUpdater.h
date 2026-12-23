#import <Cocoa/Cocoa.h>

// Automatic updates through Sparkle, for builds that have an update feed and a public key
// (see Config/App.xcconfig). Without both, nothing is started and no menu item appears.
@interface XeeUpdater : NSObject

+ (BOOL)isConfiguredInInfo:(NSDictionary *)info;

// Starts the updater and adds "Check for Updates…" below the About item. Returns nil if
// this build isn't configured for updates. Keep the result for as long as the app runs.
+ (instancetype)updaterWithApplicationMenu:(NSMenu *)menu;

@end
