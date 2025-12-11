
import { Params, PatientInfo } from "../model/PatientInfo";
import image from '@ohos.multimedia.image';
import { promptAction, router } from '@kit.ArkUI';
import { StateButton } from "../enum/StateButton";
import { DicomResult, DicomTag } from '../model/DicomResult';
import display from '@ohos.display';
import testNapi, { PixelData } from 'libentry.so';


interface RescaleParameters {
  slope: number;
  intercept: number;
}

// ====== PixelMapParams类型声明 ======
interface PixelMapParams {
  dicomPath?: string;
  imagePixelMap?: image.PixelMap;
  fileName?: string; // 新增字段
  // 如有其他字段请补充
}

// 定义触摸事件回调接口
interface TouchCallbacks {
  handleVerticalMove: (deltaY: number) => void; // 新增垂直移动处理
}

@Component
export struct DisplaySingleDicom {
  @State count: number = 0;
  @ObjectLink patientInfo: PatientInfo; // 由DicomResult改为PatientInfo
  //@ObjectLink pixelMapParams: Params;
  @ObjectLink  @Watch('onPageOn')pixelMapParams: Params;
  @ObjectLink histogram: Params;
  @Prop histogramState:StateButton;
  //镜像控制
  @Prop scaleX: boolean = false;
  @Prop scaleY: boolean = false;
  @Prop rotation: number = 0; // 新增，接收父组件传递的旋转角度
  @State testPixmap: image.PixelMap | undefined = undefined
  @State bufferPixmap: image.PixelMap | undefined = undefined

  // ===== 手势交互相关状态 =====
  @State translateX: number = 0
  @State translateY: number = 0
  @State scaleValue: number = 1.0
  @State activeGesture: string = ''
  @State isTouchMoved: boolean = false
  private touchStartTime: number = 0
  private touchStartX: number = 0
  private touchStartY: number = 0
  private readonly MIN_SCALE: number = 0.5
  private readonly MAX_SCALE: number = 3.0
  private readonly MOVE_THRESHOLD: number = 15
  private readonly CLICK_THRESHOLD: number = 300

  // 在页面顶部定义变量
  private safeAreaBottom: number = 0; // 底部安全距离

  // 新增：接收父组件的窗宽窗位调整状态（从Index组件传递）
  @Prop isAdjustingWindow: boolean = false;

  // 使用@Prop传递回调对象
  @Prop touchCallbacks?: TouchCallbacks;

  // ====== 单击获取CT值相关状态 ======
  @State ctValue: number = 0;
  @State pixelX: number = 0;
  @State pixelY: number = 0;
  @State showCT: boolean = false;
  @State clickMsg: string = '';

  // ====== 新增：完整像素数组缓存 ======
  @State pixelData: PixelData | null = null;

  // ====== 单击获取CT值工具函数 ======
  private getRescaleParameters(tags: PatientInfo): RescaleParameters {
    let slope = 1.0;
    let intercept = 0.0;
    if (!tags || !tags.tags) return { slope, intercept };
    try {
      const slopeTag = tags.tags.find((tag: DicomTag) => tag.tagID === "(0028,1053)");
      if (slopeTag && slopeTag.tagVal) slope = parseFloat(slopeTag.tagVal);
      const interceptTag = tags.tags.find((tag: DicomTag) => tag.tagID === "(0028,1052)");
      if (interceptTag && interceptTag.tagVal) intercept = parseFloat(interceptTag.tagVal);
    } catch (e) {}
    return { slope, intercept };
  }

  private calculateCTValue(pixelValue: number, slope: number, intercept: number): number {
    const ctValue = Math.round(pixelValue * slope + intercept);
    // 设置最小CT值为-1000 HU
    return Math.max(ctValue, -1000);
  }

