import { copyFileSync, mkdirSync, readdirSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
const websiteDir = resolve(__dirname, '..');
const repoRoot = resolve(websiteDir, '..');
const outDir = join(websiteDir, 'public', 'media');
const shotsOutDir = join(outDir, 'shots');

mkdirSync(outDir, { recursive: true });
mkdirSync(shotsOutDir, { recursive: true });

const singleFiles = [
  [join(repoRoot, 'Assets', 'TremorAppIcon.svg'), join(outDir, 'TremorAppIcon.svg')],
  [join(repoRoot, 'Assets', 'TremorIcon.svg'), join(outDir, 'TremorIcon.svg')],
  [join(repoRoot, 'promo', 'assets', 'video-poster.jpg'), join(outDir, 'video-poster.jpg')],
  [join(repoRoot, 'promo', 'tremor-explainer-30s.mp4'), join(outDir, 'tremor-explainer-30s.mp4')],
];

for (const [src, dest] of singleFiles) {
  copyFileSync(src, dest);
}

const shotsSrcDir = join(repoRoot, 'promo', 'assets', 'shots');
for (const entry of readdirSync(shotsSrcDir)) {
  if (entry.endsWith('.png')) {
    copyFileSync(join(shotsSrcDir, entry), join(shotsOutDir, entry));
  }
}

console.log('Synced Tremor media assets to website/public/media');
