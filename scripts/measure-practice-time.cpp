// Deterministic target distributions, independent of engine and device latency.
#include "../AutoPlay/Tempo.h"
#include <cstdio>
#include <random>
#include <vector>

using namespace autoplay;

int main() {
    std::mt19937 rng(4812);
    auto draw = [&]() { return rng() / double(rng.max()); };
    struct Clock { double start, increment, left; };
    constexpr Clock clocks[] = {{60,0,45}, {180,2,120}, {180,2,12}, {600,0,120}, {600,0,500}, {900,10,700},
                                {60,0,18}, {120,1,18}, {180,0,180}, {180,0,18}, {180,2,180}, {180,2,60},
                                {180,2,18}, {180,2,5}, {300,0,18}, {300,3,18}};
    const char* names[] = {"opening", "recapture", "normal", "complex", "offer"};
    std::puts("control remaining example median p95 p99 percent_at_least_60s");
    for (auto clock : clocks) {
        for (int type = 0; type < 5; ++type) {
            Decision d;
            d.legal = 30;
            d.moveNumber = 20;
            d.pieces = 21;
            d.observedGain = clock.increment;
            d.startingClock = clock.start;
            switch (type) {
                case 0: d.moveNumber = 4; d.pieces = 32; d.familiar = true; break;
                case 1: d.recapture = d.capture = true; break;
                case 2: d.choices = {.35, 0, false}; break;
                case 3: d.choices = {.92, 1, false}; break;
                case 4: d.riskyExchange = d.materialOffer = true; break;
            }
            const auto level = difficulty(d);
            std::vector<double> times;
            int minutes = 0;
            for (int i = 0; i < 100000; ++i) {
                Deadline timer;
                const double u = draw(), v = draw(), roll = draw();
                timer.plan(0, 0, Timing{}, level, u, v, d, clock.left, 5, roll);
                timer.constrain(0, 0, clock.left, d, level);
                minutes += timer.due >= 60;
                times.push_back(timer.due);
            }
            std::sort(times.begin(), times.end());
            std::printf("%.0f+%.0f %.0f %s %.2f %.2f %.2f %.2f\n", clock.start / 60, clock.increment,
                        clock.left, names[type], times[49999], times[94999], times[98999], minutes / 1000.);
        }
    }
}
