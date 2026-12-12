// Feed legal positions from the PGN exporter's chess.js to the native board
// tracker. Generate a reproducible stream without network access or packages.
const { readFileSync } = require('node:fs');
const { join } = require('node:path');
const vm = require('node:vm');
const Chess = vm.runInNewContext(readFileSync(join(__dirname, '../../review/vendor/chess.js'), 'utf8') + '; Chess');
const count = Number(process.argv[2] || 12);
let seed = Number(process.argv[3] || 407);
const random = () => (seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296;
const alphabet = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789!?{~}(^)[_]@#$';
const square = s => (s.charCodeAt(0) - 97) + 8 * (Number(s[1]) - 1);

function play(game, fixed, position, maxPlies) {
    const board = new Chess(position);
    let history = '';
    for (let ply = 0; ply < maxPlies; ++ply) {
        const choices = board.moves({ verbose: true });
        if (!choices.length) break;
        // Occasionally prioritize captures to sample late endgames.
        const captures = choices.filter(m => m.captured);
        const pool = captures.length && random() < 0.18 ? captures : choices;
        const chosen = fixed[ply] ? choices.find(m => m.lan === fixed[ply]) : pool[Math.floor(random() * pool.length)];
        if (!chosen) throw new Error('Invalid test line at ' + board.fen());
        const from = square(chosen.from);
        const to = square(chosen.to);
        const code = chosen.promotion ? 65 + 3 * 'qnrb'.indexOf(chosen.promotion) + to % 8 - from % 8 : to;
        history += alphabet[from] + alphabet[code];
        const fields = [game, ply, chosen.before, chosen.lan, chosen.after, choices.map(m => m.lan).sort().join(' '), history];
        process.stdout.write(fields.join('\t') + '\n');
        board.move(chosen);
    }
}

// Castling, both colors promoting, en passant, and a return to the original
// placement that must not reset either player's opening progress.
play(-5, ['e1g1','e8c8'], 'r3k2r/8/8/8/8/8/8/R3K2R w KQkq - 0 1', 2);
play(-4, ['g7g8n','b2b1q'], '4k3/6P1/8/8/8/8/1p6/4K3 w - - 0 32', 2);
play(-3, ['e5d6'], '4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 30', 1);
play(-2, ['g1f3','g8f6','f3g1','f6g8'], undefined, 4);
play(-1, ['e2e4', 'c7c5', 'e4e5', 'd7d5', 'e5d6'], undefined, 5);
for (let game = 0; game < count; ++game) play(game, [], undefined, 160);
