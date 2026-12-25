#include "../../AutoPlay/Repertoire.h"
#include "../../AutoPlay/OpeningPlan.h"
#include "../../StockfishBridge.h"
#include "../../AutoPlay/Position.h"
#include "../../AutoPlay/BoardHistory.h"
#include "../../AutoPlay/MoveGrade.h"
#include "../../AutoPlay/NativePremove.h"
#include <chrono>
#include <cstdio>
#include <cstdlib>
#include <future>
#include <set>
#include <thread>
#include <vector>

#define CHECK(condition) do { if (!(condition)) { std::fprintf(stderr, "%s:%d: %s\n", __FILE__, __LINE__, #condition); std::abort(); } } while (0)

using namespace std::chrono;
using namespace chess;

static void checkSnapshots() {
    const std::string start(autoplay::Initial);
    auto placement = [](const std::string& fen) { return fen.substr(0, fen.find(' ')); };
    auto e4 = decodeHistory(start.c_str(), "mC").position;
    auto e5 = decodeHistory(start.c_str(), "mC0K").position;
    autoplay::BoardHistory snapshots;
    CHECK(snapshots.observe(placement(start), 0, 0) == start && snapshots.newGame);
    CHECK(snapshots.observe(placement(e4), 0, 1) == e4 && snapshots.ready());
    CHECK(snapshots.observe(placement(e4), 1, 2) == e4 && snapshots.player() == 0);
    CHECK(snapshots.observe(placement(e5), 1, 3) == e5 && snapshots.player() == 0);
    CHECK(snapshots.observe(placement(e4), 1, 4) == e4 && snapshots.ready());
    CHECK(snapshots.observe(placement(start), 1, 5) == start && snapshots.newGame && snapshots.player() == 1);
    CHECK(snapshots.observe(placement(e5), 1, 6) == e5 && snapshots.ready());
    const std::string custom = "4k3/8/8/8/8/8/4P3/4K3";
    CHECK(snapshots.observe(custom, 1, 7).empty());
    CHECK(snapshots.observe(placement(e5), 1, 7.1) == e5 && snapshots.ready());
    CHECK(snapshots.observe(custom, 1, 8).empty());
    CHECK(snapshots.observe(custom, 1, 8.1).empty());
    CHECK(!snapshots.observe(custom, 1, 8.4).empty() && !snapshots.ready());
    CHECK(!snapshots.observe("4k3/8/8/8/4P3/8/8/4K3", 1, 9).empty() && snapshots.ready());
    CHECK(snapshots.player() == 1);
    autoplay::BoardHistory late;
    CHECK(late.observe(placement(e5), 0, 0) == e5 && late.newGame && late.ready());
    CHECK(late.observe(placement(e5), 0, 1) == e5 && !late.newGame);
}

