#import <Foundation/Foundation.h>
#import <ImageIO/ImageIO.h>

@class XeePropertyItem;

NS_ASSUME_NONNULL_BEGIN

// Info panel sections made from what ImageIO reads: camera and image details, location,
// IPTC, maker notes and the file's own XMP, with readable names and values.
@interface XeeImageMetadata : NSObject

+ (NSArray<XeePropertyItem *> *)propertySectionsForSource:(CGImageSourceRef)source index:(size_t)index;

// Only the location, for images whose own parsers skip GPS; nil if there is none.
+ (nullable XeePropertyItem *)locationSectionForURL:(NSURL *)url;
+ (nullable XeePropertyItem *)locationSectionForGPS:(NSDictionary *)gps;

// The pieces, for tests.
+ (NSString *)labelForKey:(NSString *)key;
+ (NSString *)valueString:(id)value forKey:(NSString *)key;
+ (NSString *)coordinate:(double)degrees reference:(NSString *)ref;

@end

NS_ASSUME_NONNULL_END
