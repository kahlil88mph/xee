#import "XeeBatchRename.h"
#import "XeeStringAdditions.h"
#import "XeeFileOperations.h"

@implementation XeeBatchRename

+ (NSString *)defaultPatternForFolder:(NSString *)folder count:(NSUInteger)count
{
	NSUInteger digits = [[NSString stringWithFormat:@"%lu", (unsigned long)count] length];
	return [NSString stringWithFormat:@"%@ %@", folder, [@"" stringByPaddingToLength:MAX(digits, 2) withString:@"#" startingAtIndex:0]];
}

+ (NSString *)nameFromPattern:(NSString *)pattern oldName:(NSString *)oldname number:(NSInteger)number
{
	NSMutableString *name = [NSMutableString string];
	NSUInteger length = [pattern length];
	for (NSUInteger i = 0; i < length;) {
		unichar c = [pattern characterAtIndex:i];
		if (c == '#') {
			NSUInteger run = 0;
			while (i < length && [pattern characterAtIndex:i] == '#') {
				run++;
				i++;
			}
			[name appendFormat:@"%0*ld", (int)run, (long)number];
		} else if (c == '*') {
			[name appendString:oldname];
			i++;
		} else {
			[name appendFormat:@"%C", c];
			i++;
		}
	}
	return name;
}

+ (NSArray<NSString *> *)newPathsForPaths:(NSArray<NSString *> *)paths pattern:(NSString *)pattern start:(NSInteger)start
{
	NSMutableArray *result = [NSMutableArray arrayWithCapacity:[paths count]];
	NSInteger number = start;
	for (NSString *path in paths) {
		NSString *filename = [path lastPathComponent];
		NSString *ext = [filename pathExtension];
		NSString *base = [[filename stringByDeletingPathExtension] stringByMappingColonToSlash];
		NSString *name = [[[self nameFromPattern:pattern oldName:base number:number++]
			stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]] stringByMappingSlashToColon];
		if ([ext length] && [name length])
			name = [name stringByAppendingPathExtension:ext];
		[result addObject:[[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:name]];
	}
	return result;
}

+ (NSString *)problemRenamingPaths:(NSArray<NSString *> *)paths toPaths:(NSArray<NSString *> *)newpaths
{
	NSMutableSet *seen = [NSMutableSet set];
	for (NSUInteger i = 0; i < [newpaths count]; i++) {
		NSString *newpath = [newpaths objectAtIndex:i];
		NSString *name = [newpath lastPathComponent];
		if (![[name stringByDeletingPathExtension] length] || [name hasPrefix:@"."])
			return NSLocalizedString(@"Some names would be empty or start with a period.", @"Batch rename problem");

		// Names that differ only in case are the same name on most Mac disks.
		NSString *key = [newpath lowercaseString];
		if ([seen containsObject:key])
			return [NSString stringWithFormat:NSLocalizedString(@"More than one image would be named \"%@\". Add # for a number, or * for the old name.", @"Batch rename problem"), name];
		[seen addObject:key];
	}

	NSMutableSet *renamed = [NSMutableSet set];
	for (NSString *path in paths)
		[renamed addObject:[path lowercaseString]];
	for (NSString *newpath in newpaths) {
		if ([renamed containsObject:[newpath lowercaseString]])
			continue; // one of these images, which gets a new name too
		if ([[NSFileManager defaultManager] fileExistsAtPath:newpath])
			return [NSString stringWithFormat:NSLocalizedString(@"There is already a file named \"%@\".", @"Batch rename problem"), [newpath lastPathComponent]];
	}
	return nil;
}

@end

@implementation XeeBatchRenamePanel {
	NSArray<NSString *> *paths;
	NSPanel *panel;
	NSTextField *patternfield, *startfield, *previewlabel;
	NSButton *renamebutton;
	void (^completion)(NSArray<NSString *> *);
	BOOL canrename;
}

@synthesize patternField = patternfield, startField = startfield, canRename = canrename;

static NSTextField *XeeLabel(NSString *text, NSRect frame)
{
	NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
	[label setStringValue:text];
	[label setEditable:NO];
	[label setSelectable:NO];
	[label setBordered:NO];
	[label setDrawsBackground:NO];
	return label;
}

