import { useState } from 'react';
import type { HealthRecord } from '../types';
import { getTodayStr } from '../utils/date';
import './WeightModal.css';

interface WeightModalProps {
  open: boolean;
  onClose: () => void;
  onSave: (record: HealthRecord) => void;
  editingRecord?: HealthRecord | null;
}

export default function WeightModal({ open, onClose, onSave, editingRecord }: WeightModalProps) {
  if (!open) return null;

  return (
    <WeightModalForm
      key={editingRecord?.id ?? 'new'}
      onClose={onClose}
      onSave={onSave}
      editingRecord={editingRecord}
    />
  );
}

interface WeightFormState {
  date: string;
  weight: string;
  waist: string;
  dietNote: string;
  exerciseNote: string;
  ranToday: boolean;
  runDistance: string;
}

function getInitialFormState(editingRecord?: HealthRecord | null): WeightFormState {
  if (!editingRecord) {
    return {
      date: getTodayStr(),
      weight: '',
      waist: '',
      dietNote: '',
      exerciseNote: '',
      ranToday: false,
      runDistance: '',
    };
  }

  return {
    date: editingRecord.date,
    weight: String(editingRecord.weight),
    waist: String(editingRecord.waist),
    dietNote: editingRecord.dietNote,
    exerciseNote: editingRecord.exerciseNote,
    ranToday: editingRecord.ranToday,
    runDistance: editingRecord.runDistance > 0 ? String(editingRecord.runDistance) : '',
  };
}

function WeightModalForm({ onClose, onSave, editingRecord }: Omit<WeightModalProps, 'open'>) {
  const initialState = getInitialFormState(editingRecord);
  const [date, setDate] = useState(initialState.date);
  const [weight, setWeight] = useState(initialState.weight);
  const [waist, setWaist] = useState(initialState.waist);
  const [dietNote, setDietNote] = useState(initialState.dietNote);
  const [exerciseNote, setExerciseNote] = useState(initialState.exerciseNote);
  const [ranToday, setRanToday] = useState(initialState.ranToday);
  const [runDistance, setRunDistance] = useState(initialState.runDistance);

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault();
    const w = parseFloat(weight);
    const wa = parseFloat(waist);
    if (isNaN(w) || w <= 0) return;

    const rd = parseFloat(runDistance);

    const record: HealthRecord = {
      id: editingRecord?.id || Date.now().toString(36) + Math.random().toString(36).slice(2, 6),
      date,
      weight: Math.round(w * 10) / 10,
      waist: isNaN(wa) ? 0 : Math.round(wa * 10) / 10,
      dietNote,
      exerciseNote,
      ranToday,
      runDistance: ranToday && !isNaN(rd) ? Math.round(rd * 100) / 100 : 0,
      createdAt: editingRecord?.createdAt || Date.now(),
    };
    onSave(record);
    onClose();
  };

  return (
    <div className="modal-overlay" onClick={onClose}>
      <div className="modal-content" onClick={(e) => e.stopPropagation()}>
        <div className="modal-header">
          <h2>{editingRecord ? '编辑记录' : '添加记录'}</h2>
          <button className="modal-close" onClick={onClose}>✕</button>
        </div>
        <form onSubmit={handleSubmit}>
          <div className="form-group">
            <label>日期</label>
            <input
              type="date"
              value={date}
              onChange={(e) => setDate(e.target.value)}
              max={getTodayStr()}
              required
            />
          </div>
          <div className="form-row">
            <div className="form-group form-group--half">
              <label>体重 (kg) *</label>
              <input
                type="number"
                value={weight}
                onChange={(e) => setWeight(e.target.value)}
                placeholder="例如 70.5"
                step="0.1"
                min="20"
                max="300"
                required
              />
            </div>
            <div className="form-group form-group--half">
              <label>腰围 (cm)</label>
              <input
                type="number"
                value={waist}
                onChange={(e) => setWaist(e.target.value)}
                placeholder="例如 80"
                step="0.1"
                min="30"
                max="200"
              />
            </div>
          </div>

          {/* ===== 跑步记录 ===== */}
          <div className="form-section">
            <label className="form-section__title">🏃 跑步记录</label>
            <div className="run-toggle">
              <button
                type="button"
                className={`run-toggle__btn ${ranToday ? 'run-toggle__btn--yes' : ''}`}
                onClick={() => setRanToday(true)}
              >
                ✅ 今天跑了
              </button>
              <button
                type="button"
                className={`run-toggle__btn ${!ranToday ? 'run-toggle__btn--no' : ''}`}
                onClick={() => { setRanToday(false); setRunDistance(''); }}
              >
                ❌ 今天没跑
              </button>
            </div>
            {ranToday && (
              <div className="form-group" style={{ marginTop: 12 }}>
                <label>跑步距离 (km)</label>
                <input
                  type="number"
                  value={runDistance}
                  onChange={(e) => setRunDistance(e.target.value)}
                  placeholder="例如 5.0"
                  step="0.01"
                  min="0.1"
                  max="100"
                />
              </div>
            )}
          </div>

          <div className="form-group">
            <label>饮食备注</label>
            <textarea
              value={dietNote}
              onChange={(e) => setDietNote(e.target.value)}
              placeholder="今天吃了什么..."
              rows={2}
            />
          </div>
          <div className="form-group">
            <label>运动备注</label>
            <textarea
              value={exerciseNote}
              onChange={(e) => setExerciseNote(e.target.value)}
              placeholder="今天做了什么运动..."
              rows={2}
            />
          </div>
          <button type="submit" className="btn btn-primary btn-block">
            保存记录
          </button>
        </form>
      </div>
    </div>
  );
}
