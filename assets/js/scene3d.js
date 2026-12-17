const canvas = document.querySelector('#scene-3d');
const root = document.documentElement;
const reducedMotion = window.matchMedia('(prefers-reduced-motion: reduce)');

const state = {
  width: 0,
  height: 0,
  dpr: 1,
  pointerX: 0,
  pointerY: 0,
  targetX: 0,
  targetY: 0,
  scroll: 0,
  energy: 0.35,
  targetEnergy: 0.35,
  mode: 'embed',
  status: 'idle',
  bursts: [],
  started: performance.now(),
};

const palette = {
  embed: [74, 222, 128],
  extract: [45, 212, 191],
  inspect: [163, 230, 53],
  success: [134, 239, 172],
  error: [252, 165, 165],
};

function makePoints() {
  const points = [];
  const layers = 9;
  const perLayer = 34;
  for (let layer = 0; layer < layers; layer += 1) {
    const z = (layer / (layers - 1) - 0.5) * 2;
    for (let i = 0; i < perLayer; i += 1) {
      const angle = (i / perLayer) * Math.PI * 2 + layer * 0.31;
      const radius = 0.72 + Math.sin(layer * 1.7 + i) * 0.13;
      points.push({
        x: Math.cos(angle) * radius,
        y: Math.sin(angle) * radius * 0.72,
        z,
        size: 0.7 + ((i * 17 + layer * 11) % 10) / 7,
        phase: i * 0.37 + layer,
      });
    }
  }
  for (let i = 0; i < 150; i += 1) {
    points.push({
      x: (Math.random() - 0.5) * 3.4,
      y: (Math.random() - 0.5) * 2.4,
      z: (Math.random() - 0.5) * 2.8,
      size: Math.random() * 1.5 + 0.35,
      phase: Math.random() * Math.PI * 2,
      dust: true,
    });
  }
  return points;
}

const points = makePoints();

function resize() {
  state.dpr = Math.min(window.devicePixelRatio || 1, 2);
  state.width = window.innerWidth;
  state.height = window.innerHeight;
  canvas.width = Math.floor(state.width * state.dpr);
  canvas.height = Math.floor(state.height * state.dpr);
  canvas.style.width = `${state.width}px`;
  canvas.style.height = `${state.height}px`;
}

function rotate(point, ax, ay, az) {
  let { x, y, z } = point;
  let cos = Math.cos(ay);
  let sin = Math.sin(ay);
  [x, z] = [x * cos - z * sin, x * sin + z * cos];
  cos = Math.cos(ax);
  sin = Math.sin(ax);
  [y, z] = [y * cos - z * sin, y * sin + z * cos];
  cos = Math.cos(az);
  sin = Math.sin(az);
  [x, y] = [x * cos - y * sin, x * sin + y * cos];
  return { x, y, z };
}

function project(point, time) {
  const scale = Math.min(state.width, state.height) * (state.width < 720 ? 0.34 : 0.42);
  const centerX = state.width * (state.width < 900 ? 0.5 : 0.72) + state.pointerX * 34;
  const centerY = state.height * 0.42 + state.pointerY * 24 - Math.min(state.scroll * 0.08, 90);
  const perspective = 3.4;
  const depth = perspective / (perspective + point.z);
  const pulse = 1 + Math.sin(time * 0.0016 + point.phase) * 0.018 * state.energy;
  return {
    x: centerX + point.x * scale * depth * pulse,
    y: centerY + point.y * scale * depth * pulse,
    z: point.z,
    depth,
  };
}

function drawGrid(ctx, time, rgb) {
  const horizon = state.height * 0.78;
  ctx.save();
  ctx.strokeStyle = `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, 0.12)`;
  ctx.lineWidth = 1;
  for (let i = -12; i <= 12; i += 1) {
    const spread = i * state.width * 0.09 + state.pointerX * 30;
    ctx.beginPath();
    ctx.moveTo(state.width / 2 + i * 18, horizon);
    ctx.lineTo(state.width / 2 + spread, state.height + 40);
    ctx.stroke();
  }
  for (let i = 0; i < 9; i += 1) {
    const t = ((i / 9 + time * 0.000035 * state.energy) % 1);
    const y = horizon + Math.pow(t, 2.2) * (state.height - horizon + 60);
    ctx.globalAlpha = 0.12 + t * 0.5;
    ctx.beginPath();
    ctx.moveTo(0, y);
    ctx.lineTo(state.width, y);
    ctx.stroke();
  }
  ctx.restore();
}

