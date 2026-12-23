#import <XCTest/XCTest.h>

#import "XeeApplicationName.h"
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

@end