static void checkGrades() {
    grading::Tracker tracker;
    std::string start(autoplay::Initial), d4, d5;
    autoplay::Decision facts;
    CHECK(inspectMove(start.c_str(), "d2d4", facts, d4));
    CHECK(inspectMove(d4.c_str(), "d7d5", facts, d5));
    CHECK(tracker.advance(start).destination < 0);
    auto white = tracker.advance(d4);
    CHECK(white.player == 0 && white.destination == 27 && white.assess().category == Q_BOOK);
    CHECK(tracker.advance(d4).destination < 0);
    auto black = tracker.advance(d5);
    CHECK(black.player == 1 && black.destination == 35 && black.assess().category == Q_BOOK);
    CHECK(tracker.advance(d4).destination < 0);
    tracker.advance(start);
    CHECK(tracker.advance(d5).destination < 0);

    // A standard Semi-Slav reached by two orders. The opponent's next
    // recapture is routine even if the second line loses a lot of material.
    for (auto line : {std::vector<const char *>{"d2d4","d7d5","c2c4","c7c6","b1c3","g8f6","c1g5","e7e6"},
                      std::vector<const char *>{"d2d4","d7d5","c2c4","e7e6","b1c3","g8f6","c1g5","c7c6"}}) {
        tracker = {};
        auto fen = start;
        tracker.advance(fen);
        grading::Move last;
        for (auto step : line) {
            std::string after;
            CHECK(inspectMove(fen.c_str(), step, facts, after));
            fen = after;
            last = tracker.advance(fen);
        }
        CHECK(last.assess().category == Q_BOOK);
        CHECK(grading::bookPosition(fen));
        CHECK(!grading::bookPosition("rnbqkb1r/pp3ppp/2p1pn2/3p2B1/2PP4/2N5/PP2PPPP/R2QKBNR w - - 0 5"));
        std::string captured, retaken;
        CHECK(inspectMove(fen.c_str(), "g5f6", facts, captured));
        tracker.advance(captured);
        CHECK(inspectMove(captured.c_str(), "d8f6", facts, retaken));
        CHECK(tracker.advance(retaken).facts.recapture);
    }
    CHECK(grading::expected(0, 1000) == 50);
    CHECK(grading::expected(2, 1200) < grading::expected(2, 2200));
    CHECK(std::abs(grading::expected(-2, 2200) + grading::expected(2, 2200) - 100) < 1e-8);
    facts = {};
    facts.legal = 24;
    CHECK(CHGradeMove(70, 70, 2, facts) == Q_BEST);
    CHECK(CHGradeMove(70, 70, 25, facts) == Q_GREAT);
    CHECK(CHGradeMove(95, 95, 25, facts) == Q_BEST);
    CHECK(CHGradeMove(50, 50, 24, facts, false) == Q_BEST);
    CHECK(CHGradeMove(50, 49.9, 0, facts) == Q_EXCELLENT);
    facts.practiceRating = 1000;
    CHECK(CHGradeMove(70, 70, 16, facts) == Q_GREAT);
    facts.practiceRating = 2400;
    CHECK(CHGradeMove(70, 70, 16, facts) == Q_BEST);
    CHECK(CHGradeMove(50, 48, 0, facts) == Q_EXCELLENT);
    CHECK(CHGradeMove(50, 45, 0, facts) == Q_GOOD);
    CHECK(CHGradeMove(50, 40, 0, facts) == Q_INACC);
    CHECK(CHGradeMove(50, 30, 0, facts) == Q_MISTAKE);
    CHECK(CHGradeMove(50, 29, 0, facts) == Q_BLUNDER);
    CHECK(CHGradeMove(80, 50, 0, facts) == Q_BLUNDER);
    CHECK(CHGradeMove(80, 50, 0, facts, false, 25) == Q_MISS);
    facts.recapture = true;
    CHECK(CHGradeMove(50, 50, 25, facts) == Q_BEST);
    facts.recapture = false;
    facts.materialOffer = true;
    CHECK(CHGradeMove(54, 54, 24, facts) == Q_BRILLIANT);
    CHECK(CHGradeMove(97, 97, 5, facts) == Q_BEST);
    CHECK(CHGradeMove(97, 97, 40, facts) == Q_BRILLIANT);
    CHECK(CHGradeMove(64, 62.5, 0, facts, false) == Q_EXCELLENT);
    facts.practiceRating = 1000;
    CHECK(CHGradeMove(64, 62.5, 0, facts, false) == Q_BRILLIANT);
    CHECK(CHGradeMove(89, 49, 0, facts, false, 15) == Q_BLUNDER);
    // Both sides can hang their queen. Confirm a severe drop from
    // the other side of the board before displaying it.
    for (int color = 0; color < 2; ++color) {
        std::string position = color ? "4k3/3q4/8/8/8/8/8/4K3 b - - 0 24" :
                                       "4k3/8/8/8/8/8/3Q4/4K3 w - - 0 24";
        const char *move = color ? "d7d2" : "d2d7";
        std::string after;
        CHECK(inspectMove(position.c_str(), move, facts, after));
        tracker.advance(position);
        tracker.lines.count = 2;
        tracker.lines.lines[0] = {"d2d3", true, false, 900};
        tracker.lines.lines[1] = color ? EngineLine{"d7d2", true, false, -600} :
                                         EngineLine{"d2d7", true, false, -600};
        tracker.lines.lines[0].depth = tracker.lines.lines[1].depth = 9;
        auto played = tracker.advance(after);
        CHECK(played.player == color && played.assess().category == -1);
        EngineLine reply{"e8d7", true, false, 600};
        reply.depth = 9;
        CHECK(played.assess(&reply).category == Q_BLUNDER);
        reply.score = -900;
        CHECK(played.assess(&reply).category == Q_BEST);
        reply.score = 600;
        played.prior.count = 1;
        CHECK(played.assess().category == -1);
        CHECK(played.assess(&reply).category == Q_BLUNDER);
        reply.isMate = true;
        CHECK(played.assess(&reply).category == Q_BLUNDER);
    }
}

