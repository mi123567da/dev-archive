/**
 * 本地通知工具
 *
 * 注意：此功能仅在 Capacitor Android/iOS 环境下工作。
 * 在浏览器中运行时会静默失败，不会报错。
 */

import type { CapacitorGlobal } from '@capacitor/core';
import type {
  ActionPerformed,
  LocalNotificationSchema,
  LocalNotificationsPlugin,
} from '@capacitor/local-notifications';
import type { UserSettings } from '../types';

let LocalNotifications: LocalNotificationsPlugin | null = null;
let Capacitor: CapacitorGlobal | null = null;

/**
 * 尝试加载 Capacitor 插件（仅在原生环境可用）
 */
async function loadPlugins(): Promise<boolean> {
  if (LocalNotifications && Capacitor) return true;
  try {
    const mod = await import('@capacitor/local-notifications');
    LocalNotifications = mod.LocalNotifications;
    const cap = await import('@capacitor/core');
    Capacitor = cap.Capacitor;
    return true;
  } catch {
    console.log('[通知] 非原生环境，通知功能不可用');
    return false;
  }
}

/**
 * 请求通知权限（Android 13+ 必须）
 */
export async function requestNotificationPermission(): Promise<boolean> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return false;

  try {
    const result = await LocalNotifications.requestPermissions();
    return result.display === 'granted';
  } catch (error) {
    console.error('[通知] 权限请求失败:', error);
    return false;
  }
}

/**
 * 检查通知权限状态
 */
export async function checkNotificationPermission(): Promise<boolean> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return false;

  try {
    const result = await LocalNotifications.checkPermissions();
    return result.display === 'granted';
  } catch {
    return false;
  }
}

/**
 * 安排每日称重提醒
 */
export async function scheduleWeighReminder(settings: UserSettings): Promise<void> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return;

  // 先取消旧的称重提醒
  await cancelWeighReminders();

  const [hours, minutes] = settings.weighReminderTime.split(':').map(Number);

  try {
    await LocalNotifications.schedule({
      notifications: [
        {
          id: 1001,
          title: '⚖️ 称重时间到了',
          body: '别忘了记录今天的体重哦！点击打开 App 记录。',
          schedule: {
            repeats: true,
            every: 'day',
            on: {
              hour: hours,
              minute: minutes,
            },
          },
          extra: {
            type: 'weigh-reminder',
            action: 'open-weight-modal',
          },
        },
      ],
    });
    console.log(`[通知] 称重提醒已设置: ${settings.weighReminderTime}`);
  } catch (error) {
    console.error('[通知] 设置称重提醒失败:', error);
  }
}

/**
 * 取消称重提醒
 */
export async function cancelWeighReminders(): Promise<void> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return;

  try {
    const pending = await LocalNotifications.getPending();
    const weighIds = pending.notifications
      .filter((n) => n.id === 1001)
      .map((n) => n.id);
    if (weighIds.length > 0) {
      await LocalNotifications.cancel({ notifications: [{ id: 1001 }] });
    }
  } catch {
    // 静默处理
  }
}

/**
 * 安排每日喝水提醒
 */
export async function scheduleWaterReminders(settings: UserSettings): Promise<void> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return;

  // 先取消旧的喝水提醒
  await cancelWaterReminders();

  const interval = settings.waterReminderInterval; // 分钟
  if (interval <= 0) return;

  try {
    // 从早上8点到晚上9点，每隔 interval 分钟提醒一次
    const notifications: LocalNotificationSchema[] = [];
    let id = 2001;
    const startHour = 8;
    const endHour = 21;
    const totalMinutes = (endHour - startHour) * 60;
    const count = Math.floor(totalMinutes / interval);

    for (let i = 0; i < count; i++) {
      const minuteOfDay = startHour * 60 + i * interval;
      const hour = Math.floor(minuteOfDay / 60);
      const minute = minuteOfDay % 60;

      notifications.push({
        id: id++,
        title: '💧 该喝水了！',
        body: '保持水分摄入，健康每一天！点击记录喝水。',
        schedule: {
          repeats: true,
          every: 'day',
          on: { hour, minute },
        },
        extra: {
          type: 'water-reminder',
          action: 'open-water-page',
        },
      });
    }

    await LocalNotifications.schedule({ notifications });
    console.log(`[通知] 喝水提醒已设置: 每 ${interval} 分钟 (共 ${notifications.length} 条)`);
  } catch (error) {
    console.error('[通知] 设置喝水提醒失败:', error);
  }
}

/**
 * 取消喝水提醒
 */
export async function cancelWaterReminders(): Promise<void> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return;

  try {
    const pending = await LocalNotifications.getPending();
    const waterIds = pending.notifications
      .filter((n) => n.id >= 2001 && n.id < 3000)
      .map((n) => n.id);
    for (const id of waterIds) {
      await LocalNotifications.cancel({ notifications: [{ id }] });
    }
  } catch {
    // 静默
  }
}

/**
 * 注册通知点击监听
 * @param onWeighReminder 称重提醒点击回调
 * @param onWaterReminder 喝水提醒点击回调
 */
export async function addNotificationListener(
  onWeighReminder: () => void,
  onWaterReminder: () => void
): Promise<void> {
  const loaded = await loadPlugins();
  if (!loaded || !LocalNotifications) return;

  try {
    // 处理点击通知后的操作
    await LocalNotifications.addListener(
      'localNotificationActionPerformed',
      (notification: ActionPerformed) => {
        const type = notification.notification?.extra?.type;
        console.log('[通知] 用户点击了通知:', type);

        if (type === 'weigh-reminder') {
          onWeighReminder();
        } else if (type === 'water-reminder') {
          onWaterReminder();
        }
      }
    );
    console.log('[通知] 通知点击监听已注册');
  } catch (error) {
    console.error('[通知] 注册监听失败:', error);
  }
}

/**
 * 获取平台信息
 */
export async function getPlatform(): Promise<string> {
  try {
    const cap = await import('@capacitor/core');
    return cap.Capacitor.getPlatform();
  } catch {
    return 'web';
  }
}
