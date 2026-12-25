#include "../../AutoPlay/Clock.h"
#include "../../AutoPlay/BoardGeometry.h"
#include "../../Menu/OverlayOpacity.h"
#include "../../AutoPlay/Position.h"
#include "../../StockfishBridge.h"
#include <cassert>
#include <cstdio>
#include <random>
#include <string>

using namespace autoplay;

static Board board(std::string_view fen) {
    Board b;
    assert(readBoard(fen, b));
    return b;
}

static void testClocks() {
    assert(parseClock("10:00") == 600);
    assert(parseClock("180:04") == 10804);
    assert(parseClock("1:00:03.4") == 3603.4);
    assert(parseClock("0:00,01") == 0.01);
    assert(parseClock("0:00") == 0);
    assert(parseClock("0.3", true) == 0.3);
    assert(parseClock("7s", true) == 7);
    assert(parseClock(":09.5", true) == 9.5);
    assert(spokenClock("1 hour, 2 minutes and 3.5 seconds") == 3723.5);
    assert(spokenClock("4 min 11 sec") == 251);
    assert(spokenClock(" 0 seconds ") == 0);
    assert(spokenClock("1 stunde, 2 minuten und 3,5 sekunden") == 3723.5);
    assert(spokenClock("0 min. 18 sek.") == 18);
    assert(spokenClock("1 minute und 1 sekunde") == 61);
    assert(spokenClock("18 sekunden") == 18);
    for (auto s : {"abbruch in 3 sekunden", "5 sekunden pro zug", "5 minuten + 2 sekunden",
                   "3 minuten und ", "2 sekunden, ", "11 min. 4 min."})
        assert(spokenClock(s) == NoClock);
    for (auto s : {"", " ", "10 minutes game", "5 seconds ago", "1:04 seconds", "1 hour 1 hour",
                   "2 seconds 4 minutes", "60 seconds", "5.5 minutes", "4 minutes and ", "50 moves",
                   "3 minutes 60 seconds", "1 minute, 2 sec blitz"})
        assert(spokenClock(s) == NoClock);
    for (auto s : {"", "5", "10+5", "7.4", "1:60", "4:4", ":15", "01:1:19", "0:00.",
                   "2:4.5", "1:3:3", "24:00:00", "1:02.3214", "21:67:04", "-1:22", "a:15",
                   "1200", "11:24 PM", "0:00:00:00", "10:00 ", "1:00\n", "0..1"})
        assert(parseClock(s) == NoClock);

    std::vector<ClockCandidate> pair{{20, false, false, 0.55, .91}, {40, true, false, 0.65, .9}};
    assert(selectClock(pair, ClockSide::Auto, 0, false) == 1);
    assert(selectClock(pair, ClockSide::Auto, 1, true) == 1);
    assert(selectClock(pair, ClockSide::Auto, 1, false) == 0);
    assert(selectClock(pair, ClockSide::Auto, 0, true) == 0);
    assert(selectClock(pair, ClockSide::Below, 0, true) == 1);
    assert(selectClock(pair, ClockSide::Above, 1, true) == 0);
    assert(selectClock(pair, ClockSide::Off, 0, false) == -1);
    assert(selectClock(pair, ClockSide::Auto, -1, false) == -1);
    pair.push_back({12, true, false, 0.53, .9});
    assert(selectClock(pair, ClockSide::Auto, 0, false) == -1);
    pair[1].timerRole = true;
    assert(selectClock(pair, ClockSide::Auto, 0, false) == 1);
    pair.resize(1);
    assert(selectClock(pair, ClockSide::Auto, 0, false) == -1);
    assert(selectClock(pair, ClockSide::Auto, 0, true) == -1);
    pair[0].timerRole = true;
    assert(selectClock(pair, ClockSide::Auto, 0, true) == 0);

    TurnClock c;
    assert(c.update(0, NoClock) == NoClock);
    assert(c.update(1, 21) == 21);
    assert(c.visible);
    assert(c.update(2, 21) == 20);
    assert(c.update(4, NoClock) == 18);
    assert(!c.visible);
    assert(c.update(10, 7) == 7);
    assert(c.update(30, NoClock) == 0);
    assert(c.update(31, 35) == 35);
}