static void checkOpeningPlans() {
    using namespace autoplay::book;
    auto play = [](std::initializer_list<const char *> line) {
        std::string fen(autoplay::Initial);
        for (auto move : line) {
            std::string after;
            autoplay::Decision d;
            CHECK(inspectMove(fen.c_str(), move, d, after));
            fen = after;
        }
        return fen;
    };
    auto goals = [](const Opening& opening, const std::string& fen) {
        autoplay::Board board;
        CHECK(autoplay::readBoard(fen, board));
        return candidates(opening, board);
    };
    const auto& london = *find(Slot::White, "london");
    const auto& jobava = *find(Slot::White, "jobava");
    const auto& italian = *find(Slot::White, "italian");
    const auto& kid = *find(Slot::D4, "kid");
    auto waiting = play({"d2d4","a7a6","c1f4","h7h6"});
    CHECK(!lookup(london, waiting));
    auto proposed = goals(london, waiting);
    CHECK(!proposed.empty() && proposed.front() == "e2e3");
    auto alternate = goals(jobava, waiting);
    CHECK(!alternate.empty() && alternate.front() == "b1c3");
    CHECK(goals(london, play({"e2e4","a7a6"})).empty());
    CHECK(goals(london, play({"d2d4","d7d5","c2c4","e7e6"})).empty());
    CHECK(goals(italian, play({"e2e4","c7c5"})).empty());
    CHECK(goals(kid, waiting).empty());
    CHECK(goals(london, waiting.substr(0, waiting.rfind(' ')) + " 11").empty());
    auto black = play({"d2d4","g8f6","a2a3"});
    CHECK(goals(kid, black).at(0) == "g7g6");
    auto chase = play({"d2d4","d7d5","c1f4","g8f6","e2e3","f6h5"});
    CHECK(goals(london, chase).at(0) == "f4g3");
    auto threat = play({"d2d4","d7d5","c1f4","g8f6","e2e3","c7c5","c2c3","d8b6"});
    CHECK(goals(london, threat).at(0) == "d1b3");
    // Recorded London sidelines where simple development missed a tactic.
    auto hanging = play({"d2d4","d7d5","c1f4","c7c6","d1d3","d8b6","b1d2","g8f6"});
    CHECK(goals(london, hanging).empty());
    auto retake = play({"d2d4","d7d5","c1f4","c8f5","e2e3","g8f6","g1f3","b8c6","c2c4","d5c4"});
    CHECK(goals(london, retake).at(0) == "f1c4");
    auto lostKnight = play({"d2d4","d7d5","c1f4","c8f5","e2e3","b8c6","c2c3","a7a6",
                            "g1f3","e7e6","f3h4","f5e4","f2f3","e4b1"});
    auto exchange = play({"d2d4","a7a6","c1f4","c7c5","e2e3","c5d4"});
    CHECK(goals(london, exchange).at(0) == "e3d4");
    auto sideline = play({"e2e4","c7c5","g1f3","d7d6","h2h3"});
    const auto& sicilian = *find(Slot::E4, "sicilian");
    CHECK(!lookup(sicilian, sideline) && !goals(sicilian, sideline).empty());

    auto stale = currentTicket();
    auto live = interrupt();
    CHECK(checkedOpening(stale, waiting, proposed, 100).empty());
    CHECK(checkedOpening(live, waiting, proposed, 0).empty());
    CHECK(checkedOpening(live, waiting, {"a8b8", "a1h7"}, 200).empty());
    CHECK(checkedOpening(live, chase, goals(london, chase), 250).empty()); // Qxh5
    CHECK(checkedOpening(live, hanging, {"e2e3","g1f3","c2c3"}, 250).empty());
    CHECK(checkedOpening(live, lostKnight, goals(london, lostKnight), 250).empty());
    CHECK(checkedOpening(live, retake, goals(london, retake), 350) == "f1c4");
    auto checked = play({"d2d4","e7e6","c1f4","f8b4"});
    CHECK(checkedOpening(live, checked, {"c2c3"}, 200).empty());
    auto attacked = play({"d2d4","e7e5"});
    CHECK(checkedOpening(live, attacked, {"c1f4"}, 200).empty());
    int accepted = 0;
    for (const auto& fen : {waiting, threat, exchange, attacked, black}) {
        const auto legalGoals = goals(fen == black ? kid : london, fen);
        auto uci = checkedOpening(live, fen, legalGoals, 350);
        if (uci.empty()) continue; // a tactical alternative can take priority
        CHECK(std::find(legalGoals.begin(), legalGoals.end(), uci) != legalGoals.end());
        std::string after;
        autoplay::Decision decision;
        CHECK(inspectMove(fen.c_str(), uci.c_str(), decision, after) && !decision.riskyExchange);
        if (fen == attacked) CHECK(uci == "d4e5");
        ++accepted;
    }
    CHECK(accepted >= 3);
    std::printf("Offline setup checks passed, including %d Stockfish-approved sidelines\n", accepted);
}

