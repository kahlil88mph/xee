#import <Cocoa/Cocoa.h>

#import "KFTypeSelectTableView.h"

@class XeeController;

@interface XeeDestinationView
	: KFTypeSelectTableView <NSTableViewDataSource, NSTableViewDelegate> {
	NSMutableArray *destinations;
	NSInteger droprow, dropnum;
	BOOL movemode, surpressshortcut;
	NSColor *normaltextcolor;

	IBOutlet __weak XeeController *controller; // owns this panel
}

- (void)awakeFromNib;

- (void)drawRow:(NSInteger)row clipRect:(NSRect)clipRect;

- (void)keyDown:(NSEvent *)event;
- (NSMenu *)menuForEvent:(NSEvent *)event;
- (void)mouseDown:(NSEvent *)event;

- (NSInteger)rowForDropPoint:(NSPoint)point;
- (void)setDropRow:(NSInteger)row num:(NSInteger)num;
- (void)setDropRow:(NSInteger)row;

- (void)updateData:(id)notification;

- (IBAction)switchMode:(id)sender;
- (IBAction)openInXee:(id)sender;
- (IBAction)openInFinder:(id)sender;
- (IBAction)removeFromList:(id)sender;
- (IBAction)addFolders:(id)sender;
- (void)addFolders:(NSArray<NSString *> *)paths afterRow:(NSInteger)row;

- (NSInteger)indexForRow:(NSInteger)row;
- (NSString *)pathForRow:(NSInteger)row;
- (NSString *)shortcutForRow:(NSInteger)row;

+ (void)updateTables;
+ (void)suggestInsertion:(NSString *)directory;
+ (void)addDestinations:(NSArray<NSString *> *)directories
				  index:(NSInteger)index;
+ (NSInteger)findDestination:(NSString *)directory;
+ (void)loadArray;
+ (void)saveArray;
// A destination whose folder was renamed or moved gets its new path and name.
+ (BOOL)followMovedDestinationAtIndex:(NSInteger)index;
+ (void)followMovedDestinations;
+ (NSString *)pathOfBookmark:(NSData *)bookmark;
+ (NSMutableArray<NSDictionary *> *)defaultArray;

@end
