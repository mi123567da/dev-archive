import * as THREE from '../vendor/three.module.js';
import { P, groundHeight } from './terrain.js';

function clamp(v, a, b) { return Math.max(a, Math.min(b, v)); }

export class OrbitCamera {
  constructor(camera, dom) {
    this.camera = camera;
    this.yaw = 0;
    this.pitch = 0.34;
    this.dist = 5.8;
    this.target = new THREE.Vector3(P.spawn[0], groundHeight(P.spawn[0], P.spawn[1]) + 1.5, P.spawn[1]);
    this.dragging = false;
    this.lastX = 0;
    this.lastY = 0;
    this.freeLook = false;
    this.occluders = [];
    this.raycaster = new THREE.Raycaster();
    this.bind(dom);
  }

  setOccluders(list) {
    this.occluders = list;
  }

  bind(dom) {
    dom.addEventListener('pointerdown', (e) => {
      if (e.button !== 0) return;
      this.dragging = true;
      this.lastX = e.clientX;
      this.lastY = e.clientY;
      dom.classList.add('touch');
      try { dom.setPointerCapture(e.pointerId); } catch { /* ignore */ }
    });
    dom.addEventListener('pointerup', (e) => {
      this.dragging = false;
      dom.classList.remove('touch');
      try { dom.releasePointerCapture(e.pointerId); } catch { /* ignore */ }
    });
    dom.addEventListener('pointerleave', () => {
      this.dragging = false;
      dom.classList.remove('touch');
    });
    dom.addEventListener('pointermove', (e) => {
      if (!this.dragging) return;
      const dx = e.clientX - this.lastX;
      const dy = e.clientY - this.lastY;
      this.lastX = e.clientX;
      this.lastY = e.clientY;
      this.yaw -= dx * 0.0045;
      this.pitch = clamp(this.pitch + dy * 0.0038, 0.06, 1.15);
    });
    dom.addEventListener('wheel', (e) => {
      e.preventDefault();
      this.dist = clamp(this.dist * (1 + e.deltaY * 0.001), 2.6, 10.5);
    }, { passive: false });
  }

  reset() {
    this.yaw = 0;
    this.pitch = 0.34;
    this.dist = 5.8;
    this.target.set(P.spawn[0], groundHeight(P.spawn[0], P.spawn[1]) + 1.5, P.spawn[1]);
  }

  update(dt, playerPos, titleOrbit = false) {
    const desired = new THREE.Vector3(playerPos.x, playerPos.y + 1.55, playerPos.z);
    this.target.lerp(desired, Math.min(1, dt * 8));

    if (titleOrbit) {
      this.yaw = Math.sin(performance.now() / 9000) * 0.5 + 0.25;
    }

    const cp = Math.cos(this.pitch);
    const sp = Math.sin(this.pitch);
    let px = this.target.x + Math.sin(this.yaw) * cp * this.dist;
    let pz = this.target.z + Math.cos(this.yaw) * cp * this.dist;
    let py = this.target.y + sp * this.dist;

    const minY = groundHeight(px, pz) + 0.35;
    if (py < minY) py = minY;

    this.camera.position.set(px, py, pz);

    // pull the camera in front of roofs/walls instead of clipping through them
    if (this.occluders.length) {
      const dir = new THREE.Vector3(px, py, pz).sub(this.target);
      const len = dir.length();
      if (len > 0.01) {
        dir.divideScalar(len);
        this.raycaster.set(this.target, dir);
        this.raycaster.far = len;
        const hits = this.raycaster.intersectObjects(this.occluders, true);
        if (hits.length) {
          const d = Math.max(1.2, hits[0].distance - 0.3);
          this.camera.position.copy(this.target).addScaledVector(dir, d);
        }
      }
    }

    this.camera.lookAt(this.target);
  }
}