static void checkRepertoire() {
    using namespace autoplay::book;
    std::set<std::string> ids;
    const std::string start(autoplay::Initial);
    int count = 0;
    for (const auto& item : catalog) {
        CHECK(ids.insert(item.id).second && find(item.slot, item.id) == &item);
        CHECK(item.begin == count && item.end > count && item.end <= int(std::size(replies)));
        bool starts = false;
        for (; count < item.end; ++count) {
            const Reply& move = replies[count];
            std::string fen = std::string(move.position) + " 0 1", after;
            CHECK(lookup(item, fen) == &move && lookup(item, move.position) == &move);
            autoplay::Decision decision;
            CHECK(inspectMove(fen.c_str(), move.uci, decision, after));
            autoplay::Board board;
            CHECK(autoplay::readBoard(fen, board));
            starts |= item.slot == Slot::White ? fen == start : firstMove(board) == item.slot;
        }
        CHECK(starts);
    }
    CHECK(count == int(std::size(replies)));
    auto advance = [](const std::string& fen, const char *move) {
        autoplay::Decision decision;
        std::string after;
        CHECK(inspectMove(fen.c_str(), move, decision, after));
        return after;
    };
    auto expect = [](const Opening& item, const std::string& fen, std::string_view uci) {
        auto result = lookup(item, fen);
        CHECK(result && result->uci == uci);
    };
    const auto& london = *find(Slot::White, "london");
    const auto& italian = *find(Slot::White, "italian");
    const auto& sicilian = *find(Slot::E4, "sicilian");
    CHECK(!find(Slot::White, "sicilian") && !find(Slot::D4, "missing"));
    expect(london, start, "d2d4");
    expect(italian, start, "e2e4");
    auto d4 = advance(start, "d2d4"), e4 = advance(start, "e2e4");
    expect(london, advance(d4, "d7d5"), "c1f4");
    expect(london, advance(d4, "g8f6"), "c1f4");
    expect(london, advance(d4, "a7a6"), "c1f4");
    expect(london, advance(d4, "h7h6"), "c1f4");
    auto quiet = advance(advance(advance(d4, "d7d5"), "c1f4"), "g8f6");
    expect(london, advance(advance(quiet, "e2e3"), "b8c6"), "g1f3");
    CHECK(!lookup(sicilian, d4) && !lookup(london, e4) && !lookup(italian, advance(e4, "c7c5")));
    CHECK(!lookup(london, "bad fen"));
    expect(sicilian, e4, "c7c5");
    expect(sicilian, e4.substr(0, e4.find(" - ")) + " e3 0 1", "c7c5");
    CHECK(!lookup(sicilian, e4.substr(0, e4.find(" KQkq")) + " - - 0 1"));
    CHECK(!lookup(sicilian, e4.substr(0, e4.rfind(' ')) + " 11"));
    auto open = advance(advance(e4, "e7e5"), "g1f3");
    expect(italian, advance(open, "b8c6"), "f1c4");
    for (auto move : {"c7c5","g1f3","d7d6","d2d4","c5d4","f3d4","g8f6","b1c3"})
        e4 = advance(e4, move);
    expect(sicilian, e4, "b8c6");
    expect(*find(Slot::E4, "najdorf"), e4, "a7a6");
    expect(*find(Slot::E4, "dragon"), e4, "g7g6");
    std::printf("Verified %zu openings and %d legal book replies\n", ids.size(), count);
}

static void checkNative(const char *root, const Premove& plan) {
    // Independently enumerate every opponent response. A native premove
    // must be legal after exactly one, with precisely the expected result.
    char moves[256 * 6]{};
    int count = legalMoves(root, moves, 256);
    int matched = 0;
    autoplay::Decision info;
    std::string after, final;
    for (int i = 0; i < count; ++i) {
        CHECK(inspectMove(root, moves + i * 6, info, after));
        bool legal = inspectMove(after.c_str(), plan.move.c_str(), info, final);
        CHECK(legal == plan.matches(after));
        if (legal) {
            CHECK(plan.nativeResult == final);
            ++matched;
        }
    }
    CHECK(matched == 1);
    autoplay::NativePremove queue;
    CHECK(queue.begin(plan) && !queue.begin(plan));
    queue.sent = true;
    CHECK(!queue.begin(plan));
    auto combined = queue, declined = queue;
    CHECK(combined.advance(plan.nativeResult, 10) && !combined.attempted);
    CHECK(!declined.advance("different", 10) && !declined.attempted && !declined.fallbackAt);
    CHECK(!queue.advance(plan.position, 10) && queue.fallbackAt > 10);
    CHECK(queue.advance(plan.nativeResult, 10.1) && !queue.sent && !queue.fallbackAt);
    CHECK(!queue.advance(plan.nativeResult, 10.2));
}

