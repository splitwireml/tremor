#!/usr/bin/env node
/**
 * Deterministic video renderer for Tremor's 30-second explainer.
 * Supports:
 *   node render.mjs --preview          -> captures 8 keyframe stills to promo/build/preview/
 *   node render.mjs [--fps=60|30]      -> renders full 30.0s MP4 via ffmpeg
 */

import { spawn } from "node:child_process";
import fs from "node:fs";
import http from "node:http";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const REPO_ROOT = path.resolve(__dirname, "../..");
const AUDIO_PATH = path.join(REPO_ROOT, "promo/build/soundtrack.wav");
const PREVIEW_DIR = path.join(REPO_ROOT, "promo/build/preview");
const OUT_MP4 = path.join(REPO_ROOT, "promo/tremor-explainer-30s.mp4");

const DURATION_SEC = 30.0;
const args = process.argv.slice(2);
const isPreview = args.includes("--preview");
const fpsArg = args.find((a) => a.startsWith("--fps="));
const FPS = fpsArg ? Number(fpsArg.split("=")[1]) : 60;
const TOTAL_FRAMES = Math.round(FPS * DURATION_SEC);

const PREVIEW_TIMES = [1.8, 5.8, 11.4, 16.0, 20.0, 22.8, 25.8, 28.5];

const CHROME_CANDIDATES = [
  path.join(os.homedir(), ".cache/puppeteer/chrome-headless-shell/mac_arm-152.0.7977.54/chrome-headless-shell-mac-arm64/chrome-headless-shell"),
  path.join(os.homedir(), ".cache/puppeteer/chrome-headless-shell/mac_arm-131.0.6778.204/chrome-headless-shell-mac-arm64/chrome-headless-shell"),
  "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
];

const MIME_TYPES = {
  ".html": "text/html; charset=utf-8",
  ".js": "application/javascript; charset=utf-8",
  ".css": "text/css; charset=utf-8",
  ".png": "image/png",
  ".jpg": "image/jpeg",
  ".svg": "image/svg+xml",
  ".json": "application/json",
};

function findChromeBinary() {
  for (const p of CHROME_CANDIDATES) {
    if (fs.existsSync(p)) return p;
  }
  throw new Error("No headless Chrome binary found in expected locations.");
}

function startStaticServer() {
  const server = http.createServer((req, res) => {
    const cleanUrl = (req.url || "/").split("?")[0];
    const rel = cleanUrl === "/" ? "/promo/video/scene.html" : cleanUrl;
    const safePath = path.normalize(rel).replace(/^(\.\.[/\\])+/, "");
    const fullPath = path.join(REPO_ROOT, safePath);

    if (!fullPath.startsWith(REPO_ROOT) || !fs.existsSync(fullPath) || fs.statSync(fullPath).isDirectory()) {
      res.writeHead(404);
      res.end("Not found");
      return;
    }

    const ext = path.extname(fullPath).toLowerCase();
    res.writeHead(200, { "Content-Type": MIME_TYPES[ext] || "application/octet-stream" });
    fs.createReadStream(fullPath).pipe(res);
  });

  return new Promise((resolve) => {
    server.listen(0, "127.0.0.1", () => {
      const addr = server.address();
      resolve({ server, port: addr.port });
    });
  });
}

class CDPClient {
  constructor(wsUrl) {
    this.ws = new WebSocket(wsUrl);
    this.nextId = 1;
    this.pending = new Map();
    this.ready = new Promise((resolve, reject) => {
      this.ws.addEventListener("open", resolve, { once: true });
      this.ws.addEventListener("error", reject, { once: true });
    });
    this.ws.addEventListener("message", (evt) => {
      const msg = JSON.parse(evt.data);
      if (msg.id && this.pending.has(msg.id)) {
        const { resolve, reject } = this.pending.get(msg.id);
        this.pending.delete(msg.id);
        if (msg.error) reject(new Error(msg.error.message || JSON.stringify(msg.error)));
        else resolve(msg.result);
      }
    });
  }

  async send(method, params = {}) {
    await this.ready;
    const id = this.nextId++;
    return new Promise((resolve, reject) => {
      this.pending.set(id, { resolve, reject });
      this.ws.send(JSON.stringify({ id, method, params }));
    });
  }

  close() {
    this.ws.close();
  }
}

async function launchHeadlessChrome(chromePath, targetUrl) {
  const userDataDir = `/tmp/tremor-cdp-profile-${process.pid}`;
  fs.mkdirSync(userDataDir, { recursive: true });

  const chromeArgs = [
    "--headless=new",
    "--disable-gpu-sandbox",
    "--no-sandbox",
    "--disable-dev-shm-usage",
    "--disable-background-timer-throttling",
    "--disable-renderer-backgrounding",
    "--window-size=1920,1080",
    "--force-device-scale-factor=1",
    "--hide-scrollbars",
    "--remote-debugging-port=0",
    `--user-data-dir=${userDataDir}`,
    targetUrl,
  ];

  const proc = spawn(chromePath, chromeArgs, { stdio: ["ignore", "pipe", "pipe"] });

  const browserWsUrl = await new Promise((resolve, reject) => {
    let stderrBuf = "";
    const timer = setTimeout(() => reject(new Error(`Chrome DevTools startup timeout:\n${stderrBuf}`)), 15000);
    proc.stderr.on("data", (chunk) => {
      stderrBuf += chunk.toString();
      const match = stderrBuf.match(/DevTools listening on (ws:\/\/[^\s]+)/);
      if (match) {
        clearTimeout(timer);
        resolve(match[1]);
      }
    });
    proc.on("exit", (code) => {
      clearTimeout(timer);
      reject(new Error(`Chrome exited prematurely (${code}):\n${stderrBuf}`));
    });
  });

  const parsed = new URL(browserWsUrl);
  const httpBase = `http://${parsed.host}`;
  let pageWsUrl = null;
  for (let attempt = 0; attempt < 30; attempt++) {
    const res = await fetch(`${httpBase}/json/list`);
    const targets = await res.json();
    const page = targets.find((t) => t.type === "page");
    if (page && page.webSocketDebuggerUrl) {
      pageWsUrl = page.webSocketDebuggerUrl;
      break;
    }
    await new Promise((r) => setTimeout(r, 100));
  }
  if (!pageWsUrl) {
    throw new Error("Could not find CDP page target.");
  }

  return { proc, pageWsUrl, userDataDir };
}

