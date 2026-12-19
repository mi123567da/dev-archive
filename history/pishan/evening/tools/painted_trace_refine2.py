from pathlib import Path
p=Path(r'tools/painted_trace_build.py');s=p.read_text(encoding='utf-8')
s=s.replace("(890,513,'central_lower_main','walk','先沿庭前走过上层鸟居岩底'),(890,487,'central_main_first_steps','jump','在岩底东侧双跳上第一段可见石阶')", "(890,487,'central_main_first_steps','walk','沿庭院前沿直接走上第一段可见石阶')")
s=s.replace("(890,513,'central_lower_main','walk','沿庭前到第一段石阶'),(890,487,'central_main_first_steps','jump','双跳上真实石阶')", "(890,487,'central_main_first_steps','walk','沿主庭直接走上第一段石阶')")
s=s.replace("'1314,714 1301,738 1288,760 1277,735 1261,712 1250,717'", "'1314,712 1301,724 1287,730 1275,709 1261,707 1250,717'")
# The west foreground shrine cliff is narrower beneath its crown in the source;
# the decorative tips behind the lower shelf cannot occlude the staircase route.
s=s.replace("'682,472 670,480 661,511 648,512 639,483 625,475 618,497 605,489 599,462'", "'683,463 680,480 678,500 662,506 649,502 639,478 625,471 618,482 605,477 599,462'")
# Precise approach to rising east underworld stair: do not walk under upper shelf lip.
s=s.replace("(1622,714,'under_east_top_landing','walk','沿东石阶')", "(1578,747,'under_east_middle_steps','walk','沿东石阶到上台前沿'),(1606,714,'under_east_top_landing','jump','在台沿前跳上上台前沿'),(1622,714,'under_east_top_landing','walk','沿东上台')")
p.write_text(s,encoding='utf-8')
