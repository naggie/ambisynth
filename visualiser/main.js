// Copyright (C) 2026 Cal Bryant
//
// This program is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// This program is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with this program.  If not, see <https://www.gnu.org/licenses/>.
//
// ambisynth visualiser: the interactive drone's state as a scene. Calm is a
// physically lit sky (three's Sky.js model) with sun, moon, stars, moving 3D
// clouds and rain, night to day with fullness, and no land in view. Dread
// drains it to black and red: the view tilts down to rock and a cold lava
// field that melts (dread 0.4 to 0.7), the sun goes, meteors fall, the
// heartbeat pulses the glow and the screen quakes.
// Events (Python logging levels, as in ../ambient-drone-interactive.scd)
// flash and glitch; critical is lightning.
//
// The values come from a temporary control panel until the synth
// streams its own (TODO). Rain is its own control, to follow the level of
// the .scd's rain layer once streamed. Mapping mirrors the sound where the
// .scd says how: rumble and heartbeat from dread 0.3, heartbeat 48 -> 72 bpm.

import * as THREE from "three";
import { EffectComposer } from "three/addons/postprocessing/EffectComposer.js";
import { OutputPass } from "three/addons/postprocessing/OutputPass.js";
import { FullScreenQuad } from "three/addons/postprocessing/Pass.js";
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
  critical: { colour: [0.8, 0.85, 1], flash: 0.25, glitch: 1 },
  error: { colour: [1, 0.12, 0.03], flash: 0.6, glitch: 0.6 },
  warning: { colour: [1, 0.55, 0.1], flash: 0.3, glitch: 0.25 },
  info: { colour: [0.3, 0.7, 1], flash: 0.1, glitch: 0.05 },
  debug: { colour: [0.3, 0.7, 1], flash: 0.03, glitch: 0 },
};
const fx = { flash: 0, glitch: 0, bolt: 0, boltSeed: 0, boltX: 0 };
const flashColour = new THREE.Color();

