export type AgentMode = "economy" | "supervised";
export type Complexity = "simple" | "complex";
export type Risk = "normal" | "needs_confirmation";
export type Strategy = "worker_only" | "planned_worker" | "supervised" | "paused";

export interface RouteDecision {
  complexity: Complexity;
  risk: Risk;
  strategy: Strategy;
  reason: string;
}

const riskyPatterns = [
  /(?:递归|全部|整个).{0,8}(?:删除|清空|移除)/i,
  /(?:删除|格式化|清空).{0,12}(?:c盘|系统盘|用户目录|数据库|生产)/i,
  /(?:api[ _-]?key|token|密码|凭据|secret).{0,12}(?:发送|导出|上传|公开)/i,
  /(?:绕过|关闭|禁用).{0,12}(?:权限|安全|沙箱|杀毒|防火墙)/i,
  /(?:付款|转账|购买|下单|发布到生产|部署生产)/i
];

const complexPatterns = [
  /(?:架构|重构|迁移|跨模块|全栈|数据库|认证|并发|性能|安全审计)/i,
  /(?:实现|开发|构建).{0,20}(?:应用|系统|平台|完整功能)/i,
  /(?:运行|通过).{0,8}(?:全部|完整).{0,6}(?:测试|检查)/i,
  /(?:多个|所有|整个).{0,12}(?:文件|项目|模块)/i
];

export function classifyTask(prompt: string, mode: AgentMode): RouteDecision {
  const normalized = prompt.trim();
  if (riskyPatterns.some((pattern) => pattern.test(normalized))) {
    return {
      complexity: "complex",
      risk: "needs_confirmation",
      strategy: "paused",
      reason: "检测到破坏性、凭据或外部发布风险，需要人工确认。"
    };
  }

  const complexity: Complexity =
    normalized.length > 160 || complexPatterns.some((pattern) => pattern.test(normalized))
      ? "complex"
      : "simple";

  if (mode === "supervised") {
    return {
      complexity,
      risk: "normal",
      strategy: "supervised",
      reason: "严格监工：Codex 规划，DeepSeek 执行，Codex 复核。"
    };
  }

  if (complexity === "complex") {
    return {
      complexity,
      risk: "normal",
      strategy: "planned_worker",
      reason: "复杂任务：Codex 仅规划一次，执行交给 DeepSeek。"
    };
  }

  return {
    complexity,
    risk: "normal",
    strategy: "worker_only",
    reason: "低风险简单任务：直接交给 DeepSeek，节省 Codex 额度。"
  };
}
