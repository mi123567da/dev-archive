/**
 * 获取今天的日期字符串 "YYYY-MM-DD"
 */
export function getTodayStr(): string {
  const d = new Date();
  return formatDate(d);
}

/**
 * 格式化 Date 为 "YYYY-MM-DD"
 */
export function formatDate(date: Date): string {
  const y = date.getFullYear();
  const m = String(date.getMonth() + 1).padStart(2, '0');
  const day = String(date.getDate()).padStart(2, '0');
  return `${y}-${m}-${day}`;
}

/**
 * 获取最近 N 天的日期数组（包含今天）
 */
export function getRecentDays(n: number): string[] {
  const days: string[] = [];
  const today = new Date();
  for (let i = n - 1; i >= 0; i--) {
    const d = new Date(today);
    d.setDate(d.getDate() - i);
    days.push(formatDate(d));
  }
  return days;
}

/**
 * 格式化日期为更友好的显示
 */
export function formatDateDisplay(dateStr: string): string {
  const parts = dateStr.split('-');
  if (parts.length !== 3) return dateStr;
  return `${parts[1]}月${parts[2]}日`;
}

/**
 * 格式化时间为 "HH:mm"
 */
export function getTimeStr(): string {
  const d = new Date();
  const h = String(d.getHours()).padStart(2, '0');
  const m = String(d.getMinutes()).padStart(2, '0');
  return `${h}:${m}`;
}
