#import "XeeDirectorySource.h"
#import "XeeImage.h"
#import "XeeKQueue.h"
#import "CSDesktopServices.h"
#import "XeeStringAdditions.h"

#include <sys/stat.h>

@implementation XeeDirectorySource

- (id)initWithDirectory:(XeeFSRef *)directory
{
	if (self = [super init]) {
		imgref = dirref = nil;
		scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;

		first = nil;
		dirref = directory;

		if (dirref)
			return self;
	}
	return nil;
}

- (id)initWithRef:(XeeFSRef *)ref
{
	return [self initWithRef:ref image:nil];
}

- (id)initWithImage:(XeeImage *)image
{
	return [self initWithRef:[image ref] image:image];
}

- (id)initWithRef:(XeeFSRef *)ref image:(XeeImage *)image
{
	if (self = [super init]) {
		imgref = dirref = nil;
		scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;

		first = [[XeeDirectoryEntry alloc] initWithRef:ref image:image];
		dirref = [ref parent];

		if (dirref)
			return self;
	}

	return nil;
}

- (void)dealloc
{
	[[XeeKQueue defaultKQueue] removeObserver:self ref:dirref];
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
}

- (void)stop
{
	[super stop];

	// Stop watching the folder and the current file, and drop pending updates.
	[[XeeKQueue defaultKQueue] removeObserver:self ref:dirref];
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;
}

- (void)start
{
	[self startListUpdates];
	[self scanDirectory];
	if (first)
		[self addEntryUnlessExists:first];
	[self endListUpdates];

	if (first)
		[self pickImageAtIndex:[entries indexOfObject:first]];
	else
		[self pickImageAtIndex:0];

	first = nil;
}

- (NSString *)windowTitle
{
	return [currentry descriptiveName];
}

- (NSString *)windowRepresentedFilename
{
	return [(XeeFileEntry *)currentry path];
}

- (BOOL)canBrowse
{
	return currentry != nil;
}

- (BOOL)canSort
{
	return currentry != nil;
}

- (BOOL)canRenameCurrentImage
{
	return currentry != nil;
}

- (BOOL)canDeleteCurrentImage
{
	return currentry != nil;
}

- (BOOL)canCopyCurrentImage
{
	return currentry != nil;
}

- (BOOL)canMoveCurrentImage
{
	return currentry != nil;
}

- (BOOL)canOpenCurrentImage
{
	return currentry != nil;
}

- (BOOL)canSaveCurrentImage
{
	// TODO: check if directory is writable
	//[dirref isWriteable]&&[imgref isWritable];
	return YES;
}

- (BOOL)renameCurrentImageTo:(NSString *)newname error:(NSError **)error
{
	BOOL success = [super renameCurrentImageTo:newname error:error];
	if (success) {
		[self scheduleImageRename];
	}
	return success;
}

- (BOOL)deleteCurrentImageWithError:(NSError **)error
{
	BOOL success = [super deleteCurrentImageWithError:error];
	if (success) {
		[self removeCurrentEntryAndUpdate];
	}
	return success;
}

- (BOOL)moveCurrentImageTo:(NSString *)destination error:(NSError **)error
{
	BOOL success = [super moveCurrentImageTo:destination error:error];
	if (success) {
		[self removeCurrentEntryAndUpdate];
	}
	return success;
}

- (NSError *)renameCurrentImageTo:(NSString *)newname
{
	NSError *outErr = nil;
	if (![self renameCurrentImageTo:newname error:&outErr]) {
		return outErr;
	}
	return nil;
}

- (NSError *)deleteCurrentImage
{
	NSError *outErr = nil;
	if (![self deleteCurrentImageWithError:&outErr]) {
		return outErr;
	}
	return nil;
}

- (NSError *)moveCurrentImageTo:(NSString *)destination
{
	NSError *outErr = nil;
	if (![self moveCurrentImageTo:destination error:&outErr]) {
		return outErr;
	}
	return nil;
}

- (void)beginSavingImage:(XeeImage *)image
{
}

- (void)endSavingImage:(XeeImage *)image
{
	if ([[image ref] isEqual:[(XeeDirectoryEntry *)currentry ref]])
		[self scheduleImageRefresh];
}

- (void)setCurrentEntry:(XeeFileEntry *)entry
{
	[[XeeKQueue defaultKQueue] removeObserver:self ref:imgref];
	imgref = nil;

	// Cancel pending image updates if the image changed.
	if (entry != currentry)
		scheduledimagerename = scheduledimagerefresh = NO;

	[super setCurrentEntry:entry];

	if (entry && !exiting) {
		imgref = [entry ref];
		[[XeeKQueue defaultKQueue] addObserver:self
									  selector:@selector(fileChanged:)
										   ref:imgref
										 flags:NOTE_WRITE | NOTE_DELETE | NOTE_RENAME | NOTE_ATTRIB];
	}
}

