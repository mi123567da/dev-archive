/**
 * dsh-session-title-every-n
 *
 * 每过 N 轮用户对话，回看最近这几轮在干什么，判断会话标题还准不准；
 * 不准就让模型给一个精简标题（默认不超过 15 个字）并直接改名。
 *
 * 只处理主会话（跳过子代理会话）。改名走 ctx.sessionTitle.rename，
 * 事件来源记为 user —— 这样 DSH 内置的「首条消息生成标题」不会再把标题改回去。
 *
 * 两个坑：
 * 1. @deepseek-ai/* 依赖在 apply() 里动态 import：少一个包没解析到也只是本插件
 *    失效，不会拖垮整个 DSH 启动。注意插件必须装在 profile 自己的 node_modules
 *    里（file: 依赖），用 link: 链到 profile 外面时会解析不到这些包。
 * 2. session/event 是在 append 的临界区里回调的，此刻 session.append 会抛
 *    "session append cannot reenter",所以改名必须推迟到微任务里做。
 *
 * @module dsh-session-title-every-n
 */

export const name = "session-title-every-n";
export const inject = ["sessions", "sessionTitle", "llm"];

/** 每条消息送进模型前截断的字符数，避免把整段长回答塞进去。 */
const PER_MESSAGE_CHARS = 1200;

const DEFAULTS = {
  enabled: true,
  everyTurns: 3,
  targetCjkCharacters: 15,
  targetWords: 8,
  maxInputBytes: 120000,
  maxOutputTokens: 160,
  timeoutMs: 60000
};

function positive(value, fallback, floor = 1) {
  return Number.isFinite(value) ? Math.max(floor, Math.trunc(value)) : fallback;
}

function resolveSettings(config) {
  const raw = config !== null && typeof config === "object" ? config : {};
  return {
    enabled: raw.enabled !== false,
    everyTurns: positive(raw.everyTurns, DEFAULTS.everyTurns),
    targetCjkCharacters: positive(raw.targetCjkCharacters, DEFAULTS.targetCjkCharacters),
    targetWords: positive(raw.targetWords, DEFAULTS.targetWords),
    maxInputBytes: positive(raw.maxInputBytes, DEFAULTS.maxInputBytes, 1000),
    maxOutputTokens: positive(raw.maxOutputTokens, DEFAULTS.maxOutputTokens, 16),
    timeoutMs: positive(raw.timeoutMs, DEFAULTS.timeoutMs, 1000)
  };
}

function clip(text, limit) {
  const flat = text.replace(/\s+/gu, " ").trim();
  return flat.length <= limit ? flat : `${flat.slice(0, limit)}…`;
}

function visibleTitle(text) {
  // 只留可见字符：换行/制表符全部压平，纯空白视为没有标题。
  return text.replace(/\s+/gu, " ").trim();
}

function userText(event) {
  if (event.type !== "user/message") return void 0;
  if (event.data?.source?.kind !== "user") return void 0;
  const blocks = event.data.content;
  if (!Array.isArray(blocks)) return void 0;
  const text = blocks
    .filter((block) => block?.type === "text" && typeof block.text === "string")
    .map((block) => block.text)
    .join("\n");
  return visibleTitle(text).length === 0 ? void 0 : text;
}

function assistantText(event) {
  if (event.type !== "assistant/message") return void 0;
  const blocks = event.data?.message?.content;
  if (!Array.isArray(blocks)) return void 0;
  const text = blocks
    .filter((block) => block?.type === "text" && typeof block.text === "string")
    .map((block) => block.text)
    .join("\n");
  return visibleTitle(text).length === 0 ? void 0 : text;
}

/** 会话里用户真正发出的人消息（不含工具结果、子代理转述等）。 */
function userMessages(events) {
  const list = [];
  for (const event of events) {
    if (userText(event) !== void 0) list.push(event);
  }
  return list;
}

/** 最近这几轮的问答摘要，最后一条一定是用户消息。 */
function recentTranscript(events, everyTurns) {
  const kept = [];
  for (const event of events) {
    const user = userText(event);
    if (user !== void 0) {
      kept.push({ role: "user", seq: event.seq, text: clip(user, PER_MESSAGE_CHARS) });
      continue;
    }
    const assistant = assistantText(event);
    if (assistant !== void 0) {
      kept.push({ role: "assistant", seq: event.seq, text: clip(assistant, PER_MESSAGE_CHARS) });
    }
  }
  const limit = Math.max(everyTurns * 2 + 2, 6);
  return kept.slice(-limit);
}

