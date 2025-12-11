import { hilog } from '@kit.PerformanceAnalysisKit';
import { router } from '@kit.ArkUI';
import { DicomTag } from '../model/DicomResult';

@Entry
@Component
export  struct Tags {
  @Prop tags: DicomTag[] = [];

  onPageShow() {
    hilog.info(0x0000, 'DICOM_TAG', "tag 被调用");
    this.tags.forEach((tag: DicomTag) => {
      hilog.info(0x0000, 'DICOM_TAG', `tag1 标签ID: ${tag.tagID}, 描述: ${tag.tagDes}, 值: ${tag.tagVal}`);
    });
    this.tags = AppStorage.get<DicomTag[]>('tags') || [];
    this.tags.forEach((tag: DicomTag) => {
      hilog.info(0x0000, 'DICOM_TAG', `tag2 标签ID: ${tag.tagID}, 描述: ${tag.tagDes}, 值: ${tag.tagVal}`);
    });
  }
  // aboutToAppear() {
  //     // 从AppStorage中获取标签数据
  //     this.tags = AppStorage.get<DicomTag[]>('tags') || [];
  // }

  build() {
    Column() {
      Column(){
        // 标题
        Text('DICOM标签列表')
          .fontSize(16)
          //.margin({ top: 20, bottom: 10 })
          .width('100%')
          .fontWeight(FontWeight.Bold)
          .fontColor('#FFFFFF')
          .textAlign(TextAlign.Center)
          .padding({ top: 16, bottom: 12, left: 16 })

        // 标签列表
        List({ space: 1, initialIndex: 0 }) {
          // 表头
          ListItem() {
            Row({ space: 5 }) {
              Text('标签ID:')
                .width('22%')
                .fontSize(13)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center)

              Text('描述:')
                .width('50%')
                .fontSize(13)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center) // 居中对齐文本内容

              Text('标签值:')
                .width('38%')
                .fontSize(13)
                .fontColor('#FFFFFF')
                .textAlign(TextAlign.Center) // 居中对齐文本内容
            }
            .padding({ left: 16, right: 16, bottom: 8 })
            .width('100%')


            //.padding(10)
          }

          ForEach(this.tags, (item: DicomTag) => {
            ListItem() {
              Row({ space: 5 }) {
                Text(`${item.tagID}`)
                  .width('22%')
                  .fontSize(13)
                  .fontColor('#FFFFFF')
                  .textAlign(TextAlign.Center)
                Text(item.tagDes)
                  .width('50%')
                  .fontSize(13)
                  .fontColor('#FFFFFF')
                  .textAlign(TextAlign.Center)
                Text(item.tagVal)
                  .width('28%')
                  .fontSize(13)
                  .fontColor('#FFFFFF')
                  .textAlign(TextAlign.Center)
              }
              .padding({ left: 16, right: 16, top: 10, bottom: 10 })
              .backgroundColor('#1E1E1E')
              .border({ width: 0.5, color: '#333333' })
              .width('100%')
              // .border({
              //   width: 1,
              //   color: '#EAEBF0',
              //   style: {
              //     left: BorderStyle.Solid,
              //     right: BorderStyle.Solid,
              //     bottom: BorderStyle.Solid  // 添加底部边框
              //   }
              // })
              .padding(10)
            }
          })
        }
        .margin({ top: 1 })
        .listDirection(Axis.Vertical)
        .edgeEffect(EdgeEffect.None)
        .chainAnimation(false)
        .width('100%')
        .layoutWeight(1)


      }
      .backgroundColor('#121212')
      .borderRadius(12)
      .margin({ left: 12, right: 12, top: 16 })
      .padding({ bottom: 12 })
      .width('calc(100% - 24vp)')
      .height(700)



      }.width('100%')
    .height("100%")
    .zIndex(25)
    .backgroundColor('#252525')

  }
}
