import { fileUri, picker } from '@kit.CoreFileKit';
import testNapi from 'libentry.so';
import { DicomResult } from '../model/DicomResult';
import { image } from '@kit.ImageKit';
import { Params, PatientInfo } from '../model/PatientInfo';
import { BusinessError } from '@kit.BasicServicesKit';
import { ObjectUtil } from '../util/Object';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';

import { fileIo as fs } from '@kit.CoreFileKit';
import { common } from '@kit.AbilityKit';


//打开dicom文件的业务代码
export  async function  openDicomFile(pixelMapParams:Params,patientInfo:PatientInfo,dicomResult:DicomResult,histogram:Params){
  //配置picker选择信息
  const documentSelectOptions = new picker.DocumentSelectOptions();
  documentSelectOptions.maxSelectNumber = 1;
  documentSelectOptions.fileSuffixFilters = ['.dcm'];
  //拉起picker选择文件
  let uris: Array<string> = [];
  const documentViewPicker = new picker.DocumentViewPicker();
  await documentViewPicker.select(documentSelectOptions).then((documentSelectResult: Array<string>) => {
    uris = documentSelectResult;
    let uri: string = uris[0];
    let name: string = new fileUri.FileUri(uri).name;//文件名
    let path: string = new fileUri.FileUri(uri).path;//文件路径
    console.info(path);
    let pixelMap = testNapi.load_dicom(path) as PixelMap;
    const result = testNapi.load_dicom_message(path) as  DicomResult ;
    patientInfo.updateFromResult(result)
    pixelMapParams.imagePixelMap=pixelMap
    // 类型安全赋值物理路径
    pixelMapParams.fileName = path;
    ObjectUtil.Assign(dicomResult,result)
    histogram.imagePixelMap=progressHistogramData(pixelMapParams)

  }).catch((error: BusinessError) => {
    console.error(`Open The file failed, error code is [${error.code}], error message is [${error.message}]`);
  })
}

