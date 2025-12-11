#include "napi/native_api.h"
#include "dicomhero.h"
#include "dicomDictionary.h"
#include <cstdint>
#include <iostream>
#include <list>
#include <multimedia/image_framework/image/pixelmap_native.h>
//#include <multimedia/image_framework/image_mdk_common.h>
#include <multimedia/image_framework/image_pixel_map_mdk.h>
#include <multimedia/image_framework/image_pixel_map_napi.h>
//#include <multimedia/image_framework/image_source_mdk.h>
#include <stdlib.h>
#include <dirent.h>
#include <sys/stat.h>
#include <unistd.h>
#include <string>
#include <vector>
#include <stdexcept>
#include "hilog/log.h"

#include <regex>
#include <algorithm>
#undef LOG_DOMAIN
#undef LOG_TAG
#define LOG_DOMAIN 0x3200  // 全局domain宏，标识业务领域
#define LOG_TAG "fanying/C++"   // 全局tag宏，标识模块日志tag

#include <sstream>
#include <iomanip>
#include <codecvt>
#include <locale>
#include <string>

#include "dataSet.h"
#include "fileStreamInput.h"

struct OhosPixelMapInfo {
    /** Image width, in pixels. */
    uint32_t width;
    /** Image height, in pixels. */
    uint32_t height;
    /** Number of bytes per row. */
    uint32_t rowSize;
    /** Pixel format. */
    int32_t pixelFormat;
};

static napi_value InternalLoadDicom(napi_env env, const char* path);
static napi_value InternalLoadDicomMessage(napi_env env, const char* path);
static napi_value load_dicom(napi_env env, napi_callback_info info)
{
    // 获取ArkTS传来的文件路径
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    
    // 获取字符串的长度
    size_t length = 0;
    // 获取传参状态
    napi_status statusParm = napi_get_value_string_utf8(env, args[0], nullptr, 0, &length);
    
    // 传参检查，传入一个非字符串 
    if (statusParm != napi_ok) {
        return nullptr;
    }
    
    // 获取字符串参数
    char* buf = new char[length + 1];
    std::memset(buf, 0, length + 1);
    napi_get_value_string_utf8(env, args[0], buf, length + 1, &length);
    std::string filePath(buf); // path: "/storage/Users/currentUser/Download/000001.dcm"
    
    dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(filePath));
    
    // Retrieve the first image (index = 0)
    dicomhero::Image image(loadedDataSet.getImageApplyModalityTransform(0));
    
    // Get the color space
    std::string colorSpace = image.getColorSpace();
    
    // Get the size in pixels
    std::uint32_t dcmWidth = image.getWidth();
    std::uint32_t dcmHeight = image.getHeight();
    dicomhero::TransformsChain chain;
    if(dicomhero::ColorTransformsFactory::isMonochrome(image.getColorSpace()))
    {
        // Allocate a VOILUT transform. If the DataSet does not contain any pre-defined
        // settings then we will find the optimal ones.
        std::shared_ptr<dicomhero::VOILUT> pVoilutTransform;
        // Retrieve the VOIs (center/width pairs)
        dicomhero::vois_t vois = loadedDataSet.getVOIs();
        // Retrieve the LUTs
        std::list<dicomhero::LUT> luts;
        for(size_t scanLUTs(0); ; ++scanLUTs){
            try{
                luts.push_back(loadedDataSet.getLUT(dicomhero::TagId(dicomhero::tagId_t::VOILUTSequence_0028_3010), scanLUTs));
            }
            catch(const dicomhero::MissingDataElementError&)
            {
                break;
            }
        }
        if(!vois.empty()){
            pVoilutTransform.reset(new dicomhero::VOILUT(vois[0]));
        }
        else if(!luts.empty()){
            pVoilutTransform.reset(new dicomhero::VOILUT(luts.front()));
        }
        else{
            pVoilutTransform.reset(new dicomhero::VOILUT(dicomhero::VOILUT::getOptimalVOI(image, 0, 0, dcmWidth, dcmHeight)));
        }
        chain.addTransform(*pVoilutTransform);
    }
    dicomhero::DrawBitmap draw(chain);
    // Ask for the size of the buffer (in bytes)
    size_t requestedBufferSize = draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, 0, 0);
    // Now we allocate the buffer and then ask DrawBitmap to fill it
    std::string buffer(requestedBufferSize, char(0));
    draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, &(buffer.at(0)),requestedBufferSize);
    
    uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data())); 

    napi_value pixelmap=nullptr;
    //创建参数结构体实例，并设置参数
    struct OhosPixelMapCreateOps createOps;
    createOps.width = dcmWidth;
    createOps.height = dcmHeight;
    createOps.pixelFormat = 3;
    createOps.alphaType = 0;
    int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, requestedBufferSize, &pixelmap);
    // 将图像信息添加到输出中
    if (res != IMAGE_RESULT_SUCCESS || pixelmap == nullptr) {
        return nullptr;
    }
    return pixelmap;
}

struct DicomTag {
    std::string tagID;
    std::string tagDes;
    std::string tagVal;
};

