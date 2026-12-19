from __future__ import annotations

import json
import os
import faulthandler
import argparse
from pathlib import Path

from tradingagents.default_config import DEFAULT_CONFIG
from tradingagents.graph.trading_graph import TradingAgentsGraph


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--ticker", default="NVDA")
    parser.add_argument("--date", default="2024-05-10")
    parser.add_argument(
        "--analysts",
        default="market",
        help="Comma-separated analyst keys, or 'all'.",
    )
    parser.add_argument("--output-language", default="Chinese")
    args = parser.parse_args()

    faulthandler.enable()
    faulthandler.dump_traceback_later(240, repeat=True)

    repo_root = Path(__file__).resolve().parents[1]
    artifacts_dir = repo_root / "run_artifacts"
    artifacts_dir.mkdir(exist_ok=True)
    print("stage=prepare artifacts", flush=True)

    if not os.environ.get("DEEPSEEK_API_KEY") and os.environ.get("OPENAI_API_KEY"):
        os.environ["DEEPSEEK_API_KEY"] = os.environ["OPENAI_API_KEY"]

    config = DEFAULT_CONFIG.copy()
    config.update(
        {
            "llm_provider": "deepseek",
            "deep_think_llm": "deepseek-chat",
            "quick_think_llm": "deepseek-chat",
            "results_dir": str(artifacts_dir / "logs"),
            "data_cache_dir": str(artifacts_dir / "cache"),
            "memory_log_path": str(artifacts_dir / "memory" / "trading_memory.md"),
            "output_language": args.output_language,
            "max_debate_rounds": 1,
            "max_risk_discuss_rounds": 1,
            "analyst_concurrency_limit": 1,
            "temperature": 0.0,
            "timeout": 60,
            "max_retries": 1,
        }
    )

    selected_analysts = (
        ["market", "social", "news", "fundamentals"]
        if args.analysts.lower() == "all"
        else [part.strip() for part in args.analysts.split(",") if part.strip()]
    )

    print(f"stage=init_graph analysts={','.join(selected_analysts)}", flush=True)
    graph = TradingAgentsGraph(
        selected_analysts=selected_analysts,
        debug=False,
        config=config,
    )
    print(f"stage=propagate_start ticker={args.ticker} date={args.date}", flush=True)
    final_state, decision = graph.propagate(args.ticker, args.date)
    print("stage=propagate_done", flush=True)

    summary = {
        "ticker": final_state["company_of_interest"],
        "trade_date": final_state["trade_date"],
        "selected_analysts": selected_analysts,
        "decision": decision,
        "final_trade_decision": final_state["final_trade_decision"],
        "state_log": str(
            artifacts_dir
            / "logs"
            / args.ticker
            / "TradingAgentsStrategy_logs"
            / f"full_states_log_{args.date}.json"
        ),
    }
    summary_path = artifacts_dir / "graph_smoke_summary.json"
    summary_path.write_text(
        json.dumps(summary, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    print(json.dumps(summary, ensure_ascii=False, indent=2))
    faulthandler.cancel_dump_traceback_later()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