function progressHistogramData(pixelMapParams:Params):PixelMap|undefined{
  let pixelMap=pixelMapParams.imagePixelMap
  if(pixelMap!=undefined){

    // if (renderPixelmap == null) {
    //     showToast("No image data available.");
    //     return null;
    // }
    //
    // int[] histogramData = new int[256]; // 灰度级别为 0-255
    // int width = renderPixelmap.getImageInfo().size.width;
    // int height = renderPixelmap.getImageInfo().size.height;
    // 创建并初始化灰度直方图数组 (0~255 共 256 个灰度级)
    let histogramData: number[] = new Array(256).fill(0);
    // // 创建缓冲区以获取像素数据
    // ByteBuffer buffer = ByteBuffer.allocateDirect(width * height * 4); // ARGB_8888 每个像素 4 字节
    // renderPixelmap.readPixels(buffer);
    // byte[] pixels = new byte[buffer.capacity()];
    // buffer.position(0);
    // buffer.get(pixels);
    let pixelBytesNumber : number = pixelMap.getPixelBytesNumber();
    // 获取图像像素每行字节数
    let rowBytes : number = pixelMap.getBytesNumberPerRow();
    // 获取当前图像像素密度。像素密度是指每英寸图片所拥有的像素数量。像素密度越大，图片越精细。
    let density : number = pixelMap.getDensity();
    const buffer = new ArrayBuffer(pixelBytesNumber);
    pixelMap.readPixelsToBuffer(buffer).then(() => {
      console.info('Succeeded in reading image pixel data.');
    }).catch((error : BusinessError) => {
      console.error('Failed to read image pixel data. The error is: ' + error);
    })
    const pixels = new Int8Array(buffer);

    // 计算灰度直方图数据
    for (let  i = 0; i < pixels.length; i += 4) {
      let  r = pixels[i] & 0xFF;
      let  g = pixels[i + 1] & 0xFF;
      let  b = pixels[i + 2] & 0xFF;
      let  grayValue = (r + g + b) / 3; // 计算灰度值
      histogramData[grayValue]++;
    }

    // // 创建一个新的 PixelMap 显示直方图
    let  histogramWidth = 256; // 直方图宽度为 256
    let  histogramHeight = 100; // 直方图高度
    // PixelMap.InitializationOptions options = new PixelMap.InitializationOptions();
    // options.size = new Size(histogramWidth + 20, histogramHeight + 20); // 增加宽度和高度以留出空间显示坐标轴
    // options.pixelFormat = PixelFormat.ARGB_8888;
    // options.editable = true;
    // PixelMap histogramPixelMap = PixelMap.create(options);
    const options:image.InitializationOptions={
      editable:true,
      pixelFormat:3,
      size:{height:histogramHeight+20,width:histogramWidth+20}
    }
    let  histogramPixelMap:PixelMap= image.createPixelMapSync(options)
    // // 获取直方图的最大值用于缩放
    let  maxCount = 1;
    for (let  count of histogramData) {
      if (count > maxCount) {
        maxCount = count;
      }
    }

    // // 绘制横坐标轴
    for (let x = 0; x < histogramWidth; x++) {
      const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
      const arrayBuffer = uint8Array.buffer

      // 输出 ArrayBuffer 的字节长度
      // console.log(""+arrayBuffer.byteLength);
      // ArkTS 使用对象字面量代替 Position 类
      const pos: image.PositionArea = {
        pixels:arrayBuffer,
        offset: 0,
        stride: 4,
        region:
        {
          size:{height:1,width:1},
          x: x + 10, // 向右偏移 10 像素留出左边距
          y: histogramHeight + 10 // Y 轴底部位置}
        }}
      // 写入白色像素 (0xAARRGGBB 格式)
      histogramPixelMap.writePixels(pos).then(()=>{
        // console.log("写入像素成功")
      }).catch(()=>{
        // console.log("写入像素失败")
      })
      // 写入像素
    }


    for (let y = 0; y < histogramHeight; y++) {
      const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
      const arrayBuffer = uint8Array.buffer;
      // ArkTS 使用对象字面量代替 Position 类
      const pos: image.PositionArea = {
        pixels:arrayBuffer,
        offset: 0,
        stride: 4,
        region:
        {
          size:{height:1,width:1},
          x: 10, // 向右偏移 10 像素留出左边距
          y: y+10 // Y 轴底部位置}
        }}
      // 写入白色像素 (0xAARRGGBB 格式)
      // 写入白色像素 (0xAARRGGBB 格式)
      histogramPixelMap.writePixels(pos).then(()=>{
        // console.log("写入像素成功")
      }).catch(()=>{
        // console.log("写入像素失败")
      })
    }
    for (let x = 0; x < histogramWidth; x++) {
      let count=histogramData[x]
      let lineHeight=(count*histogramHeight)/maxCount
      for (let y = 0; y < lineHeight; y++){
        const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
        const arrayBuffer = uint8Array.buffer;
        // ArkTS 使用对象字面量代替 Position 类
        const pos: image.PositionArea = {
          pixels:arrayBuffer,
          offset: 0,
          stride: 4,
          region:
          {
            size:{height:1,width:1},
            x: x + 10, // 向右偏移 10 像素留出左边距
            y: histogramHeight - y + 10 // Y 轴底部位置}
          }}
        // 写入白色像素 (0xAARRGGBB 格式)
        // 写入白色像素 (0xAARRGGBB 格式)
        histogramPixelMap.writePixels(pos).then(()=>{
          // console.log("写入像素成功")
        }).catch(()=>{
          // console.log("写入像素失败")
        })
      }
    }
    return histogramPixelMap
  }
  return undefined
}

