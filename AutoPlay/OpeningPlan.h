#pragma once

#include "Repertoire.h"
#include <vector>

namespace autoplay::book {

// This layer proposes development goals, never authorizes a move. The engine
// checks legality, exchanges and the cost of following a plan on this board.
using Candidates = std::vector<std::string>;

inline Candidates candidates(const Opening& opening, const Board& b) {
    Candidates result;
    if (b.turn != (opening.slot != Slot::White) || b.moveNumber > 10 || b.pieces < 26) return result;
    const auto at = [&](const char *name) { return b.squares[square(name[0], name[1])]; };
    if (b.turn ? (at("e8") != 'k' && at("g8") != 'k') :
                 (at("e1") != 'K' && at("g1") != 'K')) return {};
    auto add = [&](const char *uci, char piece) {
        if (at(uci) != piece || color(at(uci + 2)) == b.turn) return;
        if (std::find(result.begin(), result.end(), uci) == result.end()) result.emplace_back(uci);
    };
    Board start;
    readBoard(Initial, start);
    auto develop = [&](std::initializer_list<const char *> goals) {
        for (auto uci : goals) {
            // A rook or queen now occupying a knight's home square is not
            // an undeveloped knight. Keep quiet goals and captures separate.
            char piece = start.squares[square(uci[0], uci[1])];
            if (piece && !at(uci + 2)) add(uci, piece);
        }
    };
    const std::string_view id(opening.id);
    if (id == "london" || id == "jobava" || id == "colle") {
        if (at("d4") == 'p' && at("d2") != 'P') {
            add("e3d4", 'P');
            add("c3d4", 'P');
            add("f3d4", 'N');
            add("d1d4", 'Q');
            return result;
        }
        if (at("d4") != 'P' || at("c4") == 'P' || at("e4") == 'P') return result;
        if (id == "colle") {
            develop({"g1f3", "e2e3", "f1d3", "e1g1", "b2b3", "c1b2", "b1d2", "c2c3"});
            return result;
        }
        // A central exchange can leave the c-pawn to be recovered on c4.
        // Developing to d2 first can cut the queen off from the center.
        if (at("c4") == 'p' && at("c2") != 'P' && at("c3") != 'P') {
            add("f1c4", 'B');
            add("d3c4", 'B');
            add("e2c4", 'B');
            add("d2c4", 'N');
            add("b3c4", 'P');
            return result;
        }
        if (at("g3") == 'b') add("h2g3", 'P');
        if (at("f4") == 'b') add("e3f4", 'P');
        if (at("d3") == 'b') {
            add("d1d3", 'Q');
            add("c2d3", 'P');
        }
        if (at("e5") == 'p') add("d4e5", 'P');
        // Keep the bishop outside the pawn chain. A flank move can be
        // ignored, but attacks on b2 and the f4 bishop deserve a reply.
        if (at("b6") == 'q' && at("b2") == 'P' && !at("b5") && !at("b4") && !at("b3") &&
            at("c1") != 'B') {
            // After Qd3 the usual defenses from d1 are gone. Re-evaluate
            // instead of pushing b3 or ignoring a direct threat to b2.
            if (at("d1") != 'Q') return result;
            develop({"d1b3", "d1c1", "b2b3"});
        }
        if (at("f4") == 'B' && (at("d6") == 'b' || at("h5") == 'n' || at("g5") == 'p')) {
            add("f4g3", 'B');
            if (at("d6") == 'b') add("f4d6", 'B');
            if (at("g5") == 'p') add("f4g5", 'B');
        }
        if (id == "jobava") develop({"b1c3"});
        if (at("c1") == 'B') {
            if (at("e2") != 'P') return result;
            develop({"c1f4", "g1f3"});
            return result;
        }
        if (at("b4") == 'n' && at("c2") == 'P') develop({"c2c3", "b1a3"});
        develop({"e2e3"});
        if (id == "london" && at("c5") == 'p') develop({"c2c3"});
        develop({"g1f3"});
        if (id == "london") develop({"c2c3", "b1d2"});
        develop({"f1d3", "e1g1", "f1e2"});
        return result;
    }
    if (id == "italian") {
        if (at("e4") == 'P' && at("e5") == 'p')
            develop({"g1f3", "f1c4", "d2d3", "e1g1", "c2c3", "b1d2"});
        return result;
    }
    if (id == "kia" && at("f3") == 'N') {
        develop({"g2g3", "f1g2", "e1g1", "d2d3", "b1d2", "e2e4", "c2c3"});
        return result;
    }
    if (id == "catalan" && at("d4") == 'P') {
        develop({"c2c4", "g2g3", "f1g2", "g1f3", "e1g1", "d1c2"});
        return result;
    }
    if ((id == "kid" || id == "anglo-indian" || id == "pirc" || id == "modern") &&
        (at("f6") == 'n' || at("g6") == 'p' || at("d6") == 'p')) {
        if (id == "modern") develop({"f8g7", "d7d6"});
        develop({"g8f6", "g7g6", "f8g7", "d7d6", "e8g8", "b8d7", "e7e5"});
        return result;
    }
    if ((id == "slav" || id == "semi-slav" || id == "qgd" ||
         id == "anglo-slav" || id == "reti-slav") && (at("d5") == 'p' || at("c6") == 'p')) {
        if (at("d5") == 'P') {
            add("c6d5", 'p');
            add("e6d5", 'p');
            add("f6d5", 'n');
            return result;
        }
        develop({"d7d5"});
        if (id != "qgd") develop({"c7c6"});
        if (id != "qgd" && id != "semi-slav") develop({"g8f6", "c8f5"});
        develop({"e7e6", "g8f6", "b8d7", "f8e7", "e8g8"});
        return result;
    }

    // For line-based openings keep our entire formation, material, castling
    // rights and both sides' central pawn structure. Permit a different
    // opponent development square or up to two peripheral pawn differences.
    // Do not transplant captures, checks or gambits from a different board.
    int distance = 5;
    for (int i = opening.begin; i < opening.end; ++i) {
        const auto& reply = replies[i];
        if (at(reply.uci + 2) || std::string_view(reply.san).find_first_of("x+#=") != std::string_view::npos)
            continue;
        Board ref;
        if (!readBoard(reply.position, ref) || ref.pieces != b.pieces ||
            ref.castling != b.castling || ref.enPassant != b.enPassant) continue;
        int diff = 0;
        for (int sq = 0; sq < 64; ++sq) {
            const char a = b.squares[sq], z = ref.squares[sq];
            if (a == z) continue;
            const char pawn = b.turn ? 'P' : 'p';
            if (color(a) == b.turn || color(z) == b.turn ||
                ((a == pawn || z == pawn) && sq % 8 >= 2 && sq % 8 <= 5)) {
                diff = 6;
                break;
            }
            if (++diff > distance) break;
        }
        if (diff >= 5 || diff > distance) continue;
        if (diff < distance) {
            result.clear();
            distance = diff;
        }
        if (std::find(result.begin(), result.end(), reply.uci) == result.end())
            result.emplace_back(reply.uci);
    }
    return result;
}

} // namespace autoplay::book
