#import "XeeThumbnailStrip.h"
#import "XeeImageSource.h"

#import <ImageIO/ImageIO.h>
#include <sys/stat.h>

#define XeeThumbnailSide 72.0
#define XeeThumbnailInset 6.0

static NSUserInterfaceItemIdentifier const XeeThumbnailItemIdentifier = @"XeeThumbnailItem";

// One thumbnail: the picture, with a highlight behind it when it is the current image.
@interface XeeThumbnailItem : NSCollectionViewItem
@property (copy) NSString *representedPath;
@end

@implementation XeeThumbnailItem

- (void)loadView
{
	NSView *view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, XeeThumbnailSide, XeeThumbnailSide)];
	[view setWantsLayer:YES];
	[[view layer] setCornerRadius:4];

	NSImageView *imageview = [[NSImageView alloc] initWithFrame:NSInsetRect([view bounds], 3, 3)];
	[imageview setImageScaling:NSImageScaleProportionallyDown];
	[imageview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
	[imageview setEditable:NO];
	[imageview unregisterDraggedTypes];
	[view addSubview:imageview];

	[self setView:view];
	[self setImageView:imageview];
}

- (void)setSelected:(BOOL)selected
{
	[super setSelected:selected];
	[self updateHighlight];
}

- (void)viewDidLayout
{
	[super viewDidLayout];
	[self updateHighlight];
}

- (void)updateHighlight
{
	NSView *view = [self view];
	if ([self isSelected]) {
		__block CGColorRef color = NULL;
		void (^resolve)(void) = ^{
			color = [[[NSColor alternateSelectedControlColor] colorWithAlphaComponent:0.75] CGColor];
		};
		if (@available(macOS 10.14, *)) {
			NSAppearance *saved = [NSAppearance currentAppearance];
			[NSAppearance setCurrentAppearance:[view effectiveAppearance]];
			resolve();
			[NSAppearance setCurrentAppearance:saved];
		} else {
			resolve();
		}
		[[view layer] setBackgroundColor:color];
	} else {
		[[view layer] setBackgroundColor:NULL];
	}
}

@end

@implementation XeeThumbnailStrip {
	NSScrollView *scrollview;
	NSCollectionView *collectionview;
	NSInteger clickedindex;
}

@synthesize imageSource, target, action;
@synthesize clickedIndex = clickedindex;
@synthesize collectionView = collectionview;

+ (CGFloat)stripHeight
{
	return XeeThumbnailSide + 2 * XeeThumbnailInset + 1;
}

