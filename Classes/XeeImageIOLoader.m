#import "XeeImageIOLoader.h"
#import "XeeCGImage.h"

@implementation XeeImageIOImage

static size_t XeeImageIOGetBytes(void *info, void *buffer, size_t count)
{
	return [(__bridge CSHandle *)info readAtMost:(int)count toBuffer:buffer];
}

static off_t XeeImageIOSkipBytes(void *info, off_t count)
{
	[(__bridge CSHandle *)info skipBytes:count];
	return [(__bridge CSHandle *)info offsetInFile];
}

static void XeeImageIORewind(void *info)
{
	[(__bridge CSHandle *)info seekToFileOffset:0];
}

static void XeeImageIOReleaseInfo(void *info)
{
	CFBridgingRelease(info); // balances the CFBridgingRetain when the provider was made
}

// Everything ImageIO can decode on this system, by type identifier, filename extension
// and HFS type code: folders and archives are filtered by extension.
+ (NSArray *)fileTypes
{
	static NSArray *types;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		NSMutableOrderedSet *set = [NSMutableOrderedSet orderedSet];
		NSArray *utis = CFBridgingRelease(CGImageSourceCopyTypeIdentifiers());
		for (NSString *uti in utis) {
			[set addObject:uti];
			NSArray *extensions = CFBridgingRelease(UTTypeCopyAllTagsWithClass((__bridge CFStringRef)uti, kUTTagClassFilenameExtension));
			for (NSString *extension in extensions)
				[set addObject:[extension lowercaseString]];
			NSArray *ostypes = CFBridgingRelease(UTTypeCopyAllTagsWithClass((__bridge CFStringRef)uti, kUTTagClassOSType));
			for (NSString *ostype in ostypes) {
				OSType code = UTGetOSTypeFromString((__bridge CFStringRef)ostype);
				if (code)
					[set addObject:NSFileTypeForHFSTypeCode(code)];
			}
		}
		types = [set array];
	});
	return types;
}

+ (NSNumber *)frameDelayFromProperties:(NSDictionary *)cgproperties
{
	// Every animated format keeps its timing in its own sub-dictionary ({PNG}, {GIF},
	// {WebP}, {HEICS}, ...) under the same key names.
	for (NSString *key in cgproperties) {
		NSDictionary *dict = [cgproperties objectForKey:key];
		if (![dict isKindOfClass:[NSDictionary class]])
			continue;
		NSNumber *delay = [dict objectForKey:@"UnclampedDelayTime"];
		if (![delay isKindOfClass:[NSNumber class]] || [delay doubleValue] <= 0)
			delay = [dict objectForKey:@"DelayTime"];
		if (![delay isKindOfClass:[NSNumber class]])
			continue;
		// Like browsers, treat tiny delays as "as fast as the author dared": 0.1 s.
		double seconds = [delay doubleValue];
		return @(seconds < 0.011 ? 0.1 : seconds);
	}
	return nil;
}

static NSInteger XeeLoopCountFromProperties(NSDictionary *cgproperties)
{
	for (NSString *key in cgproperties) {
		NSDictionary *dict = [cgproperties objectForKey:key];
		if ([dict isKindOfClass:[NSDictionary class]]) {
			NSNumber *count = [dict objectForKey:@"LoopCount"];
			if ([count isKindOfClass:[NSNumber class]])
				return [count integerValue];
		}
	}
	return 0; // forever
}

