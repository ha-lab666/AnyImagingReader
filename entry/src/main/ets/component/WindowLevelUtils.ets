import { image } from '@kit.ImageKit';
import { Params } from '../model/PatientInfo';


// 定义工具类
export class WindowLevelUtils {
  // 窗宽窗位调整，刷新图像
  static async refreshImage(
    pixelMapParams: Params,
    isAdjustingWindowLevel: boolean,
    isAdjustingWindowWidth: boolean,
    brightness: number,
    contrast: number
  ): Promise<void> {
    if (!pixelMapParams.originalPixelData || !pixelMapParams.imagePixelMap) {
      console.warn("无法刷新: 缺少像素数据");
      return;
    }

    try {
      const imageInfo = await pixelMapParams.imagePixelMap.getImageInfo();
      const buffer = pixelMapParams.originalPixelData;
      let newData: ArrayBuffer;

      if (isAdjustingWindowLevel) {
        newData = WindowLevelUtils.applyBrightness(buffer, brightness);
      } else if (isAdjustingWindowWidth) {
        newData = WindowLevelUtils.applyContrast(buffer, contrast);
      } else {
        return;
      }

      const newPixelMap = await image.createPixelMap(newData, {
        size: imageInfo.size,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: true
      });

      if (newPixelMap) {
        pixelMapParams.imagePixelMap.release();
        pixelMapParams.imagePixelMap = newPixelMap;
      } else {
        console.error("新PixelMap为空，恢复旧图像");
      }
    } catch (err) {
      console.error("图像刷新失败:", err);
    }
  }

  // 应用对比度调整
  static applyContrast(input: ArrayBuffer, contrast: number): ArrayBuffer {
    const inArray = new Uint8Array(input);
    const outArray = new Uint8Array(inArray.length);

    for (let i = 0; i < inArray.length; i += 4) {
      let adjustedR = (inArray[i] - 128) * contrast + 128;
      let adjustedG = (inArray[i + 1] - 128) * contrast + 128;
      let adjustedB = (inArray[i + 2] - 128) * contrast + 128;

      const finalValueR = Math.max(0, Math.min(255, adjustedR));
      const finalValueG = Math.max(0, Math.min(255, adjustedG));
      const finalValueB = Math.max(0, Math.min(255, adjustedB));

      outArray[i] = finalValueR;
      outArray[i + 1] = finalValueG;
      outArray[i + 2] = finalValueB;
      outArray[i + 3] = inArray[i + 3];
    }
    console.info('调整前：',inArray[11111],inArray[11121],inArray[14111],inArray[11811])
    console.info('调整后：',outArray[11111],outArray[11121],outArray[14111],outArray[11811])
    return outArray.buffer;
  }

  // 应用亮度调整
  static applyBrightness(input: ArrayBuffer, brightness: number): ArrayBuffer {
    const inArray = new Uint8Array(input);
    const outArray = new Uint8Array(inArray.length);

    for (let i = 0; i < inArray.length; i += 4) {
      let adjustedR = inArray[i] + (50 * brightness);
      let adjustedG = inArray[i + 1] + (50 * brightness);
      let adjustedB = inArray[i + 2] + (50 * brightness);

      const finalValueR = Math.max(0, Math.min(255, adjustedR));
      const finalValueG = Math.max(0, Math.min(255, adjustedG));
      const finalValueB = Math.max(0, Math.min(255, adjustedB));

      outArray[i] = finalValueR;
      outArray[i + 1] = finalValueG;
      outArray[i + 2] = finalValueB;
      outArray[i + 3] = inArray[i + 3];
    }
    console.info('调整前：',inArray[11111],inArray[11121],inArray[14111],inArray[11811])
    console.info('调整后：',outArray[11111],outArray[11121],outArray[14111],outArray[11811])
    return outArray.buffer;
  }

  // 保存原始像素数据
  static async saveOriginalPixels(pixelMapParams: Params): Promise<void> {
    const source = pixelMapParams.imagePixelMap;
    if (!source) {
      console.warn('saveOriginalPixels: 没有可用的图像源');
      return;
    }

    try {
      const imageInfo = await source.getImageInfo();
      const bytesPerPixel = 4;
      const bufferSize = imageInfo.size.width * imageInfo.size.height * bytesPerPixel;
      const pixelBuffer = new ArrayBuffer(bufferSize);

      const positionArea: image.PositionArea = {
        pixels: pixelBuffer,
        offset: 0,
        stride: imageInfo.size.width * bytesPerPixel,
        region: {
          x: 0,
          y: 0,
          size: {
            width: imageInfo.size.width,
            height: imageInfo.size.height
          }
        }
      };

      await source.readPixels(positionArea);
      pixelMapParams.originalPixelData = pixelBuffer;
    } catch (error) {
      console.error('保存原始像素数据失败:', error);
    }
  }
}