- (instancetype)initWithFrame:(NSRect)frame
{
	if (self = [super initWithFrame:frame]) {
		clickedindex = NSNotFound;
		[self setAutoresizingMask:NSViewWidthSizable | NSViewMaxYMargin];

		NSCollectionViewFlowLayout *layout = [[NSCollectionViewFlowLayout alloc] init];
		[layout setScrollDirection:NSCollectionViewScrollDirectionHorizontal];
		[layout setItemSize:NSMakeSize(XeeThumbnailSide, XeeThumbnailSide)];
		[layout setMinimumInteritemSpacing:4];
		[layout setMinimumLineSpacing:4];
		[layout setSectionInset:NSEdgeInsetsMake(XeeThumbnailInset, XeeThumbnailInset, XeeThumbnailInset, XeeThumbnailInset)];

		NSRect inner = NSMakeRect(0, 0, frame.size.width, frame.size.height - 1); // below the top line
		scrollview = [[NSScrollView alloc] initWithFrame:inner];
		[scrollview setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
		[scrollview setHasHorizontalScroller:YES];
		[scrollview setHasVerticalScroller:NO];
		[scrollview setAutohidesScrollers:YES];
		[scrollview setScrollerStyle:NSScrollerStyleOverlay]; // a legacy scroller would cover the thumbnails
		[scrollview setDrawsBackground:NO];

		collectionview = [[NSCollectionView alloc] initWithFrame:inner];
		[collectionview setCollectionViewLayout:layout];
		[collectionview setDataSource:self];
		[collectionview setDelegate:self];
		[collectionview setSelectable:YES];
		[collectionview setAllowsMultipleSelection:NO];
		[collectionview setBackgroundColors:@[ [NSColor clearColor] ]];
		[collectionview registerClass:[XeeThumbnailItem class] forItemWithIdentifier:XeeThumbnailItemIdentifier];

		[scrollview setDocumentView:collectionview];
		[self addSubview:scrollview];
	}
	return self;
}

- (void)drawRect:(NSRect)rect
{
	NSColor *line;
	if (@available(macOS 10.14, *))
		line = [NSColor separatorColor];
	else
		line = [NSColor gridColor];
	[line set];
	NSRectFill(NSMakeRect(0, [self bounds].size.height - 1, [self bounds].size.width, 1));
}

- (void)setImageSource:(XeeImageSource *)source
{
	imageSource = source;
	[self reloadImages];
}

- (void)reloadImages
{
	[collectionview reloadData];
	[self showCurrentImage];
}

- (void)showCurrentImage
{
	NSInteger index = [imageSource indexOfCurrentImage];
	NSInteger count = [collectionview numberOfItemsInSection:0];
	if (index == NSNotFound || index < 0 || index >= count) {
		[collectionview deselectAll:nil];
		return;
	}

	NSSet *paths = [NSSet setWithObject:[NSIndexPath indexPathForItem:index inSection:0]];
	if (![[collectionview selectionIndexPaths] isEqual:paths]) {
		[collectionview deselectAll:nil];
		[collectionview selectItemsAtIndexPaths:paths scrollPosition:NSCollectionViewScrollPositionNone];
	}
	if ([self window]) {
		[collectionview scrollToItemsAtIndexPaths:paths scrollPosition:NSCollectionViewScrollPositionCenteredHorizontally];
	}
}

- (NSInteger)collectionView:(NSCollectionView *)view numberOfItemsInSection:(NSInteger)section
{
	return imageSource ? MAX([imageSource numberOfImages], 0) : 0;
}

- (NSCollectionViewItem *)collectionView:(NSCollectionView *)view itemForRepresentedObjectAtIndexPath:(NSIndexPath *)indexpath
{
	XeeThumbnailItem *item = [view makeItemWithIdentifier:XeeThumbnailItemIdentifier forIndexPath:indexpath];
	NSInteger index = [indexpath item];
	NSString *name = [imageSource nameOfImageAtIndex:index];
	NSString *path = [imageSource pathOfImageAtIndex:index];

	[[item view] setToolTip:name];
	[item setRepresentedPath:path];

	// Until the thumbnail is ready, and for files ImageIO can't picture, show the kind's icon.
	NSString *extension = [(name ?: path) pathExtension];
	NSImage *icon = [[NSWorkspace sharedWorkspace] iconForFileType:[extension length] ? extension : @"public.image"];

	NSImage *thumbnail = nil;
	if (path) {
		CGFloat scale = [[self window] backingScaleFactor] ?: 2;
		__weak XeeThumbnailItem *weakitem = item;
		BOOL (^prepare)(void) = nil;
		if ([imageSource imageFilesNeedExtracting]) {
			__weak XeeImageSource *weaksource = imageSource;
			prepare = ^BOOL {
				return [weaksource extractImageFileAtPath:path];
			};
		}
		thumbnail = [[XeeThumbnailCache sharedCache] thumbnailForPath:path
															pixelSize:XeeThumbnailSide * scale
															  prepare:prepare
														   completion:^(NSImage *image) {
															   XeeThumbnailItem *strongitem = weakitem;
															   if (image && [[strongitem representedPath] isEqual:path])
																   [[strongitem imageView] setImage:image];
														   }];
	}
	[[item imageView] setImage:thumbnail ?: icon];
	[item updateHighlight];
	return item;
}

- (void)collectionView:(NSCollectionView *)view didSelectItemsAtIndexPaths:(NSSet<NSIndexPath *> *)indexpaths
{
	// Only clicks get here; selecting the current image from code does not.
	NSIndexPath *path = [indexpaths anyObject];
	if (!path)
		return;
	clickedindex = [path item];
	if (target && action)
		[NSApp sendAction:action to:target from:self];
}

@end

@implementation XeeThumbnailCache {
	NSCache *cache;
	NSOperationQueue *queue;
	NSMutableDictionary<NSString *, NSMutableArray *> *waiting;
}

+ (XeeThumbnailCache *)sharedCache
{
	static XeeThumbnailCache *shared;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		shared = [[XeeThumbnailCache alloc] init];
	});
	return shared;
}

