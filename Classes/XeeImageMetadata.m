#import "XeeImageMetadata.h"
#import "XeeProperties.h"

@implementation XeeImageMetadata

+ (NSString *)labelForKey:(NSString *)key
{
	static NSDictionary *names;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		names = @{
			@"DateTimeOriginal" : NSLocalizedString(@"Date Taken", @"Metadata label"),
			@"DateTimeDigitized" : NSLocalizedString(@"Date Digitized", @"Metadata label"),
			@"FNumber" : NSLocalizedString(@"Aperture", @"Metadata label"),
			@"ISOSpeedRatings" : NSLocalizedString(@"ISO", @"Metadata label"),
			@"FocalLenIn35mmFilm" : NSLocalizedString(@"Focal Length (35 mm)", @"Metadata label"),
			@"PixelXDimension" : NSLocalizedString(@"Pixel Width", @"Metadata label"),
			@"PixelYDimension" : NSLocalizedString(@"Pixel Height", @"Metadata label"),
			@"DPIWidth" : NSLocalizedString(@"Horizontal DPI", @"Metadata label"),
			@"DPIHeight" : NSLocalizedString(@"Vertical DPI", @"Metadata label"),
			@"ProfileName" : NSLocalizedString(@"Color Profile", @"Metadata label"),
		};
	});
	NSString *name = [names objectForKey:key];
	if (name)
		return name;

	// CamelCase into words, keeping acronyms whole: ISOSpeed -> ISO Speed, LensModel -> Lens Model.
	NSMutableString *words = [NSMutableString string];
	NSUInteger length = [key length];
	NSCharacterSet *upper = [NSCharacterSet uppercaseLetterCharacterSet], *lower = [NSCharacterSet lowercaseLetterCharacterSet];
	for (NSUInteger i = 0; i < length; i++) {
		unichar c = [key characterAtIndex:i];
		if (i > 0 && [upper characterIsMember:c]) {
			unichar prev = [key characterAtIndex:i - 1];
			BOOL nextlower = i + 1 < length && [lower characterIsMember:[key characterAtIndex:i + 1]];
			if ([lower characterIsMember:prev] || ([upper characterIsMember:prev] && nextlower))
				[words appendString:@" "];
		}
		[words appendFormat:@"%C", c];
	}
	return words;
}

+ (NSString *)numberString:(NSNumber *)number
{
	double value = [number doubleValue];
	if (value == floor(value) && fabs(value) < 1e15)
		return [NSString stringWithFormat:@"%.0f", value];
	return [NSString stringWithFormat:@"%.4g", value];
}

+ (NSString *)valueString:(id)value forKey:(NSString *)key
{
	if ([value isKindOfClass:[NSNumber class]]) {
		double v = [value doubleValue];
		if ([key isEqual:@"ExposureTime"] && v > 0)
			return v < 0.5 ? [NSString stringWithFormat:@"1/%.0f s", 1 / v] : [NSString stringWithFormat:@"%@ s", [self numberString:value]];
		if ([key isEqual:@"FNumber"] || [key isEqual:@"ApertureValue"] || [key isEqual:@"MaxApertureValue"])
			return [NSString stringWithFormat:@"f/%.1f", [key isEqual:@"FNumber"] ? v : pow(2, v / 2)];
		if ([key hasPrefix:@"FocalLen"])
			return [NSString stringWithFormat:@"%@ mm", [self numberString:value]];
		return [self numberString:value];
	}
	if ([value isKindOfClass:[NSArray class]]) {
		NSMutableArray *parts = [NSMutableArray array];
		for (id item in value)
			[parts addObject:[self valueString:item forKey:key]];
		return [parts componentsJoinedByString:@", "];
	}
	if ([value isKindOfClass:[NSData class]])
		return [NSString stringWithFormat:NSLocalizedString(@"%lu bytes", @"Metadata value for binary data"), (unsigned long)[value length]];
	if ([value isKindOfClass:[NSDictionary class]]) {
		NSMutableArray *parts = [NSMutableArray array];
		for (NSString *sub in [[value allKeys] sortedArrayUsingSelector:@selector(compare:)])
			[parts addObject:[NSString stringWithFormat:@"%@: %@", [self labelForKey:sub], [self valueString:[value objectForKey:sub] forKey:sub]]];
		return [parts componentsJoinedByString:@"; "];
	}
	return [value description];
}

