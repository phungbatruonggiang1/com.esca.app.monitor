// esca-monitor: is the machine making the wrong noise?
//
// One switch, one verdict, and a strip of recent history. Detection is
// turned on and off here, not left running: it costs a round trip to the
// server every two seconds, and a machine that is switched off should not
// be generating alerts about its own silence.
//
// The history strip is the useful part. A single verdict is a coin flip
// near the threshold; a column of them shows whether something is actually
// wrong or one segment happened to score high.

#include <algorithm>
#include <chrono>
#include <cmath>
#include <csignal>
#include <cstdio>
#include <deque>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include <sdbus-c++/sdbus-c++.h>

#include "esca/ui/render.hpp"
#include "esca/ui/window.hpp"

using namespace esca::ui;

namespace {

constexpr const char *kService = "vn.sparc.esca.Anomaly1";
constexpr const char *kPath = "/vn/sparc/esca/Anomaly1";
constexpr const char *kInterface = "vn.sparc.esca.Anomaly1";

volatile std::sig_atomic_t g_quit = 0;
void handle_signal(int) { g_quit = 1; }

constexpr uint32_t kBackground = 0xff101418;
constexpr uint32_t kPanel = 0xff1b2128;
constexpr uint32_t kText = 0xffe8eaed;
constexpr uint32_t kDim = 0xff8a929b;
constexpr uint32_t kGood = 0xffaed581;
constexpr uint32_t kBad = 0xffe57373;
constexpr uint32_t kAlarm = 0xff33151a;

struct Verdict {
    double score = 0.0;
    bool anomaly = false;
};

struct Shared {
    std::mutex mutex;
    bool running = false;
    double threshold = 0.0;
    double last_score = 0.0;
    double last_ms = 0.0;
    uint64_t sequence = 0;
    uint64_t verdicts = 0;
    uint64_t alarms = 0;
    std::string error;
    std::chrono::steady_clock::time_point last_seen {};
    std::deque<Verdict> history;
};

void draw_button(uint32_t *px, int w, int h, int stride, const Rect &r,
                 const std::string &label, uint32_t fill, uint32_t ink, int scale)
{
    fill_rect(px, w, h, stride, r, fill);
    stroke_rect(px, w, h, stride, r, ink, 3);
    const int tw = text_width(label, scale);
    const int th = text_height(scale);
    draw_text(px, w, h, stride, r.x + (r.w - tw) / 2, r.y + (r.h - th) / 2, label, ink,
              scale);
}

} // namespace