function drawBursts(ctx, now) {
  state.bursts = state.bursts.filter((burst) => now - burst.start < 1100);
  for (const burst of state.bursts) {
    const age = (now - burst.start) / 1100;
    for (const particle of burst.particles) {
      const x = burst.x + particle.vx * age * 220;
      const y = burst.y + particle.vy * age * 220 + age * age * 70;
      const alpha = Math.max(0, 1 - age);
      ctx.fillStyle = `rgba(${burst.rgb[0]}, ${burst.rgb[1]}, ${burst.rgb[2]}, ${alpha})`;
      ctx.shadowBlur = 18;
      ctx.shadowColor = `rgb(${burst.rgb[0]}, ${burst.rgb[1]}, ${burst.rgb[2]})`;
      ctx.beginPath();
      ctx.arc(x, y, particle.size * (1 - age * 0.45), 0, Math.PI * 2);
      ctx.fill();
    }
  }
  ctx.shadowBlur = 0;
}

function burst(x, y, rgb = palette[state.mode] || palette.embed) {
  if (reducedMotion.matches) return;
  state.bursts.push({
    x,
    y,
    rgb,
    start: performance.now(),
    particles: Array.from({ length: 42 }, () => {
      const angle = Math.random() * Math.PI * 2;
      const speed = 0.25 + Math.random() * 1.15;
      return {
        vx: Math.cos(angle) * speed,
        vy: Math.sin(angle) * speed - 0.25,
        size: 1 + Math.random() * 2.6,
      };
    }),
  });
}

function frame(now) {
  const ctx = canvas.getContext('2d');
  const time = now - state.started;
  state.pointerX += (state.targetX - state.pointerX) * 0.055;
  state.pointerY += (state.targetY - state.pointerY) * 0.055;
  state.energy += (state.targetEnergy - state.energy) * 0.045;

  ctx.setTransform(state.dpr, 0, 0, state.dpr, 0, 0);
  ctx.clearRect(0, 0, state.width, state.height);

  const rgb = palette[state.status] || palette[state.mode] || palette.embed;
  const glow = ctx.createRadialGradient(
    state.width * 0.72,
    state.height * 0.38,
    0,
    state.width * 0.72,
    state.height * 0.38,
    Math.max(state.width, state.height) * 0.62,
  );
  glow.addColorStop(0, `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${0.16 + state.energy * 0.12})`);
  glow.addColorStop(0.45, 'rgba(20, 83, 45, 0.08)');
  glow.addColorStop(1, 'rgba(0, 0, 0, 0)');
  ctx.fillStyle = glow;
  ctx.fillRect(0, 0, state.width, state.height);

  drawGrid(ctx, time, rgb);

  const speed = reducedMotion.matches ? 0.000025 : 0.00016 + state.energy * 0.00022;
  const ax = time * speed * 0.72 + state.pointerY * 0.42;
  const ay = time * speed + state.pointerX * 0.58;
  const az = Math.sin(time * 0.00018) * 0.12;
  const projected = points.map((point) => {
    const rotated = rotate(point, ax, ay, az);
    return { ...project(rotated, time), point };
  }).sort((a, b) => b.z - a.z);

  ctx.lineWidth = 1;
  for (let i = 0; i < projected.length; i += 1) {
    const a = projected[i];
    if (a.point.dust) continue;
    const b = projected[(i + 34) % projected.length];
    if (!b || b.point.dust) continue;
    const distance = Math.hypot(a.x - b.x, a.y - b.y);
    if (distance > 190) continue;
    ctx.strokeStyle = `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${0.035 + a.depth * 0.075})`;
    ctx.beginPath();
    ctx.moveTo(a.x, a.y);
    ctx.lineTo(b.x, b.y);
    ctx.stroke();
  }

  for (const item of projected) {
    const radius = item.point.size * item.depth * (item.point.dust ? 1 : 1.7);
    const alpha = item.point.dust ? 0.16 + item.depth * 0.25 : 0.28 + item.depth * 0.62;
    ctx.fillStyle = `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, ${alpha})`;
    ctx.shadowBlur = item.point.dust ? 5 : 16;
    ctx.shadowColor = `rgba(${rgb[0]}, ${rgb[1]}, ${rgb[2]}, 0.85)`;
    ctx.beginPath();
    ctx.arc(item.x, item.y, radius, 0, Math.PI * 2);
    ctx.fill();

    if (!item.point.dust && item.depth > 0.92) {
      ctx.fillStyle = 'rgba(255,255,255,0.82)';
      ctx.beginPath();
      ctx.arc(item.x - radius * 0.28, item.y - radius * 0.3, Math.max(0.45, radius * 0.24), 0, Math.PI * 2);
      ctx.fill();
    }
  }
  ctx.shadowBlur = 0;
  drawBursts(ctx, now);

  if (!document.hidden) requestAnimationFrame(frame);
}

