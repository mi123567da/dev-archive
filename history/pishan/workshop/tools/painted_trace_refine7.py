from pathlib import Path
p=Path(r'tools/painted_trace_build.py');s=p.read_text(encoding='utf-8');s=s.replace("'1281,500 1295,487 1307,477 1319,469 1330,460 1343,450 1356,442'", "'1288,501 1300,491 1309,480 1320,470 1330,469 1335,460 1344,451 1359,449 1370,438 1386,432'");p.write_text(s,encoding='utf-8')
