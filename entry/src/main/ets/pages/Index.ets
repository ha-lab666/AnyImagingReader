import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { fileIo } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { DicomResult, DicomSeriesResult, DicomSeriesItem } from '../model/DicomResult';
import { Params, PatientInfo, PixelMapsArrays, PixelMapsParams } from '../model/PatientInfo';
import { openDicomFile, progressHistogramPixelMap } from '../service/OpenDicom';
import { DicomType } from '../enum/DicomType';
import { DisplaySingleDicom } from '../component/DisplaySingleDicom';
import { openSeriesDicomFile, openSeriesDicomFileWithPhone } from '../service/OpenSeriesDicom';
import  environment  from '@ohos.file.environment';
import { DisplaySeriesDicom } from '../component/DisplaySeriesDicom';
import { BarTitle } from '../enum/BarTitle';
import { StateButton ,drawButton} from '../enum/StateButton';
import {  promptAction } from '@kit.ArkUI';
import { copyPixelMap, generateRandomString, pixelMap2FileJpeg, pixelMap2FilePng, prompt } from '../util/Utils';
import { Tags } from '../component/Tags';
import { drawCanvas } from '../component/drawCanvas';
import { ROISaveState } from '../enum/ROISaveState';
import { WindowLevelUtils } from '../component/WindowLevelUtils';
import {router} from "@kit.ArkUI"
import { calculateClickPositionCTValue, CTValueResult } from '../util/CTValueCalculator';
import display from '@ohos.display';
import { px2vp } from '../util/px2vp';
import { getRescaleParameters, calculateCTValue } from '../util/CTValueCalculator';
// ====== CT值相关类型与工具函数（全部迁移到本文件顶部，命名唯一且类型安全） ======
import { image } from '@kit.ImageKit';
import { DicomTag } from '../model/DicomResult';
import effectKit from '@ohos.effectKit';
import testNapi, { MPRViewType } from 'libentry.so'; // 导入Native模块用于MPR功能
import deviceInfo from '@ohos.deviceInfo';
import { ObjectUtil } from '../util/Object';


// 唯一命名的CT值计算结果接口
interface MyCTValueResult {
  value: number;
  x: number;
  y: number;
}
// 唯一命名的Rescale参数接口
interface MyRescaleParameters {
  slope: number;
  intercept: number;
}
// 唯一命名的TouchPoint类型
interface MyTouchPoint {
  globalX: number;
  globalY: number;
}

