// ========== 健康记录 ==========
export interface HealthRecord {
  id: string;
  date: string;          // "YYYY-MM-DD"
  weight: number;        // kg
  waist: number;         // cm
  dietNote: string;      // 饮食备注
  exerciseNote: string;  // 运动备注
  ranToday: boolean;     // 是否跑步
  runDistance: number;   // 跑步距离 km
  createdAt: number;     // timestamp
}

// ========== 喝水记录 ==========
export interface WaterRecord {
  date: string;          // "YYYY-MM-DD"
  amount: number;        // ml
}

// ========== 喝水日志（每次喝水记录） ==========
export interface WaterLogEntry {
  id: string;
  date: string;          // "YYYY-MM-DD"
  time: string;          // "HH:mm"
  amount: number;        // ml
}

// ========== 用户设置 ==========
export interface UserSettings {
  height: number;               // cm
  targetWeight: number;         // kg
  dailyWaterGoal: number;       // ml
  dailyRunGoal: number;         // km
  weighReminderTime: string;    // "HH:mm"
  waterReminderInterval: number; // 分钟
}

// ========== 默认设置 ==========
export const DEFAULT_SETTINGS: UserSettings = {
  height: 170,
  targetWeight: 65,
  dailyWaterGoal: 2000,
  dailyRunGoal: 5,
  weighReminderTime: "08:00",
  waterReminderInterval: 60,
};
