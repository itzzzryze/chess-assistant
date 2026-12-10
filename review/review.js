// The bundled chess.js module above supplies Chess and DEFAULT_POSITION.
const el = id => document.getElementById(id);
const bridge = request => window.webkit.messageHandlers.review.postMessage(request);
const pieceNames = {p: 'pawn', n: 'knight', b: 'bishop', r: 'rook', q: 'queen', k: 'king'};
const glyph = {p: '♟', n: '♞', b: '♝', r: '♜', q: '♛', k: '♚'};
const other = side => side === 'w' ? 'b' : 'w';
const sideName = side => side === 'w' ? 'White' : 'Black';
const asUci = move => move.from + move.to + (move.promotion || '');
const moveLabel = (fen, san) => {
    const [, turn, , , , number] = fen.split(' ');
    return number + (turn === 'w' ? '. ' : '… ') + san;
};

let games = [], nodes = [], at = 0, gameVersion = 0, side = '';
let queue = [], attempt = null, wantRetry = false, analyzing = false, missedScores = 0;
const main = document.querySelector('main');

function fromSnapshot(fen) {
    const game = new Chess(fen);
    const previous = other(game.turn());
    const king = game.findPiece({type: 'k', color: previous})[0];
    if (game.isAttacked(king, game.turn())) throw Error('Invalid side to move');
    return game;
}

function position(game, incoming) {
    let terminal = null;
    if (game.isCheckmate()) terminal = {white: game.turn() === 'w' ? 0 : 100, label: 'Checkmate'};
    else if (game.isDraw()) terminal = {white: 50, label: game.isStalemate() ? 'Stalemate' : 'Draw'};
    return {fen: game.fen(), incoming, terminal, evaluation: terminal};
}

function reconstruct(record) {
    const positions = record.positions;
    let game, result = [], partial = false;
    if (!positions) {
        game = fromSnapshot(record.start);
        result.push(position(game, null));
        for (const token of record.moves.trim().split(/\s+/)) {
            try {
                const move = game.move({from: token.slice(0, 2), to: token.slice(2, 4), promotion: token[4]});
                result.push(position(game, move));
            } catch { partial = true; break; }
        }
        return {result, partial};
    }

    // Bot snapshots have approximate clocks and rights. Recover the actual move
    // and carry the authoritative chess state forward whenever observations connect.
    for (const fen of positions) {
        const [placement, turn] = fen.split(' ');
        const move = game?.moves({verbose: true}).find(candidate => {
            const fields = candidate.after.split(' ');
            return fields[0] === placement && fields[1] === turn;
        });
        if (move) {
            result.push(position(game, game.move(move)));
        } else {
            try { game = fromSnapshot(fen); } catch { partial = true; continue; }
            partial ||= result.length > 0 || game.fen() !== DEFAULT_POSITION;
            result.push(position(game, null));
        }
    }
    if (!result.length) throw Error('No readable positions');
    return {result, partial};
}

async function evaluate(fen) {
    const line = await bridge({action: 'evaluate', fen});
    const turn = fen.split(' ')[1];
    const best = new Chess(fen).move({from: line.move.slice(0, 2), to: line.move.slice(2, 4), promotion: line.move[4]});
    const whiteScore = turn === 'w' ? line.score : -line.score;
    const white = line.mate ? (whiteScore > 0 ? 100 : 0) : 100 / (1 + Math.exp(-0.00368208 * whiteScore));
    const label = line.mate ? 'Mate in ' + Math.abs(whiteScore) + ' for ' + sideName(whiteScore > 0 ? 'w' : 'b')
        : (whiteScore >= 0 ? '+' : '−') + (Math.abs(whiteScore) / 100).toFixed(2);
    return {best, white, label};
}

function swings(onlyMine) {
    const list = [];
    for (let i = 1; i < nodes.length; i++) {
        const move = nodes[i].incoming, before = nodes[i - 1].evaluation, after = nodes[i].evaluation;
        if (!move || !before?.best || !after || (onlyMine && move.color !== side)) continue;
        const loss = (before.white - after.white) * (move.color === 'w' ? 1 : -1);
        if (loss > (onlyMine ? 5 : 0) && asUci(before.best) !== asUci(move)) list.push({i, loss});
    }
    return list.sort((a, b) => b.loss - a.loss || a.i - b.i);
}

function drawGraph() {
    const canvas = el('graph'), ctx = canvas.getContext('2d');
    const width = canvas.clientWidth, height = canvas.clientHeight;
    if (!width || !height) return;
    const scale = window.devicePixelRatio || 1;
    canvas.width = width * scale;
    canvas.height = height * scale;
    ctx.scale(scale, scale);
    const x = i => 3 + (width - 6) * i / Math.max(nodes.length - 1, 1);
    ctx.strokeStyle = '#888'; ctx.lineWidth = 1;
    ctx.beginPath(); ctx.moveTo(0, height / 2); ctx.lineTo(width, height / 2); ctx.stroke();
    ctx.strokeStyle = '#83a950'; ctx.lineWidth = 3; ctx.beginPath();
    nodes.forEach((node, i) => {
        if (!node.evaluation) return;
        const y = 3 + (height - 6) * (1 - node.evaluation.white / 100);
        if (!node.incoming || !nodes[i - 1]?.evaluation) ctx.moveTo(x(i), y);
        else ctx.lineTo(x(i), y);
    });
    ctx.stroke(); ctx.strokeStyle = '#cc853c'; ctx.lineWidth = 2;
    ctx.beginPath(); ctx.moveTo(x(at), 0); ctx.lineTo(x(at), height); ctx.stroke();
}

