// ambisynth visualiser: the interactive drone's state as a scene. Calm is a
// blue, white and black sky with sun, clouds and rain, night to day with
// fullness, stars at night, and no land in view. Dread drains it to black
// and red: the view tilts down to rock and lava, the sun goes, meteors fall
// and the heartbeat pulses the glow. Events (Python logging levels, as in
// ../ambient-drone-interactive.scd) flash and glitch.
//
// The values come from a temporary control panel until the synth
// streams its own (TODO). Rain is its own control, to follow the level of
// the .scd's rain layer once streamed. Mapping mirrors the sound where the
// .scd says how: rumble and heartbeat from dread 0.3, heartbeat 48 -> 72 bpm.

import * as THREE from "three";
import { EffectComposer } from "three/addons/postprocessing/EffectComposer.js";
import { OutputPass } from "three/addons/postprocessing/OutputPass.js";
import { RenderPass } from "three/addons/postprocessing/RenderPass.js";
import { ShaderPass } from "three/addons/postprocessing/ShaderPass.js";
import { UnrealBloomPass } from "three/addons/postprocessing/UnrealBloomPass.js";

const noise = `
float hash(vec2 p) {
  return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float vnoise(vec2 p) {
  vec2 i = floor(p);
  vec2 f = fract(p);
  vec2 u = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
             mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}
float fbm(vec2 p) {
  float v = 0.0;
  float a = 0.5;
  for (int i = 0; i < 5; i++) {
    v += a * vnoise(p);
    p = p * 2.03 + vec2(1.7, 9.2);
    a *= 0.5;
  }
  return v;
}
`;

// fullscreen quad at the far plane, so anything else draws over it
const fullscreenVertex = `
uniform mat4 uProjInv;
uniform mat4 uCamWorld;
varying vec3 vDir;
void main() {
  vec4 p = uProjInv * vec4(position.xy, 1.0, 1.0);
  vDir = mat3(uCamWorld) * (p.xyz / p.w);
  gl_Position = vec4(position.xy, 1.0, 1.0);
}
`;

// --- state -----------------------------------------------------------------

// what the controls ask for, and what is drawn: the drawn values follow over
// about a second so a jump of a slider does not cut
const target = { dread: 0, fullness: 0.5, cello: 0.3, engine: 0.3, rain: 0.5 };
const state = { ...target, activity: 0 };
let eventRate = 0;

const levels = {
  critical: { colour: [1, 1, 1], flash: 1.2, glitch: 1 },
  error: { colour: [1, 0.12, 0.03], flash: 0.6, glitch: 0.6 },
  warning: { colour: [1, 0.55, 0.1], flash: 0.3, glitch: 0.25 },
  info: { colour: [0.3, 0.7, 1], flash: 0.1, glitch: 0.05 },
  debug: { colour: [0.3, 0.7, 1], flash: 0.03, glitch: 0 },
};
const fx = { flash: 0, glitch: 0, lightning: false };
const flashColour = new THREE.Color();

function event(level) {
  const l = levels[level];
  flashColour.setRGB(...l.colour);
  fx.flash = Math.max(fx.flash, l.flash);
  fx.glitch = Math.max(fx.glitch, l.glitch);
  fx.lightning = level === "critical";
  eventRate += 1;
}

// --- temporary control panel ---------------------------------------------------

for (const input of document.querySelectorAll("#controls input")) {
  const out = input.nextElementSibling;
  input.value = target[input.name];
  out.value = input.valueAsNumber.toFixed(2);
  input.addEventListener("input", () => {
    target[input.name] = input.valueAsNumber;
    out.value = input.valueAsNumber.toFixed(2);
  });
}
for (const button of document.querySelectorAll("#controls button")) {
  button.addEventListener("click", () => event(button.textContent));
}
const activityOut = document.getElementById("activity");

