import * as THREE from '../vendor/three.module.js';
import {
  BOUNDS, WATER, P, riverPts, leatPts, spillPts, canalPts,
  groundHeight, bridgeInfo, bridge, makeFlowRibbon, distToPolyline,
  paths,
} from './terrain.js';

const M = {
  timber: new THREE.MeshStandardMaterial({ color: '#4a3a28', roughness: 0.92 }),
  timberDark: new THREE.MeshStandardMaterial({ color: '#352a1e', roughness: 0.95 }),
  plaster: new THREE.MeshStandardMaterial({ color: '#6b6355', roughness: 0.95 }),
  plaster2: new THREE.MeshStandardMaterial({ color: '#5d564a', roughness: 0.95 }),
  roof: new THREE.MeshStandardMaterial({ color: '#2c2825', roughness: 0.9 }),
  roofMoss: new THREE.MeshStandardMaterial({ color: '#33402f', roughness: 0.95 }),
  stone: new THREE.MeshStandardMaterial({ color: '#565349', roughness: 0.95 }),
  stoneDark: new THREE.MeshStandardMaterial({ color: '#45433c', roughness: 0.95 }),
  rope: new THREE.MeshStandardMaterial({ color: '#7a6b4f', roughness: 1 }),
  wood: new THREE.MeshStandardMaterial({ color: '#3c3123', roughness: 0.95 }),
  plant: new THREE.MeshStandardMaterial({ color: '#2c3b2c', roughness: 1 }),
  plant2: new THREE.MeshStandardMaterial({ color: '#35452f', roughness: 1 }),
  soil: new THREE.MeshStandardMaterial({ color: '#3e3629', roughness: 1 }),
  straw: new THREE.MeshStandardMaterial({ color: '#8a7448', roughness: 1 }),
  skin: new THREE.MeshStandardMaterial({ color: '#d9b18c', roughness: 0.8 }),
  robe: new THREE.MeshStandardMaterial({ color: '#5c4f3d', roughness: 0.95 }),
  robe2: new THREE.MeshStandardMaterial({ color: '#4a4034', roughness: 0.95 }),
  iron: new THREE.MeshStandardMaterial({ color: '#3a3d40', roughness: 0.6, metalness: 0.5 }),
};

function alignRy(dx, dz) { return Math.atan2(-dz, dx); }

function addBox(parent, w, h, d, mat, x, y, z, ry = 0) {
  const m = new THREE.Mesh(new THREE.BoxGeometry(w, h, d), mat);
  m.position.set(x, y, z);
  m.rotation.y = ry;
  m.castShadow = true;
  m.receiveShadow = true;
  parent.add(m);
  return m;
}

function addCyl(parent, rTop, rBot, h, mat, x, y, z, seg = 10) {
  const m = new THREE.Mesh(new THREE.CylinderGeometry(rTop, rBot, h, seg), mat);
  m.position.set(x, y, z);
  m.castShadow = true;
  m.receiveShadow = true;
  parent.add(m);
  return m;
}

function gableRoof(w, d, rise, mat, ov = 0.5) {
  const g = new THREE.Group();
  const half = d / 2 + ov;
  const len = Math.hypot(half, rise);
  const angle = Math.atan2(rise, half);
  for (const s of [1, -1]) {
    const slope = new THREE.Mesh(new THREE.BoxGeometry(w + ov * 2, 0.12, len), mat);
    slope.position.set(0, rise / 2, s * half / 2);
    slope.rotation.x = s * angle;
    slope.castShadow = true;
    slope.receiveShadow = true;
    g.add(slope);
  }
  const ridge = new THREE.Mesh(new THREE.BoxGeometry(w + ov * 2, 0.1, 0.24), mat);
  ridge.position.y = rise + 0.02;
  ridge.castShadow = true;
  g.add(ridge);
  return g;
}

function windowMat(lit, warm = 2.0) {
  return new THREE.MeshStandardMaterial({
    color: '#1c1b18',
    emissive: new THREE.Color('#ffb264'),
    emissiveIntensity: lit ? warm : 0.04,
    roughness: 0.6,
  });
}