static void checkPremoves() {
    const auto ticket = currentTicket();
    const auto expect = [&](const char *fen, const char *opponent, const char *reply, bool mate) {
        std::string after, final;
        autoplay::Decision move;
        CHECK(inspectMove(fen, opponent, move, after));
        auto plans = preparePremoves(ticket, fen);
        CHECK(plans.size() == 1 && plans[0].position == after && plans[0].move == reply);
        CHECK(inspectMove(after.c_str(), reply, move, final));
        CHECK(move.mateInOne == mate && plans[0].onlyReply == (move.legal == 1));
        checkNative(fen, plans[0]);
    };
    expect("7k/8/5K2/6Q1/8/8/8/8 b - - 0 40", "h8h7", "g5g7", true);
    expect("8/8/8/8/6q1/5k2/8/7K w - - 0 40", "h1h2", "g4g2", true);
    expect("4k3/8/8/4p3/3Q4/2P5/8/4K3 b - - 0 14", "e5d4", "c3d4", false);
    expect("4k3/8/2p5/3q4/4P3/8/8/4K3 w - - 0 14", "e4d5", "c6d5", false);
    expect("4k3/8/8/4p3/3P4/2P5/8/4K3 b - - 0 14", "e5d4", "c3d4", false);
    // Compare the same alternatives with different opening and middlegame limits.
    Lines f;
    f.count = 3;
    f.lines[0] = {"c2c3",true,false,40};
    f.lines[1] = {"c4d5",true,false,19};
    f.lines[2] = {"g5f6",true,false,12};
    for (auto& line : f.lines) line.depth = 9;
    CHECK(triggerRank(f,"c2c3",true)==0 && triggerRank(f,"c4d5",true)<0);
    CHECK(triggerRank(f,"c4d5",false)==1 && triggerRank(f,"g5f6",false)==2);
    f.lines[1].score = -200;
    CHECK(triggerRank(f,"c4d5",false)<0);
    f.lines[0].depth = 4;
    CHECK(triggerRank(f,"c2c3",false)<0);

    // Check both sides of a standard early exchange, including a check.
    autoplay::Decision q;
    std::string after, final;
    CHECK(inspectMove("rnbqkbnr/ppp2ppp/8/4p3/4P3/8/PPP2PPP/RNBQKBNR w KQkq - 0 4","d1d8",q,after));
    q.choices.onlyDefense = true;
    CHECK(q.queenTrade && q.givesCheck && autoplay::simpleReply(q));
    autoplay::Deadline delay;
    delay.plan(0,0,{autoplay::Pace::Natural,5,0},autoplay::difficulty(q),.5,.5,q,600,5,0);
    CHECK(delay.due < 1.1 && !delay.extraFraction);
    q.choices.lateChange = true;
    CHECK(!autoplay::simpleReply(q));
    q = {};
    CHECK(inspectMove(after.c_str(),"e8d8",q,final));
    q.recapture = true;
    CHECK(q.inCheck && q.takesQueen && autoplay::simpleReply(q));
    q.multipleCaptures = true;
    CHECK(!autoplay::simpleReply(q));
    // Both Italian screenshots, both colors of the bishop sacrifice, and
    // hanging a queen for a pawn should now produce no speculative gesture.
    for (const char *root : {
        "r1bqk1nr/ppp2pp1/2np3p/2b1p3/2B1P3/3P1N1P/PPP2PP1/RNBQK2R w KQkq - 0 6",
        "r1bqk2r/ppp2pp1/2np1n1p/2b1p3/2B1P3/3P1N1P/PPPN1PP1/R1BQK2R w KQkq - 2 7",
        "rnbq1rk1/pp3ppp/2pp1n2/8/2PPp3/2P1P1P1/P3NPBP/R1BQK2R w KQ - 0 9",
        "r1bqk2r/p3npbp/2p1p1p1/2ppP3/8/2PP1N2/PP3PPP/RNBQ1RK1 b kq - 0 9",
        "4k3/8/8/3q4/3P4/2P5/8/4K3 b - - 0 14",
        "4k3/8/2p5/3p4/3Q4/8/8/4K3 w - - 0 14"
    }) CHECK(preparePremoves(ticket, root).empty());
    // Keep safety coverage even for captures now excluded by prediction.
    // Reported Black positions and rank-reflected color swaps. Test the
    // actual successor's turn, rights, counters and legal recapture square.
    struct Example { const char *root, *capture, *allowed; };
    for (const auto& test : std::vector<Example>{
        {"r1bqk1nr/ppp2pp1/2np3p/2b1p3/2B1P3/3P1N1P/PPP2PP1/RNBQK2R w KQkq - 0 6", "f3e5", "d6e5 c6e5"},
        {"r1bqk2r/ppp2pp1/2np1n1p/2b1p3/2B1P3/3P1N1P/PPPN1PP1/R1BQK2R w KQkq - 2 7", "f3e5", "c6e5 d6e5"},
        {"rnbqkb1r/pp3ppp/2p1pn2/3p2B1/2PP4/2N5/PP2PPPP/R2QKBNR w KQkq - 0 5", "g5f6", "d8f6 g7f6"},
        {"rnbq1rk1/pp3ppp/2pp1n2/8/2PPp3/2P1P1P1/P3NPBP/R1BQK2R w KQ - 0 9", "g2e4", "f6e4"},
        {"rn1q1rk1/pp3ppp/2p2n2/3p3b/P1PPp3/2P1P1PP/4NPB1/R1BQ1RK1 w - - 1 12", "c4d5", "c6d5 f6d5 d8d5"},
        {"r2qkbnr/pp2pppp/2n5/2pp4/3P2b1/2P1PN2/PP3PPP/RNBQKB1R b KQkq - 0 5", "g4f3", "d1f3 g2f3"},
        {"r1bqk2r/p3npbp/2p1p1p1/2ppP3/8/2PP1N2/PP3PPP/RNBQ1RK1 b kq - 0 9", "g7e5", "f3e5"},
        {"r1bq1rk1/4npb1/2p1p1pp/p1ppP3/3P3B/2P2N2/PP3PPP/RN1Q1RK1 b - - 1 12", "c5d4", "c3d4 f3d4 d1d4"},
        {"4k3/8/8/4p3/3P4/2P1P3/8/4K3 b - - 0 14", "e5d4", "c3d4 e3d4"}
    }) {
        std::string after, final;
        autoplay::Decision move;
        CHECK(inspectMove(test.root, test.capture, move, after));
        int events = 0;
        auto plans = verifiedReplies(ticket, test.root, {test.capture}, [&](const Premoves& batch, const std::string& reason) {
            if (!batch.empty()) ++events;
            std::printf("%s: %s\n", test.capture, reason.c_str());
        });
        int hits = 0;
        for (const auto& plan : plans) {
            if (!plan.matches(after)) continue;
            CHECK(!plan.matches(test.root) && !plan.matches(after + "0"));
            CHECK(plan.matches(after.substr(0,after.rfind(' ',after.rfind(' ')-1))));
            CHECK(std::string(test.allowed).find(plan.move) != std::string::npos);
            CHECK(inspectMove(after.c_str(), plan.move.c_str(), move, final) && move.capture && !move.riskyExchange);
            checkNative(test.root, plan);
            if (std::string(test.capture) == "f3e5") CHECK(plans.front().move == plan.move);
            ++hits;
        }
        CHECK(events > 0 && hits == 1);
    }
    // After ...d5 a knight could take d5, but exd6 e.p. could also
    // remove d5, allowing an unintended quiet Rd5. Keep that plan local.
    const char *ep = "7k/8/8/r2pP3/5N2/8/8/7K w - d6 0 15";
    auto unsafe = verifiedReplies(ticket, ep, {"f4d5"});
    CHECK(!unsafe.empty() && unsafe.front().move == "a5d5" && unsafe.front().nativeResult.empty());
    autoplay::NativePremove queue;
    CHECK(!queue.begin(unsafe.front()));
    for (const char *fen : {
        "invalid", "7k/8/5K2/6Q1/8/8/p7/8 b - - 0 40", // Kh7 isn't forced
        "7k/6Q1/5K2/8/8/8/8/8 b - - 1 41", // game over
        "4k3/8/8/2p1p3/3P4/2P5/8/4K3 b - - 0 14", // two attackers
        "2r1k3/8/8/4p3/3P4/2P5/8/2K5 b - - 0 14", // pinned defender
        "4k3/6b1/8/4p3/3P4/8/8/3QK3 b - - 0 14", // discovered bishop wins queen
        "7k/8/5K2/4p1Q1/3P4/2P5/8/8 b - - 0 14", // retaking misses mate
        "4k3/8/8/8/3pP3/8/5P2/4K3 b - e3 0 14", // en passant
        "4k3/8/8/8/8/8/4p3/2KR4 b - - 0 14" // promotion capture
    }) CHECK(preparePremoves(ticket, fen).empty());
    interrupt();
    CHECK(preparePremoves(ticket, "7k/8/5K2/6Q1/8/8/8/8 b - - 0 40").empty());
    std::puts("Conditional premoves, tactical exclusions and stale-ticket cancellation passed");
}

