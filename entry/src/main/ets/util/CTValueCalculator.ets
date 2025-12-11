/**
 * CT值计算工具
 * 提供像素值到CT值(Hounsfield单位)的转换功能
 */

import { image } from '@kit.ImageKit';
import { DicomResult, DicomSeriesItem, DicomTag } from '../model/DicomResult';

/**
 * CT值计算结果接口
 */
export interface CTValueResult {
  /** CT值(Hounsfield单位) */
  value: number;
  /** 点击位置的X坐标 */
  x: number;
  /** 点击位置的Y坐标 */
  y: number;
}

/**
 * 转换参数接口
 */
export interface RescaleParameters {
  /** 斜率参数 */
  slope: number;
  /** 截距参数 */
  intercept: number;
}

/**
 * 嵌套标签容器接口
 */
interface NestedTagsContainer {
  tags?: NestedTags;
}

/**
 * 嵌套标签结构接口
 */
interface NestedTags {
  tags?: DicomTag[];
}

/**
 * 将像素值转换为CT值(Hounsfield单位)
 * @param pixelValue 原始像素值
 * @param rescaleSlope 斜率参数(Rescale Slope)
 * @param rescaleIntercept 截距参数(Rescale Intercept)
 * @returns CT值，单位为HU(Hounsfield Unit)
 */
export function calculateCTValue(pixelValue: number, rescaleSlope: number, rescaleIntercept: number): number {
  if (pixelValue === undefined || pixelValue === null) {
    return 0;
  }
  const ctValue = Math.round(pixelValue * rescaleSlope + rescaleIntercept);
  // 设置最小CT值为-1000 HU
  return Math.max(ctValue, -1000);
}

/**
 * 从DICOM标签中获取Rescale Slope和Rescale Intercept参数
 * @param dicomResult DICOM结果对象
 * @returns 包含斜率和截距的对象
 */
export function getRescaleParameters(dicomResult: DicomResult): RescaleParameters {
  let slope = 1.0;
  let intercept = 0.0;
  if (!dicomResult) {
    return { slope, intercept };
  }
  if (!dicomResult.tags) {
    return { slope, intercept };
  }
  if (!Array.isArray(dicomResult.tags)) {
    const dicomObj = dicomResult as NestedTagsContainer;
    if (dicomObj && typeof dicomObj === 'object' && dicomObj !== null) {
      if (dicomObj.tags && typeof dicomObj.tags === 'object' && dicomObj.tags.tags && Array.isArray(dicomObj.tags.tags)) {
        const nestedTags: DicomTag[] = dicomObj.tags.tags;
        const slopeTag: DicomTag | undefined = nestedTags.find(tag => tag.tagID === "(0028,1053)");
        if (slopeTag && slopeTag.tagVal) {
          slope = parseFloat(slopeTag.tagVal);
        }
        const interceptTag: DicomTag | undefined = nestedTags.find(tag => tag.tagID === "(0028,1052)");
        if (interceptTag && interceptTag.tagVal) {
          intercept = parseFloat(interceptTag.tagVal);
        }
        return { slope, intercept };
      }
    }
    return { slope, intercept };
  }
  try {
    const slopeTag: DicomTag | undefined = dicomResult.tags.find(tag => tag.tagID === "(0028,1053)");
    if (slopeTag) {
      if (slopeTag.tagVal !== undefined && slopeTag.tagVal !== null) {
        slope = parseFloat(slopeTag.tagVal);
      }
    }
    const interceptTag: DicomTag | undefined = dicomResult.tags.find(tag => tag.tagID === "(0028,1052)");
    if (interceptTag) {
      if (interceptTag.tagVal !== undefined && interceptTag.tagVal !== null) {
        intercept = parseFloat(interceptTag.tagVal);
      }
    }
  } catch (error) {
    console.error(`获取参数时发生错误: ${error}`);
  }
  return { slope, intercept };
}

/**
 * 获取图像指定位置的像素值
 * @param pixelMap 像素图对象
 * @param x X坐标
 * @param y Y坐标
 * @returns 像素值
 */
export async function getPixelValue(pixelMap: image.PixelMap, x: number, y: number): Promise<number> {
  if (!pixelMap) {
    return 0;
  }
  try {
    const imageInfo = await pixelMap.getImageInfo();
    if (!imageInfo) {
      return 0;
    }
    if (x < 0 || x >= imageInfo.size.width || y < 0 || y >= imageInfo.size.height) {
      return 0;
    }
    const pixelBytesNumber = pixelMap.getPixelBytesNumber();
    const buffer = new ArrayBuffer(pixelBytesNumber);
    await pixelMap.readPixelsToBuffer(buffer);
    const bytesPerRow = pixelMap.getBytesNumberPerRow();
    const bytesPerPixel = bytesPerRow / imageInfo.size.width;
    const pixelOffset = Math.floor(y) * bytesPerRow + Math.floor(x) * bytesPerPixel;
    const dataView = new DataView(buffer);
    return dataView.getUint16(pixelOffset, true);
  } catch (error) {
    console.error('获取像素值失败:', error);
    return 0;
  }
}

/**
 * 计算点击位置的CT值
 * @param seriesItem DICOM序列项
 * @param x 点击位置的X坐标（相对于图像）
 * @param y 点击位置的Y坐标（相对于图像）
 * @returns 包含CT值和位置信息的结果对象
 */
export async function calculateClickPositionCTValue(
  seriesItem: DicomSeriesItem,
  x: number,
  y: number
): Promise<CTValueResult> {
  if (!seriesItem || !seriesItem.pixelMap || !seriesItem.tags) {
    return { value: 0, x, y };
  }
  try {
    const pixelValue = await getPixelValue(seriesItem.pixelMap, x, y);
    const params = getRescaleParameters(seriesItem.tags);
    const slope = params.slope;
    const intercept = params.intercept;
    const ctValue = calculateCTValue(pixelValue, slope, intercept);
    return {
      value: ctValue,
      x,
      y
    };
  } catch (error) {
    console.error('计算CT值失败:', error);
    return { value: 0, x, y };
  }
} 