function makeSignTexture(lines) {
  const c = document.createElement('canvas');
  c.width = 512; c.height = 168;
  const ctx = c.getContext('2d');
  ctx.fillStyle = '#3e3323';
  ctx.fillRect(0, 0, 512, 168);
  ctx.strokeStyle = '#241d12';
  ctx.lineWidth = 10;
  ctx.strokeRect(5, 5, 502, 158);
  ctx.fillStyle = '#e6d6ad';
  ctx.font = "600 46px 'Noto Serif SC','Songti SC',serif";
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  ctx.fillText(lines, 256, 88);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export class World {
  constructor(scene) {
    this.scene = scene;
    this.circles = [];
    this.walls = [];
    this.occluders = [];
    this.lanternLights = [];
    this.windowExtra = [];
    this.wheelAngle = 0;
    this.wheelVel = 0;
    this.millAngle = 0;
    this.plateTarget = 0.8;
    this.winchSpinCur = 0;
    this.winchSpinTarget = 0;
    this.driftAnim = -1;
    this.endedLight = false;
    this.t = 0;

    this.buildHut();
    this.buildVillage();
    this.buildBridge();
    this.buildWheelAssembly();
    this.buildGate();
    this.buildLandmarks();
    this.buildNature();
    this.buildWater();
    this.buildHorizon();
  }

  // ---------- construction ----------

  buildHut() {
    const g = new THREE.Group();
    const cx = P.hut[0], cz = P.hut[1];
    const floorY = groundHeight(cx, cz);
    g.position.set(cx, floorY, cz);
    this.scene.add(g);
    this.hut = g;

    // corner posts
    for (const [x, z] of [[-2.8, -2.3], [2.8, -2.3], [-2.8, 2.3], [2.8, 2.3]]) {
      addBox(g, 0.24, 2.7, 0.24, M.timberDark, x, 1.35, z);
    }
    // three walls (east open)
    this.occluders.push(addBox(g, 5.6, 2.45, 0.16, M.timber, 0, 1.22, -2.3));
    this.occluders.push(addBox(g, 5.6, 2.45, 0.16, M.timber, 0, 1.22, 2.3));
    this.occluders.push(addBox(g, 0.16, 2.45, 4.6, M.timber, -2.8, 1.22, 0));

    const roof = gableRoof(5.9, 4.9, 1.5, M.roofMoss, 0.55);
    roof.position.y = 2.62;
    g.add(roof);
    this.occluders.push(roof);

    // wall colliders (world space)
    this.walls.push(
      { ax: cx - 2.8, az: cz - 2.3, bx: cx + 2.8, bz: cz - 2.3, r: 0.22 },
      { ax: cx - 2.8, az: cz + 2.3, bx: cx + 2.8, bz: cz + 2.3, r: 0.22 },
      { ax: cx - 2.8, az: cz - 2.3, bx: cx - 2.8, bz: cz + 2.3, r: 0.22 },
    );

    // window on north wall (lit)
    const winMat = windowMat(true, 1.6);
    const win = new THREE.Mesh(new THREE.PlaneGeometry(0.9, 0.7), winMat);
    win.position.set(-1.2, 1.45, -2.39);
    g.add(win);

    // furnace, glow
    const fur = addBox(g, 0.9, 0.75, 0.8, M.stone, -2.2, 0.38, -1.3);
    const fireMat = new THREE.MeshBasicMaterial({ color: '#ff8845', transparent: true, opacity: 0.9 });
    const fire = new THREE.Mesh(new THREE.PlaneGeometry(0.5, 0.34), fireMat);
    fire.position.set(-1.72, 0.4, -1.3);
    fire.rotation.y = Math.PI / 2;
    g.add(fire);
    this.furnaceFire = fire;
    this.furnaceLight = new THREE.PointLight('#ff9950', 13, 13, 2);
    this.furnaceLight.position.set(cx - 1.7, floorY + 0.75, cz - 1.3);
    this.scene.add(this.furnaceLight);

    // millstone
    const stone = new THREE.Mesh(new THREE.CylinderGeometry(1.0, 1.0, 0.3, 24), M.stone);
    stone.position.set(-1.6, 0.62, 1.0);
    stone.castShadow = true;
    g.add(stone);
    addCyl(g, 0.12, 0.12, 0.5, M.wood, -1.6, 0.3, 1.0, 8);
    this.millstone = stone;
    this.circles.push({ x: cx - 1.6, z: cz + 1.0, r: 0.85 });

    // straw mat + sacks + stool
    const mat = new THREE.Mesh(new THREE.PlaneGeometry(2.2, 1.6), M.straw);
    mat.rotation.x = -Math.PI / 2;
    mat.position.set(1.1, 0.03, 0.6);
    mat.receiveShadow = true;
    g.add(mat);
    addBox(g, 0.5, 0.6, 0.4, M.straw, 2.1, 0.3, 1.7);
    addBox(g, 0.45, 0.5, 0.4, M.straw, 1.6, 0.25, -1.8);
    addBox(g, 0.5, 0.45, 0.5, M.wood, 0.4, 0.22, 0.9);
    // woodpile outside
    for (let i = 0; i < 3; i++) {
      const log = new THREE.Mesh(new THREE.CylinderGeometry(0.11, 0.11, 1.4, 7), M.wood);
      log.rotation.z = Math.PI / 2;
      log.rotation.y = 0.3;
      log.position.set(3.6, floorY + 0.12 + i * 0.2, 1.9 - i * 0.1);
      log.castShadow = true;
      this.scene.add(log);
    }

    // 老周 (sitting by the furnace)
    this.miller = this.makePerson(M.robe2, M.straw, true);
    this.miller.position.set(cx - 1.75, floorY, cz + 0.35);
    this.miller.rotation.y = -1.2;
    this.scene.add(this.miller);
  }

  makePerson(robeMat, hatMat, sitting) {
    const g = new THREE.Group();
    const bodyH = sitting ? 0.72 : 1.06;
    const body = new THREE.Mesh(new THREE.CylinderGeometry(0.17, 0.36, bodyH, 10), robeMat);
    body.position.y = bodyH / 2 + (sitting ? 0.06 : 0);
    body.castShadow = true;
    g.add(body);
    const head = new THREE.Mesh(new THREE.SphereGeometry(0.15, 12, 10), M.skin);
    head.position.y = bodyH + 0.18 + (sitting ? 0.06 : 0);
    head.castShadow = true;
    g.add(head);
    const hat = new THREE.Mesh(new THREE.ConeGeometry(0.3, 0.15, 14), hatMat);
    hat.position.y = head.position.y + 0.16;
    g.add(hat);
    const brim = new THREE.Mesh(new THREE.CylinderGeometry(0.33, 0.33, 0.02, 14), hatMat);
    brim.position.y = head.position.y + 0.09;
    g.add(brim);
    const arms = new THREE.Mesh(new THREE.CylinderGeometry(0.07, 0.09, 0.6, 8), robeMat);
    arms.position.y = bodyH * 0.55 + (sitting ? 0.06 : 0);
    arms.rotation.z = 0.15;
    g.add(arms);
    return g;
  }

  buildVillage() {
    const houses = [
      { x: 12.5, z: 23.2, ry: 0.2, w: 5.4, d: 4.4, lit: 2, plaster: M.plaster },
      { x: 17.2, z: 27.8, ry: -0.15, w: 4.8, d: 4.2, lit: 1, plaster: M.plaster2 },
      { x: 9.4, z: 30.0, ry: 0.1, w: 5.0, d: 4.0, lit: 1, plaster: M.plaster },
    ];
    for (const h of houses) {
      const g = new THREE.Group();
      const gy = groundHeight(h.x, h.z);
      g.position.set(h.x, gy, h.z);
      g.rotation.y = h.ry;
      this.scene.add(g);
      this.occluders.push(g);

      addBox(g, h.w, 2.6, h.d, h.plaster, 0, 1.3, 0);
      const roof = gableRoof(h.w, h.d, 1.5, M.roof, 0.55);
      roof.position.y = 2.6;
      g.add(roof);
      addBox(g, 0.5, 1.1, 0.5, M.stoneDark, h.w * 0.26, 3.4, -h.d * 0.18);

      // door
      addBox(g, 0.9, 1.7, 0.06, M.timberDark, -h.w * 0.22, 0.85, h.d / 2 + 0.04);
      // windows (some lit)
      const frontMat = windowMat(h.lit > 0, 1.9);
      const winF = new THREE.Mesh(new THREE.PlaneGeometry(0.9, 0.7), frontMat);
      winF.position.set(h.w * 0.2, 1.5, h.d / 2 + 0.05);
      g.add(winF);
      // extra window stays dark until the mill runs again
      const dimMat = windowMat(false, 0.06);
      const winD = new THREE.Mesh(new THREE.PlaneGeometry(0.7, 0.6), dimMat);
      winD.position.set(-h.w / 2 - 0.05, 1.5, 0);
      winD.rotation.y = -Math.PI / 2;
      g.add(winD);
      this.windowExtra.push(dimMat);
      if (h.lit > 1) {
        const sideMat = windowMat(true, 1.5);
        const winS = new THREE.Mesh(new THREE.PlaneGeometry(0.8, 0.7), sideMat);
        winS.position.set(h.w / 2 + 0.05, 1.5, 0);
        winS.rotation.y = Math.PI / 2;
        g.add(winS);
      }
      if (h.lit > 0) {
        const l = new THREE.PointLight('#ffb264', 4.5, 10, 2);
        l.position.set(h.x - Math.sin(h.ry) * h.d / 2 * 1.2, gy + 1.7, h.z + Math.cos(h.ry) * h.d / 2 * 1.2);
        this.scene.add(l);
      }
      this.circles.push({ x: h.x, z: h.z, r: Math.max(h.w, h.d) * 0.62 });
    }

    // fields (dry soil strips east)
    for (let i = 0; i < 5; i++) {
      const fx = 20.5 + (i % 2) * 2.2;
      const fz = 30.5 + Math.floor(i / 2) * 2.6;
      const strip = addBox(new THREE.Group(), 1.5, 0.18, 5.2, M.soil, fx, groundHeight(fx, fz) + 0.1, fz, 0.3);
      strip.castShadow = false;
      strip.receiveShadow = true;
      this.scene.add(strip);
    }

    // fences by the fields
    const fenceLines = [
      [[18.0, 29.0], [18.6, 35.6]],
      [[25.0, 29.6], [25.8, 36.4]],
    ];
    for (const [[ax, az], [bx, bz]] of fenceLines) {
      this.addFence(ax, az, bx, bz);
      this.walls.push({ ax, az, bx, bz, r: 0.12 });
    }
  }

  addFence(ax, az, bx, bz) {
    const g = new THREE.Group();
    const dx = bx - ax, dz = bz - az;
    const len = Math.hypot(dx, dz);
    const n = Math.max(2, Math.round(len / 1.6));
    const ry = alignRy(dx, dz);
    const midY = (groundHeight(ax, az) + groundHeight(bx, bz)) / 2;
    for (let i = 0; i <= n; i++) {
      const t = i / n;
      const x = ax + dx * t, z = az + dz * t;
      addBox(g, 0.1, 1.0, 0.1, M.timberDark, x, groundHeight(x, z) + 0.5, z);
    }
    for (const hgt of [0.42, 0.78]) {
      const rail = addBox(g, len, 0.07, 0.05, M.timber, (ax + bx) / 2, midY + hgt, (az + bz) / 2, ry);
      rail.castShadow = true;
    }
    this.scene.add(g);
  }

  buildBridge() {
    const g = new THREE.Group();
    const a = bridge.a, b = bridge.b;
    const dx = b.x - a.x, dz = b.y - a.y;
    const len = Math.hypot(dx, dz);
    const ry = alignRy(dx, dz);
    const segs = 14;

    for (let i = 0; i < segs; i++) {
      const t0 = i / segs, t1 = (i + 1) / segs;
      const tm = (t0 + t1) / 2;
      const x = a.x + dx * tm, zm = a.y + dz * tm;
      const lift = Math.max(0.12, bridge.deckLift * Math.sin(Math.PI * tm) * 0.8 + 0.15);
      const plank = addBox(g, len / segs + 0.06, 0.1, bridge.halfWidth * 1.9, M.wood, x, lift - 0.05, zm, ry);
      plank.castShadow = true;
      // railing posts
      if (i % 2 === 0) {
        for (const s of [-1, 1]) {
          const ox = -dz / len * bridge.halfWidth * 0.92 * s;
          const oz = dx / len * bridge.halfWidth * 0.92 * s;
          addBox(g, 0.09, 0.95, 0.09, M.timberDark, x + ox, lift + 0.42, zm + oz);
        }
      }
    }
    // rails as tilted segments
    for (let i = 0; i < 4; i++) {
      const t0 = i / 4, t1 = (i + 1) / 4;
      const x0 = a.x + dx * t0, z0 = a.y + dz * t0;
      const x1 = a.x + dx * t1, z1 = a.y + dz * t1;
      const l0 = Math.max(0.12, bridge.deckLift * Math.sin(Math.PI * t0) * 0.8 + 0.15);
      const l1 = Math.max(0.12, bridge.deckLift * Math.sin(Math.PI * t1) * 0.8 + 0.15);
      for (const s of [-1, 1]) {
        const ox = -dz / len * bridge.halfWidth * 0.92 * s;
        const oz = dx / len * bridge.halfWidth * 0.92 * s;
        const segLen = Math.hypot(x1 - x0, z1 - z0);
        const rail = addBox(g, segLen + 0.05, 0.07, 0.05, M.timber,
          (x0 + x1) / 2 + ox, (l0 + l1) / 2 + 0.82, (z0 + z1) / 2 + oz, alignRy(x1 - x0, z1 - z0));
        rail.rotation.z = Math.atan2(l1 - l0, segLen);
      }
    }
    // piers
    for (const t of [0.32, 0.68]) {
      const x = a.x + dx * t, z = a.y + dz * t;
      addCyl(g, 0.16, 0.2, 2.2, M.timberDark, x, -0.4, z, 8);
    }
    this.scene.add(g);

    // rail colliders
    for (const s of [-1, 1]) {
      const ox = -dz / len * bridge.halfWidth * 0.92 * s;
      const oz = dx / len * bridge.halfWidth * 0.92 * s;
      this.walls.push({ ax: a.x + ox, az: a.y + oz, bx: b.x + ox, bz: b.y + oz, r: 0.12 });
    }
  }

  buildWheelAssembly() {
    const g = new THREE.Group();
    const wx = P.wheel[0], wz = P.wheel[1];
    const wheelY = 1.5;
    g.position.set(wx, wheelY, wz);

    const wheel = new THREE.Group();
    const R = 2.1;
    // rims
    for (const ox of [-0.55, 0.55]) {
      const rim = new THREE.Mesh(new THREE.TorusGeometry(R, 0.075, 8, 40), M.timberDark);
      rim.rotation.y = Math.PI / 2;
      rim.position.x = ox;
      rim.castShadow = true;
      wheel.add(rim);
    }
    // spokes + paddles
    for (let i = 0; i < 10; i++) {
      const ang = (i / 10) * Math.PI * 2;
      const spoke = new THREE.Mesh(new THREE.BoxGeometry(1.0, R - 0.1, 0.07), M.timber);
      spoke.position.set(0, Math.cos(ang) * (R - 0.1) / 2, Math.sin(ang) * (R - 0.1) / 2);
      spoke.rotation.x = ang;
      spoke.castShadow = true;
      wheel.add(spoke);

      const paddle = new THREE.Mesh(new THREE.BoxGeometry(1.15, 0.06, 0.5), M.timber);
      const pr = R - 0.18;
      paddle.position.set(0, Math.cos(ang) * pr, Math.sin(ang) * pr);
      paddle.rotation.x = ang;
      paddle.castShadow = true;
      wheel.add(paddle);
    }
    // hub
    const hub = new THREE.Mesh(new THREE.CylinderGeometry(0.24, 0.24, 1.4, 12), M.timberDark);
    hub.rotation.z = Math.PI / 2;
    wheel.add(hub);
    g.add(wheel);
    this.wheelGroup = wheel;

    // axle + supports
    const axle = new THREE.Mesh(new THREE.CylinderGeometry(0.1, 0.1, 3.1, 10), M.iron);
    axle.rotation.z = Math.PI / 2;
    axle.castShadow = true;
    g.add(axle);
    for (const ox of [-1.2, 1.2]) {
      const post = new THREE.Mesh(new THREE.BoxGeometry(0.22, wheelY + 0.2, 0.22), M.timberDark);
      post.position.set(ox, -wheelY / 2 + 0.05, 0.0);
      post.castShadow = true;
      g.add(post);
      const brace = new THREE.Mesh(new THREE.BoxGeometry(0.14, 1.9, 0.14), M.timberDark);
      brace.position.set(ox, -wheelY / 2 + 0.35, 0.75);
      brace.rotation.x = 0.62;
      brace.castShadow = true;
      g.add(brace);
      const brace2 = brace.clone();
      brace2.rotation.x = -0.62;
      brace2.position.z = -0.75;
      g.add(brace2);
    }

    this.scene.add(g);
    this.circles.push({ x: P.wheel[0] + 1.2, z: P.wheel[1], r: 0.3 });
    this.circles.push({ x: P.wheel[0] - 1.2, z: P.wheel[1], r: 0.3 });

    // driftwood wedged in the wheel (east side, reachable from the bank)
    const dw = new THREE.Group();
    const b1 = addBox(dw, 2.6, 0.16, 0.34, M.wood, -10.55, 0.55, 10.15, 0.5);
    b1.rotation.z = 0.28;
    const b2 = addBox(dw, 2.1, 0.14, 0.3, M.straw, -10.7, 0.95, 10.75, -0.9);
    b2.rotation.z = -0.2;
    const b3 = addBox(dw, 1.6, 0.12, 0.26, M.wood, -10.9, 0.3, 10.5, 1.3);
    b3.rotation.z = 0.4;
    this.driftwoodGroup = dw;
    this.driftwoodBoards = [b1, b2, b3];
    this.driftwoodRest = [
      { p: new THREE.Vector3(-9.95, 0.32, 8.75), r: 0.5 },
      { p: new THREE.Vector3(-9.6, 0.36, 9.35), r: 1.1 },
      { p: new THREE.Vector3(-10.05, 0.3, 9.9), r: 0.2 },
    ];
    this.driftwoodHome = this.driftwoodBoards.map(b => ({ p: b.position.clone(), r: b.rotation.z }));
    this.scene.add(dw);
  }

  buildGate() {
    const g = new THREE.Group();
    const gx = P.gate[0], gz = P.gate[1];
    const dirX = -14.2 - (-14.92), dirZ = 5 - 3.72;
    const dl = Math.hypot(dirX, dirZ);
    const ry = alignRy(dirX / dl, dirZ / dl) + Math.PI / 2;
    g.position.set(gx, groundHeight(gx, gz), gz);
    g.rotation.y = ry;
    this.scene.add(g);

    // frame posts (local x = across the channel)
    for (const s of [-1, 1]) {
      addBox(g, 0.24, 2.2, 0.24, M.timberDark, s * 1.25, 1.1, 0);
      addBox(g, 0.12, 1.7, 0.3, M.iron, s * 0.98, 0.85, 0);
    }
    addBox(g, 2.9, 0.24, 0.26, M.timberDark, 0, 2.2, 0);

    // sliding plate
    const plate = new THREE.Mesh(new THREE.BoxGeometry(2.1, 1.3, 0.12), M.iron);
    plate.position.set(0, 0.8, 0);
    plate.castShadow = true;
    g.add(plate);
    this.gatePlate = plate;

    // winch on the east bank
    const wg = new THREE.Group();
    const wgb = P.winch;
    wg.position.set(wgb[0], groundHeight(wgb[0], wgb[1]), wgb[1]);
    this.scene.add(wg);
    addBox(wg, 0.2, 1.25, 0.2, M.timberDark, 0, 0.62, 0);
    addBox(wg, 0.5, 0.14, 0.16, M.timberDark, 0, 1.18, 0);
    const winchWheel = new THREE.Group();
    const torus = new THREE.Mesh(new THREE.TorusGeometry(0.34, 0.05, 8, 20), M.iron);
    torus.rotation.y = Math.PI / 2;
    winchWheel.add(torus);
    for (let i = 0; i < 3; i++) {
      const spoke = new THREE.Mesh(new THREE.BoxGeometry(0.05, 0.6, 0.05), M.iron);
      spoke.rotation.x = (i / 3) * Math.PI;
      winchWheel.add(spoke);
    }
    winchWheel.position.set(0.28, 1.18, 0);
    wg.add(winchWheel);
    this.winchWheel = winchWheel;
    this.circles.push({ x: wgb[0], z: wgb[1], r: 0.4 });
  }

  buildLandmarks() {
    // signpost at the junction
    const sg = new THREE.Group();
    const sx = P.signpost[0], sz = P.signpost[1];
    sg.position.set(sx, groundHeight(sx, sz), sz);
    sg.rotation.y = -0.55;
    this.scene.add(sg);
    addBox(sg, 0.14, 2.3, 0.14, M.timberDark, 0, 1.15, 0);
    const tex1 = makeSignTexture('← 水闸平台    磨坊屋 →');
    const tex2 = makeSignTexture('↑ 上游河滩    村口 ↓');
    for (const [tex, y, ry] of [[tex2, 1.86, 0.12], [tex1, 1.5, -0.06]]) {
      const board = new THREE.Mesh(
        new THREE.BoxGeometry(1.7, 0.42, 0.06),
        [
          M.wood, M.wood, M.wood, M.wood,
          new THREE.MeshBasicMaterial({ map: tex }),
          M.wood,
        ]
      );
      board.position.set(0, y, 0);
      board.rotation.y = ry;
      board.castShadow = true;
      sg.add(board);
    }
    this.circles.push({ x: sx, z: sz, r: 0.24 });

    // lantern posts
    const lanterns = [
      [-7.35, 44.35],
      [-10.9, 34.6],  // north bridge end
      [4.0, 22.6],
      [-12.75, 5.4],
      [-9.45, 6.75],  // wheel platform
      [-4.4, 11.4],
    ];
    for (const [lx, lz] of lanterns) {
      const lg = new THREE.Group();
      const gy = groundHeight(lx, lz);
      lg.position.set(lx, gy, lz);
      this.scene.add(lg);
      addBox(lg, 0.12, 2.3, 0.12, M.timberDark, 0, 1.15, 0);
      addBox(lg, 0.5, 0.08, 0.08, M.timberDark, 0.2, 2.26, 0);
      const lampMat = new THREE.MeshStandardMaterial({
        color: '#2a2116', emissive: new THREE.Color('#ffb45e'), emissiveIntensity: 1.35,
      });
      const lamp = new THREE.Mesh(new THREE.BoxGeometry(0.2, 0.28, 0.2), lampMat);
      lamp.position.set(0.38, 2.06, 0);
      lg.add(lamp);
      const light = new THREE.PointLight('#ffb45e', 6.4, 12, 2);
      light.position.set(lx + 0.38, gy + 2.0, lz);
      light.userData.base = 6.4;
      light.userData.phase = Math.random() * 10;
      this.scene.add(light);
      this.lanternLights.push(light);
      this.circles.push({ x: lx, z: lz, r: 0.2 });
    }

    // 阿岚 by the bridge
    this.villager = this.makePerson(M.robe, M.straw, false);
    this.villager.position.set(P.villager[0], groundHeight(P.villager[0], P.villager[1]), P.villager[1]);
    this.villager.rotation.y = Math.PI + 0.6;
    this.scene.add(this.villager);
    this.circles.push({ x: P.villager[0], z: P.villager[1], r: 0.32 });

    // broken bridge remnants upstream
    const bg = new THREE.Group();
    this.scene.add(bg);
    const rx = -21.4, rz = -15.6;
    for (const [ox, oz, tilt, h] of [[-0.6, -0.6, 0.16, 1.4], [0.9, 0.9, -0.22, 1.1], [0.2, 1.9, 0.3, 0.8]]) {
      const stump = new THREE.Mesh(new THREE.CylinderGeometry(0.13, 0.16, h, 8), M.timberDark);
      stump.position.set(rx + ox, -0.5 + h / 2, rz + oz);
      stump.rotation.z = tilt;
      stump.castShadow = true;
      bg.add(stump);
    }
    const plank1 = addBox(bg, 2.2, 0.12, 0.3, M.wood, -19.6, 0.18, -14.3, 0.8);
    plank1.rotation.z = 0.06;
    const plank2 = addBox(bg, 1.6, 0.1, 0.28, M.straw, -19.0, 0.1, -15.6, -0.4);
    plank2.rotation.z = -0.04;
  }

  buildNature() {
    const rand = mulberry32(1234567);
    let placed = 0, guard = 0;
    while (placed < 44 && guard++ < 800) {
      const x = BOUNDS.minX + 2 + rand() * (BOUNDS.maxX - BOUNDS.minX - 4);
      const z = BOUNDS.minZ + 2 + rand() * (BOUNDS.maxZ - BOUNDS.minZ - 4);
      if (distToPolyline(x, z, riverPts) < 6.5) continue;
      if (distToPolyline(x, z, leatPts) < 3.2) continue;
      if (distToPolyline(x, z, spillPts) < 2.6) continue;
      if (distToPolyline(x, z, canalPts) < 2.6) continue;
      let dPath = Infinity;
      for (const k of Object.keys(paths)) dPath = Math.min(dPath, distToPolyline(x, z, paths[k]));
      if (dPath < 3.2) continue;
      if (Math.hypot(x - P.hut[0], z - P.hut[1]) < 7) continue;
      if (Math.hypot(x - 12.5, z - 25) < 11) continue;
      if (Math.hypot(x - P.junction[0], z - P.junction[1]) < 5) continue;
      if (Math.hypot(x - P.upstream[0], z - P.upstream[1]) < 4) continue;
      if (Math.hypot(x - P.gate[0], z - P.gate[1]) < 5) continue;
      this.addTree(x, z, rand);
      placed++;
    }
    // rocks
    for (let i = 0; i < 14; i++) {
      const x = BOUNDS.minX + 3 + rand() * (BOUNDS.maxX - BOUNDS.minX - 6);
      const z = BOUNDS.minZ + 3 + rand() * (BOUNDS.maxZ - BOUNDS.minZ - 6);
      let dPath = Infinity;
      for (const k of Object.keys(paths)) dPath = Math.min(dPath, distToPolyline(x, z, paths[k]));
      if (dPath < 2.4) continue;
      const s = 0.3 + rand() * 0.55;
      const rock = new THREE.Mesh(new THREE.DodecahedronGeometry(s, 0), M.stoneDark);
      rock.position.set(x, groundHeight(x, z) + s * 0.4, z);
      rock.rotation.set(rand() * 3, rand() * 3, rand() * 3);
      rock.castShadow = true;
      rock.receiveShadow = true;
      this.scene.add(rock);
      if (s > 0.55) this.circles.push({ x, z, r: s * 0.9 });
    }
  }

  addTree(x, z, rand) {
    const g = new THREE.Group();
    g.position.set(x, groundHeight(x, z), z);
    const h = 2.2 + rand() * 2.4;
    const trunk = new THREE.Mesh(new THREE.CylinderGeometry(0.09, 0.16, h, 7), M.wood);
    trunk.position.y = h / 2;
    trunk.castShadow = true;
    g.add(trunk);
    const layers = 2 + Math.floor(rand() * 2);
    for (let i = 0; i < layers; i++) {
      const r = (1.15 - i * 0.28) * (0.8 + rand() * 0.5);
      const cone = new THREE.Mesh(new THREE.ConeGeometry(r, 1.3, 8), rand() > 0.5 ? M.plant : M.plant2);
      cone.position.y = h * 0.62 + i * 0.72;
      cone.castShadow = true;
      g.add(cone);
    }
    g.rotation.y = rand() * Math.PI;
    this.scene.add(g);
    this.circles.push({ x, z, r: 0.45 });
  }

  buildWater() {
    const gate = P.gate;
    const wheelP = P.wheel;
    const leatUpper = [[-17.9, -1.2], [-16.6, 0.8], [-15.4, 2.8], [gate[0], gate[1]]];
    const leatMid = [[gate[0], gate[1]], [-14.2, 5], [-12.9, 7.6], [-11.8, 9.8], [wheelP[0], wheelP[1]]];
    const tail = [[wheelP[0], wheelP[1]], [-11.6, 12.4], [-12.6, 13.2], [-13.0, 13.8]];

    this.waters = {
      river: makeFlowRibbon(this.scene, riverPts, 5.2, WATER.river, '#4b6a7e', 0.45, 0.85),
      leatUpper: makeFlowRibbon(this.scene, leatUpper, 1.6, WATER.leat, '#5d8195', 0.85, 0.7),
      leatMid: makeFlowRibbon(this.scene, leatMid, 1.6, WATER.leat, '#5d8195', 0.9, 0.7),
      spill: makeFlowRibbon(this.scene, spillPts, 1.1, WATER.spill, '#5d8195', 0.8, 0.65),
      tail: makeFlowRibbon(this.scene, tail, 1.4, WATER.spill, '#55798c', 0.85, 0.65),
      canal: makeFlowRibbon(this.scene, canalPts, 1.35, WATER.canal, '#5a7d90', 0.8, 0.7),
    };
    this.waters.spill.userData.level = 0;
    this.waters.spill.userData.target = 0;
    this.waters.spill.visible = false;
    this.waters.tail.userData.level = 0;
    this.waters.tail.userData.target = 0;
    this.waters.tail.visible = false;
    this.waters.canal.userData.level = 0;
    this.waters.canal.userData.target = 0;
    this.waters.canal.visible = false;
  }

  buildHorizon() {
    const hillMat = new THREE.MeshBasicMaterial({ color: '#10161b' });
    const rand = mulberry32(99);
    for (let i = 0; i < 9; i++) {
      const ang = (i / 9) * Math.PI * 2 + rand() * 0.3;
      const dist = 62 + rand() * 30;
      const x = Math.cos(ang) * dist;
      const z = 5 + Math.sin(ang) * dist;
      const h = 16 + rand() * 22;
      const hill = new THREE.Mesh(new THREE.ConeGeometry(24 + rand() * 16, h, 5), hillMat);
      hill.position.set(x, h * 0.32, z);
      hill.rotation.y = rand() * Math.PI;
      this.scene.add(hill);
    }
  }

  // ---------- collisions ----------

  resolveMovement(px, pz, nx, nz, r) {
    let x = nx, z = nz;
    const m = 0.55;
    x = Math.min(BOUNDS.maxX - m, Math.max(BOUNDS.minX + m, x));
    z = Math.min(BOUNDS.maxZ - m, Math.max(BOUNDS.minZ + m, z));

    const channels = [
      { pts: riverPts, r: 3.35, bridgeOk: true },
      { pts: leatPts, r: 1.3, bridgeOk: false },
      { pts: spillPts, r: 0.95, bridgeOk: false },
    ];

    for (let iter = 0; iter < 2; iter++) {
      for (const c of this.circles) {
        const d = Math.hypot(x - c.x, z - c.z);
        const min = r + c.r;
        if (d < min && d > 1e-6) {
          const push = (min - d) / d;
          x += (x - c.x) * push;
          z += (z - c.z) * push;
        }
      }
      for (const w of this.walls) {
        const cp = closestOnSeg(x, z, w.ax, w.az, w.bx, w.bz);
        const d = Math.hypot(x - cp[0], z - cp[1]);
        const min = r + w.r;
        if (d < min && d > 1e-6) {
          const push = (min - d) / d;
          x += (x - cp[0]) * push;
          z += (z - cp[1]) * push;
        }
      }
      for (const ch of channels) {
        if (ch.bridgeOk && bridgeInfo(x, z).onDeck) continue;
        const cp = closestOnPolyline(x, z, ch.pts);
        const d = Math.hypot(x - cp[0], z - cp[1]);
        const min = r + ch.r;
        if (d < min && d > 1e-6) {
          const push = (min - d) / d;
          x += (x - cp[0]) * push;
          z += (z - cp[1]) * push;
        }
      }
      x = Math.min(BOUNDS.maxX - m, Math.max(BOUNDS.minX + m, x));
      z = Math.min(BOUNDS.maxZ - m, Math.max(BOUNDS.minZ + m, z));
    }
    return [x, z];
  }

  // ---------- state visuals ----------

  applyState(state) {
    const w = this.waters;
    w.leatMid.userData.target = state.gate === 'maintenance' ? 0 : 1;
    w.spill.userData.target = state.gate === 'maintenance' ? 1 : 0;
    w.tail.userData.target = state.restored ? 1 : 0;
    w.canal.userData.target = state.restored ? 1 : 0;
    this.plateTarget = state.gate === 'maintenance' ? -0.35 : 0.8;
    this.endedLight = state.restored;
    if (state.restored) this.winchSpinTarget += Math.PI * 2;
  }

  clearDriftwood() {
    if (this.driftAnim < 0) this.driftAnim = 0;
    this.winchSpinTarget += Math.PI * 2;
  }

  resetVisuals() {
    this.wheelAngle = 0;
    this.wheelVel = 0;
    this.millAngle = 0;
    this.plateTarget = 0.8;
    this.gatePlate.position.y = 0.8;
    this.winchSpinCur = 0;
    this.winchSpinTarget = 0;
    this.driftAnim = -1;
    this.driftwoodBoards.forEach((b, i) => {
      b.position.copy(this.driftwoodHome[i].p);
      b.rotation.z = this.driftwoodHome[i].r;
      b.rotation.x = 0;
    });
    for (const k of Object.keys(this.waters)) {
      const w = this.waters[k];
      w.userData.level = w.userData.target;
      w.material.opacity = w.userData.baseOpacity * w.userData.level;
      w.visible = w.userData.level > 0.01;
    }
    this.endedLight = false;
    this.applyState({ gate: 'intake', restored: false });
    for (const k of Object.keys(this.waters)) {
      const w = this.waters[k];
      w.userData.level = w.userData.target;
      w.material.opacity = w.userData.baseOpacity * w.userData.level;
      w.visible = w.userData.level > 0.01;
    }
  }

  // ---------- per-frame ----------

  update(dt, t, state) {
    this.t = t;

    // wheel
    if (state.restored) {
      this.wheelVel = Math.min(this.wheelVel + dt * 0.7, 1.45);
    } else {
      this.wheelVel = 0;
    }
    this.wheelAngle += this.wheelVel * dt;
    const jitter = (state.gate === 'intake') ? Math.sin(t * 6.5) * 0.006 : 0;
    this.wheelGroup.rotation.x = this.wheelAngle + jitter;

    // millstone
    if (state.restored) {
      this.millAngle += dt * 1.5;
      this.millstone.rotation.y = this.millAngle;
    }

    // water scroll + fade
    for (const k of Object.keys(this.waters)) {
      const w = this.waters[k];
      const ud = w.userData;
      w.material.map.offset.y -= ud.speed * dt / 6;
      ud.level += (ud.target - ud.level) * Math.min(1, dt * 2.2);
      w.material.opacity = ud.baseOpacity * ud.level;
      w.visible = ud.level > 0.02;
    }

    // gate plate
    this.gatePlate.position.y += (this.plateTarget - this.gatePlate.position.y) * Math.min(1, dt * 3.2);

    // winch spin
    this.winchSpinCur += (this.winchSpinTarget - this.winchSpinCur) * Math.min(1, dt * 4);
    this.winchWheel.rotation.x = this.winchSpinCur;

    // driftwood clearing animation
    if (this.driftAnim >= 0 && this.driftAnim < 1) {
      this.driftAnim = Math.min(1, this.driftAnim + dt / 1.1);
      const e = easeInOut(this.driftAnim);
      this.driftwoodBoards.forEach((b, i) => {
        const home = this.driftwoodHome[i];
        const rest = this.driftwoodRest[i];
        b.position.lerpVectors(home.p, rest.p, e);
        b.position.y += Math.sin(Math.PI * e) * (0.8 + i * 0.15);
        b.rotation.z = home.r + e * rest.r * 2;
        b.rotation.x = e * 0.7;
      });
    }

    // NPC idle
    this.villager.rotation.y = Math.PI + 0.6 + Math.sin(t * 0.6) * 0.05;
    this.miller.position.y = groundHeight(P.hut[0], P.hut[1]) + Math.sin(t * 1.4) * 0.008;

    // lantern flicker
    for (const l of this.lanternLights) {
      l.intensity = l.userData.base * (0.9 + 0.1 * Math.sin(t * 7 + l.userData.phase) * Math.sin(t * 3.3 + l.userData.phase * 2));
    }
    if (this.furnaceFire) {
      this.furnaceFire.material.opacity = 0.75 + Math.sin(t * 9.2) * 0.12 + Math.sin(t * 23.7) * 0.06;
      this.furnaceLight.intensity = 12 + Math.sin(t * 8.6) * 1.6;
    }

    // extra window lights toward ending
    const target = this.endedLight ? 2.0 : 0.12;
    for (const m of this.windowExtra) {
      m.emissiveIntensity += (target - m.emissiveIntensity) * Math.min(1, dt * 1.2);
    }
  }
}

// ---------- helpers ----------

function closestOnSeg(px, pz, ax, az, bx, bz) {
  const abx = bx - ax, abz = bz - az;
  const len2 = abx * abx + abz * abz || 1e-9;
  const t = Math.max(0, Math.min(1, ((px - ax) * abx + (pz - az) * abz) / len2));
  return [ax + abx * t, az + abz * t];
}

function closestOnPolyline(px, pz, pts) {
  let best = null, bd = Infinity;
  for (let i = 0; i < pts.length - 1; i++) {
    const [cx, cz] = closestOnSeg(px, pz, pts[i][0], pts[i][1], pts[i + 1][0], pts[i + 1][1]);
    const d = Math.hypot(px - cx, pz - cz);
    if (d < bd) { bd = d; best = [cx, cz]; }
  }
  return best;
}

function easeInOut(t) {
  return t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
}

function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