// Frames from ImageIO can be indexed, CMYK or Lab, which XeeCGImage can't show
// directly: draw those into an RGB bitmap first.
static CGImageRef XeeCreateDisplayableImage(CGImageRef cgimage) CF_RETURNS_RETAINED;
static CGImageRef XeeCreateDisplayableImage(CGImageRef cgimage)
{
	CGColorSpaceModel model = CGColorSpaceGetModel(CGImageGetColorSpace(cgimage));
	if ((model == kCGColorSpaceModelRGB || model == kCGColorSpaceModelMonochrome) && CGImageGetBitsPerComponent(cgimage) == 8)
		return CGImageRetain(cgimage);

	size_t pixelwidth = CGImageGetWidth(cgimage), pixelheight = CGImageGetHeight(cgimage);
	CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
	CGContextRef context = CGBitmapContextCreate(NULL, pixelwidth, pixelheight, 8, 0, space,
												 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
	CGColorSpaceRelease(space);
	if (!context)
		return NULL;
	CGContextSetBlendMode(context, kCGBlendModeCopy);
	CGContextDrawImage(context, CGRectMake(0, 0, pixelwidth, pixelheight), cgimage);
	CGImageRef result = CGBitmapContextCreateImage(context);
	CGContextRelease(context);
	return result;
}

+ (BOOL)canOpenFile:(NSString *)name firstBlock:(NSData *)block attributes:(NSDictionary *)attributes
{
	return floor(NSAppKitVersionNumber) > NSAppKitVersionNumber10_3;
}

- (SEL)initLoader
{
	source = NULL;

	NSMutableDictionary *options = [NSMutableDictionary dictionaryWithObjectsAndKeys:
															@YES, (NSString*)kCGImageSourceShouldAllowFloat,
															nil];

	if (ref) {
		NSString *type = CFBridgingRelease(UTTypeCreatePreferredIdentifierForTag(kUTTagClassFilenameExtension,
																				 (__bridge CFStringRef)[[self filename] pathExtension], kUTTypeData));
		//if([type isEqual:(NSString *)kUTTypePICT]) return NULL;
		[options setObject:type forKey:(NSString *)kCGImageSourceTypeIdentifierHint];
	}

	CGDataProviderSequentialCallbacks callbacks =
		{0,
		 XeeImageIOGetBytes, XeeImageIOSkipBytes, XeeImageIORewind, XeeImageIOReleaseInfo};

	CGDataProviderRef provider = CGDataProviderCreateSequential((void *)CFBridgingRetain([self handle]), &callbacks);
	if (!provider) {
		return NULL;
	}

	source = CGImageSourceCreateWithDataProvider(provider, (CFDictionaryRef)options);
	CGDataProviderRelease(provider);
	if (!source) {
		return NULL;
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, (CFDictionaryRef)options));
	if (!cgproperties) {
		return NULL;
	}

	width = [[cgproperties objectForKey:(NSString *)kCGImagePropertyPixelWidth] integerValue];
	height = [[cgproperties objectForKey:(NSString *)kCGImagePropertyPixelHeight] integerValue];

	[self setDepthForImage:self properties:cgproperties];
	[self setFormat:[self formatForType:(NSString *)CGImageSourceGetType(source)]];

	NSNumber *orientnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyOrientation];
	if (orientnum) {
		[self setCorrectOrientation:[orientnum intValue]];
	}

	[properties addObjectsFromArray:[self convertCGProperties:cgproperties]];

	current_image = 0;

	if (thumbonly) {
		return @selector(loadThumbnail);
	}

	// An image source with several frames that carry delays is an animation.
	size_t count = CGImageSourceGetCount(source);
	if (count > 1 && [XeeImageIOImage frameDelayFromProperties:cgproperties]) {
		NSMutableArray *delays = [NSMutableArray arrayWithCapacity:count];
		for (size_t i = 0; i < count; i++) {
			NSDictionary *frameproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, i, NULL));
			NSNumber *delay = [XeeImageIOImage frameDelayFromProperties:frameproperties];
			[delays addObject:delay ?: @0.1];
		}
		framedelays = delays;
		loopcount = XeeLoopCountFromProperties(CFBridgingRelease(CGImageSourceCopyProperties(source, NULL)));
		if ([[self format] isEqual:@"PNG"])
			[self setFormat:@"APNG"];
		return @selector(loadAnimation);
	}

	return @selector(loadImage);
}

