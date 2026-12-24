// Pure WebGL 360° Cubemap Panorama Viewer (zero external dependencies)

const FACE_TARGETS = [
  { key: 'r', glKey: 'TEXTURE_CUBE_MAP_POSITIVE_X' },
  { key: 'l', glKey: 'TEXTURE_CUBE_MAP_NEGATIVE_X' },
  { key: 'u', glKey: 'TEXTURE_CUBE_MAP_POSITIVE_Y' },
  { key: 'd', glKey: 'TEXTURE_CUBE_MAP_NEGATIVE_Y' },
  { key: 'f', glKey: 'TEXTURE_CUBE_MAP_POSITIVE_Z' },
  { key: 'b', glKey: 'TEXTURE_CUBE_MAP_NEGATIVE_Z' },
];

const VERTEX_SHADER = `
attribute vec2 a_pos;
varying vec2 v_uv;
void main() {
  v_uv = a_pos;
  gl_Position = vec4(a_pos, 0.0, 1.0);
}
`;

const FRAGMENT_SHADER = `
precision highp float;
varying vec2 v_uv;

uniform samplerCube u_cubeA;
uniform samplerCube u_cubeB;
uniform float u_aspect;
uniform float u_tanHalfFov;
uniform float u_yaw;
uniform float u_pitch;
uniform float u_split;
uniform int u_compareMode;
uniform float u_whiteAmt;
uniform float u_lightsOff;

vec3 applyLighting(vec3 srgb, float whiteAmt, float lightsOff) {
  if (whiteAmt < 0.001 && lightsOff < 0.001) return srgb;
  vec3 lin = pow(max(srgb, 0.0), vec3(2.2));
  float lum = dot(lin, vec3(0.2126, 0.7152, 0.0722));
  float hi = smoothstep(0.42, 0.96, lum);
  float warmChroma = max(lin.r - lin.b, 0.0);

  vec3 outLin = lin;

  if (whiteAmt > 0.001) {
    // 5000K crisp bright daylight-white LED light
    // Preserve rich warm American black walnut wood tone while neutralizing yellow cast on walls/ceiling/floor
    float woodMask = smoothstep(0.04, 0.24, lin.r - lin.b) * (1.0 - smoothstep(0.32, 0.62, lum));
    vec3 wb = mix(vec3(1.0), vec3(0.93, 1.01, 1.21), 1.0 - 0.42 * woodMask);
    vec3 whiteLin = lin * wb * 1.06;
    whiteLin += vec3(-0.008, 0.010, 0.036) * hi;
    outLin = mix(outLin, whiteLin, whiteAmt);
  }

  if (lightsOff > 0.001) {
    // Daytime natural-window ambient with indoor artificial warm lights switched off
    float warmGlow = smoothstep(0.48, 0.92, lum) * smoothstep(0.14, 0.34, warmChroma);
    float dayWindow = smoothstep(0.68, 0.94, lum) * (1.0 - smoothstep(0.03, 0.15, warmChroma));
    float woodMask = smoothstep(0.03, 0.20, warmChroma) * (1.0 - smoothstep(0.24, 0.50, lum));

    // Neutralize warm LED halo toward neutral luminance and gently dim lit warm fixtures
    vec3 offLin = mix(lin, vec3(lum), 0.58 * warmGlow);
    offLin *= mix(1.0, 0.78, warmGlow);

    // Cool-neutral daytime ambient white balance & interior exposure reduction (windows stay brighter)
    vec3 dayWb = mix(vec3(0.89, 0.96, 1.13), vec3(0.95, 0.98, 1.05), woodMask * 0.65);
    offLin *= dayWb * mix(0.48, 0.85, dayWindow);

    // Gentle shadow depth without crushing dark wood
    offLin = pow(max(offLin, 0.0), vec3(mix(1.07, 1.02, woodMask)));
    outLin = mix(outLin, offLin, lightsOff);
  }

  return pow(clamp(outLin, 0.0, 1.0), vec3(1.0 / 2.2));
}

void main() {
  vec3 ray = normalize(vec3(v_uv.x * u_tanHalfFov * u_aspect, v_uv.y * u_tanHalfFov, 1.0));
  float cp = cos(u_pitch);
  float sp = sin(u_pitch);
  vec3 r1 = vec3(ray.x, ray.y * cp + ray.z * sp, -ray.y * sp + ray.z * cp);
  float cy = cos(u_yaw);
  float sy = sin(u_yaw);
  vec3 dir = vec3(r1.x * cy + r1.z * sy, r1.y, -r1.x * sy + r1.z * cy);

  vec4 color;
  if (u_compareMode == 1) {
    float screenX = v_uv.x * 0.5 + 0.5;
    if (screenX < u_split) {
      color = textureCube(u_cubeA, dir);
      color.rgb = applyLighting(color.rgb, u_whiteAmt, u_lightsOff);
    } else {
      color = textureCube(u_cubeB, dir);
    }
  } else {
    color = textureCube(u_cubeA, dir);
    color.rgb = applyLighting(color.rgb, u_whiteAmt, u_lightsOff);
  }
  gl_FragColor = color;
}
`;

