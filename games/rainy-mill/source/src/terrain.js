import * as THREE from '../vendor/three.module.js';

export const BOUNDS = { minX: -34, maxX: 34, minZ: -40, maxZ: 50 };

export const WATER = {
  river: -0.55,
  leat: -0.18,
  spill: -0.30,
  canal: -0.08,
};

// Key places (x, z)
export const P = {
  spawn: [-7.9, 46.2],
  villager: [-5.9, 42.9],
  junction: [4.2, 20.8],
  hut: [-5.2, 8.8],
  miller: [-6.95, 9.15],
  wheel: [-11.45, 11.1],
  gate: [-14.92, 3.72],
  winch: [-13.75, 4.02],
  platformView: [-10.6, 8.35],
  driftwood: [-10.5, 10.2],
  upstream: [-18.9, -15.8],
  signpost: [4.7, 21.6],
  culvert: [3.15, 25.2],
  bridgeA: [-6.97, 42.55],
  bridgeB: [-1.63, 35.05],
  fields: [22.5, 33.5],
};

// Polyline channels, [x, z]
export const riverPts = [
  [-31, -42], [-25, -24], [-20, -8], [-17.5, 0], [-15, 8], [-11.5, 18], [-7, 30], [-4.2, 39], [-1, 52],
];
export const leatPts = [
  [-17.9, -1.2], [-16.6, 0.8], [-15.4, 2.8], [-14.92, 3.72], [-14.2, 5], [-12.9, 7.6], [-11.8, 9.8], [-11.45, 11.1], [-11.6, 12.4], [-12.6, 13.2], [-13.0, 13.8],
];
export const spillPts = [
  [-14.92, 3.72], [-15.6, 4.9], [-16.1, 6.4], [-15.7, 7.9], [-14.95, 8.2],
];
export const canalPts = [
  [-11.5, 12.6], [-9, 15.2], [-6, 17.6], [-2.5, 20.2], [1.5, 23], [6, 26], [11, 28.6], [16, 31], [21.5, 33.8],
];

export const paths = {
  lane: [
    [-7.9, 46.2], [-7.6, 45.0], [-6.97, 42.55], [-1.63, 35.05], [0.4, 31.8], [2.2, 27.4], [3.6, 23.4], [4.2, 20.8],
  ],
  hut: [
    [4.2, 20.8], [1.6, 17.2], [-1.4, 13.8], [-2.9, 10.6], [-3.0, 8.9],
  ],
  platform: [
    [4.2, 20.8], [0.4, 17.0], [-3.6, 13.8], [-7.6, 13.3], [-9.0, 12.3], [-9.3, 11.0], [-9.9, 9.6], [-11.0, 7.6], [-12.1, 5.9], [-12.55, 4.8],
  ],
  upstream: [
    [4.2, 20.8], [1.2, 14.0], [-2.2, 7.4], [-6.0, 1.0], [-9.6, -5.4], [-13.0, -10.4], [-16.4, -13.8], [-18.72, -15.7],
  ],
  walkway: [
    [-13.0, 4.55], [-12.6, 6.4], [-12.0, 8.2], [-11.75, 9.6],
  ],
};

export const bridge = {
  a: new THREE.Vector2(P.bridgeA[0], P.bridgeA[1]),
  b: new THREE.Vector2(P.bridgeB[0], P.bridgeB[1]),
  halfWidth: 2.1,
  deckLift: 0.95,
};

function segDist(px, pz, ax, az, bx, bz) {
  const abx = bx - ax, abz = bz - az;
  const t = Math.max(0, Math.min(1, ((px - ax) * abx + (pz - az) * abz) / (abx * abx + abz * abz)));
  const cx = ax + abx * t, cz = az + abz * t;
  return Math.hypot(px - cx, pz - cz);
}

export function distToPolyline(x, z, pts) {
  let d = Infinity;
  for (let i = 0; i < pts.length - 1; i++) {
    d = Math.min(d, segDist(x, z, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]));
  }
  return d;
}

function smoothstep(edge0, edge1, v) {
  const t = Math.max(0, Math.min(1, (v - edge0) / (edge1 - edge0)));
  return t * t * (3 - 2 * t);
}

function baseHeight(x, z) {
  return (
    0.65 * Math.sin(x * 0.09 + 0.5) * Math.cos(z * 0.07) +
    0.4 * Math.sin(z * 0.11 + 1.3) +
    0.22 * Math.sin(x * 0.21) * Math.sin(z * 0.17) +
    0.5
  );
}

function flatten(h, x, z, cx, cz, r, target, strength) {
  const d = Math.hypot(x - cx, z - cz);
  const w = strength * smoothstep(r, r * 0.5, d);
  return h * (1 - w) + target * w;
}

