import {  photoAccessHelper } from '@kit.MediaLibraryKit';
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

@Entry
@Component
struct SaveDialog {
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

      Image(this.pixelMapsArrays.imagePixelMap[0])
        .height(20)
        .width(20)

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
      .margin({bottom:60})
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
      Column(){
        Blank()
      }.height(40)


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
                prompt("已保存至图库")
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
          .margin({top:30})
          .onClick(async ()=>{
            this.controller.close()
          })
      }

    }
    .width('100%')
    .height('70%')
    .position({x:'0%',y:'25%'})
    .padding(10)
    .backgroundColor('black')
  }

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