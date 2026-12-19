export class GameState {
  constructor() {
    this.reset();
  }

  reset() {
    this.clues = { procedure: false, driftwood: false, pressure: false };
    this.gate = 'intake'; // intake → maintenance → restored
    this.logCleared = false;
    this.restored = false;
    this.talkedVillager = false;
    this.metMiller = false;
    this.ended = false;
    this.tRestored = 0;
  }

  clueCount() {
    return Object.values(this.clues).filter(Boolean).length;
  }

  objectiveText() {
    if (!this.talkedVillager) return '走到桥头，和披蓑衣的村民谈谈。';
    if (this.restored) return '水车已修好。随便走走，看看雨里的<span style="color:#e8b467">村子</span>。';
    if (this.gate === 'maintenance' && this.logCleared) return '<b>扳开导流闸门</b>，恢复引水。';
    if (this.gate === 'maintenance') return '<b>清出</b>卡在轮辐里的断木。';
    if (this.clues.pressure) return '到<b>水闸平台</b>操作：先截流 → 再清障 → 后开闸。';
    return '修好磨坊：找出水车停转的原因。<br><span class="dim">磨坊屋 · 上游河滩 · 水闸平台，路在脚下。</span>';
  }
}
