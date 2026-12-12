#pragma once
#define IMGUI_DEFINE_MATH_OPERATORS
#include "imgui.h"
#include "imgui_internal.h"
#include "Style.h"
#include <unordered_map>

// Native adaptations of transitions.dev: checkbox-check, magnetic-slider,
// number-pop-in, notification-badge, dropdown, tabs and text-state swaps.
namespace anim
{
    inline bool reduced = false;
    inline float Ease(float t, bool spring = false)
    {
        if (reduced) return 1.f;
        if (t <= 0.f) return 0.f;
        if (t >= 1.f) return 1.f;
        float lo = 0, hi = 1;
        for (int i = 0; i < 13; ++i)
        {
            float u = (lo + hi) * .5f;
            float x = spring ? u * (1.02f + u * (-.12f + .10f*u))
                             : u * (.66f + u * (-.24f + .58f*u));
            if (x < t) lo = u; else hi = u;
        }
        float u = (lo + hi) * .5f, v = 1 - u;
        return 1 - v*v*v + (spring ? 1.35f*v*v*u : 0.f);
    }

    struct Track
    {
        float from = 0, target = 0, value = 0;
        double start = 0;
        int frame = -2;
        float To(float next, float duration = .15f, bool spring = false, bool enter = false)
        {
            const double now = ImGui::GetTime();
            if (frame < ImGui::GetFrameCount() - 1)
            {
                from = target = value = enter ? 0.f : next;
                start = now;
            }
            frame = ImGui::GetFrameCount();
            if (target != next) { from = value; target = next; start = now; }
            if (value != target || from != target)
            {
                const float t = float(now - start) / duration;
                if (t >= 1) from = value = target;
                else value = from + (target - from) * Ease(t, spring);
            }
            return value;
        }
    };

    struct Motion
    {
        Track hover, press, appear, select, position, extra;
        ImGuiID previous = 0;
        int last = -2;
        double changed = -10;
        float Pulse(ImGuiID token, float duration = .25f)
        {
            if (last == ImGui::GetFrameCount() - 1 && previous != token) changed = ImGui::GetTime();
            previous = token;
            last = ImGui::GetFrameCount();
            return 1.f - Ease(float(ImGui::GetTime() - changed) / duration);
        }
    };
    inline std::unordered_map<ImGuiID, Motion> states;
    inline Motion& Get(ImGuiID id)
    {
        return states[id];
    }
    inline ImU32 Tint(ImVec4 color, float a)
    {
        color.w *= a;
        return ImGui::ColorConvertFloat4ToU32(color);
    }

    // Affect only vertices emitted by this control; never scale its hit box.
    struct Interaction
    {
        ImDrawList* list;
        int first;
        ImRect bounds;
        float hover, press, reveal, pop = 0;
        Interaction(ImGuiID id, const ImRect& box, bool hot, bool held)
            : list(ImGui::GetWindowDrawList()), first(list->VtxBuffer.Size), bounds(box)
        {
            auto& m = Get(id);
            hover = m.hover.To(hot ? 1.f : 0.f, .15f, false, true);
            press = m.press.To(held ? 1.f : 0.f, held ? .09f : .22f, !held, true);
            reveal = m.appear.To(1.f, .18f, false, true);
        }
        ~Interaction()
        {
            if (!hover && !press && !pop && reveal == 1) return;
            const ImVec2 c = bounds.GetCenter();
            const float scale = 1.f - press * ImMin(.055f, 3.f / ImMax(1.f, bounds.GetWidth())) + pop * .08f;
            for (int i = first; i < list->VtxBuffer.Size; ++i)
            {
                auto& v = list->VtxBuffer[i];
                v.pos.x = c.x + (v.pos.x - c.x) * scale;
                v.pos.y = c.y + (v.pos.y - c.y) * scale + (1-reveal)*3.f + press - pop;
                auto col = ImGui::ColorConvertU32ToFloat4(v.col);
                const float a = col.w;
                col = ImLerp(col, ImVec4(1,1,1,1), .075f*hover + .045f*press);
                col.w = a * reveal;
                v.col = ImGui::ColorConvertFloat4ToU32(col);
            }
        }
    };
    inline float Check(ImGuiID id, bool on, ImVec2 p, float size)
    {
        float t = Get(id).select.To(on ? 1.f : 0.f, on ? .35f : .15f);
        if (t > 0)
        {
            ImVec2 a(p.x+.22f*size,p.y+.50f*size), b(p.x+.44f*size,p.y+.72f*size), c(p.x+.80f*size,p.y+.24f*size);
            auto* d = ImGui::GetWindowDrawList();
            d->PathLineTo(a);
            d->PathLineTo(ImLerp(a,b,ImMin(1.f,t/.34f)));
            if (t > .34f) d->PathLineTo(ImLerp(b,c,(t-.34f)/.66f));
            d->PathStroke(Tint(style::accent, ImMin(t*3.f,1.f)), 0, style::Scaled(2.f));
        }
        return t;
    }
    inline void Field()
    {
        auto& m = Get(ImGui::GetItemID());
        const float focus = m.select.To(ImGui::IsItemActive() ? 1.f : (ImGui::IsItemHovered() ? .45f : 0.f), .25f);
        if (ImGui::IsItemEdited()) m.changed = ImGui::GetTime();
        float pulse = 1.f - Ease(float(ImGui::GetTime()-m.changed)/.25f);
        ImVec2 a = ImGui::GetItemRectMin(), b = ImGui::GetItemRectMax();
        float mid = (a.x+b.x)*.5f;
        ImGui::GetWindowDrawList()->AddRectFilled(ImVec2(ImLerp(mid,a.x,focus), b.y-1-pulse), ImVec2(ImLerp(mid,b.x,focus),b.y), Tint(style::accent,focus));
    }
}