static void testIncrements() {
    ClockGains credit;
    for (int move = 1; move <= 3; ++move) {
        credit.confirmed(move, 88);
        assert(credit.amount() == 0);
        credit.nextTurn(move, 92 + (move % 2));
        if (move < 3) assert(credit.amount() == 0);
    }
    assert(credit.amount() == 4);
    Decision plain, withGain;
    withGain.observedGain = credit.amount();
    assert(clockBudget(80, withGain, Difficulty::Normal) > clockBudget(80, plain, Difficulty::Normal) + 2);
    for (int hurry : HurrySeconds) {
        for (auto level : {Difficulty::Forced, Difficulty::Routine, Difficulty::Normal,
                           Difficulty::Complex, Difficulty::Critical}) {
            double previous = 0;
            for (double clock = 0; clock < 200; clock += .25) {
                double cap = clockBudget(clock, withGain, level, hurry);
                assert(cap >= previous && cap <= clock * .10 && cap <= MaxThink);
                if (clock <= hurry) assert(cap == 0);
                if (level == Difficulty::Forced) assert(cap == clockBudget(clock, plain, level, hurry));
                previous = cap;
            }
        }
    }
    for (double correction : {NoClock, 0., 46., 88., 88.25, 100., 500., std::nan("")}) {
        auto copy = credit;
        copy.confirmed(4, 88);
        copy.nextTurn(4, correction);
        assert(copy.amount() == 0);
    }
    credit.confirmed(4, 88);
    credit.nextTurn(5, 92); // missed a turn
    assert(credit.amount() == 0);
    credit.confirmed(6, NoClock);
    credit.nextTurn(6, 8);
    assert(credit.amount() == 0);
}

static void testPressure() {
    assert(queuedSearchMs(0, 4) == 0);
    assert(queuedSearchMs(200, 0) == 200);
    assert(queuedSearchMs(200, .125) == 75);
    assert(queuedSearchMs(200, .4) == 1);
    ClockGains credit;
    credit.confirmed(12, 18);
    assert(credit.shortLimit(13) == NoClock);
    TurnClock c;
    c.previousLimit = credit.shortLimit(12);
    credit.nextTurn(12, NoClock);
    assert(credit.shortLimit(12) == NoClock);
    assert(c.update(130, NoClock) == NoClock && !c.visible);
    assert(c.budget(130, 130) == 18 && c.budget(132, 130) == 16);
    assert(c.budget(155, 130) > 0 && c.budget(155, 130) < 1);
    assert(c.update(156, 0) == 0 && c.budget(156, 130) == 0);
    credit.confirmed(13, 61);
    assert(credit.shortLimit(13) == NoClock);

    Decision d;
    d.moveNumber = 24;
    d.startingClock = 180;
    auto pause = [&](double seconds, double left) {
        Deadline timer;
        timer.plan(0, 0, {Pace::Natural, seconds, 0}, Difficulty::Normal, .5, .5, d, left, 5, 1);
        timer.constrain(0, 0, left, d, Difficulty::Normal, 5);
        return timer.due;
    };
    for (double inc : {0., 1., 2., 3., 10.}) {
        d.observedGain = inc;
        for (double pace : {.1, .5, 1., 5., 30., 120.}) {
            double previous = 0;
            for (double left = 0; left <= 180; left += .125) {
                double due = pause(pace, left);
                assert(due >= previous && due <= .10 * left);
                if (left <= 45) assert(due <= pace);
                previous = due;
            }
            assert(pause(pace, 18) < .65 * pause(pace, 180));
        }
        assert(searchLimitMs(18, d) < 300);
        assert(longChance(18, d, Difficulty::Critical, 5) == 0);
    }
    d.observedGain = 0;
    const double blitz = pressureScale(18, d, 5);
    const double blitzCap = pause(5, 18);
    d.startingClock = 60;
    assert(pressureScale(18, d, 5) > blitz);
    assert(pause(5, 18) > blitzCap);
    d.startingClock = 300;
    assert(pressureScale(18, d, 5) < blitz);
    assert(pause(5, 18) < blitzCap);
    Deadline late;
    late.plan(0, 0, {}, Difficulty::Critical, .5, .5, d, 180, 5, 0);
    assert(late.wait(0) > 5);
    late.constrain(0, .6, 18, d, Difficulty::Critical);
    assert(late.wait(.6) == 0);
    late.constrain(0, .8, 180, d, Difficulty::Critical);
    assert(late.wait(.8) == 0);
}

