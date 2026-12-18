#import "XeeDestinationList.h"
#import "XeeController.h"
#import "XeeDelegate.h"
#import "XeeGraphicsStuff.h"
#import "CSKeyboardShortcuts.h"
#import "XeeControllerFileActions.h"

NSString *const XeeDestinationUpdateNotification = @"XeeDestinationUpdate";

void XeePlayPoof(NSWindow *somewindow);

// Pasteboard type for a destination dragged within or between destination lists.
static NSPasteboardType const XeeDestinationPathType = @"cx.c3.xee.destination-path";

// The folders among the file URLs on a pasteboard, as paths; nil if anything else is there.
static NSArray<NSString *> *XeeDroppedFolders(NSPasteboard *pboard)
{
	NSArray<NSURL *> *urls = [pboard readObjectsForClasses:@[ [NSURL class] ]
												   options:@{NSPasteboardURLReadingFileURLsOnlyKey : @YES}];
	if (![urls count]) {
		return nil;
	}

	NSMutableArray<NSString *> *folders = [NSMutableArray arrayWithCapacity:[urls count]];
	for (NSURL *url in urls) {
		NSURL *resolved = [NSURL URLByResolvingAliasFileAtURL:url options:NSURLBookmarkResolutionWithoutUI error:NULL];
		NSNumber *isfolder = nil;
		if (![(resolved ?: url) getResourceValue:&isfolder forKey:NSURLIsDirectoryKey error:NULL] || ![isfolder boolValue]) {
			return nil;
		}
		[folders addObject:[url path]];
	}
	return folders;
}

@implementation XeeDestinationView

- (void)awakeFromNib
{
	destinations = [XeeDestinationView defaultArray];
	droprow = dropnum = 0;
	movemode = NO;
	surpressshortcut = NO;

	[self setDataSource:self];
	[self setDelegate:self];
	[self registerForDraggedTypes:@[ XeeDestinationPathType, NSPasteboardTypeFileURL ]];

	[self setDoubleAction:@selector(destinationListClick:)];

	[self setMatchAlgorithm:KFSubstringMatchAlgorithm];
	[self setSearchColumnIdentifiers:[NSSet setWithObject:@"filename"]];

	[[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(updateData:) name:XeeDestinationUpdateNotification object:nil];

	NSMenu *menu = [self menu];
	if (menu && [menu indexOfItemWithTarget:self andAction:@selector(addFolders:)] < 0) {
		[menu addItem:[NSMenuItem separatorItem]];
		NSMenuItem *add = [[NSMenuItem alloc] initWithTitle:NSLocalizedString(@"Add Folders...", @"Destination list menu item that adds folders to the list")
													 action:@selector(addFolders:)
											  keyEquivalent:@""];
		[add setTarget:self];
		[menu addItem:add];
	}

	[XeeDestinationView followMovedDestinations];
}

// Dims destinations whose folder is gone (deleted, or on a disk that isn't there).
- (void)tableView:(NSTableView *)table willDisplayCell:(id)cell forTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	if (![[column identifier] isEqual:@"filename"] || ![cell respondsToSelector:@selector(setTextColor:)])
		return;
	if (!normaltextcolor)
		normaltextcolor = [cell textColor];
	NSString *path = [self pathForRow:row];
	BOOL missing = path && ![[NSFileManager defaultManager] fileExistsAtPath:path];
	[cell setTextColor:missing ? [NSColor disabledControlTextColor] : normaltextcolor];
}

- (id)tableView:(NSTableView *)table objectValueForTableColumn:(NSTableColumn *)column row:(NSInteger)row
{
	NSString *ident = [column identifier];

	if (row == 0) {
		if ([ident isEqual:@"filename"]) {
			return NSLocalizedString(@"Choose a folder...", @"Destination list entry for picking a new folder");
		} else {
			return nil;
		}
	} else {
		if ([ident isEqual:@"shortcut"]) {
			return [self shortcutForRow:row];
		} else {
			NSInteger index = [self indexForRow:row];
			if (index < 0) {
				return nil;
			}
			NSMutableDictionary *dict = [destinations objectAtIndex:index];
			return [dict objectForKey:ident];
		}
	}
}

