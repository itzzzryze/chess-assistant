#import <Foundation/Foundation.h>
#include "StockfishBridge.h"

typedef void (^EngineResultBlock)(const EngineLine *lines, int count);
typedef int (^EngineTimeLimit)(void); // UIKit, milliseconds from search start, zero if untimed

void EngineGo(const char *fen, int depth, int elo, int multipv, EngineResultBlock done);
void EngineGoPlayer(const char *fen, int depth, int elo, int multipv, EngineTimeLimit limit, EngineResultBlock done);
void EngineCancel(void);
int StockfishLegalMoves(const char *fen, char *out, int maxMoves);
bool StockfishFenLegal(const char *fen);
