/**
 * Exercise execution. Student code never runs in the KAIRO page or on a server:
 * it runs in a sandboxed iframe with an opaque origin, no network access, and
 * no access to this page, its storage or its cookies.
 *
 * - HTML/CSS: rendered in the frame. Only KAIRO's own script (matched by a
 *   nonce) may run there; scripts in student HTML are blocked.
 * - JavaScript: runs in a Web Worker inside the frame, so a loop that never
 *   ends can be stopped. There is no page (DOM) in a worker.
 *
 * Phase 3: to use an execution service, write another ExerciseRunner and
 * return it from getRunner() for the languages it supports.
 */
import type { ExerciseDefinition, ExerciseLanguage } from '@/types/learning';

export interface RunResult {
  /** One entry per requirement, in order. */
  passed: boolean[];
  /** Console output (JavaScript only). */
  logs: string[];
  /** Plain-language problem, when the code could not finish. */
  error?: string;
}

export interface ExerciseRunner {
  /** Shown to students, so they know what is running their code. */
  description: string;
  /** `host` is an element the runner may use to show a live preview. */
  run(exercise: ExerciseDefinition, code: string[], host: HTMLElement): Promise<RunResult>;
}

const JS_TIME_LIMIT_MS = 3000;
const FRAME_TIME_LIMIT_MS = 7000;
const MAX_LOG_LINES = 200;

/** Embeds a value in an inline script without allowing it to close the script element. */
const embed = (value: unknown) => JSON.stringify(value).replace(/</g, '\\u003c');

const randomToken = () => Array.from(crypto.getRandomValues(new Uint8Array(12)), (b) => b.toString(16).padStart(2, '0')).join('');

const testList = (exercise: ExerciseDefinition) => exercise.requirements.map((r) => `() => (${r.test})`).join(',\n');

function page(nonce: string, policy: string, head: string, body: string): string {
  return `<!DOCTYPE html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; ${policy}">${head.replace(/<script>/g, `<script nonce="${nonce}">`)}</head><body>${body}</body></html>`;
}

/* ---- HTML and CSS --------------------------------------------------------- */

function webDocument(exercise: ExerciseDefinition, code: string[], token: string): string {
  const source = (language: ExerciseLanguage) =>
    exercise.files.map((file, i) => (file.language === language ? code[i] : '')).join('\n');
  const css = source('css').replace(/<\/style/gi, '<\\/style');
  // The checker sits in <head>, before student HTML, so unclosed tags cannot swallow it.
  const script = `<script>
(() => {
  const $ = (s) => document.querySelector(s);
  const $$ = (s) => [...document.querySelectorAll(s)];
  const css = (s, prop) => { const e = $(s); return e ? getComputedStyle(e).getPropertyValue(prop) : undefined; };
  const declares = (s, test) => { const e = $(s); return !!e && [...document.styleSheets].some((sheet) => [...sheet.cssRules].some((r) => r.selectorText && e.matches(r.selectorText) && test(r.style))); };
  const tests = [${testList(exercise)}];
  document.addEventListener('click', (e) => {
    const link = e.target.closest && e.target.closest('a');
    if (link && !(link.getAttribute('href') || '').startsWith('#')) e.preventDefault();
  });
  document.addEventListener('submit', (e) => e.preventDefault());
  document.addEventListener('DOMContentLoaded', () => {
    const passed = tests.map((t) => { try { return !!t(); } catch { return false; } });
    parent.postMessage({ token: ${embed(token)}, passed, logs: [] }, '*');
  });
})();
</script>`;
  const base = '<style>body{font-family:system-ui,sans-serif;line-height:1.5;margin:16px;color:#17153b}img{max-width:100%}</style>';
  return page(token, `script-src 'nonce-${token}'; style-src 'unsafe-inline'; img-src data:`, `${base}${script}<style>${css}</style>`, source('html'));
}

/* ---- JavaScript ------------------------------------------------------------ */

