#import <Foundation/Foundation.h>
#include "StockfishBridge.h"

typedef void (^EngineResultBlock)(const EngineLine *lines, int count);

void EngineGo(const char *fen, int depth, int elo, int multipv, EngineResultBlock done);
void EngineGoPlayer(const char *fen, int depth, int elo, int multipv, int millis, EngineResultBlock done);
void EngineCancel(void);
int StockfishLegalMoves(const char *fen, char *out, int maxMoves);
bool StockfishFenLegal(const char *fen);
