
import { display } from '@kit.ArkUI';
import DrawInvoker from '../viewmodel/DrawInvoker';
import DrawPath from '../viewmodel/IDraw';
import { IBrush } from '../viewmodel/IBrush';
import NormalBrush from '../viewmodel/IBrush';
import Paint from '../viewmodel/Paint';
import { myPaintSheet } from '../view/myPaintSheet';
import { componentSnapshot } from '@kit.ArkUI';
import image from '@ohos.multimedia.image';
import { Params, PatientInfo, PixelMapsParams } from '../model/PatientInfo';

import { promptAction, router } from '@kit.ArkUI';
import { pixelMap2FileJpeg, pixelMap2FilePng, prompt } from '../util/Utils';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ROISaveState } from '../enum/ROISaveState';
import { StateButton } from '../enum/StateButton';
import { CommonConstants } from '../common/CommonConstants';

@Entry
@Component
export struct drawCanvas {
  @State @Watch('createDraw') isDrawing: boolean = false;
  @State unDoDraw: boolean = false;
  @State redoDraw: boolean = false;
  @State isPaint: boolean = true; //是否选中样式，点选绘画按键
  @State isShow: boolean = false;
  @State isMarker: boolean = false;
  @State scaleValueX: number = 1;
  @State scaleValueY: number = 1;
  @State pinchValueX: number = 1;
  @State pinchValueY: number = 1;
  @State strokeWidth: number = 3;
  @State alpha: number = 1;
  @State color: string = '#ffb312d2';
  @State thicknessesValue: number = 3;
  @State index: number = -1;
  @State clean: boolean = false;
  @State percent: string = '100';
  @Provide mPaint: Paint = new Paint(0, '', 1);
  @Provide mBrush: IBrush = new NormalBrush();
  @Prop @Watch('onCountChange') actionCode: number = 0;
  //镜像控制
  @Prop @Watch('onClickChangeHoriz') scaleX: boolean = false;
  @Prop @Watch('onClickChangeVert') scaleY: boolean = false;
  private setting: RenderingContextSettings = new RenderingContextSettings(true);
  private context: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.setting);
  private offSetting: RenderingContextSettings = new RenderingContextSettings(true)
  private drawInvoker: DrawInvoker = new DrawInvoker();
  private path2Db: Path2D = new Path2D();
  private mPath: DrawPath = new DrawPath(this.mPaint, this.path2Db);
  private arr: number[] = [];
  private rectStartX: number = -1; // 初始值设为 -1 表示未开始绘制
  private rectStartY: number = -1;
  private startX: number = -1; // 初始值设为 -1 表示未开始绘制
  private startY: number = -1;
  private isBackgroundLoaded: boolean = false;
  // 存储多边形顶点
  private polygonPoints: polygonPoint[] = [];
  // 记录当前正在绘制的边的起点
  private currentEdgeStart: polygonPoint | null = null;
  private backgroundImage1: image.PixelMap | null = null; // 存储背景图片
  @State pixmap: image.PixelMap | undefined = undefined //保存图片
  @State testPixmap: image.PixelMap | undefined = undefined
  @State bufferPixmap: image.PixelMap | undefined = undefined
  //图片信息
  @State count: number = 0;
  @ObjectLink pixelMapParams: Params; //TODO 图片存储的地方
  @ObjectLink pixelMapReviseParams: Params;
  @Link roiSaveState:ROISaveState;
  @Prop histogramState: StateButton;

  private picWidth: number = -1; // 初始值设为 -1 表示未开始绘制
  private picHeight: number = -1;
  private scaledWidth: number = -1; // 初始值设为 -1 表示未开始绘制
  private scaledHeight: number = -1;
  //@State isFlipped: boolean = false; // 初始为未翻转状态


  aboutToAppear(): void {

    this.mPaint = new Paint(CommonConstants.ZERO, CommonConstants.COLOR_STRING, CommonConstants.ONE);
    this.mPaint.setStrokeWidth(CommonConstants.THREE);
    this.mPaint.setColor('#ffb312d2');
    this.mPaint.setGlobalAlpha(CommonConstants.ONE);
    this.mBrush = new NormalBrush();
    this.testPixmap = this.pixelMapParams.imagePixelMap

    display.on('foldStatusChange', (data: display.FoldStatus) => {
      if (data === 2) {
        this.scaleValueX = 0.5;
        this.pinchValueX = 0.5;
        this.scaleValueY = 1;
        this.pinchValueY = 1;
        this.context.clearRect(0, 0, this.context.width, this.context.height);
        this.drawInvoker.execute(this.context);
      } else if (data === 1) {
        this.scaleValueX = 1;
        this.scaleValueY = 1;
        this.pinchValueX = 1;
        this.pinchValueY = 1;
        this.context.clearRect(0, 0, this.context.width, this.context.height);
        this.drawInvoker.execute(this.context);
      }
    })
  }

  onCountChange() {
    if (this.actionCode == 5) {
      this.polygonPoints = []
    }
  }

  //镜像控制
  async onClickChangeHoriz() {
    await this.pixelMapParams.imagePixelMap?.flip(true, false)
    //this.pixelMapParams.imagePixelMap?.rotate(90);
    this.bufferPixmap = await this.pixelMapParams.imagePixelMap;
    this.testPixmap=this.bufferPixmap
    //this.redrawCanvas();

  }

  async onClickChangeVert() {
    await this.pixelMapParams.imagePixelMap?.flip(false, true)
    //this.pixelMapParams.imagePixelMap?.rotate(90);
    this.bufferPixmap = await this.pixelMapParams.imagePixelMap;
    this.testPixmap=this.bufferPixmap
    //this.isFlipped = !this.isFlipped;
    //this.redrawCanvas();
    // this.picWidth++
    // promptAction.showToast({
    //   message: this.picWidth.toString(),
    //   duration: 2000
    // });
  }

  createDraw() {
    if (this.isDrawing) {
      this.context.fillStyle = Color.White;
      this.context.fillRect(CommonConstants.ZERO, CommonConstants.ZERO, this.context.width, this.context.height);
      this.drawInvoker.execute(this.context);
      this.isDrawing = false;
    }
  }
  redrawCanvas() {
    this.context.clearRect(0, 0, this.context.width, this.context.height);

    /*this.context.save();
    //加背景图


    // 1. 平移原点到画布中心
    this.context.translate(
      this.context.width / 2,
      this.context.height / 2
    );

    // 2. 应用垂直翻转
    if (this.isFlipped) {
      this.context.scale(1, -1); // 垂直翻转
    } else {
      this.context.scale(1, 1); // 恢复原始状态
    }

    // 3. 绘制图片（以新原点为中心）
    this.context.drawImage(
      this.testPixmap,
      -this.scaledWidth / 2,  // X 坐标偏移（中心对齐）
      -this.scaledHeight / 2, // Y 坐标偏移（中心对齐）
      this.scaledWidth,
      this.scaledHeight
    );

    this.context.restore();*/
    this.drawInvoker.execute(this.context)


  }

  ToggleThicknessColor(): void {
    this.mPaint = new Paint(CommonConstants.ZERO, CommonConstants.COLOR_STRING, CommonConstants.ONE);
    this.mPaint.setStrokeWidth(this.strokeWidth);
    this.mPaint.setColor(this.color);
    this.mPaint.setGlobalAlpha(this.alpha);
    this.mBrush = new NormalBrush();
  }

  add(path: DrawPath): void {
    this.drawInvoker.add(path);
  }
  /**
   * Undo operation.
   */
  drawOperateUndo(): void {
    this.drawInvoker.undo();
    this.isDrawing = true;
    if (!this.drawInvoker.canUndo()) {
      this.unDoDraw = false;
    }
    this.redoDraw = true;

  }

  /**
   * Redo operation.
   */
  drawOperateRedo(): void {
    this.drawInvoker.redo();
    this.isDrawing = true;
    if (!this.drawInvoker.canRedo()) {
      this.redoDraw = false;
    }
    this.unDoDraw = true;

  }
  drawRandomLine(event: TouchEvent): void {
    //if (!this.isBackgroundLoaded) return;
    this.clean = false;
    if (this.index === 1 || event.touches.length > 1) {
      return;
    }
    this.arr.push(event.touches[0].x + event.touches[0].y);
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Down) {
      this.mPath = new DrawPath(this.mPaint, this.path2Db);
      this.mPath.paint = this.mPaint;
      this.mPath.path = new Path2D();
      this.mBrush.down(this.mPath.path, event.touches[0].x, event.touches[0].y);
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Move) {
      this.mBrush.move(this.mPath.path, event.touches[0].x, event.touches[0].y);
      this.context.clearRect(0, 0, this.context.width, this.context.height);
      this.drawInvoker.execute(this.context);
      if (this.arr.length > 4) {
        this.mPath.draw(this.context);
      }
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Up) {
      this.add(this.mPath);
      this.arr = [];
      this.redoDraw = false;
      this.unDoDraw = true;
      this.isDrawing = true;
      this.context.clearRect(0, 0, this.context.width, this.context.height);
      this.drawInvoker.execute(this.context);
    }
  }

  drawRectangle(event: TouchEvent): void {
    this.clean = false;
    if (this.index === 1 || event.touches.length > 1) {
      return;
    }
    this.arr.push(event.touches[0].x + event.touches[0].y);
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Down) {
      // 矩形起始点
      this.rectStartX = event.touches[0].x;
      this.rectStartY = event.touches[0].y;

      // 创建新矩形路径
      this.mPath = new DrawPath(this.mPaint, new Path2D());
      this.mPath.path = new Path2D();
      //this.mPath.path.moveTo(this.rectStartX, this.rectStartY);
      this.mBrush.down(this.mPath.path, this.rectStartX,this.rectStartY);

    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Move) {

      const currentX = event.touches[0].x;
      const currentY = event.touches[0].y;

      // 计算矩形参数（自动处理拖动方向）
      const rectX = Math.min(this.rectStartX, currentX);
      const rectY = Math.min(this.rectStartY, currentY);
      const rectWidth = Math.abs(currentX - this.rectStartX);
      const rectHeight = Math.abs(currentY - this.rectStartY);

      // 清空旧路径，生成新矩形
      this.mPath.path = new Path2D();
      this.mPath.path.rect(rectX, rectY, rectWidth, rectHeight);

      // 实时重绘
      this.context.clearRect(0, 0, this.context.width, this.context.height);

      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );


      this.drawInvoker.execute(this.context); // 绘制历史路径
      this.mPath.draw(this.context); // 绘制当前矩形
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Up) {

      // 保存有效矩形（过滤误触）
      if (this.mPath.path.toString() !== "") {
        this.add(this.mPath);
        this.arr = [];
        this.unDoDraw = true;
        this.redoDraw = false;
        this.isDrawing = true;
      }
      this.rectStartX = this.rectStartY = -1; // 重置坐标
      this.context.clearRect(0, 0, this.context.width, this.context.height);


      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );

      this.drawInvoker.execute(this.context); // 绘制历史路径
    }
  }

  drawEllipse(event: TouchEvent): void{
    this.clean = false;
    if (this.index === 1 || event.touches.length > 1) {
      return;
    }
    this.arr.push(event.touches[0].x + event.touches[0].y);
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Down) {
      this.rectStartX = event.touches[0].x;
      this.rectStartY = event.touches[0].y;
      // 创建新椭圆路径
      this.mPath = new DrawPath(this.mPaint, new Path2D());
      this.mPath.paint = this.mPaint;
      this.mPath.path = new Path2D();
      this.mBrush.down(this.mPath.path, event.touches[0].x, event.touches[0].y);
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Move) {

      const currentX = event.touches[0].x;
      const currentY = event.touches[0].y;
      const rectX = Math.min(this.rectStartX, currentX);
      const rectY = Math.min(this.rectStartY, currentY);
      const rectWidth = Math.abs(currentX - this.rectStartX);
      const rectHeight = Math.abs(currentY - this.rectStartY);

      const centerX = rectX + rectWidth / 2;
      const centerY = rectY + rectHeight / 2;
      const radiusX = rectWidth / 2;
      const radiusY = rectHeight / 2;

      // 清空旧路径，生成新图形
      this.mPath.path = new Path2D();
      // 使用椭圆绘制方法
      this.mPath.path.ellipse(
        centerX,       // 椭圆中心X
        centerY,       // 椭圆中心Y
        radiusX,       // 长轴半径
        radiusY,       // 短轴半径
        0,             // 旋转角度（弧度）
        0,             // 起始角度
        2 * Math.PI,   // 结束角度
        false          // 是否逆时针
      );
      this.context.clearRect(0, 0, this.context.width, this.context.height);

      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );

      this.drawInvoker.execute(this.context); // 绘制历史路径
      this.mPath.draw(this.context); // 绘制当前椭圆

    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Up) {


      if (this.mPath.path.toString() !== "") {
        this.add(this.mPath);
        this.arr = [];
        this.unDoDraw = true;
        this.redoDraw = false;
        this.isDrawing = true;
      }
      this.rectStartX = this.rectStartY = -1; // 重置坐标
      this.context.clearRect(0, 0, this.context.width, this.context.height);

      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );

      this.drawInvoker.execute(this.context);

    }

  }

  drawLine(event: TouchEvent): void  {
    this.clean = false;
    if (this.index === 1 || event.touches.length > 1) {
      return;
    }
    this.arr.push(event.touches[0].x + event.touches[0].y);
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Down) {

      this.mPath = new DrawPath(this.mPaint, new Path2D());
      this.startX = event.touches[0].x;  // 直线起点X
      this.startY = event.touches[0].y;  // 直线起点Y
      this.mPath.path.moveTo(this.startX, this.startY);  // 路径起点
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Move) {
      // 清空当前路径，重新绘制直线
      this.mPath.path = new Path2D();  // 重置路径
      this.mPath.path.moveTo(this.startX, this.startY);  // 从起点开始
      this.mPath.path.lineTo(event.touches[0].x, event.touches[0].y);  // 终点坐标

      // 清空画布并重绘
      this.context.clearRect(0, 0, this.context.width, this.context.height);

      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );

      this.drawInvoker.execute(this.context);  // 历史路径
      if (this.arr.length > 2) {  // 过滤初始抖动
        this.mPath.draw(this.context);  // 绘制当前直线
      }
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Up) {
      const dx = event.touches[0].x - this.startX;
      const dy = event.touches[0].y - this.startY;
      if (Math.hypot(dx, dy) > 10) {
        this.add(this.mPath);
        this.unDoDraw = true;
        this.redoDraw = false;
        this.isDrawing = true;
        this.context.clearRect(0, 0, this.context.width, this.context.height);

        //加背景图
        this.context.drawImage(
          this.testPixmap,
          (this.context.width - this.scaledWidth) / 2,
          (this.context.height - this.scaledHeight) / 2,
          this.scaledWidth,
          this.scaledHeight
        );

        this.drawInvoker.execute(this.context);
      }
      this.arr = [];
    }
  }

  drawPolygon(event: TouchEvent): void{
    this.clean = false;
    if (this.index === 1 || event.touches.length > 1) {
      return;
    }

    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Down) {

      if (this.polygonPoints.length === 0) {
        this.mPath = new DrawPath(this.mPaint, new Path2D());
        this.polygonPoints.push({ x: event.touches[0].x, y: event.touches[0].y });
        this.mPath.path.moveTo(event.touches[0].x, event.touches[0].y);
      }
      // 记录当前边的起点（后续点击）
      this.currentEdgeStart = { x: event.touches[0].x, y: event.touches[0].y };
    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Move) {

      if (!this.currentEdgeStart || this.polygonPoints.length === 0) return;

      // 清空画布并重绘历史
      this.context.clearRect(0, 0, this.context.width, this.context.height);

      //加背景图
      this.context.drawImage(
        this.testPixmap,
        (this.context.width - this.scaledWidth) / 2,
        (this.context.height - this.scaledHeight) / 2,
        this.scaledWidth,
        this.scaledHeight
      );

      this.drawInvoker.execute(this.context);
      this.mPath.draw(this.context); //

      // 绘制已确认的边
      const confirmedPath = new Path2D();
      confirmedPath.moveTo(this.polygonPoints[0].x, this.polygonPoints[0].y);
      this.polygonPoints.slice(1).forEach(p => confirmedPath.lineTo(p.x, p.y));
      this.context.stroke(confirmedPath);

      // 绘制当前滑动的临时边
      const tempPath = new Path2D();
      tempPath.moveTo(this.currentEdgeStart.x, this.currentEdgeStart.y);
      tempPath.lineTo(event.touches[0].x, event.touches[0].y);
      this.context.strokeStyle = '#FF0000'; // 红色虚线表示临时边
      this.context.setLineDash([5, 5]);
      this.context.stroke(tempPath);
      this.context.setLineDash([]); // 恢复实线

    }
    if (event.touches.length === 1 && event.touches[0].id === 0 && event.type === TouchType.Up) {

      if (!this.currentEdgeStart) return;

      // 计算滑动距离（过滤无效短边）
      const dx = event.touches[0].x - this.currentEdgeStart.x;
      const dy = event.touches[0].y - this.currentEdgeStart.y;
      if (Math.hypot(dx, dy) < 10) return;

      this.polygonPoints.push({ x: event.touches[0].x, y: event.touches[0].y });

      const first = this.polygonPoints[0];
      const last = this.polygonPoints[this.polygonPoints.length - 1];
      if (this.polygonPoints.length >= 3) {
        if (Math.hypot(last.x - first.x, last.y - first.y) < 20) {

          //this.mPath.path.closePath();
          this.mPath.path.lineTo(first.x, first.y);
          this.add(this.mPath);

          this.unDoDraw = true;
          this.redoDraw = false;
          this.isDrawing = true;
          this.polygonPoints = [];
          this.currentEdgeStart = null;
          this.context.clearRect(0, 0, this.context.width, this.context.height);

          //加背景图
          this.context.drawImage(
            this.testPixmap,
            (this.context.width - this.scaledWidth) / 2,
            (this.context.height - this.scaledHeight) / 2,
            this.scaledWidth,
            this.scaledHeight
          );

          this.drawInvoker.execute(this.context);
        }else{
          this.mPath.path.lineTo(event.touches[0].x, event.touches[0].y);
          this.currentEdgeStart = null;
          this.unDoDraw = false;
          this.redoDraw = false;
          this.isDrawing = true;
          //this.add(this.mPath);
          this.context.clearRect(0, 0, this.context.width, this.context.height);

          //加背景图
          this.context.drawImage(
            this.testPixmap,
            (this.context.width - this.scaledWidth) / 2,
            (this.context.height - this.scaledHeight) / 2,
            this.scaledWidth,
            this.scaledHeight
          );

          this.drawInvoker.execute(this.context);
          this.mPath.draw(this.context); //
        }
      }
      else{
        this.mPath.path.lineTo(event.touches[0].x, event.touches[0].y);

        this.currentEdgeStart = null;
        this.unDoDraw = false;
        this.redoDraw = false;
        this.isDrawing = true;
        //this.add(this.mPath);
        this.context.clearRect(0, 0, this.context.width, this.context.height);

        //加背景图
        this.context.drawImage(
          this.testPixmap,
          (this.context.width - this.scaledWidth) / 2,
          (this.context.height - this.scaledHeight) / 2,
          this.scaledWidth,
          this.scaledHeight
        );

        this.drawInvoker.execute(this.context);
        this.mPath.draw(this.context); //
      }



    }
  }

  @Builder
  myPaintSheet() {
    Column() {
      myPaintSheet({
        isMarker: this.isMarker,
        alpha: this.alpha,
        percent: this.percent,
        color: this.color,
        thicknessesValue: this.thicknessesValue,
        strokeWidth: this.strokeWidth
      })
    }
  }

  /**
   * Clear operation.
   */
  clear(): void {
    this.drawInvoker.clear();
    this.isDrawing = true;
    this.redoDraw = false;
    this.unDoDraw = false;
    this.mPath= new DrawPath(this.mPaint, new Path2D());
    this.polygonPoints = [];
    //TODO 最后删除
    this.pixelMapParams.imagePixelMap= this.context.getPixelMap(
      (this.context.width - this.scaledWidth) / 2,
      (this.context.height - this.scaledHeight) / 2,
      this.scaledWidth,
      this.scaledHeight)
  }




  build() {
    //Stack({ alignContent: Alignment.Bottom })
    Column() {


      Stack({ alignContent: Alignment.TopStart }){

        Stack({ alignContent: Alignment.Bottom }) {

          Canvas(this.context)
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)/*.backgroundColor($r('sys.color.white'))*/


            .onReady(() => {
              try {
                // 安全检查：确保testPixmap存在
                if (!this.testPixmap) {
                  //hilog.error('drawCanvas', 'testPixmap is undefined in onReady');
                  return;
                }

                // 安全获取图片信息
                const info = this.testPixmap.getImageInfoSync();
                if (!info || !info.size) {
                  //hilog.error('drawCanvas', 'Failed to get image info or size is undefined');
                  return;
                }

                // 安全获取尺寸，提供默认值
                this.picWidth = info.size?.width || 1;
                this.picHeight = info.size?.height || 1;

                // 避免除以零的错误
                if (this.picWidth <= 0 || this.picHeight <= 0) {
                  //hilog.warn('drawCanvas', `Invalid image dimensions: ${this.picWidth}x${this.picHeight}`);
                  this.picWidth = Math.max(this.picWidth, 1);
                  this.picHeight = Math.max(this.picHeight, 1);
                }

                // 安全计算缩放比例
                const scaleX = this.context.width / this.picWidth;
                const scaleY = this.context.height / this.picHeight;

                const scale = Math.min(scaleX,scaleY);

                this.scaledWidth = this.picWidth * scale;
                this.scaledHeight = this.picHeight * scale;

                // 确保缩放后的尺寸有效
                if (this.scaledWidth <= 0 || this.scaledHeight <= 0) {
                  //hilog.error('drawCanvas', `Invalid scaled dimensions: ${this.scaledWidth}x${this.scaledHeight}`);
                  return;
                }

                // 安全绘制图片
                this.context.drawImage(
                  this.testPixmap,
                  (this.context.width - this.scaledWidth) / 2,
                  (this.context.height - this.scaledHeight) / 2,
                  this.scaledWidth,
                  this.scaledHeight
                );


              } catch (error) {
                //hilog.error('drawCanvas', `Error in onReady: ${error.message}`);

                // 设置默认值，确保应用不会崩溃
                this.picWidth = this.picWidth > 0 ? this.picWidth : 800;
                this.picHeight = this.picHeight > 0 ? this.picHeight : 600;
                this.scaledWidth = this.context.width || 800;
                this.scaledHeight = this.context.height || 600;
              }
            })

            .onTouch((event: TouchEvent) => {
              switch (this.actionCode) {
                case 1:
                  this.drawRandomLine(event);
                  break;
                case 2:
                  this.drawLine(event);
                  break;
                case 3:
                  this.drawRectangle(event);

                  break;
                case 4:
                  this.drawEllipse(event);
                  break;
                case 5:
                  this.drawPolygon(event);
                  break;
                case 6:
                  break;
              }
              // hilog.info("draw","draw",)
              //TODO 最后删除
              this.pixelMapParams.imagePixelMap= this.context.getPixelMap(
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight)
            })
            .scale({
              x: this.scaleValueX,
              y: this.scaleValueY,
              z: CommonConstants.ONE
            })

            .gesture(
              PinchGesture()
                .onActionStart(() => {
                  this.index = 1;
                })
                .onActionUpdate((event: GestureEvent) => {
                  this.context.clearRect(0, 0, this.context.width, this.context.height);

                  //加背景图
                  this.context.drawImage(
                    this.testPixmap,
                    (this.context.width - this.scaledWidth) / 2,
                    (this.context.height - this.scaledHeight) / 2,
                    this.scaledWidth,
                    this.scaledHeight
                  );

                  this.drawInvoker.execute(this.context);
                  if (event) {
                    this.scaleValueX = this.pinchValueX * event.scale;
                    this.scaleValueY = this.pinchValueY * event.scale;
                  }
                })
                .onActionEnd(() => {
                  this.pinchValueX = this.scaleValueX;
                  this.pinchValueY = this.scaleValueY;
                  this.context.clearRect(0, 0, this.context.width, this.context.height);

                  //加背景图
                  this.context.drawImage(
                    this.testPixmap,
                    (this.context.width - this.scaledWidth) / 2,
                    (this.context.height - this.scaledHeight) / 2,
                    this.scaledWidth,
                    this.scaledHeight
                  );

                  this.drawInvoker.execute(this.context);
                })
            )
          /*Column()
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)
            .backgroundColor(Color.Transparent)
            .zIndex(this.index)
            .gesture(
              PinchGesture()
                .onActionStart(() => {
                  this.index = 1;
                })
                .onActionUpdate((event: GestureEvent) => {
                  this.context.clearRect(0, 0, this.context.width, this.context.height);
                  this.drawInvoker.execute(this.context);
                  if (event) {
                    this.scaleValueX = this.pinchValueX * event.scale;
                    this.scaleValueY = this.pinchValueY * event.scale;
                  }
                })
                .onActionEnd(() => {
                  this.context.clearRect(0, 0, this.context.width, this.context.height);
                  this.drawInvoker.execute(this.context);
                  this.pinchValueX = this.scaleValueX;
                  this.pinchValueY = this.scaleValueY;
                })
            )*/



        }//.backgroundColor($r('sys.color.comp_background_focus'))
        .backgroundColor(Color.Black)
        .width(CommonConstants.ONE_HUNDRED_PERCENT)
        .height('92%').id("root")
        .clip(true)

        //TODO: 缩略图
        // //图片保存
        //   Image(this.pixmap)
        //     .width(200)
        //     .height(200)
        //     .border({ color: Color.Black, width: 2 })
        //     .margin(100)
        //     .objectFit(ImageFit.Contain)
        //     .align(Alignment.Center) // 水平+垂直居中
        //   Button("click to generate UI snapshot")
        //     .onClick(() => {
        //       // 建议使用this.getUIContext().getComponentSnapshot().get()
        //       componentSnapshot.get("root", {scale : 2, waitUntilRenderFinished : true})
        //         .then((pixmap: image.PixelMap) => {
        //           this.pixmap = pixmap
        //           this.pixelMapReviseParams.imagePixelMap = pixmap
        //         }).catch((err:Error) => {
        //         console.log("error: " + err)
        //       })
        //     }).margin(50)
      }
      Row() {
        Stack() {
          // Column() {
          //   Button(){
          //     Image($r('app.media.yangshi'))
          //   }.backgroundColor(this.isPaint && this.index === CommonConstants.NEGATIVE_ONE ?'#574efa':Color.Transparent)
          //
          //     .width($r('app.float.image_width'))
          //     .height($r('app.float.image_width'))
          //     .margin({ bottom: $r('app.float.bottom') })
          //   // Text($r('app.string.paint'))
          //   //   .fontSize($r('app.float.font_size_m'))
          //   //   .fontColor(this.isPaint && this.index === CommonConstants.NEGATIVE_ONE ? $r('app.color.theme_color') :
          //   //   $r('sys.color.mask_secondary'))
          // }
          // .width(CommonConstants.ONE_HUNDRED_PERCENT)
          // .height(CommonConstants.ONE_HUNDRED_PERCENT)

          Button({ type: ButtonType.Normal }){
            Image(this.isPaint && this.index === CommonConstants.NEGATIVE_ONE ? $r('app.media.paintbrush_active') :
            $r('app.media.paintbrush')).width(30).height(30)
          }
          //.backgroundColor(this.isPaint && this.index === CommonConstants.NEGATIVE_ONE ?'#574efa':Color.Transparent)
            .backgroundColor(Color.Transparent)
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)
            .onClick(() => {
              this.ToggleThicknessColor();
              this.isPaint = true;
              this.isShow = !this.isShow;
              this.index = -1;
              this.arr = [];
            })
        }
        .bindSheet($$this.isShow, this.myPaintSheet(), {
          height: $r('app.float.height'),
          preferType: SheetType.CENTER,
          backgroundColor: Color.White,
          title: {
            title: $r('app.string.paint')
          },
          detents: CommonConstants.DETENTS

        })
        .width('18%')
        .height($r('app.float.paint_height'))




        Stack() {
          // Column() {
          //   Image(this.unDoDraw ? $r('app.media.recall_active') : $r('app.media.recall'))
          //     .width($r('app.float.image_width'))
          //     .height($r('app.float.image_width'))
          //     .margin({ bottom: $r('app.float.bottom') })
          //   Text($r('app.string.redo'))
          //     .fontSize($r('app.float.font_size_m'))
          //     .fontColor(this.unDoDraw ? $r('app.color.theme_color') : $r('sys.color.mask_secondary'))
          // }
          // .width(CommonConstants.ONE_HUNDRED_PERCENT)
          // .height(CommonConstants.ONE_HUNDRED_PERCENT)

          Button({ type: ButtonType.Normal }){
            Image(this.unDoDraw ? $r('app.media.recall_active') : $r('app.media.recall')).width(30).height(30)
          }
            .backgroundColor(Color.Transparent)
            .enabled(this.unDoDraw)
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)
            .onClick(async () => {
              this.drawOperateUndo();
              this.context.clearRect(0, 0, this.context.width, this.context.height);

              //加背景图
              this.context.drawImage(
                this.testPixmap,
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight
              );

              this.drawInvoker.execute(this.context);

              //TODO 最后删除
              this.pixelMapParams.imagePixelMap= this.context.getPixelMap(
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight)
            })
        }
        .width('18%')
        .height($r('app.float.paint_height'))

        Stack() {
          // Column() {
          //   Image(this.redoDraw ? $r('app.media.redo_active') : $r('app.media.redo'))
          //     .width($r('app.float.image_width'))
          //     .height($r('app.float.image_width'))
          //     .margin({ bottom: $r('app.float.bottom') })
          //   Text($r('app.string.undo'))
          //     .fontSize($r('app.float.font_size_m'))
          //     .fontColor(this.redoDraw ? $r('app.color.theme_color') : $r('sys.color.mask_secondary'))
          // }
          // .width(CommonConstants.ONE_HUNDRED_PERCENT)
          // .height(CommonConstants.ONE_HUNDRED_PERCENT)

          Button({ type: ButtonType.Normal }){
            Image(this.redoDraw ? $r('app.media.redo_active') : $r('app.media.redo')).width(30).height(30)
          }
            .backgroundColor(Color.Transparent)
            .enabled(this.redoDraw)
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)
            .onClick(async () => {
              this.drawOperateRedo();
              this.context.clearRect(0, 0, this.context.width, this.context.height);

              //加背景图
              this.context.drawImage(
                this.testPixmap,
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight
              );

              this.drawInvoker.execute(this.context);

              //TODO 最后删除
              this.pixelMapParams.imagePixelMap= this.context.getPixelMap(
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight)
            })
        }
        .backgroundColor(Color.Transparent)
        .width('18%')
        .height($r('app.float.paint_height'))

        Stack() {
          // Column() {
          //   Image(this.clean ? $r('app.media.clear_active') : $r('app.media.clear'))
          //     .width($r('app.float.image_width'))
          //     .height($r('app.float.image_width'))
          //     .margin({ bottom: $r('app.float.bottom') })
          //   Text($r('app.string.clear'))
          //     .fontSize($r('app.float.font_size_m'))
          //     .fontColor(this.clean ? $r('app.color.theme_color') : $r('sys.color.mask_secondary'))
          // }
          // .width(CommonConstants.ONE_HUNDRED_PERCENT)
          // .height(CommonConstants.ONE_HUNDRED_PERCENT)

          Button({ type: ButtonType.Normal }){
            Image(this.clean ? $r('app.media.clear_active') : $r('app.media.clear')).width(30).height(30)
          }
            .backgroundColor(Color.Transparent)
            .width(CommonConstants.ONE_HUNDRED_PERCENT)
            .height(CommonConstants.ONE_HUNDRED_PERCENT)
            .onClick(async () => {
              this.clear();
              this.context.clearRect(0, 0, this.context.width, this.context.height);

              //加背景图
              this.context.drawImage(
                this.testPixmap,
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight
              );

              this.drawInvoker.execute(this.context);
              this.clean = true;

              //TODO 最后删除
              this.pixelMapParams.imagePixelMap= this.context.getPixelMap(
                (this.context.width - this.scaledWidth) / 2,
                (this.context.height - this.scaledHeight) / 2,
                this.scaledWidth,
                this.scaledHeight)
            })
        }
        .width($r('app.float.paint_width'))
        .height($r('app.float.paint_height'))
        // Stack() {
        //   Column() {
        //     Image( $r('app.media.save') )
        //       .width($r('app.float.image_width'))
        //       .height($r('app.float.image_width'))
        //       .margin({ bottom: $r('app.float.bottom') })
        //     Text('保存')
        //       .fontSize($r('app.float.font_size_m'))
        //       .fontColor(this.clean ? $r('app.color.theme_color') : $r('sys.color.mask_secondary'))
        //   }
        //   .width(CommonConstants.ONE_HUNDRED_PERCENT)
        //   .height(CommonConstants.ONE_HUNDRED_PERCENT)
        //
        //   Button({ type: ButtonType.Normal })
        //     .backgroundColor(Color.Transparent)
        //     .width(CommonConstants.ONE_HUNDRED_PERCENT)
        //     .height(CommonConstants.ONE_HUNDRED_PERCENT)
        //     .onClick(async () => {
        //       this.roiSaveState=ROISaveState.exist
        //       componentSnapshot.get("root", {scale : 2, waitUntilRenderFinished : true})
        //         .then((pixmap: image.PixelMap) => {
        //           this.pixmap = pixmap
        //           this.pixelMapParams.imagePixelMap = pixmap
        //         }).catch((err:Error) => {
        //         console.log("error: " + err)
        //       })
        //     })
        // }
        // .width('18%')
        // .height($r('app.float.paint_height'))
      }
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(VerticalAlign.Center)
      //.zIndex(CommonConstants.TEN)
      .height('7%')
      .margin({

        bottom: /*$r('app.float.safe_area_bottom')*/'20vp'
      })
      .padding({ top:'10vp' })

    }
    //.backgroundColor($r('sys.color.comp_background_focus'))
    .backgroundColor('#181818')
    .width(CommonConstants.ONE_HUNDRED_PERCENT)
    .height(CommonConstants.ONE_HUNDRED_PERCENT)
    //.justifyContent(FlexAlign.End)

  }
}
class polygonPoint {
  x: number = 0
  y: number = 0
}
