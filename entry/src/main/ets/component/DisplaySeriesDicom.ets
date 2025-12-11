import { StateButton } from "../enum/StateButton";
import { DicomSeriesItem, DicomSeriesResult, DicomTag } from "../model/DicomResult";
import { Params, PatientInfo } from "../model/PatientInfo";
import { progressHistogramPixelMap } from "../service/OpenDicom";
import { px2vp } from "../util/px2vp";
import display from '@ohos.display';
import { getPixelValue, getRescaleParameters, calculateCTValue } from '../util/CTValueCalculator';
import testNapi, { DicomResult, PixelData } from 'libentry.so';
import { promptAction } from '@kit.ArkUI';
import { image } from "@kit.ImageKit";

interface TouchPoint {
  globalX: number;
  globalY: number;
}

// ====== RescaleParameters类型声明 ======
interface RescaleParameters {
  slope: number;
  intercept: number;
}


@Component
export struct DisplaySeriesDicom {

  // ===== 手势交互相关状态 =====
  // 当前图片的平移X坐标
  @State translateX: number = 0
  // 当前图片的平移Y坐标
  @State translateY: number = 0
  // 当前图片的缩放比例
  @State scaleValue: number = 1.0
  // 当前图片的旋转角度（单位：度）
  @State rotation: number = 0
  // 当前激活的手势类型（'pan'/'pinch'/'rotate'）
  @State activeGesture: string = ''
  // 标记当前手势是否发生了移动
  @State isTouchMoved: boolean = false
  // 记录手势开始的时间戳
  private touchStartTime: number = 0
  // 记录手势开始的X坐标
  private touchStartX: number = 0
  // 记录手势开始的Y坐标
  private touchStartY: number = 0
  // 最小缩放比例
  private readonly MIN_SCALE: number = 0.5
  // 最大缩放比例
  private readonly MAX_SCALE: number = 3.0
  // 平移手势的最小移动阈值，防止误触
  private readonly MOVE_THRESHOLD: number = 15
  // 点击与拖动的时间阈值（毫秒），区分点击和拖动
  private readonly CLICK_THRESHOLD: number = 300
  
  @Prop dicomSeriesResult: DicomSeriesResult;
  @Prop currentIndex: number ;
  @Prop histogramState :StateButton;
  @State histogram: Params = new Params();

  //保存滚动进度
  @Link xOffset:number;
  @Link yOffset:number;
  scroller: Scroller = new Scroller();
  
  // ====== 新增：CT值显示相关状态 ======
  @State ctValue: number = 0;
  @State pixelX: number = 0;
  @State pixelY: number = 0;
  @State showCT: boolean = false;
  @State clickMsg: string = '';
  
  // ====== 新增：完整像素数组缓存 ======
  @State pixelData: PixelData | null = null;

  private getPixelValueFromPixelData(x: number, y: number): number {
    if (!this.pixelData || !this.pixelData.pixels) {
      console.info('[调试] 未加载像素数据，无法获取像素值');
      return 0;
    }
    const width: number = this.pixelData.width;
    const height: number = this.pixelData.height;
    const index = y * width + x;
    if (x < 0 || x >= width || y < 0 || y >= height || index < 0 || index >= this.pixelData.pixels.length) {
      console.info(`[调试] 像素坐标越界: (${x},${y})`);
      return 0;
    }
    const rawPixelValue = this.pixelData.pixels[index];
    console.info(`[调试] 像素坐标转换: 屏幕坐标(${x},${y}) -> 像素坐标(${x},${y}) -> 数组索引${index}`);
    console.info(`[调试] 原始像素值: ${rawPixelValue}, 数据类型: ${typeof rawPixelValue}`);
    console.info(`[调试] 像素值是否在正常范围: ${rawPixelValue >= 0 && rawPixelValue <= 65535 ? '是' : '否'}`);
    return rawPixelValue;
  }