const state = {
  config: null,
  scene: null,
  mode: 'modified', // variant id or 'split'
  activeVariantId: 'modified',
  lightMode: 'neutral', // 'neutral' | 'white' | 'off'
  whiteAmt: 0,
  targetWhiteAmt: 0,
  lightsOff: 0,
  targetLightsOff: 0,
  yaw: 205, // degrees
  pitch: -4, // degrees
  fov: 74, // vertical FOV degrees
  velYaw: 0,
  velPitch: 0,
  split: 0.5,
  autoRotate: false,
  isDragging: false,
  isSplitting: false,
  lastX: 0,
  lastY: 0,
  lastFrameTime: 0,
  loadToken: 0,
  texA: null,
  texB: null,
};

const els = {
  canvas: document.getElementById('gl-canvas'),
  splitOverlay: document.getElementById('split-overlay'),
  splitLine: document.getElementById('split-line'),
  splitHandle: document.getElementById('split-handle'),
  splitLabelLeft: document.getElementById('split-label-left'),
  splitLabelRight: document.getElementById('split-label-right'),
  loading: document.getElementById('loading-indicator'),
  loadingText: document.getElementById('loading-text'),
  toast: document.getElementById('toast'),
  minimapPanel: document.getElementById('minimap-panel'),
  minimapHeader: document.querySelector('.minimap-header'),
  minimapToggle: document.getElementById('minimap-toggle'),
  floorplanImg: document.getElementById('floorplan-img'),
  minimapPins: document.getElementById('minimap-pins'),
  currentRoomLabel: document.getElementById('current-room-label'),
  variantBar: document.getElementById('variant-bar'),
  lightBar: document.getElementById('light-bar'),
  roomSwitcher: document.getElementById('room-switcher'),
  viewMeta: document.getElementById('view-meta'),
  btnReload: document.getElementById('btn-reload'),
  btnReplace: document.getElementById('btn-replace'),
  btnScreenshot: document.getElementById('btn-screenshot'),
  btnAutoRotate: document.getElementById('btn-autorotate'),
  btnReset: document.getElementById('btn-reset'),
  btnFullscreen: document.getElementById('btn-fullscreen'),
  replaceModal: document.getElementById('replace-modal'),
  replaceClose: document.getElementById('replace-close'),
  faceSelect: document.getElementById('face-select'),
  faceFileInput: document.getElementById('face-file-input'),
  replaceStatus: document.getElementById('replace-status'),
};

let gl = null;
let program = null;
let uniforms = {};
let toastTimer = null;

const compactMql = window.matchMedia('(max-width: 768px), (max-height: 500px)');
const isCompactViewport = () => compactMql.matches;
const activePointers = new Map();
let lastPinchDist = 0;

function setMinimapCollapsed(collapsed) {
  els.minimapPanel.classList.toggle('collapsed', collapsed);
  els.minimapToggle.textContent = collapsed ? '户型' : '收起';
  els.minimapToggle.setAttribute('aria-expanded', String(!collapsed));
  if (!collapsed && isCompactViewport()) {
    els.replaceModal.classList.add('hidden');
  }
}

function getFullscreenElement() {
  return document.fullscreenElement || document.webkitFullscreenElement || null;
}

function syncFullscreenButton() {
  const isFull = Boolean(getFullscreenElement());
  els.btnFullscreen.textContent = isFull ? '退出全屏' : '全屏';
  els.btnFullscreen.classList.toggle('active', isFull);
}

const supportsFullscreen = Boolean(
  document.fullscreenEnabled ||
    document.webkitFullscreenEnabled ||
    document.documentElement.requestFullscreen ||
    document.documentElement.webkitRequestFullscreen
);