function workerSource(exercise: ExerciseDefinition, code: string): { source: string; offset: number } {
  const before = `const __send = self.postMessage.bind(self);
const logs = [];
const __show = (v) => { if (typeof v === 'string') return v; try { const j = JSON.stringify(v); return j === undefined ? String(v) : j; } catch { return String(v); } };
const __log = (...args) => { if (logs.length < ${MAX_LOG_LINES}) logs.push(args.map(__show).join(' ')); };
const console = { log: __log, info: __log, warn: __log, error: __log };
try {
(() => {
`;
  const after = `
;const __tests = [${testList(exercise)}];
__send({ passed: __tests.map((t) => { try { return !!t(); } catch { return false; } }), logs });
})();
} catch (e) { __send({ passed: [], logs, error: String((e && e.name ? e.name + ': ' + e.message : e)) }); }`;
  return { source: before + code + after, offset: before.split('\n').length - 1 };
}

function scriptDocument(exercise: ExerciseDefinition, code: string[], token: string): string {
  const student = exercise.files.map((file, i) => (file.language === 'javascript' ? code[i] : '')).join('\n');
  const { source, offset } = workerSource(exercise, student);
  const script = `<script>
(() => {
  const reply = (result) => parent.postMessage({ token: ${embed(token)}, passed: [], logs: [], ...result }, '*');
  try {
    const url = URL.createObjectURL(new Blob([${embed(source)}], { type: 'text/javascript' }));
    const worker = new Worker(url);
    const timer = setTimeout(() => { worker.terminate(); reply({ error: 'Your code ran for too long and was stopped. Check for a loop that never ends.' }); }, ${JS_TIME_LIMIT_MS});
    const finish = (result) => { clearTimeout(timer); worker.terminate(); reply(result); };
    worker.onmessage = (e) => finish(e.data);
    worker.onerror = (e) => {
      const line = e.lineno - ${offset};
      const message = (e.message || 'The code could not be read.').replace(/^Uncaught /, '');
      finish({ error: line > 0 ? message + ' (near line ' + line + ')' : message });
    };
  } catch { reply({ error: 'This browser could not start the JavaScript sandbox.' }); }
})();
</script>`;
  return page(token, `script-src 'nonce-${token}' blob:; worker-src blob:`, script, '');
}

/* ---- Runner ---------------------------------------------------------------- */

export const browserSandboxRunner: ExerciseRunner = {
  description: 'Your code really runs, in an isolated sandbox inside your browser. It is never sent to a server.',
  run(exercise, code, host) {
    return new Promise((resolve) => {
      const token = randomToken();
      const isScript = exercise.language === 'javascript';
      const frame = document.createElement('iframe');
      frame.title = isScript ? 'JavaScript sandbox' : 'Preview of your page';
      frame.setAttribute('sandbox', 'allow-scripts'); // deliberately without allow-same-origin
      frame.referrerPolicy = 'no-referrer';
      frame.hidden = isScript;

      const finish = (result: RunResult) => {
        clearTimeout(timer);
        window.removeEventListener('message', onMessage);
        resolve(result);
      };
      const onMessage = (event: MessageEvent) => {
        if (event.source !== frame.contentWindow) return;
        const data: unknown = event.data;
        if (typeof data !== 'object' || data === null || !('token' in data) || data.token !== token) return;
        const { passed, logs, error } = data as { passed?: unknown; logs?: unknown; error?: unknown };
        const results = Array.isArray(passed) ? passed : [];
        finish({
          passed: exercise.requirements.map((_, i) => results[i] === true),
          logs: Array.isArray(logs) ? logs.map(String) : [],
          error: typeof error === 'string' ? error : undefined,
        });
      };
      const timer = setTimeout(
        () => finish({ passed: exercise.requirements.map(() => false), logs: [], error: 'The sandbox did not respond. Try running your code again.' }),
        FRAME_TIME_LIMIT_MS,
      );

      window.addEventListener('message', onMessage);
      frame.srcdoc = isScript ? scriptDocument(exercise, code, token) : webDocument(exercise, code, token);
      host.replaceChildren(frame);
    });
  },
};

export function getRunner(_language: ExerciseLanguage): ExerciseRunner {
  return browserSandboxRunner;
}