function showBoard(game, selected, interactive, lastMove) {
    const board = el('board');
    board.replaceChildren();
    for (let i = 0; i < 64; i++) {
        const file = (side === 'b' ? 7 - i % 8 : i % 8);
        const rank = (side === 'b' ? 1 + Math.floor(i / 8) : 8 - Math.floor(i / 8));
        const square = 'abcdefgh'[file] + rank, piece = game.get(square);
        const cell = document.createElement('button');
        cell.className = 'square' + ((file + rank) % 2 ? ' dark' : '') +
            (lastMove && (lastMove.from === square || lastMove.to === square) ? ' last-move' : '') +
            (piece?.color === 'w' ? ' light-piece' : '') + (square === selected ? ' selected' : '');
        cell.textContent = piece ? glyph[piece.type] + '\uFE0E' : '';
        cell.disabled = !interactive;
        cell.dataset.square = square;
        cell.setAttribute('aria-label', square + (piece ? ' ' + sideName(piece.color) + ' ' + pieceNames[piece.type] : ' empty'));
        for (const [show, type, value] of [[i >= 56, 'file', square[0]], [i % 8 === 0, 'rank', rank]]) {
            if (!show) continue;
            const label = document.createElement('span');
            label.className = 'coord ' + type; label.textContent = value; cell.append(label);
        }
        board.append(cell);
    }
}

function timeline() {
    attempt = null;
    const node = nodes[at];
    if (!node) return;
    el('heading').textContent = 'Game review timeline';
    for (const id of ['reply', 'advance', 'back', 'promotion']) el(id).hidden = true;
    el('timeline').hidden = el('retry').hidden = false;
    el('retry').disabled = analyzing || !swings(true).length;
    el('retry').textContent = !analyzing && !side ? 'Choose your side to retry'
        : !analyzing && !swings(true).length ? 'No qualifying misses' : 'Retry my 3 biggest misses';
    el('prev').disabled = at === 0; el('next').disabled = at === nodes.length - 1;
    el('drop').disabled = !swings(false).length;
    el('retryMove').hidden = analyzing || !swings(true).some(item => item.i === at);
    el('scrub').value = at;
    showBoard(new Chess(node.fen), null, false, node.incoming);
    const before = nodes[at - 1], move = node.incoming;
    const title = move ? moveLabel(before.fen, move.san) : at ? 'Capture resumed' : 'Starting position';
    el('details').textContent = title + (node.evaluation ? ' · ' + node.evaluation.label : '') +
        (move && before.evaluation?.best ? ' · Stockfish preferred ' + before.evaluation.best.san : '');
    el('scrub').setAttribute('aria-valuetext', el('details').textContent);
    drawGraph();
}

function openAttempt(index) {
    const item = queue[index];
    at = item.i - 1;
    // Replay the contiguous history so a retry can also draw by repetition.
    let start = at;
    while (start > 0 && nodes[start].incoming) start--;
    const game = new Chess(nodes[start].fen);
    for (let i = start + 1; i <= at; i++) game.move(nodes[i].incoming);
    attempt = {index, game, selected: null, submitted: false};
    el('timeline').hidden = el('retryMove').hidden = el('retry').hidden = el('reply').hidden = el('advance').hidden = el('promotion').hidden = true;
    el('back').hidden = false;
    el('heading').textContent = 'Retry ' + (index + 1) + ' of ' + queue.length;
    el('details').textContent = sideName(game.turn()) + ' to move. Tap a piece, then its destination.';
    showBoard(game, null, true);
}

function beginRetries() {
    queue = swings(true).slice(0, 3);
    if (queue.length) openAttempt(0);
}

async function submit(move) {
    const current = attempt;
    current.submitted = true;
    const played = current.game.move(move);
    el('promotion').hidden = true;
    showBoard(current.game, played.to, false);
    const best = nodes[at].evaluation.best;
    const feedback = 'You tried ' + played.san + '. ' + (asUci(best) === asUci(played)
        ? 'That was Stockfish’s choice.' : 'Stockfish preferred ' + best.san + '.');
    el('details').textContent = feedback + ' Finding the best reply…';
    try {
        const terminal = position(current.game, played).terminal;
        const answer = terminal || await evaluate(current.game.fen());
        if (attempt !== current) return;
        current.answer = answer.best;
        el('details').textContent = feedback + (answer.best ? ' Best reply: ' + answer.best.san + '.' : ' ' + answer.label + '.');
        el('reply').hidden = !answer.best;
    } catch {
        if (attempt !== current) return;
        el('details').textContent = feedback + ' The reply could not be evaluated.';
    }
    el('advance').hidden = false;
    el('advance').textContent = current.index + 1 === queue.length ? 'Finish retries' : 'Next miss';
}