static void testPacing() {
    Decision basic;
    basic.moveNumber = 20;
    basic.legal = 32;
    basic.choices.ambiguity = stockfishAmbiguity(200, 0);
    assert(difficulty(basic) == Difficulty::Routine);
    basic.choices.ambiguity = stockfishAmbiguity(100, 0);
    assert(difficulty(basic) == Difficulty::Normal);
    basic.choices.ambiguity = stockfishAmbiguity(47, 45);
    assert(difficulty(basic) == Difficulty::Complex);
    basic.inCheck = true;
    assert(difficulty(basic) == Difficulty::Critical);
    basic.recapture = true;
    assert(difficulty(basic) == Difficulty::Critical); // in check, close choices
    basic.inCheck = false;
    assert(difficulty(basic) == Difficulty::Routine);
    basic.multipleCaptures = true;
    assert(difficulty(basic) >= Difficulty::Complex);
    basic.legal = 1;
    assert(difficulty(basic) == Difficulty::Forced);
    assert(maiaAmbiguity(.9, .02) < maiaAmbiguity(.46, .45));
    assert(maiaAmbiguity(0, 0) == 0.5);
    assert(maiaAmbiguity(.15, .06) > maiaAmbiguity(.6, .24));

    EngineLine lines[2];
    lines[0].hasScore = lines[1].hasScore = true;
    lines[0].score = -5;
    lines[1].score = -340;
    Decision defense;
    defense.moveNumber = 16;
    defense.legal = 24;
    defense.choices = chess::compareLines(lines, 2);
    assert(defense.choices.onlyDefense && difficulty(defense) >= Difficulty::Complex);
    lines[1].score = -3;
    lines[1].isMate = true;
    lines[0].changes = 3;
    defense.choices = chess::compareLines(lines, 2);
    defense.inCheck = true;
    assert(defense.choices.onlyDefense && difficulty(defense) == Difficulty::Critical);
    assert(!chess::compareLines(lines, 1).onlyDefense);
    lines[0].score = -550;
    assert(!chess::compareLines(lines, 2).onlyDefense);
    lines[0].score = 3;
    lines[0].isMate = true;
    assert(chess::compareLines(lines, 2).ambiguity == 0);
    lines[1].score = 4;
    assert(chess::compareLines(lines, 2).ambiguity > .5);
    defense.recapture = true;
    assert(difficulty(defense) == Difficulty::Critical); // only defense
    defense.riskyExchange = true;
    assert(difficulty(defense) >= Difficulty::Complex);
    defense.mateInOne = true;
    assert(difficulty(defense) == Difficulty::Routine);

    Timing t;
    t.seconds = 8;
    for (double x : {0.0, 0.25, 0.5, 0.8, 1.0}) {
        double previous = 0;
        for (auto difficulty : {Difficulty::Forced, Difficulty::Routine, Difficulty::Normal,
                                Difficulty::Complex, Difficulty::Critical}) {
            double next = thinkTime(t, difficulty, x, x);
            assert(previous < next);
            previous = next;
            double prevBudget = 0;
            for (double clock = 0; clock <= 3600; clock += 0.125) {
                double cap = clockBudget(clock, basic, difficulty);
                assert(cap >= prevBudget && cap <= clock * .10 && cap <= MaxThink);
                prevBudget = cap;
            }
        }
    }
    assert(thinkTime(t, Difficulty::Critical, .99, .98) > 30);
    assert(thinkTime(t, Difficulty::Routine, .01, .02) < 2);
    t.pace = Pace::Fixed;
    assert(thinkTime(t, Difficulty::Critical, .99, .99) == 8);
    t.jitter = 2;
    assert(thinkTime(t, Difficulty::Normal, .25, 0) == 7);
    t.seconds = 0;
    assert(thinkTime(t, Difficulty::Normal, .99, 1) == 0);
    for (int i = 0; i <= 1000; ++i) {
        double seconds = secondsFromSlider(i / 1000.);
        assert(std::abs(secondsFromSlider(sliderFromSeconds(seconds)) - seconds) < 1e-8);
    }
    assert(secondsFromSlider(1) == 120);
    for (int step = 0; step <= MaxStep; ++step) {
        double seconds = secondsFromStep(step);
        assert(stepFromSeconds(seconds) == step);
        assert(secondsFromSlider(float(sliderFromSeconds(seconds))) == seconds);
        if (step) assert(seconds > secondsFromStep(step-1));
    }
    assert(secondsFromStep(MaxStep) == MaxThink);
    assert(searchLimitMs(5, basic) <= 80);
    assert(searchLimitMs(1, basic) < searchLimitMs(5, basic));
    for (Input method : {Input::Automatic, Input::Tap, Input::Drag}) {
        assert(gestureTiming(30).delivery(method) == gestureTiming(NoClock).delivery(method));
        assert(gestureTiming(10).delivery(method) < gestureTiming(30).delivery(method));
        assert(gestureTiming(4).delivery(method) < gestureTiming(10).delivery(method));
        assert(gestureTiming(4).delivery(method) >= .10);
    }
    assert(searchLimitMs(NoClock, basic) == 0);
    assert(searchLimitMs(120, basic) < searchLimitMs(900, basic));
    assert(playerSearchMs(NoClock, basic, 5, Pace::Natural, 2.5) == 2500);
    assert(playerSearchMs(NoClock, basic, 5, Pace::Natural, 0) == 0);
    assert(playerSearchMs(NoClock, basic, 5, Pace::Fixed, 2.5) == 0);
    assert(playerSearchMs(3600, basic, 5, Pace::Natural, .2) == 250);
    assert(playerSearchMs(3, basic, 5, Pace::Natural, 120) == searchLimitMs(3, basic));

    Deadline d;
    d.start(0, 2, Pace::Natural, 5);
    assert(d.wait(2) == 3);
    d.constrain(0, 2, NoClock, basic, Difficulty::Normal);
    assert(d.wait(2) == 3);
    d.constrain(0, 2.5, 5, basic, Difficulty::Normal);
    assert(d.wait(2.5) == 0 && d.limited);
    d.start(0, 2, Pace::Fixed, 5);
    assert(d.wait(2) == 5 && !d.limited);
    d.constrain(0, 2, 100, basic, Difficulty::Normal);
    assert(d.wait(2) < 2 && d.limited);
    double until = d.due;
    d.constrain(0, 2.5, 600, basic, Difficulty::Normal);
    assert(d.due == until);
    d.start(0, 60, Pace::Natural, 12);
    assert(d.wait(60) == 0);
    for (int hurry : HurrySeconds) {
        d.start(0, 0, Pace::Natural, 120);
        d.constrain(0, 0, hurry + 0.1, basic, Difficulty::Critical, hurry);
        assert(d.wait(0) >= 0 && d.wait(0) < .1);
        d.constrain(0, 0, hurry, basic, Difficulty::Critical, hurry);
        assert(d.wait(0) == 0);
        assert(searchLimitMs(hurry, basic, hurry) <= 100);
    }
    Timing slow{Pace::Natural, 120, 0};
    Deadline quick, patient;
    quick.plan(0, 0, slow, Difficulty::Complex, .05, .02, basic, 60, 5, 1);
    patient.plan(0, 0, slow, Difficulty::Complex, .95, .98, basic, 60, 5, 1);
    quick.constrain(0, 0, 60, basic, Difficulty::Complex);
    patient.constrain(0, 0, 60, basic, Difficulty::Complex);
    assert(quick.limited && patient.limited && quick.due * 1.7 < patient.due);
}

