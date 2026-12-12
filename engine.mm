#import "engine.h"

// Isolate the engine from the app's stdin/stdout. Only the current turn can
// deliver results, and the next player search skips obsolete queued analysis.
static void enqueue(chess::Ticket ticket, const char *fen, int depth, int elo, int multipv,
                    int millis, EngineResultBlock done) {
    static dispatch_queue_t queue = dispatch_queue_create("chess.assistant.stockfish", DISPATCH_QUEUE_SERIAL);
    std::string position = fen ?: "";
    dispatch_async(queue, ^{
        @autoreleasepool {
            if (ticket != chess::currentTicket()) return;
            auto result = chess::search(ticket, position, depth, elo, multipv, millis);
            if (done && ticket == chess::currentTicket()) done(result.lines.data(), result.count);
        }
    });
}

void EngineGo(const char *fen, int depth, int elo, int multipv, EngineResultBlock done) {
    enqueue(chess::currentTicket(), fen, depth, elo, multipv, 0, done);
}

void EngineGoPlayer(const char *fen, int depth, int elo, int multipv, int millis, EngineResultBlock done) {
    enqueue(chess::interrupt(), fen, depth, elo, multipv, millis, done);
}

void EngineCancel(void) { chess::interrupt(); }

bool StockfishFenLegal(const char *fen) {
    return chess::validPosition(fen);
}

int StockfishLegalMoves(const char *fen, char *out, int maxMoves) {
    return chess::legalMoves(fen, out, maxMoves);
}