// dragged by its title bar
const panel = document.getElementById("controls");
panel.querySelector("h1").addEventListener("pointerdown", (down) => {
  const dx = down.clientX - panel.offsetLeft;
  const dy = down.clientY - panel.offsetTop;
  const move = (e) => {
    panel.style.left = `${e.clientX - dx}px`;
    panel.style.top = `${e.clientY - dy}px`;
  };
  addEventListener("pointermove", move);
  addEventListener("pointerup", () => removeEventListener("pointermove", move), { once: true });
});

// --- renderer and camera -----------------------------------------------------

const renderer = new THREE.WebGLRenderer({ antialias: true });
renderer.setPixelRatio(Math.min(devicePixelRatio, 2));
renderer.setSize(innerWidth, innerHeight);
renderer.toneMapping = THREE.ACESFilmicToneMapping;
renderer.toneMappingExposure = 0.85;
document.body.prepend(renderer.domElement);

const scene = new THREE.Scene();
const camera = new THREE.PerspectiveCamera(60, innerWidth / innerHeight, 0.1, 500);
const cameraBase = new THREE.Vector3(0, 1.4, 6);
const lookAt = new THREE.Vector3(0, 0, -20);

// sky and floor share the horizon colour so the land fades into it. Night to
// day follows fullness, dread overrides both
const horizon = new THREE.Color();
const zenith = new THREE.Color();
const nightHorizon = new THREE.Color(0.012, 0.02, 0.05);
const nightZenith = new THREE.Color(0, 0, 0.006);
const dayHorizon = new THREE.Color(0.12, 0.26, 0.5);
const dayZenith = new THREE.Color(0.01, 0.05, 0.16);
const dreadHorizon = new THREE.Color(0.3, 0.03, 0.01);
const dreadZenith = new THREE.Color(0, 0, 0);

// --- sky: gradient, sun, stars, cello's horizon band, clouds -----------------