// 唯一命名的PixelData接口
interface MyPixelData {
  width: number;
  height: number;
  pixels: number[];
}
// 像素值转CT值
function myCalculateCTValue(pixelValue: number, rescaleSlope: number, rescaleIntercept: number): number {
  if (pixelValue === undefined || pixelValue === null) {
    return 0;
  }
  const ctValue = Math.round(pixelValue * rescaleSlope + rescaleIntercept);
  // 设置最小CT值为-1000 HU
  return Math.max(ctValue, -1000);
}
// 获取Rescale参数
function myGetRescaleParameters(dicomResult: DicomResult): MyRescaleParameters {
  let slope = 1.0;
  let intercept = 0.0;
  if (!dicomResult) {
    return { slope, intercept };
  }
  if (!dicomResult.tags) {
    return { slope, intercept };
  }
  try {
    const slopeTag = dicomResult.tags.find((tag: DicomTag) => tag.tagID === "(0028,1053)");
    if (slopeTag && slopeTag.tagVal !== undefined && slopeTag.tagVal !== null) {
      slope = parseFloat(slopeTag.tagVal);
    }
    const interceptTag = dicomResult.tags.find((tag: DicomTag) => tag.tagID === "(0028,1052)");
    if (interceptTag && interceptTag.tagVal !== undefined && interceptTag.tagVal !== null) {
      intercept = parseFloat(interceptTag.tagVal);
    }
  } catch (error) {
    console.error(`获取参数时发生错误: ${error}`);
  }
  return { slope, intercept };
}
// 获取像素值
async function myGetPixelValue(pixelMap: image.PixelMap, x: number, y: number): Promise<number> {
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

// ====== 新增：NAPI原始像素数据获取函数 ======
// 从NAPI原始像素数据获取像素值
function myGetPixelValueFromPixelData(pixelData: MyPixelData | null, x: number, y: number): number {
  if (!pixelData || !pixelData.pixels || !Array.isArray(pixelData.pixels)) {
    console.error('[调试] pixelData无效或pixels数组不存在');
    return 0;
  }

  if (x < 0 || x >= pixelData.width || y < 0 || y >= pixelData.height) {
    console.error(`[调试] 像素坐标超出范围: x=${x}, y=${y}, width=${pixelData.width}, height=${pixelData.height}`);
    return 0;
  }

  const index = y * pixelData.width + x;
  if (index >= 0 && index < pixelData.pixels.length) {
    const pixelValue = pixelData.pixels[index];
    console.info(`[调试] NAPI原始像素值: x=${x}, y=${y}, index=${index}, value=${pixelValue}`);
    return pixelValue;
  } else {
    console.error(`[调试] 像素索引超出范围: index=${index}, pixels.length=${pixelData.pixels.length}`);
    return 0;
  }
}

// 加载NAPI原始像素数据
async function myLoadPixelDataByNapi(dicomSeriesResult: DicomSeriesResult, currentIndex: number): Promise<MyPixelData | null> {
  try {
    console.info('[调试] myLoadPixelDataByNapi开始执行');

    if (!dicomSeriesResult || !dicomSeriesResult.series || currentIndex < 0 || currentIndex >= dicomSeriesResult.series.length) {
      console.error('[调试] 参数无效');
      return null;
    }

    const currentItem = dicomSeriesResult.series[currentIndex];
    console.info('[调试] currentItem:', JSON.stringify(currentItem));
    let path: string = '';

    // 优先使用文件名，如果没有则使用其他标识
    if (currentItem.fileName) {
      path = currentItem.fileName;
      console.info('[调试] 使用fileName作为路径:', path);
    } else if (currentItem.tags?.instanceId) {
      path = currentItem.tags.instanceId;
      console.info('[调试] 使用instanceId作为路径:', path);
    } else {
      console.error('[调试] 无法获取有效路径，fileName和instanceId都为空');
      return null;
    }

    console.info('[调试] NAPI像素数组加载path:', path);
    const pixelData = await testNapi.get_pixel_values(path);
    console.info('[调试] NAPI像素数组加载结果:', pixelData);

    if (pixelData && pixelData.pixels && Array.isArray(pixelData.pixels)) {
      console.info(`[调试] NAPI原始像素数据加载成功: width=${pixelData.width}, height=${pixelData.height}, pixels.length=${pixelData.pixels.length}`);
      return pixelData;
    } else {
      console.error('[调试] NAPI原始像素数据加载失败或格式不正确');
      return null;
    }
  } catch (error) {
    console.error('[调试] myLoadPixelDataByNapi执行失败:', error);
    return null;
  }
}
// px2vp工具（唯一命名）
function myPx2vp(px: number): number {
  return px;
}

// 保存前按角度生成临时旋转后的 PixelMap（不修改原图），并支持镜像变换
async function getRotatedPixelMap(
  src: image.PixelMap | undefined,
  angle: number,
  scaleX: boolean = false,  // 水平镜像：true为镜像，false为正常
  scaleY: boolean = false   // 垂直镜像：true为镜像，false为正常
): Promise<image.PixelMap | undefined> {
  if (!src) return undefined;

  // 角度归一化处理
  const normalized = ((angle % 360) + 360) % 360;

  // 如果没有旋转和镜像变换，直接返回原图
  if (normalized === 0 && !scaleX && !scaleY) return src;

  const copy = await copyPixelMap(src);

  try {
    // 先进行镜像变换，再进行旋转（顺序很重要）
    if (scaleX || scaleY) {
      // 水平镜像：scaleX为true时x轴缩放因子为-1
      // 垂直镜像：scaleY为true时y轴缩放因子为-1
      const scaleFactorX = scaleX ? -1 : 1;
      const scaleFactorY = scaleY ? -1 : 1;

      await copy.scale(scaleFactorX, scaleFactorY);
    }

    // 进行旋转操作
    if (normalized !== 0) {
      await copy.rotate(normalized);
    }
  } catch (e) {
    console.error('图片变换操作失败:', e);
    return src; // 出错时返回原图
  }

  return copy;
}
// 定义触摸事件回调接口
interface TouchCallbacks {
  handleVerticalMove: (deltaY: number) => void; // 新增垂直移动处理
}

@Entry
@Component
struct Index {
  //是否展示登录页
  @State showLoginPage:boolean=true;

  //UI状态
  @State toolSelect:boolean=false;
  @State cw: number=0 ;
  @State ch: number=0 ;
  @State actionCode: number = 0

  //显示状态
  @State dicomType:DicomType=DicomType.close
  @State tagState:StateButton=StateButton.close
  @State drawState:drawButton=drawButton.close
  @State @Watch("histogram") histogramState:StateButton=StateButton.close
  @State roiSaveState:ROISaveState=ROISaveState.close

  @State thumbnailState:StateButton=StateButton.close  // 新增：缩略图显示状态


//非序列图像弹出警告
  @State handlePopup1: boolean = false;
  @State handlePopup2: boolean = false;


  //变量
  @State pixelMapParams: Params = new Params();
  @State orginPixelMapParams: Params = new Params();
  @State curSeriesPixelMapParams: Params = new Params();
  @State pixelMapsParams: PixelMapsParams = new PixelMapsParams();
  @State revisePixelMapsParams: PixelMapsArrays = new PixelMapsArrays();
  @State dicomSeriesResult :DicomSeriesResult=new DicomSeriesResult();
  @State dicomResult:DicomResult=new DicomResult()
  @State previewTitle:string=""
  @State patientInfo:PatientInfo=new PatientInfo("Unknown","Unknown","Unknown","Unknown")
  @State histogramPixelMap: Params = new Params();
  @State pixelMapReviseParams: Params = new Params();
  //

  // 序列图像的索引
  @State @Watch("curPixelMap") currentIndex: number =0  ;
  @State xOffset:number=0;
  @State yOffset:number=0;

  // ====== 新增：CT值显示相关状态变量 ======
  @State ctValue: number = 0;
  @State clickPositionX: number = 0;
  @State clickPositionY: number = 0;
  @State showCTValue: boolean = false;
  @State clickMsg: string = '';
  @State pixelData: MyPixelData | null = null; // NAPI获取的原始像素数据

  //反色
  @State invertedPixelMap: image.PixelMap | undefined = undefined;

  // 窗宽窗位
  @State isAdjustingWindowWidth: boolean = false  // 是否正在调整窗宽
  @State isAdjustingWindowLevel: boolean = false // 是否正在调整窗位
  @State _brightness: number = 0 // 亮度调整值（-1.0 ~ 1.0）
  @State _contrast: number = 1.0 // 对比度调整值（0.1 ~ 5.0）
  @State isAdjusting: boolean = false; // 是否处于调整模式
  //序列图像窗宽窗位调整状态
  @State isSeriesAdjustingWindow: boolean = false; // 序列是否处于调整模式
  @State isSeriesAdjustingWindowLevel: boolean = false; // 序列是否调整窗位（亮度）
  @State isSeriesAdjustingWindowWidth: boolean = false; // 序列是否调整窗宽（对比度）
  @State seriesBrightness: number = 0; // 序列当前切片亮度（-1.0 ~ 1.0）
  @State seriesContrast: number = 1.0; // 序列当前切片对比度（0.1 ~ 5.0）

  //镜像控制
  @State scaleX: boolean = false;  // 水平缩放因子，1为正常，-1为水平镜像
  @State scaleY: boolean = false;  // 垂直缩放因子，1为正常，-1为垂直镜像

  @State currentTabIndex: number = -1;  // 1.被选中的页签索引
  @StorageLink('selectedPic') selectedPic: number = 0;

  // 控制勾画菜单显示
  @State showRoiMenu: boolean = false;
  // 控制功能菜单显示
  @State showMenu: boolean = false;
  //状态锁
  @State isClicking: boolean = false; // 标记点击状态
  @State isMenuOpen: boolean = false; // 新增菜单状态锁



  @State rotation: number = 0; // 新增旋转状态
  @State dicomKey: number = 0; // 新增，用于重置组件状态
  @State seriesImageKey: number = 0; // 初始值0，每次反色后自增

  // MPR相关状态
  @State mprImage: image.PixelMap | null = null; // MPR图像
  @State currentView: number = 0; // 当前视图（0=轴状面，1=冠状面，2=矢状面）
  @State sliceIndex: number = 0; // 切片索引
  @State totalSlices: number = 0; // 总切片数
  @State isMPRMode: boolean = false; // MPR模式标志
  @State mprTitle: string = ''; // MPR标题
  @State isMPRLoading: boolean = false; // MPR加载中标志
  @State currentViewTotalSlices: number = 0; // 当前视图的总切片数
  @State currentSeriesPath: string = ''; // 当前序列路径
  @State isTwoGridMode: boolean = false; // 二宫格模式状态
  @State currentViewSliceIndex: number = 0;//width/2 切片

  // 序列图像变换状态
  @State seriesTranslateX: number = 0; // 序列图像平移X
  @State seriesTranslateY: number = 0; // 序列图像平移Y
  @State seriesScaleValue: number = 1.0; // 序列图像缩放
  @State seriesRotation: number = 0; // 序列图像旋转
  @State seriesActiveGesture: string = ''; // 序列图像当前手势
  @State seriesTouchStartTime: number = 0; // 序列图像触摸开始时间
  @State seriesTouchStartX: number = 0; // 序列图像触摸开始X
  @State seriesTouchStartY: number = 0; // 序列图像触摸开始Y
  @State seriesTouchMoved: boolean = false; // 序列图像是否移动

  // 序列图像手势常量
  private readonly SERIES_MOVE_THRESHOLD: number = 15; // 平移阈值
  private readonly SERIES_CLICK_THRESHOLD: number = 300; // 点击阈值
  private readonly SERIES_MIN_SCALE: number = 0.5; // 最小缩放
  private readonly SERIES_MAX_SCALE: number = 3.0; // 最大缩放
  private seriesAdjustStartY: number = 0; // 仅用于计算调整的垂直位移，不影响平移

  @State seriesData: DicomSeriesItem[] = []; // DICOM序列数据
  @State pixelMaps: image.PixelMap[] = []; // 整个序列的PixelMap数组

  dialogController:CustomDialogController = new CustomDialogController({
    builder:SaveDialog({
      pixelMapParams:this.orginPixelMapParams,
      pixelMapsParams:this.pixelMapsParams,
      dicomType:this.dicomType,
      pixelMapReviseParams:this.pixelMapParams,
      pixelMapsArrays:this.revisePixelMapsParams,
      roiSaveState:this.roiSaveState,
      rotation:this.rotation,
      scaleX:this.scaleX,
      scaleY:this.scaleY
    }),
    customStyle:true,
    autoCancel:false

  })//保存界面弹窗0



  // 检查是否处于调整模式
  private async checkAdjustingMode(): Promise<boolean> {
    if (!this.isAdjusting) return true;

    // 使用正确的 promptAction 语法
    const result = await promptAction.showDialog({
      title: '提示',
      message: '是否结束窗宽/窗位调整？',
      buttons: [
        { text: '取消', color: '#000000' },
        { text: '结束调整', color: '#000000' }
      ]
    });

    // 根据用户选择处理
    if (result.index === 1) { // 用户选择了"结束调整"
      this.isAdjusting = false;
      this.isAdjustingWindowLevel = false;
      this.isAdjustingWindowWidth = false;
      return true;
    }
    return false;
  }
  //序列图像 填充
  async  curPixelMap(){
    this.curSeriesPixelMapParams.imagePixelMap=this.dicomSeriesResult.series[this.currentIndex].pixelMap
    this.histogramPixelMap.imagePixelMap=progressHistogramPixelMap(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
  }

  async histogram(){
    if(this.histogramState==StateButton.histogram&& this.dicomType == DicomType.seriesDicom){
      this.histogramPixelMap.imagePixelMap=progressHistogramPixelMap(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
      console.log("序列直方图加载");
    }
  }
  // MPR相关方法

  // 显示索引提示
  private showIndexPrompt(viewType: MPRViewType, index: number, additionalInfo?: string) {
    let viewName: string;
    switch (viewType) {
      case MPRViewType.AXIAL: viewName = '轴状面'; break;
      case MPRViewType.CORONAL: viewName = '冠状面'; break;
      case MPRViewType.SAGITTAL: viewName = '矢状面'; break;
      default: viewName = '未知视图';
    }
    let pixelmap : image.PixelMap = this.pixelMaps[2];
    const info = pixelmap.getImageInfoSync();
    const width = info.size.width;
    const height = info.size.height;
    let message = `${this.currentSeriesPath} | ${viewName} | ${viewType} | 切片索引: ${index} |  ${width} | ${height}`;
    if (additionalInfo) {
      message += ` | ${additionalInfo}`;
    }

    promptAction.showToast({
      message: message,
      duration: 3000, // 显示3秒
      bottom: '10%'   // 显示在底部10%位置
    });
  }
  /**
   * 生成MPR视图
   */
  private async generateMPR(viewType: number): Promise<void> {
    // 更新MPR相关状态
    this.currentView = viewType;
    this.isMPRMode = true;
    this.isMPRLoading = true;
    this.thumbnailState = StateButton.close; // 进入MPR模式时关闭缩略图
    this.isTwoGridMode=false;//进入MPR关闭二宫格
    this.tagState=StateButton.close;//关标签
    this.showCTValue = false; // 进入MPR模式时关闭CT值显示
    // 保存整个序列的PixelMap数组
    //this.pixelMaps = this.seriesData.map(item => item.pixelMap);


    try {
      let newPixelMap: image.PixelMap | null = null;
      let targetIndex = this.currentViewSliceIndex;

      // 如果是首次进入MPR模式，计算中间切片索引
      if (this.currentViewSliceIndex === 0) {
        if(this.pixelMapsParams.imagePixelMap!=undefined){
          let firstImage = this.pixelMapsParams.imagePixelMap[0];
          let  imageInfo = await firstImage.getImageInfo();

          switch (viewType) {
            case 1: // 冠状面
              targetIndex = Math.floor(imageInfo.size.height / 2);
              break;
            case 2: // 矢状面
              targetIndex = Math.floor(imageInfo.size.width / 2);
              break;
          }
          this.currentViewSliceIndex = targetIndex; // 保存初始索引
        }
      }

      // 根据视图类型重建
      switch (viewType) {
        case 0:
          if (this.currentIndex >= 0 && this.currentIndex < this.dicomSeriesResult.series.length) {
            if(this.pixelMapsParams.imagePixelMap!=undefined){
              newPixelMap = this.pixelMapsParams.imagePixelMap[this.currentIndex]
            }
            else{
              newPixelMap = this.dicomSeriesResult.series[this.currentIndex].pixelMap;
            }

            //this.currentIndex = this.currentIndex + 1;
          } else {
            console.error(`轴状面索引超出范围: ${this.currentIndex}`);
            promptAction.showToast({
              message: '轴状面索引超出范围',
              duration: 2000
            });
          }
          break;
        case 1: // 冠状面
          try {
            // 首先尝试使用PixelMap数组方法（推荐用于真机）
            const pixelMaps:image.PixelMap[] = this.pixelMaps
            newPixelMap = testNapi.mprReconstructFromPixelMapArray(
              this.pixelMaps, viewType, targetIndex
            );
            console.info('使用PixelMap数组方法成功重建冠状面');
          } catch (error) {
            console.warn('PixelMap数组方法失败，尝试文件夹方法:', error);
            try {
              // 回退到文件夹方法（适用于虚拟机）
              newPixelMap = await testNapi.mprReconstructFromDicomFolder(
                this.currentSeriesPath, viewType, targetIndex
              );
              console.info('使用文件夹方法成功重建冠状面');
            } catch (folderError) {
              console.error('两种MPR重建方法都失败:', folderError);
              throw new Error("两种MPR生成失败");
            }
          }
          break;
        case 2: // 矢状面
          try {
            const pixelMaps:image.PixelMap[] = this.pixelMaps
            // 首先尝试使用PixelMap数组方法（用于真机）
            // const pixelMaps =  this.dicomSeriesResult.series.map(item => item.pixelMap);
            newPixelMap = testNapi.mprReconstructFromPixelMapArray(
              this.pixelMaps, viewType, targetIndex
            );
            console.info('使用PixelMap数组方法成功重建矢状面');
          } catch (error) {
            console.warn('PixelMap数组方法失败，尝试文件夹方法:', error);
            try {
              // 回退到文件夹方法（适用于虚拟机）
              newPixelMap = await testNapi.mprReconstructFromDicomFolder(
                this.currentSeriesPath, viewType, targetIndex
              );
              console.info('使用文件夹方法成功重建矢状面');
            } catch (folderError) {
              console.error('两种MPR重建方法都失败:', folderError);
              //throw folderError;
              throw new Error("两种MPR生成失败");
            }
          }
          break;
      }

      // 处理生成的MPR图像
      if (newPixelMap) {
        this.mprImage = newPixelMap;
        this.updateMPRTitle();

        try {
          const info = newPixelMap.getImageInfoSync();
          promptAction.showToast({
            message: `MPR图像尺寸: ${info.size.width} x ${info.size.height}`,
            duration: 2000
          });
        } catch (error) {
          promptAction.showToast({
            message: 'MPR图像生成成功',
            duration: 2000
          });
        }
      } else {
        throw new Error("MPR视图生成失败");
      }
    } catch (error) {
      console.error('生成MPR失败:', error);
      promptAction.showToast({ message: 'MPR生成失败，请重试', duration: 2000 });
    } finally {
      this.isMPRLoading = false;
    }
  }

  /**
   * 显示MPR提示信息
   */
  private showMPRToast(viewName: string, index: number): void {
    const message = `${viewName} | 切片索引: ${index}`;
    promptAction.showToast({
      message: message,
      duration: 2000
    });
  }

  /**
   * 更新MPR标题
   */
  private updateMPRTitle(): void {
    let viewName: string;
    switch (this.currentView) {
      case 0: viewName = '轴状面'; break;
      case 1: viewName = '冠状面'; break;
      case 2: viewName = '矢状面'; break;
      default: viewName = '未知视图';
    }

    // 设置当前视图的总切片数
    if (this.currentView === 0) {
      this.currentViewTotalSlices = this.dicomSeriesResult.series.length;
    } else {
      // 对于冠状面和矢状面，使用第一个像素图的高度作为总切片数
      if (this.dicomSeriesResult.series.length > 0) {
        try {
          const info = this.dicomSeriesResult.series[0].pixelMap.getImageInfoSync();
          this.currentViewTotalSlices = info.size.height;
        } catch (error) {
          this.currentViewTotalSlices = this.dicomSeriesResult.series.length;
        }
      } else {
        this.currentViewTotalSlices = this.dicomSeriesResult.series.length;
      }
    }

    // 动态获取患者信息
    const patientName = this.patientInfo?.patientName && this.patientInfo.patientName !== 'Unknown' && this.patientInfo.patientName !== '' ? this.patientInfo.patientName : '';
    if(this.currentView === 0){
      this.mprTitle = `${viewName} | 切片: ${this.currentIndex + 1}/${this.currentViewTotalSlices}`;
    }else{
      this.mprTitle = `${viewName} | 切片: ${this.currentViewSliceIndex + 1}/${this.currentViewTotalSlices}`;
    }
  }

  /**
   * 切片导航
   */
  private navigateSlice(step: number): void {
    if (this.currentViewTotalSlices <= 0) {
      promptAction.showToast({ message: '切片总数未设置，请先生成MPR视图', duration: 2000 });
      return;
    }

    const newIndex = Math.max(0, Math.min(this.currentViewSliceIndex + step, this.currentViewTotalSlices - 1));
    if(this.currentView === 0){
      const newIndex = Math.max(0, Math.min(this.currentIndex + step, this.currentViewTotalSlices - 1));
      if (newIndex !== this.currentIndex) {
        this.currentIndex = newIndex;

        // 重置变换状态
        this.seriesTranslateX = 0;
        this.seriesTranslateY = 0;
        this.seriesScaleValue = 1.0;
        this.seriesRotation = 0;

        // 重置CT值显示状态
        this.showCTValue = false;

        this.generateMPR(this.currentView);
      }
    } else if (newIndex !==  this.currentViewSliceIndex) {
      this.currentViewSliceIndex = newIndex;
      this.generateMPR(this.currentView);
    }
  }

  /**
   * 退出MPR模式
   */
  private exitMPRMode(): void {
    this.isMPRMode = false;
    this.mprImage = null;
    this.mprTitle = '';
    this.sliceIndex = 0;
    this.currentView = 0;
    this.currentViewTotalSlices = 0;
    this.isMPRLoading = false;
    this.thumbnailState = StateButton.close; // 退出MPR模式时关闭缩略图
    this.showCTValue = false; // 退出MPR模式时关闭CT值显示
  }



  // 新增图像刷新方法（调用工具类）
  private refreshImage = async () => {
    await WindowLevelUtils.refreshImage(
      this.pixelMapParams,
      this.isAdjustingWindowLevel,
      this.isAdjustingWindowWidth,
      this._brightness,
      this._contrast
    );
  };

  async applyInvert() {
    // 当前使用的图像源
    let sourcePixelMap: image.PixelMap | undefined = undefined;

    // 根据当前DICOM类型选择图像源
    if (this.dicomType === DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0) {
      // 序列图像：使用当前索引的图像
      sourcePixelMap = this.dicomSeriesResult.series[this.currentIndex].pixelMap;
    } else {
      // 单张图像：使用pixelMapParams
      sourcePixelMap = this.pixelMapParams.imagePixelMap;
    }

    try {
      // 确保 sourcePixelMap 有效
      if (!sourcePixelMap) {
        prompt("无效的图像源");
        return;
      }

      // 创建反色效果
      const filter = effectKit.createEffect(sourcePixelMap).invert();
      this.invertedPixelMap = await filter.getEffectPixelMap();

      // 根据当前DICOM类型更新图像
      if (this.dicomType === DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0) {
        // 序列图像：更新当前索引的图像
        this.dicomSeriesResult.series[this.currentIndex].pixelMap = this.invertedPixelMap;

        this.seriesImageKey++; // 关键：修改Image组件的key，强制刷新
      } else {

        // 创建新的Params实例 - 确保所有属性都被复制
        const newParams = new Params(
          this.invertedPixelMap,
          this.pixelMapParams.fileName
        );
        newParams.originalPixelData = this.pixelMapParams.originalPixelData;
        // 更新状态
        this.pixelMapParams = newParams;
      }

    } catch (error) {
      prompt(`反色处理失败: ${error.code}, ${error.message}`);
    }

  }

  // 创建回调对象
  private touchCallbacks: TouchCallbacks = {
    handleVerticalMove: (deltaY: number) => {
      if (this.isAdjustingWindowLevel || this.isAdjustingWindowWidth) {
        const sensitivity = 0.001;

        if (this.isAdjustingWindowLevel) {
          // 更新亮度
          this._brightness += deltaY * sensitivity;
          this._brightness = Math.max(-1.0, Math.min(1.0, this._brightness));
        } else if (this.isAdjustingWindowWidth) {
          // 更新对比度
          this._contrast += deltaY * sensitivity;
          this._contrast = Math.max(0.1, Math.min(5.0, this._contrast));
        }

        // 触发图像刷新
        this.refreshImage();
      }
    }
  };


  private handleSeriesVerticalMove(deltaY: number): void {

    if (this.isSeriesAdjustingWindowLevel || this.isSeriesAdjustingWindowWidth) {
      const sensitivity = 0.001; // 调整灵敏度
      // 窗位调整（亮度）
      if (this.isSeriesAdjustingWindowLevel) {
        this.seriesBrightness += deltaY * sensitivity;
        this.seriesBrightness = Math.max(-1.0, Math.min(1.0, this.seriesBrightness));
      }
      // 窗宽调整（对比度）
      else if (this.isSeriesAdjustingWindowWidth) {
        this.seriesContrast += deltaY * sensitivity;
        this.seriesContrast = Math.max(0.1, Math.min(5.0, this.seriesContrast));
      }

      console.info('调整：handleSeriesVerticalMove执行')
      // 实时刷新当前切片图像
      this.refreshSeriesImage();
    }

  };

  // ====== 新增：刷新序列当前切片图像 ======
  private async refreshSeriesImage() {
    console.info('调整：refreshSeriesImage开始')
    if (this.dicomType !== DicomType.seriesDicom || !this.dicomSeriesResult.series[this.currentIndex]?.pixelMap) {
      return;
    }
    // 构造当前切片的Params对象（适配WindowLevelUtils）
    const currentSliceParams = new Params(
      this.dicomSeriesResult.series[this.currentIndex].pixelMap,
      this.dicomSeriesResult.series[this.currentIndex].fileName
    );
    currentSliceParams.originalPixelData = this.dicomSeriesResult.series[this.currentIndex].currentSliceOriginalPixelData;

    // 调用工具类刷新图像
    await WindowLevelUtils.refreshImage(
      currentSliceParams,
      this.isSeriesAdjustingWindowLevel,
      this.isSeriesAdjustingWindowWidth,
      this.seriesBrightness,
      this.seriesContrast
    );

    // 更新当前切片的PixelMap（保留调整效果）
    if(currentSliceParams.imagePixelMap)
      this.dicomSeriesResult.series[this.currentIndex].pixelMap = currentSliceParams.imagePixelMap;
    await this.curPixelMap();
    this.seriesImageKey++; // 关键：修改Image组件的key，强制刷新
  }

  // ====== 新增：保存序列当前切片原始像素数据 ======
  private async saveCurrentSliceOriginalPixels() {
    const sourcePixelMap = this.dicomSeriesResult.series[this.currentIndex]?.pixelMap;
    if (!sourcePixelMap) return;

    try {
      const imageInfo = await sourcePixelMap.getImageInfo();
      const bytesPerPixel = 4; // RGBA_8888格式
      const bufferSize = imageInfo.size.width * imageInfo.size.height * bytesPerPixel;
      const pixelBuffer = new ArrayBuffer(bufferSize);

      // 读取原始像素数据
      await sourcePixelMap.readPixels({
        pixels: pixelBuffer,
        offset: 0,
        stride: imageInfo.size.width * bytesPerPixel,
        region: { x: 0, y: 0, size: imageInfo.size }
      });
      this.dicomSeriesResult.series[this.currentIndex].currentSliceOriginalPixelData = pixelBuffer;
      this.seriesImageKey++; // 关键：修改Image组件的key，强制刷新
    } catch (error) {
      console.error('保存序列切片原始数据失败:', error);
    }
  }

  // 检查序列调整模式（提示结束调整）
  private async checkSeriesAdjustingMode(): Promise<boolean> {
    if (!this.isSeriesAdjustingWindow) return true;

    const result = await promptAction.showDialog({
      title: '提示',
      message: '是否结束序列图像窗宽/窗位调整？',
      buttons: [
        { text: '取消', color: '#000000' },
        { text: '结束调整', color: '#000000' }
      ]
    });

    if (result.index === 1) { // 用户选择“结束调整”
      this.isSeriesAdjustingWindow = false;
      this.isSeriesAdjustingWindowLevel = false;
      this.isSeriesAdjustingWindowWidth = false;
      this.seriesBrightness = 0; // 亮度调整值（-1.0 ~ 1.0）
      this.seriesContrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
      return true;
    }
    return false;
  }



  build() {
    Column() {

      Row(){
        Image($r("app.media.login_group1"))
          .width('9%')
          .height('70%')
          .objectFit(ImageFit.Contain)
          .margin({left:20,bottom:5})
          .onClick(()=>{
            this.showLoginPage=true;
          })


        Blank()
        Row({space:7}){

          this.barBuilder(BarTitle.tags, '标签')
          this.barBuilderTool(1, '工具栏')
          this.barBuilder(2, '缩略图')


          Button({ type: ButtonType.Normal, stateEffect: true }) {
            Row() {
              Image($r('app.media.main_save')).width(12).height(12).margin({ left: 5})
              Text('保存').fontSize(13).fontColor(0xffffff).margin({ left: 5, right: 12 })
            }.alignItems(VerticalAlign.Center)
          }.width('15%')
          .height('50%')
          //.margin({ bottom: 10 })
          .borderRadius(8)
          .fontSize(13)
          .backgroundColor(this.currentTabIndex === 9 ? '#5F58C7' : '#252525')
          .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
            //窗宽窗位调整是否结束
            if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
            this.dialogController.open()
          });
          Blank()

        }
        .height("100%")
        .margin({right: 5 })
        .justifyContent(FlexAlign.End)


        // this.barBuilder(BarTitle.tags, '显示标签')
        // this.barBuilderTool(1, '显示工具栏')
        // this.barBuilder(2, '显示缩略')

      }//顶部标签、工具栏、缩略图等
      .width("100%")
      .height("9%")
      .zIndex(20)
      .backgroundColor('#181818')

      Column(){

        if(this.showLoginPage){
          this.myMenu()
        }

        //Divider().vertical(true).strokeWidth(3)
        Column() {

          if ( this.drawState==drawButton.close &&this.tagState == StateButton.close &&
            (this.dicomType == DicomType.singleDicom || this.dicomType == DicomType.close)) {
            if (this.dicomType == DicomType.singleDicom && this.pixelMapParams.imagePixelMap && this.dicomResult) {
              // console.info('[调试] 渲染DisplaySingleDicom，参数：', JSON.stringify({
              //   pixelMapParams: this.pixelMapParams,
              //   patientInfo: this.dicomResult,
              //   histogramState: this.histogramState,
              //   histogram: this.histogramPixelMap,
              //   scaleX: this.scaleX,
              //   scaleY: this.scaleY
              // }))
              DisplaySingleDicom({
                pixelMapParams: this.pixelMapParams,
                patientInfo: this.patientInfo, // 传递PatientInfo对象，保证赋值链通畅
                histogramState: this.histogramState,
                histogram: this.histogramPixelMap,
                scaleX: this.scaleX,
                scaleY: this.scaleY,
                rotation: this.rotation, // 新增传递rotation
                touchCallbacks: this.touchCallbacks,  // 传递回调
                // 传递调整状态：当窗宽或窗位调整激活时，isAdjustingWindow为true
                isAdjustingWindow: this.isAdjustingWindowWidth || this.isAdjustingWindowLevel,
              })
                .key(this.dicomKey.toString()) // 新增key

            } else {
              // 黑色主内容区占位，显示病人信息

              // Column(){
              //   Text("病人姓名：" )
              //     .margin({ top:5,bottom: 3 })
              //     .width('90%')
              //     .textAlign(TextAlign.Start)
              //     .fontSize(12)
              //     .fontColor(Color.White)
              //
              //   Text("病人性别：")
              //     .margin({ bottom: 3 })
              //     .width('90%')
              //     .textAlign(TextAlign.Start)
              //     .fontSize(12)
              //     .fontColor(Color.White)
              //
              //   Text("病人ID：" )
              //     .margin({ bottom: 3 })
              //     .width('90%')
              //     .textAlign(TextAlign.Start)
              //     .fontSize(12)
              //     .fontColor(Color.White)
              //
              //   Text("实例号：" )
              //     .margin({ bottom: 3 })
              //     .width('90%')
              //     .textAlign(TextAlign.Start)
              //     .fontSize(12)
              //     .fontColor(Color.White)
              //
              //   Text("序列实例UID：")
              //     .margin({ bottom: 3 })
              //     .width('90%')
              //     .textAlign(TextAlign.Start)
              //     .fontSize(12)
              //     .fontColor(Color.White)
              // }.width("100%").height("20%").justifyContent(FlexAlign.Center).margin({left:20})

            }
          }
          // 修正：使用现有的DisplaySeriesDicom组件显示序列图像
          if (this.drawState==drawButton.close &&this.tagState == StateButton.close&& this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0 && !this.isMPRMode && !this.isTwoGridMode  ) {
            Column() {
              //Text('显示序列').fontColor(Color.White).fontSize(14).margin({top:15})

              // 直接显示DICOM图像，基于单张图像的显示逻辑
              Column() {
                // 患者信息显示
                //TODO:
                if(this.histogramState==StateButton.histogram) {
                  Row() {
                    Image(this.histogramPixelMap.imagePixelMap)
                      .margin({ top: 10, left: 10 })
                      .width('80%')
                      .height('19%')
                      .border({ width: 1 })
                      .objectFit(ImageFit.Contain)
                  }
                  .justifyContent(FlexAlign.Start)
                  .align(Alignment.Start)
                  .margin({ bottom: 10 })
                }else {
                  Column() {
                    Text("病人姓名：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.patientName || '未知'))
                      .margin({ top:5,bottom: 3 })
                      .width('90%')
                      .textAlign(TextAlign.Start)
                      .fontSize(12)
                      .fontColor(Color.White)

                    Text("病人性别：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.patientGender || '未知'))
                      .margin({ bottom: 3 })
                      .width('90%')
                      .textAlign(TextAlign.Start)
                      .fontSize(12)
                      .fontColor(Color.White)

                    Text("病人ID：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.patientId || '未知'))
                      .margin({ bottom: 3 })
                      .width('90%')
                      .textAlign(TextAlign.Start)
                      .fontSize(12)
                      .fontColor(Color.White)

                    Text("实例号：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.instanceId || '未知'))
                      .margin({ bottom: 3 })
                      .width('90%')
                      .textAlign(TextAlign.Start)
                      .fontSize(12)
                      .fontColor(Color.White)

                    Text("序列实例UID：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.SeriesInstanceUID || '未知'))
                      .margin({ bottom: 3 })
                      .width('90%')
                      .textAlign(TextAlign.Start)
                      .fontSize(12)
                      .fontColor(Color.White)
                  }
                  .width("100%").height('20%').justifyContent(FlexAlign.Center)
                  .margin({left:20})
                  .zIndex(12)
                  .backgroundColor(Color.Transparent)
                  //.padding(10)
                }


                // 主DICOM图像显示
                if (this.dicomSeriesResult.series[this.currentIndex]?.pixelMap) {
                  Image(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
                    .width("100%")
                      //.zIndex(12)
                    .aspectRatio(1)
                    .interpolation(ImageInterpolation.High)
                    .margin({ top: 10 })
                    .border({ width: 2
                      //, color: Color.White
                    })
                      // 绑定序列图像渲染key，seriesImageKey变化时重新渲染
                    .key(this.seriesImageKey.toString())
                      // 应用变换
                    .translate({ x: this.seriesTranslateX, y: this.seriesTranslateY })
                    .scale({ x: this.seriesScaleValue, y: this.seriesScaleValue })
                    .rotate({ angle: this.seriesRotation })
                      // 应用镜像
                    .scale({ x: this.scaleX ? -1 : 1, y: this.scaleY ? -1 : 1 })
                      // 绑定手势
                    .gesture(
                      GestureGroup(GestureMode.Parallel,
                        // 单指平移手势
                        PanGesture({ fingers: 1 })
                          .onActionStart((event: GestureEvent) => {
                            if (this.isSeriesAdjustingWindow) {
                              if (event.fingerList && event.fingerList.length > 0) {
                                // 记录初始位置（不更新起始位置）
                                this.seriesAdjustStartY = event.fingerList[0].globalY;
                              }
                              return;
                            }

                            this.seriesTouchStartTime = new Date().getTime();
                            if (event.fingerList && event.fingerList.length > 0) {
                              this.seriesTouchStartX = event.fingerList[0].globalX;
                              this.seriesTouchStartY = event.fingerList[0].globalY;
                            }
                            this.seriesActiveGesture = 'pan';
                            this.seriesTouchMoved = false;
                          })
                          .onActionUpdate((event: GestureEvent) => {
                            // 若处于窗宽窗位调整状态，计算累计位移
                            if (this.isSeriesAdjustingWindow) {
                              if (event.fingerList && event.fingerList.length > 0) {
                                const currentY = event.fingerList[0].globalY;
                                // 计算从起始位置到当前位置的总位移（累计值）
                                const deltaY = currentY - this.seriesAdjustStartY;
                                this.handleSeriesVerticalMove(deltaY);
                              }
                              return; // 阻止后续平移操作
                            }


                            if (this.seriesActiveGesture !== 'pan') return;
                            if (event.fingerList && event.fingerList.length > 0) {
                              const currentX = event.fingerList[0].globalX;
                              const currentY = event.fingerList[0].globalY;
                              const deltaX = currentX - this.seriesTouchStartX;
                              const deltaY = currentY - this.seriesTouchStartY;
                              if (Math.abs(deltaX) > this.SERIES_MOVE_THRESHOLD || Math.abs(deltaY) > this.SERIES_MOVE_THRESHOLD) {
                                this.seriesTouchMoved = true;
                                this.seriesTranslateX += deltaX;
                                this.seriesTranslateY += deltaY;
                                this.seriesTouchStartX = currentX;
                                this.seriesTouchStartY = currentY;
                              }
                            }
                          })
                          .onActionEnd(() => {
                            // 若处于窗宽窗位调整状态，重置起始位置
                            if (this.isSeriesAdjustingWindow) {
                              this.seriesAdjustStartY = 0; // 重置起始位置
                              return;
                            }
                            this.seriesActiveGesture = '';
                          }),
                        // 双指缩放手势
                        PinchGesture()
                          .onActionStart(() => {
                            if (this.isSeriesAdjustingWindow) return;
                            this.seriesActiveGesture = 'pinch';
                          })
                          .onActionUpdate((event: GestureEvent) => {
                            if (this.isSeriesAdjustingWindow) return;
                            if (this.seriesActiveGesture !== 'pinch') return;
                            const newScale = this.seriesScaleValue * event.scale;
                            if (newScale >= this.SERIES_MIN_SCALE && newScale <= this.SERIES_MAX_SCALE) {
                              this.seriesScaleValue = newScale;
                            }
                          })
                          .onActionEnd(() => {
                            if (this.isSeriesAdjustingWindow) return;
                            this.seriesActiveGesture = '';
                          }),
                        // 双指旋转手势
                        RotationGesture()
                          .onActionStart(() => {
                            if (this.isSeriesAdjustingWindow) return;
                            this.seriesActiveGesture = 'rotate';
                          })
                          .onActionUpdate((event: GestureEvent) => {
                            if (this.isSeriesAdjustingWindow) return;
                            if (this.seriesActiveGesture !== 'rotate') return;
                            this.seriesRotation += event.angle * 0.3;
                          })
                          .onActionEnd(() => {
                            if (this.isSeriesAdjustingWindow) return;
                            this.seriesActiveGesture = '';
                          }),
                        // 单击手势 - 获取CT值
                        TapGesture()
                          .onAction(async (event: GestureEvent) => {
                            if (this.isSeriesAdjustingWindow) return;

                            // 检查是否有有效的触摸点
                            if (event.fingerList && event.fingerList.length > 0) {
                              const touch = event.fingerList[0];
                              const localX = touch.localX; // Image控件内本地X
                              const localY = touch.localY; // Image控件内本地Y
                              const imageWidth = Number(event.target.area.width) || 0;   // Image控件实际宽度，转换为number类型
                              const imageHeight = Number(event.target.area.height) || 0; // Image控件实际高度，转换为number类型

                              // 检查点击是否在图像范围内
                              if (localX < 0 || localY < 0 || localX >= imageWidth || localY >= imageHeight || imageWidth <= 0 || imageHeight <= 0) {
                                console.info('[调试] 点击超出图像显示区域或图像尺寸无效');
                                return;
                              }

                              try {
                                // 获取当前序列项
                                const currentItem = this.dicomSeriesResult.series[this.currentIndex];
                                if (currentItem?.pixelMap) {
                                  // 获取图像信息
                                  const imageInfo = await currentItem.pixelMap.getImageInfo();
                                  const pixelMapWidth: number = imageInfo.size.width;
                                  const pixelMapHeight: number = imageInfo.size.height;

                                  // 计算像素坐标
                                  const pixelX: number = Math.round((localX / imageWidth) * (pixelMapWidth - 1));
                                  const pixelY: number = Math.round((localY / imageHeight) * (pixelMapHeight - 1));

                                  console.info(`[调试] 序列图片点击: pixelX=${pixelX}, pixelY=${pixelY}, pixelMapWidth=${pixelMapWidth}, pixelMapHeight=${pixelMapHeight}`);

                                  // 优先使用NAPI原始像素数据，如果没有则使用备用方法
                                  let pixelValue: number = 0;
                                  if (this.pixelData != null) {
                                    // 使用NAPI原始像素数据
                                    pixelValue = myGetPixelValueFromPixelData(this.pixelData, pixelX, pixelY);
                                    console.info(`[调试] 序列图片NAPI原始像素值: ${pixelValue}`);
                                  } else {
                                    // 备用方法：从PixelMap获取像素值
                                    pixelValue = await myGetPixelValue(currentItem.pixelMap, pixelX, pixelY);
                                    console.info(`[调试] 序列图片备用方法像素值: ${pixelValue}`);
                                  }

                                  // 计算CT值
                                  let ctValue: number = pixelValue;
                                  if (currentItem.tags) {
                                    const params = myGetRescaleParameters(currentItem.tags);
                                    console.info(`[调试] 序列图片Rescale参数: slope=${params.slope}, intercept=${params.intercept}`);
                                    console.info(`[调试] 原始像素值: ${pixelValue}, 计算前CT值: ${pixelValue}`);
                                    ctValue = myCalculateCTValue(pixelValue, params.slope, params.intercept);
                                    console.info(`[调试] 计算后CT值: ${ctValue}, 计算公式: ${pixelValue} * ${params.slope} + ${params.intercept}`);
                                  }

                                  // 更新CT值显示状态
                                  this.ctValue = ctValue;
                                  this.clickPositionX = pixelX;
                                  this.clickPositionY = pixelY;
                                  this.showCTValue = true;
                                  this.clickMsg = `CT值: ${ctValue} HU 坐标: (${pixelX}, ${pixelY}) 原始值: ${pixelValue}`;

                                  console.info('[调试] 序列图片CT值计算完成: ' + this.clickMsg);


                                }
                              } catch (error) {
                                console.error('[调试] 序列图片CT值计算失败:', error);
                                promptAction.showToast({
                                  message: 'CT值计算失败',
                                  duration: 2000
                                });
                              }
                            }
                          })
                      )
                    )
                } else {
                  Text('图像加载失败')
                    .fontSize(16)
                    .fontColor(Color.Red)
                    .margin({ top: 20 })
                }

                if (this.isSeriesAdjustingWindowWidth || this.isSeriesAdjustingWindowLevel) {
                  Button('结束调整')
                    .width(100)
                    .height(35)
                    .position({ x: '80%', y: '15%' }) // 基于父Column定位，避免遮挡主图像
                    .zIndex(20) // 确保按钮在最上层，不被其他元素覆盖
                    .onClick(() => {
                      this.isSeriesAdjustingWindow = false;
                      this.isSeriesAdjustingWindowLevel = false;
                      this.isSeriesAdjustingWindowWidth = false;
                    })
                }

                // 序列导航控制 - 移到图片下方
                Row({ space: 20 }) {
                  Button('← 前一张')
                    .width(100)
                    .enabled(this.currentIndex > 0)
                    .onClick(async () => {
                      // 拦截：调整中不允许切换
                      if (this.isSeriesAdjustingWindow) {
                        promptAction.showToast({
                          message: '请先结束窗宽/窗位调整再切换切片',
                          duration: 2000
                        });
                        return;
                      }
                      if (this.currentIndex > 0) {
                        this.currentIndex--;
                        // 重置变换状态
                        this.seriesTranslateX = 0;
                        this.seriesTranslateY = 0;
                        this.seriesScaleValue = 1.0;
                        this.seriesRotation = 0;
                        // 重置CT值显示状态
                        this.showCTValue = false;
                        //重置镜像状态
                        this.scaleX = false;
                        this.scaleY = false;
                        // 加载新图像的NAPI原始像素数据
                        console.info(`[调试] 导航到前一张，当前索引: ${this.currentIndex}`);
                        this.pixelData = await myLoadPixelDataByNapi(this.dicomSeriesResult, this.currentIndex);
                        console.info(`[调试] 前一张图像NAPI原始像素数据加载完成`);
                      }
                    })

                  Text(`${this.currentIndex + 1} / ${this.dicomSeriesResult.series.length}`)
                    .fontSize(16)
                    .fontColor(Color.White)
                    .fontWeight(FontWeight.Medium)

                  Button('后一张 →')
                    .width(100)
                    .enabled(this.currentIndex < this.dicomSeriesResult.series.length - 1)
                    .onClick(async () => {
                      if (this.isSeriesAdjustingWindow) {
                        promptAction.showToast({ message: '请先结束调整再切换切片', duration: 2000 });
                        return;
                      }
                      if (this.currentIndex < this.dicomSeriesResult.series.length - 1) {
                        this.currentIndex++;
                        // 重置变换状态
                        this.seriesTranslateX = 0;
                        this.seriesTranslateY = 0;
                        this.seriesScaleValue = 1.0;
                        this.seriesRotation = 0;
                        // 重置CT值显示状态
                        this.showCTValue = false;
                        //重置镜像状态
                        this.scaleX = false;
                        this.scaleY = false;
                        // 加载新图像的NAPI原始像素数据
                        console.info(`[调试] 导航到后一张，当前索引: ${this.currentIndex}`);
                        this.pixelData = await myLoadPixelDataByNapi(this.dicomSeriesResult, this.currentIndex);
                        console.info(`[调试] 后一张图像NAPI原始像素数据加载完成`);
                      }
                    })
                }
                .width('100%')
                .justifyContent(FlexAlign.Center)
                .margin({ top: 30, bottom: 16 })

                // CT值显示区域 - 仅在点击时显示
                if (this.showCTValue) {
                  Column() {
                    Text(this.clickMsg)
                      .fontSize(14)
                      .fontColor(Color.Yellow)
                      .textAlign(TextAlign.Center)
                      .backgroundColor(Color.Black)
                      .padding(10)
                      .border({ width: 1, color: Color.Yellow })
                      .borderRadius(8)
                  }
                  .width('100%')
                  .alignItems(HorizontalAlign.Center)
                  .margin({ top: 10, bottom: 10 })
                }

                // 缩略图预览 - 仅在开启状态下显示
                if (this.thumbnailState === StateButton.tag) {
                  Column() {
                    Text('缩略图预览')
                      .fontSize(16)
                      .fontColor(Color.White)
                      .margin({ bottom: 6 })

                    Scroll() {
                      Row({ space: 8 }) {
                        ForEach(this.dicomSeriesResult.series, (item: DicomSeriesItem, index: number) => {
                          Column() {
                            Image(item.pixelMap)
                              .width(70)
                              .height(70)
                              .aspectRatio(1)
                              .interpolation(ImageInterpolation.High)
                              .border({
                                width: this.currentIndex === index ? 3 : 1,
                                color: this.currentIndex === index ? '#574efa': Color.Transparent
                              })
                              .onClick(() => {
                                if (this.isSeriesAdjustingWindow) {
                                  promptAction.showToast({ message: '请先结束调整再切换切片', duration: 2000 });
                                  return;
                                }
                                console.info(`点击缩略图，索引: ${index}`);
                                this.currentIndex = index;
                                // 重置变换状态
                                this.seriesTranslateX = 0;
                                this.seriesTranslateY = 0;
                                this.seriesScaleValue = 1.0;
                                this.seriesRotation = 0;
                                // 重置CT值显示状态
                                this.showCTValue = false;
                              })

                            Text(`${index + 1}`)
                              .fontSize(12)
                              .fontColor(Color.White)
                              .margin({ top: 4 })

                            // 显示文件名
                            Text(item.fileName ?
                            item.fileName.substring(item.fileName.lastIndexOf('/') + 1) :
                              '未知文件')
                              .fontSize(10)
                              .fontColor(Color.White)
                              .margin({ top: 3 })
                              .maxLines(2)
                              .textOverflow({ overflow: TextOverflow.Ellipsis })
                          }
                          .margin({ right: 10 })
                        })
                      }
                    }
                    .scrollable(ScrollDirection.Horizontal)
                    .scrollBarColor(Color.Gray)
                    .scrollBarWidth(3)
                    .scrollBar(BarState.On)
                    .onWillScroll((xOffset: number, yOffset: number, scrollState: ScrollState) => {
                       console.info(xOffset + ' ' + yOffset);
                     })
                    .width('100%')
                    .height(100)
                  }
                  .width('100%')
                  .margin({ top: 10,bottom:40 })
                }
              }
              .backgroundColor(Color.Black)
              .padding(16)
            }
          }

          // MPR显示区域
          if (this.isMPRMode && this.mprImage) {
            Column() {
              // MPR标题
              if (this.mprTitle) {
                Text(this.mprTitle)
                  .fontSize(16)
                  .fontColor(Color.White)
                  .margin({ bottom: 8 })
                  .textAlign(TextAlign.Center)
              }

              // MPR图像显示
              Image(this.mprImage)
                .width('100%')
                .aspectRatio(1)
                .interpolation(ImageInterpolation.High)
                .border({ width: 2 })

              // MPR切片导航控制
              if(this.currentView === 0 && this.currentViewTotalSlices > 0){
                Row({ space: 20 }) {
                  // 前一切片按钮
                  Button('← 前一切片')
                    .width(100)
                    .enabled(this.currentIndex > 0)
                    .onClick(() => this.navigateSlice(-1))

                  // 当前切片位置显示
                  Text(`${this.currentIndex + 1}/${this.currentViewTotalSlices}`)
                    .fontSize(16)
                  //.fontColor(Color.White)

                  // 后一切片按钮
                  Button('后一切片 →')
                    .width(100)
                    .enabled(this.currentIndex < this.currentViewTotalSlices - 1)
                    .onClick(() => this.navigateSlice(1))
                }
                .margin({ top: 16 })
                .justifyContent(FlexAlign.Center)

              } else if (this.currentViewTotalSlices > 0) {
                Row({ space: 20 }) {
                  // 前一切片按钮
                  Button('← 前一切片')
                    .width(100)
                    .enabled(this.currentViewSliceIndex > 0)
                    .onClick(() => this.navigateSlice(-1))

                  // 当前切片位置显示
                  Text(`${this.currentViewSliceIndex + 1}/${this.currentViewTotalSlices}`)
                    .fontSize(16)
                    .fontColor(Color.Blue)

                  // 后一切片按钮
                  Button('后一切片 →')
                    .width(100)
                    .enabled(this.currentViewSliceIndex < this.currentViewTotalSlices - 1)
                    .onClick(() => this.navigateSlice(1))
                }
                .margin({ top: 16 })
                .justifyContent(FlexAlign.Center)
              }

              // MPR加载指示器
              if (this.isMPRLoading) {
                Progress({ value: 0 })
                  .color('#574efa')
                  .style({ strokeWidth: 3 })
                  .width('100%')
                  .height(3)
                  .margin({ top: 16 })
              }
            }
            .width('100%')
            .padding(16)
          }

          // 二宫格显示区域
          if (this.isTwoGridMode && this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0) {
            Column() {
              Text('二宫格模式')
                .fontSize(16)
                .fontColor(Color.White)
                .margin({ bottom: 16 })
                .textAlign(TextAlign.Center)

              //Row({ space: 16 }) {
              // 左侧图像（当前切片）
              Column() {
                Text(`切片 ${this.currentIndex + 1}`)
                  .fontSize(12)
                  .fontColor(Color.Gray)
                  .margin({ bottom: 8 })

                Image(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
                  .width('60%')
                  .aspectRatio(1)
                  .objectFit(ImageFit.Contain)
                  .border({ width: 1, color: Color.Gray })
              }

              // 右侧图像（下一切片或当前切片）
              Column() {
                Text(`切片 ${((this.currentIndex + 1) % this.dicomSeriesResult.series.length) + 1}`)
                  .fontSize(12)
                  .fontColor(Color.Gray)
                  .margin({ bottom: 8 })

                Image(this.dicomSeriesResult.series[(this.currentIndex + 1) % this.dicomSeriesResult.series.length].pixelMap)
                  .width('60%')
                  .aspectRatio(1)
                  .objectFit(ImageFit.Contain)
                  .border({ width: 1, color: Color.Gray })
              }
              // }


              // 二宫格导航控制
              Row({ space: 20 }) {
                Button('← 前一张')
                  .width(100)
                  .enabled(this.currentIndex > 0)
                  .onClick(() => {
                    if (this.currentIndex > 0) {
                      this.currentIndex--;
                    }
                  })

                Text(`${this.currentIndex + 1} / ${this.dicomSeriesResult.series.length}`)
                  .fontSize(16)
                  .fontColor(Color.White)

                Button('后一张 →')
                  .width(100)
                  .enabled(this.currentIndex < this.dicomSeriesResult.series.length - 1)
                  .onClick(() => {
                    if (this.currentIndex < this.dicomSeriesResult.series.length - 1) {
                      this.currentIndex++;
                    }
                  })
              }
              .margin({ top: 16 })
              .justifyContent(FlexAlign.Center)
            }
            .width('100%')
            .padding(16)
          }


          if (this.tagState == StateButton.tag && this.dicomType==DicomType.singleDicom ) {
            Tags({
              tags: this.dicomResult.tags
            })
          }

          if (this.tagState == StateButton.tag && this.dicomType==DicomType.seriesDicom ) {
            Tags({
              tags: this.dicomSeriesResult.series[this.currentIndex].tags.tags
            })
          }

          //tag()
          // DisplayDicomImage({})
          /*if(!this.selectedPic)
          {DetailListPage()}
          else {
            DetailPage()
          }*/
          /*Image(this._pixelMap)
            .width('100%').height('100%').objectFit(ImageFit.Contain)*/

          //勾画组件
          if (this.drawState==drawButton.on && this.tagState==StateButton.close&& (this.dicomType==DicomType.singleDicom||this.dicomType==DicomType.close)){

            drawCanvas({
              actionCode: this.actionCode,
              pixelMapParams:this.pixelMapParams,
              histogramState:this.histogramState,
              pixelMapReviseParams:this.pixelMapReviseParams,      //无效参数，现在修改的图就是this.pixelMapParams

              scaleX : this.scaleX,  // 水平镜像
              scaleY : this.scaleY ,// 垂直镜像（可单独控制）
              roiSaveState:this.roiSaveState,
            })
          }
          if (this.drawState==drawButton.on && this.tagState==StateButton.close&& (this.dicomType==DicomType.seriesDicom||this.dicomType==DicomType.close)){

            drawCanvas({
              actionCode: this.actionCode,
              pixelMapParams:this.curSeriesPixelMapParams,
              histogramState:this.histogramState,
              pixelMapReviseParams:this.pixelMapReviseParams,

              scaleX : this.scaleX,  // 水平镜像
              scaleY : this.scaleY ,// 垂直镜像（可单独控制）
              roiSaveState:this.roiSaveState,
            })
          }

          // 结束调整按钮（在调整模式下显示）
          if (this.isAdjustingWindowLevel || this.isAdjustingWindowWidth) {
            Button('结束调整')
              .width(80)
              .height(30)
              .position({ x: '75%', y: '22%' })
              .onClick(() => {
                this.isAdjusting = false;
                this.isAdjustingWindowLevel = false;
                this.isAdjustingWindowWidth = false;
              })
          }

        }//选择图像后显示具体内容
        .width('100%')
        .height('72%')
        .zIndex(10)
        .backgroundColor('#252525')



        Column(){
          //如果点击工具栏显示各种工具
          if(this.toolSelect){

            //底部工具栏
            Row(){

              //图像标注
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.pencil'))
                    .width(29).height(30)
                  Text('图像标注').fontSize(12).fontColor(Color.White).margin({top:8})
                }
                .alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              }.width('16.5%').height('100%').border({color:'#000000'})
              //.backgroundColor(this.drawState ? '#424243': '#181818')
               // .backgroundColor(this.showRoiMenu ? '#424243': '#181818')
              .tabTitleStyle(this.currentTabIndex === 3 ? Color.Black : '#959595')
             .backgroundColor(Color.Transparent)
              .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
                //窗宽窗位调整是否结束
                if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) {
                  this.showRoiMenu=false
                  return
                };
                this.showRoiMenu=true

                //this.drawState=(this.drawState==drawButton.on?drawButton.close:drawButton.on);
                this.tagState=StateButton.close
              })
              .margin(2)
              .bindMenu(this.MarkMenu())
              //***下面注释别删，是要用的功能
              // .bindMenu(this.showRoiMenu,this.MarkMenu(), {
              //   onAppear: () => {
              //   },
              //   onDisappear: () => {
              //     this.showRoiMenu = false;
              //   }
              // })

              //窗宽窗位
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.window_change'))
                    .width(27).height(28)
                  Text('窗口技术').fontSize(12).fontColor(Color.White).margin({top:8})
                }.alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              }//.backgroundColor(this.isAdjusting ? '#424243': '#181818')
              .backgroundColor(Color.Transparent)
              .width('16.5%').height('100%').backgroundColor(Color.Transparent).bindMenu(this.WindowMenu())


              //图像处理
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.pic_change'))
                    .width(27).height(28)
                  Text('图像处理').fontSize(12).fontColor(Color.White).margin({top:8})
                }
                .alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              }.width('16.5%').height('100%')
              .tabTitleStyle(this.currentTabIndex === 3 ? Color.Black : '#959595')
              .backgroundColor(Color.Transparent)
              //.backgroundColor(this.isAdjusting ? '#424243': '#181818')
              .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
                // 当菜单已打开时，点击仅关闭菜单（跳过业务逻辑）
                if (this.isMenuOpen) return;

                // 防抖：若正在处理中，忽略点击
                if (this.isClicking) {
                  return;
                }
                this.isClicking = true; // 锁定
                if(this.drawState){
                  AlertDialog.show(
                    {
                      title: '退出图片勾画？',
                      message: '退出图片勾画后，之前的墨迹将无法撤回',
                      autoCancel: true,
                      alignment: DialogAlignment.Bottom,
                      gridCount: 4,
                      offset: { dx: 0, dy: -20 },
                      primaryButton: {
                        value: '确认',
                        action: () => {
                          this.drawState=drawButton.close
                          this.showMenu = true; // 关闭勾画后才显示菜单
                          this.isClicking = false; // 解锁
                        }
                      },
                      secondaryButton: {
                        value: '取消',
                        action: () => {
                          this.showMenu = false; // 取消操作不显示菜单
                          this.isClicking = false; // 解锁
                        }
                      },
                      cancel: () => {
                        console.info('Closed callbacks')
                        this.isClicking = false; // 解锁
                      }
                    }

                  )
                }
                else { //窗宽窗位调整是否结束
                  if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) {
                    this.showMenu = true; // 条件满足后显示菜单
                  }
                  else{
                    this.showMenu = false;
                  }
                  this.isClicking = false; // 解锁
                }

              })
              .bindMenu(this.FuncMenu())
              //***下面注释别删，是要加的功能

              // .bindMenu(this.showMenu,this.FuncMenu() , {
              //
              //   onAppear: () => {
              //     this.isMenuOpen = true;   // 菜单显示时更新状态
              //   },
              //   onDisappear: () => {
              //     this.isMenuOpen = false;  // 菜单隐藏时更新状态
              //     this.showMenu = false;
              //   }
              // })



              //二宫格
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.double'))
                    .width(27).height(28)
                  Text('二宫格').fontSize(12).fontColor(Color.White).margin({top:8})
                }
                .alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              }.width('16.5%').height('100%')
              //.tabTitleStyle(this.currentTabIndex === 4 ? Color.Black : '#959595')
              //.borderRadius(8)
              .bindPopup(this.handlePopup1, {message: '该功能仅序列图像支持', })
              //.backgroundColor(this.isTwoGridMode ? '#424243': '#181818')
              .backgroundColor(Color.Transparent)
              .onClick(async () => { // 选择新的页签时，修改被选中的页签索引

                if (this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0){
                  if(this.drawState){
                    AlertDialog.show(
                      {
                        title: '退出图片勾画？',
                        message: '退出图片勾画后，之前的墨迹将无法撤回',
                        autoCancel: true,
                        alignment: DialogAlignment.Bottom,
                        gridCount: 4,
                        offset: { dx: 0, dy: -20 },
                        primaryButton: {
                          value: '确认',
                          action: () => {
                            this.drawState=drawButton.close
                          }
                        },
                        secondaryButton: {
                          value: '取消',
                          action: () => {

                          }
                        },
                        cancel: () => {
                          console.info('Closed callbacks')
                        }
                      }

                    )
                  }
                  else { //窗宽窗位调整是否结束
                    if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) {
                      return;
                    }
                    // 切换二宫格模式
                    this.isTwoGridMode = !this.isTwoGridMode;
                    // 重置组件状态
                    if (!this.isTwoGridMode) {
                      this.dicomKey++; // 退出二宫格模式时重置组件
                    }
                    // 进入二宫格模式时关闭缩略图
                    if (this.isTwoGridMode) {
                      this.isMPRMode= false;//关MPR
                      this.thumbnailState = StateButton.close;//关缩略图
                      this.showCTValue = false; // 进入二宫格模式时关闭CT值显示
                    }
                  }
                }
                else
                {
                   this.handlePopup1 = !this.handlePopup1;
                }

              })




              //直方图
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.histogram'))
                    .width(27).height(28)
                  Text('直方图').fontSize(12).fontColor(Color.White).margin({top:8})
                }
                .alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              } .width('16.5%').height('100%')
              .tabTitleStyle(this.currentTabIndex === 8 ? Color.Black : '#959595')
              //.backgroundColor(this.histogramState==StateButton.close? '#424243': '#181818')
              .backgroundColor(Color.Transparent)
              .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
                //窗宽窗位调整是否结束
                if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
                if(this.histogramState==StateButton.close){
                  this.histogramState=StateButton.histogram;
                  this.isTwoGridMode=false;//关二宫格
                  this.isMPRMode= false;//关MPR
                  this.thumbnailState=StateButton.close; // 打开直方图时关闭缩略图
                  this.showCTValue = false; // 打开直方图时关闭CT值显示
                }else{
                  this.histogramState=StateButton.close
                }
              })



              //MPR显示
              Button({ type: ButtonType.Normal, stateEffect: true }){
                Column(){
                  Image($r('app.media.img_4'))
                    .width(27).height(28)
                  Text('MPR显示').fontSize(12).fontColor(Color.White).margin({top:8})
                }
                .alignItems(HorizontalAlign.Center).justifyContent(FlexAlign.Center)
              } .width('16.5%').height('100%').backgroundColor(Color.Transparent)
                //.backgroundColor(this.isMPRMode ? '#424243': '#181818')
              .backgroundColor(Color.Transparent)
                .bindPopup(this.handlePopup2, {message: '该功能仅序列图像支持', }).bindMenu(this.MPRMenu())
                .onClick(async () => {
                 if (this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0){
                   }
                 else{
                  this.handlePopup2 = !this.handlePopup2;
                }

              })



            }
            .width("100%").height("9%").alignItems(VerticalAlign.Bottom).backgroundColor('#181818').zIndex(20)
            .position({ x: '0%',y:85})


          }

        }.width('100%')
        .height('25%')
        .zIndex(20)
        .justifyContent(FlexAlign.End)


      }.width("100%")
      .height('100%')




    }.backgroundColor(0x181818)
    .width("100%")
    .height("100%")
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])


  }

  // aboutToDisappear(): void {
  //   this.pixelMapReviseParams.imagePixelMap=undefined
  // }

  aboutToAppear() {
    console.info('[调试] 渲染DisplaySingleDicom，参数：', JSON.stringify({
      pixelMapParams: this.pixelMapParams,
      patientInfo: this.dicomResult,
      histogramState: this.histogramState,
      histogram: this.histogramPixelMap,
      scaleX: this.scaleX,
      scaleY: this.scaleY
    }))
  }

  @Builder barBuilder(index: number, title: string) {
    Column() {

      Button({ type: ButtonType.Normal, stateEffect:true }){
        Text(title).fontSize(13).fontColor(0xffffff)
      }
      .width('14%')
      .height('50%')
      .margin({ bottom: 10 ,right:5})
      .borderRadius(8)
      .tabTitleStyle(this.currentTabIndex === index ? '#5F58C7':'#959595')
      .backgroundColor(this.currentTabIndex === index ? '#5F58C7' :'#252525')
      .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
        if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
        if(this.toolSelect){
          this.toolSelect=false;
        }
        if(index==1|| index==3 || index==7){
        }
        else if( this.currentTabIndex != index)
        {
          this.currentTabIndex = index;
        }
        else {this.currentTabIndex =-1;}
        if(index==BarTitle.tags)
        {
          if(this.drawState==drawButton.on){
            prompt("未关闭绘画模式，请先点击返回")
            return
          }
          if(this.tagState==StateButton.close){
            this.drawState=drawButton.close
            this.tagState=StateButton.tag
            this.thumbnailState=StateButton.close; // 打开标签时关闭缩略图

            this.showCTValue = false; // 打开标签时关闭CT值显示
          }else{
            this.tagState=StateButton.close
          }
        }
        // 新增：缩略图按钮逻辑
        else if(index==2) // 缩略图按钮索引
        {
          if (this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0){
          }
          else{
            prompt("非序列图像无法显示缩略图，请先点击返回")
            return
          }
          if(this.thumbnailState==StateButton.close){
            this.drawState=drawButton.close
            this.tagState=StateButton.close
            this.thumbnailState=StateButton.tag
          }else{
            this.thumbnailState=StateButton.close
          }
        }
      });


    }
  }


  @Builder barBuilderTool(index: number, title: string) {
    Column() {
      Button({ type:ButtonType.Normal, stateEffect:true }){
        Text(title).fontSize(13).fontColor(0xffffff)
      }
      .width('14%')
      .height('50%')
      .margin({ bottom: 10 ,right:5})
      .borderRadius(8)
      .backgroundColor(0x252525)
      .tabTitleStyle(this.currentTabIndex === index ? '#5F58C7':'#959595')
      //.borderRadius(8)
      .backgroundColor(this.toolSelect===true ? '#5F58C7' :'#252525')
      .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
        if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
        if(index==1|| index==3 || index==7){}
        else if( this.currentTabIndex != index)
        {this.currentTabIndex = index;}
        else {this.currentTabIndex =-1;}

        this.toolSelect=!this.toolSelect
        // 打开工具栏时关闭缩略图
        if (this.toolSelect) {
          this.thumbnailState=StateButton.close;
          if(this.tagState=StateButton.tag){this.tagState=StateButton.close;this.currentTabIndex != index}
          ;//打开工具栏关标签
          this.showCTValue = false; // 打开工具栏时关闭CT值显示
        }

      })

    }
  }
  @Builder barBuilderFunc(index: number, title: string) {
    Column() {

      Button({ type:ButtonType.Normal, stateEffect:true }){
        Text(title).padding(4)
      }
      .tabTitleStyle(this.currentTabIndex === index ? '#5F58C7':'#959595')
      .width(30)
      //.borderRadius(8)
      .opacity(20)
      .backgroundColor(this.currentTabIndex === index ?Color.Blue:Color.Gray)
      .onClick(async () => { // 选择新的页签时，修改被选中的页签索引
        if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
        if(index==1|| index==3 || index==7){}
        else if( this.currentTabIndex != index)
        {this.currentTabIndex = index;}
        else {this.currentTabIndex =-1;}
        /*if( this.currentTabIndex != index)
        {this.currentTabIndex = index;}
        else {this.currentTabIndex =-1;}*/
      })
      .margin(2)
      .bindMenu(this.FuncMenu())
    }
  }
  @Builder
  myMenu(){
    Column() {
      // 标题
      Column(){
        Stack(){
          Image($r("app.media.login_pics"))
            .fitOriginalSize(true)
            .width('100%')
            .height('100%')
            .objectFit(ImageFit.Contain)

          Column(){
            Row({space:8}){
              Button({ type: ButtonType.Normal }){
                Text('打开单张图像').fontSize(14).fontColor(0xffffff)
              }
              .width('34%')
              .height('100%')
              .margin({ bottom: 15 })
              .borderRadius(8)
              .backgroundColor(0x4E46B4)
              .onClick(async () => {
                if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
                this.dicomKey++; // 新增

                await openDicomFile(this.pixelMapParams,this.patientInfo,this.dicomResult,this.histogramPixelMap)
                this.pixelMapReviseParams.imagePixelMap=undefined
                // ObjectUtil.Assign(this.orginPixelMapParams.imagePixelMap,this.pixelMapParams.imagePixelMap)
                if(this.pixelMapParams.imagePixelMap!=undefined){
                  this.orginPixelMapParams.imagePixelMap = this.pixelMapParams.imagePixelMap
                }
                // this.orginPixelMapParams.imagePixelMap=this.pixelMapParams.imagePixelMap
                this.rotation = 0;
                this.scaleX = false;
                this.scaleY = false;
                this.showLoginPage = false;
                this.thumbnailState = StateButton.close; // 重置缩略图状态
                this.showCTValue = false; // 重置CT值显示状态
                this._brightness = 0; // 亮度调整值（-1.0 ~ 1.0）
                this._contrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
                this.dicomType=DicomType.singleDicom
                this.drawState=drawButton.close;
              });

              Button({ type: ButtonType.Normal }){
                Text('打开图像序列').fontSize(14).fontColor(0xffffff)
              }
              .width('34%')
              .height('100%')
              .borderRadius(5)
              .fontSize(12)
              .backgroundColor(0x4E46B4)
              .margin({ bottom: 15 })
              .onClick(async () => {
                if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
                this.dicomKey++; // 新增
                this.showLoginPage = false;



                let  currentPath: string ="";
                try {
                  let   deviceType = deviceInfo.deviceType
                  let  selectedPath:string|null
                  if(deviceType!="phone"){
                    currentPath=environment.getUserDownloadDir();
                    selectedPath= await openSeriesDicomFile(this.dicomSeriesResult,getContext(this),currentPath,this.pixelMapsParams)
                    await this.curPixelMap()
                    await this.histogram()
                  }
                  else{
                    selectedPath= await openSeriesDicomFileWithPhone(this.dicomSeriesResult,getContext(this),currentPath,this.pixelMapsParams)
                    await this.curPixelMap()
                    await this.histogram()
                  }
                  this.currentSeriesPath = currentPath; // 设置当前序列路径
                  console.log('DICOM序列加载完成，结果:', JSON.stringify(this.dicomSeriesResult));

                  // 检查加载结果
                  if (this.dicomSeriesResult.series && this.dicomSeriesResult.series.length > 0) {
                    this.rotation = 0;
                    this.scaleX = false;
                    this.scaleY = false;
                    this.dicomType = DicomType.seriesDicom;
                    this.currentIndex = 0; // 重置为第一个切片
                    this.thumbnailState = StateButton.close; // 重置缩略图状态
                    this.showCTValue = false; // 重置CT值显示状态
                    this.seriesBrightness = 0; // 亮度调整值（-1.0 ~ 1.0）
                    this.seriesContrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
                    this.seriesRotation = 0;
                    this.revisePixelMapsParams.imagePixelMap = []; // 清空序列修改队列
                    this.drawState=drawButton.close;
                    // 更新当前序列路径为实际选择的路径
                    if (selectedPath) {
                      this.currentSeriesPath = selectedPath;
                      console.log('更新当前序列路径:', this.currentSeriesPath);
                    }


                    // 初始化第一张图像的NAPI原始像素数据
                    console.info('[调试] 序列加载完成，初始化第一张图像的NAPI原始像素数据');
                    this.pixelData = await myLoadPixelDataByNapi(this.dicomSeriesResult, this.currentIndex);
                    console.info('[调试] 第一张图像NAPI原始像素数据初始化完成');

                    promptAction.showToast({
                      message: `成功加载${this.dicomSeriesResult.series.length}个DICOM文件`,
                      duration: 2000
                    });
                    this.pixelMaps = this.dicomSeriesResult.series.map(item => item.pixelMap);
                  } else {
                    promptAction.showToast({
                      message: 'DICOM序列加载失败，未找到有效文件',
                      duration: 2000
                    });
                  }
                  // ObjectUtil.Assign(this.orginpixelMapsParams.imagePixelMap,this.pixelMapsParams.imagePixelMap)
                } catch (error) {
                  console.error('加载DICOM序列失败:', error);
                  promptAction.showToast({
                    message: '加载DICOM序列失败',
                    duration: 2000
                  });
                }

              });

            }
            .width('100%')
            .height(40)
            .backgroundColor(Color.Transparent)
            .justifyContent(FlexAlign.Center)

            Button('网络选择序列', { type: ButtonType.Normal })
              .width('70%')
              .height(40)
              .borderRadius(8)
              .backgroundColor(0x4E46B4)
              .fontSize(14)
              .margin({ bottom: 2 })
              .onClick(async () => {
                if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;

                // 检查是否有序列数据
                if (this.dicomType !== DicomType.seriesDicom || this.dicomSeriesResult.series.length === 0) {
                  promptAction.showToast({
                    message: '请先打开DICOM图像序列',
                    duration: 2000
                  });
                  return;
                }

                // 进入MPR模式，默认显示轴状面
                this.currentIndex = 0; // 重置为第一个切片
                this.generateMPR(0);

                promptAction.showToast({
                  message: '已进入MPR模式，请使用工具栏中的MPR按钮',
                  duration: 3000
                });
              });

            // Text('© 2021-2025 郑州大学医学影像与人工智能科研团队 版权所有')
            //   .fontSize(12)
            //   .fontColor(0xFFFFFF)
            //   .textAlign(TextAlign.Center)
            //   .width('100%')
            //   .position({ x: 0, y:'40%' })
          }
          .alignItems(HorizontalAlign.Center)

        }

      }

    }
    .alignItems(HorizontalAlign.Center)
    //.padding(20)
    .width('100%')
    .height('100%')
    .zIndex(2)
    .backgroundColor(Color.Black)
    .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
  }


  @Builder
  WindowMenu(){
    Menu(){
      MenuItem({content: '窗宽调整'})
        .onClick(async() => { // 选择新的页签时，修改被选中的页签索引

          if(this.drawState){
            AlertDialog.show(
              {
                title: '退出图片勾画？',
                message: '退出图片勾画后，之前的墨迹将无法撤回',
                autoCancel: true,
                alignment: DialogAlignment.Bottom,
                gridCount: 4,
                offset: { dx: 0, dy: -20 },
                primaryButton: {
                  value: '确认',
                  action: () => {
                    this.drawState=drawButton.close
                  }
                },
                secondaryButton: {
                  value: '取消',
                  action: () => {

                  }
                },
                cancel: () => {
                  console.info('Closed callbacks')
                }
              }

            )
          }
          else
          {

            if (this.dicomType === DicomType.singleDicom) {
              if(this.isAdjustingWindowWidth)
                if (await this.checkAdjustingMode()) {
                  return;
                }
              // 保存原始像素数据
              await WindowLevelUtils.saveOriginalPixels(this.pixelMapParams);
              this.isAdjusting = true;
              this.isAdjustingWindowWidth = true;
              this.isAdjustingWindowLevel = false;
              this.refreshImage();
            } else if (this.dicomType === DicomType.seriesDicom) {
              // 序列图像调整逻辑
              if(this.isSeriesAdjustingWindowWidth)
                if (await this.checkSeriesAdjustingMode()) {
                  return;
                }
              this.seriesBrightness = 0; // 亮度调整值（-1.0 ~ 1.0）
              this.seriesContrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
              await this.saveCurrentSliceOriginalPixels(); // 保存当前切片原始数据
              this.isSeriesAdjustingWindow = true;
              this.isSeriesAdjustingWindowWidth = true;
              this.isSeriesAdjustingWindowLevel = false;
              this.refreshSeriesImage(); // 初始化刷新
            }


          }
        })
      MenuItem({content: '窗位调整'})
        .onClick(async() => { // 选择新的页签时，修改被选中的页签索引

          if(this.drawState){
            AlertDialog.show(
              {
                title: '退出图片勾画？',
                message: '退出图片勾画后，之前的墨迹将无法撤回',
                autoCancel: true,
                alignment: DialogAlignment.Bottom,
                gridCount: 4,
                offset: { dx: 0, dy: -20 },
                primaryButton: {
                  value: '确认',
                  action: () => {
                    this.drawState=drawButton.close
                  }
                },
                secondaryButton: {
                  value: '取消',
                  action: () => {

                  }
                },
                cancel: () => {
                  console.info('Closed callbacks')
                }
              }

            )
          }
          else
          {

            if (this.dicomType === DicomType.singleDicom) {
              if(this.isAdjustingWindowLevel)
                if (await this.checkAdjustingMode()) {
                  return;
                }
              // 保存原始像素数据
              await WindowLevelUtils.saveOriginalPixels(this.pixelMapParams);
              this.isAdjusting = true;
              this.isAdjustingWindowLevel = true;
              this.isAdjustingWindowWidth = false;
              this.refreshImage();
            } else if (this.dicomType === DicomType.seriesDicom) {
              if(this.isSeriesAdjustingWindowLevel)
                if (await this.checkSeriesAdjustingMode()) {
                  return;
                }
              this.seriesBrightness = 0; // 亮度调整值（-1.0 ~ 1.0）
              this.seriesContrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
              await this.saveCurrentSliceOriginalPixels();
              this.isSeriesAdjustingWindow = true;
              this.isSeriesAdjustingWindowLevel = true;
              this.isSeriesAdjustingWindowWidth = false;
              this.refreshSeriesImage();
            }
          }
        })
    }
  }

  @Builder
  MPRMenu() {
    if (this.dicomType == DicomType.seriesDicom && this.dicomSeriesResult.series.length > 0){
      Menu() {
        MenuItem({ content: '轴状面' })
          .onClick(() => this.generateMPR(0))
        MenuItem({ content: '冠状面' })
          .onClick(() => {
            // 重置切片索引为0（触发首次重建时的中间位置计算）
            this.currentViewSliceIndex = 0;
            this.generateMPR(1); // 只传入视图类型
          })
        MenuItem({ content: '矢状面' })
          .onClick(() => {
            // 重置切片索引为0（触发首次重建时的中间位置计算）
            this.currentViewSliceIndex = 0;
            this.generateMPR(2); // 只传入视图类型
          })
        MenuItem({ content: '退出' })
          .onClick(() => this.exitMPRMode())
      }
    }else{

      //this.handlePopup2 = !this.handlePopup2;
    }

  }


  @Builder
  MarkMenu(){
    Menu(){
      MenuItem({content: '选择工具'}).enabled(false) // 禁用点击（作为标题）
      MenuItem({content: '直线'})
        .onClick(() => {
          this.actionCode = 2 // 修改状态变量
          this.drawState=drawButton.on
          this.thumbnailState=StateButton.close; // 打开绘图工具时关闭缩略图
          this.showCTValue = false; // 打开绘图工具时关闭CT值显示
        })
      MenuItem({content: '矩形'})
        .onClick(() => {
          this.actionCode = 3 // 修改状态变量
          this.drawState=drawButton.on
          this.thumbnailState=StateButton.close; // 打开绘图工具时关闭缩略图
          this.showCTValue = false; // 打开绘图工具时关闭CT值显示
        })
      MenuItem({content: '椭圆'})
        .onClick(() => {
          this.actionCode = 4 // 修改状态变量
          this.drawState=drawButton.on
          this.thumbnailState=StateButton.close; // 打开绘图工具时关闭缩略图
          this.showCTValue = false; // 打开绘图工具时关闭CT值显示
        })
      MenuItem({content: '多边形'})
        .onClick(() => {
          this.actionCode = 5 // 修改状态变量
          this.drawState=drawButton.on
          this.thumbnailState=StateButton.close; // 打开绘图工具时关闭缩略图
          this.showCTValue = false; // 打开绘图工具时关闭CT值显示
        })
      MenuItem({content: '保存并返回'})
        .onClick(() => {
          this.drawState=drawButton.close
          //填充当前勾画图片
          if(this.curSeriesPixelMapParams.imagePixelMap!=undefined)
            this.dicomSeriesResult.series[this.currentIndex].pixelMap=this.curSeriesPixelMapParams.imagePixelMap
          if(this.curSeriesPixelMapParams.imagePixelMap!=undefined)
          this.revisePixelMapsParams.imagePixelMap.push(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
        })
    }
  }
  @Builder
  FuncMenu(){
    Menu(){
      //MenuItem({content: '图像处理'})
      MenuItem({content: '旋转'})
        .onClick(() => {
          // 根据当前DICOM类型选择旋转目标
          if (this.dicomType === DicomType.seriesDicom) {
            // 序列图像：旋转序列图像
            this.seriesRotation = (this.seriesRotation + 90) % 360;
          } else {
            // 单张图像：旋转单张图像
            this.rotation = (this.rotation + 90) % 360;
          }
          this.showMenu = false;
        })
      MenuItem({content: '水平镜像'})
        .onClick(
          ()=>{
            // 点击切换镜像状态
            if(this.drawState){
              AlertDialog.show(
                {
                  title: '退出图片勾画？',
                  message: '退出图片勾画后，之前的墨迹将无法撤回',
                  autoCancel: true,
                  alignment: DialogAlignment.Bottom,
                  gridCount: 4,
                  offset: { dx: 0, dy: -20 },
                  primaryButton: {
                    value: '确认',
                    action: () => {
                      console.info('Callback when the first button is clicked')

                      this.scaleX = !this.scaleX; // 水平镜像
                      this.drawState=drawButton.close

                    }
                  },
                  secondaryButton: {
                    value: '取消',
                    action: () => {
                      console.info('Callback when the second button is clicked')
                    }
                  },
                  cancel: () => {
                    console.info('Closed callbacks')
                  }
                }

              )
            }
            else {
              this.scaleX = !this.scaleX; // 水平镜像
            }
            this.showMenu=false;
          }
        )
      MenuItem({content: '垂直镜像'})
        .onClick(
          ()=>{
            // 点击切换镜像状态
            if(this.drawState){
              AlertDialog.show(
                {
                  title: '退出图片勾画？',
                  message: '退出图片勾画后，之前的墨迹将无法撤回',
                  autoCancel: true,
                  alignment: DialogAlignment.Bottom,
                  gridCount: 4,
                  offset: { dx: 0, dy: -20 },
                  primaryButton: {
                    value: '确认',
                    action: () => {
                      console.info('Callback when the first button is clicked')

                      this.scaleY = !this.scaleY;  // 垂直镜像（可单独控制）
                      this.drawState=drawButton.close

                    }
                  },
                  secondaryButton: {
                    value: '取消',
                    action: () => {
                      console.info('Callback when the second button is clicked')
                    }
                  },
                  cancel: () => {
                    console.info('Closed callbacks')
                  }
                }

              )
            }
            else {
              this.scaleY = !this.scaleY;  // 垂直镜像（可单独控制）
            }
            this.showMenu=false;
          }
        )
      MenuItem({content: '反色'})
        .onClick(async () => {
          await this.applyInvert();
          await this.curPixelMap();
          this.showMenu=false;
        })
      MenuItem({content: '保存序列处理队列'})
        .onClick(async() => {
          if (this.dicomType === DicomType.seriesDicom) {
            // 调用旋转镜像处理函数获取处理后的PixelMap
            const savePixelMap = await getRotatedPixelMap(
              this.dicomSeriesResult.series[this.currentIndex].pixelMap,
              this.seriesRotation,
              this.scaleX,
              this.scaleY
            );

            // 将处理后的PixelMap入栈（保留原始数据）
            if (savePixelMap) {
              this.revisePixelMapsParams.imagePixelMap.push(savePixelMap);
              prompt("已保存该修改")
            } else {
              // 处理失败时降级使用原图
              console.error("处理失败，使用原始图像");
              this.revisePixelMapsParams.imagePixelMap.push(
                this.dicomSeriesResult.series[this.currentIndex].pixelMap
              );
            }
          }
        })
    }
  }
  @Builder
  ToolMenu(){
    Menu(){
      MenuItem({content: '本地打开单张图像'})
        .onClick(async ()=>{

        })
      MenuItem({content: '本地打开图像序列'})
      MenuItem({content: 'MPR显示'})
    }
  }






}