  private getPixelValueFromPixelData(x: number, y: number): number {
    if (!this.pixelData || !this.pixelData.pixels) {
      console.info('[调试] 未加载像素数据，无法获取像素值');
      return 0;
    }
    const width: number = (this.pixelData as PixelData).width;
    const height: number = (this.pixelData as PixelData).height;
    const index = y * width + x;
    if (x < 0 || x >= width || y < 0 || y >= height || index < 0 || index >= this.pixelData.pixels.length) {
      console.info(`[调试] 像素坐标越界: (${x},${y})`);
      return 0;
    }
    return this.pixelData.pixels[index];
  }

  // 新增：从PixelMap获取像素值的方法
  private async getPixelValueFromPixelMap(pixelMap: image.PixelMap, x: number, y: number): Promise<number> {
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



  private resetImageState() {
    this.translateX = 0;
    this.translateY = 0;
    this.scaleValue = 1.0;
    // rotation由prop控制，不需要重置
  }

  aboutToAppear(): void{
    this.resetImageState();
    this.loadPixel();
    this.loadPixelDataByNapi();

  }

  onPageOn(): void{
    this.resetImageState();
    this.loadPixel();
    this.loadPixelDataByNapi();


  }

  async loadPixel()  {
    await this.pixelMapParams.imagePixelMap;
    this.bufferPixmap =  this.pixelMapParams.imagePixelMap;
    this.testPixmap=this.bufferPixmap
  }

  async onClickChangeHoriz() {
    console.info('[调试] 水平镜像触发，当前scaleX:', this.scaleX);
    await this.pixelMapParams.imagePixelMap?.flip(true, false)
    //this.pixelMapParams.imagePixelMap?.rotate(90);
     this.bufferPixmap = await this.pixelMapParams.imagePixelMap;
     this.testPixmap=this.bufferPixmap
     console.info('[调试] 水平镜像完成，更新后的testPixmap:', !!this.testPixmap);
    //this.redrawCanvas();

  }

  async onClickChangeVert() {
    console.info('[调试] 垂直镜像触发，当前scaleY:', this.scaleY);
    await this.pixelMapParams.imagePixelMap?.flip(false, true)
    //this.pixelMapParams.imagePixelMap?.rotate(90);
     this.bufferPixmap = await this.pixelMapParams.imagePixelMap;
     this.testPixmap=this.bufferPixmap
     console.info('[调试] 垂直镜像完成，更新后的testPixmap:', !!this.testPixmap);
    //this.isFlipped = !this.isFlipped;
    //this.redrawCanvas();

  }

  // ====== NAPI像素数组加载 ======
  async loadPixelDataByNapi(): Promise<void> {
    try {
      let path: string = '';
      // 优先用真实DICOM文件路径
      if (this.pixelMapParams && (this.pixelMapParams as PixelMapParams).fileName) {
        path = (this.pixelMapParams as PixelMapParams).fileName ?? '';
      } else if (this.pixelMapParams && (this.pixelMapParams as PixelMapParams).dicomPath) {
        path = (this.pixelMapParams as PixelMapParams).dicomPath ?? '';
      } else if (this.patientInfo && this.patientInfo.instanceId) {
        path = this.patientInfo.instanceId ?? '';
      }
      console.info('[调试] NAPI像素数组加载path:', path);
      if (!path) {
        console.info('[调试] NAPI像素数组获取失败，未找到DICOM路径');
        return;
      }
      const pixelDataResult: PixelData = await testNapi.get_pixel_values(path);
      if (pixelDataResult && pixelDataResult.width && pixelDataResult.height && pixelDataResult.pixels) {
        this.pixelData = pixelDataResult;
        console.info('[调试] NAPI像素数组获取成功', JSON.stringify(this.pixelData));
      } else {
        console.info('[调试] NAPI像素数组获取失败，返回数据无效', JSON.stringify(pixelDataResult));
      }
    } catch (e) {
      console.info('[调试] NAPI像素数组获取异常', JSON.stringify(e));
    }
  }

  build() {
    // 用Stack包裹主内容和CT值浮窗
    Stack() {
      // 主内容区
      Column() {
        Row(){
          if(this.histogramState!=StateButton.histogram){
            Column(){
              Text("病人姓名："+this.patientInfo.patientName)
                .margin({ bottom: 3 })
                .width("90%")
                .textAlign(TextAlign.Start)
                .fontSize(12)
                .fontColor(Color.White)


              Text("病人性别："+this.patientInfo.patientGender)
                .margin({ bottom: 3 })
                .width("90%")
                .textAlign(TextAlign.Start)
                .fontSize(12)
                .fontColor(Color.White)

              Text("病人ID："+this.patientInfo.patientId)
                .margin({ bottom: 3 })
                .width("90%")
                .textAlign(TextAlign.Start)
                .fontSize(12)
                .fontColor(Color.White)

              Text("实例号："+this.patientInfo.instanceId)
                .margin({ bottom: 3 })
                .width("90%")
                .textAlign(TextAlign.Start)
                .fontSize(12)
                .fontColor(Color.White)

              Text("序列实例UID："+this.patientInfo.patientName)
                .margin({ bottom: 3 })
                .width("90%")
                .textAlign(TextAlign.Start)
                .fontSize(12)
                .fontColor(Color.White)
            }
            .width("100%").height('20%').justifyContent(FlexAlign.Center)
            .margin({left:30})
            .backgroundColor(Color.Transparent)
            .margin({ top: "5%" })
          }
          if(this.histogramState==StateButton.histogram){
            Row(){
              Image(this.histogram.imagePixelMap)
                .margin({top:20,left:10})
                .width('80%')
                .height('20%')
                .border({ width: 1 })
                  // 保持宽高比进行缩小或者放大，使得图片完全显示在显示边界内。
                .objectFit(ImageFit.Contain)

            }
            .justifyContent(FlexAlign.Start)
            .align(Alignment.Start)
            .backgroundImagePosition(Alignment.TopStart)
            .backgroundImageSize({ width: '0.00px', height: '0.00px' })
          }

        }
        .alignItems(VerticalAlign.Center)
        .width("100%")

        // ====== CT值显示区域 ======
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

        Column(){
          // 调试信息：显示当前镜像状态
          Text(`镜像状态: 水平=${this.scaleX ? '是' : '否'}, 垂直=${this.scaleY ? '是' : '否'}`)
            .fontSize(12)
            .fontColor(Color.Yellow)
            .margin({ bottom: 5 })

          Image(this.testPixmap)
            .width('100%')
            .aspectRatio(1)
            .interpolation(ImageInterpolation.High)
            .margin({top:20,left:10})
            .translate({ x: this.translateX, y: this.translateY })
            .scale({ x: this.scaleValue * (this.scaleX ? -1 : 1), y: this.scaleValue * (this.scaleY ? -1 : 1) })
            .rotate({ angle: this.rotation }) // 使用prop传递的rotation
            .gesture(
              GestureGroup(GestureMode.Parallel,
                TapGesture()
                  .onAction(async (event: GestureEvent) => {
                    // [优化] 采用localX/localY + event.target.area.width/height方案，极简且精准
                    if (event.fingerList && event.fingerList.length > 0) {
                      const touch = event.fingerList[0];
                      const localX = touch.localX; // Image控件内本地X
                      const localY = touch.localY; // Image控件内本地Y
                      const imageWidth = event.target.area.width;   // Image控件实际宽度
                      const imageHeight = event.target.area.height; // Image控件实际高度
                      if (localX < 0 || localY < 0 || localX >= imageWidth || localY >= imageHeight) {
                        console.info('[调试] 点击超出图像显示区域');
                        return;
                      }
                      // 优先使用pixelData，如果没有则使用备用方法
                      if (this.pixelData != null) {
                        // 显式转换 imageWidth/imageHeight 为 number，防止类型推断错误
                        let pixelX = Math.round((localX / Number(imageWidth)) * (this.pixelData.width - 1));
                        let pixelY = Math.round((localY / Number(imageHeight)) * (this.pixelData.height - 1));
                        // 水平镜像
                        if (this.scaleX) {
                          pixelX = this.pixelData.width - 1 - pixelX;
                        }
                        // 垂直镜像
                        if (this.scaleY) {
                          pixelY = this.pixelData.height - 1 - pixelY;
                        }
                        const safePixelX = Math.max(0, Math.min(pixelX, this.pixelData.width - 1));
                        const safePixelY = Math.max(0, Math.min(pixelY, this.pixelData.height - 1));
                        const index = safePixelY * this.pixelData.width + safePixelX;
                        if (index >= 0 && index < this.pixelData.pixels.length) {
                          const pixelValue = this.getPixelValueFromPixelData(safePixelX, safePixelY);
                          console.info(`[调试] TapGesture像素坐标: (${safePixelX}, ${safePixelY}), 索引: ${index}, 像素值: ${pixelValue}`);
                          const params = this.getRescaleParameters(this.patientInfo);
                          console.info(`[调试] TapGesture Rescale参数: slope=${params.slope}, intercept=${params.intercept}`);
                          const ctValue = this.calculateCTValue(pixelValue, params.slope, params.intercept);
                          this.ctValue = ctValue;
                          this.pixelX = safePixelX;
                          this.pixelY = safePixelY;
                          this.showCT = true;
                          this.clickMsg = `CT值: ${ctValue} HU 坐标: (${safePixelX}, ${safePixelY}) 原始值: ${pixelValue}`;
                          console.info('[调试] TapGesture ' + this.clickMsg);


                        } else {
                          console.error(`[调试] TapGesture像素索引超出范围: ${index}`);
                        }
                      } else {
                        // 备用方法：直接从PixelMap获取像素值
                        try {
                          if (this.testPixmap) {
                            // 获取图像信息
                            const imageInfo = await this.testPixmap.getImageInfo();
                            const pixelMapWidth: number = imageInfo.size.width;
                            const pixelMapHeight: number = imageInfo.size.height;

                            // 计算像素坐标
                            let pixelX: number = Math.round((localX / Number(imageWidth)) * (pixelMapWidth - 1));
                            let pixelY: number = Math.round((localY / Number(imageHeight)) * (pixelMapHeight - 1));

                            // 水平镜像
                            if (this.scaleX) {
                              pixelX = pixelMapWidth - 1 - pixelX;
                            }
                            // 垂直镜像
                            if (this.scaleY) {
                              pixelY = pixelMapHeight - 1 - pixelY;
                            }

                            console.info(`[调试] 备用方法: pixelX=${pixelX}, pixelY=${pixelY}, pixelMapWidth=${pixelMapWidth}, pixelMapHeight=${pixelMapHeight}`);

                            // 获取像素值（使用Index.ets中的方法）
                            const pixelValue: number = await this.getPixelValueFromPixelMap(this.testPixmap, pixelX, pixelY);
                            console.info(`[调试] 备用方法像素值: ${pixelValue}`);

                            // 计算CT值
                            let ctValue: number = pixelValue;
                            const params = this.getRescaleParameters(this.patientInfo);
                            console.info(`[调试] 备用方法Rescale参数: slope=${params.slope}, intercept=${params.intercept}`);
                            ctValue = this.calculateCTValue(pixelValue, params.slope, params.intercept);

                            // 更新CT值显示状态
                            this.ctValue = ctValue;
                            this.pixelX = pixelX;
                            this.pixelY = pixelY;
                            this.showCT = true;
                            this.clickMsg = `CT值: ${ctValue} HU 坐标: (${pixelX}, ${pixelY}) 原始值: ${pixelValue}`;

                            console.info('[调试] 备用方法CT值计算完成: ' + this.clickMsg);


                          }
                        } catch (error) {
                          console.error('[调试] 备用方法CT值计算失败:', error);
                          promptAction.showToast({
                            message: 'CT值计算失败',
                            duration: 2000
                          });
                        }
                      }
                    }
                  }),
                PanGesture({ fingers: 1 })
                  .onActionStart((event: GestureEvent) => {
                    // 新增: 若处于窗宽窗位调整状态，记录初始位置
                    if (this.isAdjustingWindow) {
                      if (event.fingerList && event.fingerList.length > 0) {
                        // 记录初始位置（不更新起始位置）
                        this.touchStartY = event.fingerList[0].globalY;
                      }
                      return;
                    }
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
                  .onActionUpdate((event: GestureEvent) => {
                    // 若处于窗宽窗位调整状态，计算累计位移
                    if (this.isAdjustingWindow) {
                      if (event.fingerList && event.fingerList.length > 0) {
                        const currentY = event.fingerList[0].globalY;
                        // 计算从起始位置到当前位置的总位移（累计值）
                        const totalDeltaY = currentY - this.touchStartY;

                        // 传递累计位移给回调函数
                        if (this.touchCallbacks?.handleVerticalMove) {
                          this.touchCallbacks.handleVerticalMove(totalDeltaY);
                        }
                      }
                      return; // 阻止后续平移操作
                    }

                    if (this.activeGesture !== 'pan') return;
                    if (event.fingerList && event.fingerList.length > 0) {
                      const currentX = event.fingerList[0].globalX;
                      const currentY = event.fingerList[0].globalY;
                      const deltaX = currentX - this.touchStartX;
                      const deltaY = currentY - this.touchStartY;
                      if (Math.abs(deltaX) > this.MOVE_THRESHOLD || Math.abs(deltaY) > this.MOVE_THRESHOLD) {
                        this.isTouchMoved = true;
                        this.translateX += deltaX;
                        this.translateY += deltaY;
                        this.touchStartX = currentX;
                        this.touchStartY = currentY;
                      }
                    }
                  })
                  .onActionEnd((event: GestureEvent) => {
                    // 若处于窗宽窗位调整状态，重置起始位置
                    if (this.isAdjustingWindow) {
                      this.touchStartY = 0; // 重置起始位置
                      return;
                    }

                    this.activeGesture = '';
                  }),
                PinchGesture()
                  .onActionStart(() => {
                    // 若处于窗宽窗位调整状态，不响应手势
                    if (this.isAdjustingWindow) return;

                    if (this.activeGesture !== '') return; // 已有手势激活，忽略
                    this.activeGesture = 'pinch';
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    // 若处于窗宽窗位调整状态，不响应手势
                    if (this.isAdjustingWindow) return;

                    if (this.activeGesture !== 'pinch') return;
                    const SENSITIVITY = 0.07; // 可调，0.3~0.7 越小越不灵敏
                    const newScale = this.scaleValue * Math.pow(event.scale, SENSITIVITY);
                    if (newScale >= this.MIN_SCALE && newScale <= this.MAX_SCALE) {
                      this.scaleValue = newScale;
                    }
                  })
                  .onActionEnd(() => {
                    // 若处于窗宽窗位调整状态，不响应手势
                    if (this.isAdjustingWindow) return;

                    if (this.activeGesture === 'pinch') {
                      this.activeGesture = '';
                    }
                  }),
                RotationGesture()
                  .onActionStart(() => {
                    // 若处于窗宽窗位调整状态，不响应手势
                    if (this.isAdjustingWindow) return;

                    if (this.activeGesture !== '') return; // 已有手势激活，忽略
                    this.activeGesture = 'rotate';
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    if (this.activeGesture !== 'rotate') return;
                    this.rotation += event.angle * 0.02;
                  })
                  .onActionEnd(() => {
                    if (this.activeGesture === 'rotate') {
                      this.activeGesture = '';
                    }
                  })
              )
            )
        }
        .justifyContent(FlexAlign.Start)
        .align(Alignment.Start)
        .backgroundImagePosition(Alignment.TopStart)
        .backgroundImageSize({ width: '0.00px', height: '0.00px' })

      }
      .width('100%')
      .height('100%')

      // 悬浮CT值浮窗，仅在showCT时显示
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
    .width('100%')
    .height('100%')
    .backgroundColor(Color.Black)

  }
}