#import <Cocoa/Cocoa.h>
#import "XeePrefKeys.h"
#import "XeeTypes.h"

extern BOOL finderlaunch;

int main(int argc, char *argv[])
{
	@autoreleasepool {
		[[NSUserDefaults standardUserDefaults]
			registerDefaults:[NSDictionary dictionaryWithObjectsAndKeys:
											   @1, XeeWindowOpeningKey,
											   @1, XeeWindowResizingKey,
											   @YES, XeeJpegYUVKey,
											   @1, XeeShrinkToFitKey,
											   @0, XeeEnlargeToFitKey,
											   @0, XeeUseMipMappingKey,
											   @NO, XeeILBMUseTransparentColorKey,
											   @NO, XeeILBMUseMaskKey,
											   @YES, XeePNGStrip16BitKey,
											   @NO, XeeForce2DKey,
											   @2, XeeAntialiasQualityKey,
											   @YES, XeeUseOrientationKey, // as cameras and phones intend; 2.x defaulted to off
											   @NO, XeeRememberZoomKey,
											   @NO, XeeRememberFocusKey,
											   @1, XeeSavedZoomKey,
											   @1, XeeScrollWheelFunctionKey,
											   @NO, XeeWrapImageBrowsingKey,
											   @NO, XeeAutoFullscreenKey,
											   @NO, XeeRandomizeSlideshowKey,
											   @5, XeeSlideshowDelayKey,
											   @0, XeeSlideshowCustomDelayKey,
											   @0, XeeDefaultSortingOrderKey,
											   @YES, XeeOpenFilePanelOnLaunchKey,
											   @NO, XeeUpsampleImageKey,
											   @NO, XeeQuitOnCloseKey,
											   [NSKeyedArchiver archivedDataWithRootObject:[NSColor whiteColor]], XeeDefaultImageBackgroundKey,
											   [NSKeyedArchiver archivedDataWithRootObject:[NSColor grayColor]], XeeWindowBackgroundKey,
											   [NSKeyedArchiver archivedDataWithRootObject:[NSColor grayColor]], XeeFullScreenBackgroundKey,
											   nil]];

		XeeMigrateColorDefaults(@[ XeeDefaultImageBackgroundKey, XeeWindowBackgroundKey, XeeFullScreenBackgroundKey ]);

		// Include the system sound prefs on Leopard
		if (floor(NSAppKitVersionNumber) > 824)
			[[NSUserDefaults standardUserDefaults] addSuiteNamed:@"com.apple.systemsound"];
	}

	finderlaunch = argc != 1;

	return NSApplicationMain(argc, (const char **)argv);
}
