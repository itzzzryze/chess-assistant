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

static dispatch_queue_t engineQueue() {
    static dispatch_queue_t queue = dispatch_queue_create("chess.assistant.stockfish", DISPATCH_QUEUE_SERIAL);
    return queue;
}

void EnginePositionScore(const char *fen, void (^done)(chess::PositionScore)) {
    const auto ticket = chess::currentTicket();
    std::string position = fen ?: "";
    dispatch_async(engineQueue(), ^{
        const auto first = chess::evaluatePosition(ticket, position, false);
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ticket != chess::currentTicket()) return;
            if (first.available) done(first);
            if (first.whiteMate || ticket != chess::currentTicket()) return;
            // Rejoin the queue behind this turn's move and grading requests.
            // Reuse the same NNUE instance without holding up a timed move.
            dispatch_async(engineQueue(), ^{
                const auto deeper = chess::evaluatePosition(ticket, position, true);
                if (!deeper.available || (deeper.depth <= first.depth && !deeper.whiteMate)) return;
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (ticket == chess::currentTicket()) done(deeper);
                });
            });
        });
    });
}

void EngineGradePreview(const char *fen, const char *missingPrevious,
                        void (^done)(chess::Lines, chess::Lines)) {
    auto ticket = chess::currentTicket();
    std::string position = fen, baseline = missingPrevious ?: "";
    dispatch_async(engineQueue(), ^{
        if (ticket != chess::currentTicket()) return;
        chess::Lines prior;
        if (!baseline.empty()) prior = chess::review(ticket, baseline, 10, 55);
        if (ticket != chess::currentTicket()) return;
        auto current = chess::review(ticket, position, 10, 55);
        if (ticket == chess::currentTicket()) done(prior, current);
    });
}

static void enqueue(chess::Ticket ticket, const char *fen, int depth, int elo, int multipv,
                    EngineTimeLimit limit, EngineResultBlock done) {
    std::string position = fen ?: "";
    int millis = limit ? limit() : 0;
    double started = NSProcessInfo.processInfo.systemUptime;
    dispatch_group_t work = dispatch_group_create();
    dispatch_group_async(work, engineQueue(), ^{
        @autoreleasepool {
            if (ticket != chess::currentTicket()) return;
            int budget = autoplay::queuedSearchMs(millis, NSProcessInfo.processInfo.systemUptime - started);
            auto result = chess::search(ticket, position, depth, elo, multipv, budget, limit != nil);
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
    enqueue(chess::currentTicket(), fen, depth, elo, multipv, limit, done);
}

void EngineCancel(void) { chess::interrupt(); }

void EngineCheckOpening(const char *fen, const std::vector<std::string>& candidates, int millis,
                        void (^done)(NSString *move)) {
    const auto ticket = chess::currentTicket();
    const std::string position = fen;
    const auto goals = candidates;
    dispatch_async(engineQueue(), ^{
        if (ticket != chess::currentTicket()) return;
        const auto move = chess::checkedOpening(ticket, position, goals, millis);
        NSString *choice = move.empty() ? nil : @(move.c_str());
        dispatch_async(dispatch_get_main_queue(), ^{
            if (ticket == chess::currentTicket()) done(choice);
        });
    });
}

void EnginePreparePremoves(const char *fen, PlanProgress progress) {
    auto ticket = chess::currentTicket();
    std::string position = fen;
    dispatch_async(engineQueue(), ^{
        chess::preparePremoves(ticket, position, [ticket, progress](const chess::Premoves& plans, const std::string& reason) {
            // Copy at the worker boundary. A subsequent candidate can resize
            // the vector before UIKit receives the first one.
            auto snapshot = plans;
            NSString *message = @(reason.c_str());
            dispatch_async(dispatch_get_main_queue(), ^{
                if (ticket == chess::currentTicket()) progress(snapshot, message);
            });
        });
    });
}

bool StockfishFenLegal(const char *fen) {
    return chess::validPosition(fen);
}

int StockfishLegalMoves(const char *fen, char *out, int maxMoves) {
    return chess::legalMoves(fen, out, maxMoves);
}