  // ====== 新增：从PixelMap获取像素值的方法（备用方案） ======
  private async getPixelValueFromPixelMap(pixelMap: image.PixelMap, x: number, y: number): Promise<number> {
    if (!pixelMap) {
      return 0;
    }
    try {
      const imageInfo: image.ImageInfo = await pixelMap.getImageInfo();
      if (!imageInfo) {
        return 0;
      }
      if (x < 0 || x >= imageInfo.size.width || y < 0 || y >= imageInfo.size.height) {
        return 0;
      }
      const pixelBytesNumber: number = pixelMap.getPixelBytesNumber();
      const buffer = new ArrayBuffer(pixelBytesNumber);
      await pixelMap.readPixelsToBuffer(buffer);
      const bytesPerRow: number = pixelMap.getBytesNumberPerRow();
      const bytesPerPixel = bytesPerRow / imageInfo.size.width;
      const pixelOffset = Math.floor(y) * bytesPerRow + Math.floor(x) * bytesPerPixel;
      const dataView = new DataView(buffer);
      return dataView.getUint16(pixelOffset, true);
    } catch (error) {
      console.error('获取像素值失败:', error);
      return 0;
    }
  }

  // ====== 新增：NAPI像素数组加载 ======
  async loadPixelDataByNapi(): Promise<void> {
    console.info('[调试] loadPixelDataByNapi开始执行');
    try {
      if (!this.dicomSeriesResult?.series || this.currentIndex < 0 || this.currentIndex >= this.dicomSeriesResult.series.length) {
        console.info('[调试] 序列数据无效或索引超出范围');
        return;
      }
      
      const currentItem = this.dicomSeriesResult.series[this.currentIndex];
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
        console.info('[调试] 无法获取有效路径，fileName和instanceId都为空');
        console.info('[调试] currentItem.fileName:', currentItem.fileName);
        console.info('[调试] currentItem.tags?.instanceId:', currentItem.tags?.instanceId);
      }
      
      console.info('[调试] NAPI像素数组加载path:', path);
      if (!path) {
        console.info('[调试] NAPI像素数组获取失败，未找到DICOM路径');
        return;
      }
      
      const pixelDataResult: PixelData = await testNapi.get_pixel_values(path);
      if (pixelDataResult && pixelDataResult.width && pixelDataResult.height && pixelDataResult.pixels) {
        this.pixelData = pixelDataResult;
        console.info('[调试] NAPI像素数组获取成功');
        console.info(`[调试] 图像尺寸: ${pixelDataResult.width} x ${pixelDataResult.height}`);
        console.info(`[调试] 像素数组长度: ${pixelDataResult.pixels.length}`);
        console.info(`[调试] 像素数组前10个值: [${pixelDataResult.pixels.slice(0, 10).join(', ')}]`);
        console.info(`[调试] 像素数组后10个值: [${pixelDataResult.pixels.slice(-10).join(', ')}]`);
        console.info(`[调试] 像素值范围: 最小=${Math.min(...pixelDataResult.pixels)}, 最大=${Math.max(...pixelDataResult.pixels)}`);
        console.info(`[调试] 像素值类型: ${typeof pixelDataResult.pixels[0]}`);
      } else {
        console.info('[调试] NAPI像素数组获取失败，返回数据无效', JSON.stringify(pixelDataResult));
      }
    } catch (e) {
      console.info('[调试] NAPI像素数组获取异常', JSON.stringify(e));
    }
  }

  // 生命周期方法
  async aboutToAppear() {
    console.info('[DisplaySeriesDicom] 组件初始化');
    console.info('[DisplaySeriesDicom] dicomSeriesResult:', this.dicomSeriesResult);
    console.info('[DisplaySeriesDicom] currentIndex:', this.currentIndex);
    // 新增：加载像素数据
    console.info('[调试] aboutToAppear中调用loadPixelDataByNapi');
    await this.loadPixelDataByNapi();
    console.info('[调试] aboutToAppear中loadPixelDataByNapi调用完成');
  }

  aboutToUpdate() {
    console.info('[DisplaySeriesDicom] 组件更新');
    console.info('[DisplaySeriesDicom] dicomSeriesResult更新:', this.dicomSeriesResult);
    console.info('[DisplaySeriesDicom] currentIndex更新:', this.currentIndex);
    // 注意：不要在每次更新时都加载像素数据，只在索引变化时加载
  }

  ProgressHistogram(){
    if(this.histogramState==StateButton.histogram)
      this.histogram.imagePixelMap= progressHistogramPixelMap(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
  }
  
  // 新增：监听索引变化，重新加载像素数据
  private async onIndexChanged() {
    console.info('[调试] 索引变化，重新加载像素数据，新索引:', this.currentIndex);
    this.showCT = false; // 重置CT值显示
    console.info('[调试] onIndexChanged中调用loadPixelDataByNapi');
    await this.loadPixelDataByNapi();
    console.info('[调试] onIndexChanged中loadPixelDataByNapi调用完成');
  }
  
  build() {
    // 用Stack包裹主内容和CT值浮窗
    Stack() {
      // 主内容区
      Column() {
        if (this.dicomSeriesResult?.series?.length > 0) {
          // 主显示区域：显示当前选中的DICOM图像
          Column() {
            // 患者信息显示
            Column() {
              Text("病人姓名：" + (this.dicomSeriesResult.series[this.currentIndex]?.tags?.patientName || '未知'))
                .margin({ bottom: 3 })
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
            .width('100%')
            //.alignItems(HorizontalAlign.Start)
            .margin({ bottom: 10,left:30 })


            // 直方图显示（如果启用）
            if (this.histogramState == StateButton.histogram) {
              Row() {
                Image(this.histogram.imagePixelMap)
                  .margin({ top: 10, left: 10 })
                  .width('80%')
                  .height('20%')
                  .border({ width: 1 })
                  .objectFit(ImageFit.Contain)
              }
              .justifyContent(FlexAlign.Start)
              .align(Alignment.Start)
              .margin({ bottom: 10 })
            }

            // ====== 新增：CT值显示区域 ======
            if (this.showCT) {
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

            // 主DICOM图像显示
            // 调试信息
            Text(`当前索引: ${this.currentIndex}, 总数量: ${this.dicomSeriesResult.series.length}`)
              .fontSize(14)
              .fontColor(Color.Yellow)
              .margin({ bottom: 10 })
            
            // 更详细的调试信息
            Text(`pixelMap存在: ${!!this.dicomSeriesResult.series[this.currentIndex]?.pixelMap}`)
              .fontSize(12)
              .fontColor(Color.Orange)
              .margin({ bottom: 5 })
            
            Text(`pixelMap类型: ${typeof this.dicomSeriesResult.series[this.currentIndex]?.pixelMap}`)
              .fontSize(12)
              .fontColor(Color.Orange)
              .margin({ bottom: 5 })
            
            // 变换状态调试信息
            Text(`变换状态: translateX=${this.translateX}, translateY=${this.translateY}, scale=${this.scaleValue}, rotation=${this.rotation}`)
              .fontSize(12)
              .fontColor(Color.Red)
              .margin({ bottom: 5 })

            if (this.dicomSeriesResult.series[this.currentIndex]?.pixelMap) {
              // 临时测试：先不应用任何变换，验证图像是否能显示
              Image(this.dicomSeriesResult.series[this.currentIndex].pixelMap)
                .width('90%')
                .aspectRatio(1)
                .interpolation(ImageInterpolation.High)
                .margin({ top: 10 })
                 //临时注释掉变换，测试基本显示
                .translate({ x: this.translateX, y: this.translateY })
                .scale({ x: this.scaleValue, y: this.scaleValue })
                .rotate({ angle: this.rotation })
              
              // 添加一个测试文本，验证组件渲染是否正常
              Text('图像应该显示在这里')
                .fontSize(16)
                .fontColor(Color.Green)
                .margin({ top: 10 })
              
              // 绑定手势组，支持平移、缩放、旋转并行
                .gesture(
                  GestureGroup(GestureMode.Parallel,
                    // 单指平移手势
                    PanGesture({ fingers: 1 })
                      // 手势开始，记录起始点和时间
                      .onActionStart((event: GestureEvent) => {
                        // 如果有其他手势激活，或当前触点数大于1，则不激活平移
                        if (this.activeGesture !== '' || (event.fingerList && event.fingerList.length > 1)) return;

                        this.touchStartTime = new Date().getTime();
                        if (event.fingerList && event.fingerList.length > 0) {
                          this.touchStartX = event.fingerList[0].globalX;
                          this.touchStartY = event.fingerList[0].globalY;
                        }
                        this.activeGesture = 'pan';
                        this.isTouchMoved = false;
                      })
                      // 手势移动，计算增量并更新平移状态
                      .onActionUpdate((event: GestureEvent) => {
                        if (this.activeGesture !== 'pan') return;
                        if (event.fingerList && event.fingerList.length > 0) {
                          const currentX = event.fingerList[0].globalX;
                          const currentY = event.fingerList[0].globalY;
                          const deltaX = currentX - this.touchStartX;
                          const deltaY = currentY - this.touchStartY;
                          // 只有移动距离超过阈值才认为是有效平移
                          if (Math.abs(deltaX) > this.MOVE_THRESHOLD || Math.abs(deltaY) > this.MOVE_THRESHOLD) {
                            this.isTouchMoved = true;
                            this.translateX += deltaX;
                            this.translateY += deltaY;
                            this.touchStartX = currentX;
                            this.touchStartY = currentY;
                          }
                        }
                      })
                      // 手势结束，判断是否为点击还是拖动，重置状态
                      .onActionEnd(async (event: GestureEvent) => {
                        console.info('[调试] PanGesture onActionEnd 触发');
                        if (this.activeGesture !== 'pan') {
                          console.info('[调试] 当前activeGesture不是pan，返回');
                          return;
                        }
                        const touchDuration = new Date().getTime() - this.touchStartTime;
                        console.info(`[调试] touchDuration=${touchDuration}, isTouchMoved=${this.isTouchMoved}`);
                        // 如果是短时间且未移动，视为点击，不处理平移
                        if (touchDuration < this.CLICK_THRESHOLD && !this.isTouchMoved) {
                          console.info('[调试] 判定为单击');
                          if (event.fingerList && event.fingerList.length > 0) {
                            const touch: TouchPoint = event.fingerList[0] as TouchPoint;
                            console.info(`[调试] fingerList[0] globalX=${touch.globalX}, globalY=${touch.globalY}`);
                            const dis = display.getDefaultDisplaySync();
                            const screenWidth = px2vp(dis.width);
                            const imageWidth = screenWidth * 0.9;
                            const imageHeight = imageWidth;
                            const imageOffsetX = (screenWidth - imageWidth) / 2;
                            const imageOffsetY = 10; // 与margin.top一致
                            const imgX = touch.globalX - imageOffsetX;
                            const imgY = touch.globalY - imageOffsetY;
                            console.info(`[调试] imgX=${imgX}, imgY=${imgY}, imageWidth=${imageWidth}, imageHeight=${imageHeight}`);
                            if (imgX < 0 || imgY < 0 || imgX >= imageWidth || imgY >= imageHeight) {
                              console.info('[调试] 点击超出图像区域');
                              return;
                            }
                            
                            // ====== 新增：CT值计算逻辑 ======
                            try {
                              const currentItem = this.dicomSeriesResult.series[this.currentIndex];
                              if (currentItem?.pixelMap) {
                                // 优先使用pixelData，如果没有则使用备用方法
                                if (this.pixelData != null) {
                                  // 计算像素坐标 - 使用与单张DICOM图像相同的逻辑
                                  console.info(`[调试] 坐标转换详情:`);
                                  console.info(`[调试] 屏幕点击: globalX=${touch.globalX}, globalY=${touch.globalY}`);
                                  console.info(`[调试] 屏幕尺寸: screenWidth=${screenWidth}, imageWidth=${imageWidth}, imageHeight=${imageHeight}`);
                                  console.info(`[调试] 图像偏移: imageOffsetX=${imageOffsetX}, imageOffsetY=${imageOffsetY}`);
                                  console.info(`[调试] 相对图像: imgX=${imgX}, imgY=${imgY}`);
                                  console.info(`[调试] NAPI图像尺寸: width=${this.pixelData.width}, height=${this.pixelData.height}`);
                                  
                                  let pixelX = Math.round((imgX / imageWidth) * (this.pixelData.width - 1));
                                  let pixelY = Math.round((imgY / imageHeight) * (this.pixelData.height - 1));
                                  console.info(`[调试] 计算后像素坐标: pixelX=${pixelX}, pixelY=${pixelY}`);
                                  
                                  // 边界检查
                                  const safePixelX = Math.max(0, Math.min(pixelX, this.pixelData.width - 1));
                                  const safePixelY = Math.max(0, Math.min(pixelY, this.pixelData.height - 1));
                                  console.info(`[调试] 边界检查后: safePixelX=${safePixelX}, safePixelY=${safePixelY}`);
                                  
                                  const index = safePixelY * this.pixelData.width + safePixelX;
                                  if (index >= 0 && index < this.pixelData.pixels.length) {
                                    const pixelValue = this.getPixelValueFromPixelData(safePixelX, safePixelY);
                                    console.info(`[调试] 序列图片像素坐标: (${safePixelX}, ${safePixelY}), 索引: ${index}, 像素值: ${pixelValue}`);
                                    
                                    if (currentItem.tags) {
                                      // 增强调试：查看标签结构
                                      console.info(`[调试] 标签结构:`, JSON.stringify(currentItem.tags));
                                      console.info(`[调试] 标签数量:`, currentItem.tags.tags?.length || 0);
                                      
                                      // 查找Rescale相关标签
                                      if (currentItem.tags.tags) {
                                        const slopeTag = currentItem.tags.tags.find(tag => tag.tagID === "(0028,1053)");
                                        const interceptTag = currentItem.tags.tags.find(tag => tag.tagID === "(0028,1052)");
                                        console.info(`[调试] 找到Rescale Slope标签:`, slopeTag);
                                        console.info(`[调试] 找到Rescale Intercept标签:`, interceptTag);
                                      }
                                      
                                      const params = getRescaleParameters(currentItem.tags);
                                      console.info(`[调试] 序列图片Rescale参数: slope=${params.slope}, intercept=${params.intercept}`);
                                      console.info(`[调试] 原始像素值: ${pixelValue}, 计算前CT值: ${pixelValue}`);
                                      const ctValue = calculateCTValue(pixelValue, params.slope, params.intercept);
                                      console.info(`[调试] 计算后CT值: ${ctValue}, 计算公式: ${pixelValue} * ${params.slope} + ${params.intercept}`);
                                      
                                      // 更新CT值显示状态
                                      this.ctValue = ctValue;
                                      this.pixelX = safePixelX;
                                      this.pixelY = safePixelY;
                                      this.showCT = true;
                                      this.clickMsg = `CT值: ${ctValue} HU 坐标: (${safePixelX}, ${safePixelY}) 原始值: ${pixelValue}`;
                                      
                                      console.info('[调试] 序列图片CT值计算完成: ' + this.clickMsg);
                                    }
                                  } else {
                                    console.error(`[调试] 序列图片像素索引超出范围: ${index}`);
                                  }
                                } else {
                                  // 备用方法：直接从PixelMap获取像素值
                                  const imageInfo = await currentItem.pixelMap.getImageInfo();
                                  const pixelMapWidth: number = imageInfo.size.width;
                                  const pixelMapHeight: number = imageInfo.size.height;
                                  const pixelX: number = Math.round((imgX / imageWidth) * (pixelMapWidth - 1));
                                  const pixelY: number = Math.round((imgY / imageHeight) * (pixelMapHeight - 1));
                                  
                                  console.info(`[调试] 备用方法: pixelX=${pixelX}, pixelY=${pixelY}, pixelMapWidth=${pixelMapWidth}, pixelMapHeight=${pixelMapHeight}`);
                                  
                                  // 获取像素值
                                  const pixelValue: number = await this.getPixelValueFromPixelMap(currentItem.pixelMap, pixelX, pixelY);
                                  console.info(`[调试] 备用方法像素值: ${pixelValue}`);
                                  
                                  // 计算CT值
                                  let ctValue: number = pixelValue;
                                  if (currentItem.tags) {
                                    const params = getRescaleParameters(currentItem.tags);
                                    console.info(`[调试] 备用方法Rescale参数: slope=${params.slope}, intercept=${params.intercept}`);
                                    console.info(`[调试] 备用方法原始像素值: ${pixelValue}, 计算前CT值: ${pixelValue}`);
                                    ctValue = calculateCTValue(pixelValue, params.slope, params.intercept);
                                    console.info(`[调试] 备用方法计算后CT值: ${ctValue}, 计算公式: ${pixelValue} * ${params.slope} + ${params.intercept}`);
                                  }
                                  
                                  // 更新CT值显示状态
                                  this.ctValue = ctValue;
                                  this.pixelX = pixelX;
                                  this.pixelY = pixelY;
                                  this.showCT = true;
                                  this.clickMsg = `CT值: ${ctValue} HU 坐标: (${pixelX}, ${pixelY}) 原始值: ${pixelValue}`;
                                  
                                  console.info('[调试] 备用方法CT值计算完成: ' + this.clickMsg);
                                }
                              }
                            } catch (error) {
                              console.error('[调试] 序列图片CT值计算失败:', error);
                              promptAction.showToast({
                                message: 'CT值计算失败',
                                duration: 2000
                              });
                            }
                          }
                        } else {
                          console.info('[调试] 非单击，不处理');
                        }
                        this.activeGesture = '';
                      }),
                    // 双指缩放手势
                    PinchGesture()
                      // 手势开始，激活pinch
                      .onActionStart(() => {
                        this.activeGesture = 'pinch';
                      })
                      // 手势缩放，更新scaleValue，限制缩放范围
                      .onActionUpdate((event: GestureEvent) => {
                        if (this.activeGesture !== 'pinch') return;
                        const newScale = this.scaleValue * event.scale;
                        if (newScale >= this.MIN_SCALE && newScale <= this.MAX_SCALE) {
                          this.scaleValue = newScale;
                        }
                      })
                      // 手势结束，重置状态
                      .onActionEnd(() => {
                        if (this.activeGesture === 'pinch') {
                          this.activeGesture = '';
                        }
                      }),
                    // 双指旋转手势
                    RotationGesture()
                      // 手势开始，激活rotate
                      .onActionStart(() => {
                        this.activeGesture = 'rotate';
                      })
                      // 手势旋转，累加角度，0.3为旋转灵敏度因子
                      .onActionUpdate((event: GestureEvent) => {
                        if (this.activeGesture !== 'rotate') return;
                        this.rotation += event.angle * 0.3;
                      })
                      // 手势结束，重置状态
                      .onActionEnd(() => {
                        if (this.activeGesture === 'rotate') {
                          this.activeGesture = '';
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

            // 缩略图预览区域
            Column() {
              Text('缩略图预览')
                .fontSize(16)
                .fontColor(Color.White)
                .margin({ bottom: 10 })
              Scroll(this.scroller) {
                Row({ space: 8 }) {
                  ForEach(this.dicomSeriesResult.series, (item: DicomSeriesItem, index: number) => {
                    Column() {
                      // 缩略图
                      Image(item.pixelMap)
                        .width(80)
                        .height(80)
                        .aspectRatio(1)
                        .interpolation(ImageInterpolation.High)
                        .border({ 
                          width: this.currentIndex === index ? 3 : 1, 
                          color: this.currentIndex === index ? Color.Blue : Color.Gray 
                        })
                        .onClick(() => {
                          console.info(`点击缩略图，索引: ${index}`);
                          // 更新当前索引以切换主图像显示
                          this.currentIndex = index;
                          // 重置图像变换状态
                          this.translateX = 0;
                          this.translateY = 0;
                          this.scaleValue = 1.0;
                          this.rotation = 0;
                          // 新增：重置CT值显示状态并重新加载像素数据
                          this.onIndexChanged();
                        })

                      // 索引标签
                      Text(`${index + 1}`)
                        .fontSize(12)
                        .fontColor(Color.White)
                        .margin({ top: 5 })
                    }
                    .margin({ right: 10 })
                  })
                }
              }
              .scrollable(ScrollDirection.Horizontal)
              .scrollBarColor(Color.White)
              .scrollBarWidth(3)
              .scrollBar(BarState.On)
              .onScroll((xOffset: number, yOffset: number) => {
                this.xOffset+=xOffset
                this.yOffset+=yOffset
                console.error(`${this.xOffset}------${this.yOffset}`)
              })
              .width('100%')
              .height(100)
            }
            .width('100%')
            .margin({ top: 20 })
          }
          .width('100%')
          .height('100%')
          .padding(20)
          .backgroundColor(Color.Black)
        } else {
          Text('暂无数据')
            .fontSize(16)
            .fontColor(Color.White)
        }
      }
      .width('100%')
      .height('100%')

      // ====== 新增：悬浮CT值浮窗，仅在showCT时显示 ======
      if (this.showCT) {
        Row() {
          Text(`${this.ctValue} HU`)
            .fontSize(15)
            .fontColor(Color.White)
            .textAlign(TextAlign.Center)
            .padding({ top: 8, bottom: 8, left: 16, right: 16 })
        }
        .backgroundColor(Color.Black)
        .border({ width: 1, color: Color.White })
        .borderRadius(8)
        .position({ bottom: '5%', left: '50%' })
        .translate({ x: '-50%' })
      }
    }
    .height('100.00%')
    .backgroundColor(Color.Black)
    // .alignItems(HorizontalAlign.Start)
  }
}