function setPointer(clientX, clientY) {
  state.targetX = clientX / Math.max(state.width, 1) - 0.5;
  state.targetY = clientY / Math.max(state.height, 1) - 0.5;
  root.style.setProperty('--pointer-x', `${clientX}px`);
  root.style.setProperty('--pointer-y', `${clientY}px`);
  root.style.setProperty('--tilt-x', `${state.targetY * -5}deg`);
  root.style.setProperty('--tilt-y', `${state.targetX * 7}deg`);
}

window.addEventListener('pointermove', (event) => setPointer(event.clientX, event.clientY), { passive: true });
window.addEventListener('pointerdown', (event) => {
  setPointer(event.clientX, event.clientY);
  state.targetEnergy = Math.min(1.25, state.targetEnergy + 0.28);
  burst(event.clientX, event.clientY);
  window.setTimeout(() => { state.targetEnergy = state.status === 'running' ? 1.15 : 0.38; }, 650);
}, { passive: true });
window.addEventListener('scroll', () => {
  state.scroll = window.scrollY;
  root.style.setProperty('--scroll-depth', `${Math.min(window.scrollY / 900, 1)}`);
}, { passive: true });
window.addEventListener('resize', resize);
document.addEventListener('visibilitychange', () => {
  if (!document.hidden) requestAnimationFrame(frame);
});

const tiltSelector = [
  '.hero-terminal',
  '.metrics article',
  '.panel',
  '.pipeline article',
  '.frame-diagram > div',
  '.calculator-card',
  '.code-card',
  '.security-note',
].join(',');

for (const element of document.querySelectorAll(tiltSelector)) {
  element.classList.add('tilt-card');
  element.addEventListener('pointermove', (event) => {
    if (reducedMotion.matches) return;
    const rect = element.getBoundingClientRect();
    const x = (event.clientX - rect.left) / rect.width;
    const y = (event.clientY - rect.top) / rect.height;
    element.style.setProperty('--card-rx', `${(0.5 - y) * 3.2}deg`);
    element.style.setProperty('--card-ry', `${(x - 0.5) * 4.2}deg`);
    element.style.setProperty('--glare-x', `${x * 100}%`);
    element.style.setProperty('--glare-y', `${y * 100}%`);
    element.classList.add('is-tilting');
  });
  element.addEventListener('pointerleave', () => {
    element.style.setProperty('--card-rx', '0deg');
    element.style.setProperty('--card-ry', '0deg');
    element.classList.remove('is-tilting');
  });
}

const revealObserver = new IntersectionObserver((entries) => {
  for (const entry of entries) {
    if (entry.isIntersecting) entry.target.classList.add('is-revealed');
  }
}, { threshold: 0.12 });

for (const element of document.querySelectorAll('.metrics article, .panel, .pipeline article, .calculator-section, .assembly-section, .security-note')) {
  element.classList.add('reveal-3d');
  revealObserver.observe(element);
}

for (const tab of document.querySelectorAll('.mode-tab')) {
  tab.addEventListener('click', () => {
    state.mode = tab.dataset.mode || 'embed';
    state.status = 'idle';
    state.targetEnergy = 0.72;
    document.body.dataset.mode = state.mode;
    window.setTimeout(() => { state.targetEnergy = 0.38; }, 900);
  });
}

const progress = document.querySelector('#progress-percent');
const result = document.querySelector('#result-box');
const error = document.querySelector('#error-box');
const runButton = document.querySelector('#run-operation');

runButton?.addEventListener('click', () => {
  state.status = 'running';
  state.targetEnergy = 1.18;
  document.body.classList.add('is-running');
});

const statusObserver = new MutationObserver(() => {
  const percent = Number.parseInt(progress?.textContent || '0', 10);
  if (percent > 0 && percent < 100) {
    state.status = 'running';
    state.targetEnergy = 0.75 + percent / 180;
  }
  if (result && !result.hidden) {
    state.status = 'success';
    state.targetEnergy = 1;
    document.body.classList.remove('is-running');
    document.body.classList.add('is-success');
    const rect = result.getBoundingClientRect();
    burst(rect.left + rect.width / 2, rect.top + 24, palette.success);
  }
  if (error && !error.hidden) {
    state.status = 'error';
    state.targetEnergy = 0.9;
    document.body.classList.remove('is-running');
    document.body.classList.add('is-error');
    window.setTimeout(() => {
      state.status = 'idle';
      state.targetEnergy = 0.38;
      document.body.classList.remove('is-error');
    }, 1800);
  }
});

for (const element of [progress, result, error]) {
  if (element) statusObserver.observe(element, { attributes: true, childList: true, subtree: true, characterData: true });
}

resize();
setPointer(window.innerWidth * 0.72, window.innerHeight * 0.38);
requestAnimationFrame(frame);
