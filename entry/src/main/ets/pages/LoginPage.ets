//import {router} from "@kit.ArkUI"
// @Entry
// @Component
// struct LoginPage {
//
//   build() {
//     Column() {
//       // 标题
//       Row({space:10}){
//         Blank().width('3%')
//         Image($r('app.media.login_group1'))
//           .width('10%')
//           .height('65%')
//           .objectFit(ImageFit.Contain)//设置图片填充效果：保持宽高比进行缩小或者放大，使得图片或视频完全显示在显示边界内
//
//         Image($r('app.media.login_group244' ))
//           .width('20%')
//           .height('100%')
//           .objectFit(ImageFit.Contain)
//         Blank()
//
//       }.width('100%')
//       .height('6%')
//
//       // .zIndex(10)//设置组件堆叠次序
//       // Divider().strokeWidth(5).color('#F1F3F5')//分割线
//
//       Column(){
//         Stack(){
//           Image($r("app.media.login_pics"))
//             .fitOriginalSize(true)
//             .width('100%')
//             .height('100%')
//             .objectFit(ImageFit.Contain)
//
//           Column(){
//             Row({space:8}){
//               Button({ type: ButtonType.Normal }){
//                 Text('打开单张图像').fontSize(12).fontColor(0xffffff)
//               }
//               .width('32%')
//               .height('100%')
//               .margin({ bottom: 15 })
//               .borderRadius(8)
//               .backgroundColor(0x4E46B4)
//               .onClick(async () => {
//                 if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
//                 this.dicomKey++; // 新增
//
//                 await openDicomFile(this.pixelMapParams,this.patientInfo,this.dicomResult,this.histogramPixelMap)
//                 this.pixelMapReviseParams.imagePixelMap=undefined
//                 // ObjectUtil.Assign(this.orginPixelMapParams.imagePixelMap,this.pixelMapParams.imagePixelMap)
//                 if(this.pixelMapParams.imagePixelMap!=undefined){
//                   this.orginPixelMapParams.imagePixelMap = this.pixelMapParams.imagePixelMap
//                 }
//                 // this.orginPixelMapParams.imagePixelMap=this.pixelMapParams.imagePixelMap
//                 this.rotation = 0;
//                 this.scaleX = false;
//                 this.scaleY = false;
//                 this.thumbnailState = StateButton.close; // 重置缩略图状态
//                 this.showCTValue = false; // 重置CT值显示状态
//                 this._brightness = 0; // 亮度调整值（-1.0 ~ 1.0）
//                 this._contrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
//                 this.dicomType=DicomType.singleDicom
//                 this.drawState=drawButton.close;
//               });
//
//               Button({ type: ButtonType.Normal }){
//                 Text('打开图像序列').fontSize(12).fontColor(0xffffff)
//               }
//               .width('32%')
//               .height('100%')
//               .borderRadius(5)
//               .fontSize(12)
//               .backgroundColor(0x4E46B4)
//               .margin({ bottom: 15 })
//               .onClick(async () => {
//                 if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
//                 this.dicomKey++; // 新增
//
//                 let  currentPath: string ="";
//                 try {
//                   let   deviceType = deviceInfo.deviceType
//                   let  selectedPath:string|null
//                   if(deviceType!="phone"){
//                     currentPath=environment.getUserDownloadDir();
//                     selectedPath= await openSeriesDicomFile(this.dicomSeriesResult,getContext(this),currentPath,this.pixelMapsParams)
//                     await this.curPixelMap()
//                     await this.histogram()
//                   }
//                   else{
//                     selectedPath= await openSeriesDicomFileWithPhone(this.dicomSeriesResult,getContext(this),currentPath,this.pixelMapsParams)
//                     await this.curPixelMap()
//                     await this.histogram()
//                   }
//                   this.currentSeriesPath = currentPath; // 设置当前序列路径
//                   console.log('DICOM序列加载完成，结果:', JSON.stringify(this.dicomSeriesResult));
//
//                   // 检查加载结果
//                   if (this.dicomSeriesResult.series && this.dicomSeriesResult.series.length > 0) {
//                     this.rotation = 0;
//                     this.scaleX = false;
//                     this.scaleY = false;
//                     this.dicomType = DicomType.seriesDicom;
//                     this.currentIndex = 0; // 重置为第一个切片
//                     this.thumbnailState = StateButton.close; // 重置缩略图状态
//                     this.showCTValue = false; // 重置CT值显示状态
//                     this.seriesBrightness = 0; // 亮度调整值（-1.0 ~ 1.0）
//                     this.seriesContrast = 1.0; // 对比度调整值（0.1 ~ 5.0）
//                     this.seriesRotation = 0;
//                     this.revisePixelMapsParams.imagePixelMap = []; // 清空序列修改队列
//                     this.drawState=drawButton.close;
//                     // 更新当前序列路径为实际选择的路径
//                     if (selectedPath) {
//                       this.currentSeriesPath = selectedPath;
//                       console.log('更新当前序列路径:', this.currentSeriesPath);
//                     }
//
//
//                     // 初始化第一张图像的NAPI原始像素数据
//                     console.info('[调试] 序列加载完成，初始化第一张图像的NAPI原始像素数据');
//                     this.pixelData = await myLoadPixelDataByNapi(this.dicomSeriesResult, this.currentIndex);
//                     console.info('[调试] 第一张图像NAPI原始像素数据初始化完成');
//
//                     promptAction.showToast({
//                       message: `成功加载${this.dicomSeriesResult.series.length}个DICOM文件`,
//                       duration: 2000
//                     });
//                     this.pixelMaps = this.dicomSeriesResult.series.map(item => item.pixelMap);
//                   } else {
//                     promptAction.showToast({
//                       message: 'DICOM序列加载失败，未找到有效文件',
//                       duration: 2000
//                     });
//                   }
//                   // ObjectUtil.Assign(this.orginpixelMapsParams.imagePixelMap,this.pixelMapsParams.imagePixelMap)
//                 } catch (error) {
//                   console.error('加载DICOM序列失败:', error);
//                   promptAction.showToast({
//                     message: '加载DICOM序列失败',
//                     duration: 2000
//                   });
//                 }
//
//               });
//
//             }
//             .width('100%')
//             .height(30)
//             .backgroundColor(Color.Transparent)
//             .justifyContent(FlexAlign.Center)
//
//             Button('MPR显示', { type: ButtonType.Normal })
//               .width('66%')
//               .height(30)
//               .borderRadius(8)
//               .backgroundColor(0x4E46B4)
//               .fontSize(12)
//               .margin({ bottom: 2 })
//               .onClick(async () => {
//                 if (!(await this.checkAdjustingMode()) || !(await this.checkSeriesAdjustingMode())) return;
//
//                 // 检查是否有序列数据
//                 if (this.dicomType !== DicomType.seriesDicom || this.dicomSeriesResult.series.length === 0) {
//                   promptAction.showToast({
//                     message: '请先打开DICOM图像序列',
//                     duration: 2000
//                   });
//                   return;
//                 }
//
//                 // 进入MPR模式，默认显示轴状面
//                 this.currentIndex = 0; // 重置为第一个切片
//                 this.generateMPR(0);
//
//                 promptAction.showToast({
//                   message: '已进入MPR模式，请使用工具栏中的MPR按钮',
//                   duration: 3000
//                 });
//               });
//
//             Text('© 2021-2025 郑州大学医学影像与人工智能科研团队 版权所有')
//               .fontSize(9.5)
//               .fontColor(0xFFFFFF)
//               .textAlign(TextAlign.Center)
//               .width('100%')
//               .position({ x: 0, y:'45%' })
//           }
//           .alignItems(HorizontalAlign.Center)
//
//         }
//
//       }
//
//     }
//     .width('100%')
//     .alignItems(HorizontalAlign.Center)
//     //.padding(20)
//     .width('100%')
//     .height('100%')
//     .backgroundColor(Color.Black)
//     .expandSafeArea([SafeAreaType.SYSTEM], [SafeAreaEdge.TOP, SafeAreaEdge.BOTTOM])
//   }
//
// }