function getEffectiveFov(aspect) {
  if (aspect < 1) {
    return clamp(state.fov / Math.pow(Math.max(aspect, 0.35), 0.42), 42, 108);
  }
  return state.fov;
}

function showToast(msg, ms = 2400) {
  els.toast.textContent = msg;
  els.toast.classList.remove('hidden');
  clearTimeout(toastTimer);
  toastTimer = setTimeout(() => {
    els.toast.classList.add('hidden');
  }, ms);
}

function setLoading(show, text = '正在加载全景贴图…') {
  els.loadingText.textContent = text;
  els.loading.classList.toggle('hidden', !show);
}

function clamp(v, min, max) {
  return Math.max(min, Math.min(max, v));
}

function normalizeDeg(deg) {
  let d = deg % 360;
  if (d < 0) d += 360;
  return d;
}

function initWebGL() {
  const opts = {
    antialias: true,
    preserveDrawingBuffer: true,
    powerPreference: 'high-performance',
  };
  gl = els.canvas.getContext('webgl', opts) || els.canvas.getContext('experimental-webgl', opts);
  if (!gl) {
    throw new Error('当前浏览器不支持 WebGL，无法渲染 360° 全景视图。');
  }

  const compile = (type, src) => {
    const shader = gl.createShader(type);
    gl.shaderSource(shader, src);
    gl.compileShader(shader);
    if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) {
      const log = gl.getShaderInfoLog(shader);
      gl.deleteShader(shader);
      throw new Error(`Shader 编译失败: ${log}`);
    }
    return shader;
  };

  const vs = compile(gl.VERTEX_SHADER, VERTEX_SHADER);
  const fs = compile(gl.FRAGMENT_SHADER, FRAGMENT_SHADER);

  program = gl.createProgram();
  gl.attachShader(program, vs);
  gl.attachShader(program, fs);
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    throw new Error(`Program 链接失败: ${gl.getProgramInfoLog(program)}`);
  }
  gl.useProgram(program);

  const quad = new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]);
  const buf = gl.createBuffer();
  gl.bindBuffer(gl.ARRAY_BUFFER, buf);
  gl.bufferData(gl.ARRAY_BUFFER, quad, gl.STATIC_DRAW);

  const aPos = gl.getAttribLocation(program, 'a_pos');
  gl.enableVertexAttribArray(aPos);
  gl.vertexAttribPointer(aPos, 2, gl.FLOAT, false, 0, 0);

  uniforms = {
    cubeA: gl.getUniformLocation(program, 'u_cubeA'),
    cubeB: gl.getUniformLocation(program, 'u_cubeB'),
    aspect: gl.getUniformLocation(program, 'u_aspect'),
    tanHalfFov: gl.getUniformLocation(program, 'u_tanHalfFov'),
    yaw: gl.getUniformLocation(program, 'u_yaw'),
    pitch: gl.getUniformLocation(program, 'u_pitch'),
    split: gl.getUniformLocation(program, 'u_split'),
    compareMode: gl.getUniformLocation(program, 'u_compareMode'),
    whiteAmt: gl.getUniformLocation(program, 'u_whiteAmt'),
    lightsOff: gl.getUniformLocation(program, 'u_lightsOff'),
  };

  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
  gl.uniform1i(uniforms.cubeA, 0);
  gl.uniform1i(uniforms.cubeB, 1);

  state.texA = createEmptyCubemap();
  state.texB = createEmptyCubemap();
}

function createEmptyCubemap() {
  const tex = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_CUBE_MAP, tex);
  const pixel = new Uint8Array([32, 32, 36, 255]);
  for (const face of FACE_TARGETS) {
    gl.texImage2D(gl[face.glKey], 0, gl.RGBA, 1, 1, 0, gl.RGBA, gl.UNSIGNED_BYTE, pixel);
  }
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  return tex;
}

function loadImage(url) {
  return new Promise((resolve, reject) => {
    const img = new Image();
    img.crossOrigin = 'anonymous';
    img.onload = () => resolve(img);
    img.onerror = () => reject(new Error(`无法加载贴图: ${url}`));
    img.src = url;
  });
}

async function uploadCubemap(texture, basePath, cacheBust = '') {
  const suffix = cacheBust ? `?t=${cacheBust}` : '';
  const images = await Promise.all(
    FACE_TARGETS.map((f) => loadImage(`${basePath}/${f.key}.jpg${suffix}`))
  );

  gl.bindTexture(gl.TEXTURE_CUBE_MAP, texture);
  gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
  FACE_TARGETS.forEach((f, idx) => {
    gl.texImage2D(gl[f.glKey], 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, images[idx]);
  });
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_MAG_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_CUBE_MAP, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
}

