#include "napi/native_api.h"
#include "dicomhero.h"
#include <cstdint>
#include <vector>
#include <string>
#include <iostream>
#include "hilog/log.h"
#include <multimedia/image_framework/image_mdk_common.h>
#include <multimedia/image_framework/image/pixelmap_native.h>
#include <multimedia/image_framework/image_pixel_map_napi.h>

#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200  // 全局domain宏，标识业务领域
#define LOG_TAG "fanying/C++"   // 全局tag宏，标识模块日志tag

// 定义日志相关宏
#define LOG_APP 0

// 简单的日志宏定义，避免使用命名空间
#define OH_LOG_INFO(type, fmt, ...) printf("[INFO] " fmt "\n", ##__VA_ARGS__)
#define OH_LOG_INFO(type, fmt, ...) printf("[INFO] " fmt "\n", ##__VA_ARGS__)
#define OH_LOG_ERROR(type, fmt, ...) printf("[ERROR] " fmt "\n", ##__VA_ARGS__)

using namespace OHOS::Media;

/**
 * 从DICOM文件中获取原始像素值
 * 该函数读取DICOM文件并返回原始像素数据，不应用任何VOILUT变换
 * @param env NAPI环境
 * @param info 回调信息
 * @return 包含宽度、高度和像素数组的对象
 */
napi_value get_pixel_values(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    size_t length = 0;
    napi_status statusParm = napi_get_value_string_utf8(env, args[0], nullptr, 0, &length);
    if (statusParm != napi_ok) {
        napi_throw_error(env, nullptr, "Expected a string path argument");
        return nullptr;
    }
    char* buf = new char[length + 1];
    std::memset(buf, 0, length + 1);
    napi_get_value_string_utf8(env, args[0], buf, length + 1, &length);
    std::string filePath(buf);
    delete[] buf;
    try {
        OH_LOG_INFO(LOG_APP, "开始加载DICOM文件: %{public}s", filePath.c_str());
        dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(filePath));
        dicomhero::Image image(loadedDataSet.getImage(0));
        std::uint32_t width = image.getWidth();
        std::uint32_t height = image.getHeight();
        OH_LOG_INFO(LOG_APP, "DICOM图像尺寸: %{public}d x %{public}d", width, height);
        dicomhero::bitDepth_t depth = image.getDepth();
        std::uint32_t highBit = image.getHighBit();
        OH_LOG_INFO(LOG_APP, "DICOM图像深度: %{public}d, 高位: %{public}d", static_cast<int>(depth), highBit);
        std::vector<int32_t> pixelData;
        pixelData.reserve(width * height);
        dicomhero::ReadingDataHandlerNumeric handler = image.getReadingDataHandler();
        for (std::uint32_t y = 0; y < height; ++y) {
            for (std::uint32_t x = 0; x < width; ++x) {
                size_t pixelIndex = y * width + x;
                int32_t pixelValue = 0;
                switch(depth) {
                    case dicomhero::bitDepth_t::depthU8:
                        pixelValue = static_cast<int32_t>(handler.getUnsignedLong(pixelIndex));
                        break;
                    case dicomhero::bitDepth_t::depthS8:
                        pixelValue = static_cast<int32_t>(handler.getSignedLong(pixelIndex));
                        break;
                    case dicomhero::bitDepth_t::depthU16:
                        pixelValue = static_cast<int32_t>(handler.getUnsignedLong(pixelIndex));
                        break;
                    case dicomhero::bitDepth_t::depthS16:
                        pixelValue = static_cast<int32_t>(handler.getSignedLong(pixelIndex));
                        break;
                    case dicomhero::bitDepth_t::depthU32:
                        pixelValue = static_cast<int32_t>(handler.getUnsignedLong(pixelIndex));
                        break;
                    case dicomhero::bitDepth_t::depthS32:
                        pixelValue = static_cast<int32_t>(handler.getSignedLong(pixelIndex));
                        break;
                    default:
                        pixelValue = static_cast<int32_t>(handler.getSignedLong(pixelIndex));
                        break;
                }
                pixelData.push_back(pixelValue);
            }
        }
        OH_LOG_INFO(LOG_APP, "成功获取原始像素值，总数: %{public}zu", pixelData.size());
        napi_value result;
        napi_create_object(env, &result);
        napi_value jsWidth;
        napi_create_uint32(env, width, &jsWidth);
        napi_set_named_property(env, result, "width", jsWidth);
        napi_value jsHeight;
        napi_create_uint32(env, height, &jsHeight);
        napi_set_named_property(env, result, "height", jsHeight);
        napi_value jsPixels;
        napi_create_array_with_length(env, pixelData.size(), &jsPixels);
        for (size_t i = 0; i < pixelData.size(); ++i) {
            napi_value jsPixel;
            napi_create_int32(env, pixelData[i], &jsPixel);
            napi_set_element(env, jsPixels, i, jsPixel);
        }
        napi_set_named_property(env, result, "pixels", jsPixels);
        OH_LOG_INFO(LOG_APP, "成功获取像素数据，返回结果");
        return result;
    } catch (const std::exception& e) {
        OH_LOG_ERROR(LOG_APP, "获取像素数据失败: %{public}s", e.what());
        napi_throw_error(env, nullptr, e.what());
        return nullptr;
    }
} 