const sky = new THREE.Mesh(
  new THREE.PlaneGeometry(2, 2),
  new THREE.ShaderMaterial({
    uniforms: {
      uProjInv: { value: camera.projectionMatrixInverse },
      uCamWorld: { value: camera.matrixWorld },
      uHorizon: { value: horizon },
      uZenith: { value: zenith },
      uSun: { value: new THREE.Vector3() },
      uDay: { value: 0 },
      uTime: { value: 0 },
      uDread: { value: 0 },
      uCover: { value: 0 },
      uCello: { value: 0 },
      uClouds: { value: new THREE.Vector2() },
      uFlash: { value: 0 },
      uFlashColour: { value: flashColour },
    },
    vertexShader: fullscreenVertex,
    fragmentShader: `
      uniform vec3 uHorizon, uZenith, uSun, uFlashColour;
      uniform float uDay, uTime, uDread, uCover, uCello, uFlash;
      uniform vec2 uClouds;
      varying vec3 vDir;
      ${noise}
      // one star per cell of a latitude/longitude grid (cells kept square
      // towards the poles) in about chance of them; drawn ~1 px wide whatever
      // the zoom. Brightness is heavily skewed: few bright, most faint.
      // Colour runs from blue-white (hot) through white to orange (cool)
      vec3 stars(vec3 ds, float scale, float chance, float bright) {
        float lat = asin(clamp(ds.y, -1.0, 1.0));
        vec2 sc = vec2(atan(ds.x, -ds.z) * cos(lat), lat) * scale;
        // cell units to screen pixels, so stars stay round where cells skew
        mat2 toCell = mat2(dFdx(sc), dFdy(sc));
        vec2 cell = floor(sc);
        vec2 at = vec2(hash(cell + 7.3), hash(cell + 2.9)) * 0.8 + 0.1;
        float dist = length(inverse(toCell) * (fract(sc) - at));
        float mag = 0.08 + 3.0 * pow(hash(cell + 4.1), 20.0);
        float temp = hash(cell + 9.7);
        vec3 tint = temp < 0.2 ? vec3(0.7, 0.8, 1.0) : temp > 0.85 ? vec3(1.0, 0.78, 0.55) : vec3(1.0, 0.97, 0.92);
        return tint * step(hash(cell), chance) * mag * bright * exp(-dist * dist * 1.2);
      }
      void main() {
        vec3 d = normalize(vDir);
        float h = d.y;
        vec3 col = mix(uHorizon, uZenith, pow(clamp(h, 0.0, 1.0), 0.45));
        float calm = 1.0 - smoothstep(0.0, 0.6, uDread);
        float s = max(dot(d, uSun), 0.0);
        // twilight: strongest with the sun on the horizon, low in the sky
        float twilight = exp(-uSun.y * uSun.y * 60.0);
        vec3 dusk = vec3(0.9, 0.35, 0.08);
        col += calm * twilight * dusk * (pow(s, 3.0) * 0.6 + 0.08) * exp(-max(h, 0.0) * 6.0);

        // stars on a sphere that turns with the sun, about the same east-west
        // axis, so they rise and set with the day/night cycle. Two layers:
        // sparse brighter stars and many faint ones, plus the Milky Way
        float sunAngle = atan(uSun.y, -uSun.z);
        vec3 ds = vec3(d.x, d.y * cos(sunAngle) + d.z * sin(sunAngle),
                       -d.y * sin(sunAngle) + d.z * cos(sunAngle));
        vec3 sky = stars(ds, 70.0, 0.08, 1.0) + stars(ds, 200.0, 0.06, 0.4);
        // Milky Way: a soft band across a tilted great circle, clumpy, with
        // dark dust lanes down it
        vec3 axis = normalize(vec3(0.6, 0.5, 0.35));
        vec2 mp = vec2(atan(ds.x, -ds.z), ds.y) * 3.0;
        float band = exp(-pow(dot(ds, axis), 2.0) * 14.0);
        float dust = smoothstep(0.45, 0.7, fbm(mp * 4.0 + 3.1));
        sky += vec3(0.7, 0.78, 1.0) * band * (0.3 + 0.7 * fbm(mp * 2.0)) * (1.0 - 0.7 * dust) * 0.06;
        // fainter and redder low down, through more air
        float air = smoothstep(0.0, 0.35, h);
        sky *= mix(vec3(1.0, 0.6, 0.4), vec3(1.0), air) * air;
        col += sky * (1.0 - uDay) * (1.0 - 0.7 * uDread);

        vec3 sunCol = mix(vec3(1.0, 0.5, 0.2), vec3(1.0, 0.95, 0.85), smoothstep(0.0, 0.2, uSun.y));
        col += calm * (sunCol * smoothstep(0.9994, 0.9997, s) * 8.0
          + mix(dusk, vec3(0.6, 0.8, 1.0), uDay) * pow(s, 64.0) * 0.8
          + vec3(0.3, 0.5, 0.9) * pow(s, 6.0) * 0.25 * uDay);
        col += uCello * calm * vec3(0.4, 0.7, 1.0) * exp(-abs(h) * 25.0) * 0.8;

        if (h > 0.0) {
          vec2 p = d.xz / (h + 0.08) * 0.6 + uClouds;
          vec2 w = vec2(fbm(p * 0.7), fbm(p * 0.7 + 4.1));
          float n = fbm(p + w * 0.8);
          float edge = mix(0.75, 0.3, uCover);
          float c = smoothstep(edge, edge + 0.2, n) * smoothstep(0.0, 0.2, h);
          float shade = smoothstep(0.35, 0.75, fbm(p * 1.3 + vec2(0.4, 0.2)));
          vec3 lit = mix(vec3(0.03, 0.04, 0.07), vec3(0.55, 0.65, 0.8), uDay)
            + twilight * dusk * 0.5;
          vec3 under = mix(vec3(0.01, 0.015, 0.03), vec3(0.05, 0.08, 0.15), uDay);
          lit = mix(lit, vec3(0.04, 0.015, 0.015), uDread);
          // underside lit by the lava with dread
          under = mix(under, vec3(0.5, 0.08, 0.01), uDread);
          col = mix(col, mix(under, lit, shade), c * 0.92);
        }
        // meteors from dread 0.4, up to 12 by 1: slow burning streaks, each
        // falling to the horizon over 10-24 s, then a new one somewhere else
        float meteors = smoothstep(0.4, 1.0, uDread);
        vec2 q = vec2(atan(d.x, -d.z), h);
        for (int i = 0; i < 12; i++) {
          float fi = float(i);
          if (fi >= meteors * 12.0) break;
          float period = 10.0 + 14.0 * hash(vec2(fi, 1.0));
          float phase = uTime / period + hash(vec2(fi, 2.0));
          float age = fract(phase);
          vec2 seed = vec2(fi, floor(phase));
          vec2 start = vec2((hash(seed) - 0.5) * 1.8, 0.6 + 0.2 * hash(seed + 3.0));
          vec2 fall = vec2((hash(seed + 5.0) - 0.5) * 0.5, -0.85);
          vec2 head = start + fall * age;
          vec2 tail = head - normalize(fall) * (0.1 + 0.12 * hash(seed + 7.0));
          vec2 pa = q - tail;
          vec2 ba = head - tail;
          float k = clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0);
          float dist = length(pa - ba * k);
          // fades in as it enters, and the last in line with it
          float fade = smoothstep(0.0, 0.1, age) * clamp(meteors * 12.0 - fi, 0.0, 1.0);
          vec3 trail = mix(vec3(0.6, 0.05, 0.0), vec3(1.6, 0.7, 0.2), k * k);
          col += fade * (trail * k * (smoothstep(0.003, 0.0, dist) * 2.0 + exp(-dist * 250.0) * 0.4)
            + vec3(2.0, 1.4, 0.8) * exp(-length(q - head) * 400.0) * 3.0);
        }
        col += uFlashColour * uFlash * smoothstep(-0.05, 0.3, h);
        gl_FragColor = vec4(col, 1.0);
      }
    `,
    depthTest: false,
    depthWrite: false,
  }),
);
sky.frustumCulled = false;
sky.renderOrder = -1;
scene.add(sky);

