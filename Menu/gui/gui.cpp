#include "gui/gui.hpp"
#include "gui/framework/anim.hpp"
#include <vector>

#include "gui/framework/fonts/fonts.hpp"
#include "gui/framework/search/search.hpp"
#include "gui/framework/style/style.hpp"
#include "gui/framework/tab/tab.hpp"

static const char* const kTabNames[gui::Tab_Count] = { "Auto Play", "Engines", "Openings", "Visuals", "Analysis", "Config" };

static const float kTabRowInset = 6.f;
static const float kContentGap = 0.f;
static const float kPagePadding = 4.f;
static const ImVec2 kWindowPadding(3.f, 3.f);
static const ImVec2 kItemSpacing(8.f, 5.f);

static void ApplyBaseStyle() noexcept
{
    ImGuiStyle& imStyle = ImGui::GetStyle();

    imStyle.WindowRounding = 0.f;
    imStyle.ChildRounding = 0.f;
    imStyle.FrameRounding = 0.f;
    imStyle.PopupRounding = 0.f;
    imStyle.GrabRounding = 0.f;
    imStyle.ScrollbarRounding = 0.f;

    imStyle.WindowBorderSize = 1.f;
    imStyle.ChildBorderSize = 0.f;
    imStyle.PopupBorderSize = 1.f;
    imStyle.FrameBorderSize = 0.f;

    imStyle.WindowPadding = ImVec2(style::Scaled(kWindowPadding.x), style::Scaled(kWindowPadding.y));
    imStyle.ItemSpacing = ImVec2(style::Scaled(kItemSpacing.x), style::Scaled(kItemSpacing.y));

    imStyle.Colors[ImGuiCol_WindowBg] = style::headerBg;
    imStyle.Colors[ImGuiCol_ChildBg] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_PopupBg] = style::listRowEven;
    imStyle.Colors[ImGuiCol_Border] = style::windowBorder;
    imStyle.Colors[ImGuiCol_Text] = style::text;
    imStyle.Colors[ImGuiCol_TextDisabled] = style::textDisabled;
    imStyle.Colors[ImGuiCol_TextSelectedBg] = ImVec4(style::accent.x, style::accent.y, style::accent.z, 0.3f);

    imStyle.Colors[ImGuiCol_ResizeGrip] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_ResizeGripHovered] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_ResizeGripActive] = ImVec4(0.f, 0.f, 0.f, 0.f);

    imStyle.Colors[ImGuiCol_SeparatorHovered] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_SeparatorActive] = ImVec4(0.f, 0.f, 0.f, 0.f);

    imStyle.Colors[ImGuiCol_NavCursor] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_NavWindowingHighlight] = ImVec4(0.f, 0.f, 0.f, 0.f);
    imStyle.Colors[ImGuiCol_NavWindowingDimBg] = ImVec4(0.f, 0.f, 0.f, 0.f);
}

static void DrawTitle(ImDrawList* drawList, const ImVec2& pos) noexcept
{
    ImGui::PushFont(fonts::bold, style::Scaled(style::titleSize));

    const ImVec2 sizeChess = ImGui::CalcTextSize("chess");
    const ImVec2 sizeAssistant = ImGui::CalcTextSize("assistant");

    drawList->AddText(pos, ImColor(style::titleText), "chess");
    drawList->AddText(ImVec2(pos.x + sizeChess.x, pos.y), ImColor(style::accent), "assistant");
    drawList->AddText(ImVec2(pos.x + sizeChess.x + sizeAssistant.x, pos.y), ImColor(style::titleText), ".ios");

    ImGui::PopFont();
}

namespace
{
    // Consume wheel targets before Begin() applies them, keeping hit testing
    // and drawing on the same scroll offset. Accumulate fast wheel ticks.
    void SmoothScroll()
    {
        static std::unordered_map<ImGuiID, anim::Track> scroll;
        for (auto* w : GImGui->Windows)
        {
            if (!w->WasActive || w->ScrollMax.y <= 0 || !(w->Flags & ImGuiWindowFlags_ChildWindow)) continue;
            auto& track = scroll[w->ID];
            if (track.frame < ImGui::GetFrameCount() - 1) track.To(w->Scroll.y);
            float dest = track.target;
            if (w->ScrollTarget.y != FLT_MAX)
            {
                if (!ImGui::GetIO().MouseWheel) { track = {}; continue; }
                dest += w->ScrollTarget.y - w->Scroll.y;
            }
            dest = ImClamp(dest, 0.f, w->ScrollMax.y);
            const float y = track.To(dest, .18f);
            if (y != w->Scroll.y || w->ScrollTarget.y != FLT_MAX) ImGui::SetScrollY(w, y);
        }
    }

