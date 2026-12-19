export class Interactions {
  constructor(ui) {
    this.ui = ui;
    this.items = [];
    this.current = null;
    this.locked = false;
  }

  add(item) {
    this.items.push({
      id: item.id,
      x: item.x,
      z: item.z,
      radius: item.radius ?? 2.8,
      label: item.label,
      enabled: item.enabled || (() => true),
      onUse: item.onUse,
    });
  }

  setLocked(v) { this.locked = v; }

  update(px, pz) {
    if (this.locked) {
      if (this.current) {
        this.current = null;
        this.ui.hidePrompt();
      }
      return;
    }
    let best = null;
    let bd = Infinity;
    for (const it of this.items) {
      if (it.enabled && !it.enabled()) continue;
      const d = Math.hypot(px - it.x, pz - it.z);
      if (d < it.radius && d < bd) {
        bd = d;
        best = it;
      }
    }
    this.current = best;
    if (best) this.ui.showPrompt(best.label);
    else this.ui.hidePrompt();
  }

  use() {
    if (this.locked || !this.current) return false;
    this.current.onUse();
    return true;
  }
}
