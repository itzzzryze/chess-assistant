#import <Foundation/Foundation.h>
#include "StockfishBridge.h"

typedef void (^EngineResultBlock)(const EngineLine *lines, int count);
typedef int (^EngineTimeLimit)(void); // UIKit, milliseconds from search start, zero if untimed

void EngineGo(const char *fen, int depth, int elo, int multipv, EngineResultBlock done);
// Start each new turn with EngineCancel. Grading and suggestions for that
// turn share one cancellation ticket and the same serial Stockfish worker.
void EngineGradePreview(const char *fen, const char *missingPrevious,
                        void (^done)(chess::Lines previous, chess::Lines current));
void EngineGoPlayer(const char *fen, int depth, int elo, int multipv, EngineTimeLimit limit, EngineResultBlock done);
void EngineCheckOpening(const char *fen, const std::vector<std::string>& candidates, int millis,
                        void (^done)(NSString *move));
// Returns an early score and, when available, a deeper one on the main queue.
void EnginePositionScore(const char *fen, void (^done)(chess::PositionScore));
void EngineCancel(void);
// Called on the main queue if the opponent position is still current.
typedef void (^PlanProgress)(const chess::Premoves&, NSString *reason);
void EnginePreparePremoves(const char *fen, PlanProgress progress);
int StockfishLegalMoves(const char *fen, char *out, int maxMoves);
bool StockfishFenLegal(const char *fen);
