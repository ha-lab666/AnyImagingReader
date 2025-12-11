import { DicomResult } from "libentry.so";
import { DicomTag } from "./DicomResult";
import { image } from '@kit.ImageKit';

@Observed
export class PatientInfo {
  patientName: string = "";  // 姓名
  patientGender: string = "";  // 性别
  patientId: string = "";  // id
  instanceId: string = "";  // 实例号
  SeriesInstanceUID: string = "";  // 序列实例UID
  tags: DicomTag[] = []; // 新增，兼容DicomResult

  constructor(patientName: string = "", patientGender: string = "", patientId: string = "",
              instanceId: string = "", SeriesInstanceUID: string = "", tags: DicomTag[] = []) {
    this.patientName = patientName;
    this.patientGender = patientGender;
    this.patientId = patientId;
    this.instanceId = instanceId;
    this.SeriesInstanceUID = SeriesInstanceUID;
    this.tags = tags; // 新增
  }
  updateFromResult(result: DicomResult) {
    this.patientName = result.patientName;
    this.patientGender = result.patientGender;
    this.patientId = result.patientId;
    this.instanceId = result.instanceId;
    this.SeriesInstanceUID = result.SeriesInstanceUID;
    this.tags = result.tags; // 新增
    let tags: DicomTag[] = result.tags;
    tags.forEach(item => {
      if (item.tagID == "(0010,0010)") this.patientName = item.tagVal;
      if (item.tagID == "(0010,0020)") this.patientId = item.tagVal;
      if (item.tagID == "(0020,000E)") this.SeriesInstanceUID = item.tagVal;
    });
  }
}
@Observed
export class Params {
  imagePixelMap: PixelMap | undefined;
  originalPixelData: ArrayBuffer | null = null; // 存储原始像素数据
  fileName?: string; // 新增，物理路径
  constructor(imaagePixelMap?: PixelMap | undefined, fileName?: string) {
    this.imagePixelMap = imaagePixelMap??undefined;
    this.fileName = fileName;
  }
}
@Observed
export class PixelMapsParams {
  imagePixelMap: PixelMap[] | undefined;

  constructor(imaagePixelMap?: PixelMap[] | undefined) {
    this.imagePixelMap = imaagePixelMap??undefined;
  }
}

@Observed
export class PixelMapsArrays {
  imagePixelMap:Array< PixelMap>;

  constructor() {
    this.imagePixelMap = new Array();
  }
}