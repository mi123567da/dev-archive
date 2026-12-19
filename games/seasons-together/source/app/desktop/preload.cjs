const { contextBridge, ipcRenderer } = require('electron');

// 与 desktop/main.cjs 的 webPreferences.additionalArguments 一一对应。
// public/app.js 的 devToolsAllowed() 读的是 window.seasonsDesktop.buildMode，必须同步可见，
// 否则演示版首帧拿不到壳层版本，F8 开发调试条会被误开放。
const buildMode = (() => {
  try {
    const flag = (process.argv || []).find(arg => String(arg).startsWith('--seasons-build='));
    const value = flag ? String(flag).slice('--seasons-build='.length).toLowerCase() : '';
    return value === 'demo' ? 'demo' : value === 'dev' ? 'dev' : '';
  } catch {
    return '';
  }
})();

contextBridge.exposeInMainWorld('seasonsDesktop', {
  buildMode,
  action: (action, value) => ipcRenderer.invoke('desktop:action', action, value),
  backToLauncher: () => ipcRenderer.invoke('desktop:back'),
  getDirectorToken: () => ipcRenderer.invoke('desktop:directorToken'),
  getInvitationLan: () => ipcRenderer.invoke('desktop:invitationLan'),
  onState: callback => ipcRenderer.on('desktop:state', (_event, value) => callback(value)),
});
