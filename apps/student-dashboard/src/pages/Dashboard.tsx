import { useMemo } from 'react';
import { useNavigate } from 'react-router-dom';
import StatCard from '../components/StatCard';
import WeightModal from '../components/WeightModal';
import { useLocalStorage } from '../hooks/useLocalStorage';
import { calculateBMI, getBMICategory } from '../utils/bmi';
import { getTodayStr, getRecentDays, formatDateDisplay } from '../utils/date';
import type { HealthRecord, WaterLogEntry, UserSettings } from '../types';
import { DEFAULT_SETTINGS } from '../types';
import './Dashboard.css';

export default function Dashboard() {
  const navigate = useNavigate();
  const [records, setRecords] = useLocalStorage<HealthRecord[]>('health-records', []);
  const [waterLogs] = useLocalStorage<WaterLogEntry[]>('water-logs', []);
  const [settings] = useLocalStorage<UserSettings>('user-settings', DEFAULT_SETTINGS);
  const [modalOpen, setModalOpen] = useLocalStorage('weight-modal-open', false);

  const today = getTodayStr();

  // 今日数据
  const todayRecord = useMemo(() => {
    return records.find((r) => r.date === today);
  }, [records, today]);

  const todayWater = useMemo(() => {
    return waterLogs
      .filter((w) => w.date === today)
      .reduce((sum, w) => sum + w.amount, 0);
  }, [waterLogs, today]);

  // 最新记录
  const latestRecord = useMemo(() => {
    const sorted = [...records].sort((a, b) => b.date.localeCompare(a.date));
    return sorted[0] || null;
  }, [records]);

  const bmi = latestRecord ? calculateBMI(latestRecord.weight, settings.height) : 0;
  const bmiCategory = getBMICategory(bmi);
  const weightToGoal = latestRecord ? Math.round((latestRecord.weight - settings.targetWeight) * 10) / 10 : 0;
  const weightToGoalText = weightToGoal > 0 ? `还差 ${weightToGoal} kg` : weightToGoal < 0 ? `已低于目标 ${Math.abs(weightToGoal)} kg` : '已达到目标！🎉';

  // 最近 7 天数据
  const recent7Days = useMemo(() => {
    const days = getRecentDays(7);
    return days.map((day) => {
      const record = records.find((r) => r.date === day);
      return { date: day, weight: record?.weight || null };
    });
  }, [records]);

  const waterPercent = Math.min(100, Math.round((todayWater / Math.max(settings.dailyWaterGoal, 1)) * 100));

  // 趋势迷你图数据
  const trendWeights = recent7Days.filter(d => d.weight !== null).map(d => d.weight as number);
  const runStatus = todayRecord?.ranToday ? `${todayRecord.runDistance || '?'} km` : '未跑步';
  const runDistance = todayRecord?.ranToday ? todayRecord.runDistance : 0;
  const runPercent = Math.min(100, Math.round((runDistance / Math.max(settings.dailyRunGoal, 0.1)) * 100));

  return (
    <div className="page dashboard">
      <header className="dashboard-header">
        <div>
          <p className="dashboard-eyebrow">今日记录</p>
          <h1>我的减脂日记</h1>
        </div>
        <p className="dashboard-date">{today}</p>
      </header>

      <section className="dashboard-hero">
        <div className="dashboard-hero__content">
          <span className="dashboard-hero__label">当前体重</span>
          <div className="dashboard-hero__value">
            <span>{latestRecord?.weight ?? '--'}</span>
            <small>kg</small>
          </div>
          <p className="dashboard-hero__note">
            {latestRecord
              ? `${weightToGoalText} · 记录于 ${formatDateDisplay(latestRecord.date)}`
              : '先记录一次体重，首页会自动展示进度。'}
          </p>
          <div className="dashboard-hero__meta" aria-label="当前目标状态">
            <div>
              <span>目标</span>
              <strong>{settings.targetWeight} kg</strong>
            </div>
            <div>
              <span>BMI</span>
              <strong>{bmi || '--'}</strong>
            </div>
            <div>
              <span>饮水</span>
              <strong>{waterPercent}%</strong>
            </div>
          </div>
        </div>
        <button className="dashboard-hero__button" onClick={() => setModalOpen(true)}>
          记录
        </button>
      </section>

      <section className="dashboard-summary" aria-label="今日概览">
        <div className="dashboard-summary__item">
          <span>喝水</span>
          <strong>{waterPercent}%</strong>
          <small>{todayWater} / {settings.dailyWaterGoal} ml</small>
          <div className="dashboard-summary__bar" aria-hidden="true">
            <i style={{ width: `${waterPercent}%` }} />
          </div>
        </div>
        <div className="dashboard-summary__item">
          <span>跑步</span>
          <strong>{runStatus}</strong>
          <small>目标 {settings.dailyRunGoal} km</small>
          <div className="dashboard-summary__bar dashboard-summary__bar--run" aria-hidden="true">
            <i style={{ width: `${runPercent}%` }} />
          </div>
        </div>
        <div className="dashboard-summary__item">
          <span>BMI</span>
          <strong>{bmi || '--'}</strong>
          <small>{bmiCategory.label}</small>
          <div className="dashboard-summary__bar dashboard-summary__bar--bmi" aria-hidden="true">
            <i style={{ width: bmi ? '100%' : '0%' }} />
          </div>
        </div>
      </section>

      {/* 核心数据卡片 */}
      <div className="dashboard-section-title">
        <h2>今日指标</h2>
        <span>{todayRecord ? '已记录' : '待记录'}</span>
      </div>
      <div className="dashboard-grid">
        <StatCard
          title="当前体重"
          value={latestRecord?.weight ?? '--'}
          unit="kg"
          subtitle={latestRecord ? `记录于 ${formatDateDisplay(latestRecord.date)}` : '暂无记录'}
          icon="⚖️"
          color="#4CAF50"
          onClick={() => setModalOpen(true)}
        />
        <StatCard
          title="当前腰围"
          value={latestRecord?.waist || '--'}
          unit="cm"
          subtitle={latestRecord?.waist ? '' : '暂无记录'}
          icon="📏"
          color="#2196F3"
          onClick={() => setModalOpen(true)}
        />
        <StatCard
          title="BMI"
          value={bmi || '--'}
          subtitle={bmiCategory.label}
          icon="💪"
          color={bmiCategory.color || '#4CAF50'}
        />
        <StatCard
          title="距离目标"
          value={latestRecord ? weightToGoalText : '--'}
          subtitle={`目标: ${settings.targetWeight} kg`}
          icon="🎯"
          color="#FF9800"
        />
        <StatCard
          title="今日喝水"
          value={`${todayWater} / ${settings.dailyWaterGoal}`}
          unit="ml"
          subtitle={`完成 ${waterPercent}%`}
          icon="💧"
          color="#42A5F5"
          onClick={() => navigate('/water')}
        />
        <StatCard
          title="今日饮食"
          value={todayRecord?.dietNote || '未记录'}
          subtitle="点击添加记录"
          icon="🍽️"
          color="#9C27B0"
          onClick={() => setModalOpen(true)}
        />
        <StatCard
          title="今日跑步"
          value={todayRecord?.ranToday ? `${todayRecord.runDistance || '?'} km` : '未跑'}
          unit={todayRecord?.ranToday ? '' : ''}
          subtitle={todayRecord?.ranToday
            ? (todayRecord.runDistance >= settings.dailyRunGoal ? '🎉 达成目标！' : `目标: ${settings.dailyRunGoal} km`)
            : `目标: ${settings.dailyRunGoal} km`}
          icon="🏃"
          color={todayRecord?.ranToday ? '#FF6F00' : '#ccc'}
          onClick={() => setModalOpen(true)}
        />
      </div>

      {/* 7天体重趋势迷你图 */}
      {trendWeights.length >= 2 && (
        <div className="mini-trend">
          <h3>📈 最近 7 天体重趋势</h3>
          <div className="mini-trend__chart">
            <MiniTrendChart data={recent7Days} />
          </div>
          <div className="mini-trend__labels">
            {recent7Days.map((d) => (
              <span key={d.date} className="mini-trend__label">
                {formatDateDisplay(d.date)}
              </span>
            ))}
          </div>
        </div>
      )}

      {/* 快捷操作 */}
      <div className="quick-actions">
        <button className="quick-action-btn" onClick={() => setModalOpen(true)}>
          ✏️ 记录今日数据
        </button>
        <button className="quick-action-btn quick-action-btn--water" onClick={() => navigate('/water')}>
          💧 记录喝水
        </button>
      </div>

      {/* 体重输入弹窗 */}
      <WeightModal
        open={modalOpen}
        onClose={() => setModalOpen(false)}
        onSave={(record) => {
          const existing = records.findIndex((r) => r.id === record.id);
          if (existing >= 0) {
            const updated = [...records];
            updated[existing] = record;
            setRecords(updated);
          } else {
            setRecords([...records, record]);
          }
        }}
      />
    </div>
  );
}

