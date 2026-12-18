#import "XeeFileSource.h"
#import <XADMaster/PDF/PDFStream.h>

@interface XeePDFSource : XeeListSource {
	NSString *filename;
	PDFParser *parser;
}

+ (NSArray *)fileTypes;

- (instancetype)initWithFile:(NSString *)pdfname;

@property (readonly, strong) NSString *windowTitle;
@property (readonly, strong) NSString *windowRepresentedFilename;
@property (readonly) BOOL canBrowse;

@end

@interface XeePDFEntry : XeeListEntry {
	PDFStream *object;
	NSString *name;
	BOOL complained;
}

- (instancetype)initWithPDFStream:(PDFStream *)stream name:(NSString *)descname;

@property (readonly, copy) NSString *descriptiveName;
- (XeeImage *)produceImage;

@end
