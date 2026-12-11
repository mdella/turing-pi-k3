// Clear a stale OpenClaw gateway lock at startup, but only when its holder is provably dead.
// Background: openclaw-discord.md 9.6 / 9.7. OpenClaw 2026.11.x won't reclaim a lock held from another PID namespace,
// so after an unclean pod replacement or container restart the gateway crash-loops until someone runs
// `openclaw gateway recover-lock --confirm`.
//
// A holder counts as dead when either:
//   - it is a different pod and the Kubernetes API says that pod no longer exists (needs the projected token, which
//     only the init container has), or
//   - it is this pod but another PID namespace, i.e. a previous incarnation of this container (kubelet only restarts
//     a container after the old one has exited).
// Every holder must be dead; a same-pod holder must also be last renewed >= MIN_AGE_S ago (extra margin, retried on
// the next restart). For another pod the API answer is the proof: the volume is RWO and the strategy Recreate. Anything unexpected -> do nothing and exit 0, so the
// gateway starts as before (and OpenClawCrashLooping alerts if it then fails).
import { spawnSync } from 'node:child_process';
import { readFileSync, readlinkSync, existsSync } from 'node:fs';
import https from 'node:https';

const MIN_AGE_S = 30;
const TOKEN_DIR = '/var/run/secrets/lock-check';
const log = (m) => console.log(`[lock-recover] ${m}`);

function recoverLock(args) {
  const r = spawnSync('openclaw', ['gateway', 'recover-lock', '--json', ...args], { encoding: 'utf8', timeout: 180000 });
  const out = r.stdout || '';
  const i = out.indexOf('{');
  if (i < 0) throw new Error(`no JSON from recover-lock (exit ${r.status}): ${(r.stderr || '').slice(0, 300)}`);
  return JSON.parse(out.slice(i));
}

function podExists(name) {
  const ns = readFileSync(`${TOKEN_DIR}/namespace`, 'utf8').trim();
  const token = readFileSync(`${TOKEN_DIR}/token`, 'utf8').trim();
  const ca = readFileSync(`${TOKEN_DIR}/ca.crt`);
  return new Promise((resolve, reject) => {
    const req = https.request({
      host: process.env.KUBERNETES_SERVICE_HOST, port: process.env.KUBERNETES_SERVICE_PORT,
      path: `/api/v1/namespaces/${ns}/pods/${encodeURIComponent(name)}`, method: 'GET', ca,
      headers: { Authorization: `Bearer ${token}` }, timeout: 10000,
    }, (res) => {
      res.resume();
      if (res.statusCode === 200) resolve(true);
      else if (res.statusCode === 404) resolve(false);
      else reject(new Error(`API returned ${res.statusCode} for pod ${name}`));
    });
    req.on('timeout', () => req.destroy(new Error('API timeout')));
    req.on('error', reject);
    req.end();
  });
}

async function main() {
  const me = process.env.HOSTNAME;
  const myPidNs = (readlinkSync('/proc/self/ns/pid').match(/\[(\d+)\]/) || [])[1];
  const haveToken = existsSync(`${TOKEN_DIR}/token`);

  const state = recoverLock([]);
  if (!state.present) { log('no gateway lock held, nothing to do'); return; }

  for (const h of state.holders || []) {
    const m = h.match(/holder \d+ at ([a-z0-9.-]+)\/pid-ns (\d+), last renewed (\d+) s ago/);
    if (!m) { log(`unrecognised holder line, leaving the lock alone: ${h}`); return; }
    const [, pod, pidNs, age] = m;
    if (pod === me) {
      if (pidNs === myPidNs) { log('holder is this container, leaving the lock alone'); return; }
      if (Number(age) < MIN_AGE_S) { log(`holder renewed ${age} s ago (< ${MIN_AGE_S}), leaving the lock alone for now`); return; }
      log(`holder is a previous container of this pod (pid-ns ${pidNs}), renewed ${age} s ago: dead`);
    } else {
      if (!haveToken) { log(`holder is pod ${pod}; no API token here to check it, leaving the lock alone`); return; }
      if (await podExists(pod)) { log(`holder pod ${pod} still exists, leaving the lock alone`); return; }
      log(`holder pod ${pod} no longer exists, renewed ${age} s ago: dead`);
    }
  }

  log(`all ${state.holders.length} holders are dead, recovering`);
  const res = recoverLock(['--confirm', state.confirmation]);
  const after = recoverLock([]);
  log(`recover-lock done; lock present now: ${after.present}`);
  if (res && res.error) log(`recover-lock said: ${JSON.stringify(res.error)}`);
}

main().catch((e) => log(`error, leaving the lock alone: ${e.message}`)).finally(() => process.exit(0));
