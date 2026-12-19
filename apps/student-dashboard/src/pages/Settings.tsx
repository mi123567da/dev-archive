import { useState } from 'react';
import { useLocalStorage } from '../hooks/useLocalStorage';
import { exportSettingsJSON } from '../utils/csv';
import { scheduleWeighReminder, scheduleWaterReminders, requestNotificationPermission } from '../utils/notifications';
import type { UserSettings } from '../types';
import { DEFAULT_SETTINGS } from '../types';
import './Settings.css';

export default function Settings() {
  const [settings, setSettings] = useLocalStorage<UserSettings>('user-settings', DEFAULT_SETTINGS);
  const [saved, setSaved] = useState(false);

  const [form, setForm] = useState<UserSettings>({ ...settings });

  const handleChange = (field: keyof UserSettings, value: string) => {
    const num = parseFloat(value);
    setForm((prev) => ({ ...prev, [field]: isNaN(num) ? value : num }));
  };

  const handleSave = async () => {
    setSettings(form);
    setSaved(true);
    setTimeout(() => setSaved(false), 2000);

    // 尝试请求通知权限并安排提醒（仅在原生环境生效）
    const granted = await requestNotificationPermission();
    if (granted) {
      await scheduleWeighReminder(form);
      await scheduleWaterReminders(form);
    }
  };

  const handleExport = () => {
    exportSettingsJSON(settings);
  };

  const handleClearAll = () => {
    if (window.confirm('⚠️ 确定要清除所有数据吗？此操作不可恢复！')) {
      localStorage.removeItem('health-records');
      localStorage.removeItem('water-logs');
      localStorage.removeItem('user-settings');
      window.location.reload();
    }
  };

  const handleClearRecords = () => {
    if (window.confirm('确定要清除所有健康记录吗？喝水记录会保留。')) {
      localStorage.removeItem('health-records');
      window.location.reload();
    }
  };

  const handleClearWater = () => {
    if (window.confirm('确定要清除所有喝水记录吗？健康记录会保留。')) {
      localStorage.removeItem('water-logs');
      window.location.reload();
    }
  };

  return (
    <div className="page settings-page">
      <header className="page-header">
        <h1>⚙️ 设置</h1>
        <div className="page-header__actions">
          <button className="btn btn-outline btn-sm" onClick={handleExport}>
            📥 导出设置
          </button>
        </div>
      </header>

      {/* 身体数据 */}
      <section className="settings-section">
        <h3>👤 身体数据</h3>
        <div className="form-group">
          <label>身高 (cm)</label>
          <input
            type="number"
            value={form.height}
            onChange={(e) => handleChange('height', e.target.value)}
            min="100"
            max="250"
          />
        </div>
        <div className="form-group">
          <label>目标体重 (kg)</label>
          <input
            type="number"
            value={form.targetWeight}
            onChange={(e) => handleChange('targetWeight', e.target.value)}
            min="30"
            max="200"
            step="0.1"
          />
        </div>
      </section>

      {/* 跑步设置 */}
      <section className="settings-section">
        <h3>🏃 跑步设置</h3>
        <div className="form-group">
          <label>每日跑步目标 (km)</label>
          <input
            type="number"
            value={form.dailyRunGoal}
            onChange={(e) => handleChange('dailyRunGoal', e.target.value)}
            min="1"
            max="50"
            step="0.5"
          />
        </div>
      </section>

      {/* 喝水设置 */}
      <section className="settings-section">
        <h3>💧 喝水设置</h3>
        <div className="form-group">
          <label>每日喝水目标 (ml)</label>
          <input
            type="number"
            value={form.dailyWaterGoal}
            onChange={(e) => handleChange('dailyWaterGoal', e.target.value)}
            min="500"
            max="10000"
            step="100"
          />
        </div>
      </section>

      {/* 提醒设置 */}
      <section className="settings-section">
        <h3>🔔 提醒设置</h3>
        <div className="settings-hint">
          提醒功能需要 App 打包为 Android APK 后才能使用。在浏览器中提醒不生效。
        </div>
        <div className="form-group">
          <label>每日称重提醒时间</label>
          <input
            type="time"
            value={form.weighReminderTime}
            onChange={(e) => handleChange('weighReminderTime', e.target.value)}
          />
        </div>
        <div className="form-group">
          <label>喝水提醒间隔 (分钟)</label>
          <input
            type="number"
            value={form.waterReminderInterval}
            onChange={(e) => handleChange('waterReminderInterval', e.target.value)}
            min="15"
            max="240"
            step="15"
          />
        </div>
      </section>

      {/* 保存按钮 */}
      <button className="btn btn-primary btn-block" onClick={handleSave}>
        {saved ? '✅ 已保存' : '💾 保存设置'}
      </button>

      {/* 数据管理 */}
      <section className="settings-section settings-section--danger">
        <h3>⚠️ 数据管理</h3>
        <div className="danger-actions">
          <button className="btn btn-outline-danger btn-sm" onClick={handleClearRecords}>
            清除健康记录
          </button>
          <button className="btn btn-outline-danger btn-sm" onClick={handleClearWater}>
            清除喝水记录
          </button>
          <button className="btn btn-danger btn-sm" onClick={handleClearAll}>
            清除全部数据
          </button>
        </div>
      </section>

      <div className="app-info">
        <p>Student Dashboard v1.0</p>
        <p>Vite + React + TypeScript</p>
        <p>数据存储在浏览器 localStorage</p>
      </div>
    </div>
  );
}