// --- land: scrolling plain, rising into rock and lava with dread -------------

// After the darksky.io lava-error page: rotated fbm ridges, lit per pixel,
// with lava filling the valleys. Here the ridges displace a mesh (that page
// raymarches the full screen) and the lava is a flat sea at the plain's level.
// Only seen with dread: calm looks up past the horizon.
// Shared by the vertex shader (height) and fragment shader (normals, mask).
const terrain = `
uniform float uScroll, uRise, uLavaLine;
float ridges(vec2 xz) {
  vec2 q = (xz - vec2(0.0, uScroll)) * 0.15;
  float h = 0.0;
  float a = 0.5;
  mat2 m = mat2(0.8, -0.6, 0.6, 0.8);
  for (int i = 0; i < 6; i++) {
    h += a * vnoise(q);
    q = m * q * 2.1;
    a *= 0.5;
  }
  return h;
}
float terrain(vec2 xz) {
  return uRise * (max(ridges(xz), uLavaLine) - uLavaLine) * 2.5;
}
`;

const floor = new THREE.Mesh(
  // ~0.5 m between vertices, fine enough for the ridges to read as solid
  new THREE.PlaneGeometry(240, 240, 480, 480),
  new THREE.ShaderMaterial({
    uniforms: {
      uHorizon: { value: horizon },
      uTime: { value: 0 },
      uScroll: { value: 0 },
      uRise: { value: 0 },
      uLavaLine: { value: 0 },
      uBeat: { value: 0 },
      uFlash: { value: 0 },
      uFlashColour: { value: flashColour },
    },
    vertexShader: `
      varying vec3 vWorld;
      ${noise}
      ${terrain}
      void main() {
        vec4 w = modelMatrix * vec4(position, 1.0);
        w.y += terrain(w.xz);
        vWorld = w.xyz;
        gl_Position = projectionMatrix * viewMatrix * w;
      }
    `,
    fragmentShader: `
      uniform vec3 uHorizon, uFlashColour;
      uniform float uTime, uBeat, uFlash;
      varying vec3 vWorld;
      ${noise}
      ${terrain}
      void main() {
        vec2 xz = vWorld.xz;
        vec2 p = xz - vec2(0.0, uScroll);

        // rock: normal from the height field, lit from above and behind the
        // ridges, with a sheen, and red where it rises out of the lava
        float e = 0.08;
        vec3 n = normalize(vec3(terrain(xz - vec2(e, 0.0)) - terrain(xz + vec2(e, 0.0)), 2.0 * e,
                                terrain(xz - vec2(0.0, e)) - terrain(xz + vec2(0.0, e))));
        vec3 rd = normalize(vWorld - cameraPosition);
        vec3 l = normalize(vec3(0.3, 1.0, -0.6));
        vec3 rock = vec3(0.09, 0.065, 0.06) * max(dot(n, l), 0.0)
          + vec3(0.06, 0.05, 0.06) * pow(max(dot(reflect(-l, n), -rd), 0.0), 8.0);
        vec3 hot = vec3(1.0, 0.078, 0.008) * 1.7;
        rock += hot * exp(-vWorld.y * 4.0) * 0.35 * smoothstep(0.0, 0.1, uRise);
        vec3 col = rock;

        // lava: hotter the deeper the valley, flowing, with drifting crust
        float h = ridges(xz);
        float depth = uLavaLine - h;
        float flow = fbm(p * 0.3 + uTime * vec2(0.05, 0.08));
        vec3 lava = mix(vec3(0.7, 0.0, 0.0), hot, smoothstep(0.0, 0.1, depth) * smoothstep(0.25, 0.65, flow));
        lava = mix(lava, vec3(0.05, 0.01, 0.0), smoothstep(0.55, 0.75, fbm(p * 0.8 - uTime * 0.03)) * 0.7);
        lava *= 1.0 + uBeat * 0.6;
        col = mix(col, lava, smoothstep(0.01, 0.0, -depth) * smoothstep(0.0, 0.05, uRise));
        col += uFlashColour * uFlash * 0.15;

        float dist = length(xz - cameraPosition.xz);
        col = mix(col, uHorizon, smoothstep(20.0, 100.0, dist));
        gl_FragColor = vec4(col, 1.0);
      }
    `,
  }),
);
floor.rotation.x = -Math.PI / 2;
floor.position.z = -100;
floor.frustumCulled = false;
scene.add(floor);

