// Add model attribution to replies without treating account quota as turn usage.

const PLUGIN_ID = 'local.model-attribution-footer';
const START = `【模型落款规则 · ${PLUGIN_ID}】`;
const END = `【落款规则结束 · ${PLUGIN_ID}】`;

const GATEWAY_PREFIXES = ['magpie:', 'antigravity-acp:', 'antigravity-bridge/', 'zcode/', 'workbuddy/', 'codex/', 'qwen4-polystrata/'];

const MODEL_LABELS = new Map(Object.entries({
  'antigravity-acp:gemini-pro-orchestrator-neon': 'Neon',
  'antigravity-bridge/gemini-pro-orchestrator-neon': 'Neon',
  'gemini-pro-orchestrator-neon': 'Neon',
  'antigravity-acp:gemini-4-hydrogen': 'Hydrogen',
  'gemini-4-hydrogen': 'Hydrogen',
  'codex/gpt-6.2-sol': 'GPT-6.2-Sol',
  'gpt-6.2-sol': 'GPT-6.2-Sol',
  'codex/gpt-6.1-sol': 'GPT-6.1-Sol',
  'gpt-6.1-sol': 'GPT-6.1-Sol',
  'qwen4-polystrata/qwen4-35b-a3b-apex-i-compact': 'Qwen4本地',
  'qwen4-35b-a3b-apex-i-compact': 'Qwen4本地',
  'zcode/glm-5.4': 'ZCode GLM-5.4',
  'glm-5.4': 'ZCode GLM-5.4',
  'zcode/glm-5.3-flash': 'ZCode GLM-5.3-Flash',
  'glm-5.3-flash': 'ZCode GLM-5.3-Flash',
  'workbuddy/deepseek-v4.1-flash': 'wkbd DSH',
  'deepseek-v4.1-flash': 'wkbd DSH',
  'workbuddy/glm-5.3-flash': 'wkbd GLM-5.3-Flash'
}));

function stripGatewayPrefixes(model) {
  let name = model;
  for (;;) {
    const lowerName = name.toLowerCase();
    const prefix = GATEWAY_PREFIXES.find(candidate => lowerName.startsWith(candidate));
    if (!prefix) return name;
    name = name.slice(prefix.length).trim();
  }
}

function modelLabel(providerId, model) {
  const rawModel = typeof model === 'string' ? model.trim() : '';
  const provider = typeof providerId === 'string' ? providerId.trim().toLowerCase() : '';
  if (!rawModel) return '当前主模型（未标明）';

  const lowerModel = rawModel.toLowerCase();
  const qualified = provider ? `${provider}:${lowerModel}` : lowerModel;
  const unqualified = provider && lowerModel.startsWith(`${provider}:`)
    ? lowerModel.slice(provider.length + 1).trim()
    : lowerModel;

  return MODEL_LABELS.get(qualified)
    || MODEL_LABELS.get(lowerModel)
    || MODEL_LABELS.get(unqualified)
    || stripGatewayPrefixes(rawModel)
    || rawModel;
}

function buildBlock(mainLabel) {
  return `${START}
本轮主模型：${mainLabel}
子代理简称速查：gpt-advisor/codex-reviewer/codex-docs-researcher→GPT-6.2-Sol；qwen4-local→Qwen4本地；glm-executor/developer→ZCode GLM-5.4；operator/planner/researcher/designer/product-manager/evaluator/codex-code-mapper→ZCode GLM-5.3-Flash；hydrogen-executor→Hydrogen；dsh-advisor→wkbd DSH。模型另有指定或发生切换时按实际模型写。
可见回复的最后一行使用以下格式：
模型：主用 ${mainLabel}｜子代理：<本轮实际调用的子代理模型，去重后用顿号连接；没调用写“无”；无法核实写“未核实”>｜本轮5h消耗：GPT <用量> · Gemini <用量>
本轮5h消耗指本轮对话占各自 5 小时限额的比例。只有数据源提供可归于本轮的比例才写百分比。确认未调用该类模型时写“未调用”；调用过但无可归因的比例，或是否调用无法核实时，写“未测得”。Neon 和 Hydrogen 属于 Gemini。账号整窗用量、账号快照之差以及 token 数均不能直接当作本轮比例。不计标题生成、记忆检索等后台模型。
落款放在通知标签之前。用户要求纯 JSON、纯代码等严格格式或明确要求不加落款时省略。落款只出现在聊天回复中。
${END}`;
}

function materializeParts(input, output) {
  if (Array.isArray(output.parts)) return output.parts;
  if (!Array.isArray(input.parts)) {
    const content = typeof output.content === 'string' ? output.content : input.content;
    return typeof content === 'string' ? [{ type: 'text', text: content }] : [];
  }
  if (typeof output.content === 'string' && output.content) {
    return input.parts.map(part => part?.type === 'text' ? { ...part, text: output.content } : part);
  }
  return input.parts;
}

function stripOwnBlock(parts) {
  const cleaned = [];
  for (const part of parts) {
    if (part?.type !== 'text' || typeof part.text !== 'string' || !part.text.includes(START)) {
      cleaned.push(part);
      continue;
    }
    let text = part.text;
    for (;;) {
      const start = text.indexOf(START);
      if (start < 0) break;
      const end = text.indexOf(END, start);
      text = text.slice(0, start) + (end < 0 ? '' : text.slice(end + END.length));
    }
    text = text.trimEnd();
    if (text.trim()) cleaned.push({ ...part, text });
  }
  return cleaned;
}

export function activate(context) {
  const registration = context.events.on('chat.message.willSend', (input, output) => {
    if (!input || !output || output.cancel) return;
    const parts = stripOwnBlock(materializeParts(input, output));
    const hasContent = parts.some(part => part && (part.type !== 'text' || part.text?.trim()));
    if (!hasContent) return;

    const block = buildBlock(modelLabel(input.providerId, input.model));
    output.parts = [...parts, { type: 'text', text: `\n\n${block}` }];
  });
  return { dispose: () => registration.dispose() };
}