function getVariant(scene, variantId) {
  return scene.variants.find((v) => v.id === variantId) || scene.variants[0];
}

function hasComparison(scene) {
  return scene && scene.variants && scene.variants.length >= 2;
}

function getActiveDesignVariant(scene) {
  if (!scene || !scene.variants?.length) return null;
  const preferred = scene.variants.find((v) => v.id === state.activeVariantId && v.id !== 'original');
  if (preferred) return preferred;
  return scene.variants.find((v) => v.id !== 'original') || scene.variants[0];
}

async function loadScene(sceneId, { keepCamera = false, cacheBust = '' } = {}) {
  const scene = state.config.scenes.find((s) => s.id === sceneId);
  if (!scene) return;

  const token = ++state.loadToken;
  state.scene = scene;

  if (!keepCamera) {
    state.yaw = scene.defaultYaw ?? 0;
    state.pitch = scene.defaultPitch ?? 0;
    state.fov = scene.defaultFov ?? 74;
    state.velYaw = 0;
    state.velPitch = 0;
  }

  const canCompare = hasComparison(scene);
  if (canCompare) {
    const hasCurrentMode = state.mode === 'split' || scene.variants.some((v) => v.id === state.mode);
    if (!hasCurrentMode) {
      state.mode = scene.variants[0].id;
    }
    const activeDesign = getActiveDesignVariant(scene);
    state.activeVariantId = activeDesign ? activeDesign.id : scene.variants[0].id;
    if (state.mode !== 'split' && state.mode !== 'original') {
      state.activeVariantId = state.mode;
    }
  } else {
    state.mode = scene.variants[0].id;
    state.activeVariantId = scene.variants[0].id;
  }

  updateUIForScene();
  setLoading(true, `正在加载 ${scene.label}…`);

  try {
    const bust = cacheBust || String(Date.now());
    if (canCompare) {
      const origVar = getVariant(scene, 'original');
      if (state.mode === 'split') {
        const designVar = getActiveDesignVariant(scene);
        await Promise.all([
          uploadCubemap(state.texA, designVar.path, bust),
          uploadCubemap(state.texB, origVar.path, bust),
        ]);
      } else {
        const selectedVar = getVariant(scene, state.mode);
        await uploadCubemap(state.texA, selectedVar.path, bust);
        if (token !== state.loadToken) return;
        await uploadCubemap(state.texB, origVar.path, bust);
      }
    } else {
      await uploadCubemap(state.texA, scene.variants[0].path, bust);
    }
  } catch (err) {
    console.error(err);
    showToast(err.message || '贴图加载失败', 3600);
  } finally {
    if (token === state.loadToken) {
      setLoading(false);
    }
  }
}

async function setMode(newMode) {
  if (!state.scene || !hasComparison(state.scene)) return;
  if (newMode !== 'split' && newMode !== 'original') {
    state.activeVariantId = newMode;
  }
  state.mode = newMode;
  updateVariantUI();

  const token = ++state.loadToken;
  const bust = String(Date.now());
  const origVar = getVariant(state.scene, 'original');

  setLoading(true, '正在切换方案…');
  try {
    if (newMode === 'split') {
      const designVar = getActiveDesignVariant(state.scene);
      await Promise.all([
        uploadCubemap(state.texA, designVar.path, bust),
        uploadCubemap(state.texB, origVar.path, bust),
      ]);
    } else {
      const selectedVar = getVariant(state.scene, newMode);
      await uploadCubemap(state.texA, selectedVar.path, bust);
      if (token !== state.loadToken) return;
    }
  } catch (err) {
    console.error(err);
    showToast(err.message || '切换失败', 3200);
  } finally {
    if (token === state.loadToken) {
      setLoading(false);
    }
  }
}