// --- embers: sparks rising off the lava, more with dread ---------------------

const embers = 400;
const emberSeeds = new Float32Array(embers * 3);
const emberRanks = new Float32Array(embers);
for (let i = 0; i < embers; i++) {
  emberSeeds.set(
    [THREE.MathUtils.randFloatSpread(50), THREE.MathUtils.randFloat(0, 47), Math.random()],
    i * 3,
  );
  emberRanks[i] = i / embers;
}
const emberGeometry = new THREE.BufferGeometry();
// position carries the seed (x, z offset, phase); the shader places the spark
emberGeometry.setAttribute("position", new THREE.BufferAttribute(emberSeeds, 3));
emberGeometry.setAttribute("aRank", new THREE.BufferAttribute(emberRanks, 1));
const ember = new THREE.Points(
  emberGeometry,
  new THREE.ShaderMaterial({
    uniforms: {
      uTime: { value: 0 },
      uScroll: { value: 0 },
      uLevel: { value: 0 },
      uSize: { value: 80 * renderer.getPixelRatio() },
    },
    vertexShader: `
      attribute float aRank;
      uniform float uTime, uScroll, uLevel, uSize;
      varying float vAlpha;
      void main() {
        float phase = position.z;
        float life = fract(uTime * (0.08 + 0.12 * fract(phase * 7.1)) + phase);
        float t = uTime * (0.8 + 0.4 * phase);
        vec3 p = vec3(position.x, 0.0, -45.0 + mod(position.y + uScroll, 47.0));
        p.y = mix(0.0, 3.0 + 3.0 * fract(phase * 3.7), pow(life, 1.3));
        p.x += (sin(t * 2.0 + phase * 10.0) * 0.3 + cos(t * 4.5 + phase * 5.0) * 0.1) * life;
        p.z += (cos(t * 2.3 + phase * 8.0) * 0.3 + sin(t * 5.1 + phase * 6.0) * 0.1) * life;
        vAlpha = smoothstep(0.0, 0.1, life) * smoothstep(1.0, 0.7, life)
          * clamp((uLevel - aRank) * 20.0, 0.0, 1.0);
        vec4 mv = modelViewMatrix * vec4(p, 1.0);
        gl_PointSize = uSize / -mv.z;
        gl_Position = projectionMatrix * mv;
      }
    `,
    fragmentShader: `
      varying float vAlpha;
      void main() {
        float a = smoothstep(0.5, 0.0, length(gl_PointCoord - 0.5));
        gl_FragColor = vec4(vec3(1.6, 0.35, 0.07) * a * a * vAlpha, 1.0);
      }
    `,
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
  }),
);
ember.frustumCulled = false;
scene.add(ember);