static void checkPositionScore() {
    // The material badge is +1 for Black. White has 26.Qf8+ Rxf8 27.Rxf8#.
    const std::string position = "r6k/1p3Qpp/pqp5/8/3Pp3/8/PP4PP/5RK1 w - - 6 26";
    std::string check, recapture, mate;
    autoplay::Decision facts;
    CHECK(inspectMove(position.c_str(), "f7f8", facts, check));
    CHECK(inspectMove(check.c_str(), "a8f8", facts, recapture));
    CHECK(inspectMove(recapture.c_str(), "f1f8", facts, mate) && facts.mateInOne);
    const auto t = currentTicket();
    CHECK(evaluatePosition(t, recapture, false).whiteMate == 1);
    CHECK(evaluatePosition(t, "6k1/5rpp/8/8/8/8/6PP/7K b - - 0 1", false).whiteMate == -1);
    CHECK(!evaluatePosition(t, mate, false).available);
    CHECK(!evaluatePosition(t, "7k/5Q2/6K1/8/8/8/8/8 b - - 0 5", true).available);
    CHECK(!evaluatePosition(t, "invalid", false).available);
    // A previous low-skill search must not constrain the score.
    CHECK(search(t, position, 4, 600, 4, 0).count);
    for (bool refine : {false,true}) {
        auto score = evaluatePosition(t, position, refine);
        CHECK(score.available && score.whiteMate == 2 && score.whitePawns == 0);
        auto forced = evaluatePosition(t, check, refine);
        CHECK(forced.available && forced.whiteMate == 1);
        auto quiet = evaluatePosition(t, "4k3/8/8/8/8/8/4Q3/6K1 b - - 0 1", refine);
        CHECK(quiet.available && (quiet.whitePawns > 0 || quiet.whiteMate > 0));
    }
    interrupt();
    CHECK(!evaluatePosition(t, recapture, false).available);
    CHECK(!evaluatePosition(t, position, true).available);
    std::puts("Stockfish bar: M2 to M1, Black mate, orientation, terminal and stale positions passed");
}