- (SEL)loadAnimation
{
	// Frames are decoded while the animation plays, long after the loader (and its
	// sequential reader) is gone, so this source works on the whole file in memory.
	CSHandle *handle = [self handle];
	[handle seekToFileOffset:0];
	NSData *data = [handle remainingFileContents];
	CGImageSourceRef newsource = data ? CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL) : NULL;
	if (!newsource)
		return @selector(loadImage); // show the frames as separate pages instead

	CGImageRef cgimage = CGImageSourceCreateImageAtIndex(newsource, 0, NULL);
	CGImageRef displayable = cgimage ? XeeCreateDisplayableImage(cgimage) : NULL;
	CGImageRelease(cgimage);
	XeeCGImage *image = displayable ? [[XeeCGImage alloc] initWithCGImage:displayable] : nil;
	CGImageRelease(displayable);
	if (!image) {
		CFRelease(newsource);
		return @selector(loadImage);
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(newsource, 0, NULL));
	[self setDepthForImage:image properties:cgproperties];
	NSNumber *orientnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyOrientation];
	if (orientnum)
		[image setCorrectOrientation:[orientnum intValue]];

	animsource = newsource;
	animimage = image;
	animframe = 0;
	[self addSubImage:image];
	[image setCompleted];

	loaded = YES;
	return NULL;
}

- (void)dealloc
{
	[animtimer invalidate];
	if (animsource)
		CFRelease(animsource);
}

#pragma mark - Animation

- (NSInteger)frames
{
	return animsource ? (NSInteger)[framedelays count] : [super frames];
}

- (NSInteger)frame
{
	return animsource ? animframe : [super frame];
}

- (void)setFrame:(NSInteger)frame
{
	if (!animsource) {
		[super setFrame:frame];
		return;
	}

	NSInteger count = [framedelays count];
	if (frame < 0)
		frame = 0;
	if (frame >= count)
		frame = count - 1;
	if (frame == animframe)
		return;

	CGImageRef cgimage = CGImageSourceCreateImageAtIndex(animsource, frame, NULL);
	CGImageRef displayable = cgimage ? XeeCreateDisplayableImage(cgimage) : NULL;
	CGImageRelease(cgimage);
	if (!displayable)
		return;
	BOOL ok = [animimage setCGImage:displayable];
	CGImageRelease(displayable);
	if (!ok)
		return;

	animframe = frame;
	[animimage setCompleted];
	[animimage invalidate]; // tells the view, through us
}

- (BOOL)animated
{
	return animsource != NULL;
}

- (BOOL)animating
{
	return animtimer != nil;
}

- (void)setAnimatingDefault
{
	[self setAnimating:YES];
}

- (void)setAnimating:(BOOL)animating
{
	[animtimer invalidate];
	animtimer = nil;
	if (!animating)
		return;

	loopsdone = 0;
	// Until the image has loaded, check back shortly.
	NSTimeInterval delay = animsource ? [[framedelays objectAtIndex:animframe] doubleValue] : 0.05;
	[self scheduleNextFrameAfter:delay];
}

- (void)scheduleNextFrameAfter:(NSTimeInterval)delay
{
	// The timer retains the image while it runs; the view stops it when it lets go.
	animtimer = [NSTimer timerWithTimeInterval:delay target:self selector:@selector(animate:) userInfo:nil repeats:NO];
	[[NSRunLoop currentRunLoop] addTimer:animtimer forMode:NSRunLoopCommonModes];
}

- (void)animate:(NSTimer *)timer
{
	animtimer = nil;

	if (!animsource) {
		if (![self failed] && ![self loaded])
			[self scheduleNextFrameAfter:0.05];
		return;
	}

	NSInteger count = [framedelays count];
	NSInteger next = animframe + 1;
	if (next >= count) {
		loopsdone++;
		if (loopcount > 0 && loopsdone >= loopcount)
			return; // played as many times as the file asks: stay on the last frame
		next = 0;
	}

	[self setFrame:next];
	[self scheduleNextFrameAfter:[[framedelays objectAtIndex:animframe] doubleValue]];
}