// --- rain: streaks falling in a box in front of the camera ------------------

const drops = 1500;
const seeds = new Float32Array(drops * 2 * 3);
const ends = new Float32Array(drops * 2);
for (let i = 0; i < drops; i++) {
  const x = THREE.MathUtils.randFloatSpread(30);
  const z = THREE.MathUtils.randFloat(-35, 5);
  const phase = Math.random();
  seeds.set([x, z, phase, x, z, phase], i * 6);
  ends.set([0, 1], i * 2);
}
const rainGeometry = new THREE.BufferGeometry();
// position carries the seed (x, z, phase); the shader places the drop
rainGeometry.setAttribute("position", new THREE.BufferAttribute(seeds, 3));
rainGeometry.setAttribute("aEnd", new THREE.BufferAttribute(ends, 1));
const rain = new THREE.LineSegments(
  rainGeometry,
  new THREE.ShaderMaterial({
    uniforms: { uTime: { value: 0 }, uRain: { value: 0 } },
    vertexShader: `
      attribute float aEnd;
      uniform float uTime, uRain;
      varying float vAlpha;
      void main() {
        float top = 12.0;
        float y = top - mod(position.z * top + uTime * 16.0, top);
        // wind: a slowly swelling breeze plus gusts that sweep across the
        // field in waves, left to right and from the back; as slope, metres
        // sideways per metre fallen
        float gust = 0.5 + 0.5 * sin(uTime * 0.5 - position.x * 0.12 + position.y * 0.05);
        float slope = 0.1 + 0.08 * sin(uTime * 0.07) + 0.45 * gust * gust * gust;
        float fallen = top - y - aEnd * 0.6;
        vec3 p = vec3(position.x - 3.0 + slope * fallen, y + aEnd * 0.6, position.y);
        vAlpha = (1.0 - aEnd * 0.9) * uRain;
        gl_Position = projectionMatrix * modelViewMatrix * vec4(p, 1.0);
      }
    `,
    fragmentShader: `
      varying float vAlpha;
      void main() {
        gl_FragColor = vec4(vec3(0.6, 0.8, 1.0), vAlpha * 0.07);
      }
    `,
    transparent: true,
    depthWrite: false,
    blending: THREE.AdditiveBlending,
  }),
);
rain.frustumCulled = false;
scene.add(rain);

// --- post: bloom, then a CRT that comes in with dread, none when calm: curvature,
// wandering rows, tearing, colour fringes, scanlines, flicker, grain ---------