static  napi_value  load_dicom_message(napi_env env, napi_callback_info info)
{
    // 获取ArkTS传来的文件路径
    size_t argc = 1;
    napi_value args[1] = {nullptr};
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);

    // 获取字符串的长度
    size_t length = 0;
    // 获取传参状态
    napi_status statusParm = napi_get_value_string_utf8(env, args[0], nullptr, 0, &length);

    // 传参检查，传入一个非字符串 napi_get_value_string_utf8接口会返回napi_string_expected
    if (statusParm != napi_ok) {
        return nullptr;
    }

    // 获取字符串参数
    char* buf = new char[length + 1];
    std::memset(buf, 0, length + 1);
    napi_get_value_string_utf8(env, args[0], buf, length + 1, &length);
    std::string filePath(buf); // path: "/storage/Users/currentUser/Download/000001.dcm"
    // 加载DICOM文件
    dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(filePath));
    
    // 获取标签信息
    std::wstring description0;
    std::string description;  //标签描述
    std::string value;        //标签值
    std::vector<DicomTag> tagsmessage;
    
    // 取出所有标签ID
    dicomhero::tagsIds_t tags= loadedDataSet.getTags();
    for(auto tag : tags){
        try {
            try{
                description0 = dicomhero::DicomDictionary::getUnicodeTagDescription(tag);
                std::wstring_convert<std::codecvt_utf8<wchar_t>> converter;
                description = converter.to_bytes(description0);
            } catch (const std::exception& e) {
                OH_LOG_ERROR(LOG_APP, "description error: %{public}s",e.what());
            }
            value=loadedDataSet.getString(tag, 0);
       OH_LOG_INFO(LOG_APP, "运行后，GroupId:%{public}d, tagId:%{public}d,"
       " description: %{public}s, tagValue: %{public}s", 
        tag.getGroupId(),tag.getTagId(),description.c_str(),value.c_str());
       }catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "tag error: %{public}s",e.what());
        }

        //如果标签值为空则跳过
        if(value.empty())
        {
            continue;
        }
        if(description.empty()){
            description="图像描述";
        }

        // 把tagID转换成字符串形式（eg:00000300）
        std::uint16_t groupId, tagId;
        groupId = tag.getGroupId();
        tagId = tag.getTagId();
        std::ostringstream oss;
        oss << "(" 
            << std::hex << std::setw(4) << std::setfill('0') << groupId
            << ","
            << std::hex << std::setw(4) << std::setfill('0') << tagId
            << ")";
            // 把当前tagID对应的标签ID、标签描述、标签值放入结构体中，并把结构体放入存放所有标签的容器中
        DicomTag dicomtag;
        dicomtag.tagID = oss.str();
        dicomtag.tagDes = description;
        dicomtag.tagVal = value;
        tagsmessage.push_back(dicomtag);
    }
    
    // 获取患者姓名
    std::string patientName;
    try {
        patientName = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientName_0010_0010), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取患者性别
    std::string patientGender;
     try {
        patientGender = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientSex_0010_0040), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取患者id
    std::string patientId;
    try {
        patientId = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientID_0010_0020), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取实例号
    std::string instanceId;
    try {
        instanceId = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::SOPInstanceUID_0008_0018), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }
    // 获取序列实例UID
    std::string SeriesInstanceUID;
    try {
        SeriesInstanceUID = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::SeriesInstanceUID_0020_000E), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
        SeriesInstanceUID="Unknown";
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }
    
    // 创建返回对象
    napi_value result;
    napi_create_object(env, &result);
    
    // 创建 JavaScript 数组
    napi_value jsArray;
    napi_status status = napi_create_array(env, &jsArray);
    if (status != napi_ok) {
        // 处理错误，例如抛出异常
        napi_throw_error(env, nullptr, "Failed to create JS array");
        return nullptr;
    }
    
    // 遍历 tagsmessage 并填充数组
    for (size_t i = 0; i < tagsmessage.size(); ++i) {
        const DicomTag& tag = tagsmessage[i];

        // 创建单个 DICOM 标签的 JS 对象
        napi_value jsObj;
        status = napi_create_object(env, &jsObj);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create JS object");
            return nullptr;
        }

        // 设置 tagID
        napi_value idValue;
        status = napi_create_string_utf8(env, tag.tagID.c_str(), tag.tagID.size(), &idValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagID string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagID", idValue);

        // 设置 tagDes
        napi_value desValue;
        status = napi_create_string_utf8(env, tag.tagDes.c_str(), tag.tagDes.size(), &desValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagDes string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagDes", desValue);

        // 设置 tagVal
        napi_value valValue;
        status = napi_create_string_utf8(env, tag.tagVal.c_str(), tag.tagVal.size(), &valValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagVal string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagVal", valValue);

        // 将对象添加到数组
        status = napi_set_element(env, jsArray, i, jsObj);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to set array element");
            return nullptr;
        }
    }
    // 将数组挂载到 result 对象的 "tags" 属性下
    status = napi_set_named_property(env, result, "tags", jsArray);
    if (status != napi_ok) {
        napi_throw_error(env, nullptr, "Failed to set tags property");
        return nullptr;
    }
    
    // 添加患者姓名
    napi_value jsPatientName;
    napi_create_string_utf8(env, patientName.c_str(), patientName.size(), &jsPatientName);
    napi_set_named_property(env, result, "patientName", jsPatientName);

    // 添加患者性别
    napi_value jspatientGender;
    napi_create_string_utf8(env, patientGender.c_str(), patientGender.size(), &jspatientGender);
    napi_set_named_property(env, result, "patientGender", jspatientGender);

    // 添加id
    napi_value jspatientId;
    napi_create_string_utf8(env, patientId.c_str(), patientId.size(), &jspatientId);
    napi_set_named_property(env, result, "patientId", jspatientId);

    // 添加实例号
    napi_value jsinstanceId;
    napi_create_string_utf8(env, instanceId.c_str(), instanceId.size(), &jsinstanceId);
    napi_set_named_property(env, result, "instanceId", jsinstanceId);
    
    // 添加序列实例UID
    napi_value jsSeriesInstanceUID;
    napi_create_string_utf8(env, SeriesInstanceUID.c_str(), SeriesInstanceUID.size(), &jsSeriesInstanceUID);
    napi_set_named_property(env, result, "SeriesInstanceUID", jsSeriesInstanceUID);

    return result;
}
// 内部加载DICOM序列的函数
static napi_value InternalLoadDicomSeries(napi_env env, const char* folderPath) {
    // 遍历目录
    DIR* dir = opendir(folderPath);

    if (!dir) {
        const char* errorMsg = strerror(errno);
        napi_throw_error(env, "EIO", errorMsg);
        return nullptr;
    }
    
    struct dirent* entry;
    std::vector<std::string> dicomFiles;
    
    while ((entry = readdir(dir)) != nullptr) {
        if (entry->d_type != DT_REG) continue;
        
        std::string filename(entry->d_name);
        size_t dotPos = filename.find_last_of('.');
        if (dotPos == std::string::npos) continue;
        
        std::string extension = filename.substr(dotPos);
        std::transform(extension.begin(), extension.end(), extension.begin(), ::tolower);
        
        if (extension != ".dcm") continue;
        
        std::string fullPath = std::string(folderPath) + "/" + filename;
        dicomFiles.push_back(fullPath);
    }
    closedir(dir);
    //排序
    std::sort(dicomFiles.begin(), dicomFiles.end());
    // 创建结果数组
    napi_value seriesArray;
    napi_create_array(env, &seriesArray);
    
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        napi_value item;
        napi_create_object(env, &item);
        napi_value pixelMap = nullptr;
        napi_value tags = nullptr;
        
        try {
            OH_LOG_INFO(LOG_APP, "正在处理第%{public}zu个DICOM文件: %{public}s", i, dicomFiles[i].c_str());
            
            // 检查文件是否存在
            if (access(dicomFiles[i].c_str(), F_OK) != 0) {
                OH_LOG_ERROR(LOG_APP, "文件不存在: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载DICOM文件
            pixelMap = InternalLoadDicom(env, dicomFiles[i].c_str());
            if (pixelMap == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicom失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载标签信息
            tags = InternalLoadDicomMessage(env, dicomFiles[i].c_str());
            if (tags == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicomMessage失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 获取完整文件路径（用于NAPI调用）和文件名（用于显示）
            std::string fullPath = dicomFiles[i];
            size_t lastSlash = dicomFiles[i].find_last_of("/");
            std::string fileName = dicomFiles[i].substr(lastSlash + 1);
            
            napi_value jsFileName;
            napi_create_string_utf8(env, fullPath.c_str(), fullPath.length(), &jsFileName);
            
            // 组装对象
            napi_set_named_property(env, item, "pixelMap", pixelMap);
            napi_set_named_property(env, item, "tags", tags);
            napi_set_named_property(env, item, "fileName", jsFileName);
            
            OH_LOG_INFO(LOG_APP, "成功处理DICOM文件: %{public}s", dicomFiles[i].c_str());
        } catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "处理DICOM文件时发生异常: %{public}s, 文件: %{public}s", e.what(), dicomFiles[i].c_str());
        }
        
        napi_set_element(env, seriesArray, i, item);
    }

    // 创建最终结果对象
    napi_value result;
    napi_create_object(env, &result);
    
    // 添加默认值
    napi_value success;
    napi_get_boolean(env, false, &success);
    napi_set_named_property(env, result, "success", success);
    
    napi_value total;
    napi_create_uint32(env, dicomFiles.size(), &total);
    napi_set_named_property(env, result, "total", total);
    
    napi_set_named_property(env, result, "series", seriesArray);
    
    return result;
}

// 导出的load_dicom_series函数
static napi_value load_dicom_series(napi_env env, napi_callback_info info) {
    OH_LOG_ERROR(LOG_APP, "*** load_dicom_series函数被调用 ***");
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    
    // 获取文件夹路径
    char folderPath[1024];
    size_t path_len;
    napi_get_value_string_utf8(env, args[0], folderPath, sizeof(folderPath), &path_len);
    std::cout<<folderPath<<std::endl;
    

    // 遍历目录
    DIR* dir = opendir(folderPath);

    if (!dir) {  // 添加空指针检查
        const char* errorMsg = strerror(errno);
        napi_throw_error(env, "EIO", errorMsg); // 抛出具体错误
        return nullptr;
    }
    
    struct dirent* entry;
    std::vector<std::string> dicomFiles;
    
    while ((entry = readdir(dir)) != nullptr) {
        if (entry->d_type != DT_REG) continue;
        
        std::string filename(entry->d_name);
        size_t dotPos = filename.find_last_of('.');
        if (dotPos == std::string::npos) continue;
        
        std::string extension = filename.substr(dotPos);
        std::transform(extension.begin(), extension.end(), extension.begin(), ::tolower);
        
        if (extension != ".dcm") continue;
        
        std::string fullPath = std::string(folderPath) + "/" + filename;
        dicomFiles.push_back(fullPath);
    }
    closedir(dir);
    //对dicom序列名称进行排
    std::sort(dicomFiles.begin(),dicomFiles.end());
    // 创建结果数组
    napi_value seriesArray;
    napi_create_array(env, &seriesArray);
    
    // 测试日志 - 确认C++代码是否运行
    OH_LOG_INFO(LOG_APP, "=== 开始处理DICOM序列，文件数量: %{public}zu ===", dicomFiles.size());
    
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        napi_value item;
        napi_create_object(env, &item);
        napi_value pixelMap = nullptr;
        napi_value tags = nullptr;
        bool itemSuccess = false;
        
        try {
            OH_LOG_INFO(LOG_APP, "正在处理第%{public}zu个DICOM文件: %{public}s", i, dicomFiles[i].c_str());
            
            // 检查文件是否存在
            if (access(dicomFiles[i].c_str(), F_OK) != 0) {
                OH_LOG_ERROR(LOG_APP, "文件不存在: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载DICOM文件
            pixelMap = InternalLoadDicom(env, dicomFiles[i].c_str());
            if (pixelMap == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicom失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载标签信息
            tags = InternalLoadDicomMessage(env, dicomFiles[i].c_str());
            if (tags == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicomMessage失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 获取完整文件路径（用于NAPI调用）和文件名（用于显示）
            std::string fullPath = dicomFiles[i];
            size_t lastSlash = dicomFiles[i].find_last_of("/");
            std::string fileName = dicomFiles[i].substr(lastSlash + 1);
            
            napi_value jsFileName;
            napi_create_string_utf8(env, fullPath.c_str(), fullPath.length(), &jsFileName);
            
            // 组装对象
            napi_set_named_property(env, item, "pixelMap", pixelMap);
            napi_set_named_property(env, item, "tags", tags);
            napi_set_named_property(env, item, "fileName", jsFileName);
            
            itemSuccess = true;
            OH_LOG_INFO(LOG_APP, "成功处理DICOM文件: %{public}s", dicomFiles[i].c_str());
        } catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "处理DICOM文件时发生异常: %{public}s, 文件: %{public}s", e.what(), dicomFiles[i].c_str());
        }
        
        // 只有当项目成功处理时才添加到数组中
        if (itemSuccess) {
            napi_set_element(env, seriesArray, i, item);
            OH_LOG_INFO(LOG_APP, "DICOM项目已添加到序列数组: %{public}s", dicomFiles[i].c_str());
        } else {
            OH_LOG_ERROR(LOG_APP, "DICOM项目处理失败，跳过: %{public}s", dicomFiles[i].c_str());
        }
    }

    // 创建最终结果对象
    napi_value result;
    napi_create_object(env, &result);
    
    // 检查是否有成功的项目
    bool hasSuccess = false;
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        napi_value item;
        napi_get_element(env, seriesArray, i, &item);
        napi_value pixelMap;
        napi_get_named_property(env, item, "pixelMap", &pixelMap);
        if (pixelMap != nullptr) {
            hasSuccess = true;
            break;
        }
    }
    
    // 设置success状态
    napi_value success;
    napi_get_boolean(env, hasSuccess, &success);
    napi_set_named_property(env, result, "success", success);
    
    OH_LOG_INFO(LOG_APP, "DICOM序列加载完成，成功项目数: %{public}zu, 总项目数: %{public}zu", 
        hasSuccess ? 1 : 0, dicomFiles.size());

    napi_value total;
    napi_create_uint32(env, dicomFiles.size(), &total);
    napi_set_named_property(env, result, "total", total);

    napi_set_named_property(env, result, "series", seriesArray);

    return result;
}

static napi_value load_dicom_series_phone(napi_env env, napi_callback_info info) {
    size_t argc = 1;
    napi_value args[1];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    uint32_t size=0;
    napi_get_array_length(env,args[0],&size);
    
    std::vector<std::string> dicomFiles;
    
    for(int i=0;i<size;i++) {
        napi_value fileresult;
        napi_get_element(env, args[0], i, &fileresult);
        
        // 获取字符串的长度
        size_t length = 0;
        // 获取传参状态
        napi_status statusParm = napi_get_value_string_utf8(env, fileresult, nullptr, 0, &length);
        
        // 传参检查，传入一个非字符串 
        if (statusParm != napi_ok) {
            return nullptr;
        }
        
        // 获取字符串参数
        char* buf = new char[length + 1];
        std::memset(buf, 0, length + 1);
        napi_get_value_string_utf8(env, fileresult, buf, length + 1, &length);
        std::string filePath(buf); // path: "/storage/Users/currentUser/Download/000001.dcm"
        
        // 获取文件夹路径
        char folderPath[1024];
        size_t path_len;
        napi_get_value_string_utf8(env, fileresult, folderPath, sizeof(folderPath), &path_len);
        std::cout<<folderPath<<std::endl;
        dicomFiles.push_back(folderPath);
    }
    std::sort(dicomFiles.begin(),dicomFiles.end());
    // 创建结果数组
    napi_value seriesArray;
    napi_create_array(env, &seriesArray);
    
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        napi_value item;
        napi_create_object(env, &item);
        napi_value pixelMap = nullptr;
        napi_value tags = nullptr;
        bool itemSuccess = false;
        
        try {
            OH_LOG_INFO(LOG_APP, "正在处理第%{public}zu个DICOM文件: %{public}s", i, dicomFiles[i].c_str());
            
            // 检查文件是否存在
            if (access(dicomFiles[i].c_str(), F_OK) != 0) {
                OH_LOG_ERROR(LOG_APP, "文件不存在: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载DICOM文件
            pixelMap = InternalLoadDicom(env, dicomFiles[i].c_str());
            if (pixelMap == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicom失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 尝试加载标签信息
            tags = InternalLoadDicomMessage(env, dicomFiles[i].c_str());
            if (tags == nullptr) {
                OH_LOG_ERROR(LOG_APP, "InternalLoadDicomMessage失败: %{public}s", dicomFiles[i].c_str());
                continue;
            }
            
            // 获取完整文件路径（用于NAPI调用）和文件名（用于显示）
            std::string fullPath = dicomFiles[i];
            size_t lastSlash = dicomFiles[i].find_last_of("/");
            std::string fileName = dicomFiles[i].substr(lastSlash + 1);
            
            napi_value jsFileName;
            napi_create_string_utf8(env, fullPath.c_str(), fullPath.length(), &jsFileName);
            
            // 组装对象
            napi_set_named_property(env, item, "pixelMap", pixelMap);
            napi_set_named_property(env, item, "tags", tags);
            napi_set_named_property(env, item, "fileName", jsFileName);
            
            itemSuccess = true;
            OH_LOG_INFO(LOG_APP, "成功处理DICOM文件: %{public}s", dicomFiles[i].c_str());
        } catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "处理DICOM文件时发生异常: %{public}s, 文件: %{public}s", e.what(), dicomFiles[i].c_str());
        }
        
        // 只有当项目成功处理时才添加到数组中
        if (itemSuccess) {
            napi_set_element(env, seriesArray, i, item);
            OH_LOG_INFO(LOG_APP, "DICOM项目已添加到序列数组: %{public}s", dicomFiles[i].c_str());
        } else {
            OH_LOG_ERROR(LOG_APP, "DICOM项目处理失败，跳过: %{public}s", dicomFiles[i].c_str());
        }
    }

    // 创建最终结果对象
    napi_value result;
    napi_create_object(env, &result);
    
    // 检查是否有成功的项目
    bool hasSuccess = false;
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        napi_value item;
        napi_get_element(env, seriesArray, i, &item);
        napi_value pixelMap;
        napi_get_named_property(env, item, "pixelMap", &pixelMap);
        if (pixelMap != nullptr) {
            hasSuccess = true;
            break;
        }
    }
    
    // 设置success状态
    napi_value success;
    napi_get_boolean(env, hasSuccess, &success);
    napi_set_named_property(env, result, "success", success);
    
    OH_LOG_INFO(LOG_APP, "DICOM序列加载完成，成功项目数: %{public}zu, 总项目数: %{public}zu", 
        hasSuccess ? 1 : 0, dicomFiles.size());

    napi_value total;
    napi_create_uint32(env, dicomFiles.size(), &total);
    napi_set_named_property(env, result, "total", total);

    napi_set_named_property(env, result, "series", seriesArray);

    return result;
}