- (void)deallocLoader
{
	if (source) {
		CFRelease(source);
	}
}

- (SEL)loadImage
{
	size_t count = CGImageSourceGetCount(source);
	if (current_image == count) {
		return @selector(loadThumbnail);
	}

	NSDictionary *options = @{(NSString*)kCGImageSourceShouldAllowFloat: @YES,
							  (NSString*)kCGImageSourceShouldCache: @NO};

	CGImageRef cgimage = CGImageSourceCreateImageAtIndex(source, current_image++, (CFDictionaryRef)options);
	if (!cgimage) {
		return @selector(loadImage);
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, current_image - 1, (CFDictionaryRef)options));

	CFStringRef colormodel = (__bridge CFStringRef)[cgproperties objectForKey:(NSString *)kCGImagePropertyColorModel];
	NSNumber *isindexed = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsIndexed];
	NSNumber *hasalpha = [cgproperties objectForKey:(NSString *)kCGImagePropertyHasAlpha];
	//int framedepth=[[cgproperties objectForKey:(NSString *)kCGImagePropertyDepth] intValue];

	XeeBitmapImage *image = nil;

	if (!CFEqual(colormodel, kCGImagePropertyColorModelCMYK) &&
		!CFEqual(colormodel, kCGImagePropertyColorModelLab) &&
		!(isindexed && [isindexed boolValue])) {
		image = [[XeeCGImage alloc] initWithCGImage:cgimage];

		NSNumber *photometric = [[cgproperties objectForKey:@"{TIFF}"] objectForKey:@"PhotometricInterpretation"];
		if (photometric && [photometric intValue] == 0) {
			[(XeeCGImage *)image invertImage];
		}
	}

	if (!image) {
		int type;
		if (hasalpha && [hasalpha boolValue])
			type = XeeBitmapTypePremultipliedARGB8;
		else if (colormodel == kCGImagePropertyColorModelGray)
			type = XeeBitmapTypeLuma8;
		else
			type = XeeBitmapTypeNRGB8;

		size_t pixelwidth = CGImageGetWidth(cgimage);
		size_t pixelheight = CGImageGetHeight(cgimage);

		image = [[XeeBitmapImage alloc] initWithType:type width:pixelwidth height:pixelheight];

		if (image) {
			CGContextRef cgcontext = [image createCGContext];
			if (cgcontext) {
				CGContextDrawImage(cgcontext, CGRectMake(0, 0, pixelwidth, pixelheight), cgimage);
				CGContextRelease(cgcontext);
			} else {
				image = nil;
			}
		}
	}

	CGImageRelease(cgimage);

	if (!image) {
		return @selector(loadImage);
	}

	[self setDepthForImage:image properties:cgproperties];

	NSNumber *orientnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyOrientation];
	if (orientnum) {
		[image setCorrectOrientation:[orientnum intValue]];
	}

	[self addSubImage:image];
	[image setCompleted];

	return @selector(loadImage);
}

- (SEL)loadThumbnail
{
	loaded = !thumbonly;

	NSDictionary *options = [NSDictionary dictionaryWithObjectsAndKeys:
											  @NO, kCGImageSourceShouldCache,
											  @(thumbonly), kCGImageSourceCreateThumbnailFromImageIfAbsent,
											  nil];

	CGImageRef cgimage = CGImageSourceCreateThumbnailAtIndex(source, 0, (CFDictionaryRef)options);
	if (!cgimage) {
		return NULL;
	}

	NSDictionary *cgproperties = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, (CFDictionaryRef)options));
	XeeCGImage *image = [[XeeCGImage alloc] initWithCGImage:cgimage];

	NSNumber *photometric = [[cgproperties objectForKey:@"{TIFF}"] objectForKey:@"PhotometricInterpretation"];
	if (photometric && [photometric intValue] == 0) {
		[image invertImage];
	}

	CGImageRelease(cgimage);

	if (!image) {
		return NULL;
	}

	[self setDepthForImage:image properties:cgproperties];
	[self addSubImage:image];
	[image setCompleted];

	loaded = YES;
	return NULL;
}