- (NSInteger)numberOfRowsInTableView:(NSTableView *)table
{
	return [destinations count] + 1 + dropnum;
}

- (void)drawRow:(NSInteger)row clipRect:(NSRect)clipRect
{
	NSInteger index = [self indexForRow:row];

	if (index >= 0 && ![self isRowSelected:row]) {
		NSColor *col = [[destinations objectAtIndex:index] objectForKey:@"color"];

		if (col) {
			[col set];
			XeeDrawRoundedBar([self rectOfRow:row]);
		}
	}

	if (row >= droprow && row < droprow + dropnum) {
		// Dark on a light list, light on a dark one.
		[[[NSColor controlTextColor] colorWithAlphaComponent:0.2] set];
		XeeDrawRoundedBar([self rectOfRow:row]);
	}

	[super drawRow:row clipRect:clipRect];
}

- (NSRect)frameOfCellAtColumn:(NSInteger)column row:(NSInteger)row
{
	NSRect rect = [self rectOfRow:row];
	rect.size.height -= 1;

	if (column == 0) {
		rect.origin.x += 2;
		rect.origin.y += 1;
		rect.size.width = rect.size.height = 16;
		return rect;
	} else if (column == 1) {
		rect.size.width -= 20;
		rect.origin.x += 20;

		NSString *shortcut = [self shortcutForRow:row];
		if (shortcut && !surpressshortcut) {
			NSFont *font = [[[self tableColumnWithIdentifier:@"shortcut"] dataCell] font];
			NSDictionary *attrs = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
			NSSize size = [shortcut sizeWithAttributes:attrs];
			rect.size.width -= size.width + 2;
		}

		if (rect.size.width < 0) {
			return NSZeroRect;
		} else {
			return rect;
		}
	} else if (column == 2) {
		NSString *shortcut = [self shortcutForRow:row];
		if (shortcut && !surpressshortcut) {
			NSFont *font = [[[self tableColumnWithIdentifier:@"shortcut"] dataCell] font];
			NSDictionary *attrs = [NSDictionary dictionaryWithObject:font forKey:NSFontAttributeName];
			NSSize size = [shortcut sizeWithAttributes:attrs];

			rect.origin.x += rect.size.width - size.width - 4;
			rect.origin.y += 2;
			rect.size.width = size.width + 4;
			rect.size.height -= 2;
			return rect;
		} else {
			return NSZeroRect;
		}
	}
	return NSZeroRect;
}

- (void)keyDown:(NSEvent *)event
{
	unichar c = [[event characters] characterAtIndex:0];

	if (c == 13 || c == 3) {
		[[NSApplication sharedApplication] sendAction:@selector(destinationListClick:) to:nil from:self];
	} else if ((c == NSDeleteCharacter || c == NSBackspaceCharacter || c == NSDeleteFunctionKey) && [self indexForRow:[self selectedRow]] >= 0) {
		[self removeFromList:self];
	} else {
		[super keyDown:event];
	}
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
	NSPoint clickpoint = [self convertPoint:[event locationInWindow] fromView:nil];
	[self selectRowIndexes:[NSIndexSet indexSetWithIndex:[self rowAtPoint:clickpoint]] byExtendingSelection:NO];

	return [super menuForEvent:event];
}

