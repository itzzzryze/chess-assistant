#pragma once
#include "gui/framework/common.hpp"

namespace gui {
    enum Tab { Play, Engines, Openings, Visuals, Analysis, Config, Tab_Count };
    inline bool open = true, hidden = false;
    inline int currentTab = Play;
    inline ImRect windowRect, viewport, surface;
    void GoTo(int tab);
    void Reset(int tab);
    void Render(void (*pageContents)(void*,int), void *context);
    void AnimateDrawData() noexcept;
}