// 内部实现函数
static napi_value InternalLoadDicom(napi_env env, const char* path) {
    try {
        OH_LOG_INFO(LOG_APP, "=== InternalLoadDicom开始处理文件: %{public}s ===", path);
        
        dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(path));
        OH_LOG_INFO(LOG_APP, "DICOM数据集加载成功");
        
        // Retrieve the first image (index = 0)
        dicomhero::Image image(loadedDataSet.getImageApplyModalityTransform(0));
        OH_LOG_INFO(LOG_APP, "DICOM图像获取成功");
        
        // Get the color space
        std::string colorSpace = image.getColorSpace();
        OH_LOG_INFO(LOG_APP, "图像颜色空间: %{public}s", colorSpace.c_str());
        
        // Get the size in pixels
        std::uint32_t dcmWidth = image.getWidth();
        std::uint32_t dcmHeight = image.getHeight();
        OH_LOG_INFO(LOG_APP, "图像尺寸: %{public}d x %{public}d", dcmWidth, dcmHeight);
        
        dicomhero::TransformsChain chain;
        if(dicomhero::ColorTransformsFactory::isMonochrome(image.getColorSpace()))
        {
            OH_LOG_INFO(LOG_APP, "处理单色图像，应用VOILUT变换");
            // Allocate a VOILUT transform. If the DataSet does not contain any pre-defined
            // settings then we will find the optimal ones.
            std::shared_ptr<dicomhero::VOILUT> pVoilutTransform;
            // Retrieve the VOIs (center/width pairs)
            dicomhero::vois_t vois = loadedDataSet.getVOIs();
            // Retrieve the LUTs
            std::list<dicomhero::LUT> luts;
            for(size_t scanLUTs(0); ; ++scanLUTs){
                try{
                    luts.push_back(loadedDataSet.getLUT(dicomhero::TagId(dicomhero::tagId_t::VOILUTSequence_0028_3010), scanLUTs));
                }
                catch(const dicomhero::MissingDataElementError&)
                {
                    break;
                }
            }
            if(!vois.empty()){
                pVoilutTransform.reset(new dicomhero::VOILUT(vois[0]));
                OH_LOG_INFO(LOG_APP, "使用预定义VOI变换");
            }
            else if(!luts.empty()){
                pVoilutTransform.reset(new dicomhero::VOILUT(luts.front()));
                OH_LOG_INFO(LOG_APP, "使用预定义LUT变换");
            }
            else{
                pVoilutTransform.reset(new dicomhero::VOILUT(dicomhero::VOILUT::getOptimalVOI(image, 0, 0, dcmWidth, dcmHeight)));
                OH_LOG_INFO(LOG_APP, "使用最优VOI变换");
            }
            chain.addTransform(*pVoilutTransform);
        }
        
        dicomhero::DrawBitmap draw(chain);
        // Ask for the size of the buffer (in bytes)
        size_t requestedBufferSize = draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, 0, 0);
        OH_LOG_INFO(LOG_APP, "请求的缓冲区大小: %{public}zu 字节", requestedBufferSize);
        
        // Now we allocate the buffer and then ask DrawBitmap to fill it
        std::string buffer(requestedBufferSize, char(0));
        draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, &(buffer.at(0)),requestedBufferSize);
        OH_LOG_INFO(LOG_APP, "图像数据绘制完成");
        
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data())); 

        napi_value pixelmap=nullptr;
        //创建参数结构体实例，并设置参数
        struct OhosPixelMapCreateOps createOps;
        createOps.width = dcmWidth;
        createOps.height = dcmHeight;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        
        OH_LOG_INFO(LOG_APP, "创建PixelMap，参数: width=%{public}d, height=%{public}d, pixelFormat=%{public}d, alphaType=%{public}d", 
            createOps.width, createOps.height, createOps.pixelFormat, createOps.alphaType);
        
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, requestedBufferSize, &pixelmap);
        OH_LOG_INFO(LOG_APP, "OH_PixelMap_CreatePixelMap结果: %{public}d", res);
        
        // 将图像信息添加到输出中
        if (res != IMAGE_RESULT_SUCCESS || pixelmap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "PixelMap创建失败: res=%{public}d, pixelmap=%{public}p", res, pixelmap);
            return nullptr;
        }
        
        OH_LOG_INFO(LOG_APP, "=== InternalLoadDicom成功完成，返回PixelMap对象 ===");
        OH_LOG_INFO(LOG_APP, "返回的pixelmap指针: %{public}p", pixelmap);
        return pixelmap;
        
    } catch (const std::exception& e) {
        OH_LOG_ERROR(LOG_APP, "InternalLoadDicom异常: %{public}s", e.what());
        return nullptr;
         } catch (...) {
         OH_LOG_ERROR(LOG_APP, "InternalLoadDicom未知异常");
         return nullptr;
     }
 }


