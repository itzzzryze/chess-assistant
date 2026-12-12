#include "gui/framework/combo/combo.hpp"

#include "gui/gui.hpp"
#include "gui/framework/anim.hpp"
#include "gui/framework/search/search.hpp"
#include "gui/framework/style/style.hpp"

namespace ksd
{
    using namespace ImGui;

    static const float kBoxHeight = 15.f;
    static const float kTextInset = 5.f;
    static const float kArrowSize = 3.f;
    static const float kCaptionGap = 2.f;
    static const float kItemHeight = 13.f;

    bool Combo(const char* label, int* current, const char* const items[], int itemCount)
    {
        ImGuiWindow* window = GetCurrentWindow();
        if (window->SkipItems)
        {
            return false;
        }
        if (!MatchesSearch(label))
        {
            return false;
        }

        const ImGuiID id = window->GetID(label);
        const char* captionEnd = FindRenderedTextEnd(label);
        const float textInset = style::Scaled(kTextInset);

        if (captionEnd != label)
        {
            const ImVec2 captionSize = CalcTextSize(label, captionEnd);
            window->DrawList->AddText(window->DC.CursorPos, ImColor(style::text), label, captionEnd);
            window->DC.CursorPos.y += captionSize.y + style::Scaled(kCaptionGap);
        }

        const ImVec2 pos = window->DC.CursorPos;
        const float boxWidth = ImMax(window->WorkRect.Max.x - pos.x, 16.f);
        const ImRect bb(pos, pos + ImVec2(boxWidth, style::Scaled(kBoxHeight+style::rowExtra)));

        ItemSize(bb);
        if (!ItemAdd(bb, id))
        {
            return false;
        }

        gui::Record(label, bb, gui::Button);
        bool isHovered = false;
        bool isHeld = false;
        if (ButtonBehavior(bb, id, &isHovered, &isHeld))
        {
            OpenPopup(label);
        }

        anim::Interaction motion(id, bb, isHovered, isHeld);
        const float expanded = anim::Get(id).select.To(IsPopupOpen(label) ? 1.f : 0.f, .2f);
        const float swap = anim::Get(id).Pulse(*current);
        ImDrawList* drawList = window->DrawList;
        drawList->AddRectFilled(bb.Min, bb.Max, ImColor(style::controlBg));
        drawList->AddRect(bb.Min, bb.Max, ImColor(ImLerp(style::stroke, style::strokeHover, ImMax(motion.hover, expanded))));

        const char* currentText = (*current >= 0 && *current < itemCount) ? items[*current] : "";
        const ImVec2 currentSize = CalcTextSize(currentText);
        drawList->AddText(
            ImVec2(bb.Min.x + textInset + 4.f * swap, bb.Min.y + (bb.GetHeight() - currentSize.y) * 0.5f),
            ImColor(style::textStrong), currentText);

        const float arrowSize = style::Scaled(kArrowSize);
        const ImVec2 arrowCenter(bb.Max.x - textInset - arrowSize, (bb.Min.y + bb.Max.y) * 0.5f);
        const int arrowStart = drawList->VtxBuffer.Size;
        drawList->AddTriangleFilled(
            ImVec2(arrowCenter.x - arrowSize, arrowCenter.y - arrowSize * 0.5f),
            ImVec2(arrowCenter.x + arrowSize, arrowCenter.y - arrowSize * 0.5f),
            ImVec2(arrowCenter.x, arrowCenter.y + arrowSize * 0.7f),
            ImColor(style::textDisabled));

        const float angle = expanded * IM_PI;
        for (int i = arrowStart; i < drawList->VtxBuffer.Size; ++i)
        {
            auto& p = drawList->VtxBuffer[i].pos;
            p = arrowCenter + ImRotate(p - arrowCenter, cosf(angle), sinf(angle));
        }
        bool hasChanged = false;
        const float itemHeight = style::Scaled(kItemHeight+style::rowExtra);

        const float height=itemHeight * itemCount + style::Scaled(4.f);
        const float top=bb.Max.y+height>gui::viewport.Max.y ? bb.Min.y-height : bb.Max.y;
        SetNextWindowPos(ImVec2(bb.Min.x, ImMax(gui::viewport.Min.y,top)));
        SetNextWindowSize(ImVec2(boxWidth, height));
        PushStyleVar(ImGuiStyleVar_WindowPadding, ImVec2(0.f, style::Scaled(2.f)));
        PushStyleVar(ImGuiStyleVar_ItemSpacing, ImVec2(0.f, 0.f));

        if (BeginPopup(label, ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse))
        {
            ImGuiWindow* popup = GetCurrentWindow();
            for (int index = 0; index < itemCount; index++)
            {
                const ImVec2 itemPos = popup->DC.CursorPos;
                const ImRect itemBb(itemPos, itemPos + ImVec2(boxWidth, itemHeight));
                const ImGuiID itemId = popup->GetID(index);

                ItemSize(itemBb);
                if (!ItemAdd(itemBb, itemId))
                {
                    continue;
                }

                gui::Record(items[index],itemBb,gui::Option);
                bool isItemHovered = false;
                bool isItemHeld = false;
                if (ButtonBehavior(itemBb, itemId, &isItemHovered, &isItemHeld))
                {
                    *current = index;
                    hasChanged = true;
                    CloseCurrentPopup();
                }

                anim::Interaction row(itemId, itemBb, isItemHovered, isItemHeld);
                const ImVec4 itemColor = ImLerp(style::text, style::accent, index == *current ? 1.f : row.hover);
                const ImVec2 itemTextSize = CalcTextSize(items[index]);
                popup->DrawList->AddText(
                    ImVec2(itemBb.Min.x + textInset, itemBb.Min.y + (itemHeight - itemTextSize.y) * 0.5f),
                    ImColor(itemColor), items[index]);
            }
            EndPopup();
        }

        PopStyleVar(2);
        return hasChanged;
    }
}
