export class UI {
  constructor() {
    this.el = {
      hud: document.getElementById('hud'),
      objective: document.getElementById('objective-text'),
      clueList: document.getElementById('clue-list'),
      clueCount: document.getElementById('clue-count'),
      prompt: document.getElementById('prompt'),
      promptText: document.getElementById('prompt-text'),
      toast: document.getElementById('toast'),
      dialog: document.getElementById('dialog'),
      dlgName: document.getElementById('dlg-name'),
      dlgText: document.getElementById('dlg-text'),
      dlgHint: document.getElementById('dlg-hint'),
      title: document.getElementById('title-screen'),
      victory: document.getElementById('victory'),
      vStats: document.getElementById('v-stats'),
      btnSound: document.getElementById('btn-sound'),
    };

    this.dialogOpen = false;
    this.lines = [];
    this.lineIndex = 0;
    this.typed = 0;
    this.typing = false;
    this.onEnd = null;
    this.currentFull = '';
    this.speed = 36;
    this.promptLabel = null;
    this.toastTimer = null;
  }

  bindStart(cb) { document.getElementById('btn-start').addEventListener('click', cb); }
  bindRestart(cb) { document.getElementById('btn-restart').addEventListener('click', cb); }
  bindSound(cb) { this.el.btnSound.addEventListener('click', cb); }
  bindRoam(cb) { document.getElementById('btn-roam').addEventListener('click', cb); }
  bindRestartV(cb) { document.getElementById('btn-restart-v').addEventListener('click', cb); }

  hideTitle() { this.el.title.classList.add('hidden'); }
  showHUD() { this.el.hud.classList.remove('hidden'); }

  setObjective(html) {
    this.el.objective.innerHTML = html;
  }

  setClues(clues) {
    let n = 0;
    for (const li of this.el.clueList.querySelectorAll('li')) {
      const key = li.dataset.clue;
      const found = !!clues[key];
      li.classList.toggle('found', found);
      if (found) n++;
    }
    this.el.clueCount.textContent = `${n}/3`;
  }

  showPrompt(label) {
    if (this.promptLabel === label) return;
    this.promptLabel = label;
    this.el.promptText.textContent = label;
    this.el.prompt.classList.remove('hidden');
  }

  hidePrompt() {
    if (this.promptLabel === null) return;
    this.promptLabel = null;
    this.el.prompt.classList.add('hidden');
  }

  toast(text, ms = 2600) {
    const t = this.el.toast;
    t.textContent = text;
    t.classList.add('show');
    clearTimeout(this.toastTimer);
    this.toastTimer = setTimeout(() => t.classList.remove('show'), ms);
  }

  dialog(lines, onEnd) {
    this.lines = lines;
    this.lineIndex = 0;
    this.onEnd = onEnd || null;
    this.dialogOpen = true;
    this.el.dialog.classList.remove('hidden');
    this.hidePrompt();
    this.startLine();
  }

  startLine() {
    const line = this.lines[this.lineIndex];
    this.el.dlgName.textContent = line.name || '';
    this.currentFull = line.text;
    this.typed = 0;
    this.typing = true;
    this.el.dlgText.textContent = '';
    this.el.dlgHint.textContent = '按 E 继续';
  }

  advanceDialog() {
    if (!this.dialogOpen) return false;
    if (this.typing) {
      this.typed = this.currentFull.length;
      this.el.dlgText.textContent = this.currentFull;
      this.typing = false;
      return true;
    }
    this.lineIndex++;
    if (this.lineIndex >= this.lines.length) {
      this.closeDialog();
      return true;
    }
    this.startLine();
    return true;
  }

  closeDialog() {
    this.dialogOpen = false;
    this.el.dialog.classList.add('hidden');
    const cb = this.onEnd;
    this.onEnd = null;
    if (cb) cb();
  }

  isDialogOpen() { return this.dialogOpen; }

  update(dt) {
    if (!this.dialogOpen || !this.typing) return;
    this.typed += this.speed * dt;
    const shown = Math.min(this.currentFull.length, Math.floor(this.typed));
    if (shown !== this.el.dlgText.textContent.length) {
      this.el.dlgText.textContent = this.currentFull.slice(0, shown);
    }
    if (shown >= this.currentFull.length) this.typing = false;
  }

  showVictory(statsText) {
    this.el.vStats.textContent = statsText;
    this.el.victory.classList.remove('hidden');
  }

  hideVictory() {
    this.el.victory.classList.add('hidden');
  }

  isVictoryOpen() {
    return !this.el.victory.classList.contains('hidden');
  }

  setSoundLabel(on) {
    this.el.btnSound.textContent = on ? '声音：开' : '声音：关';
  }

  reset(objectiveHtml, clues) {
    this.closeDialog();
    this.hideVictory();
    this.hidePrompt();
    this.el.toast.classList.remove('show');
    this.setObjective(objectiveHtml);
    this.setClues(clues);
  }
}
