import { image } from "@kit.ImageKit";
@Observed
export class  DicomTag {
  tagID: string;     // 标签ID，如 "(0008,0016)"
  tagDes: string;    // 标签描述，如 "SOP Class UID"
  tagVal: string;    // 标签值，如 "1.2.840.10008.5.1.4.1.1.2"
constructor(tagID: string, tagDes: string, tagVal: string) {
    this.tagID = tagID;
    this.tagDes = tagDes;
    this.tagVal = tagVal;
}
}

// 定义返回值接口
@Observed
export class DicomResult {
  patientName: string;// 姓名
  patientGender: string;// 性别
  patientId: string;  // id
  instanceId: string;  // 实例号
  SeriesInstanceUID: string;  //序列实例UID
  tags: DicomTag[];       // 所有 DICOM 标签的详细信息

  constructor(patientName: string = "", patientGender: string = "", patientId: string = "", 
              instanceId: string = "", SeriesInstanceUID: string = "", tags: DicomTag[] = []) {
    this.patientName = patientName;
    this.patientGender = patientGender;
    this.patientId = patientId;
    this.instanceId = instanceId;
    this.SeriesInstanceUID = SeriesInstanceUID;
    this.tags = tags;
  }
}


@Observed
export class DicomFileResult {
  /** 患者姓名（对应DICOM标签(0010,0010) */
  patientName: string;
  /** 患者性别（对应DICOM标签(0010,0040)） */
  patientGender: string;
  /** 患者ID（对应DICOM标签(0010,0020)） */
  patientId: string;
  /** SOP实例UID（对应DICOM标签(0008,0018)） */
  instanceId: string;
  /** 序列实例UID（对应DICOM标签(0020,000E)） */
  seriesInstanceUID: string;
  /** 完整DICOM标签集合 */
  tags: DicomTag[];

  constructor(patientName: string, patientGender: string, patientId: string,
              instanceId: string, seriesInstanceUID: string, tags: DicomTag[]) {
    this.patientName = patientName;
    this.patientGender = patientGender;
    this.patientId = patientId;
    this.instanceId = instanceId;
    this.seriesInstanceUID = seriesInstanceUID;
    this.tags = tags;
  }
}

/**
 * DICOM序列单文件项
 */
@Observed
export class DicomSeriesItem {
  /** 像素图对象 */
  pixelMap: image.PixelMap ;
  currentSliceOriginalPixelData: ArrayBuffer | null = null; // 存储原始像素数据
  /** 文件标签元数据 */
  tags: DicomResult;
  /** 原始文件名 */
  fileName: string;

  constructor(pixelMap: image.PixelMap, tags: DicomResult, fileName: string) {
    this.pixelMap = pixelMap??undefined;
    this.tags = tags;
    this.fileName = fileName;
  }
}

/**
 * DICOM序列处理结果
 */
@Observed
export class DicomSeriesResult {
  /** 处理是否成功 */
  success: boolean;
  /** 序列总文件数 */
  total: number;
  /** 文件处理结果数组 */
  series: DicomSeriesItem[];

  constructor(success?: boolean, total?: number, series?: DicomSeriesItem[]) {
    this.success = success ?? false;
    this.total = total ?? 0;
    this.series = series ?? [];
  }

}