- (void)setDepthForImage:(XeeImage *)image properties:(NSDictionary *)cgproperties
{
	CFStringRef colormodel = (__bridge CFStringRef)[cgproperties objectForKey:(NSString *)kCGImagePropertyColorModel];
	NSNumber *indexednum = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsIndexed];
	NSNumber *floatnum = [cgproperties objectForKey:(NSString *)kCGImagePropertyIsFloat];
	NSNumber *alphanum = [cgproperties objectForKey:(NSString *)kCGImagePropertyHasAlpha];
	int framedepth = [[cgproperties objectForKey:(NSString *)kCGImagePropertyDepth] intValue];
	BOOL isindexed = indexednum && [indexednum boolValue];
	BOOL isfloat = floatnum && [floatnum boolValue];
	BOOL hasalpha = alphanum && [alphanum boolValue];

	if (isindexed) {
		[image setDepthIndexed:1 << framedepth];
	} else if (CFEqual(colormodel, kCGImagePropertyColorModelGray)) {
		[image setDepthGrey:framedepth alpha:hasalpha floating:isfloat];
	} else if (CFEqual(colormodel, kCGImagePropertyColorModelRGB)) {
		[image setDepthRGB:framedepth alpha:hasalpha floating:isfloat];
	} else if (CFEqual(colormodel, kCGImagePropertyColorModelCMYK)) {
		[image setDepthCMYK:framedepth alpha:hasalpha];
	} else if (CFEqual(colormodel, kCGImagePropertyColorModelLab)) {
		[image setDepthLab:framedepth alpha:hasalpha];
	}
}