- (instancetype)init
{
	if (self = [super init]) {
		cache = [[NSCache alloc] init];
		[cache setCountLimit:2000];
		queue = [[NSOperationQueue alloc] init];
		[queue setMaxConcurrentOperationCount:2];
		[queue setQualityOfService:NSQualityOfServiceUserInitiated];
		waiting = [NSMutableDictionary dictionary];
	}
	return self;
}

- (NSImage *)thumbnailForPath:(NSString *)path pixelSize:(CGFloat)pixels completion:(void (^)(NSImage *image))completion
{
	return [self thumbnailForPath:path pixelSize:pixels prepare:nil completion:completion];
}

- (NSImage *)thumbnailForPath:(NSString *)path
					pixelSize:(CGFloat)pixels
					  prepare:(BOOL (^)(void))prepare
				   completion:(void (^)(NSImage *image))completion
{
	NSString *key;
	if (prepare) {
		key = [NSString stringWithFormat:@"%@|prepared|%d", path, (int)pixels];
	} else {
		// Key on the modification time too, so an edited file gets a new thumbnail.
		struct stat st;
		if (stat([path fileSystemRepresentation], &st) != 0) {
			return nil;
		}
		key = [NSString stringWithFormat:@"%@|%ld.%09ld|%d", path, (long)st.st_mtimespec.tv_sec, (long)st.st_mtimespec.tv_nsec, (int)pixels];
	}

	id cached = [cache objectForKey:key];
	if (cached) {
		return cached == [NSNull null] ? nil : cached;
	}

	NSMutableArray *blocks = [waiting objectForKey:key];
	if (blocks) {
		[blocks addObject:[completion copy]];
		return nil;
	}
	[waiting setObject:[NSMutableArray arrayWithObject:[completion copy]] forKey:key];

	[queue addOperationWithBlock:^{
		NSImage *image = nil;
		if (!prepare || prepare())
			image = [XeeThumbnailCache makeThumbnailForPath:path pixelSize:pixels];
		dispatch_async(dispatch_get_main_queue(), ^{
			[self->cache setObject:image ?: (id)[NSNull null] forKey:key];
			NSArray *done = [self->waiting objectForKey:key];
			[self->waiting removeObjectForKey:key];
			for (void (^block)(NSImage *) in done)
				block(image);
		});
	}];
	return nil;
}

+ (NSImage *)makeThumbnailForPath:(NSString *)path pixelSize:(CGFloat)pixels
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
	if (!source)
		return nil;

	NSImage *image = nil;
	if (CGImageSourceGetCount(source) > 0) {
		NSDictionary *options = @{
			(id)kCGImageSourceCreateThumbnailFromImageIfAbsent : @YES,
			(id)kCGImageSourceCreateThumbnailWithTransform : @YES,
			(id)kCGImageSourceThumbnailMaxPixelSize : @(pixels),
			(id)kCGImageSourceShouldCacheImmediately : @YES,
		};
		CGImageRef cgimage = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
		if (cgimage) {
			image = [[NSImage alloc] initWithCGImage:cgimage size:NSMakeSize(CGImageGetWidth(cgimage), CGImageGetHeight(cgimage))];
			CGImageRelease(cgimage);
		}
	}
	CFRelease(source);
	return image;
}

- (void)removeAllThumbnails
{
	[cache removeAllObjects];
}

@end