export  function progressHistogramPixelMap(pixelMapParam:PixelMap):PixelMap|undefined{
  let pixelMap=pixelMapParam
  if(pixelMap!=undefined){

    // if (renderPixelmap == null) {
    //     showToast("No image data available.");
    //     return null;
    // }
    //
    // int[] histogramData = new int[256]; // 灰度级别为 0-255
    // int width = renderPixelmap.getImageInfo().size.width;
    // int height = renderPixelmap.getImageInfo().size.height;
    // 创建并初始化灰度直方图数组 (0~255 共 256 个灰度级)
    let histogramData: number[] = new Array(256).fill(0);
    // // 创建缓冲区以获取像素数据
    // ByteBuffer buffer = ByteBuffer.allocateDirect(width * height * 4); // ARGB_8888 每个像素 4 字节
    // renderPixelmap.readPixels(buffer);
    // byte[] pixels = new byte[buffer.capacity()];
    // buffer.position(0);
    // buffer.get(pixels);
    let pixelBytesNumber : number = pixelMap.getPixelBytesNumber();
    // 获取图像像素每行字节数
    let rowBytes : number = pixelMap.getBytesNumberPerRow();
    // 获取当前图像像素密度。像素密度是指每英寸图片所拥有的像素数量。像素密度越大，图片越精细。
    let density : number = pixelMap.getDensity();
    const buffer = new ArrayBuffer(pixelBytesNumber);
    pixelMap.readPixelsToBuffer(buffer).then(() => {
      console.info('Succeeded in reading image pixel data.');
    }).catch((error : BusinessError) => {
      console.error('Failed to read image pixel data. The error is: ' + error);
    })
    const pixels = new Int8Array(buffer);

    // 计算灰度直方图数据
    for (let  i = 0; i < pixels.length; i += 4) {
      let  r = pixels[i] & 0xFF;
      let  g = pixels[i + 1] & 0xFF;
      let  b = pixels[i + 2] & 0xFF;
      let  grayValue = (r + g + b) / 3; // 计算灰度值
      histogramData[grayValue]++;
    }

    // // 创建一个新的 PixelMap 显示直方图
    let  histogramWidth = 256; // 直方图宽度为 256
    let  histogramHeight = 100; // 直方图高度
    // PixelMap.InitializationOptions options = new PixelMap.InitializationOptions();
    // options.size = new Size(histogramWidth + 20, histogramHeight + 20); // 增加宽度和高度以留出空间显示坐标轴
    // options.pixelFormat = PixelFormat.ARGB_8888;
    // options.editable = true;
    // PixelMap histogramPixelMap = PixelMap.create(options);
    const options:image.InitializationOptions={
      editable:true,
      pixelFormat:3,
      size:{height:histogramHeight+20,width:histogramWidth+20}
    }
    let  histogramPixelMap:PixelMap= image.createPixelMapSync(options)
    // // 获取直方图的最大值用于缩放
    let  maxCount = 1;
    for (let  count of histogramData) {
      if (count > maxCount) {
        maxCount = count;
      }
    }

    // // 绘制横坐标轴
    for (let x = 0; x < histogramWidth; x++) {
      const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
      const arrayBuffer = uint8Array.buffer

      // 输出 ArrayBuffer 的字节长度
      // console.log(""+arrayBuffer.byteLength);
      // ArkTS 使用对象字面量代替 Position 类
      const pos: image.PositionArea = {
        pixels:arrayBuffer,
        offset: 0,
        stride: 4,
        region:
        {
          size:{height:1,width:1},
          x: x + 10, // 向右偏移 10 像素留出左边距
          y: histogramHeight + 10 // Y 轴底部位置}
        }}
      // 写入白色像素 (0xAARRGGBB 格式)
      histogramPixelMap.writePixels(pos).then(()=>{
        // console.log("写入像素成功")
      }).catch(()=>{
        // console.log("写入像素失败")
      })
      // 写入像素
    }


    for (let y = 0; y < histogramHeight; y++) {
      const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
      const arrayBuffer = uint8Array.buffer;
      // ArkTS 使用对象字面量代替 Position 类
      const pos: image.PositionArea = {
        pixels:arrayBuffer,
        offset: 0,
        stride: 4,
        region:
        {
          size:{height:1,width:1},
          x: 10, // 向右偏移 10 像素留出左边距
          y: y+10 // Y 轴底部位置}
        }}
      // 写入白色像素 (0xAARRGGBB 格式)
      // 写入白色像素 (0xAARRGGBB 格式)
      histogramPixelMap.writePixels(pos).then(()=>{
        // console.log("写入像素成功")
      }).catch(()=>{
        // console.log("写入像素失败")
      })
    }
    for (let x = 0; x < histogramWidth; x++) {
      let count=histogramData[x]
      let lineHeight=(count*histogramHeight)/maxCount
      for (let y = 0; y < lineHeight; y++){
        const uint8Array = new Uint8Array([0xFF, 0xFF, 0xFF, 0xFF]);
        const arrayBuffer = uint8Array.buffer;
        // ArkTS 使用对象字面量代替 Position 类
        const pos: image.PositionArea = {
          pixels:arrayBuffer,
          offset: 0,
          stride: 4,
          region:
          {
            size:{height:1,width:1},
            x: x + 10, // 向右偏移 10 像素留出左边距
            y: histogramHeight - y + 10 // Y 轴底部位置}
          }}
        // 写入白色像素 (0xAARRGGBB 格式)
        // 写入白色像素 (0xAARRGGBB 格式)
        histogramPixelMap.writePixels(pos).then(()=>{
          // console.log("写入像素成功")
        }).catch(()=>{
          // console.log("写入像素失败")
        })
      }
    }
    return histogramPixelMap
  }
  return undefined
}