function updateVariantUI() {
  const canCompare = hasComparison(state.scene);
  els.variantBar.classList.toggle('hidden', !canCompare);

  if (canCompare) {
    const frag = document.createDocumentFragment();
    for (const v of state.scene.variants) {
      const btn = document.createElement('button');
      btn.className = `seg-btn${v.id === state.mode ? ' active' : ''}`;
      btn.dataset.mode = v.id;
      btn.textContent = v.label;
      frag.appendChild(btn);
    }
    const splitBtn = document.createElement('button');
    splitBtn.className = `seg-btn${state.mode === 'split' ? ' active' : ''}`;
    splitBtn.dataset.mode = 'split';
    splitBtn.textContent = '360° 拉杆对比';
    frag.appendChild(splitBtn);
    els.variantBar.replaceChildren(frag);

    const designVar = getActiveDesignVariant(state.scene);
    const origVar = getVariant(state.scene, 'original');
    if (els.splitLabelLeft && designVar) {
      els.splitLabelLeft.textContent = designVar.label;
    }
    if (els.splitLabelRight && origVar) {
      els.splitLabelRight.textContent = origVar.label;
    }
  }

  const showSplit = canCompare && state.mode === 'split';
  els.splitOverlay.classList.toggle('hidden', !showSplit);
  els.splitLine.style.left = `${state.split * 100}%`;
  els.splitHandle.setAttribute('aria-valuenow', String(Math.round(state.split * 100)));

  els.variantBar.querySelector('.seg-btn.active')?.scrollIntoView({
    behavior: 'smooth',
    inline: 'center',
    block: 'nearest',
  });
}

function updateLightUI() {
  const showLight = Boolean(state.scene?.lightingToggle);
  if (els.lightBar) {
    els.lightBar.classList.toggle('hidden', !showLight);
    els.lightBar.querySelectorAll('.light-btn').forEach((btn) => {
      btn.classList.toggle('active', btn.dataset.light === state.lightMode);
    });
  }
  state.targetWhiteAmt = showLight && state.lightMode === 'white' ? 1.0 : 0.0;
  state.targetLightsOff = showLight && state.lightMode === 'off' ? 1.0 : 0.0;
}

function updateUIForScene() {
  els.currentRoomLabel.textContent = state.scene.label;
  updateVariantUI();
  updateLightUI();

  document.querySelectorAll('.room-chip').forEach((chip) => {
    chip.classList.toggle('active', chip.dataset.id === state.scene.id);
  });

  document.querySelectorAll('.map-pin').forEach((pin) => {
    pin.classList.toggle('active', pin.dataset.id === state.scene.id);
  });

  els.roomSwitcher.querySelector('.room-chip.active')?.scrollIntoView({
    behavior: 'smooth',
    inline: 'center',
    block: 'nearest',
  });

  updateViewMetaAndCone();
}

function updateViewMetaAndCone() {
  if (!state.scene) return;
  const yawNorm = normalizeDeg(state.yaw);
  els.viewMeta.textContent = `Yaw ${Math.round(yawNorm)}° · Pitch ${Math.round(state.pitch)}° · FOV ${Math.round(state.fov)}°`;

  const activePin = document.querySelector(`.map-pin[data-id="${state.scene.id}"] .pin-cone`);
  if (activePin) {
    const offset = state.scene.northOffset ?? 0;
    activePin.style.transform = `rotate(${yawNorm + offset}deg)`;
  }
}

function buildNavigationUI() {
  els.floorplanImg.src = state.config.floorplan;
  els.minimapPins.innerHTML = '';
  els.roomSwitcher.innerHTML = '';

  for (const scene of state.config.scenes) {
    // Minimap pin
    const pin = document.createElement('button');
    pin.className = 'map-pin';
    pin.dataset.id = scene.id;
    pin.style.left = `${scene.minimap.x}%`;
    pin.style.top = `${scene.minimap.y}%`;
    pin.setAttribute('aria-label', scene.label);
    pin.innerHTML = `<span class="pin-cone"></span><span class="pin-tooltip">${scene.label}</span>`;
    pin.addEventListener('click', (e) => {
      e.stopPropagation();
      loadScene(scene.id);
      if (isCompactViewport()) {
        setMinimapCollapsed(true);
      }
    });
    els.minimapPins.appendChild(pin);

    // Bottom room switcher chip
    const chip = document.createElement('button');
    chip.className = `room-chip${hasComparison(scene) ? ' has-mod' : ''}`;
    chip.dataset.id = scene.id;
    chip.setAttribute('role', 'tab');
    chip.textContent = scene.shortLabel || scene.label;
    chip.title = scene.label;
    chip.addEventListener('click', () => loadScene(scene.id));
    els.roomSwitcher.appendChild(chip);
  }
}

function resizeCanvas() {
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  const cssW = els.canvas.clientWidth || window.innerWidth;
  const cssH = els.canvas.clientHeight || window.innerHeight;
  const w = Math.floor(cssW * dpr);
  const h = Math.floor(cssH * dpr);
  if (els.canvas.width !== w || els.canvas.height !== h) {
    els.canvas.width = w;
    els.canvas.height = h;
    gl.viewport(0, 0, w, h);
  }
}