    // Keep the last dropdown/color-picker picture only, not a clickable popup,
    // for the 150ms after ImGui releases focus. The menu uses the font atlas.
    struct PopupImage
    {
        std::vector<ImDrawVert> triangles;
        ImVec2 origin;
        double last = 0;
        void Capture(ImDrawList* list, ImVec2 pos)
        {
            last = ImGui::GetTime();
            origin = pos;
            triangles.clear();
            for (const auto& cmd : list->CmdBuffer)
            {
                if (cmd.UserCallback) continue;
                for (unsigned i = 0; i < cmd.ElemCount; ++i)
                    triangles.push_back(list->VtxBuffer[cmd.VtxOffset + list->IdxBuffer[cmd.IdxOffset+i]]);
            }
        }
        void Exit()
        {
            if (triangles.empty() || !GImGui->OpenPopupStack.empty()) return;
            const float t = anim::Ease(float(ImGui::GetTime()-last)/.15f);
            if (t >= 1.f || triangles.size() >= 65535) { triangles.clear(); return; }
            auto* d = ImGui::GetForegroundDrawList();
            d->PrimReserve(int(triangles.size()), int(triangles.size()));
            for (const auto& v : triangles)
            {
                ImVec4 col = ImGui::ColorConvertU32ToFloat4(v.col);
                col.w *= 1.f-t;
                d->PrimVtx(ImLerp(v.pos, origin, .01f*t), v.uv, ImGui::ColorConvertFloat4ToU32(col));
            }
        }
    } popup;

    float visibility = 0.f, pageFade = 1.f, direction = 1.f;
    double pageStart = -1.;
    ImVec2 center;
    ImGuiWindow* page = nullptr;
}

// Transform final geometry so custom colors, nested children and scissor rects
// animate together without changing the saved window size or position.
void gui::AnimateDrawData() noexcept
{
    if (hidden) return;
    const float scale = .96f + .04f * visibility;
    for (ImDrawList* list : ImGui::GetDrawData()->CmdLists)
    {
        auto* owner = list->_OwnerName ? ImGui::FindWindowByName(list->_OwnerName) : nullptr;
        const bool dropdown = owner && (owner->Flags & ImGuiWindowFlags_Popup);
        if (!dropdown && visibility == 1.f && pageFade == 1.f) continue;
        const float reveal = dropdown ? anim::Get(owner->ID).extra.To(1.f, .25f, false, true) : 1.f;
        bool content = false;
        if (page && pageFade < 1.f)
            for (auto* w = owner; w; w = w->ParentWindow)
                if (w == page) { content = true; break; }
        const float alpha = visibility * reveal * (content ? pageFade : 1.f);
        const float dx = content ? direction * style::Scaled(8.f) * (1.f - pageFade) : 0.f;
        const auto transform = [&](float& x, float& y) {
            if (dropdown)
            {
                x = ImLerp(x, owner->Pos.x, .03f * (1.f - reveal));
                y = ImLerp(y, owner->Pos.y, .03f * (1.f - reveal));
            }
            x = center.x + (x + dx - center.x) * scale;
            y = center.y + (y - center.y) * scale;
        };
        for (auto& vertex : list->VtxBuffer)
        {
            transform(vertex.pos.x, vertex.pos.y);
            const unsigned a = (vertex.col & IM_COL32_A_MASK) >> IM_COL32_A_SHIFT;
            vertex.col = (vertex.col & ~IM_COL32_A_MASK) | (unsigned(a * alpha + .5f) << IM_COL32_A_SHIFT);
        }
        for (auto& cmd : list->CmdBuffer)
        {
            auto& r = cmd.ClipRect;
            transform(r.x, r.y);
            transform(r.z, r.w);
        }
        if (dropdown) popup.Capture(list, owner->Pos);
    }
}

namespace {
    bool target = false;
    double start = 0.;
    float from = 0.f;
}

