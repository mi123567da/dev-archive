import type { HealthRecord, WaterLogEntry, UserSettings } from '../types';

/**
 * 将健康记录导出为 CSV（Excel 兼容，添加 BOM）
 */
export function exportHealthCSV(records: HealthRecord[]): void {
  const headers = ['日期', '体重(kg)', '腰围(cm)', '是否跑步', '跑步距离(km)', '饮食备注', '运动备注'];
  const rows = [...records]
    .sort((a, b) => a.date.localeCompare(b.date))
    .map((r) => [
      r.date,
      String(r.weight),
      String(r.waist),
      r.ranToday ? '是' : '否',
      String(r.runDistance),
      escapeCSVField(r.dietNote),
      escapeCSVField(r.exerciseNote),
    ]);

  const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
  downloadFile('﻿' + csv, '健康记录.csv', 'text/csv;charset=utf-8');
}

/**
 * 将喝水记录导出为 CSV
 */
export function exportWaterCSV(records: WaterLogEntry[]): void {
  const headers = ['日期', '时间', '喝水量(ml)'];
  const rows = [...records]
    .sort((a, b) => {
      const d = a.date.localeCompare(b.date);
      if (d !== 0) return d;
      return a.time.localeCompare(b.time);
    })
    .map((r) => [r.date, r.time, String(r.amount)]);

  const csv = [headers.join(','), ...rows.map((r) => r.join(','))].join('\n');
  downloadFile('﻿' + csv, '喝水记录.csv', 'text/csv;charset=utf-8');
}

/**
 * 导出设置为 JSON
 */
export function exportSettingsJSON(settings: UserSettings): void {
  const json = JSON.stringify(settings, null, 2);
  downloadFile(json, '设置备份.json', 'application/json');
}

/**
 * 转义 CSV 字段（处理逗号和引号）
 */
function escapeCSVField(field: string): string {
  if (!field) return '';
  const escaped = field.replace(/"/g, '""');
  return `"${escaped}"`;
}

/**
 * 触发浏览器下载文件
 */
function downloadFile(content: string, filename: string, mimeType: string): void {
  const blob = new Blob([content], { type: mimeType });
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = filename;
  document.body.appendChild(a);
  a.click();
  document.body.removeChild(a);
  URL.revokeObjectURL(url);
}