static napi_value InternalLoadDicomMessage(napi_env env, const char* path) {
    // 获取字符串参数
//    char* buf = new char[length + 1];
//    std::memset(buf, 0, length + 1);
//    napi_get_value_string_utf8(env, args[0], buf, length + 1, &length);
//    std::string filePath(buf); // path: "/storage/Users/currentUser/Download/000001.dcm"
    // 加载DICOM文件
    dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(path));
    std::wstring description0;
    std::string description;  //标签描述
    std::string value;        //标签值
    std::vector<DicomTag> tagsmessage;
    
    // 取出所有标签ID
    dicomhero::tagsIds_t tags= loadedDataSet.getTags();
    for(auto tag : tags){
        try {
            try{
                description0 = dicomhero::DicomDictionary::getUnicodeTagDescription(tag);
                std::wstring_convert<std::codecvt_utf8<wchar_t>> converter;
                description = converter.to_bytes(description0);
            } catch (const std::exception& e) {
                OH_LOG_ERROR(LOG_APP, "description error: %{public}s",e.what());
            }
            value=loadedDataSet.getString(tag, 0);
       OH_LOG_INFO(LOG_APP, "运行后，GroupId:%{public}d, tagId:%{public}d,"
       " description: %{public}s, tagValue: %{public}s", 
        tag.getGroupId(),tag.getTagId(),description.c_str(),value.c_str());
       }catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "tag error: %{public}s",e.what());
        }

        //如果标签值为空则跳过
        if(value.empty())
        {
            continue;
        }
        if(description.empty()){
            description="图像描述";
        }

        // 把tagID转换成字符串形式（eg:00000300）
        std::uint16_t groupId, tagId;
        groupId = tag.getGroupId();
        tagId = tag.getTagId();
        std::ostringstream oss;
        oss << "(" 
            << std::hex << std::setw(4) << std::setfill('0') << groupId
            << ","
            << std::hex << std::setw(4) << std::setfill('0') << tagId
            << ")";
            // 把当前tagID对应的标签ID、标签描述、标签值放入结构体中，并把结构体放入存放所有标签的容器中
        DicomTag dicomtag;
        dicomtag.tagID = oss.str();
        dicomtag.tagDes = description;
        dicomtag.tagVal = value;
        tagsmessage.push_back(dicomtag);
    }
    
   // 获取患者姓名
    std::string patientName;
    try {
        patientName = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientName_0010_0010), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取患者性别
    std::string patientGender;
     try {
        patientGender = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientSex_0010_0040), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取患者id
    std::string patientId;
    try {
        patientId = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::PatientID_0010_0020), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }

    // 获取实例号
    std::string instanceId;
    try {
        instanceId = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::SOPInstanceUID_0008_0018), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }
    // 获取序列实例UID
    std::string SeriesInstanceUID;
    try {
        SeriesInstanceUID = loadedDataSet.getString(dicomhero::TagId(dicomhero::tagId_t::SeriesInstanceUID_0020_000E), 0);
    } catch (const dicomhero::MissingDataElementError&) {
       OH_LOG_INFO(LOG_APP, "tagId: MissingDataElementError 异常");
       } catch (const dicomhero::DataHandlerConversionError&) {
          OH_LOG_INFO(LOG_APP, "tagId: DataHandlerConversionError 异常");
       } catch (const dicomhero::MissingTagError&) {
        OH_LOG_INFO(LOG_APP, "tagId: MissingTagError 异常");
       } catch (const dicomhero::MissingGroupError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingGroupError 异常");
       } catch (const dicomhero::MissingBufferError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingBufferError 异常");
       } catch (const dicomhero::MissingItemError&) {
          OH_LOG_INFO(LOG_APP, "tagId: MissingItemError 异常");
       } catch (const dicomhero::CharsetConversionCannotConvert&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionCannotConvert 异常");
       } catch (const dicomhero::CharsetConversionNoSupportedTableError&) {
          OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoSupportedTableError 异常");
        SeriesInstanceUID="Unknown";
       } catch (const dicomhero::CharsetConversionNoTableError&) {
           OH_LOG_INFO(LOG_APP, "tagId: CharsetConversionNoTableError 异常");
       }
    
    // 创建返回对象
    napi_value result;
    napi_create_object(env, &result);
    
    // 创建 JavaScript 数组
    napi_value jsArray;
    napi_status status = napi_create_array(env, &jsArray);
    if (status != napi_ok) {
        // 处理错误，例如抛出异常
        napi_throw_error(env, nullptr, "Failed to create JS array");
        return nullptr;
    }
    
    // 遍历 tagsmessage 并填充数组
    for (size_t i = 0; i < tagsmessage.size(); ++i) {
        const DicomTag& tag = tagsmessage[i];

        // 创建单个 DICOM 标签的 JS 对象
        napi_value jsObj;
        status = napi_create_object(env, &jsObj);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create JS object");
            return nullptr;
        }

        // 设置 tagID
        napi_value idValue;
        status = napi_create_string_utf8(env, tag.tagID.c_str(), tag.tagID.size(), &idValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagID string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagID", idValue);

        // 设置 tagDes
        napi_value desValue;
        status = napi_create_string_utf8(env, tag.tagDes.c_str(), tag.tagDes.size(), &desValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagDes string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagDes", desValue);

        // 设置 tagVal
        napi_value valValue;
        status = napi_create_string_utf8(env, tag.tagVal.c_str(), tag.tagVal.size(), &valValue);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to create tagVal string");
            return nullptr;
        }
        status = napi_set_named_property(env, jsObj, "tagVal", valValue);

        // 将对象添加到数组
        status = napi_set_element(env, jsArray, i, jsObj);
        if (status != napi_ok) {
            napi_throw_error(env, nullptr, "Failed to set array element");
            return nullptr;
        }
    }
    // 将数组挂载到 result 对象的 "tags" 属性下
    status = napi_set_named_property(env, result, "tags", jsArray);
    if (status != napi_ok) {
        napi_throw_error(env, nullptr, "Failed to set tags property");
        return nullptr;
    }
    
    // 添加患者姓名
    napi_value jsPatientName;
    napi_create_string_utf8(env, patientName.c_str(), patientName.size(), &jsPatientName);
    napi_set_named_property(env, result, "patientName", jsPatientName);

    // 添加患者性别
    napi_value jspatientGender;
    napi_create_string_utf8(env, patientGender.c_str(), patientGender.size(), &jspatientGender);
    napi_set_named_property(env, result, "patientGender", jspatientGender);

    // 添加id
    napi_value jspatientId;
    napi_create_string_utf8(env, patientId.c_str(), patientId.size(), &jspatientId);
    napi_set_named_property(env, result, "patientId", jspatientId);

    // 添加实例号
    napi_value jsinstanceId;
    napi_create_string_utf8(env, instanceId.c_str(), instanceId.size(), &jsinstanceId);
    napi_set_named_property(env, result, "instanceId", jsinstanceId);
    
    // 添加序列实例UID
    napi_value jsSeriesInstanceUID;
    napi_create_string_utf8(env, SeriesInstanceUID.c_str(), SeriesInstanceUID.size(), &jsSeriesInstanceUID);
    napi_set_named_property(env, result, "SeriesInstanceUID", jsSeriesInstanceUID);

    return result;
}

