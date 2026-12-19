// Launched by ui.py in a private temporary directory. stdout carries only the port.
import { resolve } from 'node:path';
import { createService } from '../source/app/server.js';

const host = '127.0.0.1';
const directorToken = process.env.W5_UI_DIRECTOR;
delete process.env.W5_UI_DIRECTOR;
if (!directorToken) process.exit(2);

const service = createService({
  buildMode: 'demo', directorToken, host, port: 0,
  dataFile: resolve('isolated', 'profiles.json'),
  runtimeFile: resolve('isolated', 'runtime.json'),
});
const { address, port } = await service.listen(0, host);
if (address !== host || !port) process.exit(2);

// EOF also fires if the Python parent disappears without normal teardown.
let stopping = false;
async function stop() {
  if (stopping) return;
  stopping = true;
  try {
    await service.close();
    process.exit(0);
  } catch {
    process.exit(3);
  }
}
process.once('SIGINT', stop);
process.once('SIGTERM', stop);
process.stdin.once('end', stop).resume();
process.stdout.write(`${port}\n`);
