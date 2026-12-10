#import <UIKit/UIKit.h>

// Capture only data already observed by the game adapter. Review never writes to the host board.
void ReviewRecordMoves(NSString *startFEN, NSString *moves, NSInteger color, id game);
void ReviewRecordPosition(NSString *fen, NSInteger color, id board);
void PresentGameReview(UIViewController *presenter, BOOL retry);
