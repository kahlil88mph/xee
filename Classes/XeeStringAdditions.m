#import "XeeStringAdditions.h"

@implementation NSString (XeeStringAdditions)

- (NSString *)stringByMappingColonToSlash
{
	NSMutableString *str = [NSMutableString stringWithString:self];
	[str replaceOccurrencesOfString:@":" withString:@"/" options:0 range:NSMakeRange(0, [self length])];
	return [str copy];
}

- (NSString *)stringByMappingSlashToColon
{
	NSMutableString *str = [NSMutableString stringWithString:self];
	[str replaceOccurrencesOfString:@"/" withString:@":" options:0 range:NSMakeRange(0, [self length])];
	return [str copy];
}

@end

NSString *XeeDescribeDate(NSDate *date)
{
	static NSDateFormatter *formatter;
	static dispatch_once_t once;
	dispatch_once(&once, ^{
		formatter = [[NSDateFormatter alloc] init];
		formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
		formatter.dateFormat = @"yyyy-MM-dd HH:mm";
	});
	return [formatter stringFromDate:date];
}

NSString *XeeDescribeSize(uint64_t size)
{
	return [NSByteCountFormatter stringFromByteCount:size countStyle:NSByteCountFormatterCountStyleFile];
}
