import { execFile } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import path from 'node:path';
import { promisify } from 'node:util';

const runFile = promisify(execFile);
const ownerLabel = 'quota-panel-builder-1117';

export async function activate(context) {
  // Alma cache-busts this entry; also refresh the data module on reactivation.
  const { createPlugin } = await import(`./lib.mjs?t=${Date.now()}`);
  const plugin = await createPlugin(context).activate();
  let panelDirectory = null;
  let disposed = false;

  if (process.platform === 'win32' && process.env.USERPROFILE) {
    const root = path.join(process.env.USERPROFILE, 'Documents', 'Alma', 'alma左侧栏额度显示插件');
    try {
      const control = JSON.parse(await readFile(path.join(root, 'work', 'quota-delivery-control.json'), 'utf8'));
      if (control.ownerLabel === ownerLabel && control.canDeploy === true) {
        const directory = path.join(root, 'outputs', '配额交付', 'builder-1117');
        // Reuse the delivery guard, stop-request handling and helper's mutex.
        // This runs only on plugin activation, not on a Windows startup hook.
        await runFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(directory, 'start.ps1')], { windowsHide: true, timeout: 10000 });
        panelDirectory = directory;
      }
    } catch {
      context.logger?.warn('Quota panel start failed; existing quota commands remain available.');
    }
  }

  return {
    ...plugin,
    async dispose() {
      if (disposed) return;
      disposed = true;
      try {
        if (panelDirectory) {
          await runFile('powershell.exe', ['-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', path.join(panelDirectory, 'stop.ps1')], { windowsHide: true, timeout: 10000 });
        }
      } finally {
        await plugin.dispose();
      }
    },
  };
}

export default activate;