- (void)fileChanged:(XeeKEvent *)event
{
	if (exiting)
		return;

	int flags = [event flags];
	XeeFSRef *ref = [event ref];

	if (ref != imgref)
		return; // Ignore spurious events after switching images

	if (flags & NOTE_WRITE)
		[self scheduleImageRefresh];

	if (flags & NOTE_ATTRIB) {
		if (sortorder == XeeDateSortOrder)
			[self sortFiles];
	}

	BOOL stillhere = [ref isValid] && [[ref parent] isEqual:dirref];

	if (flags & NOTE_RENAME) {
		if (stillhere)
			[self scheduleImageRename];
		else
			[self removeCurrentEntryAndUpdate];
	}

	// Changing only the case of a name also reports a delete, though the file is still here.
	if ((flags & NOTE_DELETE) && !(flags & NOTE_RENAME && stillhere))
		[self removeCurrentEntryAndUpdate];
}

- (void)directoryChanged:(XeeKEvent *)event
{
	if (exiting)
		return;

	int flags = [event flags];
	XeeFSRef *ref = [event ref];

	if (flags & NOTE_WRITE)
		[self scheduleDirectoryRefresh];

	if (flags & NOTE_RENAME) {
		if (![ref isValid])
			[self removeAllEntriesAndUpdate];
		else
			[[currentry image] triggerPropertyChangeAction];
	}

	if (flags & NOTE_DELETE)
		[self removeAllEntriesAndUpdate];
}

- (void)scheduleImageRename
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0];
	scheduledimagerename = YES;
}

- (void)scheduleImageRefresh
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0.2];
	scheduledimagerefresh = YES;
}

- (void)scheduleDirectoryRefresh
{
	[NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(performScheduledTasks) object:nil];
	[self performSelector:@selector(performScheduledTasks) withObject:nil afterDelay:0.2];
	scheduleddirrefresh = YES;
}

- (void)performScheduledTasks
{
	if (exiting)
		return;

	if (scheduledimagerename) {
		[(XeeDirectoryEntry *)currentry refreshName];
		[[currentry image] triggerPropertyChangeAction];
		if (sortorder == XeeNameSortOrder)
			[self sortFiles];
	}

	if (scheduledimagerefresh) {
		// pretty stupid
		NSInteger index = [self indexOfCurrentImage];
		[self setCurrentEntry:nil];
		[self pickImageAtIndex:index next:nextentry ? [entries indexOfObject:nextentry] : -1];
		if (sortorder == XeeSizeSortOrder)
			[self sortFiles];
	}

	if (scheduleddirrefresh) {
		[self startListUpdates];
		[self readDirectory];
		[self endListUpdates];
	}

	scheduledimagerename = scheduledimagerefresh = scheduleddirrefresh = NO;
}

- (void)showImageAtPath:(NSString *)path
{
	if (exiting)
		return;
	// The file is back but the folder change may not have been seen yet.
	if ([[path stringByDeletingLastPathComponent] isEqual:[dirref path]]) {
		[self startListUpdates];
		[self readDirectory];
		[self endListUpdates];
	}
	[super showImageAtPath:path];
}

- (void)removeCurrentEntryAndUpdate
{
	[self startListUpdates];
	[self removeEntry:currentry];
	[self endListUpdates];
}

- (void)removeAllEntriesAndUpdate
{
	[self startListUpdates];
	[self removeAllEntries];
	[self endListUpdates];
}

- (void)scanDirectory
{
	if (sortorder == XeeDefaultSortOrder) {
		NSDictionary *dsdict = CSParseDSStore([[[dirref parent] path] stringByAppendingPathComponent:@".DS_Store"]);

		if (floor(NSAppKitVersionNumber) > 949) {
			NSData *lsvp = [[dsdict objectForKey:[dirref name]] objectForKey:@"lsvp"];
			if (lsvp) {
				NSDictionary *properties = (NSDictionary *)[NSPropertyListSerialization
					propertyListWithData:lsvp
								 options:NSPropertyListMutableContainersAndLeaves
								  format:nil
								   error:nil];

				NSString *sortcolumn = [properties objectForKey:@"sortColumn"];

				if ([sortcolumn isEqualToString:@"dateModified"])
					sortorder = XeeDateSortOrder;
				else if ([sortcolumn isEqualToString:@"size"])
					sortorder = XeeSizeSortOrder;
			}
		} else {
			NSData *lsvo = [[dsdict objectForKey:[dirref name]] objectForKey:@"lsvo"];
			if (lsvo && [lsvo length] >= 11) {
				switch (XeeBEUInt32((uint8_t *)[lsvo bytes] + 7)) {
					case 'phys':
						sortorder = XeeSizeSortOrder;
						break;
					case 'modd':
						sortorder = XeeDateSortOrder;
						break; // !5JrU4QOlH6
				}
			}
		}
	}

	[self readDirectory];

	[self setIcon:[[NSWorkspace sharedWorkspace] iconForFile:[dirref path]]];
	[icon setSize:NSMakeSize(16, 16)];

	[[XeeKQueue defaultKQueue] addObserver:self
								  selector:@selector(directoryChanged:)
									   ref:dirref
									 flags:NOTE_WRITE | NOTE_DELETE | NOTE_RENAME];
}