- (NSString *)formatForType:(NSString *)type
{
	static NSDictionary *formatdict = nil;
	if (!formatdict)
		formatdict = [[NSDictionary alloc] initWithObjectsAndKeys:
											   @"TIFF", @"public.tiff",
											   @"BMP", @"com.microsoft.bmp",
											   @"GIF", @"com.compuserve.gif",
											   @"JPEG", @"public.jpeg",
											   @"PICT", @"com.apple.pict",
											   @"PNG", @"public.png",
											   @"QTIF", @"com.apple.quicktime-image",
											   @"TGA", @"com.truevision.tga-image",
											   @"SGI", @"com.sgi.sgi-image",
											   @"PSD", @"com.adobe.photoshop-image",
											   @"PNTG", @"com.apple.macpaint-image",
											   @"FPX", @"com.kodak.flashpix-image",
											   @"JPEG2000", @"public.jpeg-2000",
											   @"ICO", @"com.microsoft.ico",
											   @"XBM", @"public.xbitmap-image",
											   @"EXR", @"com.ilm.openexr-image",
											   @"Fax", @"public.fax",
											   @"Icns", @"com.apple.icns",
											   @"Radiance", @"public.radiance",
											   @"PCX", @"cx.c3.pcx",
											   @"IFF ILBM", @"com.ea.iff-ilbm",
											   @"DNG", @"com.adobe.raw-image",
											   @"Leica", @"com.leica.raw-image",
											   @"RAW", @"com.panasonic.raw-image",
											   @"DCR", @"com.kodak.raw-image",
											   @"CR2", @"com.canon.cr2-raw-image",
											   @"CRW", @"com.canon.crw-raw-image",
											   @"MRW", @"com.konicaminolta.raw-image",
											   @"RAF", @"com.fuji.raw-image",
											   @"NEF", @"com.nikon.raw-image",
											   @"ORF", @"com.olympus.raw-image",
											   @"SRF", @"com.sony.raw-image",
											   @"PEF", @"com.pentax.raw-image",
											   @"HEIC", @"public.heic",
											   @"HEIF", @"public.heif",
											   @"HEIC sequence", @"public.heics",
											   @"AVCI", @"public.avci",
											   @"AVIF", @"public.avif",
											   @"AVIF sequence", @"public.avis",
											   @"WebP", @"org.webmproject.webp",
											   @"JPEG XL", @"public.jxl",
											   @"CR3", @"com.canon.cr3-raw-image",
											   @"ARW", @"com.sony.arw-raw-image",
											   @"SR2", @"com.sony.sr2-raw-image",
											   @"NRW", @"com.nikon.nrw-raw-image",
											   @"RW2", @"com.panasonic.rw2-raw-image",
											   @"RWL", @"com.leica.rwl-raw-image",
											   @"SRW", @"com.samsung.raw-image",
											   @"ORF", @"com.olympus.or-raw-image",
											   @"ORF", @"com.olympus.sr-raw-image",
											   @"3FR", @"com.hasselblad.3fr-raw-image",
											   @"FFF", @"com.hasselblad.fff-raw-image",
											   @"IIQ", @"com.phaseone.raw-image",
											   @"ERF", @"com.epson.raw-image",
											   @"MOS", @"com.leafamerica.raw-image",
											   @"DXO", @"com.dxo.raw-image",
											   @"MPO", @"public.mpo-image",
											   @"PNM", @"public.pbm",
											   @"DDS", @"com.microsoft.dds",
											   @"Cursor", @"com.microsoft.cur",
											   @"KTX", @"org.khronos.ktx",
											   @"KTX2", @"org.khronos.ktx2",
											   @"ASTC", @"org.khronos.astc",
											   @"PVR", @"public.pvr",
											   nil];

	NSString *shortformat = [formatdict objectForKey:type];
	if (shortformat) {
		return shortformat;
	} else {
		return type;
	}
}

- (NSArray *)convertCGProperties:(NSDictionary *)cgproperties
{
	NSMutableArray *array = [NSMutableArray array];
	NSBundle *imageio = [NSBundle bundleWithIdentifier:@"com.apple.ImageIO.framework"];

	for (NSString *key in cgproperties) {
		id value = [cgproperties objectForKey:key];
		if (![value isKindOfClass:[NSDictionary class]]) {
			continue;
		}

		NSString *keyname = [imageio localizedStringForKey:key value:key table:@"CGImageSource"];

		[array addObject:[XeePropertyItem itemWithLabel:keyname
												  value:[self convertCGPropertyValues:value imageIOBundle:imageio]
											 identifier:[NSString stringWithFormat:@"%@.%@", @"imageio", key]]];
	}

	[array sortUsingSelector:@selector(compare:)];

	[array addObject:[XeePropertyItem itemWithLabel:
										  NSLocalizedString(@"More properties", @"More properties (from ImageIO.framework) section title")
											  value:[self convertCGPropertyValues:cgproperties imageIOBundle:imageio]]];

	return array;
}

- (NSArray *)convertCGPropertyValues:(NSDictionary *)cgproperties imageIOBundle:(NSBundle *)imageio
{
	NSMutableArray *array = [NSMutableArray array];
	for (__strong NSString *key in cgproperties) {
		id value = [cgproperties objectForKey:key];
		key = [imageio localizedStringForKey:key value:key table:@"CGImageSource"];

		if ([value isKindOfClass:[NSDictionary class]]) {
			continue;
		} else if ([value isKindOfClass:[NSArray class]]) {
			[array addObjectsFromArray:[XeePropertyItem itemsWithLabel:key valueArray:value]];
		} else {
			[array addObject:[XeePropertyItem itemWithLabel:key value:value]];
		}
	}
	[array sortUsingSelector:@selector(compare:)];
	return array;
}

@end
