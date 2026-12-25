#include "StockfishBridge.h"
#include "AutoPlay/Position.h"

#include <algorithm>
#include <atomic>
#include <cstring>
#include <deque>
#include <memory>
#include <mutex>
#include <sstream>
#include "sf/src/engine.h"
#include "sf/src/movegen.h"
#include "sf/src/tune.h"
#include "sf/src/uci.h"

namespace chess {
namespace {
using namespace Stockfish;

void initRules() {
    static std::once_flag once;
    std::call_once(once, [] {
        Bitboards::init();
        Position::init();
    });
}

bool load(Position& pos, StateInfo& state, const char *fen) {
    autoplay::Board board;
    if (!fen || !autoplay::readBoard(fen, board)) return false;
    initRules();
    pos.set(fen, false, &state);
    Color us = pos.side_to_move();
    return !(pos.attackers_to(pos.square<KING>(~us)) & pos.pieces(us));
}

// Zero denotes an idle player search. The initial search needs a live ticket too.
std::atomic<Ticket> generation{1};
std::mutex activeLock;
Engine *active = nullptr;
Ticket activePlayer = 0;

class Searcher {
    Engine engine;
    Lines result, completed;
    int exactCount = 0;
    std::string lastBest;
    int lastDepth = 0;
    int lastChangeDepth = 0;
    int changes = 0;
    int wanted = 1;

    void option(const std::string& name, const std::string& value) {
        std::istringstream input("name " + name + " value " + value);
        engine.get_options().setoption(input);
    }

    void update(const Engine::InfoFull& info) {
        if (info.multiPV < 1 || info.multiPV > size_t(wanted)) return;
        auto move = info.pv.substr(0, info.pv.find(' '));
        if (!autoplay::validMove(move)) return;
        int i = int(info.multiPV - 1);
        auto& line = result.lines[i];
        line = {};
        std::copy(move.begin(), move.end(), line.move);
        if (!i && info.depth >= 4 && info.depth > lastDepth) {
            if (!lastBest.empty() && lastBest != move) {
                ++changes;
                lastChangeDepth = info.depth;
            }
            lastBest = move;
            lastDepth = info.depth;
        }
        line.changes = changes;
        line.depth = info.depth;
        line.lateChange = lastChangeDepth >= 8 && lastDepth - lastChangeDepth <= 2;
        line.hasScore = true;
        if (info.score.is<Score::Mate>()) {
            int plies = info.score.get<Score::Mate>().plies;
            line.isMate = true;
            line.score = (plies + (plies > 0)) / 2;
        } else if (info.score.is<Score::Tablebase>()) {
            auto tb = info.score.get<Score::Tablebase>();
            line.score = (tb.win ? 20000 : -20000) - tb.plies;
        } else {
            line.score = info.score.get<Score::InternalUnits>().value;
        }
        result.count = std::max(result.count, i + 1);
        // A timeout can mix PV 1 from depth N with older or bounded scores
        // for its alternatives. Only use a complete iteration for comparisons.
        if (i == 0) exactCount = 0;
        if (i == exactCount && line.depth == result.lines[0].depth && info.bound.empty()) {
            ++exactCount;
            if (exactCount == wanted) completed = result;
        }
    }

public:
    Searcher() {
        Tune::init(engine.get_options());
        engine.set_on_iter([](const auto&) {});
        engine.set_on_verify_networks([](auto) {});
        engine.set_on_update_no_moves([](const auto&) {});
        engine.set_on_update_full([this](const auto& info) { update(info); });
        engine.set_on_bestmove([this](std::string_view best, std::string_view) {
            if (!result.count && autoplay::validMove(best)) {
                std::copy(best.begin(), best.end(), result.lines[0].move);
                result.count = 1;
            }
        });
    }