static void testLongThinks() {
    Decision d;
    d.moveNumber = 24;
    d.startingClock = 180;
    d.observedGain = 2;
    d.choices = {.92, 3, false};
    constexpr int hurry = 5;
    auto chance = [&](double remaining, Difficulty level) { return longChance(remaining, d, level, hurry); };
    auto plan = [&](double remaining, Difficulty level, double roll, Timing t = {}) {
        Deadline deadline;
        deadline.plan(0, .1, t, level, .5, .5, d, remaining, hurry, roll);
        deadline.constrain(0, .1, remaining, d, level, hurry);
        return deadline;
    };
    for (auto level : {Difficulty::Forced, Difficulty::Routine}) {
        assert(chance(120, level) == 0 && plan(120, level, 0).due < 1.);
    }
    const auto hard = Difficulty::Critical;
    const auto normal = Difficulty::Normal;
    assert(chance(120, normal) >= .05 && chance(120, normal) < chance(120, Difficulty::Complex));
    assert(chance(120, Difficulty::Complex) < chance(120, hard) && chance(120, hard) <= .20);
    assert(!chance(NoClock, hard) && !chance(12, hard));
    assert(plan(120, hard, 0, {Pace::Fixed, 4, 0}).due == 4.1);
    assert(!plan(120, hard, 0, {Pace::Natural, 0, 0}).due);
    auto extended = plan(120, hard, .01);
    assert(extended.due > 12 && extended.due > plan(120, hard, .99).due);
    extended.constrain(0, 1, 4, d, hard, hurry);
    assert(!extended.wait(1));
    d.startingClock = 600;
    assert(plan(120, hard, .01).due < 10 && chance(120, hard) < .15);
    assert(plan(420, hard, .01).due > 20);
    d.startingClock = 60;
    const double withGain = chance(37, hard);
    d.observedGain = 0;
    assert(chance(37, hard) < withGain);
    d.moveNumber = 5;
    assert(chance(55, normal) == 0);
}

