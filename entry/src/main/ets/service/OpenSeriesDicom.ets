import { fileUri, picker } from '@kit.CoreFileKit';
import testNapi from 'libentry.so';
import { DicomResult, DicomSeriesItem, DicomSeriesResult } from '../model/DicomResult';
import { image } from '@kit.ImageKit';
import { Params, PatientInfo, PixelMapsParams } from '../model/PatientInfo';
import { BusinessError } from '@kit.BasicServicesKit';
import { Context } from '@kit.AbilityKit';
import { ObjectUtil } from '../util/Object';


//打开dicom文件的业务代码
export async function openSeriesDicomFile(dicomSeriesResult: DicomSeriesResult, context: Context, currentPath: string, pixelMapsParams: PixelMapsParams): Promise<string | null> {
  //配置picker选择信息
  const folderPicker = new picker.DocumentViewPicker(context);
  let documentSelectOptions = new picker.DocumentSelectOptions();
  // 2. 配置选择参数
  const selectOption: picker.DocumentSelectOptions = {
    selectMode: picker.DocumentSelectMode.FOLDER,
    defaultFilePathUri: currentPath,
    fileSuffixFilters: [], // 可选：指定允许选择的文件夹类型
    maxSelectNumber: 1
  };
  
  try {
    // 3. 启动选择器并等待结果
    const uris = await folderPicker.select(selectOption);

    // 移除硬编码路径，使用用户选择的路径
    //  uris[0] = 'storage/Users/currentUser/Download/com.tencent.mqq'  //pad
    //uris[0] = '/storage/Users/currentUser/Download/dicom'   //simulator

    if (uris.length === 0) {
      console.error('未选择文件夹');
      return null;
    }
    //uris[0] = 'storage/Users/currentUser/Download/3000566.000000-NA-03192/'
    const path = new fileUri.FileUri(uris[0]).path;
    console.info(`选择的文件夹路径: ${path}`);

    const apiResult = await testNapi.load_dicom_series(path) as DicomSeriesResult;
    let data: DicomSeriesItem[] = apiResult.series;
    let pixelMaps: image.PixelMap[] = [];

    data.forEach(item => {
      pixelMaps.push(item.pixelMap);
      item.tags.tags.find(tag => {
        if (tag.tagID == "(0010,0010)")
          item.tags.patientName = tag.tagVal;
        if (tag.tagID == "(0010,0020)")
          item.tags.patientId = tag.tagVal;
      });
    });
    
    ObjectUtil.Assign(dicomSeriesResult, apiResult);
    pixelMapsParams.imagePixelMap = pixelMaps;
    
    // 返回选择的文件夹路径
    return path;
  } catch (error) {
    console.error('打开DICOM序列失败:', error);
    return null;
  }
}

export  async function  openSeriesDicomFileWithPhone(dicomSeriesResult:DicomSeriesResult,context:Context,currentPath:string,pixelMapsParams: PixelMapsParams): Promise<string | null> {
  //配置picker选择信息
  const documentSelectOptions = new picker.DocumentSelectOptions();
  documentSelectOptions.maxSelectNumber = 200;
  documentSelectOptions.fileSuffixFilters = ['.dcm'];
  //拉起picker选择文件
  let uris: Array<string> = [];
  const documentViewPicker = new picker.DocumentViewPicker();
  await documentViewPicker.select(documentSelectOptions).then((documentSelectResult: Array<string>) => {
    documentSelectResult.forEach(documentUri=>{
      uris.push(new fileUri.FileUri(documentUri).path)
    })
  }).catch((error: BusinessError) => {
    console.error(`Open The series file failed, error code is [${error.code}], error message is [${error.message}]`);
  })
  const apiResult = await testNapi.load_dicom_series_phone(uris) as DicomSeriesResult;
  let data: DicomSeriesItem[] = apiResult.series;
  let pixelMaps: PixelMap[] = [];
  data.forEach(item => {
    pixelMaps.push(item.pixelMap);
    item.tags.tags.find(tag => {
      if (tag.tagID == "(0010,0010)")
        item.tags.patientName = tag.tagVal;
      if (tag.tagID == "(0010,0020)")
        item.tags.patientId = tag.tagVal;
    })
  });
  ObjectUtil.Assign(dicomSeriesResult, apiResult);
  pixelMapsParams.imagePixelMap = pixelMaps;

  // 新增路径处理逻辑
  let finalPath = uris[0];

  // 检查路径是否以.dcm结尾
  if (finalPath && finalPath.toLowerCase().endsWith('.dcm')) {
    // 找到最后一个路径分隔符的位置
    const lastSeparatorIndex = finalPath.lastIndexOf('/');

    if (lastSeparatorIndex !== -1) {
      // 去掉文件名，只保留目录路径
      finalPath = finalPath.substring(0, lastSeparatorIndex);
    }
  }

  return finalPath; // 返回处理后的路径
}