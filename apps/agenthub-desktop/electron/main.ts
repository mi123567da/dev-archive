import { app, BrowserWindow, dialog, ipcMain, shell } from 'electron'
import { execFileSync, spawn } from 'node:child_process'
import { fileURLToPath } from 'node:url'
import path from 'node:path'
import os from 'node:os'
import { AgentManager } from './agentManager.js'
import { CodexAdapter } from './codexAdapter.js'
import { ConversationRepository } from './conversationRepository.js'
import { configureHermesPlaywright } from './hermesConfig.js'
import { ensureHermesApiEnvironment } from './hermesEnvironment.js'
import { HermesAdapter } from './hermesAdapter.js'
import { approvalResolveSchema, conversationCreateSchema, conversationDeleteSchema, conversationSendSchema, conversationStopSchema, settingsSetSchema } from './ipcSchemas.js'
import { ProcessSupervisor } from './processSupervisor.js'

const __dirname = path.dirname(fileURLToPath(import.meta.url))
let mainWindow: BrowserWindow | null = null
let manager: AgentManager | undefined
let supervisor: ProcessSupervisor | undefined
let hermes: HermesAdapter | undefined
let codex: CodexAdapter | undefined
let hermesHome = path.join(os.homedir(), '.hermes')

function resolveCommand(name: string): string {
  try {
    const output = execFileSync('where.exe', [name], { encoding: 'utf8', windowsHide: true })
    const candidates = output.split(/\r?\n/).filter(Boolean)
    return candidates.find((item) => item.toLowerCase().endsWith('.cmd')) ?? candidates.find((item) => item.toLowerCase().endsWith('.exe')) ?? candidates[0] ?? name
  } catch { return name }
}

function createWindow() {
  const window = new BrowserWindow({
    width: 1280, height: 800, minWidth: 900, minHeight: 600, frame: false,
    backgroundColor: '#f4f7fa', title: 'AgentHub Desktop', autoHideMenuBar: true, show: false,
    webPreferences: { preload: path.join(__dirname, 'preload.js'), contextIsolation: true, nodeIntegration: false, sandbox: true },
  })
  window.once('ready-to-show', () => window.show())
  window.on('closed', () => { if (mainWindow === window) mainWindow = null })
  window.webContents.setWindowOpenHandler(({ url }) => { void shell.openExternal(url); return { action: 'deny' } })
  if (process.env.VITE_DEV_SERVER_URL) void window.loadURL(process.env.VITE_DEV_SERVER_URL)
  else void window.loadFile(path.join(__dirname, '../dist/index.html'))
  mainWindow = window
}

async function initializeAgents() {
  const repository = new ConversationRepository(path.join(app.getPath('userData'), 'agent-data'))
  await repository.load()
  supervisor = new ProcessSupervisor()
  const environment = await ensureHermesApiEnvironment(hermesHome)
  hermes = new HermesAdapter({ apiKey: environment.apiKey, deepSeekConfigured: environment.deepSeekConfigured })
  codex = new CodexAdapter(supervisor, resolveCommand('codex'), app.getVersion())
  manager = new AgentManager(repository)
  manager.register(hermes)
  manager.register(codex)
  codex.on('threadCreated', async ({ conversationId, threadId }) => { await repository.updateConversation(conversationId, { externalId: threadId }) })
  manager.on('event', (event) => mainWindow?.webContents.send('agent:event', event))

  const status = await hermes.checkStatus()
  if (!status.online && environment.apiServerEnabled) supervisor.start('hermes-gateway', resolveCommand('hermes'), ['gateway', 'run'], { cwd: os.homedir() })
}

function requireManager() { if (!manager) throw new Error('AgentManager 尚未初始化'); return manager }
function requireHermes() { if (!hermes) throw new Error('Hermes 尚未初始化'); return hermes }