/** 取模型输出的第一行，去掉包裹的井号/星号/引号，再压到目标字数以内。 */
function titleFromOutput(text, maxChars) {
  const line = String(text)
    .split(/\r?\n/u)
    .map((item) => item.trim())
    .find((item) => item.length > 0);
  if (line === void 0) return void 0;
  const stripped = visibleTitle(
    line
      .replace(/^#{1,6}\s*/u, "")
      .replace(/^\*{1,3}(?<inner>\S(?:.*\S)?)\*{1,3}$/u, "$<inner>")
      .replace(/^["'“”‘’《》「」]+|["'“”‘’《》「」]+$/gu, "")
  );
  if (stripped.length === 0) return void 0;
  const chars = Array.from(stripped);
  return chars.length <= maxChars ? stripped : chars.slice(0, maxChars).join("");
}

function systemPrompt(settings) {
  return [
    "You maintain the title of an AI coding-assistant session.",
    "You receive the current title and the most recent exchanges in JSON.",
    "Decide whether the current title still names what the session is actually about now.",
    "Return only the title on one line, in plain text, with no quotes, prefix, explanation, Markdown, or control codes. No code.",
    "Use the language of the conversation.",
    `Keep it short: at most about ${settings.targetCjkCharacters} characters for CJK text, or about ${settings.targetWords} words otherwise. Shorter is better.`,
    "Name the concrete topic or task, not a generic phrase such as Task or Question.",
    "If the current title is still accurate, return it exactly unchanged instead of rewording it."
  ].join("\n");
}

function selectReasoningEffort(model) {
  return model?.reasoning?.efforts?.[0]?.id;
}

/**
 * 注册「每 N 轮自动改名」。
 * @param ctx - 暴露 sessions / sessionTitle / llm 服务的上下文。
 * @param config - 轮数、字数、输入输出与超时限制，缺省走 DEFAULTS。
 */
export async function apply(ctx, config) {
  const logger = ctx.logger ?? console;
  const settings = resolveSettings(config);
  if (!settings.enabled) {
    logger.info("session-title-every-n: disabled by config");
    return;
  }

  let executeSessionTitleLlm;
  try {
    ({ executeSessionTitleLlm } = await import("@deepseek-ai/dsh-session-title-llm"));
  } catch (error) {
    logger.warn(`session-title-every-n: 依赖解析失败，本插件不生效: ${String(error)}`);
    return;
  }

  const execution = {
    maxInputBytes: settings.maxInputBytes,
    maxOutputTokens: settings.maxOutputTokens,
    timeoutMs: settings.timeoutMs
  };
  const lifetime = new AbortController();
  const running = new Set();
  const lastRunSeq = new WeakMap();

  try {
    ctx.effect(() => () => {
      lifetime.abort(new Error("session-title-every-n disposed"));
    }, "session-title-every-n lifetime");
  } catch (error) {
    logger.warn(`session-title-every-n: 生命周期注册失败: ${String(error)}`);
  }

  async function rename(session, throughSeq) {
    if (running.has(session)) return;
    running.add(session);
    try {
      const route = session.requestHeader()?.config;
      if (typeof route?.provider !== "string" || typeof route?.model !== "string") return;
      const transcript = recentTranscript(session.snapshotEvents(), settings.everyTurns);
      if (transcript.length < 2) return;
      const current = ctx.sessionTitle.get(session);
      const response = await executeSessionTitleLlm(
        ctx,
        execution,
        { session, signal: lifetime.signal, route: { provider: route.provider, model: route.model } },
        name,
        {
          system: systemPrompt(settings),
          input: `Update the session title from this JSON object:\n${JSON.stringify({
            currentTitle: current?.title ?? null,
            recent: transcript.map(({ role, text }) => ({ role, text }))
          })}`,
          messageSeqs: transcript.filter((item) => item.role === "user").map((item) => item.seq),
          selectReasoningEffort
        }
      );
      if (response.finish.kind !== "stop") return;
      if (response.blocks.some((block) => block.type === "tool-call")) return;
      const text = response.blocks
        .filter((block) => block.type === "text")
        .map((block) => block.text)
        .join(" ");
      const title = titleFromOutput(text, settings.targetCjkCharacters);
      if (title === void 0) return;
      if (current?.title === title) return;
      if (ctx.sessions.get(session.id) !== session) return;
      lastRunSeq.set(session, throughSeq);
      ctx.sessionTitle.rename(session, title);
      logger.info(`session "${session.id}": 标题更新为「${title}」`);
    } catch (error) {
      if (!lifetime.signal.aborted) {
        logger.warn(`session "${session.id}": 每 ${settings.everyTurns} 轮改名失败: ${String(error)}`);
      }
    } finally {
      running.delete(session);
    }
  }

  try {
    ctx.on("session/event", (session, event) => {
      if (event?.type !== "turn/end") return;
      if (session.header?.parentSession !== void 0) return;
      if (running.has(session)) return;
      const users = userMessages(session.snapshotEvents());
      if (users.length === 0 || users.length % settings.everyTurns !== 0) return;
      const lastUser = users[users.length - 1];
      if (lastRunSeq.get(session) === lastUser.seq) return;
      // 这里还在 append 的临界区里，直接 rename 会撞 reenter 保护。
      queueMicrotask(() => {
        rename(session, lastUser.seq).catch((error) => {
          if (!lifetime.signal.aborted) logger.warn(`session-title-every-n: 改名调度失败: ${String(error)}`);
        });
      });
    });
    logger.info(
      `session-title-every-n: 每 ${settings.everyTurns} 轮回看一次会话主题，标题上限 ${settings.targetCjkCharacters} 字`
    );
  } catch (error) {
    logger.warn(`session-title-every-n: 事件监听注册失败: ${String(error)}`);
  }
}