function writeWithBackpressure(stream, buf) {
  if (stream.write(buf)) return Promise.resolve();
  return new Promise((resolve) => stream.once("drain", resolve));
}

async function main() {
  const chromePath = findChromeBinary();
  const { server, port } = await startStaticServer();
  const sceneUrl = `http://127.0.0.1:${port}/promo/video/scene.html`;

  const { proc: chromeProc, pageWsUrl, userDataDir } = await launchHeadlessChrome(chromePath, sceneUrl);
  const cdp = new CDPClient(pageWsUrl);

  try {
    await cdp.send("Page.enable");
    await cdp.send("Runtime.enable");
    await cdp.send("Emulation.setDeviceMetricsOverride", {
      width: 1920,
      height: 1080,
      deviceScaleFactor: 1,
      mobile: false,
    });

    for (let i = 0; i < 150; i++) {
      const check = await cdp.send("Runtime.evaluate", {
        expression: "window.__SCENE_READY === true",
        returnByValue: true,
      });
      if (check.result && check.result.value === true) break;
      await new Promise((r) => setTimeout(r, 100));
    }

    if (isPreview) {
      fs.mkdirSync(PREVIEW_DIR, { recursive: true });
      const t0 = Date.now();
      for (const t of PREVIEW_TIMES) {
        await cdp.send("Runtime.evaluate", { expression: `window.renderAt(${t.toFixed(3)})` });
        const shot = await cdp.send("Page.captureScreenshot", { format: "jpeg", quality: 94 });
        const outFile = path.join(PREVIEW_DIR, `t_${t.toFixed(1).replace(".", "_")}s.jpg`);
        fs.writeFileSync(outFile, Buffer.from(shot.data, "base64"));
      }
      const elapsedMs = Date.now() - t0;
      const msPerFrame = elapsedMs / PREVIEW_TIMES.length;
      console.log(`Captured ${PREVIEW_TIMES.length} preview frames in ${(elapsedMs / 1000).toFixed(2)}s (${msPerFrame.toFixed(1)} ms/frame -> ${(1000 / msPerFrame).toFixed(1)} fps)`);
      return;
    }

    if (!fs.existsSync(AUDIO_PATH)) {
      throw new Error(`Missing audio track: ${AUDIO_PATH}`);
    }

    console.log(`Rendering ${TOTAL_FRAMES} frames at ${FPS} fps -> ${OUT_MP4}`);
    const ffmpegProc = spawn(
      "ffmpeg",
      [
        "-y",
        "-f", "image2pipe",
        "-vcodec", "mjpeg",
        "-framerate", String(FPS),
        "-i", "pipe:0",
        "-i", AUDIO_PATH,
        "-c:v", "libx264",
        "-preset", "fast",
        "-crf", "17",
        "-pix_fmt", "yuv420p",
        "-c:a", "aac",
        "-b:a", "192k",
        "-movflags", "+faststart",
        "-t", String(DURATION_SEC),
        OUT_MP4,
      ],
      { stdio: ["pipe", "inherit", "pipe"] }
    );

    let ffmpegErr = "";
    ffmpegProc.stderr.on("data", (d) => {
      ffmpegErr += d.toString();
    });

    const startTime = Date.now();
    for (let frame = 0; frame < TOTAL_FRAMES; frame++) {
      const t = frame / FPS;
      await cdp.send("Runtime.evaluate", {
        expression: `window.renderAt(${t.toFixed(6)})`,
      });
      const shot = await cdp.send("Page.captureScreenshot", {
        format: "jpeg",
        quality: 94,
      });
      const buf = Buffer.from(shot.data, "base64");
      await writeWithBackpressure(ffmpegProc.stdin, buf);

      if (frame % (FPS * 3) === 0 || frame === TOTAL_FRAMES - 1) {
        const elapsed = ((Date.now() - startTime) / 1000).toFixed(1);
        console.log(`Rendered frame ${frame + 1}/${TOTAL_FRAMES} (t=${t.toFixed(2)}s, ${elapsed}s elapsed)`);
      }
    }

    ffmpegProc.stdin.end();
    const exitCode = await new Promise((resolve) => ffmpegProc.on("close", resolve));
    if (exitCode !== 0) {
      throw new Error(`ffmpeg exited with code ${exitCode}:\n${ffmpegErr}`);
    }

    console.log(`Done! Exported ${OUT_MP4}`);
  } finally {
    cdp.close();
    chromeProc.kill("SIGKILL");
    server.close();
    setTimeout(() => {
      try {
        fs.rmSync(userDataDir, { recursive: true, force: true });
      } catch {}
    }, 150);
  }
}

main().catch((err) => {
  console.error(err);
  process.exit(1);
});
