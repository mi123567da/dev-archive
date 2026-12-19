import { useMemo } from 'react';
import WaterQuickActions from '../components/WaterQuickActions';
import { useLocalStorage } from '../hooks/useLocalStorage';
import { getTodayStr, getTimeStr, formatDateDisplay } from '../utils/date';
import { exportWaterCSV } from '../utils/csv';
import type { WaterLogEntry, UserSettings } from '../types';
import { DEFAULT_SETTINGS } from '../types';
import './Water.css';

export default function Water() {
  const [waterLogs, setWaterLogs] = useLocalStorage<WaterLogEntry[]>('water-logs', []);
  const [settings] = useLocalStorage<UserSettings>('user-settings', DEFAULT_SETTINGS);

  const today = getTodayStr();

  // 今日喝水总量
  const todayTotal = useMemo(() => {
    return waterLogs
      .filter((w) => w.date === today)
      .reduce((sum, w) => sum + w.amount, 0);
  }, [waterLogs, today]);

  const todayLogs = useMemo(() => {
    return waterLogs
      .filter((w) => w.date === today)
      .sort((a, b) => b.time.localeCompare(a.time));
  }, [waterLogs, today]);

  const percent = Math.min(100, Math.round((todayTotal / settings.dailyWaterGoal) * 100));
  const remaining = Math.max(0, settings.dailyWaterGoal - todayTotal);

  const handleAddWater = (amount: number) => {
    const entry: WaterLogEntry = {
      id: Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
      date: today,
      time: getTimeStr(),
      amount,
    };
    setWaterLogs([...waterLogs, entry]);
  };

  const handleDeleteLog = (id: string) => {
    setWaterLogs(waterLogs.filter((w) => w.id !== id));
  };

  const handleExportCSV = () => {
    if (waterLogs.length === 0) {
      alert('没有可导出的喝水记录');
      return;
    }
    exportWaterCSV(waterLogs);
  };

  // 分组显示历史记录
  const historyByDate = useMemo(() => {
    const groups: Record<string, WaterLogEntry[]> = {};
    const sorted = [...waterLogs].sort((a, b) => {
      const d = b.date.localeCompare(a.date);
      if (d !== 0) return d;
      return b.time.localeCompare(a.time);
    });
    for (const log of sorted) {
      if (!groups[log.date]) groups[log.date] = [];
      groups[log.date].push(log);
    }
    return groups;
  }, [waterLogs]);

  return (
    <div className="page water-page">
      <header className="page-header">
        <h1>💧 喝水记录</h1>
        <button className="btn btn-outline btn-sm" onClick={handleExportCSV}>
          📥 导出CSV
        </button>
      </header>

      {/* 今日进度 */}
      <div className="water-progress">
        <div className="water-progress__circle">
          <svg viewBox="0 0 120 120" className="water-circle">
            <circle
              cx="60" cy="60" r="52"
              fill="none"
              stroke="#e3f2fd"
              strokeWidth="10"
            />
            <circle
              cx="60" cy="60" r="52"
              fill="none"
              stroke="#42A5F5"
              strokeWidth="10"
              strokeLinecap="round"
              strokeDasharray={`${(percent / 100) * 327} 327`}
              transform="rotate(-90 60 60)"
              className="water-circle__progress"
            />
          </svg>
          <div className="water-progress__center">
            <span className="water-progress__percent">{percent}%</span>
            <span className="water-progress__text">{todayTotal}ml</span>
          </div>
        </div>
        <div className="water-progress__info">
          <div className="water-info-item">
            <span className="water-info__label">🎯 每日目标</span>
            <span className="water-info__value">{settings.dailyWaterGoal} ml</span>
          </div>
          <div className="water-info-item">
            <span className="water-info__label">
              {remaining > 0 ? '⏳ 还需' : '✅ 已完成'}
            </span>
            <span className="water-info__value">
              {remaining > 0 ? `${remaining} ml` : '太棒了！'}
            </span>
          </div>
        </div>
      </div>

      {/* 快捷加水 */}
      <WaterQuickActions onAdd={handleAddWater} />

      {/* 今日喝水日志 */}
      {todayLogs.length > 0 && (
        <div className="water-today-log">
          <h3>今日记录</h3>
          <div className="water-log-list">
            {todayLogs.map((log) => (
              <div key={log.id} className="water-log-item">
                <span className="water-log__time">{log.time}</span>
                <span className="water-log__amount">+{log.amount}ml</span>
                <button
                  className="btn-icon btn-icon--danger"
                  onClick={() => handleDeleteLog(log.id)}
                >
                  🗑️
                </button>
              </div>
            ))}
          </div>
        </div>
      )}

      {/* 历史记录 */}
      {Object.keys(historyByDate).length > 0 && (
        <div className="water-history">
          <h3>历史记录</h3>
          {Object.entries(historyByDate).map(([date, logs]) => (
            <div key={date} className="water-history-group">
              <div className="water-history__date">
                <span>{formatDateDisplay(date)}</span>
                <span className="water-history__total">{date === today ? '' : `${logs.reduce((s, l) => s + l.amount, 0)}ml`}</span>
              </div>
              <div className="water-log-list">
                {logs.map((log) => (
                  <div key={log.id} className="water-log-item">
                    <span className="water-log__time">{log.time}</span>
                    <span className="water-log__amount">+{log.amount}ml</span>
                  </div>
                ))}
              </div>
            </div>
          ))}
        </div>
      )}
    </div>
  );
}
