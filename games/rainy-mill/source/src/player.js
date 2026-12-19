import * as THREE from '../vendor/three.module.js';
import { P, groundHeight, bridgeInfo } from './terrain.js';

export class Player {
  constructor(scene, world) {
    this.world = world;
    this.radius = 0.42;
    this.pos = new THREE.Vector3(P.spawn[0], 0, P.spawn[1]);
    this.pos.y = this.groundY(this.pos.x, this.pos.z);
    this.yaw = Math.PI;
    this.targetYaw = Math.PI;
    this.vel = new THREE.Vector2();
    this.walkPhase = 0;
    this.moving = false;
    this.speedWalk = 4.3;
    this.speedRun = 6.9;
    this.build(scene);
  }

  build(scene) {
    const g = new THREE.Group();
    const inner = new THREE.Group();
    g.add(inner);

    const robeMat = new THREE.MeshStandardMaterial({ color: '#46525c', roughness: 0.9 });
    const trimMat = new THREE.MeshStandardMaterial({ color: '#2c333a', roughness: 0.9 });
    const skinMat = new THREE.MeshStandardMaterial({ color: '#d9b18c', roughness: 0.8 });
    const hatMat = new THREE.MeshStandardMaterial({ color: '#3a3f36', roughness: 0.95 });
    const scarfMat = new THREE.MeshStandardMaterial({ color: '#8a6f4d', roughness: 0.95 });

    const robe = new THREE.Mesh(new THREE.CylinderGeometry(0.17, 0.33, 0.92, 12), robeMat);
    robe.position.y = 0.58;
    robe.castShadow = true;
    inner.add(robe);

    const belt = new THREE.Mesh(new THREE.CylinderGeometry(0.205, 0.215, 0.09, 12), trimMat);
    belt.position.y = 0.78;
    inner.add(belt);

    const shoulders = new THREE.Mesh(new THREE.SphereGeometry(0.21, 12, 10), robeMat);
    shoulders.position.y = 1.05;
    shoulders.scale.y = 0.7;
    shoulders.castShadow = true;
    inner.add(shoulders);

    const scarf = new THREE.Mesh(new THREE.TorusGeometry(0.13, 0.055, 8, 14), scarfMat);
    scarf.position.y = 1.18;
    scarf.rotation.x = Math.PI / 2;
    inner.add(scarf);

    const head = new THREE.Mesh(new THREE.SphereGeometry(0.145, 14, 12), skinMat);
    head.position.y = 1.31;
    head.castShadow = true;
    inner.add(head);

    const hat = new THREE.Mesh(new THREE.ConeGeometry(0.2, 0.18, 12), hatMat);
    hat.position.y = 1.47;
    inner.add(hat);

    // backpack
    const pack = new THREE.Mesh(new THREE.BoxGeometry(0.3, 0.4, 0.18), new THREE.MeshStandardMaterial({ color: '#4c4030', roughness: 1 }));
    pack.position.set(0, 0.92, -0.24);
    pack.castShadow = true;
    inner.add(pack);
    const roll = new THREE.Mesh(new THREE.CylinderGeometry(0.09, 0.09, 0.34, 8), new THREE.MeshStandardMaterial({ color: '#6a5a42', roughness: 1 }));
    roll.rotation.z = Math.PI / 2;
    roll.position.set(0, 1.14, -0.26);
    inner.add(roll);

    // legs
    const legGeo = new THREE.CylinderGeometry(0.055, 0.05, 0.34, 7);
    this.legL = new THREE.Mesh(legGeo, trimMat);
    this.legR = new THREE.Mesh(legGeo, trimMat);
    this.legL.position.set(-0.09, 0.18, 0);
    this.legR.position.set(0.09, 0.18, 0);
    inner.add(this.legL, this.legR);

    // arm + lantern
    const arm = new THREE.Mesh(new THREE.CylinderGeometry(0.05, 0.06, 0.5, 7), robeMat);
    arm.position.set(0.22, 0.82, 0.1);
    arm.rotation.x = 0.55;
    arm.rotation.z = -0.25;
    inner.add(arm);

    const lantern = new THREE.Group();
    const frame = new THREE.Mesh(new THREE.CylinderGeometry(0.075, 0.09, 0.2, 8, 1, true), trimMat);
    const glowMat = new THREE.MeshStandardMaterial({
      color: '#2a2116', emissive: new THREE.Color('#ffc678'), emissiveIntensity: 1.15,
    });
    const glow = new THREE.Mesh(new THREE.SphereGeometry(0.045, 8, 8), glowMat);
    lantern.add(frame, glow);
    lantern.position.set(0.28, 0.62, 0.24);
    inner.add(lantern);
    this.lantern = lantern;

    this.lanternLight = new THREE.PointLight('#ffc678', 3.0, 13, 2);
    this.lanternLight.position.set(0.28, 0.92, 0.26);
    inner.add(this.lanternLight);

    g.position.copy(this.pos);
    g.rotation.y = this.yaw;
    scene.add(g);
    this.group = g;
    this.inner = inner;
  }