export function groundHeight(x, z) {
  let h = baseHeight(x, z);

  h = flatten(h, x, z, 8, 24, 17, 0.12, 0.55);       // village plaza
  h = flatten(h, x, z, -5.2, 8.8, 8, 0.16, 0.8);     // mill yard
  h = flatten(h, x, z, -13, 5, 7, 0.2, 0.85);        // gate platform
  h = flatten(h, x, z, -7, 44, 8, 0.12, 0.65);       // village entrance
  h = flatten(h, x, z, 22, 33, 8, 0.1, 0.5);         // fields

  const dRiver = distToPolyline(x, z, riverPts);
  if (dRiver < 4.0) h = h * (1 - smoothstep(4.0, 1.9, dRiver)) + -1.75 * smoothstep(4.0, 1.9, dRiver);

  const dLeat = distToPolyline(x, z, leatPts);
  if (dLeat < 1.9) h = h * (1 - smoothstep(1.9, 0.85, dLeat)) + -0.95 * smoothstep(1.9, 0.85, dLeat);

  const dSpill = distToPolyline(x, z, spillPts);
  if (dSpill < 1.5) h = h * (1 - smoothstep(1.5, 0.7, dSpill)) + -0.75 * smoothstep(1.5, 0.7, dSpill);

  const dCanal = distToPolyline(x, z, canalPts);
  if (dCanal < 1.2) h = h * (1 - smoothstep(1.2, 0.55, dCanal)) + -0.42 * smoothstep(1.2, 0.55, dCanal);

  return h;
}

export function bridgeInfo(x, z) {
  const ax = bridge.a.x, az = bridge.a.y, bx = bridge.b.x, bz = bridge.b.y;
  const abx = bx - ax, abz = bz - az;
  const len2 = abx * abx + abz * abz;
  const t = ((x - ax) * abx + (z - az) * abz) / len2;
  const cx = ax + abx * t, cz = az + abz * t;
  const lat = Math.hypot(x - cx, z - cz);
  const onDeck = t > 0 && t < 1 && lat < bridge.halfWidth;
  let lift = 0;
  if (onDeck) {
    lift = Math.max(0.12, bridge.deckLift * Math.sin(Math.PI * t) * 0.8 + 0.15);
  }
  return { t, lat, onDeck, lift, len: Math.sqrt(len2) };
}

// ---------- meshes ----------

export function buildTerrain(scene) {
  const w = 78, d = 100;
  const segX = 170, segZ = 210;
  const geo = new THREE.PlaneGeometry(w, d, segX, segZ);
  geo.rotateX(-Math.PI / 2);
  geo.translate(0, 0, -44 + d / 2 + 0);

  const pos = geo.attributes.position;
  const colors = new Float32Array(pos.count * 3);

  const cGrass = new THREE.Color('#3e4d33');
  const cGrass2 = new THREE.Color('#4a5a3b');
  const cMud = new THREE.Color('#4c4437');
  const cBed = new THREE.Color('#2e342f');
  const cRock = new THREE.Color('#4b4c45');
  const tmp = new THREE.Color();

  for (let i = 0; i < pos.count; i++) {
    const x = pos.getX(i), z = pos.getZ(i);
    const h = groundHeight(x, z);
    pos.setY(i, h);

    tmp.copy(cGrass).lerp(cGrass2, (Math.sin(x * 0.7) * Math.sin(z * 0.9) + 1) / 2);

    const dRiver = distToPolyline(x, z, riverPts);
    const dLeat = distToPolyline(x, z, leatPts);
    const dSpill = distToPolyline(x, z, spillPts);
    const dCanal = distToPolyline(x, z, canalPts);

    if (dRiver < 5.4) tmp.lerp(cMud, smoothstep(5.4, 3.2, dRiver) * 0.85);
    if (dRiver < 3.0) tmp.lerp(cBed, smoothstep(3.0, 1.6, dRiver) * 0.9);
    if (dLeat < 2.4) tmp.lerp(cMud, smoothstep(2.4, 1.4, dLeat) * 0.8);
    if (dSpill < 2.0) tmp.lerp(cMud, smoothstep(2.0, 1.1, dSpill) * 0.7);
    if (dCanal < 1.7) tmp.lerp(cMud, smoothstep(1.7, 0.9, dCanal) * 0.7);

    let dPath = Infinity;
    for (const key of Object.keys(paths)) dPath = Math.min(dPath, distToPolyline(x, z, paths[key]));
    if (dPath < 2.8) tmp.lerp(cRock, smoothstep(2.8, 1.2, dPath) * 0.55);

    colors[i * 3] = tmp.r;
    colors[i * 3 + 1] = tmp.g;
    colors[i * 3 + 2] = tmp.b;
  }

  geo.setAttribute('color', new THREE.BufferAttribute(colors, 3));
  geo.computeVertexNormals();

  const mat = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.96, metalness: 0 });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.receiveShadow = true;
  mesh.name = 'terrain';
  scene.add(mesh);
  return mesh;
}

function flowTexture() {
  const c = document.createElement('canvas');
  c.width = 64; c.height = 256;
  const ctx = c.getContext('2d');
  ctx.clearRect(0, 0, 64, 256);
  for (let i = 0; i < 46; i++) {
    const x = Math.random() * 64;
    const y = Math.random() * 256;
    const len = 18 + Math.random() * 46;
    const alpha = 0.05 + Math.random() * 0.18;
    const g = ctx.createLinearGradient(0, y, 0, y + len);
    g.addColorStop(0, `rgba(255,255,255,0)`);
    g.addColorStop(0.5, `rgba(230,242,248,${alpha})`);
    g.addColorStop(1, `rgba(255,255,255,0)`);
    ctx.fillStyle = g;
    ctx.fillRect(x, y, 1.4 + Math.random() * 1.6, len);
  }
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  return tex;
}

