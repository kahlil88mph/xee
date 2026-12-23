#import <XCTest/XCTest.h>

#import "CSKeyboardShortcuts.h"
#import "XeeApplicationName.h"
#import "XeeStatusBar.h"
#import "XeeUpdater.h"

@interface XeeDistributionTests : XCTestCase
@end

@implementation XeeDistributionTests

static NSMenuItem *DistributionItem(NSMenu *menu, SEL action)
{
	for (NSMenuItem *item in [menu itemArray]) {
		if ([item action] == action)
			return item;
		NSMenuItem *found = [item submenu] ? DistributionItem([item submenu], action) : nil;
		if (found)
			return found;
	}
	return nil;
}

- (void)testUpdaterNeedsAFeedAndAKey
{
	NSString *feed = @"https://example.com/appcast.xml";
	XCTAssertFalse([XeeUpdater isConfiguredInInfo:@{}]);
	XCTAssertFalse([XeeUpdater isConfiguredInInfo:(@{ @"SUFeedURL" : @"", @"SUPublicEDKey" : @"" })]);
	XCTAssertFalse([XeeUpdater isConfiguredInInfo:(@{ @"SUFeedURL" : feed, @"SUPublicEDKey" : @"" })]);
	XCTAssertFalse([XeeUpdater isConfiguredInInfo:(@{ @"SUFeedURL" : @"https:", @"SUPublicEDKey" : @"key" })], @"an address cut off by // in the xcconfig");
	XCTAssertTrue([XeeUpdater isConfiguredInInfo:(@{ @"SUFeedURL" : feed, @"SUPublicEDKey" : @"key" })]);
}

- (void)testMenuShowsUpdatesOnlyWhenConfigured
{
	BOOL configured = [XeeUpdater isConfiguredInInfo:[[NSBundle mainBundle] infoDictionary]];
	XCTAssertEqual(DistributionItem([NSApp mainMenu], NSSelectorFromString(@"checkForUpdates:")) != nil, configured);
}

- (void)testHelpMenuHasNoDeadLinks
{
	NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
	NSDictionary *keys = @{ @"openBugReport:" : @"XeeBugReportURL", @"openHomePage:" : @"XeeHomePageURL" };
	for (NSString *action in keys) {
		NSMenuItem *item = DistributionItem([NSApp mainMenu], NSSelectorFromString(action));
		XCTAssertNotNil(item, @"%@", action);
		BOOL unset = [[info objectForKey:[keys objectForKey:action]] length] == 0;
		XCTAssertEqual([item isHidden], unset, @"%@", action);
	}
	XCTAssertNotNil(DistributionItem([NSApp mainMenu], NSSelectorFromString(@"showAcknowledgements:")));
}

- (void)testAcknowledgementsCoverTheLibraries
{
	NSURL *url = [[NSBundle mainBundle] URLForResource:@"Acknowledgements" withExtension:@"txt"];
	NSString *text = [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:NULL];
	NSArray *libraries = @[ @"XADMaster", @"UniversalDetector", @"WavPack", @"libjpeg", @"libpng", @"libungif", @"exiftags", @"libwebp", @"libavif", @"dav1d", @"Sparkle", @"KFTypeSelectTableView" ];
	for (NSString *library in libraries)
	{
		NSString *heading = [@"\n" stringByAppendingString:library];
		XCTAssertTrue([text containsString:heading], @"%@", library);
	}
	XCTAssertTrue([text containsString:@"based in part on the work of the\nIndependent JPEG Group"], @"libjpeg asks for this sentence");
	XCTAssertTrue([text containsString:@"GNU LESSER GENERAL PUBLIC LICENSE"]);
}

// Finder looks for these as files, not in the asset catalog.
- (void)testEveryDeclaredIconExists
{
	NSBundle *bundle = [NSBundle mainBundle];
	NSMutableSet *names = [NSMutableSet set];
	for (NSString *list in @[ @"CFBundleDocumentTypes", @"UTExportedTypeDeclarations", @"UTImportedTypeDeclarations" ])
		for (NSDictionary *type in [bundle objectForInfoDictionaryKey:list])
			for (NSString *key in @[ @"CFBundleTypeIconFile", @"UTTypeIconFile" ])
				if ([[type objectForKey:key] length])
					[names addObject:[[type objectForKey:key] stringByDeletingPathExtension]];
	XCTAssertGreaterThan([names count], 20u);
	for (NSString *name in names) {
		NSImage *icon = [[[NSImage alloc] initWithContentsOfURL:[bundle URLForResource:name withExtension:@"icns"]] autorelease];
		NSInteger largest = 0;
		for (NSImageRep *rep in [icon representations])
			largest = MAX(largest, [rep pixelsWide]);
		// Xcode keeps the app icon's larger sizes in the asset catalog only.
		XCTAssertGreaterThanOrEqual(largest, [name isEqual:@"Xee"] ? 256 : 512, @"%@", name);
	}
	XCTAssertEqualObjects([bundle objectForInfoDictionaryKey:@"CFBundleIconName"], @"Xee", @"how macOS finds the catalog's icon");
}

