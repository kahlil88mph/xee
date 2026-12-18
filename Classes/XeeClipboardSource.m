#import "XeeClipboardSource.h"
//#import "XeeNSImage.h"
#import "XeeImage.h"

#import <XADMaster/CSMemoryHandle.h>
#import <XADMaster/CSMultiHandle.h>

// The UTI behind the old NSPICTPboardType name.
static NSString *const XeePICTPasteboardType = @"com.apple.pict";

static NSArray<NSString *> *XeeReadablePasteboardTypes(void)
{
	return @[ NSPasteboardTypeTIFF, NSPasteboardTypePNG, XeePICTPasteboardType ];
}

@implementation XeeClipboardSource
@synthesize sizeOfCurrentImage = size;

+ (BOOL)canInitWithPasteboard:(NSPasteboard *)pboard
{
	//	return [NSBitmapImageRep canInitWithPasteboard:[NSPasteboard generalPasteboard]];

	return [pboard availableTypeFromArray:XeeReadablePasteboardTypes()] != nil;
}

+ (BOOL)canInitWithGeneralPasteboard
{
	return [self canInitWithPasteboard:[NSPasteboard generalPasteboard]];
}

- (id)initWithPasteboard:(NSPasteboard *)pboard
{
	if (self = [super init]) {
		image = nil;

		NSString *type = [pboard availableTypeFromArray:XeeReadablePasteboardTypes()];
		NSData *data = [pboard dataForType:type];

		size = [data length];

		CSHandle *handle;
		if ([type isEqual:XeePICTPasteboardType]) {
			NSMutableData *head = [NSMutableData dataWithLength:512];
			handle = [CSMultiHandle handleWithHandles:
										[CSMemoryHandle memoryHandleForReadingData:head],
										[CSMemoryHandle memoryHandleForReadingData:data],
										nil];
		} else {
			handle = [CSMemoryHandle memoryHandleForReadingData:data];
		}

		/*NSLog(@"what");
[[[[handle copy] autorelease] remainingFileContents] writeToFile:@"/Users/dag/Desktop/test.pict" atomically:NO];
*/
		image = [[XeeImage imageForHandle:handle] retain];

		if (!image) {
			NSBeep();
			[self release];
			return nil;
		}

		/*		NSBitmapImageRep *rep=[NSBitmapImageRep imageRepWithPasteboard:pboard];
		if(rep)
		{
			image=[[XeeNSImage alloc] initWithNSBitmapImageRep:rep];
			if(image) return self;
		}*/
	}

	return self;
}

- (id)initWithGeneralPasteboard
{
	return [self initWithPasteboard:[NSPasteboard generalPasteboard]];
}

- (void)dealloc
{
	[image release];
	[super dealloc];
}

- (void)start
{
	[image runLoader];
	[self triggerImageChangeAction:image];
}

- (NSInteger)numberOfImages
{
	return 1;
}

- (NSInteger)indexOfCurrentImage
{
	return 0;
}

- (NSString *)windowTitle
{
	return NSLocalizedString(@"Clipboard contents", @"Window title when showing the contents of the clipboard");
}

- (NSString *)descriptiveNameOfCurrentImage
{
	return NSLocalizedString(@"Clipboard contents", @"Window title when showing the contents of the clipboard");
}

- (void)pickImageAtIndex:(int)index next:(int)next
{
	[self triggerImageChangeAction:image];
}

@end
