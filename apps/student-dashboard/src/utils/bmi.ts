/**
 * 计算 BMI
 * BMI = 体重(kg) / (身高(m) * 身高(m))
 */
export function calculateBMI(weight: number, height: number): number {
  if (height <= 0 || weight <= 0) return 0;
  const heightM = height / 100;
  return Math.round((weight / (heightM * heightM)) * 10) / 10;
}

/**
 * 获取 BMI 分类
 */
export function getBMICategory(bmi: number): { label: string; color: string } {
  if (bmi <= 0) return { label: '无数据', color: '#999' };
  if (bmi < 18.5) return { label: '偏瘦', color: '#3498db' };
  if (bmi < 24) return { label: '正常', color: '#2ecc71' };
  if (bmi < 28) return { label: '偏胖', color: '#f39c12' };
  if (bmi < 30) return { label: '肥胖', color: '#e74c3c' };
  return { label: '重度肥胖', color: '#c0392b' };
}