+ (NSArray<XeePropertyItem *> *)itemsForDictionary:(NSDictionary *)dict skipping:(NSSet *)skip
{
	NSMutableArray *items = [NSMutableArray array];
	for (NSString *key in [[dict allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
		if ([skip containsObject:key])
			continue;
		id value = [dict objectForKey:key];
		NSString *string = [self valueString:value forKey:key];
		if ([string length])
			[items addObject:[XeePropertyItem itemWithLabel:[self labelForKey:key] value:string]];
	}
	return items;
}

+ (NSString *)coordinate:(double)degrees reference:(NSString *)ref
{
	degrees = fabs(degrees);
	int d = (int)degrees;
	double minutes = (degrees - d) * 60;
	int m = (int)minutes;
	double s = (minutes - m) * 60;
	if (s >= 59.95) { // don't show 60.0 seconds
		s = 0;
		if (++m == 60) {
			m = 0;
			d++;
		}
	}
	return [NSString stringWithFormat:@"%d\u00B0%d\u2032%.1f\u2033 %@", d, m, s, ref ?: @""];
}

+ (XeePropertyItem *)locationSectionForGPS:(NSDictionary *)gps
{
	NSNumber *lat = [gps objectForKey:(NSString *)kCGImagePropertyGPSLatitude];
	NSNumber *lon = [gps objectForKey:(NSString *)kCGImagePropertyGPSLongitude];
	if (![gps count])
		return nil;

	NSMutableArray *items = [NSMutableArray array];
	NSMutableSet *used = [NSMutableSet setWithObjects:@"GPSVersion", nil];
	if (lat && lon) {
		NSString *position = [NSString stringWithFormat:@"%@, %@",
														[self coordinate:[lat doubleValue] reference:[gps objectForKey:(NSString *)kCGImagePropertyGPSLatitudeRef]],
														[self coordinate:[lon doubleValue] reference:[gps objectForKey:(NSString *)kCGImagePropertyGPSLongitudeRef]]];
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"Position", @"Location label") value:position]];
		// Signed decimal degrees too, for pasting into a map.
		double slat = [lat doubleValue] * ([[gps objectForKey:(NSString *)kCGImagePropertyGPSLatitudeRef] isEqual:@"S"] ? -1 : 1);
		double slon = [lon doubleValue] * ([[gps objectForKey:(NSString *)kCGImagePropertyGPSLongitudeRef] isEqual:@"W"] ? -1 : 1);
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"Coordinates", @"Location label")
												  value:[NSString stringWithFormat:@"%.6f, %.6f", slat, slon]]];
		[used addObjectsFromArray:@[ (NSString *)kCGImagePropertyGPSLatitude, (NSString *)kCGImagePropertyGPSLongitude,
									 (NSString *)kCGImagePropertyGPSLatitudeRef, (NSString *)kCGImagePropertyGPSLongitudeRef ]];
	}
	NSNumber *alt = [gps objectForKey:(NSString *)kCGImagePropertyGPSAltitude];
	if (alt) {
		BOOL below = [[gps objectForKey:(NSString *)kCGImagePropertyGPSAltitudeRef] intValue] == 1;
		[items addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"Altitude", @"Location label")
												  value:[NSString stringWithFormat:below ? NSLocalizedString(@"%.0f m below sea level", @"Altitude value") : NSLocalizedString(@"%.0f m", @"Altitude value"), [alt doubleValue]]]];
		[used addObjectsFromArray:@[ (NSString *)kCGImagePropertyGPSAltitude, (NSString *)kCGImagePropertyGPSAltitudeRef ]];
	}
	[items addObjectsFromArray:[self itemsForDictionary:gps skipping:used]];
	if (![items count])
		return nil;
	return [XeePropertyItem itemWithLabel:NSLocalizedString(@"Location", @"Location section title") value:items identifier:@"imageio.location"];
}

+ (XeePropertyItem *)locationSectionForURL:(NSURL *)url
{
	CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
	if (!source)
		return nil;
	NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, 0, NULL));
	CFRelease(source);
	return [self locationSectionForGPS:[props objectForKey:(NSString *)kCGImagePropertyGPSDictionary]];
}

+ (NSString *)titleForDictionaryKey:(NSString *)key
{
	NSDictionary *titles = @{
		(NSString *)kCGImagePropertyExifDictionary : NSLocalizedString(@"EXIF", @"Metadata section title"),
		(NSString *)kCGImagePropertyExifAuxDictionary : NSLocalizedString(@"EXIF (more)", @"Metadata section title"),
		(NSString *)kCGImagePropertyTIFFDictionary : NSLocalizedString(@"Camera and Software", @"Metadata section title (TIFF tags)"),
		(NSString *)kCGImagePropertyIPTCDictionary : NSLocalizedString(@"IPTC", @"Metadata section title"),
		(NSString *)kCGImagePropertyPNGDictionary : @"PNG",
		(NSString *)kCGImagePropertyGIFDictionary : @"GIF",
		(NSString *)kCGImagePropertyJFIFDictionary : @"JFIF",
		(NSString *)kCGImageProperty8BIMDictionary : NSLocalizedString(@"Photoshop", @"Metadata section title"),
		(NSString *)kCGImagePropertyDNGDictionary : @"DNG",
		(NSString *)kCGImagePropertyRawDictionary : NSLocalizedString(@"Camera Raw", @"Metadata section title"),
		(NSString *)kCGImagePropertyCIFFDictionary : NSLocalizedString(@"Camera Raw (CIFF)", @"Metadata section title"),
	};
	NSString *title = [titles objectForKey:key];
	if (title)
		return title;
	NSString *bare = [key stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"{}"]];
	if ([bare hasPrefix:@"Maker"]) // {MakerApple}, {MakerCanon}, ...
		return [NSString stringWithFormat:NSLocalizedString(@"Maker Notes (%@)", @"Metadata section title"), [bare substringFromIndex:5]];
	return bare;
}

