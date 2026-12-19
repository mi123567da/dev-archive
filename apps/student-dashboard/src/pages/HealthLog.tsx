import { useState } from 'react';
import WeightModal from '../components/WeightModal';
import { useLocalStorage } from '../hooks/useLocalStorage';
import { exportHealthCSV } from '../utils/csv';
import { formatDateDisplay } from '../utils/date';
import type { HealthRecord } from '../types';
import './HealthLog.css';

export default function HealthLog() {
  const [records, setRecords] = useLocalStorage<HealthRecord[]>('health-records', []);
  const [modalOpen, setModalOpen] = useState(false);
  const [editingRecord, setEditingRecord] = useState<HealthRecord | null>(null);
  const [filterMonth, setFilterMonth] = useState('');

  // 按日期倒序排列
  const sortedRecords = [...records].sort((a, b) => b.date.localeCompare(a.date));

  // 按月份过滤
  const filteredRecords = filterMonth
    ? sortedRecords.filter((r) => r.date.startsWith(filterMonth))
    : sortedRecords;

  const handleSave = (record: HealthRecord) => {
    const idx = records.findIndex((r) => r.id === record.id);
    if (idx >= 0) {
      const updated = [...records];
      updated[idx] = record;
      setRecords(updated);
    } else {
      setRecords([...records, record]);
    }
    setEditingRecord(null);
  };

  const handleEdit = (record: HealthRecord) => {
    setEditingRecord(record);
    setModalOpen(true);
  };

  const handleDelete = (id: string) => {
    if (window.confirm('确定要删除这条记录吗？')) {
      setRecords(records.filter((r) => r.id !== id));
    }
  };

  const handleAdd = () => {
    setEditingRecord(null);
    setModalOpen(true);
  };

  const handleExportCSV = () => {
    if (filteredRecords.length === 0) {
      alert('没有可导出的记录');
      return;
    }
    exportHealthCSV(filteredRecords);
  };

  // 获取可用月份列表
  const availableMonths = [...new Set(records.map((r) => r.date.slice(0, 7)))].sort().reverse();

  return (
    <div className="page health-log">
      <header className="page-header">
        <h1>📋 健康记录</h1>
        <div className="page-header__actions">
          <button className="btn btn-outline btn-sm" onClick={handleExportCSV}>
            📥 导出CSV
          </button>
          <button className="btn btn-primary btn-sm" onClick={handleAdd}>
            ➕ 添加记录
          </button>
        </div>
      </header>

      {/* 月份过滤 */}
      {availableMonths.length > 0 && (
        <div className="filter-bar">
          <select
            value={filterMonth}
            onChange={(e) => setFilterMonth(e.target.value)}
            className="filter-select"
          >
            <option value="">全部月份</option>
            {availableMonths.map((m) => (
              <option key={m} value={m}>
                {m}
              </option>
            ))}
          </select>
          <span className="filter-count">{filteredRecords.length} 条记录</span>
        </div>
      )}

      {/* 记录列表 */}
      {filteredRecords.length === 0 ? (
        <div className="empty-state">
          <div className="empty-state__icon">📝</div>
          <p>还没有健康记录</p>
          <p className="empty-state__hint">记录一次体重后，这里会显示历史变化。</p>
          <button className="btn btn-primary empty-state__action" onClick={handleAdd}>
            添加第一条记录
          </button>
        </div>
      ) : (
        <div className="record-list">
          {filteredRecords.map((record) => (
            <div key={record.id} className="record-card">
              <div className="record-card__date">
                <span className="record-card__day">{formatDateDisplay(record.date)}</span>
                <span className="record-card__full-date">{record.date}</span>
              </div>
              <div className="record-card__metrics">
                <div className="record-metric">
                  <span className="record-metric__label">体重</span>
                  <span className="record-metric__value">{record.weight} kg</span>
                </div>
                {record.waist > 0 && (
                  <div className="record-metric">
                    <span className="record-metric__label">腰围</span>
                    <span className="record-metric__value">{record.waist} cm</span>
                  </div>
                )}
                {record.ranToday && (
                  <div className="record-metric record-metric--run">
                    <span className="record-metric__label">🏃 跑步</span>
                    <span className="record-metric__value">{record.runDistance || '?'} km</span>
                  </div>
                )}
              </div>
              {(record.dietNote || record.exerciseNote) && (
                <div className="record-card__notes">
                  {record.dietNote && (
                    <div className="record-note">
                      🍽️ {record.dietNote}
                    </div>
                  )}
                  {record.exerciseNote && (
                    <div className="record-note">
                      🏃 {record.exerciseNote}
                    </div>
                  )}
                </div>
              )}
              <div className="record-card__actions">
                <button className="btn-icon" onClick={() => handleEdit(record)} title="编辑">
                  ✏️
                </button>
                <button className="btn-icon btn-icon--danger" onClick={() => handleDelete(record.id)} title="删除">
                  🗑️
                </button>
              </div>
            </div>
          ))}
        </div>
      )}

      {/* 弹窗 */}
      <WeightModal
        open={modalOpen}
        onClose={() => {
          setModalOpen(false);
          setEditingRecord(null);
        }}
        onSave={handleSave}
        editingRecord={editingRecord}
      />
    </div>
  );
}