// 全局日志标签
//constexpr unsigned int LOG_DOMAIN = 0x3200;
//constexpr const char* LOG_TAG = "DICOM_MPR";

// 像素图类
class Raster{
    public:
    int width;
    int height;
    std::vector<unsigned char> data;  // Assuming RGBA format, 4 bytes per pixel
    Raster(int w, int h) : width(w), height(h) {
        data.resize(w * h * 4); // 4 bytes for RGBA  
    }
    
    unsigned char getVal(int index) const {
        return data[index];
    }

    void setVal(int index, unsigned char value) {
        data[index] = value;
    }
    
    unsigned char getPixelVal(int x, int y, int channel) const {
        return data[(y * width + x) * 4 + channel];
    }

    void setPixelVal(int x, int y, int channel, unsigned char value) {
        data[(y * width + x) * 4 + channel] = value;
    }
};

// MPR类型枚举
enum MPRType {
    AXIAL = 0,
    CORONAL = 1,
    SAGITTAL = 2
};

// 新的MPR重建接口 - 从PixelMap数组重建
static napi_value mpr_reconstruct_from_pixelmap_array(napi_env env, napi_callback_info info) {
    // 解析参数：pixelMapArray, mprType, index
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    
    // 1. 获取PixelMap数组
    napi_value pixelMapArray = args[0];
    bool isArray;
    napi_is_array(env, pixelMapArray, &isArray);
    if (!isArray) {
        OH_LOG_ERROR(LOG_APP, "第一个参数必须是PixelMap数组");
        napi_throw_type_error(env, nullptr, "First parameter must be PixelMap array");
        return nullptr;
    }
    
    // 2. 获取MPR类型
    int32_t mprType;
    napi_get_value_int32(env, args[1], &mprType);
    
    // 3. 获取切片索引
    uint32_t index;
    napi_get_value_uint32(env, args[2], &index);
    
    OH_LOG_INFO(LOG_APP, "MPR重建开始（从PixelMap数组）- MPR类型: %{public}d, 切片索引: %{public}d", mprType, index);
    
    // 4. 获取数组长度
    uint32_t length;
    napi_get_array_length(env, pixelMapArray, &length);
    if (length == 0) {
        OH_LOG_ERROR(LOG_APP, "PixelMap数组为空");
        napi_throw_error(env, nullptr, "PixelMap array is empty");
        return nullptr;
    }
    
    OH_LOG_INFO(LOG_APP, "PixelMap数组长度: %{public}d", length);
    
    // 5. 获取第一个PixelMap的尺寸作为基准（与现有方法保持一致）
    napi_value firstElement;
    napi_get_element(env, pixelMapArray, 0, &firstElement);
    
    // 提取图像的宽度和高度 - 先尝试属性方法，失败后使用备用方法
    napi_value widthValue;
    napi_status widthPropStatus = napi_get_named_property(env, firstElement, "width", &widthValue);
    OH_LOG_INFO(LOG_APP, "获取width属性状态: %{public}d", widthPropStatus);
    
    napi_value heightValue;
    napi_status heightPropStatus = napi_get_named_property(env, firstElement, "height", &heightValue);
    OH_LOG_INFO(LOG_APP, "获取height属性状态: %{public}d", heightPropStatus);
    
    uint32_t width = 512, height = 512; // 默认尺寸
    
    if (widthPropStatus == napi_ok && heightPropStatus == napi_ok) {
        // 尝试通过属性获取尺寸
        napi_status widthValueStatus = napi_get_value_uint32(env, widthValue, &width);
        napi_status heightValueStatus = napi_get_value_uint32(env, heightValue, &height);
        
        OH_LOG_INFO(LOG_APP, "获取width数值状态: %{public}d, height数值状态: %{public}d", widthValueStatus, heightValueStatus);
        
        if (widthValueStatus == napi_ok && heightValueStatus == napi_ok) {
            OH_LOG_INFO(LOG_APP, "通过属性成功获取尺寸: %{public}d x %{public}d", width, height);
        } else {
            OH_LOG_WARN(LOG_APP, "属性方法获取尺寸失败，使用备用方法");
            width = 512; height = 512; // 使用默认值
        }
    } else {
        OH_LOG_WARN(LOG_APP, "无法获取PixelMap的width/height属性，使用备用方法");
        
        // 备用方法：使用固定的常见DICOM图像尺寸
        OH_LOG_WARN(LOG_APP, "使用常见DICOM尺寸512x512作为默认值");
        width = 512; 
        height = 512;
    }
    
    OH_LOG_INFO(LOG_APP, "基准PixelMap尺寸: %{public}d x %{public}d", width, height);
    
    // 验证尺寸的合理性
    if (width == 0 || height == 0 || width > 10000 || height > 10000) {
        OH_LOG_ERROR(LOG_APP, "PixelMap尺寸异常: %{public}d x %{public}d", width, height);
        napi_throw_error(env, nullptr, "Invalid PixelMap dimensions");
        return nullptr;
    }
    
    // 6. 从PixelMap数组创建Raster列表
    std::vector<Raster> rasterList;
    
    for (uint32_t i = 0; i < length; i++) {
        napi_value element;
        napi_get_element(env, pixelMapArray, i, &element);
        
        // 创建Raster对象
        Raster raster(width, height);
        
        // 访问像素数据
        void* pixelAddr = nullptr;
        int32_t result = OHOS::Media::OH_AccessPixels(env, element, &pixelAddr);
        if (result != OHOS::Media::OHOS_IMAGE_RESULT_SUCCESS) {
            OH_LOG_ERROR(LOG_APP, "OH_AccessPixels失败: %{public}d", result);
            continue;
        }
        
        uint8_t *data = static_cast<uint8_t*>(pixelAddr);
        for (int j = 0; j < height; j++) {
            for (int k = 0; k < width; k++) {
                int pixelIndex = (j * width + k) * 4;
                raster.setPixelVal(k, j, 0, data[pixelIndex]);     // R
                raster.setPixelVal(k, j, 1, data[pixelIndex + 1]); // G
                raster.setPixelVal(k, j, 2, data[pixelIndex + 2]); // B
                raster.setPixelVal(k, j, 3, data[pixelIndex + 3]); // A
            }
        }
        OHOS::Media::OH_UnAccessPixels(env, element);
        
        rasterList.push_back(std::move(raster));
        OH_LOG_INFO(LOG_APP, "成功处理第%{public}d个PixelMap", i);
    }
    
    if (rasterList.empty()) {
        OH_LOG_ERROR(LOG_APP, "没有成功处理任何PixelMap");
        napi_throw_error(env, nullptr, "No PixelMaps processed successfully");
        return nullptr;
    }
    
    OH_LOG_INFO(LOG_APP, "开始MPR重建，处理了%{public}zu个切片", rasterList.size());
    
    // 7. 执行MPR重建（复用现有逻辑）
    napi_value pixelMap = nullptr;
    if (mprType == CORONAL) {
        // 冠状面重建逻辑...
        OH_LOG_INFO(LOG_APP, "执行冠状面重建...");
        int height = rasterList[0].height;
        int originalDepth = rasterList.size();
        int interpolatedDepth = originalDepth + (originalDepth - 1)* 2;
        
        Raster coronalRaster(height, interpolatedDepth);
        for (int d = 0; d < interpolatedDepth; d++) {
            int actualIndex = d / 3;
            bool isOriginalSlice = (d % 3 == 0);
            for (int h = 0; h < height; h++) {
                unsigned char val;
                if (isOriginalSlice) {
                    val = rasterList[actualIndex].getPixelVal(index, h, 0);
                } else {
                    int offset = (d % 3 == 1) ? 1 : 2;
                    Raster& raster1 = rasterList[actualIndex];
                    Raster& raster2 = rasterList[std::min(actualIndex + 1, originalDepth - 1)];
                    unsigned char val1 = raster1.getPixelVal(index, h, 0);
                    unsigned char val2 = raster2.getPixelVal(index, h, 0);
                    val = (val1 * (3 - offset) + val2 * offset) / 3;
                }
                coronalRaster.setPixelVal(h, d, 0, val);
                coronalRaster.setPixelVal(h, d, 1, val);
                coronalRaster.setPixelVal(h, d, 2, val);
                coronalRaster.setPixelVal(h, d, 3, 255);
            }
        }
        size_t dataSize = coronalRaster.data.size();
        std::string buffer(dataSize, char(0));
        std::copy(coronalRaster.data.begin(), coronalRaster.data.end(), buffer.begin());
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));
        struct OhosPixelMapCreateOps createOps;
        createOps.width = height;
        createOps.height = interpolatedDepth;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
        if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "冠状面重建失败");
            return nullptr;
        }
    } else if (mprType == SAGITTAL) {
        // 矢状面重建逻辑...
        OH_LOG_INFO(LOG_APP, "执行矢状面重建...");
        int originalDepth = rasterList.size();
        int interpolatedDepth = originalDepth + (originalDepth - 1) * 2;
        int width_r = rasterList[0].width;
        int height_r = rasterList[0].height;

        if (index < 0 || index >= height_r) {
            OH_LOG_ERROR(LOG_APP, "矢状面重建：index越界 index=%d, height=%d", index, height_r);
            napi_throw_range_error(env, nullptr, "Sagittal index out of range");
            return nullptr;
        }
        
        Raster sagittalRaster(width_r, interpolatedDepth);
        for (int d = 0; d < interpolatedDepth; d++) {
            int actualIndex = d / 3;
            bool isOriginalSlice = (d % 3 == 0);

            for (int w = 0; w < width_r; w++) {
                unsigned char val;
                if (isOriginalSlice) {
                    val = rasterList[actualIndex].getPixelVal(w, index, 0);
                } else {
                    int offset = (d % 3 == 1) ? 1 : 2;
                    Raster& raster1 = rasterList[actualIndex];
                    Raster& raster2 = rasterList[std::min(actualIndex + 1, originalDepth - 1)];
                    unsigned char val1 = raster1.getPixelVal(w, index, 0);
                    unsigned char val2 = raster2.getPixelVal(w, index, 0);
                    val = (val1 * (3 - offset) + val2 * offset) / 3;
                }
                sagittalRaster.setPixelVal(w, d, 0, val);
                sagittalRaster.setPixelVal(w, d, 1, val);
                sagittalRaster.setPixelVal(w, d, 2, val);
                sagittalRaster.setPixelVal(w, d, 3, 255);
            }
        }

        size_t dataSize = sagittalRaster.data.size();
        std::string buffer(dataSize, char(0));
        std::copy(sagittalRaster.data.begin(), sagittalRaster.data.end(), buffer.begin());
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));

        struct OhosPixelMapCreateOps createOps;
        createOps.width = width_r;
        createOps.height = interpolatedDepth;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
        if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "矢状面重建失败");
            return nullptr;
        }
    } else if (mprType == AXIAL) {
        // 轴状面直接返回原始切片
        OH_LOG_INFO(LOG_APP, "执行轴状面重建...");
        if (index >= rasterList.size()) {
            OH_LOG_ERROR(LOG_APP, "轴状面索引超出范围: %{public}d >= %{public}zu", index, rasterList.size());
            napi_throw_range_error(env, nullptr, "Axial index out of range");
            return nullptr;
        }
        Raster& raster = rasterList[index];
        size_t dataSize = raster.data.size();
        std::string buffer(dataSize, char(0));
        std::copy(raster.data.begin(), raster.data.end(), buffer.begin());
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));
        struct OhosPixelMapCreateOps createOps;
        createOps.width = width;
        createOps.height = height;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
        if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "轴状面重建失败");
            return nullptr;
        }
    } else {
        OH_LOG_ERROR(LOG_APP, "未知的MPR类型: %{public}d", mprType);
        napi_throw_error(env, nullptr, "Unknown MPR type");
        return nullptr;
    }
    
    OH_LOG_INFO(LOG_APP, "MPR重建完成（从PixelMap数组）");
    return pixelMap;
}

