import { Suspense, lazy, useEffect } from 'react';
import { BrowserRouter, Routes, Route, useNavigate } from 'react-router-dom';
import BottomNav from './components/BottomNav';
import { addNotificationListener } from './utils/notifications';

const Dashboard = lazy(() => import('./pages/Dashboard'));
const HealthLog = lazy(() => import('./pages/HealthLog'));
const Water = lazy(() => import('./pages/Water'));
const Charts = lazy(() => import('./pages/Charts'));
const Settings = lazy(() => import('./pages/Settings'));

function NotificationSetup() {
  const navigate = useNavigate();

  useEffect(() => {
    // 设置通知点击监听
    addNotificationListener(
      // 称重提醒 → 回到首页，通过 localStorage 标记打开弹窗
      () => {
        localStorage.setItem('weight-modal-open', 'true');
        navigate('/');
      },
      // 喝水提醒 → 打开喝水页面
      () => {
        navigate('/water');
      }
    );

    // Android 返回键不会退出到桌面时忽略
    // （Capacitor 默认处理返回键）
  }, [navigate]);

  return null;
}

export default function App() {
  return (
    <BrowserRouter>
      <div className="app">
        <NotificationSetup />
        <Suspense fallback={<div className="page page-loading">加载中...</div>}>
          <Routes>
            <Route path="/" element={<Dashboard />} />
            <Route path="/log" element={<HealthLog />} />
            <Route path="/water" element={<Water />} />
            <Route path="/charts" element={<Charts />} />
            <Route path="/settings" element={<Settings />} />
          </Routes>
        </Suspense>
        <BottomNav />
      </div>
    </BrowserRouter>
  );
}