int main() {
    CHECK(currentTicket() != 0); // zero is reserved for an idle player search
    const std::string start(autoplay::Initial);
    CHECK(!validPosition(nullptr));
    CHECK(!validPosition("8/8/8/8/8/8/8/k6K b q - 0 1"));
    CHECK(!validPosition("8/8/8/8/8/8/8/kK6 w - - 0 1"));
    CHECK(validPosition(start.c_str()));
    checkPositionScore();
    checkRepertoire();
    checkOpeningPlans();
    checkSnapshots();
    checkGrades();
    checkPremoves();
    {
        const char *position = "4k3/5p2/8/8/2B5/8/8/4K3 w - - 0 16";
        autoplay::Decision move;
        std::string after;
        CHECK(inspectMove(position, "c4f7", move, after));
        CHECK(move.riskyExchange && move.givesCheck && move.capture);
        CHECK(autoplay::difficulty(move) >= autoplay::Difficulty::Complex);
        CHECK(inspectMove(position, "c4b5", move, after));
        CHECK(!move.riskyExchange && move.givesCheck && !move.capture);
    }
    CHECK(decodeHistory(start.c_str(), "").position == start);
    auto opening = decodeHistory(start.c_str(), "mC0Kgv5Q");
    CHECK(opening.moves == "e2e4 e7e5 g1f3 b8c6 ");
    CHECK(opening.position == "r1bqkbnr/pppp1ppp/2n5/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R w KQkq - 2 3");
    for (auto invalid : {"m", "mC0", "mC0Kg%", "mCmd", "mC0Kgv5Qee", "mE", "m{", "mCmC"})
        CHECK(decodeHistory(start.c_str(), invalid).position.empty());
    for (auto castle : {"eh", "eg"})
        CHECK(decodeHistory("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", castle).moves == "e1g1 ");
    CHECK(decodeHistory("4k3/6P1/8/8/8/8/8/4K3 w - - 0 32", "2^").moves == "g7g8n ");
    CHECK(decodeHistory("4k3/8/8/8/8/8/1p6/4K3 b - - 0 32", "j~").moves == "b2b1q ");
    CHECK(decodeHistory("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 30", "KR").moves == "e5d6 ");
    char moves[256 * 6];
    CHECK(legalMoves(start.c_str(), moves, 256) == 20);
    autoplay::Decision d;
    std::string after;
    CHECK(!inspectMove(start.c_str(), "a2a5", d, after));
    CHECK(inspectMove(start.c_str(), "e2e4", d, after));
    CHECK(d.familiar);
    CHECK(d.pieces == 32 && d.legal == 20 && !d.inCheck && !d.capture);
    auto placement = after.substr(0, after.find(' '));
    std::string played;
    CHECK(nextPosition(start.c_str(), placement.c_str(), false, &played) == after);
    CHECK(played == "e2e4");
    CHECK(nextPosition(start.c_str(), "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR", true) ==
          "rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 2");
    CHECK(nextPosition(start.c_str(), "8/8/8/8/8/8/8/8").empty());
    CHECK(inspectMove("4k3/8/8/8/8/8/8/R3K2R w KQ - 0 1", "e1g1", d, after));
    CHECK(d.castle && after.find("R4RK1 b - - 1 1") != std::string::npos);
    CHECK(inspectMove("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 30", "e5d6", d, after));
    CHECK(d.capture && after == "4k3/8/3P4/8/8/8/8/4K3 b - - 0 30");
    CHECK(inspectMove("4k3/6P1/8/8/8/8/8/4K3 w - - 0 32", "g7g8n", d, after));
    CHECK(d.promotion && after == "4k1N1/8/8/8/8/8/8/4K3 b - - 0 32");
    CHECK(inspectMove("k7/2Q5/2K5/8/8/8/8/8 w - - 0 36","c7b7", d, after));
    CHECK(d.givesCheck && d.mateInOne && legalMoves(after.c_str(), moves, 256) == 0);

    // Same London position via two orders. The bishop move is familiar,
    // but that does not make an arbitrary move here routine.
    for (auto line : {std::vector<const char *>{"d2d4", "d7d5", "g1f3", "g8f6"},
                      std::vector<const char *>{"g1f3", "g8f6", "d2d4", "d7d5"}}) {
        auto fen = start;
        for (auto move : line) {
            CHECK(inspectMove(fen.c_str(), move, d, after));
            fen = after;
        }
        CHECK(inspectMove(fen.c_str(), "c1f4", d, after) && d.familiar);
        CHECK(autoplay::difficulty(d) == autoplay::Difficulty::Routine);
        CHECK(inspectMove(fen.c_str(), "h2h4", d, after) && !d.familiar);
    }
    // Bxh7+ gives up a bishop for a pawn. SEE flags the stake, not soundness.
    CHECK(inspectMove("6k1/7p/8/8/8/3B4/8/4K3 w - - 0 16", "d3h7", d, after));
    CHECK(d.riskyExchange && d.materialOffer && d.offeredToCapture && autoplay::difficulty(d) == autoplay::Difficulty::Critical);
    CHECK(inspectMove("4k3/8/8/3p4/2P1P3/8/8/4K3 w - - 0 18", "c4d5", d, after));
    CHECK(d.multipleCaptures && !d.materialOffer);
    CHECK(inspectMove("4k3/8/8/3p4/2P5/8/8/4K3 w - - 0 18", "c4d5", d, after));
    CHECK(!d.multipleCaptures);

    const auto startTime = steady_clock::now();
    for (int elo : {3500, 1000, 1750, 2600}) {
        auto result = search(currentTicket(), start, 8, elo, 3, 0);
        CHECK(result.count == 3);
        std::set<std::string> unique;
        for (int k = 0; k < result.count; ++k) {
            CHECK(result.lines[k].hasScore);
            CHECK(unique.insert(result.lines[k].move).second);
            CHECK(inspectMove(start.c_str(), result.lines[k].move, d, after));
        }
    }
    auto t = steady_clock::now();
    auto fast = search(currentTicket(), start, 30, 3500, 3, 100);
    auto ms = duration_cast<milliseconds>(steady_clock::now() - t).count();
    CHECK(fast.count > 0 && fast.count <= 3 && ms < 1500);
    auto old = currentTicket();
    auto background = std::async(std::launch::async, [&]{ return search(old, start, 30, 3500, 2, 5000); });
    CHECK(background.wait_for(milliseconds(50)) == std::future_status::timeout);
    auto next = interrupt();
    CHECK(background.wait_for(seconds(2)) == std::future_status::ready);
    CHECK(background.get().count == 0);
    CHECK(search(old, start, 8, 3500, 1, 0).count == 0);
    CHECK(search(next, start, 8, 3500, 1, 0).count == 1);
    auto turn = interrupt();
    auto running = std::async(std::launch::async, [&]{ return search(turn, start, 32, 3500, 3, 5000, true); });
    CHECK(running.wait_for(milliseconds(80)) == std::future_status::timeout);
    CHECK(!finishPlayerSearch(next));
    CHECK(finishPlayerSearch(turn));
    CHECK(running.wait_for(seconds(1)) == std::future_status::ready);
    auto early = running.get();
    CHECK(currentTicket() == turn && early.count);
    for (int k = 0; k < early.count; ++k)
        CHECK(inspectMove(start.c_str(), early.lines[k].move, d, after));
    CHECK(!finishPlayerSearch(turn));
    auto grading = std::async(std::launch::async, [&]{ return search(turn, start, 32, 3500, 2, 200); });
    CHECK(grading.wait_for(milliseconds(30)) == std::future_status::timeout);
    CHECK(!finishPlayerSearch(turn));
    CHECK(grading.get().count);
    auto duration = duration_cast<milliseconds>(steady_clock::now() - startTime).count();
    std::printf("Stockfish 18 move validation, MultiPV, timed search (%lld ms) and interruption passed in %lld ms\n",
                (long long)ms, (long long)duration);
}
