#import <Cocoa/Cocoa.h>

@class XeeImageSource;

// A row of thumbnails of every image in a source, shown along the bottom of a browser
// window. Clicking one asks the target to show that image.
@interface XeeThumbnailStrip : NSView <NSCollectionViewDataSource, NSCollectionViewDelegate>

+ (CGFloat)stripHeight;

@property (nonatomic, weak) XeeImageSource *imageSource;
@property (weak) id target;
@property SEL action; // sent with the strip; the chosen index is clickedIndex
@property (readonly) NSInteger clickedIndex;

// The source's list of images changed.
- (void)reloadImages;
// The source moved to another image.
- (void)showCurrentImage;

@property (readonly) NSCollectionView *collectionView;

@end

// Makes and caches small pictures of image files, off the main thread.
@interface XeeThumbnailCache : NSObject

+ (XeeThumbnailCache *)sharedCache;

// The cached thumbnail, or nil, in which case it is made and handed to the block on the
// main thread. The block gets nil if the file has no picture ImageIO can read.
- (NSImage *)thumbnailForPath:(NSString *)path pixelSize:(CGFloat)pixels completion:(void (^)(NSImage *image))completion;
// The same for a file that may not exist yet: prepare runs first, off the main thread, and
// must make it exist (by extracting it from an archive, say). Such files must never change.
- (NSImage *)thumbnailForPath:(NSString *)path
					pixelSize:(CGFloat)pixels
					  prepare:(BOOL (^)(void))prepare
				   completion:(void (^)(NSImage *image))completion;

- (void)removeAllThumbnails;

@end