static void testPracticeDecisions() {
    Decision d;
    d.startingClock = 600;
    d.legal = 35;
    d.moveNumber = 4;
    d.familiar = true;
    d.choices = {.98, 2, false};
    auto think = [&](double clock, double u, double roll) {
        Deadline timer;
        auto level = difficulty(d);
        timer.plan(0, .1, {}, level, u, .7, d, clock, 5, roll);
        timer.constrain(0, .1, clock, d, level);
        return timer.due;
    };
    assert(difficulty(d) == Difficulty::Routine);
    d.practiceRating = 1100;
    const double opening = think(550, .5, 0);
    d.practiceRating = 2300;
    assert(think(550, .5, 0) < opening);
    d.choices.lateChange = true;
    assert(difficulty(d) >= Difficulty::Complex);
    d.familiar = false;
    d.moveNumber = 18;
    d.choices = {.01, 0, false};
    d.recapture = d.capture = true;
    assert(think(520, .5, 0) < 1.1);
    d.riskyExchange = d.materialOffer = true;
    assert(difficulty(d) == Difficulty::Critical);
    assert(think(520, .98, .01) >= 60 && think(520, .98, .8) < 30);
    d.spentHeavily = true;
    assert(think(520, .98, .01) < 40);
    d.spentHeavily = false;
    d.startingClock = 180;
    assert(think(180, 1, 0) < 28 && think(10, 1, 0) < 1);
    const double blitz = think(120, .9, .02);
    d.practiceRating = 1100;
    assert(think(120, .9, .02) < blitz);
    assert(think(120, .9, .02) > think(20, .9, .02));
    d.mateInOne = true;
    assert(difficulty(d) == Difficulty::Routine && think(180, .5, 0) < 2);
}

// Replay quantized clock readings, stalled views, missing labels and both
// directions of server correction at different points in an engine search.
static void testClockReplays() {
    std::mt19937 random(760235);
    auto draw = [&]() { return double(random()) / random.max(); };
    for (int i = 0; i < 50000; ++i) {
        Timing t{i % 2 ? Pace::Natural : Pace::Fixed, secondsFromStep(random() % (MaxStep + 1)), 2 * draw()};
        const auto level = Difficulty(random() % 5);
        const int hurry = HurrySeconds[random() % 4];
        Decision d;
        d.pieces = 2 + random() % 31;
        d.moveNumber = 1 + random() % 70;
        if (i % 3 == 0) d.observedGain = 10 * draw();
        const double turn = 100000 * draw(), ready = turn + 8 * draw();
        double actual = (i % 3 == 0 ? 3600 : 120) * draw();
        double now = ready;
        TurnClock clock;
        if (i % 4) clock.update(turn, std::floor(actual));
        actual = std::max(0., actual - (ready - turn));
        Deadline deadline;
        d.startingClock = actual + 180 * draw();
        deadline.plan(turn, ready, t, level, draw(), draw(), d, actual, hurry, draw());
        double previous = deadline.due;
        for (int step = 0; step < 32; ++step) {
            double elapsed = step ? .05 + draw() * .45 : 0;
            now += elapsed;
            actual = std::max(0., actual - elapsed);
            if (step == 10) actual = 15 * draw();
            if (step == 20) actual += 120 * draw();
            const double scale = actual < 10 ? 10 : 1;
            const double label = std::floor(actual * scale) / scale;
            const double reading = (step % 8 < 3 || (i % 4 == 0 && step < 5)) ? NoClock : label;
            const double estimate = clock.update(now, reading);
            if (estimate >= 0) assert(estimate <= clock.sample);
            deadline.constrain(turn, now, estimate, d, level, hurry);
            const double wait = deadline.wait(now);
            assert(deadline.due <= previous && std::isfinite(wait) && wait <= MaxThink + 1e-8);
            if (estimate >= 0) assert(wait <= std::max(0., estimate - hurry) + 1e-8);
            if (t.seconds == 0 || (estimate >= 0 && estimate <= hurry)) assert(wait == 0);
            previous = deadline.due;
        }
    }
}

