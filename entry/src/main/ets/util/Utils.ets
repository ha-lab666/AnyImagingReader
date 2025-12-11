/*
 * Copyright (c) 2024 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { image } from '@kit.ImageKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { promptAction } from '@kit.ArkUI';

const TAG = 'UTILS';

/**
 * Copy the source image into sandbox.
 * @param src - source image path
 * @param path - sandbox path
 * @returns Promise<string>
 */
export async function copyImg2Sandbox(src: string, path: string): Promise<string> {
  let srcImage = fs.openSync(src, fs.OpenMode.READ_ONLY);
  let destImage = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
  fs.copyFileSync(srcImage.fd, destImage.fd);
  fs.closeSync(srcImage);
  fs.closeSync(destImage);
  return path;
}

/**
 * Save the pixel map into image file.
 * @param pixelMap - pixel map
 * @param path - file path
 * @returns Promise<void>
 */
export function pixelMap2FileJpeg(pixelMap: image.PixelMap | undefined, path: string): Promise<void> {
  const imagePacker = image.createImagePacker();
  let file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
  let packOpts : image.PackingOption = { format: 'image/jpeg', quality: 98 };
  return imagePacker.packToFile(pixelMap, file.fd, packOpts).then(() => {
    hilog.info(0x0000, TAG, 'packToFile succeed!'+path);
    fs.closeSync(file.fd);
  }).catch((error: BusinessError) => {
    hilog.error(0x0000, TAG, 'packToFile failed, error: ' + JSON.stringify(error)+path);
  });
}
export function pixelMap2FilePng(pixelMap: image.PixelMap | undefined, path: string): Promise<void> {
  const imagePacker = image.createImagePacker();
  let file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
  let packOpts : image.PackingOption = { format: 'image/png', quality: 100 };
  return imagePacker.packToFile(pixelMap, file.fd, packOpts).then(() => {
    hilog.info(0x0000, TAG, 'packToFile succeed!'+path);
    fs.closeSync(file.fd);
  }).catch((error: BusinessError) => {
    hilog.error(0x0000, TAG, 'packToFile failed, error: ' + JSON.stringify(error)+path);
  });
}
export function generateRandomString(length: number, pool: string = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789'): string {
  let result = '';
  for (let i = 0; i < length; i++) {
    const randomIndex = Math.floor(Math.random() * pool.length);
    result += pool.charAt(randomIndex);
  }
  return result;
}

export function pixelMap2File(pixelMap: image.PixelMap | undefined, path: string): Promise<void> {
  const imagePacker = image.createImagePacker();
  let file = fs.openSync(path, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE);
  let packOpts : image.PackingOption = { format: 'image/jpeg', quality: 98 };
  return imagePacker.packToFile(pixelMap, file.fd, packOpts).then(() => {
    hilog.info(0x0000, TAG, 'packToFile succeed!');
    fs.closeSync(file.fd);
  }).catch((error: BusinessError) => {
    hilog.error(0x0000, TAG, 'packToFile failed, error: ' + JSON.stringify(error));
  });
}


export function formatDate(dateStr: string): string {
  if(dateStr=="Unknown"){
    return "Unknown";
  }
  if (dateStr && dateStr.length === 8) {
    const year = dateStr.substring(0, 4);
    const month = dateStr.substring(4, 6);
    const day = dateStr.substring(6, 8);
    return `${year}-${month}-${day}`;
  }
  return dateStr;
}

export  function prompt(message:string,duration=2000){
  promptAction.showToast({
    message: message,
    duration: duration
  });
}

export  async function copyPixelMap(pm: PixelMap): Promise<image.PixelMap>{
  const imageInfo: image.ImageInfo = await pm.getImageInfo();
  const buffer: ArrayBuffer = new ArrayBuffer(pm.getPixelBytesNumber());
  // TODO 知识点：通过readPixelsToBuffer实现PixelMap的深拷贝，其中readPixelsToBuffer输出为BGRA_8888
  await pm.readPixelsToBuffer(buffer);
  // TODO 知识点：readPixelsToBuffer输出为BGRA_8888,此处createPixelMap需转为RGBA_8888
  const opts: image.InitializationOptions = {
    editable: true,
    pixelFormat: image.PixelMapFormat.RGBA_8888,
    size: { height: imageInfo.size.height, width: imageInfo.size.width }
  };
  return await image.createPixelMap(buffer, opts);
}
