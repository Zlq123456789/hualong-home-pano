import { mkdir, writeFile, stat } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const APP_ROOT = join(__dirname, '..');
const ASSETS_DIR = join(APP_ROOT, 'assets');

const FLOORPLAN_URL =
  'https://panosxml-oss.kujiale.com/PROD/planimage/normal/3FO37DT5RGUC/NMUH26QKTJSEKAABAAAAAAY8/1797816727000_800x800.png';

const FACES = ['f', 'b', 'l', 'r', 'u', 'd'];

const SCENES = [
  {
    id: 'living_room',
    label: '客餐厅 · 客厅',
    baseUrl:
      'https://qhaiservice-cos.kujiale.com/1/2026/12/21/l3d747s41endoy3xtfiuwlxcmlufx75wa4i8_1797828334949.jpg_',
  },
  {
    id: 'dining_hall',
    label: '客餐厅 · 餐边柜',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XTDAUWLOEYLUFX742RIA8_post.jpg_',
  },
  {
    id: 'bathroom_public',
    label: '公卫',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJYIUWIOGGLUFX74GVXA8.0_6000x1000.jpg_',
  },
  {
    id: 'master_bedroom',
    label: '主卧',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJGAUWITPULUFX74AL5A8.0_6000x1000.jpg_',
  },
  {
    id: 'vanity_alcove',
    label: '客餐厅 · 干区洗手台',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XTHAUWJ7DQLUFX74CPPI8.0_6000x1000.jpg_',
  },
  {
    id: 'bathroom_master',
    label: '主卫',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJZQUWIKCKLUFX74DD4A8.0_6000x1000.jpg_',
  },
  {
    id: 'balcony',
    label: '阳台',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJ2IUWLYJCLUFX74DQWA8.0_6000x1000.jpg_',
  },
  {
    id: 'bedroom_south',
    label: '南次卧',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJ5IUWIKCKLUFX74DDPA8.0_6000x1000.jpg_',
  },
  {
    id: 'bedroom_north',
    label: '北次卧',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XJ6QUWLXCMLUFX75UHRQ8.0_6000x1000.jpg_',
  },
  {
    id: 'kitchen',
    label: '厨房',
    baseUrl:
      'https://qhrenderpicoss.kujiale.com/r/2026/12/21/L3D747S41ENDOY3XTEIUWLXCMLUFX75WA2A8.0_6000x1000.jpg_',
  },
];

async function downloadFile(url, destPath) {
  await mkdir(dirname(destPath), { recursive: true });
  const res = await fetch(url);
  if (!res.ok) {
    throw new Error(`HTTP ${res.status} for ${url}`);
  }
  const buf = Buffer.from(await res.arrayBuffer());
  if (buf.length < 1024) {
    throw new Error(`Suspiciously small file (${buf.length} bytes) for ${url}`);
  }
  await writeFile(destPath, buf);
  return { url, destPath, bytes: buf.length };
}

async function runPool(tasks, concurrency = 8) {
  const results = [];
  let idx = 0;
  async function worker() {
    while (idx < tasks.length) {
      const i = idx++;
      results[i] = await tasks[i]();
    }
  }
  await Promise.all(Array.from({ length: Math.min(concurrency, tasks.length) }, worker));
  return results;
}

async function main() {
  const tasks = [
    () => downloadFile(FLOORPLAN_URL, join(ASSETS_DIR, 'floorplan.png')),
  ];

  for (const scene of SCENES) {
    for (const face of FACES) {
      const url = `${scene.baseUrl}${face}`;
      const destPath = join(ASSETS_DIR, 'scenes', scene.id, 'original', `${face}.jpg`);
      tasks.push(() => downloadFile(url, destPath));
    }
  }

  console.log(`Downloading ${tasks.length} assets...`);
  const results = await runPool(tasks, 8);
  const totalBytes = results.reduce((sum, r) => sum + r.bytes, 0);
  console.log(`Done! Downloaded ${results.length} files (${(totalBytes / 1024 / 1024).toFixed(2)} MB).`);

  // Verify every file
  for (const r of results) {
    const info = await stat(r.destPath);
    if (!info.size) {
      throw new Error(`Empty file: ${r.destPath}`);
    }
  }
}

main().catch((err) => {
  console.error('Download failed:', err);
  process.exit(1);
});
