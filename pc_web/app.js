const SIZE = 128;
const PIXELS = SIZE * SIZE;

const fileInput = document.getElementById("fileInput");
const sendButton = document.getElementById("sendButton");
const target = document.getElementById("target");
const logEl = document.getElementById("log");

const originalCanvas = document.getElementById("originalCanvas");
const recoveredCanvas = document.getElementById("recoveredCanvas");
const diffCanvas = document.getElementById("diffCanvas");
const constellationCanvas = document.getElementById("constellationCanvas");

const berValue = document.getElementById("berValue");
const byteErrors = document.getElementById("byteErrors");
const bitErrors = document.getElementById("bitErrors");
const elapsedValue = document.getElementById("elapsedValue");
const throughputValue = document.getElementById("throughputValue");

let grayscale = null;

function log(message) {
  const time = new Date().toLocaleTimeString();
  logEl.textContent += `[${time}] ${message}\n`;
  logEl.scrollTop = logEl.scrollHeight;
}

function drawGray(canvas, bytes) {
  const ctx = canvas.getContext("2d");
  const image = ctx.createImageData(SIZE, SIZE);

  for (let i = 0; i < bytes.length; i++) {
    const v = bytes[i];
    const o = i * 4;
    image.data[o] = v;
    image.data[o + 1] = v;
    image.data[o + 2] = v;
    image.data[o + 3] = 255;
  }

  ctx.putImageData(image, 0, 0);
}

function drawDiff(original, recovered) {
  const ctx = diffCanvas.getContext("2d");
  const image = ctx.createImageData(SIZE, SIZE);

  for (let i = 0; i < original.length; i++) {
    const d = Math.abs(original[i] - recovered[i]);
    const o = i * 4;
    image.data[o] = d ? 255 : 0;
    image.data[o + 1] = d ? Math.min(255, d * 4) : 0;
    image.data[o + 2] = 0;
    image.data[o + 3] = 255;
  }

  ctx.putImageData(image, 0, 0);
}

function symbolBits(bytes, symbolIndex) {
  const byteIndex = Math.floor(symbolIndex / 4);
  const pairIndex = symbolIndex % 4;
  const shift = pairIndex * 2;

  return {
    iBit: (bytes[byteIndex] >> shift) & 1,
    qBit: (bytes[byteIndex] >> (shift + 1)) & 1
  };
}

function jitter(seed, span) {
  let x = (seed + 1) * 1103515245 + 12345;
  x = (x >>> 16) & 0x7fff;
  return ((x / 0x7fff) - 0.5) * span;
}

function drawConstellation(bytes, recovered) {
  const canvas = constellationCanvas;
  const ctx = canvas.getContext("2d");
  const w = canvas.width;
  const h = canvas.height;
  const cx = w / 2;
  const cy = h / 2;
  const r = 72;

  ctx.clearRect(0, 0, w, h);
  ctx.fillStyle = "#0f172a";
  ctx.fillRect(0, 0, w, h);
  ctx.strokeStyle = "#475569";
  ctx.lineWidth = 1;
  ctx.beginPath();
  ctx.moveTo(cx, 18);
  ctx.lineTo(cx, h - 18);
  ctx.moveTo(18, cy);
  ctx.lineTo(w - 18, cy);
  ctx.stroke();

  const totalSymbols = bytes.length * 4;
  const maxDots = 12000;
  const step = Math.max(1, Math.floor(totalSymbols / maxDots));
  const counts = [0, 0, 0, 0];
  const errorCounts = [0, 0, 0, 0];

  for (let s = 0; s < totalSymbols; s++) {
    const { iBit, qBit } = symbolBits(bytes, s);
    const recoveredBits = symbolBits(recovered, s);
    const symbol = iBit | (qBit << 1);
    counts[symbol]++;
    if (iBit !== recoveredBits.iBit || qBit !== recoveredBits.qBit) {
      errorCounts[symbol]++;
    }
  }

  for (let s = 0; s < totalSymbols; s += step) {
    const { iBit, qBit } = symbolBits(bytes, s);
    const recoveredBits = symbolBits(recovered, s);
    const x = cx + (iBit ? r : -r) + jitter(s, 18);
    const y = cy - (qBit ? r : -r) + jitter(s + 97, 18);
    const ok = iBit === recoveredBits.iBit && qBit === recoveredBits.qBit;

    ctx.fillStyle = ok ? "rgba(56, 189, 248, 0.42)" : "rgba(248, 113, 113, 0.9)";
    ctx.fillRect(x - 1.5, y - 1.5, 3, 3);
  }

  const labels = [
    { text: "00", x: cx - r - 26, y: cy + r + 26, count: counts[0], errors: errorCounts[0] },
    { text: "01", x: cx + r + 12, y: cy + r + 26, count: counts[1], errors: errorCounts[1] },
    { text: "10", x: cx - r - 26, y: cy - r - 18, count: counts[2], errors: errorCounts[2] },
    { text: "11", x: cx + r + 12, y: cy - r - 18, count: counts[3], errors: errorCounts[3] }
  ];

  ctx.fillStyle = "#cbd5e1";
  ctx.font = "12px Segoe UI, Arial";
  ctx.fillText("I", w - 26, cy - 8);
  ctx.fillText("Q", cx + 8, 22);

  for (const label of labels) {
    ctx.fillStyle = label.errors ? "#f87171" : "#cbd5e1";
    ctx.fillText(`${label.text}: ${label.count}`, label.x, label.y);
  }
}