function makeCurve(points, y) {
  const v3 = points.map(([x, z]) => new THREE.Vector3(x, y, z));
  return new THREE.CatmullRomCurve3(v3, false, 'catmullrom', 0.3);
}

export function makeFlowRibbon(scene, points, width, y, color, speed, opacity = 0.62) {
  const curve = makeCurve(points, y);
  const divisions = Math.max(24, Math.round(curve.getLength() * 2.2));
  const pts = curve.getPoints(divisions);

  const positions = [];
  const uvs = [];
  const indices = [];
  const up = new THREE.Vector3(0, 1, 0);
  const dir = new THREE.Vector3();
  const side = new THREE.Vector3();

  for (let i = 0; i < pts.length; i++) {
    const p = pts[i];
    const pNext = pts[Math.min(i + 1, pts.length - 1)];
    const pPrev = pts[Math.max(i - 1, 0)];
    dir.subVectors(pNext, pPrev).normalize();
    side.crossVectors(up, dir).normalize().multiplyScalar(width / 2);

    positions.push(p.x - side.x, p.y, p.z - side.z);
    positions.push(p.x + side.x, p.y, p.z + side.z);
    uvs.push(0, i / 6);
    uvs.push(1, i / 6);

    if (i < pts.length - 1) {
      const a = i * 2, b = i * 2 + 1, c = i * 2 + 2, d = i * 2 + 3;
      indices.push(a, b, c, b, d, c);
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geo.setIndex(indices);
  geo.computeVertexNormals();

  const tex = flowTexture();
  const mat = new THREE.MeshBasicMaterial({
    color, map: tex, transparent: true, opacity,
    depthWrite: false, side: THREE.DoubleSide,
  });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.userData.speed = speed;
  mesh.userData.baseOpacity = opacity;
  mesh.userData.level = 1;
  mesh.userData.target = 1;
  mesh.renderOrder = 2;
  scene.add(mesh);
  return mesh;
}

export function makePathRibbon(scene, points, width, color = '#4d4638', lift = 0.045) {
  const curve = makeCurve(points, 0);
  const divisions = Math.max(16, Math.round(curve.getLength() * 1.4));
  const pts = curve.getPoints(divisions);

  const positions = [];
  const uvs = [];
  const indices = [];
  const up = new THREE.Vector3(0, 1, 0);
  const dir = new THREE.Vector3();
  const side = new THREE.Vector3();

  for (let i = 0; i < pts.length; i++) {
    const p = pts[i];
    const pNext = pts[Math.min(i + 1, pts.length - 1)];
    const pPrev = pts[Math.max(i - 1, 0)];
    dir.subVectors(pNext, pPrev).normalize();
    side.crossVectors(up, dir).normalize().multiplyScalar(width / 2);

    for (const s of [-1, 1]) {
      const x = p.x + side.x * s, z = p.z + side.z * s;
      positions.push(x, groundHeight(x, z) + lift, z);
      uvs.push(s === -1 ? 0 : 1, i / 4);
    }
    if (i < pts.length - 1) {
      const a = i * 2, b = i * 2 + 1, c = i * 2 + 2, d = i * 2 + 3;
      indices.push(a, b, c, b, d, c);
    }
  }

  const geo = new THREE.BufferGeometry();
  geo.setAttribute('position', new THREE.Float32BufferAttribute(positions, 3));
  geo.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2));
  geo.setIndex(indices);
  geo.computeVertexNormals();

  const mat = new THREE.MeshStandardMaterial({ color, roughness: 1, metalness: 0 });
  const mesh = new THREE.Mesh(geo, mat);
  mesh.receiveShadow = true;
  mesh.renderOrder = 1;
  scene.add(mesh);
  return mesh;
}

export function buildPaths(scene) {
  const widths = { lane: 2.7, hut: 1.9, platform: 1.9, upstream: 1.9, walkway: 1.5 };
  const colors = { walkway: '#5a4f3c' };
  for (const key of Object.keys(paths)) {
    makePathRibbon(scene, paths[key], widths[key], colors[key] || '#4b4436');
  }
  // small stone slab where the lane crosses the shallow village canal
  const slab = new THREE.Mesh(
    new THREE.BoxGeometry(3.4, 0.18, 2.6),
    new THREE.MeshStandardMaterial({ color: '#57544a', roughness: 0.95 })
  );
  slab.position.set(P.culvert[0], groundHeight(P.culvert[0], P.culvert[1]) + 0.08, P.culvert[1]);
  slab.rotation.y = Math.atan2(2.2 - 0.4, 27.4 - 31.8);
  slab.receiveShadow = true;
  scene.add(slab);
  return slab;
}