- (void)readDirectory
{
	//double starttime=XeeGetTime();

	NSDictionary *filetypes = [XeeImage fileTypeDictionary];
	NSMutableDictionary *oldentries = [NSMutableDictionary dictionary];

	NSEnumerator *enumerator = [entries objectEnumerator];
	XeeFileEntry *entry;
	while (entry = [enumerator nextObject])
		[oldentries setObject:entry forKey:[entry ref]];

	if (![dirref startReadingDirectoryWithRecursion:NO])
		return;

	[self removeAllEntries];

	XeeFSRef *subref;
	NSString *name;
	while ((subref = [dirref nextDirectoryEntryWithName:&name])) {
		if ([name hasPrefix:@"._"])
			continue;

		// Check the extension first: reading the type code costs another file system call.
		NSString *ext = [[name pathExtension] lowercaseString];
		NSString *type = nil;
		if ([filetypes objectForKey:ext] || ((type = [subref HFSTypeCode]) && [filetypes objectForKey:type])) {
			XeeDirectoryEntry *entry = [oldentries objectForKey:subref];
			if (!entry)
				entry = [XeeDirectoryEntry entryWithRef:subref];
			[entry setListedName:name]; // also catches a renamed file kept from the last listing
			[self addEntry:entry];
		}
	}

	//double sorttime=XeeGetTime();

	[self runSorter];

	//double endtime=XeeGetTime();
	//NSLog(@"readDirectory: %g s read, %g s sort, %g s total",sorttime-starttime,endtime-sorttime,endtime-starttime);
}

@end

@implementation XeeDirectoryEntry
@synthesize ref;
@synthesize size;
@synthesize time;

+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref
{
	return [self entryWithRef:ref image:nil];
}

+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref image:(XeeImage *)image
{
	return [[XeeDirectoryEntry alloc] initWithRef:ref image:image];
}

- (id)initWithRef:(XeeFSRef *)fsref
{
	return [self initWithRef:fsref image:nil];
}

- (id)initWithRef:(XeeFSRef *)fsref image:(XeeImage *)image
{
	if (self = [super init]) {
		ref = fsref;
		savedimage = image;
		//[self readAttributes];
	}
	return self;
}

- (id)initAsCopyOf:(XeeDirectoryEntry *)other
{
	if (self = [super initAsCopyOf:other]) {
		ref = other->ref;
		name = other->name;
		size = other->size;
		time = other->time;
	}
	return self;
}

- (void)prepareForSortingBy:(XeeSortOrder)sortorder
{
	switch (sortorder) {
		case XeeSizeSortOrder:
			size = [ref dataSize];
			break;

		case XeeDateSortOrder:
			time = [ref modificationTime];
			break;

		default: {
			NSString *sortname = [self filename] ?: @"";
			pathlen = [sortname length];
			pathbuf = malloc(MAX(pathlen, 1) * sizeof(UniChar));
			[sortname getCharacters:pathbuf];
		} break;
	}
}

- (NSString *)descriptiveName
{
	return [[self filename] stringByMappingColonToSlash];
}

- (NSString *)path
{
	return [ref path];
}

- (NSString *)filename
{
	if (!name)
		name = [ref name];
	return name;
}

- (void)setListedName:(NSString *)listedname
{
	name = [listedname copy];
}

- (void)refreshName
{
	name = [ref name];
}

- (BOOL)matchesObject:(id)obj
{
	return [obj isKindOfClass:[XeeFSRef class]] && [ref isEqual:obj];
}

- (BOOL)isEqual:(id)other
{
	if (![other isKindOfClass:[XeeDirectoryEntry class]]) {
		return NO;
	}
	return [ref isEqual:((XeeDirectoryEntry *)other)->ref];
}

- (NSUInteger)hash
{
	return [ref hash];
}

@end
