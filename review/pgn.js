// Runs in JavaScriptCore with the bundled chess.js. Only the button opens a network URL.
function lichessReview(record) {
    const game = new Chess(record.start || DEFAULT_POSITION);
    if (record.moves) {
        for (const token of record.moves.trim().split(/\s+/)) {
            if (!/^[a-h][1-8][a-h][1-8][qrbn]?$/.test(token)) throw Error('Invalid move');
            game.move({from: token.slice(0, 2), to: token.slice(2, 4), promotion: token[4]});
        }
    }
    if (record.positions) {
        // Snapshot-only boards can estimate castling rights and move numbers incorrectly.
        // Match placement and turn, then carry forward the rights from the legal move.
        const positionKey = fen => fen.split(' ').slice(0, 2).join(' ');
        for (const fen of record.positions) {
            const target = positionKey(fen);
            if (positionKey(game.fen()) === target) continue;
            const next = game.moves({verbose: true}).find(move => positionKey(move.after) === target);
            if (!next) throw Error('Missing move history');
            game.move(next);
        }
    }

    const history = game.history();
    if (!history.length) throw Error('No recorded moves');
    // Move numbers are optional in PGN. Omitting them keeps even long games in one link.
    const setup = record.start && record.start !== DEFAULT_POSITION
        ? '[SetUp "1"]\n[FEN "' + record.start + '"]\n\n' : '';
    let result = '*';
    if (game.isCheckmate()) result = game.turn() === 'w' ? '0-1' : '1-0';
    else if (game.isDraw()) result = '1/2-1/2';
    const pgn = setup + history.join(' ') + ' ' + result;

    // Lichess treats "_" and "+" as spaces in this route. Check suffixes are optional.
    const path = encodeURIComponent(pgn.replace(/\+/g, '').replace(/ /g, '_'));
    const orientation = record.color === 1 ? '?color=black' : '';
    // lila truncates the incoming PGN path at 5000 characters.
    const url = path.length <= 5000 ? 'https://lichess.org/analysis/pgn/' + path + orientation + '#0' : null;
    return {pgn, url};
}
