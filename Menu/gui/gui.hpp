#pragma once
#include "gui/framework/common.hpp"

namespace gui {
    enum Tab { Play, Engines, Openings, Visuals, Analysis, Config, Tab_Count };
    inline bool open = true, hidden = false;
    inline int currentTab = Play;
    inline const ImVec2 menuSize(458.f,373.f);
    inline const ImVec2 menuMinSize(400.f,320.f);
    inline ImVec2 viewportCenter;
    inline ImRect windowRect, viewport;
    inline bool centerWindow = true;
    void GoTo(int tab);
    void Reset(int tab);
    void Render(void (*pageContents)(void*,int), void *context);
    void AnimateDrawData() noexcept;
}