int main(int argc, char **argv)
{
    int scale = 3;
    for (int i = 1; i < argc; ++i) {
        const std::string arg = argv[i];
        if (arg == "--scale" && i + 1 < argc)
            scale = std::stoi(argv[++i]);
        else {
            std::fprintf(stderr, "usage: esca-monitor [--scale N]\n");
            return 2;
        }
    }

    std::signal(SIGINT, handle_signal);
    std::signal(SIGTERM, handle_signal);

    Shared shared;

    auto proxy = sdbus::createProxy(sdbus::createSystemBusConnection(),
                                    sdbus::ServiceName { kService },
                                    sdbus::ObjectPath { kPath });

    proxy->uponSignal("AnomalyEvent")
        .onInterface(kInterface)
        .call([&](const uint64_t &sequence, const uint64_t &, const bool &anomaly,
                  const double &score, const double &threshold, const double &ms) {
            std::lock_guard<std::mutex> lock(shared.mutex);
            shared.sequence = sequence;
            shared.last_score = score;
            shared.threshold = threshold;
            shared.last_ms = ms;
            shared.last_seen = std::chrono::steady_clock::now();
            ++shared.verdicts;
            if (anomaly)
                ++shared.alarms;
            shared.history.push_back({ score, anomaly });
            while (shared.history.size() > 180) // about six minutes
                shared.history.pop_front();
            shared.error.clear();
        });

    proxy->uponSignal("FaultEvent")
        .onInterface(kInterface)
        .call([&](const std::string &where, const std::string &what) {
            std::lock_guard<std::mutex> lock(shared.mutex);
            shared.error = where + ": " + what;
        });

    // The service may already be running from a previous session, so the
    // switch starts in whatever state it is actually in rather than off.
    try {
        sdbus::Struct<bool, std::string, uint32_t, uint64_t, uint64_t> state;
        proxy->callMethod("GetState").onInterface(kInterface).storeResultsTo(state);
        std::lock_guard<std::mutex> lock(shared.mutex);
        shared.running = state.get<0>();
    } catch (const sdbus::Error &e) {
        std::lock_guard<std::mutex> lock(shared.mutex);
        shared.error = std::string("service: ") + e.getMessage();
    }

    std::string error;
    Window window;
    if (!window.open("ESCA Monitor", "vn.sparc.esca.monitor", error)) {
        std::fprintf(stderr, "esca-monitor: %s\n", error.c_str());
        return 1;
    }

    while (!g_quit && !window.closed()) {
        if (!window.dispatch()) {
            std::fprintf(stderr, "esca-monitor: compositor went away\n");
            break;
        }

        int w = 0, h = 0, stride = 0;
        uint32_t *px = window.acquire(w, h, stride);
        if (!px)
            continue;

        bool running;
        double score, threshold, ms;
        uint64_t sequence, verdicts, alarms;
        std::string fault;
        std::vector<Verdict> history;
        std::chrono::steady_clock::time_point last_seen;
        {
            std::lock_guard<std::mutex> lock(shared.mutex);
            running = shared.running;
            score = shared.last_score;
            threshold = shared.threshold;
            ms = shared.last_ms;
            sequence = shared.sequence;
            verdicts = shared.verdicts;
            alarms = shared.alarms;
            fault = shared.error;
            last_seen = shared.last_seen;
            history.assign(shared.history.begin(), shared.history.end());
        }

        // A verdict is expected about every two seconds. Going quiet for
        // much longer means the link or the service is gone, and showing
        // the last verdict as if it were current would be a lie.
        const bool stale =
            running && last_seen.time_since_epoch().count() != 0
            && std::chrono::steady_clock::now() - last_seen > std::chrono::seconds(15);
        const bool alarming = running && !stale && !history.empty() && history.back().anomaly;

        fill_rect(px, w, h, stride, { 0, 0, w, h }, alarming ? kAlarm : kBackground);

        const int margin = 24 * scale / 3;
        draw_text(px, w, h, stride, margin, margin / 2, "ESCA Monitor", kDim, scale);

        // --- the verdict ----------------------------------------------------
        const int banner_y = text_height(scale) + margin;
        const int banner_h = h / 4;
        const Rect banner { margin, banner_y, w - 2 * margin, banner_h };

        std::string headline;
        uint32_t ink = kDim;
        if (!running) {
            headline = "OFF";
        } else if (stale) {
            headline = "NO SIGNAL";
            ink = kBad;
        } else if (history.empty()) {
            headline = "LISTENING";
        } else if (alarming) {
            headline = "ABNORMAL";
            ink = kBad;
        } else {
            headline = "NORMAL";
            ink = kGood;
        }

        fill_rect(px, w, h, stride, banner, kPanel);
        stroke_rect(px, w, h, stride, banner, ink, 3);
        const int big = scale + 3;
        draw_text(px, w, h, stride, banner.x + (banner.w - text_width(headline, big)) / 2,
                  banner.y + (banner.h - text_height(big)) / 2, headline, ink, big);

        // --- history ---------------------------------------------------------
        const int strip_y = banner.y + banner.h + margin;
        const int strip_h = h / 4;
        const Rect strip { margin, strip_y, w - 2 * margin, strip_h };
        fill_rect(px, w, h, stride, strip, kPanel);

        if (!history.empty() && threshold > 0.0) {
            // Scaled around the threshold rather than from zero: the
            // interesting range is a narrow band either side of it, and a
            // plot from zero would show a flat line.
            double lo = threshold, hi = threshold;
            for (const Verdict &v : history) {
                lo = std::min(lo, v.score);
                hi = std::max(hi, v.score);
            }
            const double pad = std::max((hi - lo) * 0.15, 1e-6);
            lo -= pad;
            hi += pad;

            const int bar_w = std::max(2, strip.w / 180);
            const int count = std::min<int>(history.size(), strip.w / bar_w);
            for (int i = 0; i < count; ++i) {
                const Verdict &v = history[history.size() - count + i];
                const double t = std::clamp((v.score - lo) / (hi - lo), 0.0, 1.0);
                const int bar_h = std::max(2, static_cast<int>(t * (strip.h - 8)));
                fill_rect(px, w, h, stride,
                          { strip.x + 4 + i * bar_w, strip.y + strip.h - 4 - bar_h,
                            bar_w - 1, bar_h },
                          v.anomaly ? kBad : kGood);
            }

            // Where the line sits that decides it.
            const double t = std::clamp((threshold - lo) / (hi - lo), 0.0, 1.0);
            const int ty = strip.y + strip.h - 4 - static_cast<int>(t * (strip.h - 8));
            for (int x = strip.x + 4; x < strip.x + strip.w - 4; x += 6)
                fill_rect(px, w, h, stride, { x, ty, 3, 1 }, kDim);
        }

        // --- numbers ----------------------------------------------------------
        int y = strip.y + strip.h + margin / 2;
        char line[160];
        std::snprintf(line, sizeof(line), "score %.4f   threshold %.4f   %.0f ms", score,
                      threshold, ms);
        draw_text(px, w, h, stride, margin, y, line, kText, scale - 1);
        y += text_height(scale - 1) + 6;
        std::snprintf(line, sizeof(line), "seq %llu   %llu verdicts   %llu abnormal",
                      static_cast<unsigned long long>(sequence),
                      static_cast<unsigned long long>(verdicts),
                      static_cast<unsigned long long>(alarms));
        draw_text(px, w, h, stride, margin, y, line, kDim, scale - 1);

        if (!fault.empty()) {
            y += text_height(scale - 1) + 6;
            draw_text(px, w, h, stride, margin, y, fault, kBad, scale - 1);
        }

        // --- the switch ---------------------------------------------------------
        const int button_h = text_height(scale) + margin;
        const Rect toggle { margin, h - button_h - margin, w - 2 * margin, button_h };
        draw_button(px, w, h, stride, toggle, running ? "TURN OFF" : "TURN ON", kPanel,
                    running ? kBad : kGood, scale);

        const Input in = window.take_input();
        if (Window::hit(in, toggle.x, toggle.y, toggle.w, toggle.h)) {
            try {
                int32_t rc = 0;
                proxy->callMethod(running ? "Stop" : "Start")
                    .onInterface(kInterface)
                    .storeResultsTo(rc);
                std::lock_guard<std::mutex> lock(shared.mutex);
                if (rc == 0) {
                    shared.running = !running;
                    if (!shared.running)
                        shared.history.clear();
                } else {
                    std::string message;
                    proxy->callMethod("GetErrorMessage")
                        .onInterface(kInterface)
                        .storeResultsTo(message);
                    shared.error = message;
                }
            } catch (const sdbus::Error &e) {
                std::lock_guard<std::mutex> lock(shared.mutex);
                shared.error = e.getMessage();
            }
        }

        window.present();
        std::this_thread::sleep_for(std::chrono::milliseconds(100));
    }

    window.close();
    return 0;
}
