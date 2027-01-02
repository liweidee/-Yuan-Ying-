import { spawn } from 'node:child_process';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const bundle = resolve(process.argv[2] ?? '');
if (!process.argv[2]) {
  console.error('用法：node tool/pan_driver_bundle_smoke.mjs <pan-driver/index.js>');
  process.exit(2);
}
const port = 25000 + Math.floor(Math.random() * 20000);
const data = mkdtempSync(join(tmpdir(), 'pan-driver-smoke-'));
const child = spawn(process.execPath, [bundle], {
  cwd: resolve(bundle, '..'),
  env: { ...process.env, PORT: String(port), PAN_DRIVER_DATA: data },
  stdio: ['ignore', 'pipe', 'pipe'],
});
let output = '';
child.stdout.on('data', (chunk) => (output += chunk));
child.stderr.on('data', (chunk) => (output += chunk));
const base = `http://127.0.0.1:${port}`;
let failed = false;
const check = (condition, label) => {
  console.log(`${condition ? 'PASS' : 'FAIL'} ${label}`);
  if (!condition) failed = true;
};

try {
  let up = false;
  for (let i = 0; i < 40 && !up; i++) {
    try {
      const response = await fetch(`${base}/health`);
      up = response.ok;
    } catch {
      await new Promise((resolveWait) => setTimeout(resolveWait, 100));
    }
  }
  check(up, '固定 PORT 上健康检查就绪');
  check(output.includes('1.0.8'), '产物版本为 1.0.8');
  const token = readFileSync(join(data, 'token'), 'utf8').trim();
  check(token.length > 0, '数据目录生成 token');
  const unauthorized = await fetch(`${base}/drives`);
  check(unauthorized.status === 401, '未鉴权接口返回 401');
  const drives = await fetch(`${base}/drives`, {
    headers: { Authorization: `Bearer ${token}` },
  });
  const body = await drives.json();
  check(drives.status === 200 && body.ok === true, 'Bearer 鉴权访问成功');
  check(
    Array.isArray(body.data) && body.data.length === 17,
    '返回 17 家驱动元信息',
  );
} finally {
  child.kill('SIGTERM');
  await Promise.race([
    new Promise((resolveExit) => child.once('exit', resolveExit)),
    new Promise((resolveWait) => setTimeout(resolveWait, 1000)),
  ]);
  if (child.exitCode == null) child.kill('SIGKILL');
  rmSync(data, { recursive: true, force: true });
}

if (failed) process.exit(1);