@Extend(Button) function tabTitleStyle(color: ResourceColor) {
  .fontSize(8)
  .fontWeight(FontWeight.Medium)
  .fontColor(Color.Black) //Color.Black
  .margin({ left: 2})

  .labelStyle({ overflow: TextOverflow.Clip,
    maxLines: 5,
    //TextHeightAdaptivePolicy:MAX_LINES_FIRST
  })
}
//保存 不想抽成子组件了
@Preview
@CustomDialog
struct SaveDialog{
  @State isOn1:boolean=false;
  @State isOn2:boolean=false;
  @State isOn3:boolean=false;
  @State isOn4:boolean=false;
  @State isOn5:boolean=false;
  @State isSaved:boolean=false;
  @State progressValue:number=0;
  @ObjectLink pixelMapParams: Params ;
  @ObjectLink pixelMapsParams: PixelMapsParams ;
  @ObjectLink pixelMapsArrays: PixelMapsArrays ;
  @ObjectLink pixelMapReviseParams: Params;

  @Prop dicomType:DicomType
  @Link roiSaveState:ROISaveState
  @Prop rotation:number
  @Prop scaleX:boolean
  @Prop scaleY:boolean
  // SaveDialog({
  //       pixelMapParams:this.pixelMapParams,
  //       pixelMapsParams:this.pixelMapsParams,
  //       dicomType:this.dicomType
  //     }),
  //controller:CustomDialogController
  controller:CustomDialogController = new CustomDialogController({
    builder:SaveDialog({
      pixelMapParams:this.pixelMapParams,                             //单张原图
      pixelMapsParams:this.pixelMapsParams,                           //序列原图
      dicomType:this.dicomType,
      pixelMapReviseParams:this.pixelMapReviseParams,                 //图像处理单张
      pixelMapsArrays:this.pixelMapsArrays,                           //图像处理序列
      roiSaveState:this.roiSaveState
    })
  })
  build() {
    Column(){
      Column({space:10}) {
        Image($r('app.media.Last_Save'))
          .width(140)
          .height(140)
          .margin({ top: 20 })

        Text('保存图像')
          .textAlign(TextAlign.Center)
          .fontSize(28)
          .fontColor('#FFFFFF')
          .fontWeight(FontWeight.Bold)
          .margin({ bottom: 20 })

      }.width('80%')
      .alignItems(HorizontalAlign.Center)


      Column(){

        Row({space:12}){
          Toggle({type:ToggleType.Checkbox,isOn:this.isOn1})
            .onChange((isOn)=>{
              this.isOn1=isOn
              this.isOn2=false
            })
          Text('保存单张图像')
            .fontSize(18)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center)
        .alignItems(VerticalAlign.Center).margin({top:8,bottom:5})

        Row({space:12}){
          Toggle({type:ToggleType.Checkbox,isOn:this.isOn2})
            .onChange((isOn)=>{
              this.isOn2=isOn
              this.isOn1=false
            })
          Text('保存序列图像').fontSize(18)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center).margin({top:5,bottom:5})

        Divider().color(Color.Gray)

        Row({space:12}){
          Toggle({type:ToggleType.Checkbox,isOn:this.isOn3})
            .onChange((isOn)=>{
              this.isOn3=isOn
              this.isOn4=false
            })
          Text('JPG格式保存').fontSize(18)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center).margin({top:5,bottom:5})

        Row({space:12}){
          Toggle({type:ToggleType.Checkbox,isOn:this.isOn4})
            .onChange((isOn)=>{
              this.isOn4=isOn
              this.isOn3=false
            })
          Text('PNG格式保存').fontSize(18)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center).margin({top:5,bottom:5})

        Divider().color(Color.Gray)

        Row({space:12}){
          Toggle({type:ToggleType.Checkbox,isOn:this.isOn5})
            .onChange((isOn)=>{
              this.isOn5=isOn
            })
          Text('应用图像处理').fontSize(18)
            .fontColor('#FFFFFF')
            .textAlign(TextAlign.Center)
        }.justifyContent(FlexAlign.Center).alignItems(VerticalAlign.Center).margin({top:5,bottom:8})

      }.justifyContent(FlexAlign.Center)
      .width('75%')
      .margin({bottom:40})
      .border({width:2,color:Color.Gray,radius:'5%'})

      .alignItems(HorizontalAlign.Center)
      .margin({})
      if(this.isSaved){
        Progress({
          value: this.progressValue,                   // 设置当前进度
          total: 100,                  // 设置进度总量
          type: ProgressType.Linear    // 设置进度条的样式为条形样式
        })  .size({width: '100%', height: 20})
      }

      Row({space:30}){
        SaveButton({ text: SaveDescription.SAVE })
          .onClick(async ()=>{
            if(this.isOn1||this.isOn2 || this.isOn5){
              if(this.isOn1&&this.dicomType!=DicomType.singleDicom){
                prompt("没有打开单张dicom图像")
                return
              }
              if(this.isOn2&&this.dicomType!=DicomType.seriesDicom){
                prompt("没有打开序列dicom图像")
                return
              }
            }else{
              prompt("未选择保存数据来源")
              return
            }
            if(!(this.isOn3||this.isOn4)){
              prompt("没有选择保存文件的格式")
              return
            }
            if(this.isOn1){
              try {
                let path=""
                if(this.isOn3){
                  path= getContext(this).filesDir + '/image2.jpg';
                  await pixelMap2FileJpeg(this.pixelMapParams.imagePixelMap, path);
                }else {
                  path= getContext(this).filesDir + '/image1.png';
                  await pixelMap2FilePng(this.pixelMapParams.imagePixelMap, path);
                }
                let context = getContext();
                let phAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
                let assetChangeRequest: photoAccessHelper.MediaAssetChangeRequest =
                  photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, path);
                await phAccessHelper.applyChanges(assetChangeRequest);
              } catch (err) {
                prompt("保存失败")
                return
              }
              prompt("已保存至图库")
            }
            if(this.isOn2){
              let pixelMaps= this.pixelMapsParams.imagePixelMap
              if(pixelMaps==undefined){
                prompt("没有打开序列文件")
                return
              }
              this.isSaved=true
              let duration=100/pixelMaps.length;
              for (let _pixelMap of pixelMaps) {
                let path= '';
                try {
                  if(this.isOn3){
                    path= getContext(this).filesDir + '/image.jpg';
                    await pixelMap2FileJpeg(_pixelMap, path);
                  }else {
                    path= getContext(this).filesDir + '/image.png';
                    await pixelMap2FilePng(_pixelMap, path);
                  }
                  let context = getContext();
                  let phAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
                  let assetChangeRequest: photoAccessHelper.MediaAssetChangeRequest =
                    photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, path);
                  await phAccessHelper.applyChanges(assetChangeRequest);
                } catch (err) {
                  promptAction.showToast({
                    message: "保存失败",
                    duration: 2000
                  });
                  return
                }
                this.progressValue+=duration
              }
              this.isSaved=false
              prompt("已保存至图库")
            }

            if(this.isOn5){
              if(this.dicomType==DicomType.seriesDicom){
                let pixelMaps= this.pixelMapsArrays.imagePixelMap
                if(pixelMaps==undefined){
                  prompt("没有打开序列文件")
                  return
                }
                this.isSaved=true
                let duration=100/pixelMaps.length;
                for (let _pixelMap of pixelMaps) {
                  let path= '';
                  try {
                    if(this.isOn3){
                      path= getContext(this).filesDir + '/'+generateRandomString(4)+'.jpg';
                      await pixelMap2FileJpeg(_pixelMap, path);
                    }else {
                      path= getContext(this).filesDir + '/'+generateRandomString(4)+'.png';
                      await pixelMap2FilePng(_pixelMap, path);
                    }
                    let context = getContext();
                    let phAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
                    let assetChangeRequest: photoAccessHelper.MediaAssetChangeRequest =
                      photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, path);
                    await phAccessHelper.applyChanges(assetChangeRequest);
                  } catch (err) {
                    promptAction.showToast({
                      message: "保存失败",
                      duration: 2000
                    });
                    return
                  }
                  this.progressValue+=duration
                }
                this.isSaved=false
                prompt(`已保存至图库,一共${pixelMaps.length}处理的图片`)
                return;
              }


              // if(this.roiSaveState==ROISaveState.close){
              //   prompt("请先点击勾画的保存按钮")
              //   return
              // }
              try {
                let path=""
                if(this.isOn3){
                  path= getContext(this).filesDir + '/'+generateRandomString(4)+'.jpg';
                  //await pixelMap2FileJpeg(this.pixelMapReviseParams.imagePixelMap, path);
                  const toSave = await getRotatedPixelMap(this.pixelMapReviseParams.imagePixelMap, this.rotation,this.scaleX,this.scaleY);
                  await pixelMap2FileJpeg(toSave, path);
                }else {
                  path= getContext(this).filesDir + '/'+generateRandomString(4)+'.png';
                  //await pixelMap2FilePng(this.pixelMapReviseParams.imagePixelMap, path);
                  const toSave = await getRotatedPixelMap(this.pixelMapReviseParams.imagePixelMap, this.rotation,this.scaleX,this.scaleY);
                  await pixelMap2FilePng(toSave, path);
                }
                let context = getContext();
                let phAccessHelper = photoAccessHelper.getPhotoAccessHelper(context);
                let assetChangeRequest: photoAccessHelper.MediaAssetChangeRequest =
                  photoAccessHelper.MediaAssetChangeRequest.createImageAssetRequest(context, path);
                await phAccessHelper.applyChanges(assetChangeRequest);
              } catch (err) {
                prompt("保存失败")
                return
              }
              prompt("已保存至图库")
            }

            prompt("已保存到图库")
            this.controller.close()

          })

        Button('取消')

          .onClick(async ()=>{
            this.controller.close()
          })
      }

    }
    .width('100%')
    .height('70%')
    // .position({x:'0%',y:'15%'})
    .padding(10)
    .backgroundColor('#252525')
  }

}