const composer = new EffectComposer(renderer);
composer.addPass(new RenderPass(scene, camera));
const bloom = new UnrealBloomPass(new THREE.Vector2(innerWidth, innerHeight), 0.5, 0.5, 0.7);
composer.addPass(bloom);
const glitch = new ShaderPass({
  uniforms: {
    tDiffuse: { value: null },
    uTime: { value: 0 },
    uGlitch: { value: 0 },
    uDread: { value: 0 },
    uBeat: { value: 0 },
  },
  vertexShader: `
    varying vec2 vUv;
    void main() {
      vUv = uv;
      gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
    }
  `,
  fragmentShader: `
    uniform sampler2D tDiffuse;
    uniform float uTime, uGlitch, uDread, uBeat;
    varying vec2 vUv;
    float rand(vec2 p) {
      return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
    }
    void main() {
      float tick = floor(uTime * 20.0);
      // the CRT is all dread: none of it when calm, full at 1. Tube curvature
      vec2 p = vUv * 2.0 - 1.0;
      p *= 1.0 + dot(p, p) * 0.18 * uDread;
      vec2 uv = p * 0.5 + 0.5;
      // with dread rows wander: a slow wave plus per-line jitter
      uv.x += sin(uv.y * 40.0 + uTime * 3.0) * 0.002 * uDread
        + (rand(vec2(floor(uv.y * 300.0), floor(uTime * 30.0))) - 0.5) * 0.005 * uDread * uDread;
      // tearing on events, and in short bursts with dread
      float r = rand(vec2(floor(uv.y * 24.0), tick));
      float tear = uGlitch + 0.3 * uDread * step(0.95, rand(vec2(tick, 3.0)));
      uv.x += (r - 0.5) * 0.1 * tear * step(0.75, r);
      // colour fringes, wider towards the edges
      float ca = (0.0075 * uDread + 0.012 * uGlitch + 0.003 * uBeat) * (1.0 + dot(p, p));
      vec3 c = vec3(texture2D(tDiffuse, uv + vec2(ca, 0.0)).r,
                    texture2D(tDiffuse, uv).g,
                    texture2D(tDiffuse, uv - vec2(ca, 0.0)).b);
      // muted when calm (80% saturation), oversaturated with dread (160%)
      c = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, 0.8 + 0.8 * uDread);
      c = max(c, 0.0);
      // scanlines and aperture grille
      c *= 1.0 - 0.47 * uDread * (0.5 + 0.5 * sin(gl_FragCoord.y * 1.6));
      c *= 1.0 - 0.15 * uDread * (0.5 + 0.5 * sin(gl_FragCoord.x * 2.1));
      // rolling refresh bar, flicker and grain
      c *= 1.0 + 0.18 * uDread * smoothstep(0.85, 1.0, sin((vUv.y - uTime * 0.12) * 6.2832));
      c *= 1.0 - 0.1 * uDread * rand(vec2(tick, 1.0));
      c = max(c + (rand(vUv + fract(uTime)) - 0.5) * 0.095 * uDread, 0.0);
      // vignette, and black past the tube's edge
      c *= 1.0 - dot(p, p) * 0.55 * uDread;
      // (edge width 0 when calm, or the border pixels would darken)
      float w = 0.008 * uDread + 1e-5;
      vec2 edge = smoothstep(0.0, w, uv) * smoothstep(0.0, w, 1.0 - uv);
      gl_FragColor = vec4(c * edge.x * edge.y, 1.0);
    }
  `,
});
composer.addPass(glitch);
composer.addPass(new OutputPass());

addEventListener("resize", () => {
  camera.aspect = innerWidth / innerHeight;
  camera.updateProjectionMatrix();
  renderer.setSize(innerWidth, innerHeight);
  composer.setSize(innerWidth, innerHeight);
});

// --- frame --------------------------------------------------------------------

// heartbeat as in the .scd: lub-dub 0.28 s apart, 48 -> 72 bpm from dread 0.3
let beatPhase = 0;
function heartbeat(dt) {
  const level = THREE.MathUtils.clamp((state.dread - 0.3) / 0.7, 0, 1);
  beatPhase += (dt * (48 + 24 * level)) / 60;
  const since = (beatPhase % 1) / ((48 + 24 * level) / 60);
  const lub = Math.exp(-since * 12);
  const dub = since > 0.28 ? 0.7 * Math.exp(-(since - 0.28) * 12) : 0;
  return level * (lub + dub);
}