/** 简单的 SVG 迷你趋势图 */
function MiniTrendChart({ data }: { data: { date: string; weight: number | null }[] }) {
  const validData = data.filter(d => d.weight !== null);
  if (validData.length < 2) return null;

  const weights = validData.map(d => d.weight as number);
  const min = Math.min(...weights);
  const max = Math.max(...weights);
  const range = max - min || 1;

  const width = 300;
  const height = 80;
  const padding = 8;

  const points = validData.map((d, i) => {
    const x = padding + (i / (validData.length - 1)) * (width - padding * 2);
    const y = height - padding - ((d.weight as number - min) / range) * (height - padding * 2);
    return `${x},${y}`;
  });

  return (
    <svg viewBox={`0 0 ${width} ${height}`} width="100%" height="80" preserveAspectRatio="xMidYMid meet">
      <polyline
        points={points.join(' ')}
        fill="none"
        stroke="#4CAF50"
        strokeWidth="2.5"
        strokeLinecap="round"
        strokeLinejoin="round"
      />
      {validData.map((d, i) => {
        const x = padding + (i / (validData.length - 1)) * (width - padding * 2);
        const y = height - padding - ((d.weight as number - min) / range) * (height - padding * 2);
        return (
          <circle key={d.date} cx={x} cy={y} r="3.5" fill="#4CAF50" stroke="#fff" strokeWidth="1.5" />
        );
      })}
    </svg>
  );
}