function popcount8(v) {
  v = v - ((v >> 1) & 0x55);
  v = (v & 0x33) + ((v >> 2) & 0x33);
  return (v + (v >> 4)) & 0x0f;
}

function updateMetrics(original, recovered, elapsedMs) {
  let byteErr = 0;
  let bitErr = 0;

  for (let i = 0; i < original.length; i++) {
    const diff = original[i] ^ recovered[i];
    if (diff) byteErr++;
    bitErr += popcount8(diff);
  }

  const ber = bitErr / (original.length * 8);
  const throughputKbps = (original.length * 8) / elapsedMs;

  berValue.textContent = ber.toExponential(3);
  byteErrors.textContent = String(byteErr);
  bitErrors.textContent = String(bitErr);
  elapsedValue.textContent = `${elapsedMs.toFixed(1)} ms`;
  throughputValue.textContent = `${throughputKbps.toFixed(1)} kbps`;
}

async function loadStatus() {
  const res = await fetch("/api/status");
  const status = await res.json();
  target.textContent = `Zynq TCP target: ${status.boardHost}:${status.boardPort}, image ${status.imageWidth}x${status.imageHeight}`;
}

async function imageToGray(file) {
  const bitmap = await createImageBitmap(file);
  const canvas = document.createElement("canvas");
  canvas.width = SIZE;
  canvas.height = SIZE;
  const ctx = canvas.getContext("2d");

  ctx.fillStyle = "#000";
  ctx.fillRect(0, 0, SIZE, SIZE);

  const scale = Math.min(SIZE / bitmap.width, SIZE / bitmap.height);
  const drawW = Math.round(bitmap.width * scale);
  const drawH = Math.round(bitmap.height * scale);
  const dx = Math.floor((SIZE - drawW) / 2);
  const dy = Math.floor((SIZE - drawH) / 2);
  ctx.drawImage(bitmap, dx, dy, drawW, drawH);

  const rgba = ctx.getImageData(0, 0, SIZE, SIZE).data;
  const gray = new Uint8Array(PIXELS);

  for (let i = 0; i < PIXELS; i++) {
    const o = i * 4;
    gray[i] = Math.round(rgba[o] * 0.299 + rgba[o + 1] * 0.587 + rgba[o + 2] * 0.114);
  }

  return gray;
}

fileInput.addEventListener("change", async () => {
  const file = fileInput.files[0];
  if (!file) return;

  try {
    grayscale = await imageToGray(file);
    drawGray(originalCanvas, grayscale);
    drawGray(recoveredCanvas, new Uint8Array(PIXELS));
    drawDiff(grayscale, new Uint8Array(PIXELS));
    drawConstellation(grayscale, grayscale);
    sendButton.disabled = false;
    log(`Loaded ${file.name}, converted to ${SIZE}x${SIZE} grayscale (${PIXELS} bytes).`);
  } catch (err) {
    log(`Image load failed: ${err.message}`);
  }
});

sendButton.addEventListener("click", async () => {
  if (!grayscale) return;

  sendButton.disabled = true;
  log("Sending image payload through Zynq QPSK TCP bridge...");

  try {
    const started = performance.now();
    const res = await fetch("/api/transfer", {
      method: "POST",
      headers: { "Content-Type": "application/octet-stream" },
      body: grayscale
    });

    if (!res.ok) {
      const text = await res.text();
      throw new Error(text);
    }

    const elapsedHeader = Number(res.headers.get("X-QPSK-Elapsed-Ms"));
    const recovered = new Uint8Array(await res.arrayBuffer());
    const elapsedMs = Number.isFinite(elapsedHeader) ? elapsedHeader : performance.now() - started;

    drawGray(recoveredCanvas, recovered);
    drawDiff(grayscale, recovered);
    drawConstellation(grayscale, recovered);
    updateMetrics(grayscale, recovered, elapsedMs);
    log(`Received ${recovered.length} bytes in ${elapsedMs.toFixed(1)} ms.`);
  } catch (err) {
    log(`Transfer failed: ${err.message}`);
  } finally {
    sendButton.disabled = false;
  }
});

loadStatus().catch((err) => log(`Status load failed: ${err.message}`));
