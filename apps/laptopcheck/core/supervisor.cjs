'use strict';
const fs = require('node:fs');
const path = require('node:path');
const crypto = require('node:crypto');
const { spawn } = require('node:child_process');

const activeJobs=new Map(),listeners=new Set();
const isLoad=commands=>commands.some(c=>/^(?:prime95|furmark|cpuz)(?:-manual)?$/i.test(c.name||''));
function ownedLoadCount(){return [...activeJobs.values()].filter(j=>j.load).length;}
function notifyJobs(){for(const fn of listeners)try{fn(ownedLoadCount());}catch{}}
function onOwnedJobsChanged(fn){listeners.add(fn);return()=>listeners.delete(fn);}
async function stopOwnedJobs(){const jobs=[...activeJobs.values()],began=performance.now();for(const j of jobs)j.requestStop();const results=await Promise.all(jobs.map(j=>j.finished));return {verified:results.every(r=>r.cleanupVerified===true),durationSeconds:(performance.now()-began)/1000,jobs:results.map((r,i)=>({id:jobs[i].id,names:jobs[i].names,cleanupVerified:r.cleanupVerified,cancelled:r.cancelled,reason:r.reason}))};}
function durableWrite(file, text) {
  const fd = fs.openSync(file, 'w');
  try { fs.writeFileSync(fd, text); fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
}
function resolveHelper(helperPath) {
  const candidates = [helperPath, process.resourcesPath && path.join(process.resourcesPath, 'native', 'ProcessSupervisor.exe'), path.join(__dirname.replace('app.asar', 'app.asar.unpacked'), '..', 'native-bin', 'ProcessSupervisor.exe')].filter(Boolean);
  const found = candidates.find(candidate => fs.existsSync(candidate));
  if (!found) throw new Error('ProcessSupervisor.exe is missing; reinstall the complete application.');
  return found;
}
async function executeJob(commands, { directory, signal, maxSeconds = 60, mode = 'completion', onEvent, helperPath, readyFile, startupMaxSeconds = 30 } = {}) {
  if (!directory || !Array.isArray(commands) || !commands.length || !Number.isFinite(maxSeconds) || maxSeconds <= 0 || !['duration', 'completion'].includes(mode)) throw new TypeError('Invalid supervisor job options');
  if (mode === 'completion' && commands.length !== 1) throw new TypeError('Completion jobs require one command');
  fs.mkdirSync(directory, { recursive: true });
  const id = crypto.randomUUID();
  const manifestPath = path.join(directory, `job-${id}.json`);
  const stopFile = path.join(directory, `job-${id}.stop`);
  const eventsFile = path.join(directory, `job-${id}.events.jsonl`);
  const normalized = commands.map((command, index) => {
    if (!command.exe || !Array.isArray(command.args) || command.args.some(arg => typeof arg !== 'string')) throw new TypeError('Commands require exe and string args[]');
    const name = command.name || `command-${index}`;
    const safeName = name.replace(/[^a-zA-Z0-9_.-]/g, '_');
    const stdoutFile = command.stdoutFile || path.join(directory, `${safeName}.stdout.txt`);
    const stderrFile = command.stderrFile || path.join(directory, `${safeName}.stderr.txt`);
    for (const file of [stdoutFile, stderrFile]) fs.mkdirSync(path.dirname(file), { recursive: true });
    return { ...command, name, exe: path.resolve(command.exe), cwd: command.cwd || path.dirname(path.resolve(command.exe)), stdoutFile, stderrFile };
  });
  const helper = resolveHelper(helperPath);
  durableWrite(manifestPath, JSON.stringify({ ownerPid: process.pid, maxSeconds, mode, stopFile, eventsFile, commands: normalized, readyFile, startupMaxSeconds }));
  durableWrite(eventsFile, '');
  const events = []; let consumed = 0; let partial = ''; let callbackError;
  function readEvents() {
    const content = fs.readFileSync(eventsFile, 'utf8');
    partial += content.slice(consumed); consumed = content.length;
    const lines = partial.split('\n'); partial = lines.pop();
    for (const line of lines) if (line.trim()) {
      const event = JSON.parse(line); events.push(event);
      try { onEvent?.(event); } catch (error) { callbackError ||= error; requestStop(); }
    }
  }
  function requestStop() { if (!fs.existsSync(stopFile)) durableWrite(stopFile, JSON.stringify({ timestamp: new Date().toISOString() })); }
  if (signal?.aborted) requestStop();
  signal?.addEventListener('abort', requestStop, { once: true });
  // Separate console lifetime: owner death must leave the supervisor time to log verified cleanup.
  const child = spawn(helper, [manifestPath], { windowsHide: true, detached: process.platform === 'win32', stdio: ['ignore', 'ignore', 'pipe'] });
  let stderr = ''; child.stderr.on('data', data => { stderr += data.toString(); });
  const timer = setInterval(() => { try { readEvents(); } catch (error) { callbackError ||= error; requestStop(); } }, 80);
  let outcome,finish;const finished=new Promise(resolve=>{finish=resolve;});activeJobs.set(id,{id,names:normalized.map(c=>c.name),load:isLoad(normalized),requestStop,finished});notifyJobs();
  try {
    const code = await new Promise((resolve, reject) => { child.once('error', reject); child.once('close', (exitCode, exitSignal) => resolve(exitCode ?? (exitSignal ? 1 : 0))); });
    readEvents();
    if (callbackError) throw callbackError;
    const terminal = [...events].reverse().find(event => ['complete', 'cancelled', 'failure'].includes(event.type));
    const success = code === 0 && terminal?.type === 'complete' && terminal.data?.cleanupVerified === true;
    outcome={ events, elapsedSeconds: terminal?.elapsedSeconds ?? 0, actualSeconds:terminal?.data?.actualSeconds??0, code, success, cancelled: terminal?.type === 'cancelled', reason: terminal?.data?.reason || stderr.trim() || (terminal ? '' : 'Supervisor exited without a verified terminal event'), cleanupVerified: terminal?.data?.cleanupVerified === true, manifestPath, eventsFile, stopFile, commands: normalized };return outcome;
  } finally { clearInterval(timer); signal?.removeEventListener('abort', requestStop);activeJobs.delete(id);finish(outcome||{cleanupVerified:false,reason:callbackError?.message||'Supervisor result unavailable'});notifyJobs(); }
}
module.exports = { executeJob, resolveHelper, stopOwnedJobs, ownedLoadCount, onOwnedJobsChanged };
