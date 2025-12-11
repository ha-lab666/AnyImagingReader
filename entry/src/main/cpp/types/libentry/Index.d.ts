import { image } from "@kit.ImageKit";

// 定义单个 DICOM 标签的接口
export interface DicomTag {
  tagID: string;     // 标签ID，如 "(0008,0016)"
  tagDes: string;    // 标签描述，如 "SOP Class UID"
  tagVal: string;    // 标签值，如 "1.2.840.10008.5.1.4.1.1.2"
}

// 定义返回值接口
export interface DicomResult {
  patientName: string;// 姓名
  patientGender: string;// 性别
  patientId: string;  // id
  instanceId: string;  // 实例号
  SeriesInstanceUID: string;  //序列实例UID
  tags: DicomTag[];       // 所有 DICOM 标签的详细信息
}

/**
 * DICOM序列单文件项
 */
export interface DicomSeriesItem {
  /** 像素图对象 */
  pixelMap: any; // PixelMap 类型，实际为@kit.ImageKit中的PixelMap
  /** 文件标签元数据 */
  tags: DicomResult;
  /** 原始文件名 */
  fileName: string;
}

/**
 * DICOM序列处理结果
 */
export interface DicomSeriesResult {
  /** 处理是否成功 */
  success: boolean;
  /** 序列总文件数 */
  total: number;
  /** 文件处理结果数组 */
  series: DicomSeriesItem[];
}
// 新增视图类型声明
export const enum MPRViewType {
  AXIAL = 0,
  CORONAL = 1,
  SAGITTAL = 2
}

export const load_dicom_message: (path:string) => DicomResult;
export const load_dicom: (path:string) => any; // PixelMap
export declare const load_dicom_series: (folderPath: string) => DicomSeriesResult;
export declare const load_dicom_series_phone: (folderPath: Array<string>) => DicomSeriesResult;

export interface PixelData {
  width: number;
  height: number;
  pixels: number[];
}
//接口声明
export declare const mprReconstructFromDicomFolder: (path:string, mprType: number,index: number) => image.PixelMap;
export declare const mprReconstructFromPixelMapArray: (pixelMaps: image.PixelMap[], mprType: number,index: number) => image.PixelMap;

export declare const get_pixel_values: (path: string) => PixelData;
