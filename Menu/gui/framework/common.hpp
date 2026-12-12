#pragma once

#ifndef IMGUI_DEFINE_MATH_OPERATORS
#define IMGUI_DEFINE_MATH_OPERATORS
#endif

#include "imgui.h"
#include "imgui_internal.h"

// Let the iOS host expose the actual ImGui hit regions to VoiceOver.
namespace gui {
    inline bool stacked = false;
    enum Role { Button, Toggle, Selected, Slider, Search, Option };
    inline void (*onItem)(const char*, ImRect, Role, const char*) = nullptr;
    inline void Record(const char *label, ImRect rect, Role role=Button, const char *value=nullptr) {
        if (!onItem) return;
        rect.ClipWith(ImGui::GetCurrentWindow()->ClipRect);
        if (rect.GetHeight()>=4 && rect.GetWidth()>=4) onItem(label,rect,role,value);
    }
}
