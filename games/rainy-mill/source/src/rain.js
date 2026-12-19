import * as THREE from '../vendor/three.module.js';

function streakTexture() {
  const c = document.createElement('canvas');
  c.width = 16; c.height = 64;
  const ctx = c.getContext('2d');
  const g = ctx.createLinearGradient(0, 0, 0, 64);
  g.addColorStop(0, 'rgba(200,220,235,0)');
  g.addColorStop(0.45, 'rgba(200,220,235,0.9)');
  g.addColorStop(1, 'rgba(200,220,235,0)');
  ctx.fillStyle = g;
  ctx.fillRect(6.5, 0, 3, 64);
  const tex = new THREE.CanvasTexture(c);
  return tex;
}

export class Rain {
  constructor(scene) {
    this.count = 1600;
    this.intensity = 1;
    this.target = 1;
    this.area = 42;
    this.height = 24;

    const geo = new THREE.BufferGeometry();
    this.positions = new Float32Array(this.count * 3);
    this.speeds = new Float32Array(this.count);
    const rand = mulberry32(777);
    for (let i = 0; i < this.count; i++) {
      this.positions[i * 3] = (rand() - 0.5) * this.area;
      this.positions[i * 3 + 1] = rand() * this.height;
      this.positions[i * 3 + 2] = (rand() - 0.5) * this.area;
      this.speeds[i] = 15 + rand() * 8;
    }
    geo.setAttribute('position', new THREE.BufferAttribute(this.positions, 3));

    const mat = new THREE.PointsMaterial({
      color: '#b6c9d9',
      size: 0.17,
      map: streakTexture(),
      transparent: true,
      opacity: 0.62,
      depthWrite: false,
      sizeAttenuation: true,
    });

    this.points = new THREE.Points(geo, mat);
    this.points.frustumCulled = false;
    scene.add(this.points);
    this.material = mat;
    this.center = new THREE.Vector3();
  }

  reset() {
    this.intensity = 1;
    this.target = 1;
    this.material.opacity = 0.62;
  }

  update(dt, center) {
    this.intensity += (this.target - this.intensity) * Math.min(1, dt * 0.5);
    const vis = this.intensity > 0.03;
    this.points.visible = vis;
    if (!vis) return;
    this.material.opacity = 0.62 * this.intensity;

    this.center.copy(center);
    const p = this.positions;
    const wind = 1.6 * dt;
    for (let i = 0; i < this.count; i++) {
      p[i * 3 + 1] -= this.speeds[i] * dt;
      p[i * 3] += wind;
      if (p[i * 3 + 1] < -2) {
        p[i * 3] = center.x + (Math.random() - 0.5) * this.area;
        p[i * 3 + 1] = center.y + 12 + Math.random() * this.height * 0.6;
        p[i * 3 + 2] = center.z + (Math.random() - 0.5) * this.area;
      }
    }
    this.points.geometry.attributes.position.needsUpdate = true;
  }
}

function mulberry32(a) {
  return function () {
    a |= 0; a = (a + 0x6D2B79F5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}