function selectSquare(square) {
    if (!attempt || attempt.submitted) return;
    const {game, selected} = attempt;
    el('promotion').hidden = true;
    if (game.get(square)?.color === game.turn()) {
        attempt.selected = square === selected ? null : square;
        showBoard(game, attempt.selected, true);
        return;
    }
    if (!selected) return;
    const moves = game.moves({square: selected, verbose: true}).filter(move => move.to === square);
    if (!moves.length) {
        el('details').textContent = 'That move is illegal. Choose another destination.';
        return;
    }
    if (moves.length === 1) { submit(moves[0]); return; }
    const picker = el('promotion');
    picker.replaceChildren(); picker.hidden = false;
    for (const move of moves) {
        const button = document.createElement('button');
        button.textContent = 'Promote to ' + pieceNames[move.promotion];
        button.onclick = () => submit(move);
        picker.append(button);
    }
}

async function loadGame(index, retry) {
    const version = ++gameVersion;
    attempt = null; wantRetry = retry; analyzing = true; at = 0; missedScores = 0;
    const record = games[index];
    try {
        const data = reconstruct(record);
        nodes = data.result;
        el('note').textContent = data.partial ? 'Partial recording. Only verified moves count toward retries.' : '';
    } catch {
        main.hidden = true; el('note').textContent = ''; el('progress').textContent = 'This recording could not be read.';
        return;
    }
    side = record.color === 0 ? 'w' : record.color === 1 ? 'b' : '';
    el('color').value = side;
    el('scrub').max = nodes.length - 1;
    main.hidden = false; timeline();
    for (const [i, node] of nodes.entries()) {
        el('progress').textContent = 'Analyzing position ' + (i + 1) + ' of ' + nodes.length + '…';
        if (!node.terminal) {
            try { node.evaluation = await evaluate(node.fen); } catch { if (version === gameVersion) missedScores++; }
            if (version !== gameVersion) return;
        }
        if (i === at || i === at - 1) timeline();
        else drawGraph();
    }
    analyzing = false;
    el('progress').textContent = 'White win probability · ' + nodes.length + ' positions' +
        (missedScores ? ' · ' + missedScores + ' unscored' : '');
    timeline();
    if (wantRetry) beginRetries();
}

el('games').onchange = e => loadGame(Number(e.target.value), wantRetry);
el('color').onchange = e => { side = e.target.value; timeline(); if (wantRetry && !analyzing) beginRetries(); };
el('board').onclick = e => { const square = e.target.closest('[data-square]'); if (square) selectSquare(square.dataset.square); };
el('scrub').oninput = e => { at = Number(e.target.value); timeline(); };
el('prev').onclick = () => { if (at > 0) at--; timeline(); };
el('next').onclick = () => { if (at + 1 < nodes.length) at++; timeline(); };
el('drop').onclick = () => { at = swings(false)[0]?.i ?? at; timeline(); };
function graphSelect(e) {
    const rect = el('graph').getBoundingClientRect();
    at = Math.max(0, Math.min(nodes.length - 1, Math.round((e.clientX - rect.left) / rect.width * (nodes.length - 1))));
    timeline();
}
el('graph').onpointerdown = e => { el('graph').setPointerCapture(e.pointerId); graphSelect(e); };
el('graph').onpointermove = e => { if (el('graph').hasPointerCapture(e.pointerId)) graphSelect(e); };
el('retry').onclick = beginRetries;
el('retryMove').onclick = () => { queue = [{i: at}]; openAttempt(0); };
el('back').onclick = () => { wantRetry = false; timeline(); };
el('advance').onclick = () => {
    if (attempt.index + 1 < queue.length) openAttempt(attempt.index + 1);
    else { wantRetry = false; timeline(); }
};
el('reply').onclick = () => {
    const move = attempt.game.move(attempt.answer);
    showBoard(attempt.game, move.to, false);
    el('reply').hidden = true;
};
window.addEventListener('resize', drawGraph);

async function openReview() {
    const data = await bridge({action: 'open'});
    games = data.games;
    if (!games.length) {
        el('progress').textContent = 'Play a game with the assistant enabled, then return here to review it.';
        document.querySelector('header').hidden = true;
        return;
    }
    games.forEach((record, i) => {
        const date = new Date(record.date * 1000);
        const label = (i === 0 ? 'Latest game' : 'Earlier game') + ' · ' + date.toLocaleString([], {month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit'});
        el('games').add(new Option(label, i));
    });
    await loadGame(0, data.retry);
}
openReview().catch(() => { el('progress').textContent = 'Unable to open the saved game.'; });