// 新的MPR重建接口
static napi_value mpr_reconstruct_from_dicom_folder(napi_env env, napi_callback_info info) {
    // 解析参数：folderPath, mprType, index
   // OH_LOG_INFO(LOG_APP, "MPR重建");
    size_t argc = 3;
    napi_value args[3];
    napi_get_cb_info(env, info, &argc, args, nullptr, nullptr);
    
    // 1. 获取文件夹路径
    char folderPath[1024];
    size_t path_len;
    napi_get_value_string_utf8(env, args[0], folderPath, sizeof(folderPath), &path_len);

    // 2. 获取MPR类型
    int32_t mprType;
    napi_get_value_int32(env, args[1], &mprType);

    // 3. 获取切片索引
    uint32_t index;
    napi_get_value_uint32(env, args[2], &index);

    OH_LOG_INFO(LOG_APP, "MPR重建开始 - 文件夹路径: %{public}s, MPR类型: %{public}d, 切片索引: %{public}d", 
                folderPath, mprType, index);

    // 4. 加载DICOM序列（复用InternalLoadDicomSeries的遍历逻辑）
    DIR* dir = opendir(folderPath);
    if (!dir) {
        napi_throw_error(env, "EIO", "Failed to open DICOM folder");
        return nullptr;
    }
    struct dirent* entry;
    std::vector<std::string> dicomFiles;
    while ((entry = readdir(dir)) != nullptr) {
        if (entry->d_type != DT_REG) continue;
        std::string filename(entry->d_name);
        size_t dotPos = filename.find_last_of('.');
        if (dotPos == std::string::npos) continue;
        std::string extension = filename.substr(dotPos);
        std::transform(extension.begin(), extension.end(), extension.begin(), ::tolower);
        if (extension != ".dcm") continue;
        std::string fullPath = std::string(folderPath) + "/" + filename;
        dicomFiles.push_back(fullPath);
    }
    closedir(dir);
    
    // 文件名自然排序（提取文件名中的数字进行排序）
//    std::sort(dicomFiles.begin(), dicomFiles.end(), [](const std::string& a, const std::string& b) {
//        std::regex re("(\\d+)");
//        std::smatch ma, mb;
//        std::string::const_iterator sa = a.begin(), sb = b.begin();
//        int numa = 0, numb = 0;
//        if (std::regex_search(a, ma, re)) numa = std::stoi(ma[1]);
//        if (std::regex_search(b, mb, re)) numb = std::stoi(mb[1]);
//        return numa < numb;
//    });
    std::sort(dicomFiles.begin(), dicomFiles.end());
    OH_LOG_INFO(LOG_APP, "已按文件名字符串顺序排序DICOM文件");
    OH_LOG_INFO(LOG_APP, "扫描到DICOM文件数量: %{public}zu", dicomFiles.size());
    
    if (dicomFiles.empty()) {
        napi_throw_error(env, nullptr, "No DICOM files found in folder");
        return nullptr;
    }
    
    // 输出所有DICOM文件路径
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        OH_LOG_INFO(LOG_APP, "DICOM文件[%{public}zu]: %{public}s", i, dicomFiles[i].c_str());
    }

    // 5. 加载所有切片为Raster对象（直接解码DICOM，不再走PixelMap）
    std::vector<Raster> rasterList;
    uint32_t width = 0, height = 0;
    
    OH_LOG_INFO(LOG_APP, "开始加载DICOM序列为Raster对象...");
    
    for (size_t i = 0; i < dicomFiles.size(); ++i) {
        const auto& file = dicomFiles[i];
        OH_LOG_INFO(LOG_APP, "正在处理第%{public}zu个DICOM文件: %{public}s", i, file.c_str());
        
        try {
            dicomhero::DataSet loadedDataSet(dicomhero::CodecFactory::load(file));
            dicomhero::Image image(loadedDataSet.getImageApplyModalityTransform(0));
            
            uint32_t currentWidth = image.getWidth();
            uint32_t currentHeight = image.getHeight();
            
            if (width == 0 || height == 0) {
                width = currentWidth;
                height = currentHeight;
                OH_LOG_INFO(LOG_APP, "设置基准尺寸 - 宽度: %{public}d, 高度: %{public}d", width, height);
            } else if (currentWidth != width || currentHeight != height) {
                OH_LOG_WARN(LOG_APP, "警告：第%{public}zu个文件尺寸不匹配 - 期望(%{public}d,%{public}d), 实际(%{public}d,%{public}d)", 
                           i, width, height, currentWidth, currentHeight);
            }
            
            dicomhero::TransformsChain chain;
            if (dicomhero::ColorTransformsFactory::isMonochrome(image.getColorSpace())) {
                std::shared_ptr<dicomhero::VOILUT> pVoilutTransform;
                dicomhero::vois_t vois = loadedDataSet.getVOIs();
                std::list<dicomhero::LUT> luts;
                for (size_t scanLUTs(0); ; ++scanLUTs) {
                    try {
                        luts.push_back(loadedDataSet.getLUT(dicomhero::TagId(dicomhero::tagId_t::VOILUTSequence_0028_3010), scanLUTs));
                    } catch (const dicomhero::MissingDataElementError&) {
                        break;
                    }
                }
                if (!vois.empty()) {
                    pVoilutTransform.reset(new dicomhero::VOILUT(vois[0]));
                } else if (!luts.empty()) {
                    pVoilutTransform.reset(new dicomhero::VOILUT(luts.front()));
                } else {
                    pVoilutTransform.reset(new dicomhero::VOILUT(dicomhero::VOILUT::getOptimalVOI(image, 0, 0, width, height)));
                }
                chain.addTransform(*pVoilutTransform);
            }
            dicomhero::DrawBitmap draw(chain);
            size_t requestedBufferSize = draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, 0, 0);
            std::string buffer(requestedBufferSize, char(0));
            draw.getBitmap(image, dicomhero::drawBitmapType_t::drawBitmapRGBA, 4, &(buffer.at(0)), requestedBufferSize);
            
            Raster raster(width, height);
            memcpy(raster.data.data(), buffer.data(), width * height * 4);
            rasterList.push_back(std::move(raster));
            
            OH_LOG_INFO(LOG_APP, "成功加载第%{public}zu个切片 - 尺寸(%{public}d,%{public}d), 缓冲区大小: %{public}zu字节", 
                       i, width, height, requestedBufferSize);
            
        } catch (const std::exception& e) {
            OH_LOG_ERROR(LOG_APP, "加载第%{public}zu个DICOM文件失败: %{public}s", i, e.what());
        }
    }

    // 6. 输出rasterList的详细结构信息
    OH_LOG_INFO(LOG_APP, "=== rasterList结构信息 ===");
    OH_LOG_INFO(LOG_APP, "rasterList总长度: %{public}zu", rasterList.size());
    OH_LOG_INFO(LOG_APP, "每个Raster对象尺寸: %{public}d x %{public}d", width, height);
    OH_LOG_INFO(LOG_APP, "每个Raster数据大小: %{public}zu字节 (RGBA格式)", width * height * 4);
    OH_LOG_INFO(LOG_APP, "rasterList总内存占用: %{public}zu字节", rasterList.size() * width * height * 4);
    
    // 输出前几个切片的像素值样本（用于调试）
    if (!rasterList.empty()) {
        OH_LOG_INFO(LOG_APP, "=== 像素值样本 ===");
        for (size_t i = 0; i < std::min(rasterList.size(), size_t(3)); ++i) {
            OH_LOG_INFO(LOG_APP, "切片%{public}zu - 左上角像素RGBA: (%{public}d,%{public}d,%{public}d,%{public}d)", 
                       i, 
                       rasterList[i].getPixelVal(0, 0, 0),  // R
                       rasterList[i].getPixelVal(0, 0, 1),  // G
                       rasterList[i].getPixelVal(0, 0, 2),  // B
                       rasterList[i].getPixelVal(0, 0, 3)); // A
        }
    }
    
    OH_LOG_INFO(LOG_APP, "=== 开始MPR重建 ===");

    // 7. MPR重建
    napi_value pixelMap = nullptr;
    if (mprType == CORONAL) {
        OH_LOG_INFO(LOG_APP, "执行冠状面重建...");
        // 冠状面重建
        int height = rasterList[0].height;
        int originalDepth = rasterList.size();
        int interpolatedDepth = originalDepth + (originalDepth - 1)* 2;
        OH_LOG_INFO(LOG_APP, "原始深度: %{public}d, 插值后深度: %{public}d", originalDepth, interpolatedDepth);
        
        Raster coronalRaster(height, interpolatedDepth);
        for (int d = 0; d < interpolatedDepth; d++) {
            int actualIndex = d / 3;
            bool isOriginalSlice = (d % 3 == 0);
            for (int h = 0; h < height; h++) {
                unsigned char val;
                if (isOriginalSlice) {
                    val = rasterList[actualIndex].getPixelVal(index, h, 0);
                } else {
                    int offset = (d % 3 == 1) ? 1 : 2;
                    Raster& raster1 = rasterList[actualIndex];
                    Raster& raster2 = rasterList[std::min(actualIndex + 1, originalDepth - 1)];
                    unsigned char val1 = raster1.getPixelVal(index, h, 0);
                    unsigned char val2 = raster2.getPixelVal(index, h, 0);
                    val = (val1 * (3 - offset) + val2 * offset) / 3;
                }
                coronalRaster.setPixelVal(h, d, 0, val);
                coronalRaster.setPixelVal(h, d, 1, val);
                coronalRaster.setPixelVal(h, d, 2, val);
                coronalRaster.setPixelVal(h, d, 3, 255);
            }
        }
        size_t dataSize = coronalRaster.data.size();
        std::string buffer(dataSize, char(0));
        std::copy(coronalRaster.data.begin(), coronalRaster.data.end(), buffer.begin());
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));
        struct OhosPixelMapCreateOps createOps;
        createOps.width = height;
        createOps.height = interpolatedDepth;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
        if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "冠状面重建失败 - 创建PixelMap失败");
            return nullptr;
        }
        OH_LOG_INFO(LOG_APP, "冠状面重建成功 - 输出尺寸: %{public}d x %{public}d", height, interpolatedDepth);
    } else if (mprType == SAGITTAL) {
        OH_LOG_INFO(LOG_APP, "执行矢状面重建...");
    if (rasterList.empty()) {
        OH_LOG_ERROR(LOG_APP, "rasterList为空，无法进行矢状面重建");
        return nullptr;
    }
    int originalDepth = rasterList.size();
    int interpolatedDepth = originalDepth + (originalDepth - 1) * 2;
    int width_r = rasterList[0].width;
    int height_r = rasterList[0].height;

    // 边界检查
    if (index < 0 || index >= height_r) {
        OH_LOG_ERROR(LOG_APP, "矢状面重建：index越界 index=%d, height=%d", index, height_r);
        napi_throw_range_error(env, nullptr, "Sagittal index out of range");
        return nullptr;
    }
    OH_LOG_INFO(LOG_APP, "原始深度: %{public}d, 插值后深度: %{public}d, width: %{public}d, height: %{public}d", originalDepth, interpolatedDepth, width_r, height_r);
    Raster sagittalRaster(width_r, interpolatedDepth);
    for (int d = 0; d < interpolatedDepth; d++) {
        int actualIndex = d / 3;
        bool isOriginalSlice = (d % 3 == 0);

        for (int w = 0; w < width_r; w++) {
            unsigned char val;
            if (isOriginalSlice) {
                // 取原始切片的像素值（index为行，w为列）
                val = rasterList[actualIndex].getPixelVal(w, index, 0);
            } else {
                int offset = (d % 3 == 1) ? 1 : 2;
                Raster& raster1 = rasterList[actualIndex];
                Raster& raster2 = rasterList[std::min(actualIndex + 1, originalDepth - 1)];
                unsigned char val1 = raster1.getPixelVal(w, index, 0);
                unsigned char val2 = raster2.getPixelVal(w, index, 0);
                val = (val1 * (3 - offset) + val2 * offset) / 3;
            }
            // 设置完整的RGBA四通道，灰度图R=G=B=val，A=255
            sagittalRaster.setPixelVal(w, d, 0, val);
            sagittalRaster.setPixelVal(w, d, 1, val);
            sagittalRaster.setPixelVal(w, d, 2, val);
            sagittalRaster.setPixelVal(w, d, 3, 255);
        }
        if (d % 100 == 0) {
            OH_LOG_INFO(LOG_APP, "矢状面重建进度: d=%d/%d", d, interpolatedDepth);
        }
    }

    size_t dataSize = sagittalRaster.data.size();
    std::string buffer(dataSize, char(0));
    std::copy(sagittalRaster.data.begin(), sagittalRaster.data.end(), buffer.begin());
    uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));

    // 输出像素样本
    for (int i = 0; i < 10 && i < (int)(dataSize / 4); ++i) {
        int r = (unsigned char)buffer[i*4+0];
        int g = (unsigned char)buffer[i*4+1];
        int b = (unsigned char)buffer[i*4+2];
        int a = (unsigned char)buffer[i*4+3];
        OH_LOG_INFO(LOG_APP, "矢状面像素样本[%d]: R=%d G=%d B=%d A=%d", i, r, g, b, a);
    }

    struct OhosPixelMapCreateOps createOps;
    createOps.width = width_r;
    createOps.height = interpolatedDepth;
    createOps.pixelFormat = 3; // RGBA_8888
    createOps.alphaType = 0;   // OPAQUE
    int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
    if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
        OH_LOG_ERROR(LOG_APP, "矢状面重建失败 - 创建PixelMap失败，错误码: %{public}d", res);
        return nullptr;
    }
    OH_LOG_INFO(LOG_APP, "矢状面重建成功 - 输出尺寸: %{public}d x %{public}d", width_r, interpolatedDepth);
    } else if (mprType == AXIAL) {
        OH_LOG_INFO(LOG_APP, "执行轴状面重建...");
        // 轴状面直接返回原始切片
        if (index >= rasterList.size()) {
            OH_LOG_ERROR(LOG_APP, "轴状面索引超出范围: %{public}d >= %{public}zu", index, rasterList.size());
            napi_throw_range_error(env, nullptr, "Axial index out of range");
            return nullptr;
        }
        Raster& raster = rasterList[index];
        size_t dataSize = raster.data.size();
        std::string buffer(dataSize, char(0));
        std::copy(raster.data.begin(), raster.data.end(), buffer.begin());
        uint8_t* uint8Buffer = reinterpret_cast<uint8_t*>(const_cast<char*>(buffer.data()));
        struct OhosPixelMapCreateOps createOps;
        createOps.width = width;
        createOps.height = height;
        createOps.pixelFormat = 3;
        createOps.alphaType = 0;
        int32_t res = OH_PixelMap_CreatePixelMap(env, createOps, uint8Buffer, dataSize, &pixelMap);
        if (res != IMAGE_RESULT_SUCCESS || pixelMap == nullptr) {
            OH_LOG_ERROR(LOG_APP, "轴状面重建失败 - 创建PixelMap失败");
            return nullptr;
        }
        OH_LOG_INFO(LOG_APP, "轴状面重建成功 - 输出尺寸: %{public}d x %{public}d", width, height);
    } else {
        OH_LOG_ERROR(LOG_APP, "未知的MPR类型: %{public}d", mprType);
        napi_throw_error(env, nullptr, "Unknown MPR type");
        return nullptr;
    }
    
    OH_LOG_INFO(LOG_APP, "MPR重建完成，返回PixelMap对象");
    return pixelMap;
}
// 声明get_pixel_values函数（实现在get_pixel_values.cpp中）
extern napi_value get_pixel_values(napi_env env, napi_callback_info info);
// 模块初始化
EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
    napi_property_descriptor desc[] = {
        {"load_dicom_message", nullptr, load_dicom_message, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"load_dicom", nullptr, load_dicom, nullptr, nullptr, nullptr, napi_default, nullptr} ,
        {"load_dicom_series", nullptr, load_dicom_series, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"load_dicom_series_phone", nullptr, load_dicom_series_phone, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"get_pixel_values", 0, get_pixel_values, 0, 0, 0, napi_default, 0 },
        {"mprReconstructFromDicomFolder", nullptr, mpr_reconstruct_from_dicom_folder, nullptr, nullptr, nullptr, napi_default, nullptr},
        {"mprReconstructFromPixelMapArray", nullptr, mpr_reconstruct_from_pixelmap_array, nullptr, nullptr, nullptr, napi_default, nullptr}
    };
    
    napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
    return exports;
}
EXTERN_C_END
    

static napi_module demoModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "entry",
    .nm_priv = ((void*)0),
    .reserved = { 0 },
};

extern "C" __attribute__((constructor)) void RegisterEntryModule(void)
{
    napi_module_register(&demoModule);
}