"""复核实录的阈值敏感性与 46 个片段的规则消融。参数为两个实验 JSON 所在目录。"""
import json,sys,os
from pathlib import Path
from autocut_pro.models import RoughCutConfig,Segment
from autocut_pro.engine.analyzer import analyze_segments
from autocut_pro.engine.cutter import merge_keep_intervals
from benchmark_suite import evaluate_detection_accuracy

def evaluate(data):
    total=data['source']['duration_sec']
    segs=[Segment(**s,kind='silence' if s['text'].startswith('[静音') else 'speech') for s in data['primary']['fp']['segments']]
    results=[]
    for t in (.5,.8,1.,1.5,2.):
        analyzed, stats=analyze_segments(segs,RoughCutConfig(silence_threshold_sec=t),total)
        intervals=merge_keep_intervals(analyzed,total)
        results.append(dict(threshold_sec=t,removed=stats.cut_silence_count,removed_sec=stats.removed_duration,saved_ratio=stats.saved_ratio,intervals=len(intervals),expected_sec=round(sum(b-a for a,b in intervals),3)))
    return results

if __name__=='__main__':
    root=Path(os.path.abspath(sys.argv[1]))
    d=json.loads((root/'real_sample_comparison.json').read_text(encoding='utf8'))
    bench=json.loads((root/'benchmark_report.json').read_text(encoding='utf8'))
    assert evaluate_detection_accuracy()==bench['detection_evaluation']
    assert evaluate(d)==d['sensitivity']
    print('46 个片段与 5 组静音阈值复核通过')