static void testBoardStability() {
    const BoardFrame original{12, 110, 320, 320};
    StableFrame frames;
    assert(!frames.observe({}, 0));
    assert(!frames.observe(original, 1));
    assert(!frames.observe(original, 1.01));
    assert(frames.observe({12, 111, 320, 320}, 1.06));
    assert(!frames.observe({12, 125, 320, 320}, 1.2));
    assert(!frames.observe({12, 125, 329, 329}, 1.3));
    assert(frames.observe({12, 125, 329, 329}, 1.36));
    assert(!frames.observe({12, 125, 329, 22}, 1.46));
    assert(!frames.observe({12, 125, 329, 22}, 1.76));
    assert(!frames.observe({12, NAN, 320, 320}, 1.84));
    assert(!frames.observe(original, 2));
    assert(frames.observe(original, 2.06));
    assert(!frames.observe({13.5, 110, 321, 320}, 2.12));
    const BoardFrame piece{12, 100, 40, 40};
    assert(piece.renderedAt({10, 98, 44, 44}, true));
    assert(!piece.renderedAt({10, 98, 44, 44}, false));
    assert(!piece.renderedAt({12, 110, 40, 40}, true));
    assert(!piece.renderedAt({12, 110, NAN, 40}, true));
    assert(!original.renderedAt({12, 140, 320, 320}, false));
    assert(original.renderedAt({12, 111, 320, 320}, false));

    MoveRecordGuard timeline;
    assert(timeline.accept(true, "", 0));
    assert(timeline.accept(true, "abcd", 1));
    assert(!timeline.accept(false, "", 2));
    assert(!timeline.accept(true, "", 2.5));
    assert(timeline.accept(true, "abcd", 2.6));
    assert(!timeline.accept(true, "", 2.7));
    assert(!timeline.accept(true, "", 2.8));
    assert(timeline.accept(true, "", 2.95));
    assert(timeline.accept(true, "abcdef", 3));
    assert(!timeline.accept(true, "abcd", 3.1));
    assert(!timeline.accept(true, "ab", 3.4));
    assert(!timeline.accept(true, "cd", 3.6));
    assert(!timeline.accept(false, "", 3.8));
    assert(!timeline.accept(true, "ab", 4));
    assert(timeline.accept(true, "ab", 4.25));
    assert(timeline.accept(true, "abcd", 4.3));
}

