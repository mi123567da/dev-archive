import { useMemo, useState } from 'react';
import {
  LineChart, Line, XAxis, YAxis, CartesianGrid, Tooltip,
  BarChart, Bar, ResponsiveContainer, Legend,
} from 'recharts';
import { useLocalStorage } from '../hooks/useLocalStorage';
import { getRecentDays, formatDateDisplay } from '../utils/date';
import type { HealthRecord, WaterLogEntry, UserSettings } from '../types';
import { DEFAULT_SETTINGS } from '../types';
import './Charts.css';

type Period = 7 | 14 | 30;

export default function Charts() {
  const [records] = useLocalStorage<HealthRecord[]>('health-records', []);
  const [waterLogs] = useLocalStorage<WaterLogEntry[]>('water-logs', []);
  const [settings] = useLocalStorage<UserSettings>('user-settings', DEFAULT_SETTINGS);
  const [period, setPeriod] = useState<Period>(7);

  // 体重/腰围趋势数据
  const trendData = useMemo(() => {
    const days = getRecentDays(period);
    return days.map((day) => {
      const record = records.find((r) => r.date === day);
      return {
        date: formatDateDisplay(day),
        fullDate: day,
        体重: record?.weight || null,
        腰围: record?.waist || null,
      };
    });
  }, [records, period]);

  // 喝水完成情况
  const waterData = useMemo(() => {
    const days = getRecentDays(period);
    return days.map((day) => {
      const total = waterLogs
        .filter((w) => w.date === day)
        .reduce((sum, w) => sum + w.amount, 0);
      return {
        date: formatDateDisplay(day),
        fullDate: day,
        喝水量: total,
        目标: settings.dailyWaterGoal,
        完成率: Math.min(100, Math.round((total / Math.max(settings.dailyWaterGoal, 1)) * 100)),
      };
    });
  }, [waterLogs, period, settings.dailyWaterGoal]);

  // 跑步数据
  const runData = useMemo(() => {
    const days = getRecentDays(period);
    return days.map((day) => {
      const record = records.find((r) => r.date === day);
      return {
        date: formatDateDisplay(day),
        fullDate: day,
        跑步距离: record?.ranToday ? record.runDistance : 0,
        目标: settings.dailyRunGoal,
      };
    });
  }, [records, period, settings.dailyRunGoal]);

  const hasRunData = runData.some((d) => d.跑步距离 > 0);

  // 过滤掉全是 null 的数据
  const hasWeightData = trendData.some((d) => d.体重 !== null);
  const hasWaistData = trendData.some((d) => d.腰围 !== null);
  const hasWaterData = waterData.some((d) => d.喝水量 > 0);

  return (
    <div className="page charts-page">
      <header className="page-header">
        <h1>📊 数据图表</h1>
      </header>

      {/* 时间范围选择 */}
      <div className="period-selector">
        {([7, 14, 30] as Period[]).map((p) => (
          <button
            key={p}
            className={`period-btn ${period === p ? 'period-btn--active' : ''}`}
            onClick={() => setPeriod(p)}
          >
            {p} 天
          </button>
        ))}
      </div>

      {/* 体重变化 */}
      <div className="chart-section">
        <h3>⚖️ 体重变化趋势</h3>
        {hasWeightData ? (
          <div className="chart-container">
            <ResponsiveContainer width="100%" height={250}>
              <LineChart data={trendData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#f0f0f0" />
                <XAxis dataKey="date" tick={{ fontSize: 12 }} />
                <YAxis domain={['auto', 'auto']} tick={{ fontSize: 12 }} />
                <Tooltip />
                <Line
                  type="monotone"
                  dataKey="体重"
                  stroke="#4CAF50"
                  strokeWidth={2.5}
                  dot={{ r: 4, fill: '#4CAF50' }}
                  connectNulls
                />
              </LineChart>
            </ResponsiveContainer>
          </div>
        ) : (
          <div className="chart-empty">暂无体重数据</div>
        )}
      </div>

      {/* 腰围变化 */}
      <div className="chart-section">
        <h3>📏 腰围变化趋势</h3>
        {hasWaistData ? (
          <div className="chart-container">
            <ResponsiveContainer width="100%" height={250}>
              <LineChart data={trendData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#f0f0f0" />
                <XAxis dataKey="date" tick={{ fontSize: 12 }} />
                <YAxis domain={['auto', 'auto']} tick={{ fontSize: 12 }} />
                <Tooltip />
                <Line
                  type="monotone"
                  dataKey="腰围"
                  stroke="#FF9800"
                  strokeWidth={2.5}
                  dot={{ r: 4, fill: '#FF9800' }}
                  connectNulls
                />
              </LineChart>
            </ResponsiveContainer>
          </div>
        ) : (
          <div className="chart-empty">暂无腰围数据</div>
        )}
      </div>

      {/* 喝水完成情况 */}
      <div className="chart-section">
        <h3>💧 每日喝水 vs 目标</h3>
        {hasWaterData ? (
          <div className="chart-container">
            <ResponsiveContainer width="100%" height={250}>
              <BarChart data={waterData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#f0f0f0" />
                <XAxis dataKey="date" tick={{ fontSize: 12 }} />
                <YAxis tick={{ fontSize: 12 }} />
                <Tooltip />
                <Legend />
                <Bar dataKey="喝水量" fill="#42A5F5" radius={[6, 6, 0, 0]} />
                <Bar dataKey="目标" fill="#e0e0e0" radius={[6, 6, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        ) : (
          <div className="chart-empty">暂无喝水数据</div>
        )}
      </div>

      {/* 跑步距离 */}
      <div className="chart-section">
        <h3>🏃 每日跑步距离 vs 目标 ({settings.dailyRunGoal}km)</h3>
        {hasRunData ? (
          <div className="chart-container">
            <ResponsiveContainer width="100%" height={250}>
              <BarChart data={runData}>
                <CartesianGrid strokeDasharray="3 3" stroke="#f0f0f0" />
                <XAxis dataKey="date" tick={{ fontSize: 12 }} />
                <YAxis tick={{ fontSize: 12 }} />
                <Tooltip />
                <Legend />
                <Bar dataKey="跑步距离" fill="#FF6F00" radius={[6, 6, 0, 0]} />
                <Bar dataKey="目标" fill="#ffe0b2" radius={[6, 6, 0, 0]} />
              </BarChart>
            </ResponsiveContainer>
          </div>
        ) : (
          <div className="chart-empty">暂无跑步数据，快去跑起来吧！</div>
        )}
      </div>
    </div>
  );
}
