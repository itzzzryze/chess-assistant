const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const test = require('node:test');
const context = vm.createContext({});
for (const path of ['vendor/chess.js', 'pgn.js']) {
    vm.runInContext(readFileSync(join(__dirname, '../review', path), 'utf8'), context);
}
const start = vm.runInContext('DEFAULT_POSITION', context);
const Chess = vm.runInContext('Chess', context);

function checkReplay(record, moves) {
    const {url, pgn} = context.lichessReview(record);
    const link = new URL(url);
    assert.equal(link.origin, 'https://lichess.org');
    assert.ok(link.pathname.startsWith('/analysis/pgn/'));
    const inline = decodeURIComponent(link.pathname.slice('/analysis/pgn/'.length)).replace(/[_+]/g, ' ');
    for (const text of [inline, pgn]) {
        const replay = new Chess();
        replay.loadPgn(text);
        assert.deepEqual(Array.from(replay.history()), moves);
    }
    return link;
}

test('complete checkmate and player orientation', () => {
    const url = checkReplay({start, moves: 'f2f3 e7e5 g2g4 d8h4 ', color: 1}, ['f3','e5','g4','Qh4#']);
    assert.equal(url.searchParams.get('color'), 'black');
    assert.equal(url.hash, '#0');
});

test('set-up FEN, black to move, promotion and check', () => {
    checkReplay({start:'8/8/8/8/7K/8/p7/7k b - - 0 42', moves:'a2a1q'}, ['a1=Q']);
    checkReplay({start:'4k3/8/R7/8/8/8/8/6K1 w - - 0 1', moves:'a6e6'}, ['Re6+']);
});

test('snapshot replay carries rights across castling and en passant', () => {
    const board = new Chess();
    const positions = [start];
    const moves = ['e4','Nf6','e5','d5','exd6','Qxd6','Nf3','g6','Be2','Bg7','O-O','O-O'];
    for (const san of moves) {
        board.move(san);
        positions.push(board.fen().split(' ').slice(0, 2).join(' ') + ' - - 0 1');
    }
    checkReplay({positions}, moves);
    checkReplay({start, moves:'e2e4 g8f6', positions:positions.slice(2)}, moves);
});

test('incomplete histories never open an unrelated game', () => {
    assert.throws(() => context.lichessReview({positions:[start]}));
    assert.throws(() => context.lichessReview({start, moves:'e2e5'}));
    assert.throws(() => context.lichessReview({positions:[start,'8/8/8/8/8/8/8/K6k w - - 0 1']}));
});

test('overlong games keep every move in the PGN fallback', () => {
    const moves = 'g1f3 g8f6 f3g1 f6g8 '.repeat(325);
    const result = context.lichessReview({start,moves});
    assert.equal(result.url, null);
    const board = new Chess();
    board.loadPgn(result.pgn);
    assert.equal(board.history().length, 1300);
});
