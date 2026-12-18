/* 辰光 Agent UI 原型 — 高清 PNG 渲染脚本
 * 用法：node docs/design/ui/tools/screenshot.mjs [outDir]
 * 依赖：Playwright（npx 缓存已含；本脚本从 npx 缓存解析模块路径）
 * 默认输出：docs/design/ui/screenshots/*.png（1440×900 视口，deviceScaleFactor 2）
 */
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createRequire } from 'node:module';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, '..');           // docs/design/ui
const protoDir = path.join(root, 'prototype');
const outDir = process.argv[2] ? path.resolve(process.argv[2]) : path.join(root, 'screenshots');

function resolvePlaywright() {
  const require = createRequire(import.meta.url);
  const candidates = [];
  if (process.env.PLAYWRIGHT_MODULE) candidates.push(process.env.PLAYWRIGHT_MODULE);
  candidates.push('playwright');
  // npx 缓存（Windows / macOS / Linux 常见位置）
  const npxRoots = [
    process.env.LOCALAPPDATA && path.join(process.env.LOCALAPPDATA, 'npm-cache', '_npx'),
    process.env.HOME && path.join(process.env.HOME, '.npm', '_npx'),
  ].filter(Boolean);
  for (const base of npxRoots) {
    if (!fs.existsSync(base)) continue;
    for (const entry of fs.readdirSync(base)) {
      candidates.push(path.join(base, entry, 'node_modules', 'playwright'));
    }
  }
  for (const c of candidates) {
    try { return require(c); } catch { /* 继续尝试下一个 */ }
  }
  throw new Error('未找到 playwright 模块，请先执行 npx playwright --version 或设置 PLAYWRIGHT_MODULE');
}

const { chromium } = resolvePlaywright();

const PAGES = [
  ['login', '01-login'],
  ['dashboard', '02-dashboard'],
  ['agents', '03-agents'],
  ['agent-detail', '04-agent-detail'],
  ['models', '05-models'],
  ['providers', '06-providers'],
  ['prompts', '07-prompts'],
  ['knowledge', '08-knowledge'],
  ['knowledge-detail', '09-knowledge-detail'],
  ['tools', '10-tools'],
  ['conversations', '11-conversations'],
  ['conversation-detail', '12-conversation-detail'],
  ['analytics', '13-analytics'],
  ['system-users', '14-system-users'],
  ['system-roles', '15-system-roles'],
  ['system-permissions', '16-system-permissions'],
  ['system-apikeys', '17-system-apikeys'],
  ['system-audit', '18-system-audit'],
  ['system-alerts', '19-system-alerts'],
  ['system-settings', '20-system-settings'],
  ['profile', '21-profile'],
  ['forbidden', '22-forbidden'],
];

const VIEWPORT = { width: 1440, height: 900 };
const DPR = 2;

async function main() {
  fs.mkdirSync(outDir, { recursive: true });
  const browser = await chromium.launch({ channel: 'chrome' });
  const errors = [];

  for (const [slug, name] of PAGES) {
    const context = await browser.newContext({
      viewport: VIEWPORT,
      deviceScaleFactor: DPR,
      locale: 'zh-CN',
      colorScheme: 'light',
    });
    const page = await context.newPage();
    page.on('pageerror', (e) => errors.push(`${slug}: ${e.message}`));
    page.on('console', (m) => { if (m.type() === 'error') errors.push(`${slug}: ${m.text()}`); });

    const url = pathToFileURL(path.join(protoDir, `${slug}.html`)).href;
    await page.goto(url, { waitUntil: 'load' });
    await page.waitForTimeout(350);

    const outFile = path.join(outDir, `${name}.png`);
    await page.screenshot({ path: outFile, type: 'png' });
    const stat = fs.statSync(outFile);
    console.log(`✓ ${name}.png  (${Math.round(stat.size / 1024)} KB)`);
    await context.close();
  }

  await browser.close();
  if (errors.length) {
    console.error('\n页面脚本错误：');
    errors.forEach((e) => console.error('  - ' + e));
    process.exitCode = 1;
  } else {
    console.log('\n全部页面渲染完成，无脚本错误。');
  }
}

main().catch((e) => { console.error(e); process.exit(1); });