const timer = new THREE.Timer();
timer.connect(document);
let scroll = 0;
const clouds = new THREE.Vector2();

function frame(timestamp) {
  timer.update(timestamp);
  const dt = Math.min(timer.getDelta(), 0.1);
  const t = timer.getElapsed();

  const follow = 1 - Math.exp(-dt / 1.0);
  for (const k of Object.keys(target)) state[k] += (target[k] - state[k]) * follow;
  // activity as in the .scd: events per minute, decaying over ~60 s, 30 = 1
  eventRate *= Math.exp(-dt / 60);
  state.activity = Math.min(eventRate / 30, 1);

  fx.flash *= Math.exp(-dt * 4);
  fx.glitch *= Math.exp(-dt * 3);
  // critical strobes like lightning while it fades
  const flash = fx.lightning ? fx.flash * (Math.random() < 0.5 ? 1 : 0.15) : fx.flash;
  const beat = heartbeat(dt);

  // fullness 0 puts the sun well below the horizon, 1 high in the view
  const elevation = THREE.MathUtils.lerp(-0.25, 0.42, state.fullness);
  const day = THREE.MathUtils.smoothstep(elevation, -0.12, 0.2);
  horizon.lerpColors(nightHorizon, dayHorizon, day).lerp(dreadHorizon, state.dread);
  zenith.lerpColors(nightZenith, dayZenith, day).lerp(dreadZenith, state.dread);
  scroll += dt * (0.5 + 6 * state.engine);
  clouds.x += dt * (0.01 + 0.04 * state.dread);
  clouds.y -= dt * 0.006;

  const shake = 0.012 * state.engine;
  camera.position.set(
    cameraBase.x + (Math.random() - 0.5) * shake,
    cameraBase.y + (Math.random() - 0.5) * shake,
    cameraBase.z,
  );
  // calm looks 32 degrees up, the horizon just below the view; dread tilts
  // it down to 12, the horizon ~70% down, as the land rises
  const pitch = THREE.MathUtils.degToRad(
    THREE.MathUtils.lerp(32, 12, THREE.MathUtils.smoothstep(state.dread, 0.2, 0.7)),
  );
  camera.lookAt(lookAt.setY(cameraBase.y + (cameraBase.z - lookAt.z) * Math.tan(pitch)));
  camera.updateMatrixWorld();

  const s = sky.material.uniforms;
  s.uDread.value = state.dread;
  s.uSun.value.set(0, elevation, -1).normalize();
  s.uDay.value = day;
  s.uTime.value = t;
  // cloud cover drifts on its own, over a few minutes
  s.uCover.value = 0.45 + 0.2 * Math.sin(t / 90);
  s.uCello.value = state.cello;
  s.uClouds.value.copy(clouds);
  s.uFlash.value = flash;

  const f = floor.material.uniforms;
  f.uTime.value = t;
  f.uScroll.value = scroll;
  // the ground rises into rock and the lava fills in from dread 0.3
  const rise = THREE.MathUtils.smoothstep(state.dread, 0.3, 1);
  f.uRise.value = rise;
  f.uLavaLine.value = 0.43 * rise;
  ember.material.uniforms.uTime.value = t;
  ember.material.uniforms.uScroll.value = scroll;
  ember.material.uniforms.uLevel.value = rise;
  f.uBeat.value = beat;
  f.uFlash.value = flash;

  rain.material.uniforms.uTime.value = t;
  rain.material.uniforms.uRain.value = state.rain;


  bloom.strength = 0.5 + beat * 0.9 + flash * 0.5;
  glitch.uniforms.uTime.value = t;
  glitch.uniforms.uGlitch.value = fx.glitch + 0.1 * state.activity;
  glitch.uniforms.uDread.value = state.dread;
  glitch.uniforms.uBeat.value = beat;

  composer.render(dt);

  activityOut.value = state.activity.toFixed(2);

  requestAnimationFrame(frame);
}
requestAnimationFrame(frame);