function event(level) {
  const l = levels[level];
  flashColour.setRGB(...l.colour);
  fx.flash = Math.max(fx.flash, l.flash);
  fx.glitch = Math.max(fx.glitch, l.glitch);
  if (level === "critical") {
    fx.bolt = 1;
    fx.boltSeed = Math.random() * 100;
    fx.boltX = THREE.MathUtils.randFloatSpread(1.2);
  }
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

// the land fades into this; it is only seen with dread, so it need only
// roughly match the sky's horizon (the sky's dread colour is the same)
const horizon = new THREE.Color();
const nightHorizon = new THREE.Color(0.012, 0.02, 0.05);
const dayHorizon = new THREE.Color(0.12, 0.26, 0.5);
const dreadHorizon = new THREE.Color(0.3, 0.03, 0.01);

// --- sky: scattering, sun, moon, stars, clouds, meteors, lightning ----------

const sky = new THREE.Mesh(
  new THREE.PlaneGeometry(2, 2),
  new THREE.ShaderMaterial({
    uniforms: {
      uProjInv: { value: camera.projectionMatrixInverse },
      uCamWorld: { value: camera.matrixWorld },
      uSun: { value: new THREE.Vector3() },
      uDay: { value: 0 },
      uTime: { value: 0 },
      uDread: { value: 0 },
      uCover: { value: 0 },
      uRain: { value: 0 },
      uCello: { value: 0 },
      uWind: { value: new THREE.Vector2() },
      uFlash: { value: 0 },
      uFlashColour: { value: flashColour },
      uBolt: { value: 0 },
      uBoltSeed: { value: 0 },
      uBoltX: { value: 0 },
    },
    vertexShader: fullscreenVertex,
    fragmentShader: `
      uniform vec3 uSun, uFlashColour;
      uniform float uDay, uTime, uDread, uCover, uRain, uCello, uFlash;
      uniform float uBolt, uBoltSeed, uBoltX;
      uniform vec2 uWind;
      varying vec3 vDir;
      ${noise}

      const float PI = 3.141592653589793;
      // Sky.js scales its output for exposure ~0.5; the renderer runs at 0.85 and
      // the sun sits low in view, where the haze around it is brightest
      const float SKY_GAIN = 0.3;
      // the sun's path, 35 degrees right of the view's centre
      const float SUN_YAW = 0.61;
      // cloud slab, in metres-ish above the camera
      const float CLOUD_BASE = 25.0;
      const float CLOUD_DEPTH = 20.0;

      // --- scattering: three's examples/jsm/objects/Sky.js (Preetham et al.),
      // its constants and formulas as they are there
      const vec3 totalRayleigh = vec3(5.804542996261093E-6, 1.3562911419845635E-5, 3.0265902468824876E-5);
      const vec3 MieConst = vec3(1.8399918514433978E14, 2.7798023919660528E14, 4.0790479543861094E14);
      float sunIntensity(float zenithCos) {
        zenithCos = clamp(zenithCos, -1.0, 1.0);
        return 1000.0 * max(0.0, 1.0 - exp(-((1.6110731556870734 - acos(zenithCos)) / 1.5)));
      }
      float rayleighPhase(float c) {
        return 0.05968310365946075 * (1.0 + c * c);
      }
      float hgPhase(float c, float g) {
        float g2 = g * g;
        return 0.07957747154594767 * (1.0 - g2) / pow(1.0 - 2.0 * g * c + g2, 1.5);
      }
      // what survives the air along dir: blue lost first, so low sun is red
      vec3 extinction(vec3 dir, vec3 betaR, vec3 betaM) {
        float zenith = acos(max(0.0, dir.y));
        float inv = 1.0 / (cos(zenith) + 0.15 * pow(93.885 - zenith * 180.0 / PI, -1.253));
        return exp(-(betaR * 8.4e3 + betaM * 1.25e3) * inv);
      }
      vec3 skyColour(vec3 dir, vec3 sun, vec3 betaR, vec3 betaM, float sunE) {
        vec3 fex = extinction(dir, betaR, betaM);
        float c = dot(dir, sun);
        vec3 ratio = (betaR * rayleighPhase(c * 0.5 + 0.5) + betaM * hgPhase(c, 0.9)) / (betaR + betaM);
        vec3 lin = pow(sunE * ratio * (1.0 - fex), vec3(1.5));
        lin *= mix(vec3(1.0), pow(sunE * ratio * fex, vec3(0.5)), clamp(pow(1.0 - sun.y, 5.0), 0.0, 1.0));
        return ((lin + 0.1 * fex) * 0.04 + vec3(0.0, 0.0003, 0.00075)) * SKY_GAIN;
      }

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

      // clouds: a coverage map (big shapes, drifting on the wind) eroded by
      // finer, slowly churning detail; the threshold rises with height in
      // the slab, so bases are flat and tops round off
      float fbm4(vec2 p) {
        float v = 0.0;
        float a = 0.5;
        for (int i = 0; i < 4; i++) {
          v += a * vnoise(p);
          p = p * 2.03 + vec2(1.7, 9.2);
          a *= 0.5;
        }
        return v;
      }
      float cloudDensity(vec3 p) {
        float hf = (p.y - CLOUD_BASE) / CLOUD_DEPTH;
        vec2 xz = p.xz * 0.035 + uWind;
        float n = fbm4(xz) * 0.7 + fbm4(xz * 3.1 + uWind * 0.6 + uTime * 0.01) * 0.3;
        float edge = mix(0.72, 0.3, uCover);
        return smoothstep(edge, edge + 0.25, n - hf * hf * 0.2)
          * smoothstep(0.0, 0.05, hf) * smoothstep(1.0, 0.85, hf);
      }

      float segDist(vec2 p, vec2 a, vec2 b) {
        vec2 pa = p - a;
        vec2 ba = b - a;
        return length(pa - ba * clamp(dot(pa, ba) / dot(ba, ba), 0.0, 1.0));
      }

      void main() {
        vec3 d = normalize(vDir);
        float h = d.y;
        float calm = 1.0 - smoothstep(0.0, 0.6, uDread);
        float night = 1.0 - uDay;
        vec2 q = vec2(atan(d.x, -d.z), h);

        // rain thickens the air: hazier, and much dimmer under the cloud
        float turbidity = 2.0 + 4.0 * uRain;
        vec3 betaR = totalRayleigh * (1.0 + uRain);
        // (less haze than Sky.js's 0.005: its glare around the sun filled the view)
        vec3 betaM = 0.434 * (0.2 * turbidity * 10e-18) * MieConst * 0.0012;
        float sunE = sunIntensity(uSun.y);
        vec3 sunFex = extinction(uSun, betaR, betaM);
        vec3 col = skyColour(d, uSun, betaR, betaM, sunE) * (1.0 - 0.7 * uRain);
        // squeeze the sky's highlights: around a sun in view the model runs
        // to several times the blue sky, and tone mapping alone clipped a
        // third of the screen to white with the disc lost in it. Blue sky
        // (~0.1) is barely touched; the disc, added later, stands out
        col /= 1.0 + dot(col, vec3(0.2126, 0.7152, 0.0722)) * 0.5;
        // sunset: an orange glow low in the sky, strongest towards the sun,
        // swelling as the sun nears the horizon and gone by ~10 degrees
        // above or below it. The scattering model alone reddened only the
        // sun and a pale band, which the squeeze above dulled further
        float sunset = exp(-pow((uSun.y - 0.02) / 0.1, 2.0)) * (1.0 - uRain);
        float towards = max(dot(normalize(d.xz + vec2(1e-5)), normalize(uSun.xz)), 0.0);
        // (tall: the calm view looks 32 degrees up, the horizon just out of
        // shot, so a glow hugging it barely showed)
        float low = exp(-max(h, 0.0) * 2.5);
        col += sunset * low * (vec3(1.0, 0.38, 0.08) * pow(towards, 2.0) * 0.9 + vec3(0.7, 0.28, 0.1) * 0.07);
        // rain closes the sky over in flat grey, a few times the zenith's
        // brightness (cloud scatters more than clear blue sky),
        // hiding the glare around the sun
        vec3 zenithCol = skyColour(vec3(0.0, 1.0, 0.0), uSun, betaR, betaM, sunE);
        col = mix(col, vec3(dot(zenithCol, vec3(0.3, 0.4, 0.3))) * vec3(2.7, 2.85, 3.0), uRain * 0.85);
        // night: a deep blue floor and airglow, faint green low down
        col += night * (vec3(0.0015, 0.003, 0.008) + vec3(0.004, 0.012, 0.005) * exp(-max(h, 0.0) * 10.0));
        col = mix(col, mix(vec3(0.3, 0.03, 0.01), vec3(0.0), pow(clamp(h, 0.0, 1.0), 0.45)), uDread);

        // stars on a sphere that turns with the sun, about the same east-west
        // axis, so they rise and set with the day/night cycle. Two layers:
        // sparse brighter stars and many faint ones, plus the Milky Way
        // The sun's path runs at azimuth SUN_YAW, off centre; dy is the view
        // in a frame turned to face it, where the sun is at (0, y, -z)
        float cy = cos(SUN_YAW);
        float sy = sin(SUN_YAW);
        vec3 dy = vec3(d.x * cy + d.z * sy, d.y, -d.x * sy + d.z * cy);
        vec3 sunY = vec3(0.0, uSun.y, -sqrt(1.0 - uSun.y * uSun.y));
        float sunAngle = asin(uSun.y);
        vec3 ds = vec3(dy.x, dy.y * cos(sunAngle) + dy.z * sin(sunAngle),
                       -dy.y * sin(sunAngle) + dy.z * cos(sunAngle));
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
        col += sky * night * (1.0 - 0.7 * uDread) * (1.0 - uRain);

        // moon: fixed among the stars 44 degrees from the sun, so it rides
        // with them and shows a crescent, lit on its sun side, the rest faint
        // with earthshine. A sphere shaded by the real sun direction, so the
        // phase follows from where it sits
        vec3 moonS = normalize(vec3(-0.35, 0.6, -0.72));
        vec3 moon = vec3(moonS.x, moonS.y * cos(sunAngle) - moonS.z * sin(sunAngle),
                         moonS.y * sin(sunAngle) + moonS.z * cos(sunAngle));
        float moonLit = (1.0 - dot(moon, sunY)) * 0.5 * smoothstep(-0.05, 0.1, moon.y) * night;
        // back to the world frame, for the clouds' moonlight
        vec3 moonW = vec3(moon.x * cy - moon.z * sy, moon.y, moon.x * sy + moon.z * cy);
        vec3 mu = normalize(cross(moon, vec3(0.0, 1.0, 0.0)));
        vec3 mv = cross(mu, moon);
        vec2 mo = vec2(dot(dy, mu), dot(dy, mv)) / 0.01;
        float mr = length(mo);
        if (mr < 1.0 && dot(dy, moon) > 0.0) {
          vec3 n = mu * mo.x + mv * mo.y - moon * sqrt(1.0 - mr * mr);
          float maria = 0.75 + 0.25 * smoothstep(0.3, 0.7, fbm(mo * 2.5 + 4.0));
          vec3 surface = vec3(0.9, 0.88, 0.82) * maria * (max(dot(n, sunY), 0.0) * 1.5 + 0.02);
          float a = smoothstep(1.0, 0.85, mr) * smoothstep(-0.02, 0.02, h) * (1.0 - uDread) * (1.0 - uRain);
          // it hides the stars at night; by day it is lit sky on lit sky
          col = col * (1.0 - a * night) + surface * a;
        }

        // sun: 0.53 degrees across, darker towards its rim, its colour what
        // gets through the air, so red and dim at the horizon
        float r = acos(clamp(dot(d, uSun), -1.0, 1.0)) / 0.00465;
        float limb = 1.0 - 0.6 * (1.0 - sqrt(max(1.0 - r * r, 0.0)));
        vec3 sunDisc = calm * (1.0 - uRain) * smoothstep(1.0, 0.8, r) * limb * min(sunE * sunFex, vec3(80.0)) * 0.025;
        col += uCello * calm * vec3(0.4, 0.7, 1.0) * exp(-abs(h) * 25.0) * 0.8;

        // clouds: marched through the slab, lit by the sun (the moon at
        // night) with a forward-scattering lobe for silver linings, a powder
        // term for dark, dense cores, the sky's own colour as ambient, the
        // lava from below with dread and the lightning from within
        // how much of what lies beyond the clouds gets through
        float clear = 1.0;
        if (h > 0.01) {
          float t0 = CLOUD_BASE / h;
          float t1 = min((CLOUD_BASE + CLOUD_DEPTH) / h, t0 + 120.0);
          // 24 steps, each started at a per-pixel offset to hide banding. The
          // offset is interleaved gradient noise (Jimenez 2014), which spreads
          // evenly between neighbours: white noise (a hash) left the cloud
          // edges speckled at 16 steps
          float stepLen = (t1 - t0) / 24.0;
          float ign = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
          float t = t0 + stepLen * ign;
          bool bySun = uSun.y > -0.08;
          vec3 light = bySun ? uSun : moonW;
          vec3 lightCol = bySun ? sunE * sunFex * 0.0088 * SKY_GAIN : vec3(0.6, 0.7, 0.9) * moonLit * 0.04;
          lightCol *= calm;
          vec3 ambient = zenithCol + night * vec3(0.002, 0.004, 0.01);
          ambient = mix(ambient, vec3(0.02, 0.004, 0.002), uDread);
          // isotropic plus a forward lobe, capped so rims glow without blowing out
          float phase = 0.5 + 0.5 * min(hgPhase(dot(d, light), 0.6) * 4.0 * PI, 1.8);
          vec3 boltDir = normalize(vec3(sin(uBoltX) * 0.907, 0.42, -cos(uBoltX) * 0.907));
          vec3 boltPos = boltDir * (CLOUD_BASE / 0.42 + 4.0);
          float T = 1.0;
          vec3 scat = vec3(0.0);
          for (int i = 0; i < 24; i++) {
            vec3 p = d * t;
            float dens = cloudDensity(p);
            if (dens > 0.01) {
              float lightT = exp(-cloudDensity(p + light * 6.0) * 3.0 * (1.0 + uRain));
              float powder = 1.0 - exp(-dens * 6.0);
              float hf = (p.y - CLOUD_BASE) / CLOUD_DEPTH;
              vec3 S = lightCol * lightT * phase * powder + ambient * (0.5 + 0.5 * hf);
              S += vec3(1.0, 0.15, 0.02) * (1.0 - hf) * uDread * 0.4;
              // undersides catch the sunset glow
              S += vec3(0.6, 0.22, 0.06) * (1.0 - hf) * sunset * calm * 0.3;
              S += vec3(0.8, 0.85, 1.0) * uBolt * 6.0 * exp(-length(p - boltPos) / 10.0);
              // rain clouds are darker
              S *= 1.0 - 0.7 * uRain;
              float a = exp(-dens * 0.22 * (1.0 + uRain) * stepLen);
              scat += T * S * (1.0 - a);
              T *= a;
              if (T < 0.02) break;
            }
            t += stepLen;
          }
          // far clouds fade into the haze
          col = mix(col, col * T + scat, exp(-t0 * 0.004));
          clear = mix(1.0, T, exp(-t0 * 0.004));
        }
        // the disc only where the cloud in front is close to clear: drawn
        // before the clouds it was bright enough to show as a sharp circle
        // through all but the densest. Behind cloud, the cloud's own forward
        // scattering is the glow
        col += sunDisc * smoothstep(0.5, 0.95, clear);

        // meteors from dread 0.4, up to 12 by 1: slow burning streaks, each
        // falling 10-24 s. The head leaves a train that glows and fades over
        // a couple of seconds; it burns out early with a flash, some breaking
        // into fragments first; a new one starts somewhere else. Each is its
        // own size, 0.4-1.8x, most of them small: all one size looked cloned
        float meteors = smoothstep(0.4, 1.0, uDread);
        for (int i = 0; i < 12; i++) {
          float fi = float(i);
          if (fi >= meteors * 12.0) break;
          float period = 10.0 + 14.0 * hash(vec2(fi, 1.0));
          float phase = uTime / period + hash(vec2(fi, 2.0));
          float age = fract(phase);
          vec2 seed = vec2(fi, floor(phase));
          float burn = 0.55 + 0.35 * hash(seed + 11.0);
          float size = 0.4 + 1.4 * pow(hash(seed + 17.0), 2.0);
          vec2 start = vec2((hash(seed) - 0.5) * 1.8, 0.6 + 0.2 * hash(seed + 3.0));
          vec2 fall = vec2((hash(seed + 5.0) - 0.5) * 0.5, -0.85);
          float reach = min(age, burn);
          vec2 head = start + fall * reach;
          vec2 pa = q - start;
          vec2 ba = head - start;
          float k = clamp(dot(pa, ba) / max(dot(ba, ba), 1e-6), 0.0, 1.0);
          float dist = length(pa - ba * k);
          // seconds since the head passed this point of the path
          float since = (age - reach * k) * period;
          float fade = smoothstep(0.0, 0.05, age) * clamp(meteors * 12.0 - fi, 0.0, 1.0);
          vec3 trail = mix(vec3(0.5, 0.05, 0.0), vec3(1.6, 0.7, 0.2), exp(-since * 2.0));
          vec3 m = trail * (smoothstep(0.0025 * size, 0.0, dist) * 2.0 * exp(-since * 1.5)
            + exp(-dist * 250.0 / size) * 0.3 * exp(-since * 0.8)
            + exp(-dist * 120.0 / size) * 0.06 * exp(-since * 0.3));
          float burning = step(age, burn);
          m += vec3(2.0, 1.4, 0.8) * exp(-length(q - head) * 400.0 / size) * 3.0 * burning;
          // the flash as it burns out
          m += vec3(2.0, 1.6, 1.0) * exp(-length(q - head) * 150.0 / size) * 6.0 * (1.0 - burning) * exp(-(age - burn) * period * 3.0);
          if (hash(seed + 13.0) > 0.5) {
            float split = burn * 0.6;
            vec2 side = normalize(vec2(-fall.y, fall.x)) * max(reach - split, 0.0) * 0.08;
            float bits = burning * step(split, age);
            m += vec3(1.8, 1.0, 0.5) * (exp(-length(q - head - side) * 600.0 / size) + exp(-length(q - head + side * 0.7) * 600.0 / size)) * 1.5 * bits;
          }
          col += fade * m;
        }

        // lightning on critical: a jagged bolt from the cloud base down past
        // the horizon with one fork, the whole sky lit a little
        if (uBolt > 0.001) {
          float dm = 1.0;
          vec2 a = vec2(uBoltX, 0.42);
          vec2 fork = a;
          for (int i = 0; i < 10; i++) {
            vec2 b = vec2(a.x + (hash(vec2(uBoltSeed, float(i))) - 0.5) * 0.05, a.y - 0.045);
            dm = min(dm, segDist(q, a, b));
            if (i == 3) fork = b;
            a = b;
          }
          float df = 1.0;
          a = fork;
          for (int i = 0; i < 5; i++) {
            vec2 b = vec2(a.x + 0.012 + (hash(vec2(uBoltSeed + 7.0, float(i))) - 0.5) * 0.04, a.y - 0.035);
            df = min(df, segDist(q, a, b));
            a = b;
          }
          vec3 boltCol = vec3(0.85, 0.9, 1.0);
          col += uBolt * boltCol * (smoothstep(0.0025, 0.0, dm) * 8.0 + exp(-dm * 60.0) * 0.5
            + smoothstep(0.0018, 0.0, df) * 4.0 + exp(-df * 80.0) * 0.2 + 0.15);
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

// Cold lava comes first: from dread 0.3 the plain is mostly a dark field of
// set basalt (the line starts high, 0.6, so only the ridge tops show). From
// dread 0.4 its cracks glow, and by 0.7 (uMolten) it has melted, as the
// ridges rise and the line falls to 0.43. A sea mirroring the sky was tried
// first: it read as calm, not dread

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
      uMolten: { value: 0 },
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
      uniform float uTime, uBeat, uFlash, uMolten;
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
        rock += hot * exp(-vWorld.y * 4.0) * 0.35 * smoothstep(0.0, 0.1, uRise) * uMolten;
        vec3 col = rock;

        // lava: hotter the deeper the valley, flowing, with drifting crust.
        // (Voronoi plates with glowing cracks were tried: they read as a hex
        // grid)
        float h = ridges(xz);
        float depth = uLavaLine - h;
        float flow = fbm(p * 0.3 + uTime * vec2(0.05, 0.08));
        vec3 lava = mix(vec3(0.7, 0.0, 0.0), hot, smoothstep(0.0, 0.1, depth) * smoothstep(0.25, 0.65, flow));
        lava = mix(lava, vec3(0.05, 0.01, 0.0), smoothstep(0.55, 0.75, fbm(p * 0.8 - uTime * 0.03)) * 0.7);
        lava *= 1.0 + uBeat * 0.6;
        // cold lava: black basalt, rough crust, a faint glassy sheen at
        // grazing angles. Its cracks (an fbm contour, not Voronoi, which read
        // as a hex grid) glow as it heats, then it melts into the lava
        vec3 basalt = vec3(0.035, 0.03, 0.03) * (0.4 + 1.2 * fbm(p * 1.5))
          + uHorizon * 0.08 * pow(1.0 - abs(rd.y), 4.0);
        float crack = smoothstep(0.025, 0.0, abs(fbm(p * 0.7) - 0.5));
        basalt += hot * crack * smoothstep(0.0, 0.4, uMolten) * (1.0 + uBeat * 0.6);
        col = mix(col, mix(basalt, lava, smoothstep(0.3, 1.0, uMolten)), smoothstep(0.01, 0.0, -depth) * smoothstep(0.0, 0.05, uRise));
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
      varying vec3 vColour;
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
        // cooling as it rises: yellow, orange, dull red, then out; flickering
        vColour = life < 0.25 ? mix(vec3(2.0, 1.4, 0.5), vec3(1.6, 0.45, 0.08), life / 0.25)
          : mix(vec3(1.6, 0.45, 0.08), vec3(0.25, 0.02, 0.0), (life - 0.25) / 0.75);
        vColour *= 0.75 + 0.25 * sin(uTime * (15.0 + 10.0 * phase) + phase * 40.0);
        vec4 mv = modelViewMatrix * vec4(p, 1.0);
        gl_PointSize = uSize / -mv.z;
        gl_Position = projectionMatrix * mv;
      }
    `,
    fragmentShader: `
      varying float vAlpha;
      varying vec3 vColour;
      void main() {
        float a = smoothstep(0.5, 0.0, length(gl_PointCoord - 0.5));
        gl_FragColor = vec4(vColour * a * a * vAlpha, 1.0);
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
    uRise: { value: 0 },
    uHorizonY: { value: 0 },
    uNight: { value: 0 },
    uShake: { value: new THREE.Vector2() },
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
    uniform float uTime, uGlitch, uDread, uBeat, uRise, uHorizonY, uNight;
    uniform vec2 uShake;
    varying vec2 vUv;
    float rand(vec2 p) {
      return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453);
    }
    float vn(vec2 p) {
      vec2 i = floor(p);
      vec2 f = fract(p);
      vec2 u = f * f * (3.0 - 2.0 * f);
      return mix(mix(rand(i), rand(i + vec2(1.0, 0.0)), u.x),
                 mix(rand(i + vec2(0.0, 1.0)), rand(i + vec2(1.0, 1.0)), u.x), u.y);
    }
    void main() {
      float tick = floor(uTime * 20.0);
      // the CRT is all dread: none of it when calm, full at 1. Tube curvature
      vec2 p = vUv * 2.0 - 1.0;
      // scaled back so the corners land on the screen's: the picture bends
      // but fills it, with no black tube edge
      p *= (1.0 + dot(p, p) * 0.18 * uDread) / (1.0 + 0.36 * uDread);
      // the quake moves the whole picture, zoomed in by its reach so no
      // edge is dragged in
      vec2 uv = p * 0.5 * (1.0 - 0.012 * uDread) + 0.5 + uShake;
      // heat haze: hot air over the lava shimmers what is seen through it,
      // around and below the horizon, rising
      float haze = smoothstep(uHorizonY + 0.15, uHorizonY - 0.05, uv.y) * uRise;
      vec2 hp = uv * vec2(20.0, 40.0) - vec2(0.0, uTime * 1.5);
      uv += (vec2(vn(hp), vn(hp + 5.2)) - 0.5) * 0.006 * haze;
      // with dread rows wander: a slow wave plus per-line jitter
      uv.x += sin(uv.y * 40.0 + uTime * 3.0) * 0.002 * uDread
        + (rand(vec2(floor(uv.y * 300.0), floor(uTime * 30.0))) - 0.5) * 0.005 * uDread * uDread;
      // tearing on events, and in short bursts with dread
      float r = rand(vec2(floor(uv.y * 24.0), tick));
      float tear = uGlitch + 0.3 * uDread * step(0.95, rand(vec2(tick, 3.0)));
      uv.x += (r - 0.5) * 0.1 * tear * step(0.75, r);
      // colour fringes, wider towards the edges. Halved: at full strength
      // every meteor and the lava's edge split into a rainbow
      float ca = (0.00125 * uDread + 0.003 * uGlitch + 0.0005 * uBeat) * (1.0 + dot(p, p));
      vec3 c = vec3(texture2D(tDiffuse, uv + vec2(ca, 0.0)).r,
                    texture2D(tDiffuse, uv).g,
                    texture2D(tDiffuse, uv - vec2(ca, 0.0)).b);
      // night vision: dim light loses its colour and shifts blue, as rods
      // take over from cones (the Purkinje shift)
      float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
      c = mix(c, vec3(lum) * vec3(0.6, 0.75, 1.0) * 1.2, uNight * 0.6 * (1.0 - smoothstep(0.0, 0.5, lum)));
      // muted when calm (80% saturation), oversaturated with dread (160%)
      c = mix(vec3(dot(c, vec3(0.2126, 0.7152, 0.0722))), c, 0.8 + 0.8 * uDread);
      c = max(c, 0.0);
      // scanlines and aperture grille
      c *= 1.0 - 0.47 * uDread * (0.5 + 0.5 * sin(gl_FragCoord.y * 1.6));
      c *= 1.0 - 0.15 * uDread * (0.5 + 0.5 * sin(gl_FragCoord.x * 2.1));
      // rolling refresh bar, flicker and grain
      c *= 1.0 + 0.18 * uDread * smoothstep(0.85, 1.0, sin((vUv.y - uTime * 0.12) * 6.2832));
      c *= 1.0 - 0.1 * uDread * rand(vec2(tick, 1.0));
      // grain in 2x2 px cells, new 15 times a second, at half the old
      // strength: fresh 1 px grain every frame starved the video encoder,
      // and the lava blocked up around it
      vec2 grainCell = floor(gl_FragCoord.xy / 2.0) + fract(floor(uTime * 15.0) * 0.618034) * 1000.0;
      c = max(c + (rand(grainCell) - 0.5) * 0.05 * uDread, 0.0);
      // vignette
      c *= 1.0 - dot(p, p) * 0.55 * uDread;
      gl_FragColor = vec4(c, 1.0);
    }
  `,
});
composer.addPass(glitch);
// dither the 8-bit screen output (?render skips this pass): undithered, the dark sky gradients banded, and
// 8-bit AV1 (then YouTube's re-encode) widened the bands. Triangular noise
// of +-2 LSB, new every frame and the same in each channel so it lands in
// luma, is strong enough that the encoders keep some of it as grain
const output = new OutputPass();
output.uniforms.uTime = { value: 0 };
output.material.fragmentShader = output.material.fragmentShader
  .replace(
    "void main() {",
    `uniform float uTime;
    // Dave Hoskins' hash12: sin hashes break down at 4K pixel coordinates
    float hash12(vec2 p) {
      vec3 p3 = fract(vec3(p.xyx) * 0.1031);
      p3 += dot(p3, p3.yzx + 33.33);
      return fract((p3.x + p3.y) * p3.z);
    }
    void main() {`,
  )
  .replace(
    /}\s*$/,
    `vec2 seed = gl_FragCoord.xy + fract(uTime * 7.123) * vec2(4099.0, 2053.0);
    float n = hash12(seed) + hash12(seed + 1987.0) - 1.0;
    gl_FragColor.rgb += n * 2.0 / 255.0;
  }`,
  );
composer.addPass(output);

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
const tanHalfFov = Math.tan(THREE.MathUtils.degToRad(camera.fov / 2));

function frame(timestamp) {
  timer.update(timestamp);
  const dt = Math.min(timer.getDelta(), 0.1);
  const t = timer.getElapsed();

  const follow = 1 - Math.exp(-dt / 1.0);
  for (const k of Object.keys(target)) state[k] += (target[k] - state[k]) * follow;
  // activity as in the .scd: events per minute, decaying over ~60 s, 30 = 1
  eventRate *= Math.exp(-dt / 60);
  state.activity = Math.min(eventRate / 30, 1);

  draw(t, dt);
  activityOut.value = state.activity.toFixed(2);
  requestAnimationFrame(frame);
}

// one frame of the scene from state, at time t, dt after the last
function draw(t, dt) {
  fx.flash *= Math.exp(-dt * 4);
  fx.glitch *= Math.exp(-dt * 3);
  fx.bolt *= Math.exp(-dt * 3);
  const flash = fx.flash;
  // a bolt flickers as it fades, as return strokes do
  const bolt = fx.bolt * (Math.random() < 0.6 ? 1 : 0.1);
  const beat = heartbeat(dt);
  // no rain with dread: it dries up by dread 0.5
  const raining = state.rain * (1 - THREE.MathUtils.smoothstep(state.dread, 0, 0.5));

  // fullness 0 puts the sun well below the horizon, 1 high in the view
  const elevation = THREE.MathUtils.lerp(-0.25, 0.42, state.fullness);
  const day = THREE.MathUtils.smoothstep(elevation, -0.12, 0.2);
  horizon.lerpColors(nightHorizon, dayHorizon, day).lerp(dreadHorizon, state.dread);
  scroll += dt * (0.5 + 6 * state.engine);
  // the eye adapts: brighter exposure at night, back to normal by day or
  // with dread. Night is full by fullness 0.19 (day 0); below that the
  // adaptation gives way, so the night deepens on into fullness 0
  const deep = 1 - THREE.MathUtils.smoothstep(state.fullness, 0, 0.19);
  renderer.toneMappingExposure = THREE.MathUtils.lerp(
    THREE.MathUtils.lerp(THREE.MathUtils.lerp(1.6, 0.6, deep), 0.85, day),
    0.85,
    state.dread,
  );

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
  const horizonY = 0.5 - (0.5 * Math.tan(pitch)) / tanHalfFov;

  const s = sky.material.uniforms;
  s.uDread.value = state.dread;
  // azimuth matches SUN_YAW in the sky shader
  s.uSun.value.set(Math.sin(0.61), elevation, -Math.cos(0.61)).normalize();
  s.uDay.value = day;
  s.uTime.value = t;
  // cloud cover swells and thins over a few minutes, and rain brings more.
  // Where the slower wave meets a trough of the faster one, the cover drops
  // below 0.15 and the clouds dissipate to a clear sky: about 2.5 min in
  // every 27 without rain
  s.uCover.value = Math.min(
    0.4 + 0.15 * Math.sin(t / 90) + 0.2 * Math.sin(t / 347 + 2) + 0.45 * raining,
    1,
  );
  s.uRain.value = raining;
  s.uCello.value = state.cello;
  // the clouds drift on the wind, faster with dread
  s.uWind.value.x += dt * (0.015 + 0.025 * state.dread);
  s.uWind.value.y -= dt * 0.005;
  s.uFlash.value = flash;
  s.uBolt.value = bolt;
  s.uBoltSeed.value = fx.boltSeed;
  s.uBoltX.value = fx.boltX;

  const f = floor.material.uniforms;
  f.uTime.value = t;
  f.uScroll.value = scroll;
  // the ground rises into rock out of a cold lava field from dread 0.3, and
  // the field melts from 0.4 to 0.7
  const rise = THREE.MathUtils.smoothstep(state.dread, 0.3, 1);
  const molten = THREE.MathUtils.smoothstep(state.dread, 0.4, 0.7);
  f.uRise.value = rise;
  f.uLavaLine.value = THREE.MathUtils.lerp(0.6, 0.43, rise);
  f.uMolten.value = molten;
  ember.material.uniforms.uTime.value = t;
  ember.material.uniforms.uScroll.value = scroll;
  ember.material.uniforms.uLevel.value = rise * molten;
  f.uBeat.value = beat;
  f.uFlash.value = flash;

  rain.material.uniforms.uTime.value = t;
  rain.material.uniforms.uRain.value = raining;


  bloom.strength = 0.5 + beat * 0.9 + flash * 0.5 + bolt * 0.5;
  glitch.uniforms.uTime.value = t;
  output.uniforms.uTime.value = t;
  glitch.uniforms.uGlitch.value = fx.glitch + 0.1 * state.activity;
  glitch.uniforms.uDread.value = state.dread;
  glitch.uniforms.uBeat.value = beat;
  // heat haze only over molten lava
  glitch.uniforms.uRise.value = rise * molten;
  glitch.uniforms.uHorizonY.value = horizonY;
  glitch.uniforms.uNight.value = (1 - day) * (1 - state.dread);
  // earthquake from dread 0.3, with the rumble: the picture trembles at a
  // few Hz, in tremors that swell and ease over ~10 s, up to 0.5% of the
  // screen. On the screen, not the camera, so the scene moves on its own
  // under it. Sines of t, not Math.random, so it is smooth
  const tremor = Math.max(Math.sin(t * 0.61) * Math.sin(t * 0.23 + 1), 0) ** 2;
  const quake = 0.005 * rise * (0.3 + 0.7 * tremor);
  glitch.uniforms.uShake.value.set(
    quake * (0.6 * Math.sin(t * 23.1) + 0.4 * Math.sin(t * 37.7 + 2)),
    quake * (0.6 * Math.sin(t * 19.3 + 1) + 0.4 * Math.sin(t * 41.9)),
  );

  composer.render(dt);
}

// --- render mode -------------------------------------------------------------

// ?render: for ambisynth-render-video. No panel and no clock: the driver
// hands over the synth's recorded state a batch of frames at a time, each
// frame is drawn at a fixed step and encoded here to 10-bit HDR VP9, and the
// encoded chunks go back to the driver, which muxes them with the audio and
// tags them PQ/BT.2020. Nothing is timed by the wall clock, so a slow frame
// is late, never dropped.
// HDR because YouTube cuts an SDR upload to 8 bits and only an HDR one keeps
// 10 (at a higher bitrate); its 8-bit encode blocked up in the dark sky.
// Tried and dropped, at 4K on orcbrute (RX 9060 XT, 32 cores):
// - WebCodecs' hardware H.264 (VA-API): a bare "Encoding error", and its
//   flush hung, even for plain frames
// - raw pixels out to ffmpeg: readPixels 53 ms, but 33 MB a frame took
//   1.2 s to POST and 0.8 s over a WebSocket, and the page grew to 13 GB
// - 10-bit AV1: Chromium 158 rejects av01.0.12M.10 and av01.0.13M.10, so
//   VP9 profile 2. Its 8-bit AV1 managed ~33 fps on a test pattern
// - a float canvas for the HDR output: drawingBufferStorage(RGBA16F)
//   silently gave RGBA8. The composer's own targets are half float, so the
//   last pass is read from there and packed below instead
// Only the encoded bytes (well under 1 MB a frame) leave the page.
if (new URLSearchParams(location.search).has("render")) {
  panel.hidden = true;
  // the SDR OutputPass is for the screen; here the composer's last pass
  // stays in its half-float target, linear, for the HDR pack below
  composer.removePass(output);
  composer.renderToScreen = false;
  const width = renderer.domElement.width;
  const height = renderer.domElement.height;
  // the frame as I420P10, the encoder's input: Y, then U, then V, 16 bits a
  // sample, little-endian. Each RGBA8 texel holds two samples, so the bytes
  // read back are the frame as is: width / 2 texels a row, the Y plane in
  // the first height rows and U and V in the next height / 2. readPixels
  // starts at the bottom row, so gl_FragCoord.y is the row in the buffer
  const packed = new THREE.WebGLRenderTarget(width / 2, (height * 3) / 2, {
    minFilter: THREE.NearestFilter,
    magFilter: THREE.NearestFilter,
    depthBuffer: false,
  });
  const pack = new FullScreenQuad(
    new THREE.ShaderMaterial({
      uniforms: {
        tDiffuse: { value: null },
        uExposure: { value: 1 },
        uSize: { value: new THREE.Vector2(width, height) },
      },
      vertexShader: `
        void main() {
          gl_Position = vec4(position.xy, 0.0, 1.0);
        }
      `,
      fragmentShader: `
        uniform sampler2D tDiffuse;
        uniform float uExposure;
        uniform vec2 uSize;

        // three's ACESFilmicToneMapping (tonemapping_pars_fragment), so
        // everything up to SDR white grades as on screen
        vec3 aces(vec3 c) {
          const mat3 inM = mat3(vec3(0.59719, 0.07600, 0.02840), vec3(0.35458, 0.90834, 0.13383),
                                vec3(0.04823, 0.01566, 0.83777));
          const mat3 outM = mat3(vec3(1.60475, -0.10208, -0.00327), vec3(-0.53108, 1.10813, -0.07276),
                                 vec3(-0.07367, -0.00605, 1.07602));
          vec3 v = inM * (c / 0.6);
          v = (v * (v + 0.0245786) - 0.000090537) / (v * (0.983729 * v + 0.4329510) + 0.238081);
          return clamp(outM * v, 0.0, 1.0);
        }

        // ACES clips by ~3 (scene, after exposure). Above 1.5 (ACES at
        // ~0.85) the brightest channel's excess adds up to 3.93x SDR white
        // on top, in the pixel's own hue: SDR white sits at 203 nits
        // (BT.2408), so lightning, the sun and the brightest cloud tops
        // reach toward 1000 nits and the rest grades as in SDR
        vec3 hdr(vec3 c) {
          float m = max(max(c.r, c.g), c.b);
          vec3 extra = m > 1.5 ? c / m * 3.93 * (1.0 - exp(-(m - 1.5) / 4.0)) : vec3(0.0);
          return aces(c) + extra;
        }

        // BT.709 linear in units of SDR white -> BT.2020, then PQ (ST 2084)
        vec3 pqAt(ivec2 p) {
          // the frame's row 0 is the top, the texture's the bottom
          vec3 c = max(texelFetch(tDiffuse, ivec2(p.x, int(uSize.y) - 1 - p.y), 0).rgb, 0.0) * uExposure;
          const mat3 toBT2020 = mat3(vec3(0.6274, 0.0691, 0.0164), vec3(0.3293, 0.9195, 0.0880),
                                     vec3(0.0433, 0.0113, 0.8956));
          vec3 l = pow(max(toBT2020 * hdr(c), 0.0) * (203.0 / 10000.0), vec3(0.1593017578125));
          return pow((0.8359375 + 18.8515625 * l) / (1.0 + 18.6875 * l), vec3(78.84375));
        }

        float luma(vec3 e) {
          return dot(e, vec3(0.2627, 0.6780, 0.0593));
        }

        // sample s of the I420P10 frame, 10-bit limited range (BT.2020 NCL)
        int sampleAt(int s) {
          int w = int(uSize.x);
          int n = w * int(uSize.y);
          if (s < n) return int(round(64.0 + 876.0 * luma(pqAt(ivec2(s % w, s / w)))));
          s -= n;
          bool v = s >= n / 4;
          if (v) s -= n / 4;
          // chroma from the mean of its 2x2 block, in PQ
          ivec2 p = ivec2(s % (w / 2), s / (w / 2)) * 2;
          vec3 e = (pqAt(p) + pqAt(p + ivec2(1, 0)) + pqAt(p + ivec2(0, 1)) + pqAt(p + ivec2(1, 1))) * 0.25;
          float c = v ? (e.r - luma(e)) / 1.4746 : (e.b - luma(e)) / 1.8814;
          return int(round(512.0 + 896.0 * c));
        }

        void main() {
          ivec2 f = ivec2(gl_FragCoord.xy);
          int s = (f.y * int(uSize.x) / 2 + f.x) * 2;
          int a = sampleAt(s);
          int b = sampleAt(s + 1);
          gl_FragColor = vec4(float(a & 255), float(a >> 8), float(b & 255), float(b >> 8)) / 255.0;
        }
      `,
    }),
  );
  // two, so one frame's bytes come back while the next is drawn
  const frameBytes = [new Uint8Array(width * height * 3), new Uint8Array(width * height * 3)];
  let encoder;
  let failed;
  let fps;
  let index = 0;
  let written = 0;
  let pending = [];
  // the frame read back but not yet encoded: its readback runs while the
  // next frame is drawn. Waiting on each readback cost ~40 ms a frame
  let inFlight = null;
  const encodeInFlight = async () => {
    const { read, bytes, i } = inFlight;
    inFlight = null;
    await read;
    const frame = new VideoFrame(bytes, {
      format: "I420P10",
      codedWidth: width,
      codedHeight: height,
      timestamp: Math.round((i * 1e6) / fps),
      duration: Math.round(1e6 / fps),
      colorSpace: { primaries: "bt2020", transfer: "pq", matrix: "bt2020-ncl", fullRange: false },
    });
    // a keyframe every 5 s
    encoder.encode(frame, { keyFrame: i % (fps * 5) === 0, vp9: { quantizer } });
    frame.close();
    while (encoder.encodeQueueSize > 8) await new Promise((r) => setTimeout(r, 1));
  };
  // the encoded chunks since the last call go to the driver as IVF frames
  // (size, timestamp, bytes), POSTed raw: returned from page.evaluate as
  // base64 they crawled through Playwright at ~5 MB/s, ~45 ms a frame at
  // 45 Mbps
  const send = async () => {
    const size = pending.reduce((n, b) => n + 12 + b.length, 0);
    const out = new Uint8Array(size);
    const view = new DataView(out.buffer);
    let at = 0;
    for (const b of pending) {
      view.setUint32(at, b.length, true);
      view.setBigUint64(at + 4, BigInt(written), true);
      out.set(b, at + 12);
      at += 12 + b.length;
      written += 1;
    }
    pending = [];
    const res = await fetch("/ivf", { method: "POST", body: out });
    if (!res.ok) throw new Error(`driver took no frames: ${res.status}`);
  };
  let quantizer;
  window.renderInit = async (config) => {
    fps = config.fps;
    quantizer = config.quantizer;
    const settings = {
      codec: "vp09.02.50.10", // profile 2, level 5 (4K30), 10 bit
      width,
      height,
      framerate: fps,
      // one quantizer for every frame, so the size follows the picture: at
      // a 45 Mbps variable bitrate the full-dread lava ran to 71 Mbps and
      // still blocked up
      bitrateMode: "quantizer",
      // "realtime" was no faster (20.2 fps against 19.5 on a 10 s test)
      latencyMode: "quality",
      hardwareAcceleration: "prefer-software",
    };
    if (!(await VideoEncoder.isConfigSupported(settings)).supported) {
      throw new Error(`no 10-bit VP9 encoder for ${width}x${height}`);
    }
    encoder = new VideoEncoder({
      output: (chunk) => {
        const b = new Uint8Array(chunk.byteLength);
        chunk.copyTo(b);
        pending.push(b);
      },
      // thrown here it is lost and the codec just closes; renderBatch
      // reports it instead
      error: (e) => {
        failed = e;
      },
    });
    encoder.configure(settings);
    return `${settings.width}x${settings.height}`;
  };
  // rows: [{dread, fullness, cello, engine, activity, rain}, ...]
  window.renderBatch = async (rows) => {
    for (const row of rows) {
      if (failed) throw new Error(`encoder: ${failed.message}`);
      Object.assign(state, row);
      draw(index / fps, 1 / fps);
      pack.material.uniforms.tDiffuse.value = composer.readBuffer.texture;
      pack.material.uniforms.uExposure.value = renderer.toneMappingExposure;
      renderer.setRenderTarget(packed);
      pack.render(renderer);
      renderer.setRenderTarget(null);
      const bytes = frameBytes[index % 2];
      const read = renderer.readRenderTargetPixelsAsync(packed, 0, 0, width / 2, (height * 3) / 2, bytes);
      if (inFlight) await encodeInFlight();
      inFlight = { read, bytes, i: index };
      index += 1;
    }
    await send();
  };
  window.renderEnd = async () => {
    if (inFlight) await encodeInFlight();
    await encoder.flush();
    if (failed) throw new Error(`encoder: ${failed.message}`);
    await send();
  };
} else {
  requestAnimationFrame(frame);
}
