#import <UIKit/UIKit.h>

// Capture only data already observed by the game adapter. Review never writes to the host board.
void ReviewRecordMoves(NSString *startFEN, NSString *moves, NSString *fen, NSInteger color);
void ReviewRecordPosition(NSString *fen, NSInteger color, id board);
void PresentGameReview(UIViewController *presenter);