void gui::GoTo(int tab)
{
    direction = tab > currentTab ? 1.f : -1.f;
    pageStart = ImGui::GetTime();
    currentTab = tab;
}

void gui::Reset(int tab)
{
    currentTab = tab;
    open = centerWindow = true;
    target = hidden = false;
    from = visibility = 0;
    pageStart = -1.;
    popup = {};
    anim::states.clear();
    ksd::ClearSearch();
}

void gui::Render(void (*pageContents)(void*,int), void *context)
{
    using namespace ImGui;
    const double now = ImGui::GetTime();
    if (target != open)
    {
        target = open;
        start = now;
        from = visibility;
        if (!open) ImGui::ClosePopupsOverWindow(nullptr, false);
    }
    const float progress = anim::Ease(ImMin(1.f, float((now - start) / (open ? .250 : .150))));
    visibility = open ? from + (1.f - from) * progress : from * (1.f - progress);
    hidden = !open && visibility == 0.f;
    page = nullptr;
    if (hidden) return;

    SmoothScroll();

    ApplyBaseStyle();

    const ImVec2 scaledSize(style::Scaled(menuSize.x), style::Scaled(menuSize.y));

    if (centerWindow) {
        SetNextWindowSize(scaledSize, ImGuiCond_Always);
        SetNextWindowPos(viewportCenter - scaledSize * .5f, ImGuiCond_Always);
        centerWindow = false;
    }

    ImGui::SetNextWindowSizeConstraints(
        ImVec2(style::Scaled(menuMinSize.x), style::Scaled(menuMinSize.y)),
        ImMax(scaledSize,viewport.GetSize()));

    const ImGuiWindowFlags windowFlags = ImGuiWindowFlags_NoTitleBar
        | ImGuiWindowFlags_NoCollapse
        | ImGuiWindowFlags_NoScrollbar
        | ImGuiWindowFlags_NoScrollWithMouse
        | (open ? 0 : ImGuiWindowFlags_NoInputs);

    if (ImGui::Begin("###ChessAssistant", &open, windowFlags))
    {
        ImGui::PushFont(fonts::body, style::Scaled(style::textSize));

        ImVec2 rawPos = ImGui::GetWindowPos();
        const ImVec2 rawSize = ImGui::GetWindowSize();
        // Keep the title reachable after dragging or resizing. A zoomed window
        // can still be panned all the way to either edge using its header.
        if (viewport.GetWidth() > 0) {
            const ImVec2 limit = viewport.Max - rawSize;
            rawPos = ImClamp(rawPos, ImMin(viewport.Min, limit), ImMax(viewport.Min, limit));
        }
        center = ImVec2(rawPos.x + rawSize.x * .5f, rawPos.y + rawSize.y * .5f);
        ImGui::SetWindowPos(ImVec2(IM_TRUNC(rawPos.x), IM_TRUNC(rawPos.y)));
        ImGui::SetWindowSize(ImVec2(IM_TRUNC(rawSize.x), IM_TRUNC(rawSize.y)));

        ImDrawList* drawList = ImGui::GetWindowDrawList();
        const ImVec2 windowPos = ImGui::GetWindowPos();
        windowRect = ImRect(windowPos,windowPos+rawSize);
        const float windowWidth = ImGui::GetWindowWidth();
        const float titleHeight = style::Scaled(style::titleBarHeight);
        const float tabHeight = style::Scaled(style::tabBarHeight);
        const float tabRowBottom = windowPos.y + titleHeight + tabHeight;

        drawList->AddRectFilled(
            windowPos,
            ImVec2(windowPos.x + windowWidth, tabRowBottom),
            ImColor(style::headerBg));

        DrawTitle(drawList, ImVec2(windowPos.x + style::Scaled(6.f), windowPos.y + style::Scaled(2.f)));

        // Touch equivalent of the desktop Insert key.
        const float closeWidth = style::Scaled(18.f);
        SetCursorPos(ImVec2(windowWidth-closeWidth-3,0));
        if (InvisibleButton("##close",ImVec2(closeWidth,titleHeight))) open=false;
        gui::Record("Close",ImRect(GetItemRectMin(),GetItemRectMax()));
        const auto mid=GetItemRectMin()+ImVec2(closeWidth*.5f,titleHeight*.5f);
        const float d=style::Scaled(3.f);
        ImColor stroke(IsItemHovered() ? style::accent : style::text);
        drawList->AddLine(mid-ImVec2(d,d),mid+ImVec2(d,d),stroke);
        drawList->AddLine(mid-ImVec2(-d,d),mid+ImVec2(-d,d),stroke);

        if (ksd::searchEnabled)
        {
            const float searchWidth = style::Scaled(110.f);
            ImGui::SetCursorPos(ImVec2(
                windowWidth - style::Scaled(kTabRowInset) - closeWidth - searchWidth,
                style::Scaled(2.f)));
            ksd::SearchInput(searchWidth);
        }
        else
        {
            ksd::ClearSearch();
        }

        drawList->AddLine(
            ImVec2(windowPos.x + style::Scaled(kTabRowInset), tabRowBottom),
            ImVec2(windowPos.x + windowWidth - style::Scaled(kTabRowInset), tabRowBottom),
            ImColor(style::stroke));

        const ImVec2 contentMin(
            windowPos.x + style::Scaled(kTabRowInset),
            tabRowBottom + style::Scaled(kContentGap));
        const ImVec2 contentMax(
            windowPos.x + windowWidth - style::Scaled(kTabRowInset),
            windowPos.y + ImGui::GetWindowHeight() - style::Scaled(kTabRowInset));
        drawList->AddRectFilled(contentMin, contentMax, ImColor(style::panelBg));

        const float wellEdge = style::Scaled(1.f);
        drawList->AddRectFilled(
            ImVec2(contentMin.x, contentMin.y),
            ImVec2(contentMax.x, contentMin.y + wellEdge), ImColor(style::tabBorder));
        drawList->AddRectFilled(
            ImVec2(contentMin.x, contentMin.y),
            ImVec2(contentMin.x + wellEdge, contentMax.y), ImColor(style::tabBorder));

        drawList->AddRectFilled(
            ImVec2(contentMax.x - wellEdge, contentMin.y),
            ImVec2(contentMax.x, contentMax.y), ImColor(style::windowBorder));
        drawList->AddRectFilled(
            ImVec2(contentMin.x, contentMax.y - wellEdge),
            ImVec2(contentMax.x, contentMax.y), ImColor(style::windowBorder));

        const ImVec2 gripCorner(
            windowPos.x + windowWidth - style::Scaled(2.f),
            windowPos.y + ImGui::GetWindowHeight() - style::Scaled(2.f));
        const float gripSize = style::Scaled(6.f);
        drawList->AddTriangleFilled(
            gripCorner,
            ImVec2(gripCorner.x - gripSize, gripCorner.y),
            ImVec2(gripCorner.x, gripCorner.y - gripSize),
            ImColor(style::stroke));

        ImGui::SetCursorPos(ImVec2(style::Scaled(kTabRowInset), titleHeight));
        for (int index = 0; index < Tab_Count; index++)
        {
            if (index > 0)
            {
                ImGui::SameLine(0.f, 0.f);
            }

            if (ksd::TopTab(kTabNames[index], currentTab == index) && index != currentTab)
            {
                GoTo(index);
            }
        }

        ImGui::SetCursorPos(ImVec2(
            style::Scaled(kTabRowInset) + wellEdge,
            titleHeight + tabHeight + style::Scaled(kContentGap) + wellEdge));
        const ImVec2 pageSize(
            contentMax.x - contentMin.x - wellEdge * 2.f,
            contentMax.y - contentMin.y - wellEdge * 2.f);

        ImGui::PushStyleVar(ImGuiStyleVar_WindowPadding,
            ImVec2(style::Scaled(kPagePadding), style::Scaled(kPagePadding)));
        const bool isPageVisible = ImGui::BeginChild(
            "##content", pageSize, ImGuiChildFlags_AlwaysUseWindowPadding, ImGuiWindowFlags_NoScrollbar);
        ImGui::PopStyleVar();

        page = ImGui::GetCurrentWindow();
        pageFade = anim::Ease(ImMin(1.f, float((now - pageStart) / .250)));
        if (isPageVisible)
        {
            pageContents(context,currentTab);
        }
        ImGui::EndChild();

        ImGui::PopFont();
    }

    ImGui::End();
    popup.Exit();
}