- (void)testRenaming
{
	for (CSAction *action in [[CSKeyboardShortcuts defaultShortcuts] actions])
		XCTAssertFalse(![XeeApplicationName() isEqual:@"Xee"] && [[action title] containsString:@"Xee"], @"%@", [action title]);

	NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"Xee"] autorelease];
	[menu addItemWithTitle:@"About Xee" action:NULL keyEquivalent:@""];
	[[menu addItemWithTitle:@"More" action:NULL keyEquivalent:@""] setSubmenu:[[[NSMenu alloc] initWithTitle:@"Sub"] autorelease]];
	[[[menu itemAtIndex:1] submenu] addItemWithTitle:@"Xeeを終了" action:NULL keyEquivalent:@""];
	XeeApplyNameToMenu(menu, @"Glance");
	XCTAssertEqualObjects([[menu itemAtIndex:0] title], @"About Glance");
	XCTAssertEqualObjects([[[[menu itemAtIndex:1] submenu] itemAtIndex:0] title], @"Glanceを終了");

	NSWindow *window = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 200) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES] autorelease];
	[window setReleasedWhenClosed:NO];
	[window setTitle:@"Xee Preferences"];
	NSTabView *tabs = [[[NSTabView alloc] initWithFrame:NSMakeRect(0, 0, 200, 200)] autorelease];
	NSTextField *label = nil;
	for (int i = 0; i < 2; i++) { // the second tab isn't in front
		NSTabViewItem *tab = [[[NSTabViewItem alloc] initWithIdentifier:nil] autorelease];
		label = [NSTextField labelWithString:@"Use Xee to open images"];
		[[tab view] addSubview:label];
		[tabs addTabViewItem:tab];
	}
	[[window contentView] addSubview:tabs];
	XeeApplyNameToWindow(window, @"Glance");
	XCTAssertEqualObjects([window title], @"Glance Preferences");
	XCTAssertEqualObjects([label stringValue], @"Use Glance to open images");
}

// Average brightness of the solid pixels of an image drawn in an appearance.
static CGFloat DistributionBrightness(NSAppearanceName name, NSSize size, void (^draw)(void))
{
	NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL pixelsWide:size.width pixelsHigh:size.height bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO colorSpaceName:NSCalibratedRGBColorSpace bytesPerRow:0 bitsPerPixel:0] autorelease];
	NSAppearance *saved = [NSAppearance currentAppearance];
	[NSGraphicsContext saveGraphicsState];
	[NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
	[NSAppearance setCurrentAppearance:[NSAppearance appearanceNamed:name]];
	draw();
	[NSAppearance setCurrentAppearance:saved];
	[NSGraphicsContext restoreGraphicsState];
	CGFloat sum = 0;
	int count = 0;
	for (int y = 0; y < size.height; y++)
		for (int x = 0; x < size.width; x++) {
			NSColor *color = [rep colorAtX:x y:y];
			if ([color alphaComponent] > 0.7) {
				sum += [[color colorUsingColorSpaceName:NSCalibratedRGBColorSpace] brightnessComponent];
				count++;
			}
		}
	XCTAssertGreaterThan(count, 5);
	return count ? sum / count : 0;
}

- (void)testIconsAndTextFollowDarkMode
{
	if (@available(macOS 10.14, *)) {
		for (NSString *name in @[ @"tool/next", @"tool/zoomfit", @"tool/crop", @"size", @"zoom", @"filesize", @"frames" ])
			XCTAssertTrue([[NSImage imageNamed:name] isTemplate], @"%@", name);

		NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 20)] autorelease];
		for (NSString *icon in @[ @"", @"size", @"zoom" ]) {
			NSCell *cell = [XeeStatusCell statusWithImageNamed:icon title:[icon length] ? @"" : @"MMMM"];
			void (^draw)(void) = ^{ [cell drawWithFrame:NSMakeRect(0, 0, 100, 20) inView:view]; };
			XCTAssertLessThan(DistributionBrightness(NSAppearanceNameAqua, NSMakeSize(100, 20), draw), 0.3, @"%@", icon);
			XCTAssertGreaterThan(DistributionBrightness(NSAppearanceNameDarkAqua, NSMakeSize(100, 20), draw), 0.7, @"%@", icon);
		}

		// The same through the Preferences table's action.
		CSAction *action = [CSAction actionWithTitle:@"Test" identifier:@"test" selector:NULL defaultShortcut:[CSKeyStroke keyForCharacter:@"a" modifiers:0]];
		NSImage *row = [action shortcutsImage];
		void (^drawrow)(void) = ^{ [row drawInRect:NSMakeRect(0, 0, [row size].width, [row size].height)]; };
		XCTAssertGreaterThan(DistributionBrightness(NSAppearanceNameAqua, [row size], drawrow), 0.7);
		XCTAssertLessThan(DistributionBrightness(NSAppearanceNameDarkAqua, [row size], drawrow), 0.55);

		// One image, drawn in one mode and then the other.
		NSImage *key = [[CSKeyStroke keyForCharacter:@"a" modifiers:0] image];
		void (^draw)(void) = ^{ [key drawInRect:NSMakeRect(0, 0, [key size].width, [key size].height)]; };
		XCTAssertGreaterThan(DistributionBrightness(NSAppearanceNameAqua, [key size], draw), 0.7);
		XCTAssertLessThan(DistributionBrightness(NSAppearanceNameDarkAqua, [key size], draw), 0.55);
	}
}

@end