- (void)mouseDown:(NSEvent *)event
{
	NSPoint clickpoint = [self convertPoint:[event locationInWindow] fromView:nil];
	NSInteger row = [self rowAtPoint:clickpoint];
	NSInteger index = [self indexForRow:row];

	//	if(row>=0) [self selectRowIndexes:[NSIndexSet indexSetWithIndex:row] byExtendingSelection:NO];

	if (index >= 0) {
        NSEvent *newevent = [[self window] nextEventMatchingMask:(NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp)
													   untilDate:[NSDate distantFuture]
														  inMode:NSEventTrackingRunLoopMode
														 dequeue:NO];

		if (newevent && [newevent type] == NSEventTypeLeftMouseDragged) {
			NSMutableDictionary *dict = [destinations objectAtIndex:index];
			NSRect rowrect = [self rectOfRow:row];

			if ([self selectedRow] == row)
				[self deselectAll:self];

			// Picture the row as it is drawn now, without its shortcut.
			surpressshortcut = YES;
			NSBitmapImageRep *rep = [self bitmapImageRepForCachingDisplayInRect:rowrect];
			[self cacheDisplayInRect:rowrect toBitmapImageRep:rep];
			surpressshortcut = NO;
			NSImage *dragimage = [[NSImage alloc] initWithSize:rowrect.size];
			[dragimage addRepresentation:rep];

			NSPasteboardItem *item = [[NSPasteboardItem alloc] init];
			[item setString:[dict objectForKey:@"path"] forType:XeeDestinationPathType];
			NSDraggingItem *dragitem = [[NSDraggingItem alloc] initWithPasteboardWriter:item];
			[dragitem setDraggingFrame:rowrect contents:dragimage];

			// The destination leaves the list while it is dragged: dropping it back in
			// puts it where it lands, and dropping it anywhere else removes it.
			[destinations removeObjectAtIndex:index];
			droprow = row;
			dropnum = 1;
			[self reloadData];

			NSDraggingSession *session = [self beginDraggingSessionWithItems:@[ dragitem ] event:event source:self];
			[session setAnimatesToStartingPositionsOnCancelOrFail:NO];
			[[NSCursor arrowCursor] push];

			return;
		}
	}
	[super mouseDown:event];
}

- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context
{
	return NSDragOperationMove | NSDragOperationDelete;
}

- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)screenPoint operation:(NSDragOperation)operation
{
	[NSCursor pop];

	if (operation != NSDragOperationMove) {
		[self setDropRow:0 num:0];
		[self reloadData];
		XeePlayPoof([self window]);
	}

	[XeeDestinationView saveArray];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender
{
	NSPasteboard *pboard = [sender draggingPasteboard];
	NSInteger row = [self rowForDropPoint:[self convertPoint:[sender draggingLocation] fromView:nil]];

	if ([[pboard types] containsObject:NSPasteboardTypeFileURL]) {
		NSArray *folders = XeeDroppedFolders(pboard);
		if (!folders) {
			return NSDragOperationNone;
		}
		[self setDropRow:row num:[folders count]];
	} else {
		[self setDropRow:row num:1];
	}

	if ([[pboard types] containsObject:XeeDestinationPathType])
		[[NSCursor arrowCursor] set];

	return NSDragOperationMove;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender
{
	if (!dropnum) {
		return NSDragOperationNone;
	}

	[self setDropRow:[self rowForDropPoint:[self convertPoint:[sender draggingLocation] fromView:nil]]];
	[self reloadData];
	return NSDragOperationMove;
}

- (void)draggingExited:(id<NSDraggingInfo>)sender
{
	NSPasteboard *pboard = [sender draggingPasteboard];

	[self setDropRow:0 num:0];

	if ([[pboard types] containsObject:XeeDestinationPathType])
		[[NSCursor disappearingItemCursor] set];

	[self reloadData];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender
{
	if (!dropnum) {
		return NO;
	}

	NSInteger row = droprow;
	droprow = 0;
	dropnum = 0;

	NSPasteboard *pboard = [sender draggingPasteboard];
	NSInteger insindex = row - 1;

	NSArray *files;
	if ([[pboard types] containsObject:XeeDestinationPathType]) {
		files = @[ [pboard stringForType:XeeDestinationPathType] ];
	} else {
		files = XeeDroppedFolders(pboard);
	}
	if (![files count]) {
		[self reloadData];
		return NO;
	}

	for (NSString *file in files) {
		NSInteger remindex = [XeeDestinationView findDestination:file];
		if (remindex != NSNotFound) {
			[destinations removeObjectAtIndex:remindex];
			if (remindex < insindex) {
				insindex--;
			}
		}
	}

	[XeeDestinationView addDestinations:files index:insindex];
	[XeeDestinationView saveArray];
	[XeeDestinationView updateTables];

	return YES;
}

- (NSInteger)rowForDropPoint:(NSPoint)point
{
	NSInteger row = [self rowAtPoint:point];

	if (row == 0) {
		return 1;
	} else if (row < 0 || row > [destinations count]) {
		return [destinations count] + 1;
	} else {
		return row;
	}
}

- (void)setDropRow:(NSInteger)row num:(NSInteger)num
{
	NSInteger sel = [self selectedRow];

	if (sel >= 0) {
		if (sel >= droprow + dropnum) {
			sel -= dropnum;
		}
		if (sel >= row) {
			sel += num;
		}
	}

	droprow = row;
	dropnum = num;

	if (sel >= 0) {
		[self selectRowIndexes:[NSIndexSet indexSetWithIndex:sel] byExtendingSelection:NO];
	}
}

- (void)setDropRow:(NSInteger)row
{
	[self setDropRow:row num:dropnum];
}

- (void)updateData:(id)notification
{
	[self reloadData];
}

- (void)viewDidMoveToWindow
{
	[super viewDidMoveToWindow];
	// Opening the sidebar: catch up on folders renamed while it was closed.
	if ([self window])
		[XeeDestinationView followMovedDestinations];
}

- (IBAction)switchMode:(id)sender
{
	if ([sender selectedSegment] == 1) {
		movemode = YES;
	} else {
		movemode = NO;
	}
	[self reloadData];
}

- (IBAction)openInXee:(id)sender
{
	NSInteger index = [self indexForRow:[self selectedRow]];
	if (index < 0) {
		return;
	}

	NSString *filename = [[destinations objectAtIndex:index] objectForKey:@"path"];
	[[NSApp delegate] application:NSApp openFile:filename];
}

- (IBAction)openInFinder:(id)sender
{
	NSInteger index = [self indexForRow:[self selectedRow]];
	if (index < 0) {
		return;
	}

	NSString *filename = [[destinations objectAtIndex:index] objectForKey:@"path"];
	[[NSWorkspace sharedWorkspace] openFile:filename];
}

- (IBAction)removeFromList:(id)sender
{
	NSInteger index = [self indexForRow:[self selectedRow]];
	if (index < 0) {
		return;
	}

	[destinations removeObjectAtIndex:index];
	[XeeDestinationView updateTables];
	[XeeDestinationView saveArray];
}

- (IBAction)addFolders:(id)sender
{
	NSOpenPanel *panel = [NSOpenPanel openPanel];
	[panel setCanChooseDirectories:YES];
	[panel setCanChooseFiles:NO];
	[panel setCanCreateDirectories:YES];
	[panel setAllowsMultipleSelection:YES];
	[panel setPrompt:NSLocalizedString(@"Add", @"Button that adds the chosen folders to the destination list")];
	NSInteger row = [self selectedRow];
	[panel beginSheetModalForWindow:[self window]
				  completionHandler:^(NSModalResponse result) {
					  if (result != NSModalResponseOK)
						  return;
					  NSMutableArray *paths = [NSMutableArray array];
					  for (NSURL *url in [panel URLs])
						  [paths addObject:[url path]];
					  [self addFolders:paths afterRow:row];
				  }];
}

- (void)addFolders:(NSArray<NSString *> *)paths afterRow:(NSInteger)row
{
	// After the chosen destination, or at the end; a folder already listed stays where it is.
	NSInteger index = [self indexForRow:row];
	index = index >= 0 ? index + 1 : [destinations count];
	NSMutableArray *added = [NSMutableArray array];
	for (NSString *path in paths)
		if ([XeeDestinationView findDestination:path] == NSNotFound && ![added containsObject:path])
			[added addObject:path];
	[XeeDestinationView addDestinations:added index:index];
	[XeeDestinationView updateTables];
	[XeeDestinationView saveArray];
}

- (void)menuNeedsUpdate:(NSMenu *)menu
{
	BOOL enabled = [self indexForRow:[self selectedRow]] >= 0;
	NSInteger count = [menu numberOfItems];

	for (NSInteger i = 0; i < count; i++) {
		NSMenuItem *item = [menu itemAtIndex:i];
		item.enabled = enabled || [item action] == @selector(addFolders:);
	}
}

- (NSInteger)indexForRow:(NSInteger)row
{
	if (row < 1) {
		return -1;
	}

	NSInteger index;
	if (row >= droprow + dropnum) {
		index = row - dropnum - 1;
	} else if (row >= droprow) {
		return -1;
	} else {
		index = row - 1;
	}

	if (index >= [destinations count]) {
		return -1;
	}
	return index;
}

- (NSString *)pathForRow:(NSInteger)row
{
	NSInteger index = [self indexForRow:row];
	if (index < 0) {
		return nil;
	}
	[XeeDestinationView followMovedDestinationAtIndex:index];
	return [[destinations objectAtIndex:index] objectForKey:@"path"];
}

- (NSString *)shortcutForRow:(NSInteger)row
{
	if (row == 0 || row > 10) {
		return nil;
	}
	if (row >= droprow && row < droprow + dropnum) {
		return nil;
	}
	if (row > [destinations count]) {
		return nil;
	}

	CSAction *__strong *actions = [maindelegate copyAndMoveActions];
	NSInteger index = movemode ? row + 9 : row - 1;
	NSArray *shortcuts = [actions[index] shortcuts];
	if ([shortcuts count]) {
		return [[shortcuts objectAtIndex:0] description];
	} else {
		return nil;
	}
}

+ (void)updateTables
{
	[[NSNotificationCenter defaultCenter] postNotification:[NSNotification notificationWithName:XeeDestinationUpdateNotification object:nil]];
}

+ (void)suggestInsertion:(NSString *)directory
{
	if ([self findDestination:directory] == NSNotFound) {
		[self addDestinations:@[ directory ] index:[[self defaultArray] count]];
	}

	[self updateTables];
	[self saveArray];
}

+ (void)addDestinations:(NSArray<NSString *> *)directories index:(NSInteger)index
{
	NSMutableArray *destinations = [self defaultArray];
	for (NSString *directory in directories) {
		NSString *dirname = [directory lastPathComponent];
		NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFile:directory];
		NSColor *color = [NSColor clearColor];

		NSURL *url = [NSURL fileURLWithPath:directory];

		NSColor *tmpClr = nil;

		if ([url getResourceValue:&tmpClr forKey:NSURLLabelColorKey error:NULL]) {
			color = [tmpClr colorWithAlphaComponent:0.2];
		}

		NSMutableDictionary *dict = [NSMutableDictionary dictionaryWithObjectsAndKeys:
													  directory, @"path", dirname, @"filename", icon, @"icon", color, @"color", nil];
		// Remembers the folder itself, so the destination follows it when renamed or moved.
		NSData *bookmark = [url bookmarkDataWithOptions:0 includingResourceValuesForKeys:nil relativeToURL:nil error:NULL];
		if (bookmark)
			[dict setObject:bookmark forKey:@"bookmark"];

		// Insert in order, so a saved list loads as it was and dropped folders keep theirs.
		if (index < [destinations count]) {
			[destinations insertObject:dict atIndex:index];
		} else {
			[destinations addObject:dict];
		}
		index++;
	}
}

+ (NSInteger)findDestination:(NSString *)directory
{
	NSMutableArray *destinations = [self defaultArray];

	NSInteger count = [destinations count];
	for (NSInteger i = 0; i < count; i++) {
		if ([[[destinations objectAtIndex:i] objectForKey:@"path"] isEqual:directory]) {
			return i;
		}
	}

	return NSNotFound;
}

+ (void)loadArray
{
	NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
	NSArray *destarray = [defaults arrayForKey:@"destinations"];
	NSArray *bookmarks = [defaults arrayForKey:@"destinationBookmarks"];
	NSMutableArray *paths = [NSMutableArray arrayWithCapacity:[destarray count]];
	for (NSUInteger i = 0; i < [destarray count]; i++) {
		NSString *path = [destarray objectAtIndex:i];
		if (![path isKindOfClass:[NSString class]])
			continue;
		// A folder renamed or moved since: find it by its bookmark (from an older Xee, none).
		NSData *bookmark = [bookmarks count] == [destarray count] ? [bookmarks objectAtIndex:i] : nil;
		if (![[NSFileManager defaultManager] fileExistsAtPath:path]) {
			NSString *moved = [self pathOfBookmark:bookmark];
			if (moved)
				path = moved;
		}
		[paths addObject:path];
	}
	[self addDestinations:paths index:0];
	if (![paths isEqual:destarray])
		[self saveArray];
}

+ (NSString *)pathOfBookmark:(NSData *)bookmark
{
	if (![bookmark isKindOfClass:[NSData class]] || ![bookmark length])
		return nil;
	BOOL stale = NO;
	NSURL *url = [NSURL URLByResolvingBookmarkData:bookmark
										   options:NSURLBookmarkResolutionWithoutUI | NSURLBookmarkResolutionWithoutMounting
									 relativeToURL:nil
							   bookmarkDataIsStale:&stale
											 error:NULL];
	NSString *path = [url path];
	BOOL isdir = NO;
	if (!path || ![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&isdir] || !isdir)
		return nil;
	// In the Trash counts as gone.
	NSURL *trash = [[NSFileManager defaultManager] URLForDirectory:NSTrashDirectory inDomain:NSUserDomainMask appropriateForURL:url create:NO error:NULL];
	if (trash && [path hasPrefix:[[trash path] stringByAppendingString:@"/"]])
		return nil;
	return path;
}

+ (BOOL)followMovedDestinationAtIndex:(NSInteger)index
{
	NSMutableArray *destinations = [self defaultArray];
	NSDictionary *dict = [destinations objectAtIndex:index];
	if ([[NSFileManager defaultManager] fileExistsAtPath:[dict objectForKey:@"path"]])
		return NO;
	NSString *moved = [self pathOfBookmark:[dict objectForKey:@"bookmark"]];
	if (!moved || [self findDestination:moved] != NSNotFound)
		return NO;
	[destinations removeObjectAtIndex:index];
	[self addDestinations:@[ moved ] index:index];
	[self saveArray];
	return YES;
}

+ (void)followMovedDestinations
{
	BOOL changed = NO;
	NSInteger count = [[self defaultArray] count];
	for (NSInteger i = 0; i < count; i++)
		changed |= [self followMovedDestinationAtIndex:i];
	if (changed)
		[self updateTables];
}

+ (void)saveArray
{
	NSMutableArray *destinations = [self defaultArray];
	NSMutableArray *array = [NSMutableArray arrayWithCapacity:[destinations count]];
	NSMutableArray *bookmarks = [NSMutableArray arrayWithCapacity:[destinations count]];

	for (NSDictionary *destination in destinations) {
		[array addObject:[destination objectForKey:@"path"]];
		[bookmarks addObject:[destination objectForKey:@"bookmark"] ?: [NSData data]];
	}

	// Paths as before, so older versions still read the list.
	[[NSUserDefaults standardUserDefaults] setObject:array forKey:@"destinations"];
	[[NSUserDefaults standardUserDefaults] setObject:bookmarks forKey:@"destinationBookmarks"];
}

+ (NSMutableArray *)defaultArray
{
	static NSMutableArray *def = nil;
	if (!def) {
		def = [[NSMutableArray alloc] init];
		[self loadArray];
	}

	return def;
}

@end

void XeePlayPoof(NSWindow *somewindow)
{
	/*	[[[[NSSound alloc] initWithContentsOfFile:@"/System/Library/Components/CoreAudio.component/Contents/Resources/SystemSounds/dock/poof item off dock.aif"
	byReference:NO] autorelease] play];*/

	NSPoint localCoords = [somewindow mouseLocationOutsideOfEventStream];
	NSRect screenRect = [somewindow convertRectToScreen:NSMakeRect(localCoords.x, localCoords.y, 1, 1)];
	NSShowAnimationEffect(NSAnimationEffectDisappearingItemDefault,
						  screenRect.origin,
						  NSZeroSize, nil, nil, nil);
}
