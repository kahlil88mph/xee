#import <Cocoa/Cocoa.h>

typedef NS_ENUM(NSInteger, XeeSortOrder) {
	XeeDefaultSortOrder = 0,
	XeeNameSortOrder = 1,
	XeeDateSortOrder = 2,
	XeeSizeSortOrder = 3,
	XeeKindSortOrder = 4
};

typedef NS_ENUM(uint32_t, XeeChange) {
	XeeAdditionChange = 0x0001,
	XeeDeletionChange = 0x0002,
	XeeSortingChange = 0x0004
};

extern NSString *XeeErrorDomain;

#define XeeFileExistsError 1
#define XeeRenameError 2
#define XeeDeleteError 3
#define XeeCopyError 4
#define XeeMoveError 5
#define XeeNotSupportedError 6

@class XeeImage;
@protocol XeeImageSourceDelegate;

@interface XeeImageSource : NSObject {
	__weak id<XeeImageSourceDelegate> delegate; // usually a window controller, which can go first
	NSImage *icon;

	XeeSortOrder sortorder;
	BOOL sortreversed;

	BOOL actionsblocked;
	BOOL pendingimagechange, pendinglistchange;
	XeeImage *pendingimage;

	struct rand_entry {
		NSInteger next, prev;
	} * rand_ordering;
	NSInteger rand_size;
}

- (instancetype)init;

- (void)start;
- (void)stop;

@property (weak) id<XeeImageSourceDelegate> delegate;
@property (strong) NSImage *icon;
// Where file operations put what they did, so it can be undone. Usually the window's.
@property (weak) NSUndoManager *fileUndoManager;

- (NSInteger)numberOfImages;
- (NSInteger)indexOfCurrentImage;
- (NSString *)windowTitle;
- (NSString *)windowRepresentedFilename;
- (NSString *)descriptiveNameOfCurrentImage;
- (NSString *)filenameOfCurrentImage;
- (uint64_t)sizeOfCurrentImage;
- (NSDate *)dateOfCurrentImage;
- (BOOL)isCurrentImageRemote;
- (BOOL)isCurrentImageAtPath:(NSString *)path;

- (BOOL)canBrowse;
- (BOOL)canSort;
- (BOOL)canRenameCurrentImage;
- (BOOL)canDeleteCurrentImage;
- (BOOL)canCopyCurrentImage;
- (BOOL)canMoveCurrentImage;
- (BOOL)canOpenCurrentImage;
- (BOOL)canSaveCurrentImage;

@property (nonatomic) XeeSortOrder sortOrder;
@property (nonatomic) BOOL sortReversed; // applies to whichever order is chosen

// Per-image details for browsing, such as the thumbnail strip. Index as in pickImageAtIndex:.
- (NSString *)nameOfImageAtIndex:(NSInteger)index;
- (NSString *)pathOfImageAtIndex:(NSInteger)index; // nil if there is no file to read
// Whether pathOfImageAtIndex: names files that only exist once extracted (archives).
- (BOOL)imageFilesNeedExtracting;
// Shows the image at path if it is in the list (as after undoing a move); else does nothing.
- (void)showImageAtPath:(NSString *)path;
// Makes the file at a path from pathOfImageAtIndex: exist. Any thread; may be slow.
- (BOOL)extractImageFileAtPath:(NSString *)path;

- (void)setActionsBlocked:(BOOL)blocked;

- (void)pickImageAtIndex:(NSInteger)index next:(NSInteger)next;

- (void)pickImageAtIndex:(NSInteger)index;
- (void)skip:(NSInteger)offset;
- (void)pickFirstImage;
- (void)pickLastImage;
- (void)pickNextImageAtRandom;
- (void)pickPreviousImageAtRandom;
- (void)pickCurrentImage;

- (NSError *)renameCurrentImageTo:(NSString *)newname;
- (NSError *)deleteCurrentImage;
- (NSError *)copyCurrentImageTo:(NSString *)destination NS_RETURNS_NOT_RETAINED;
- (NSError *)moveCurrentImageTo:(NSString *)destination;
- (NSError *)openCurrentImageInApp:(NSString *)app;

- (void)beginSavingImage:(XeeImage *)image;
- (void)endSavingImage:(XeeImage *)image;

- (void)updateRandomList;
- (void)triggerImageChangeAction:(XeeImage *)image;
- (void)triggerImageListChangeAction;
- (NSString *)demandPassword;

@end

@protocol XeeImageSourceDelegate <NSObject>

- (void)xeeImageSource:(XeeImageSource *)source
	imageListDidChange:(NSInteger)num;
- (void)xeeImageSource:(XeeImageSource *)source
		imageDidChange:(XeeImage *)newimage;
- (NSString *)xeeImageSourceDemandsPassword:(XeeImageSource *)source;

@end