function render(now) {
  const dt = state.lastFrameTime ? Math.min((now - state.lastFrameTime) / 1000, 0.05) : 0.016;
  state.lastFrameTime = now;

  if (!state.isDragging && !state.isSplitting) {
    if (Math.abs(state.velYaw) > 0.01 || Math.abs(state.velPitch) > 0.01) {
      state.yaw += state.velYaw * dt;
      state.pitch = clamp(state.pitch + state.velPitch * dt, -85, 85);
      const decay = Math.pow(0.06, dt);
      state.velYaw *= decay;
      state.velPitch *= decay;
      updateViewMetaAndCone();
    } else if (state.autoRotate) {
      state.yaw += 9 * dt;
      updateViewMetaAndCone();
    }
  }

  resizeCanvas();

  gl.useProgram(program);
  gl.activeTexture(gl.TEXTURE0);
  gl.bindTexture(gl.TEXTURE_CUBE_MAP, state.texA);
  gl.activeTexture(gl.TEXTURE1);
  gl.bindTexture(gl.TEXTURE_CUBE_MAP, state.texB);

  const aspect = els.canvas.width / Math.max(1, els.canvas.height);
  const effectiveFov = getEffectiveFov(aspect);
  const tanHalfFov = Math.tan(((effectiveFov * Math.PI) / 180) * 0.5);
  gl.uniform1f(uniforms.aspect, aspect);
  gl.uniform1f(uniforms.tanHalfFov, tanHalfFov);
  gl.uniform1f(uniforms.yaw, (state.yaw * Math.PI) / 180);
  gl.uniform1f(uniforms.pitch, (state.pitch * Math.PI) / 180);
  gl.uniform1f(uniforms.split, state.split);
  gl.uniform1i(uniforms.compareMode, hasComparison(state.scene) && state.mode === 'split' ? 1 : 0);

  const k = 1 - Math.exp(-dt * 12);
  if (Math.abs(state.targetWhiteAmt - state.whiteAmt) > 0.001) {
    state.whiteAmt += (state.targetWhiteAmt - state.whiteAmt) * k;
  } else {
    state.whiteAmt = state.targetWhiteAmt;
  }
  if (Math.abs(state.targetLightsOff - state.lightsOff) > 0.001) {
    state.lightsOff += (state.targetLightsOff - state.lightsOff) * k;
  } else {
    state.lightsOff = state.targetLightsOff;
  }
  gl.uniform1f(uniforms.whiteAmt, state.whiteAmt);
  gl.uniform1f(uniforms.lightsOff, state.lightsOff);

  gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  requestAnimationFrame(render);
}