  groundY(x, z) {
    const b = bridgeInfo(x, z);
    if (b.onDeck) return Math.max(b.lift, groundHeight(x, z));
    return groundHeight(x, z);
  }

  reset() {
    this.pos.set(P.spawn[0], 0, P.spawn[1]);
    this.pos.y = this.groundY(this.pos.x, this.pos.z);
    this.yaw = this.targetYaw = Math.PI;
    this.vel.set(0, 0);
    this.walkPhase = 0;
    this.group.position.copy(this.pos);
    this.group.rotation.y = this.yaw;
  }

  update(dt, input, camYaw, locked, moveDir = null) {
    const f = input.forward, r = input.right;
    this.moving = (f !== 0 || r !== 0 || !!moveDir) && !locked;

    let vx = 0, vz = 0;
    if (this.moving) {
      let dx, dz;
      if (moveDir) {
        dx = moveDir[0];
        dz = moveDir[1];
      } else {
        const fx = -Math.sin(camYaw), fz = -Math.cos(camYaw);
        const rx = Math.cos(camYaw), rz = -Math.sin(camYaw);
        dx = fx * f + rx * r;
        dz = fz * f + rz * r;
        const len = Math.hypot(dx, dz) || 1;
        dx /= len; dz /= len;
      }
      const speed = input.run ? this.speedRun : this.speedWalk;
      vx = dx * speed;
      vz = dz * speed;
      this.targetYaw = Math.atan2(dx, dz);
      this.walkPhase += dt * (input.run ? 12 : 8.4);
    }

    this.vel.x += (vx - this.vel.x) * Math.min(1, dt * 12);
    this.vel.y += (vz - this.vel.y) * Math.min(1, dt * 12);

    const nx = this.pos.x + this.vel.x * dt;
    const nz = this.pos.z + this.vel.y * dt;
    const [px, pz] = this.world.resolveMovement(this.pos.x, this.pos.z, nx, nz, this.radius);
    this.pos.x = px;
    this.pos.z = pz;

    const gy = this.groundY(this.pos.x, this.pos.z);
    this.pos.y += (gy - this.pos.y) * Math.min(1, dt * 10);

    let dyaw = this.targetYaw - this.yaw;
    while (dyaw > Math.PI) dyaw -= Math.PI * 2;
    while (dyaw < -Math.PI) dyaw += Math.PI * 2;
    this.yaw += dyaw * Math.min(1, dt * 13);

    this.group.position.copy(this.pos);
    this.group.rotation.y = this.yaw;

    const swing = this.moving ? Math.sin(this.walkPhase) : 0;
    this.legL.rotation.x = swing * 0.55;
    this.legR.rotation.x = -swing * 0.55;
    this.inner.position.y = this.moving ? Math.abs(Math.sin(this.walkPhase)) * 0.05 : Math.sin(performance.now() / 900) * 0.006;
    this.lantern.rotation.z = swing * 0.18;
    this.lanternLight.intensity = 2.9 + Math.sin(performance.now() / 260) * 0.22;
  }
}
