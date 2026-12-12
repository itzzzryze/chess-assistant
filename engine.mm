#import "engine.h"

// The clock may only appear after the search starts, or be corrected while
// the engine is running. Keep UIKit on the main queue and never wait for the
// worker. A shorter budget asks for the current PV without losing the result.
static void checkBudget(dispatch_group_t work, chess::Ticket ticket, double start,
                        EngineTimeLimit limit, int cap) {
    if (ticket != chess::currentTicket() || dispatch_group_wait(work, DISPATCH_TIME_NOW) == 0) return;
    int reading = limit();
    if (reading > 0 && (!cap || reading < cap)) cap = reading;
    double left = cap ? cap - (NSProcessInfo.processInfo.systemUptime - start) * 1000 : 200;
    if (left <= 0 && chess::finishPlayerSearch(ticket)) return;
    int delay = int(std::clamp(left, 20.0, 200.0));
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        checkBudget(work, ticket, start, limit, cap);
    });
}

// Only the current turn can deliver results. The next player search skips
// obsolete work in the serial Stockfish queue.
static void enqueue(chess::Ticket ticket, const char *fen, int depth, int elo, int multipv,
                    EngineTimeLimit limit, EngineResultBlock done) {
    static dispatch_queue_t queue = dispatch_queue_create("chess.assistant.stockfish", DISPATCH_QUEUE_SERIAL);
    std::string position = fen ?: "";
    int millis = limit ? limit() : 0;
    double started = NSProcessInfo.processInfo.systemUptime;
    dispatch_group_t work = dispatch_group_create();
    dispatch_group_async(work, queue, ^{
        @autoreleasepool {
            if (ticket != chess::currentTicket()) return;
            auto result = chess::search(ticket, position, depth, elo, multipv, millis, limit != nil);
            if (done && ticket == chess::currentTicket()) done(result.lines.data(), result.count);
        }
    });
    if (limit) {
        int delay = millis ? std::min(millis, 200) : 200;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
            checkBudget(work, ticket, started, limit, millis);
        });
    }
}

void EngineGo(const char *fen, int depth, int elo, int multipv, EngineResultBlock done) {
    enqueue(chess::currentTicket(), fen, depth, elo, multipv, nil, done);
}

void EngineGoPlayer(const char *fen, int depth, int elo, int multipv, EngineTimeLimit limit, EngineResultBlock done) {
    enqueue(chess::interrupt(), fen, depth, elo, multipv, limit, done);
}

void EngineCancel(void) { chess::interrupt(); }

bool StockfishFenLegal(const char *fen) {
    return chess::validPosition(fen);
}

int StockfishLegalMoves(const char *fen, char *out, int maxMoves) {
    return chess::legalMoves(fen, out, maxMoves);
}
