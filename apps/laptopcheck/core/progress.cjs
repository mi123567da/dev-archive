'use strict';
const fs=require('node:fs'),path=require('node:path');const {appendLine,atomicJson}=require('./persistence.cjs');const {localTimestamp}=require('./time.cjs');
class ProgressLog{constructor(root){this.root=root;this.file=path.join(root,'Development','progress.jsonl');}write(step,status,message,evidence={}){const event={time:localTimestamp(),step,status,message,evidence};appendLine(this.file,JSON.stringify(event));atomicJson(path.join(this.root,'Development','current-step.json'),event);return event;}}
module.exports={ProgressLog};