function registerIpc() {
  ipcMain.handle('window-control', (event, action: 'minimize' | 'maximize' | 'close') => { const window = BrowserWindow.fromWebContents(event.sender); if (!window || !['minimize', 'maximize', 'close'].includes(action)) return false; if (action === 'minimize') window.minimize(); if (action === 'maximize') window.isMaximized() ? window.unmaximize() : window.maximize(); if (action === 'close') window.close(); return true })
  ipcMain.handle('agent:list', () => requireManager().listAgents())
  ipcMain.handle('agent:status', () => requireManager().listAgents())
  ipcMain.handle('conversation:list', (_event, value: unknown) => { const input = (value ?? {}) as { agentId?: 'hermes' | 'codex' }; return requireManager().listConversations(input.agentId) })
  ipcMain.handle('conversation:messages', (_event, value: unknown) => { const input = conversationDeleteSchema.parse(value); return requireManager().listMessages(input.conversationId) })
  ipcMain.handle('conversation:create', (_event, value: unknown) => requireManager().createConversation(conversationCreateSchema.parse(value)))
  ipcMain.handle('conversation:delete', (_event, value: unknown) => requireManager().deleteConversation(conversationDeleteSchema.parse(value).conversationId))
  ipcMain.handle('conversation:send', (_event, value: unknown) => requireManager().send(conversationSendSchema.parse(value)))
  ipcMain.handle('conversation:stop', (_event, value: unknown) => requireManager().stop(conversationStopSchema.parse(value).runId))
  ipcMain.handle('approval:resolve', (_event, value: unknown) => { const input = approvalResolveSchema.parse(value); return requireManager().approve(input.approvalId, input.decision) })
  ipcMain.handle('hermes:model-options', () => requireHermes().getModelOptions())
  ipcMain.handle('hermes:configure-playwright', async () => {
    const localRoot = path.join(process.env.LOCALAPPDATA ?? app.getPath('userData'), 'AgentHub Desktop')
    return configureHermesPlaywright(path.join(hermesHome, 'config.yaml'), { npxCommand: resolveCommand('npx'), profileDirectory: path.join(localRoot, 'playwright-profile'), outputDirectory: path.join(localRoot, 'playwright-output') })
  })
  ipcMain.handle('hermes:restart', async () => { const managed = supervisor?.list().find((item) => item.id === 'hermes-gateway' && item.startedByAgentHub); if (!managed) return { restarted: false, message: 'Hermes 不是由 AgentHub 启动，请手动重启' }; await supervisor?.stop('hermes-gateway'); supervisor?.start('hermes-gateway', resolveCommand('hermes'), ['gateway', 'run'], { cwd: os.homedir() }); return { restarted: true } })
  ipcMain.handle('hermes:open-model-configuration', () => { const command = resolveCommand('hermes').replace(/'/g, "''"); const child = spawn('powershell.exe', ['-NoExit', '-Command', `& '${command}' model`], { detached: true, stdio: 'ignore', windowsHide: false }); child.unref(); return true })
  ipcMain.handle('codex:select-working-directory', async () => { const result = await dialog.showOpenDialog(mainWindow!, { properties: ['openDirectory'] }); return result.canceled ? null : result.filePaths[0] })
  ipcMain.handle('logs:list', () => [...(supervisor?.listLogs() ?? []), ...requireHermes().getLogs()].slice(-500))
  ipcMain.handle('settings:get', () => ({ mockAgents: process.env.AGENTHUB_MOCK_AGENTS === 'true' }))
  ipcMain.handle('settings:set', (_event, value: unknown) => settingsSetSchema.parse(value))
}

const hasSingleInstanceLock = app.requestSingleInstanceLock()
if (!hasSingleInstanceLock) app.quit()
else {
  app.on('second-instance', () => { if (!mainWindow) return; if (mainWindow.isMinimized()) mainWindow.restore(); mainWindow.focus() })
  app.whenReady().then(async () => { registerIpc(); await initializeAgents(); createWindow(); app.on('activate', () => { if (BrowserWindow.getAllWindows().length === 0) createWindow() }) }).catch((error) => { dialog.showErrorBox('AgentHub 启动失败', error instanceof Error ? error.message : String(error)); app.quit() })
}
app.on('before-quit', () => { void manager?.dispose().then(() => supervisor?.dispose()) })
app.on('window-all-closed', () => { if (process.platform !== 'darwin') app.quit() })