    Lines run(Ticket ticket, const std::string& fen, int depth, int elo, int multipv, int maxMillis,
              bool player, bool completedOnly, const std::vector<std::string>& roots = {}) {
        if (ticket != generation.load()) return {};
        result = completed = {};
        exactCount = 0;
        lastBest.clear();
        lastDepth = lastChangeDepth = changes = 0;
        wanted = std::clamp(multipv, 1, int(result.lines.size()));
        option("Skill Level", std::to_string(elo < 1320 ? std::clamp((elo - 400) * 8 / 919, 0, 8) : 20));
        const bool limited = elo >= 1320 && elo < 3190;
        option("UCI_LimitStrength", limited ? "true" : "false");
        if (limited) option("UCI_Elo", std::to_string(elo));
        option("MultiPV", std::to_string(wanted));
        engine.set_position(fen, {});
        Search::LimitsType limits;
        limits.searchmoves = roots;
        limits.depth = std::clamp(depth, 1, 32);
        limits.movetime = std::max(0, maxMillis);
        limits.startTime = Stockfish::now();
        engine.go(limits);
        {
            std::lock_guard<std::mutex> guard(activeLock);
            active = &engine;
            activePlayer = player ? ticket : 0;
            if (ticket != generation.load()) engine.stop();
        }
        engine.wait_for_search_finished();
        {
            std::lock_guard<std::mutex> guard(activeLock);
            active = nullptr;
            activePlayer = 0;
        }
        if (ticket != generation.load()) return {};
        // A time limit can cut off a multi-PV update partway through. Only
        // return distinct, populated lines in engine order.
        if (completedOnly) return completed;
        Lines unique;
        for (int i = 0; i < result.count; ++i) {
            auto& line = result.lines[i];
            if (!line.move[0]) continue;
            bool duplicate = false;
            for (int j = 0; j < unique.count; ++j)
                duplicate |= !std::strcmp(line.move, unique.lines[j].move);
            if (!duplicate) unique.lines[unique.count++] = line;
        }
        return unique;
    }
};
} // namespace

bool validPosition(const char *fen) {
    Position pos;
    StateInfo state;
    return load(pos, state, fen);
}

int legalMoves(const char *fen, char *out, int maxMoves) {
    Position pos;
    StateInfo state;
    if (!out || maxMoves <= 0 || !load(pos, state, fen)) return 0;
    int n = 0;
    for (auto move : MoveList<LEGAL>(pos)) {
        if (n == maxMoves) break;
        std::string uci = UCIEngine::move(move, false);
        std::memcpy(out + n++ * 6, uci.c_str(), uci.size() + 1);
    }
    return n;
}

// FNV-1a of the first four FEN fields plus the proposed UCI move. The key
// neither selects a move nor authorizes it. Legality is checked separately.
static bool familiar(const Position& pos, const char *uci) {
    static constexpr std::uint64_t keys[] = {
#include "AutoPlay/OpeningKeys.inc"
    };
    std::string state = pos.fen();
    state.resize(state.rfind(' ', state.rfind(' ') - 1) + 1);
    state += uci;
    std::uint64_t key = 14695981039346656037ULL;
    for (unsigned char c : state) key = (key ^ c) * 1099511628211ULL;
    return std::binary_search(std::begin(keys), std::end(keys), key);
}

bool inspectMove(const char *fen, const char *uci, autoplay::Decision& d, std::string& after) {
    Position pos;
    StateInfo state, next;
    if (!uci || !autoplay::validMove(uci) || !load(pos, state, fen)) return false;
    const MoveList<LEGAL> moves(pos);
    for (auto move : moves) {
        if (UCIEngine::move(move, false) != uci) continue;
        d.legal = int(moves.size());
        d.inCheck = bool(pos.checkers());
        d.givesCheck = pos.gives_check(move);
        d.pieces = pos.count<ALL_PIECES>();
        d.moveNumber = pos.game_ply() / 2 + 1;
        d.capture = pos.capture(move);
        d.takesQueen = d.capture && type_of(pos.piece_on(move.to_sq())) == QUEEN;
        const bool queenExchange = d.takesQueen && type_of(pos.piece_on(move.from_sq())) == QUEEN;
        d.castle = move.type_of() == CASTLING;
        d.promotion = move.type_of() == PROMOTION;
        // Static exchange evaluation is local to the destination square.
        // A loss of more than a pawn warrants thought even in a winning line.
        d.riskyExchange = !pos.see_ge(move, -PawnValue);
        d.materialOffer = d.riskyExchange && !pos.see_ge(move, -2 * PawnValue);
        d.familiar = d.moveNumber <= 10 && !d.inCheck && !d.givesCheck && !d.capture &&
                     !d.promotion && familiar(pos, uci);
        d.multipleCaptures = false;
        if (d.capture) {
            for (Move other : moves) {
                if (other.to_sq() == move.to_sq() && other.from_sq() != move.from_sq()) {
                    d.multipleCaptures = true;
                    break;
                }
            }
        }
        pos.do_move(move, next);
        after = pos.fen();
        d.mateInOne = false;
        d.offeredToCapture = false;
        if (d.givesCheck || d.riskyExchange || queenExchange) {
            const MoveList<LEGAL> replies(pos);
            d.mateInOne = d.givesCheck && !replies.size();
            for (Move reply : replies)
                if (pos.capture(reply) && reply.to_sq() == move.to_sq()) d.offeredToCapture = true;
        }
        d.queenTrade = queenExchange && d.offeredToCapture;
        return true;
    }
    return false;
}

History decodeHistory(const char *start, const char *encoded) {
    if (!encoded) return {};
    constexpr std::string_view alphabet =
        "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!?{~}(^)[_]@#$";
    constexpr std::string_view promotions = "qnrb";
    const std::string_view text(encoded);
    if (text.size() % 2 || text.size() > 32768) return {};
    Position pos;
    std::deque<StateInfo> states(1);
    if (!load(pos, states.front(), start)) return {};
    History result;
    result.moves.reserve(text.size() * 3);
    for (size_t i = 0; i < text.size(); i += 2) {
        size_t from = alphabet.find(text[i]), to = alphabet.find(text[i + 1]);
        if (from >= 64 || to == alphabet.npos) return {};
        char promote = 0;
        if (to >= 64) {
            int file = int(from % 8) + int((to - 64) % 3) - 1;
            if (file < 0 || file > 7 || (from / 8 != 6 && from / 8 != 1)) return {};
            promote = promotions[(to - 64) / 3];
            to = (from / 8 == 6 ? 56 : 0) + file;
        }
        Move selected = Move::none();
        for (auto move : MoveList<LEGAL>(pos)) {
            if (size_t(move.from_sq()) != from) continue;
            const bool castle = move.type_of() == CASTLING;
            // Some move histories encode castling as king-to-rook.
            if (size_t(move.to_sq()) != to && !(castle &&
                to == (move.to_sq() > move.from_sq() ? from + 2 : from - 2))) continue;
            if (bool(promote) != (move.type_of() == PROMOTION)) continue;
            if (promote && UCIEngine::move(move, false).back() != promote) continue;
            selected = move;
            break;
        }
        if (selected == Move::none()) return {};
        result.moves += UCIEngine::move(selected, false);
        result.moves.push_back(' ');
        pos.do_move(selected, states.emplace_back());
    }
    result.position = pos.fen();
    return result;
}

std::string nextPosition(const char *previous, const char *placement, bool allowReply, std::string *playedMove) {
    if (playedMove) playedMove->clear();
    if (!placement) return {};
    Position pos;
    StateInfo state, first, second;
    if (!load(pos, state, previous)) return {};
    autoplay::Board target;
    if (!autoplay::readBoard(std::string(placement) + " w - - 0 1", target)) return {};
    // Comparing pieces directly is considerably cheaper than formatting a FEN
    // for every reply when a fast bot moved between successive UI samples.
    const auto matches = [&] {
        constexpr char pieces[] = " PNBRQK  pnbrqk";
        if (target.pieces != pos.count<ALL_PIECES>()) return false;
        for (int i = 0; i < 64; ++i) {
            Piece p = pos.piece_on(Square(i));
            if ((p == NO_PIECE ? 0 : pieces[int(p)]) != target.squares[i]) return false;
        }
        return true;
    };
    const MoveList<LEGAL> moves(pos);
    for (auto move : moves) {
        pos.do_move(move, first);
        if (matches()) {
            if (playedMove) *playedMove = UCIEngine::move(move, false);
            return pos.fen();
        }
        pos.undo_move(move);
    }
    if (allowReply) {
        for (auto move : moves) {
            pos.do_move(move, first);
            for (auto reply : MoveList<LEGAL>(pos)) {
                pos.do_move(reply, second);
                if (matches()) return pos.fen();
                pos.undo_move(reply);
            }
            pos.undo_move(move);
        }
    }
    return {};
}

Ticket currentTicket() { return generation.load(); }

Ticket interrupt() {
    std::lock_guard<std::mutex> guard(activeLock);
    auto next = ++generation;
    if (active) active->stop();
    return next;
}

bool finishPlayerSearch(Ticket ticket) {
    std::lock_guard<std::mutex> guard(activeLock);
    if (!active || !ticket || ticket != activePlayer || ticket != generation.load()) return false;
    active->stop();
    return true;
}

static Searcher& worker() {
    // NNUE loading only happens on the search queue. UI validation only needs
    // the small bitboard tables, even when the primary engine is Maia.
    static auto instance = std::make_unique<Searcher>();
    return *instance;
}

Lines search(Ticket ticket, const std::string& fen, int depth, int elo, int multipv, int maxMillis, bool player, bool completedOnly) {
    if (ticket != currentTicket() || !validPosition(fen.c_str())) return {};
    return worker().run(ticket, fen, depth, elo, multipv, maxMillis, player, completedOnly);
}

Lines review(Ticket ticket, const std::string& fen, int depth, int maxMillis) {
    char moves[3 * 6]{};
    const int count = legalMoves(fen.c_str(), moves, 3);
    return count ? search(ticket, fen, depth, 3500, count, maxMillis, false, true) : Lines{};
}

static Move mateInOne(Position& pos, const MoveList<LEGAL>& replies) {
    for (Move reply : replies) {
        if (!pos.gives_check(reply)) continue;
        StateInfo next;
        pos.do_move(reply, next);
        bool mate = !MoveList<LEGAL>(pos).size();
        pos.undo_move(reply);
        if (mate) return reply;
    }
    return Move::none();
}

// A safe destination alone does not make a quiet move safe. For instance a
// bishop can develop to d3 while a queen on b6 is attacking an undefended b2.
static bool concedesMaterial(Position& pos, Move goal) {
    StateInfo child;
    pos.do_move(goal, child);
    bool loose = false;
    for (Move reply : MoveList<LEGAL>(pos)) {
        if (pos.capture(reply) && pos.see_ge(reply, PawnValue)) {
            loose = true;
            break;
        }
    }
    pos.undo_move(goal);
    return loose;
}

std::string checkedOpening(Ticket ticket, const std::string& fen,
                           const std::vector<std::string>& candidates, int maxMillis) {
    Position pos;
    StateInfo state;
    if (ticket != currentTicket() || candidates.empty() || maxMillis < 30 ||
        !load(pos, state, fen.c_str()) || pos.checkers() || pos.game_ply() >= 20 ||
        pos.count<ALL_PIECES>() < 26) return {};
    const MoveList<LEGAL> moves(pos);
    if (moves.size() < 2 || mateInOne(pos, moves) != Move::none()) return {};
    std::vector<std::string> roots;
    for (const auto& candidate : candidates) {
        Move m = UCIEngine::to_move(pos, candidate);
        if (m == Move::none() || !moves.contains(m) || m.type_of() == PROMOTION ||
            !pos.see_ge(m, 0) || std::find(roots.begin(), roots.end(), candidate) != roots.end() ||
            (!pos.capture(m) && concedesMaterial(pos, m))) continue;
        roots.emplace_back(candidate);
        if (roots.size() == 4) break;
    }
    if (roots.empty()) return {};
    // Include a genuinely unrestricted alternative, even when none of the
    // development moves would have made it into an ordinary top-three list.
    const auto started = Stockfish::now();
    const auto best = search(ticket, fen, 12, 3500, 1, maxMillis * 2 / 5, false, true);
    const auto& first = best.lines[0];
    if (ticket != currentTicket() || !best.count || !first.hasScore || first.depth < 7 ||
        first.isMate) return {};
    if (roots.front() == first.move) return roots.front();
    const auto wanted = roots.size();
    const bool bestInPlan = std::find(roots.begin(), roots.end(), first.move) != roots.end();
    const Move leader = UCIEngine::to_move(pos, first.move);
    if (leader == Move::none()) return {};
    // A clear material win, an exposed king or a seriously inferior position
    // needs the normal engine decision. Don't trade it for a familiar shape.
    const auto left = maxMillis - (Stockfish::now() - started);
    if (left < 10 || first.score < -120 || pos.gives_check(leader) ||
        (pos.capture(leader) && pos.see_ge(leader, PawnValue)))
        return bestInPlan ? first.move : std::string{};
    if (!bestInPlan) roots.emplace_back(first.move);
    // Only compare exact scores from one completed MultiPV depth. Avoid
    // subtracting child evaluations taken at different depths or perspectives.
    const auto lines = worker().run(ticket, fen, 11, 3500, int(roots.size()), int(left),
                                    false, true, roots);
    if (ticket != currentTicket()) return {};
    if (lines.count != int(roots.size()) || lines.lines[0].depth < 7)
        return bestInPlan ? first.move : std::string{};
    if (lines.lines[0].isMate) return {};
    for (size_t i = 0; i < wanted; ++i) {
        for (int j = 0; j < lines.count; ++j) {
            const auto& line = lines.lines[j];
            if (roots[i] != line.move || line.isMate || !line.hasScore) continue;
            if (lines.lines[0].score - line.score <= 35) return roots[i];
        }
    }
    return {};
}

PositionScore evaluatePosition(Ticket ticket, const std::string& fen, bool refine) {
    Position pos;
    StateInfo root;
    if (ticket != currentTicket() || !load(pos, root, fen.c_str())) return {};
    MoveList<LEGAL> moves(pos);
    if (!moves.size()) return {}; // No score to carry over into a result dialog.
    const int sign = pos.side_to_move() == WHITE ? 1 : -1;
    // Confirm immediate mates with Stockfish's legal generator, even before
    // NNUE finishes its first load. This also covers underpromotions.
    if (mateInOne(pos, moves) != Move::none())
        return ticket == currentTicket() ? PositionScore{true, 0, sign, 1} : PositionScore{};
    // Full skill, one principal variation and no UCI rating limit. Exclude
    // partial/bounded iterations when the time budget expires.
    auto result = search(ticket, fen, refine ? 18 : 11, 3500, 1, refine ? 230 : 25, false, true);
    if (!result.count || !result.lines[0].hasScore || ticket != currentTicket()) return {};
    const auto& line = result.lines[0];
    const int score = sign * line.score;
    if (line.isMate) return {true, 0, score, line.depth};
    return {true, score / 100., 0, line.depth};
}

static std::string notation(const Position& pos, Move m) {
    std::string uci = UCIEngine::move(m, false);
    if (!pos.capture(m) || m.type_of() != NORMAL) return uci;
    char piece = " PNBRQK"[type_of(pos.piece_on(m.from_sq()))];
    return std::string(1, piece == 'P' ? uci[0] : piece) + "x" + uci.substr(2);
}

// The host stores coordinates, not our condition. Prove that those
// coordinates cannot play a different move after any other legal reply.
// For example, en passant might remove the defending pawn and leave
// its square empty for a rook to slide onto without capturing anything.
static std::string nativeResult(const std::string& fen, Move trigger, Move reply, Position& after) {
    if (reply.type_of() != NORMAL) return {};
    Position root;
    StateInfo initial;
    if (!load(root, initial, fen.c_str())) return {};
    for (Move alternative : MoveList<LEGAL>(root)) {
        if (alternative == trigger) continue;
        StateInfo next;
        root.do_move(alternative, next);
        bool alsoLegal = MoveList<LEGAL>(root).contains(reply);
        root.undo_move(alternative);
        if (alsoLegal) return {};
    }
    StateInfo final;
    after.do_move(reply, final);
    auto result = after.fen();
    after.undo_move(reply);
    return result;
}

// Full-strength MultiPV is ordered from the opponent's perspective.
// Penalize lower ranks even when shallow evaluation scores bunch up.
int triggerRank(const Lines& forecast, std::string_view move, bool opening) {
    if (!forecast.count) return -1;
    const auto& best = forecast.lines[0];
    if (!best.hasScore || best.depth < 7 || best.isMate) return -1;
    for (int i = 0; i < std::min(forecast.count, opening ? 2 : 3); ++i) {
        const auto& line = forecast.lines[i];
        if (move != line.move || !line.hasScore || line.depth != best.depth || line.isMate) continue;
        int cost = best.score - line.score + i * 12;
        if (cost <= (opening ? 30 : 60)) return i;
    }
    return -1;
}

Premoves preparePremoves(Ticket ticket, const std::string& fen, const PlanUpdate& update) {
    Position pos;
    StateInfo root;
    if (ticket != currentTicket() || !load(pos, root, fen.c_str())) return {};
    const MoveList<LEGAL> moves(pos);
    const bool forced = moves.size() == 1;
    if (!forced && std::none_of(moves.begin(), moves.end(), [&](Move m) { return pos.capture(m); })) return {};
    if (forced) return verifiedReplies(ticket, fen, {UCIEngine::move(*moves.begin(), false)}, update);

    const bool opening = pos.game_ply() < 20;
    const Lines forecast = review(ticket, fen, 11, 85);
    if (ticket != currentTicket()) return {};
    // The first verified callback owns the native queue slot. Rank triggers
    // before publishing anything, independently of board orientation.
    std::vector<std::string> candidates;
    for (int i = 0; i < forecast.count; ++i) {
        const auto& line = forecast.lines[i];
        if (triggerRank(forecast, line.move, opening) != i) continue;
        for (Move m : moves)
            if (m.type_of() == NORMAL && pos.capture(m) && UCIEngine::move(m, false) == line.move &&
                pos.see_ge(m, 0)) candidates.emplace_back(line.move);
    }
    if (candidates.empty()) {
        if (update) update({}, "no likely capture");
        return {};
    }
    return verifiedReplies(ticket, fen, candidates, update);
}

Premoves verifiedReplies(Ticket ticket, const std::string& fen,
                         const std::vector<std::string>& triggers, const PlanUpdate& update) {
    Position pos;
    StateInfo root;
    if (ticket != currentTicket() || !load(pos, root, fen.c_str())) return {};
    const MoveList<LEGAL> moves(pos);
    const bool forced = moves.size() == 1;
    int captures[64]{};
    for (Move m : moves)
        if (pos.capture(m)) ++captures[m.to_sq()];
    Premoves plans;
    for (const auto& uci : triggers) {
        auto it = std::find_if(moves.begin(), moves.end(), [&](Move m) { return UCIEngine::move(m, false) == uci; });
        if (it == moves.end()) continue;
        Move m = *it;
        if (ticket != currentTicket()) return {};
        const std::string trigger = notation(pos, m);
        auto report = [&](const std::string& reason) {
            if (update && ticket == currentTicket()) update(plans, trigger + " " + reason);
        };
        const bool take = m.type_of() == NORMAL && pos.capture(m) && captures[m.to_sq()] == 1;
        StateInfo next;
        pos.do_move(m, next);
        const MoveList<LEGAL> replies(pos);
        auto queue = [&](Move reply) {
            plans.push_back({pos.fen(), UCIEngine::move(reply, false), replies.size() == 1,
                             notation(pos, reply), nativeResult(fen, m, reply, pos)});
            report("ready: " + plans.back().label);
        };
        if (forced && replies.size()) {
            Move reply = replies.size() == 1 ? *replies.begin() : mateInOne(pos, replies);
            if (reply != Move::none()) {
                queue(reply);
                return plans;
            }
        }
        if (take) {
            // Multiple *defenders* are fine. Rank all sound retakes against
            // the unrestricted best move, including tactics on other squares.
            std::vector<Move> candidates;
            for (Move reply : replies)
                if (reply.to_sq() == m.to_sq() && reply.type_of() == NORMAL &&
                    pos.capture(reply) && pos.see_ge(reply, 0)) candidates.push_back(reply);
            if (candidates.empty()) report("no safe exchange");
            else {
                auto result = review(ticket, pos.fen(), 11, 100);
                if (ticket != currentTicket()) return {};
                const auto& best = result.lines[0];
                if (!result.count || best.depth < 7) report("insufficient search depth");
                else {
                    Move selected = Move::none();
                    for (int i = 0; i < result.count && selected == Move::none(); ++i) {
                        const auto& line = result.lines[i];
                        // A quiet alternative can edge out a routine recapture
                        // by a few centipawns. Never trade away a forced mate.
                        if (best.isMate ? (best.score <= 0 || i != 0)
                                        : (line.isMate || best.score - line.score > 35)) continue;
                        for (Move reply : candidates)
                            if (UCIEngine::move(reply, false) == line.move) selected = reply;
                    }
                    if (selected == Move::none()) report("stronger alternative: " + std::string(best.move));
                    else queue(selected);
                }
            }
        }
        pos.undo_move(m);
    }
    return ticket == currentTicket() ? plans : Premoves{};
}
} // namespace chess
