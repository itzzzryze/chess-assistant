#pragma once

#include "gui/framework/common.hpp"

namespace ksd
{
    bool SliderRow(const char* label, const char* valueText, float* fraction);
    bool SliderInt(const char* label, int* value, int minValue, int maxValue, const char* format = "%d");
    bool SliderFloat(const char* label, float* value, float minValue, float maxValue, const char* format = "%.1f");

    bool SliderDistance(const char* label, int* value, int maxValue);
}
