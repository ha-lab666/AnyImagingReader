import { hilog } from '@kit.PerformanceAnalysisKit';
import testNapi from 'libentry.so';
import { fileUri, picker } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { image } from '@kit.ImageKit';
import {formatDate} from '../util/util'
import { Size } from '@ohos/hypium';
import { DicomResult } from '../model/DicomResult';



@Entry
@Component
struct PreviewScreenPage {
    scroller: Scroller | undefined;

    @State  _pixelMap: image.PixelMap | undefined = undefined;
    @State _histogramPixelMap: image.PixelMap | undefined = undefined;
    @State previewTitle: string = "";
    @State patientName: string = "";
    @State patientGender: string = "";
    @State patientId: string = "";
    @State instanceId: string = "";
    @State patientBirthDate: string = "";
    @State institution: string = "";
    @State manufacturer: string = "";
    @State manufacturerModelName: string = "";
    @State createTime: string = "";
    @State color:Color=Color.White
    @State CTVal:number=0
    @State scaleX:number=2
    @State scaleY:number=2

    build() {
        RelativeContainer() {


            // 底部信息区域
            Column() {
                Column(){
                    Text("文件预览"+this.previewTitle)
                    .fontSize(20)
                    .margin({ bottom: 10 ,top:30})
                    .width(200)
                    .textAlign(TextAlign.Center)
                }
                // 信息卡片
                Column() {
                    Text("病人姓名："+this.patientName)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("病人性别："+this.patientGender)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("病人ID："+this.patientId)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("实例号："+this.instanceId)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("出生日期："+this.patientBirthDate)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("机构："+this.institution)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("制造商："+this.manufacturer)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("制造商型号："+this.manufacturerModelName)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)

                    Text("创建时间："+this.createTime)
                        .fontSize(14)
                        .margin({ bottom: 10 })
                        .width(300)
                        .textAlign(TextAlign.Start)
                }
                .width('100%')
                .backgroundColor($r('app.color.background_ability_preview'))
                .margin(20)
                .padding(20)

                // 打开按钮
                Button($r('app.string.preview_OpenDicom'), { type: ButtonType.Normal })
                    .width(128)
                    .height(48)
                    .backgroundColor($r('app.color.background_button'))
                    .fontColor(Color.White)
                    .fontSize(14)
                    .margin({ top: 20 })
                    .align(Alignment.Center)
                    .onClick(async () => {
                        this.openDicomFile()
                    }
                    )
                Scroll(this.scroller){
                    Column() {
                        Image(this._pixelMap)
                            .width(200)
                            .height(200)
                            .objectFit(ImageFit.Auto)
                            .margin(15)
                            // .onClick((e)=>{
                            //     if(this._pixelMap!=undefined){
                            //         let width=512
                            //         let height=512
                            //         let pixelMap=this._pixelMap
                            //         let histogramData: number[] = new Array(256).fill(0);
                            //         let pixelBytesNumber : number = pixelMap.getPixelBytesNumber();
                            //         let rowBytes : number = pixelMap.getBytesNumberPerRow();
                            //         let density : number = pixelMap.getDensity();
                            //         const buffer = new ArrayBuffer(pixelBytesNumber);
                            //         pixelMap.readPixelsToBuffer(buffer).then(() => {
                            //             console.info('Succeeded in reading image pixel data.');
                            //         }).catch((error : BusinessError) => {
                            //             console.error('Failed to read image pixel data. The error is: ' + error);
                            //         })
                            //         const pixels = new Int8Array(buffer);
                            //         let x=e.x,y=e.y
                            //         x=x/this.scaleX
                            //         y=y/this.scaleY
                            //         x=x*width/100
                            //         y=y*height/100
                            //         x=Math.ceil(x)
                            //         y=Math.ceil(y)
                            //         console.log(`e.x:${e.x} e.y:${e.y}`)
                            //         console.log(`x:${x} y:${y}`)
                            //         let i=y*rowBytes+x*4
                            //         console.log(`${pixels.length} ${rowBytes} ${i} ${y*rowBytes} ${x*4}`)
                            //         this.CTVal=0.299 *pixels[i] +0.539 * pixels[i+1] + 0.114 *pixels[i+2]+pixels[i+3]
                            //         console.log(`CTval:${this.CTVal}`)
                            //     //
                            //     }
                            // })
                        // Text("CT值"+this.CTVal)
                        //     .textAlign(TextAlign.Center)
                        //     .width(300)
                        Image(this._histogramPixelMap)
                            .width(200)
                            .height(200)
                            .objectFit(ImageFit.Auto)
                            .margin(15)
                            .backgroundColor(this.color)
                    }
                    .margin({top:20})
                    .justifyContent(FlexAlign.Center)
                }
                .scrollable(ScrollDirection.Vertical)
                .scrollBarColor(Color.Black)
                .scrollBarWidth(20)
                .scrollBar(BarState.On)
                .width('100%')
                .height(300)
                .padding({top: 10, bottom: 10})

            }
            .width('100%')
            .height('100%')
            .backgroundColor($r('app.color.preview_bg'))

        }
        .width('100%')
        .height('100%')

    }

    progressHistogramData():PixelMap|undefined{
        if(this._pixelMap!=undefined){
            let pixelMap=this._pixelMap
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
                console.log(""+arrayBuffer.byteLength);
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
                    console.log("写入像素成功")
                }).catch(()=>{
                    console.log("写入像素失败")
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
                    console.log("写入像素成功")
                }).catch(()=>{
                    console.log("写入像素失败")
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
                        console.log("写入像素成功")
                    }).catch(()=>{
                        console.log("写入像素失败")
                    })
                }
            }
            this.color=Color.Black
            return histogramPixelMap
        }
        return undefined
    }
    async  openDicomFile(){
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
            this.previewTitle=name
            this._pixelMap = testNapi.load_dicom(path);
            const result = testNapi.load_dicom_message(path) as  DicomResult ;
            this.patientName = result.patientName || "Unknown";
            this.patientGender = result.patientGender || "Unknown";
            this.patientId = result.patientId || "Unknown";
            this.instanceId = result.instanceId || "Unknown";
            // this.patientBirthDate = result.patientBirthDate ? formatDate(result.patientBirthDate) : "Unknown";
            // this.institution = result.institution || "Unknown";
            // this.manufacturer = result.manufacturer || "Unknown";
            // this.manufacturerModelName = result.manufacturerModelName || "Unknown";
            // this.createTime = result.createTime ? formatDate(result.createTime) : "Unknown";
            // this._histogramPixelMap=this.progressHistogramData()
        }).catch((error: BusinessError) => {
            console.error(`Open The file failed, error code is [${error.code}], error message is [${error.message}]`);
        })
    }

}