function bindEvents() {
  // Multi-touch pan & pinch-to-zoom for panorama rotation
  const getPinchDistance = () => {
    const pts = Array.from(activePointers.values());
    if (pts.length < 2) return 0;
    return Math.hypot(pts[1].x - pts[0].x, pts[1].y - pts[0].y);
  };

  els.canvas.addEventListener('pointerdown', (e) => {
    if (isCompactViewport() && !els.minimapPanel.classList.contains('collapsed')) {
      setMinimapCollapsed(true);
    }
    activePointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
    state.isDragging = true;
    state.velYaw = 0;
    state.velPitch = 0;
    if (activePointers.size === 2) {
      lastPinchDist = getPinchDistance();
    }
    els.canvas.setPointerCapture(e.pointerId);
  });

  els.canvas.addEventListener('pointermove', (e) => {
    const prev = activePointers.get(e.pointerId);
    if (!prev) return;
    activePointers.set(e.pointerId, { x: e.clientX, y: e.clientY });

    if (activePointers.size >= 2) {
      const dist = getPinchDistance();
      if (lastPinchDist > 0) {
        const delta = dist - lastPinchDist;
        state.fov = clamp(state.fov - delta * 0.14, 38, 100);
        updateViewMetaAndCone();
      }
      lastPinchDist = dist;
      state.velYaw = 0;
      state.velPitch = 0;
      return;
    }

    const dx = e.clientX - prev.x;
    const dy = e.clientY - prev.y;
    const cssW = els.canvas.clientWidth || window.innerWidth;
    const cssH = els.canvas.clientHeight || window.innerHeight;
    const aspect = cssW / Math.max(1, cssH);
    const effectiveFov = getEffectiveFov(aspect);
    const sens = effectiveFov / Math.max(cssH, 500);
    const dYaw = -dx * sens * 1.15;
    const dPitch = dy * sens * 1.15;
    state.yaw += dYaw;
    state.pitch = clamp(state.pitch + dPitch, -85, 85);
    state.velYaw = dYaw * 42;
    state.velPitch = dPitch * 42;
    updateViewMetaAndCone();
  });

  const endDrag = (e) => {
    const wasMulti = activePointers.size >= 2;
    activePointers.delete(e.pointerId);
    if (activePointers.size < 2) {
      lastPinchDist = 0;
    }
    if (wasMulti) {
      state.velYaw = 0;
      state.velPitch = 0;
    }
    if (activePointers.size === 0) {
      state.isDragging = false;
    }
  };
  els.canvas.addEventListener('pointerup', endDrag);
  els.canvas.addEventListener('pointercancel', endDrag);

  // Scroll-wheel FOV zoom
  els.canvas.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault();
      state.fov = clamp(state.fov + e.deltaY * 0.04, 40, 95);
      updateViewMetaAndCone();
    },
    { passive: false }
  );

  // Keyboard arrows & Escape dismissal
  window.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') {
      els.replaceModal.classList.add('hidden');
      return;
    }
    if (['INPUT', 'SELECT', 'TEXTAREA'].includes(e.target.tagName)) return;
    const step = 4;
    if (e.key === 'ArrowLeft') {
      state.yaw -= step;
      updateViewMetaAndCone();
    } else if (e.key === 'ArrowRight') {
      state.yaw += step;
      updateViewMetaAndCone();
    } else if (e.key === 'ArrowUp') {
      state.pitch = clamp(state.pitch + step, -85, 85);
      updateViewMetaAndCone();
    } else if (e.key === 'ArrowDown') {
      state.pitch = clamp(state.pitch - step, -85, 85);
      updateViewMetaAndCone();
    }
  });

  // Split slider handle drag
  const updateSplitFromX = (clientX) => {
    state.split = clamp(clientX / window.innerWidth, 0.05, 0.95);
    els.splitLine.style.left = `${state.split * 100}%`;
    els.splitHandle.setAttribute('aria-valuenow', String(Math.round(state.split * 100)));
  };

  els.splitHandle.addEventListener('pointerdown', (e) => {
    e.stopPropagation();
    state.isSplitting = true;
    els.splitHandle.setPointerCapture(e.pointerId);
  });

  els.splitHandle.addEventListener('pointermove', (e) => {
    if (!state.isSplitting) return;
    updateSplitFromX(e.clientX);
  });

  const endSplit = () => {
    state.isSplitting = false;
  };
  els.splitHandle.addEventListener('pointerup', endSplit);
  els.splitHandle.addEventListener('pointercancel', endSplit);

  els.splitHandle.addEventListener('keydown', (e) => {
    if (e.key === 'ArrowLeft') {
      state.split = clamp(state.split - 0.04, 0.05, 0.95);
      updateVariantUI();
    } else if (e.key === 'ArrowRight') {
      state.split = clamp(state.split + 0.04, 0.05, 0.95);
      updateVariantUI();
    }
  });

  // Variant comparison buttons (delegated for dynamic multi-variant tabs)
  els.variantBar.addEventListener('click', (e) => {
    const btn = e.target.closest('.seg-btn');
    if (!btn || !els.variantBar.contains(btn)) return;
    setMode(btn.dataset.mode);
  });

  // Living/dining lighting color-temperature buttons
  els.lightBar?.addEventListener('click', (e) => {
    const btn = e.target.closest('.light-btn');
    if (!btn || !els.lightBar.contains(btn)) return;
    const mode = btn.dataset.light;
    state.lightMode = mode;
    updateLightUI();
    const labels = {
      neutral: '自然光（3500K）',
      white: '白色灯（5000K）',
      off: '关闭灯光（自然采光）',
    };
    showToast(`已切换为：${labels[mode] || mode}`, 1800);
  });

  // Minimap collapse toggle (button + header tap)
  els.minimapToggle.addEventListener('click', (e) => {
    e.stopPropagation();
    setMinimapCollapsed(!els.minimapPanel.classList.contains('collapsed'));
  });

  if (els.minimapHeader) {
    els.minimapHeader.addEventListener('click', () => {
      setMinimapCollapsed(!els.minimapPanel.classList.contains('collapsed'));
    });
  }

  // Reload textures from disk
  els.btnReload.addEventListener('click', async () => {
    if (!state.scene) return;
    await loadScene(state.scene.id, { keepCamera: true, cacheBust: String(Date.now()) });
    showToast('已从本地磁盘重新加载贴图');
  });

  // Replace face modal
  els.btnReplace.addEventListener('click', () => {
    els.replaceModal.classList.toggle('hidden');
  });
  els.replaceClose.addEventListener('click', () => {
    els.replaceModal.classList.add('hidden');
  });
  els.faceFileInput.addEventListener('change', async (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const faceKey = els.faceSelect.value;
    const target = FACE_TARGETS.find((f) => f.key === faceKey);
    if (!target) return;

    const url = URL.createObjectURL(file);
    try {
      const img = await loadImage(url);
      gl.bindTexture(gl.TEXTURE_CUBE_MAP, state.texA);
      gl.pixelStorei(gl.UNPACK_FLIP_Y_WEBGL, false);
      gl.texImage2D(gl[target.glKey], 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, img);
      els.replaceStatus.textContent = `已预览替换 ${faceKey} 面：${file.name}`;
      showToast(`已替换 ${faceKey} 面贴图（仅实时预览）`);
    } catch (err) {
      console.error(err);
      els.replaceStatus.textContent = '图片读取失败，请重试';
    } finally {
      URL.revokeObjectURL(url);
      els.faceFileInput.value = '';
    }
  });

  // Export clean screenshot
  els.btnScreenshot.addEventListener('click', () => {
    const link = document.createElement('a');
    const lightTag = state.scene?.lightingToggle ? `_${state.lightMode}` : '';
    link.download = `${state.scene?.id || 'pano'}_${state.mode}${lightTag}_${Date.now()}.png`;
    link.href = els.canvas.toDataURL('image/png');
    link.click();
    showToast('已导出当前无界面视角截图');
  });

  // Auto-rotate toggle
  els.btnAutoRotate.addEventListener('click', () => {
    state.autoRotate = !state.autoRotate;
    els.btnAutoRotate.classList.toggle('active', state.autoRotate);
  });

  // Reset camera
  els.btnReset.addEventListener('click', () => {
    if (!state.scene) return;
    state.yaw = state.scene.defaultYaw ?? 0;
    state.pitch = state.scene.defaultPitch ?? 0;
    state.fov = state.scene.defaultFov ?? 74;
    state.velYaw = 0;
    state.velPitch = 0;
    updateViewMetaAndCone();
  });

  // Fullscreen toggle (hide when unsupported, e.g. iOS Safari)
  if (!supportsFullscreen) {
    els.btnFullscreen.classList.add('hidden');
  } else {
    els.btnFullscreen.addEventListener('click', async () => {
      try {
        if (!getFullscreenElement()) {
          const req = document.documentElement.requestFullscreen || document.documentElement.webkitRequestFullscreen;
          await req.call(document.documentElement);
        } else {
          const exit = document.exitFullscreen || document.webkitExitFullscreen;
          await exit.call(document);
        }
      } catch {
        showToast('当前环境不支持全屏模式');
      }
    });
    document.addEventListener('fullscreenchange', syncFullscreenButton);
    document.addEventListener('webkitfullscreenchange', syncFullscreenButton);
    syncFullscreenButton();
  }

  // Sync layout state when switching between compact and desktop viewports
  compactMql.addEventListener('change', (e) => {
    if (e.matches) {
      els.replaceModal.classList.add('hidden');
    }
    setMinimapCollapsed(e.matches);
    resizeCanvas();
  });

  window.addEventListener('resize', resizeCanvas);
  window.addEventListener('orientationchange', resizeCanvas);
  window.visualViewport?.addEventListener('resize', resizeCanvas);
}

async function boot() {
  try {
    initWebGL();
    if (isCompactViewport()) {
      setMinimapCollapsed(true);
    }
    const res = await fetch('scenes.json?t=' + Date.now());
    if (!res.ok) throw new Error(`无法读取 scenes.json (HTTP ${res.status})`);
    state.config = await res.json();
    document.title = state.config.title || document.title;

    buildNavigationUI();
    bindEvents();

    await loadScene(state.config.initialScene || state.config.scenes[0].id);
    requestAnimationFrame(render);
  } catch (err) {
    console.error(err);
    setLoading(false);
    showToast(err.message || '初始化失败', 6000);
  }
}

boot();