- (instancetype)initWithPaths:(NSArray<NSString *> *)filepaths
{
	if (self = [super init]) {
		paths = [filepaths copy];
		NSString *folder = [[[paths firstObject] stringByDeletingLastPathComponent] lastPathComponent] ?: @"";

		CGFloat width = 480, height = 268;
		panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:YES];
		NSView *content = [panel contentView];

		NSTextField *title = XeeLabel([NSString stringWithFormat:NSLocalizedString(@"Rename the %lu images in \"%@\", in the order shown:", @"Batch rename sheet title"),
																  (unsigned long)[paths count], [folder stringByMappingColonToSlash]],
									  NSMakeRect(18, height - 40, width - 36, 20));
		[title setFont:[NSFont boldSystemFontOfSize:[NSFont systemFontSize]]];
		[title setLineBreakMode:NSLineBreakByTruncatingMiddle];
		[content addSubview:title];

		[content addSubview:XeeLabel(NSLocalizedString(@"Name:", @"Batch rename pattern label"), NSMakeRect(18, height - 72, 70, 20))];
		patternfield = [[NSTextField alloc] initWithFrame:NSMakeRect(92, height - 74, width - 110, 22)];
		[patternfield setStringValue:[XeeBatchRename defaultPatternForFolder:[folder stringByMappingColonToSlash] count:[paths count]]];
		[patternfield setDelegate:self];
		[content addSubview:patternfield];

		NSTextField *help = XeeLabel(NSLocalizedString(@"# becomes a number (### gives 001), * the old name.", @"Batch rename pattern help"),
									 NSMakeRect(92, height - 96, width - 110, 16));
		[help setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
		[help setTextColor:[NSColor secondaryLabelColor]];
		[content addSubview:help];

		[content addSubview:XeeLabel(NSLocalizedString(@"Start at:", @"Batch rename start number label"), NSMakeRect(18, height - 126, 70, 20))];
		startfield = [[NSTextField alloc] initWithFrame:NSMakeRect(92, height - 128, 70, 22)];
		NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
		[formatter setMinimum:@0];
		[formatter setAllowsFloats:NO];
		[startfield setFormatter:formatter];
		[startfield setIntegerValue:1];
		[startfield setDelegate:self];
		[content addSubview:startfield];

		previewlabel = XeeLabel(@"", NSMakeRect(18, 56, width - 36, height - 194));
		[previewlabel setFont:[NSFont systemFontOfSize:[NSFont smallSystemFontSize]]];
		[[previewlabel cell] setWraps:YES];
		[[previewlabel cell] setLineBreakMode:NSLineBreakByWordWrapping];
		[content addSubview:previewlabel];

		renamebutton = [[NSButton alloc] initWithFrame:NSMakeRect(width - 112, 12, 100, 32)];
		[renamebutton setBezelStyle:NSBezelStyleRounded];
		[renamebutton setTitle:NSLocalizedString(@"Rename", @"Rename button")];
		[renamebutton setKeyEquivalent:@"\r"];
		[renamebutton setTarget:self];
		[renamebutton setAction:@selector(renameClick:)];
		[content addSubview:renamebutton];

		NSButton *cancel = [[NSButton alloc] initWithFrame:NSMakeRect(width - 212, 12, 100, 32)];
		[cancel setBezelStyle:NSBezelStyleRounded];
		[cancel setTitle:NSLocalizedString(@"Cancel", @"Cancel button")];
		[cancel setKeyEquivalent:@"\033"];
		[cancel setTarget:self];
		[cancel setAction:@selector(cancelClick:)];
		[content addSubview:cancel];

		[panel setInitialFirstResponder:patternfield];
		[self updatePreview];
	}
	return self;
}

- (NSArray<NSString *> *)newPaths
{
	return [XeeBatchRename newPathsForPaths:paths pattern:[patternfield stringValue] start:[startfield integerValue]];
}

- (NSString *)previewText
{
	return [previewlabel stringValue];
}

- (void)updatePreview
{
	NSArray *newpaths = [self newPaths];
	NSString *problem = [XeeBatchRename problemRenamingPaths:paths toPaths:newpaths];
	canrename = !problem;
	[renamebutton setEnabled:canrename];

	if (problem) {
		[previewlabel setStringValue:problem];
		[previewlabel setTextColor:[NSColor systemRedColor]];
		return;
	}

	// The first few and the last.
	NSMutableArray *lines = [NSMutableArray array];
	NSUInteger count = [paths count];
	for (NSUInteger i = 0; i < count; i++) {
		if (i == 3 && count > 4) {
			[lines addObject:@"\u22EE"];
			i = count - 1;
		}
		[lines addObject:[NSString stringWithFormat:@"%@  \u2192  %@",
													[[[paths objectAtIndex:i] lastPathComponent] stringByMappingColonToSlash],
													[[[newpaths objectAtIndex:i] lastPathComponent] stringByMappingColonToSlash]]];
	}
	[previewlabel setStringValue:[lines componentsJoinedByString:@"\n"]];
	[previewlabel setTextColor:[NSColor labelColor]];
}

- (void)controlTextDidChange:(NSNotification *)notification
{
	[self updatePreview];
}

- (void)beginSheetForWindow:(NSWindow *)window completion:(void (^)(NSArray<NSString *> *))block
{
	completion = [block copy];
	[window beginSheet:panel completionHandler:nil];
	[panel makeFirstResponder:patternfield];
}

- (void)endWith:(NSArray *)result
{
	[[panel sheetParent] endSheet:panel];
	[panel orderOut:nil];
	void (^block)(NSArray *) = completion;
	completion = nil;
	if (block)
		block(result);
}

- (void)renameClick:(id)sender
{
	[self updatePreview];
	if (canrename)
		[self endWith:[self newPaths]];
}

- (void)cancelClick:(id)sender
{
	[self endWith:nil];
}

@end
