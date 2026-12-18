#import "XeeFileSource.h"
#import "XeeKQueue.h"

@class XeeDirectoryEntry;

@interface XeeDirectorySource : XeeFileSource {
	XeeFSRef *dirref, *imgref;
	int dirfd, filefd;
	BOOL scheduledimagerename, scheduledimagerefresh, scheduleddirrefresh;
	XeeDirectoryEntry *first;
}

- (id)initWithDirectory:(XeeFSRef *)directory;
- (id)initWithRef:(XeeFSRef *)ref;
- (id)initWithImage:(XeeImage *)image;
- (id)initWithRef:(XeeFSRef *)ref image:(XeeImage *)image;

- (NSString *)windowTitle;
- (NSString *)windowRepresentedFilename;

- (BOOL)canBrowse;
- (BOOL)canSort;
- (BOOL)canRenameCurrentImage;
- (BOOL)canDeleteCurrentImage;
- (BOOL)canCopyCurrentImage;
- (BOOL)canMoveCurrentImage;
- (BOOL)canOpenCurrentImage;
- (BOOL)canSaveCurrentImage;

- (NSError *)renameCurrentImageTo:(NSString *)newname DEPRECATED_ATTRIBUTE;
- (NSError *)deleteCurrentImage DEPRECATED_ATTRIBUTE;
- (NSError *)moveCurrentImageTo:(NSString *)destination DEPRECATED_ATTRIBUTE;

- (BOOL)renameCurrentImageTo:(NSString *)newname error:(NSError **)error;
- (BOOL)deleteCurrentImageWithError:(NSError **)error;
- (BOOL)moveCurrentImageTo:(NSString *)destination error:(NSError **)error;

- (void)beginSavingImage:(XeeImage *)image;
- (void)endSavingImage:(XeeImage *)image;

- (void)setCurrentEntry:(XeeFileEntry *)entry;

- (void)fileChanged:(XeeKEvent *)event;
- (void)directoryChanged:(XeeKEvent *)event;

- (void)scheduleImageRename;
- (void)scheduleImageRefresh;
- (void)scheduleDirectoryRefresh;
- (void)performScheduledTasks;

- (void)removeCurrentEntryAndUpdate;
- (void)removeAllEntriesAndUpdate;

- (void)scanDirectory;
- (void)readDirectory;

@end

@interface XeeDirectoryEntry : XeeFileEntry {
	XeeFSRef *ref;
	NSString *name; // as last listed or looked up; asking the file system each time is slow
	uint64_t size;
	NSTimeInterval time;
}

+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref;
+ (XeeDirectoryEntry *)entryWithRef:(XeeFSRef *)ref image:(XeeImage *)image;

- (id)initWithRef:(XeeFSRef *)fsref;
- (id)initWithRef:(XeeFSRef *)fsref image:(XeeImage *)image;
- (id)initAsCopyOf:(XeeDirectoryEntry *)other;

- (void)prepareForSortingBy:(XeeSortOrder)sortorder;
- (void)setListedName:(NSString *)listedname;
- (void)refreshName; // after the file was renamed

@property (readonly, copy) NSString *descriptiveName;
@property (readonly, strong) XeeFSRef *ref;
@property (readonly, copy) NSString *path;
@property (readonly, copy) NSString *filename;
@property (readonly) uint64_t size;
@property (readonly) NSTimeInterval time;

- (BOOL)matchesObject:(id)obj;

@end