static void testOpening() {
    Board start = board(Initial);
    assert(start.initial());
    Board e4 = board("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq e3 0 1");
    assert(!e4.initial());
    const auto compact = board("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b qKkQ -");
    assert(e4.covers(compact) && !compact.covers(e4));
    assert(compact.sameInputPosition(e4, 1));
    assert(!compact.sameInputPosition(e4, 4));
    auto corrected = e4;
    corrected.halfmoves = 1;
    assert(e4.sameInputPosition(corrected, 1) && !e4.covers(corrected));
    corrected.halfmoves = 99;
    assert(!e4.sameInputPosition(corrected, 1));
    corrected = e4;
    corrected.moveNumber += 2;
    assert(!e4.sameInputPosition(corrected, 1));
    corrected = e4;
    corrected.castling = 0;
    assert(!e4.sameInputPosition(corrected, 1));
    corrected = e4;
    corrected.enPassant = 20;
    assert(!e4.sameInputPosition(corrected, 1));
    assert(e4.covers(board("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 0 1")));
    assert(!e4.covers(board("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b Qkq - 0 1")));
    assert(!e4.covers(board("rnbqkbnr/pppppppp/8/8/4P3/8/PPPP1PPP/RNBQKBNR b KQkq - 4 3")));
    assert(!coversRecord("4k3/8/8/3pP3/8/8/8/4K3 w - d6 0 30", "4k3/8/8/3pP3/8/8/8/4K3 w - - 0 30"));
    assert(!coversRecord("4k3/8/8/8/pP6/8/8/4K3 b - b3", "4k3/8/8/8/pP6/8/8/4K3 b - -"));
    assert(!coversRecord(Initial, "not a board"));
    Board e5 = board("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq e6 0 2");
    Board test{};
    for (auto s : {"", "8/8/8/8/8/8/8/8 w - -", "9/8/8/8/8/8/8/k6K w - -",
                   "8/8/8/8/8/8/8/k6K w K -", "8/8/8/8/8/8/8/k6K w - z3",
                   "8/8/8/8/8/8/8/k6K b - e6 0 2", "8/8/8/8/8/8/8/k6K b - - 0 -3",
                   "P7/8/8/8/8/8/8/k6K b - - 0 1", "8/8/8/8/8/8/8/k6K b - - 0 2 extra"})
        assert(!readBoard(s, test));
    for (auto m : {"e2e4", "e1g1", "b7b8q", "f2g1n"}) assert(validMove(m));
    for (auto m : {"", "a", "a1a1", "e2e4q", "a1b9", "e2e1X", "b3f2xyz", "(none)"}) assert(!validMove(m));
    Game white, black;
    white.observe(start, 0);
    black.observe(start, 1);
    assert(white.ourTurn() && !black.ourTurn());
    white.skipped = true;
    assert(!white.observe(start, 0) && white.skipped);
    assert(white.observe(e4, 0) && !white.skipped && white.completed == 1);
    assert(black.observe(e4, 1) && black.completed == 0);
    assert(white.observe(e5, 0) && white.completed == 1);
    assert(black.observe(e5, 1) && black.completed == 1);
    for (int player : {0, 1}) {
        Game g;
        Board turn = e5;
        turn.turn = player;
        for (int n = 1; n <= 8; ++n) {
            turn.moveNumber = n;
            g.observe(turn, player);
            assert(g.manualOpening(5) == (n <= 5));
        }
        g.observe(start, player);
        assert(g.completed == 0);
        turn.moveNumber = 12;
        g.observe(turn, player);
        assert(g.completed == 11);
        turn.moveNumber = 3;
        g.observe(turn, player);
        assert(g.completed == 2);
    }
    // Boards that only report piece placement and side, without move numbers.
    Game snapshots;
    snapshots.observe(start, 0);
    snapshots.observe(e4, 0);
    e5.moveNumber = 1;
    snapshots.observe(e5, 0);
    snapshots.observe(e5, 0);
    assert(snapshots.completed == 1);

    // A feed can switch from full FEN to snapshots after a board redraw.
    // Dropping the move counters must not re-arm an already played opening.
    Game partial;
    Board numbered = board("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq - 0 12");
    Board unnumbered = board("rnbqkbnr/pppp1ppp/8/4p3/4P3/8/PPPP1PPP/RNBQKBNR w KQkq -");
    partial.observe(numbered, 0);
    assert(numbered.hasCounters && numbered.ply() == 22 && !unnumbered.hasCounters);
    assert(!partial.observe(unnumbered, 0) && partial.completed == 11);
    auto next = board("rnbqkbnr/pppp1ppp/8/4p3/4P3/5N2/PPPP1PPP/RNBQKB1R b KQkq -");
    assert(partial.observe(next, 0) && partial.completed == 12);
}

static void testOpacity() {
    motion::OverlayOpacity levels;
    assert(levels.effective(levels.arrows)==.7f && levels.effective(levels.queue)==1);
    levels.button=0;
    levels.premove=.5f;
    levels.master=.5f;
    assert(levels.effective(levels.button)==0 && levels.effective(levels.premove)==.25f);
    for (int i=0; i<=100; ++i) {
        levels.master=i/100.f;
        for (int j=0; j<=100; ++j) {
            float alpha=j/100.f;
            levels.hidden=true;
            assert(levels.effective(alpha)==0);
            levels.hidden=false;
            assert(std::abs(levels.effective(alpha)-i*j/10000.f)<1e-6);
        }
    }
    assert(levels.premove==.5f && levels.effective(NAN)==0);
    assert(levels.effective(2)==1 && levels.effective(-1)==0);
    std::puts("Overlay opacity, mute and restore tests passed");
}

int main() {
    testOpacity();
    testClocks();
    testIncrements();
    testPressure();
    testPacing();
    testLongThinks();
    testPracticeDecisions();
    testClockReplays();
    testBoardStability();
    testOpening();
    std::puts("Auto Play clock, pacing, delay, validation and opening tests passed");
}
