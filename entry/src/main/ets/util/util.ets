/**
 * 处理日期格式为 yyyy-MM-dd
 * @param dateStr 原始日期字符串
 * @returns 格式化后的日期字符串
 */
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