// The file's own XMP: anything outside the EXIF and TIFF namespaces, which ImageIO also
// presents as XMP and which the other sections already show.
+ (NSArray<XeePropertyItem *> *)XMPItemsForSource:(CGImageSourceRef)source index:(size_t)index
{
	CGImageMetadataRef metadata = CGImageSourceCopyMetadataAtIndex(source, index, NULL);
	if (!metadata)
		return @[];
	NSSet *skip = [NSSet setWithObjects:@"exif", @"exifEX", @"tiff", @"aux", nil];
	NSMutableArray *items = [NSMutableArray array];
	NSArray *tags = CFBridgingRelease(CGImageMetadataCopyTags(metadata));
	for (id tagobj in tags) {
		CGImageMetadataTagRef tag = (__bridge CGImageMetadataTagRef)tagobj;
		NSString *prefix = CFBridgingRelease(CGImageMetadataTagCopyPrefix(tag));
		NSString *name = CFBridgingRelease(CGImageMetadataTagCopyName(tag));
		if (!name || [skip containsObject:prefix] || [name caseInsensitiveCompare:@"HasXMP"] == NSOrderedSame) // ImageIO's own bookkeeping
			continue;
		id value = CFBridgingRelease(CGImageMetadataTagCopyValue(tag));
		NSString *string = [self XMPValueString:value];
		if (![string length])
			continue;
		NSString *label = [self labelForKey:[[[name substringToIndex:1] uppercaseString] stringByAppendingString:[name substringFromIndex:1]]];
		[items addObject:[XeePropertyItem itemWithLabel:label value:string]];
	}
	CFRelease(metadata);
	[items sortUsingSelector:@selector(compare:)];
	return items;
}

+ (NSString *)XMPValueString:(id)value
{
	if ([value isKindOfClass:[NSString class]])
		return value;
	if ([value isKindOfClass:[NSArray class]] || [value isKindOfClass:[NSDictionary class]]) {
		NSMutableArray *parts = [NSMutableArray array];
		NSArray *values = [value isKindOfClass:[NSDictionary class]] ? [value allValues] : value;
		for (id item in values) {
			id inner = item;
			if (CFGetTypeID((__bridge CFTypeRef)item) == CGImageMetadataTagGetTypeID())
				inner = CFBridgingRelease(CGImageMetadataTagCopyValue((__bridge CGImageMetadataTagRef)item));
			NSString *part = [self XMPValueString:inner];
			if ([part length])
				[parts addObject:part];
		}
		return [parts componentsJoinedByString:@", "];
	}
	if (CFGetTypeID((__bridge CFTypeRef)value) == CGImageMetadataTagGetTypeID())
		return [self XMPValueString:CFBridgingRelease(CGImageMetadataTagCopyValue((__bridge CGImageMetadataTagRef)value))];
	return [value description];
}

+ (NSArray<XeePropertyItem *> *)propertySectionsForSource:(CGImageSourceRef)source index:(size_t)index
{
	NSDictionary *props = CFBridgingRelease(CGImageSourceCopyPropertiesAtIndex(source, index, NULL));
	NSMutableArray *sections = [NSMutableArray array];

	// Top-level values (size, depth, colour profile...) make the image section.
	NSMutableDictionary *top = [NSMutableDictionary dictionary];
	for (NSString *key in props)
		if (![[props objectForKey:key] isKindOfClass:[NSDictionary class]])
			[top setObject:[props objectForKey:key] forKey:key];
	// Size and depth are in Xee's own image section already.
	NSSet *shown = [NSSet setWithObjects:(NSString *)kCGImagePropertyFileSize, (NSString *)kCGImagePropertyPixelWidth,
										 (NSString *)kCGImagePropertyPixelHeight, (NSString *)kCGImagePropertyDepth, nil];
	NSArray *imageitems = [self itemsForDictionary:top skipping:shown];
	if ([imageitems count])
		[sections addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"Image details", @"Metadata section title") value:imageitems identifier:@"imageio.image"]];

	NSMutableArray *others = [NSMutableArray array];
	for (NSString *key in props) {
		NSDictionary *dict = [props objectForKey:key];
		if (![dict isKindOfClass:[NSDictionary class]])
			continue;
		XeePropertyItem *section;
		if ([key isEqual:(NSString *)kCGImagePropertyGPSDictionary])
			section = [self locationSectionForGPS:dict];
		else {
			NSArray *items = [self itemsForDictionary:dict skipping:nil];
			section = [items count] ? [XeePropertyItem itemWithLabel:[self titleForDictionaryKey:key]
															   value:items
														  identifier:[@"imageio." stringByAppendingString:key]]
									: nil;
		}
		if (section)
			[others addObject:section];
	}
	[others sortUsingSelector:@selector(compare:)];
	[sections addObjectsFromArray:others];

	NSArray *xmp = [self XMPItemsForSource:source index:index];
	if ([xmp count])
		[sections addObject:[XeePropertyItem itemWithLabel:NSLocalizedString(@"XMP", @"Metadata section title") value:xmp identifier:@"imageio.xmp"]];
	return sections;
}

@end
