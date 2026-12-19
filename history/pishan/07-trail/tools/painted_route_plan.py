"""Hand-planned actual-input routes on the original painted floor surfaces.
Geometry is owned by painted_trace_build.py. This module never writes collision data.
"""
from copy import deepcopy

_BASE_MAIN = [{'id': 'central_to_summit',
  'region': 'mountain',
  'waypoints': [{'pos': [781.0, 524.0],
                 'surface_id': 'central_lower_main',
                 'action': 'setup',
                 'cue': '中央瀑布前庭起点'},
                {'pos': [934.0, 514.0],
                 'surface_id': 'central_lower_main',
                 'action': 'walk',
                 'cue': '沿平庭走到短阶右端之外'},
                {'pos': [926.0, 504.0],
                 'surface_id': 'central_main_first_steps',
                 'action': 'jump',
                 'cue': '从短阶右端起跳后向左上行'},
                {'pos': [912.0, 492.0],
                 'surface_id': 'central_main_first_steps',
                 'action': 'walk',
                 'cue': '向左上沿真实短阶折返'},
                {'pos': [931.0, 485.0],
                 'surface_id': 'central_main_landing',
                 'action': 'walk',
                 'cue': '小庭前沿转向右'},
                {'pos': [990.0, 441.0],
                 'surface_id': 'central_stair_half_landing',
                 'action': 'walk',
                 'cue': '沿画中向右上的长阶'},
                {'pos': [1037.0, 416.0],
                 'surface_id': 'central_stair_court',
                 'action': 'walk',
                 'cue': '半山平台再接短上阶'},
                {'pos': [932.0, 358.0],
                 'surface_id': 'central_mid_court',
                 'action': 'walk',
                 'cue': '逆向沿石阶到中庭'},
                {'pos': [1010.0, 323.0],
                 'surface_id': 'central_mother_court',
                 'action': 'walk',
                 'cue': '中庭最后石阶'},
                {'pos': [976.0, 288.0],
                 'surface_id': 'central_waterfall_down_steps',
                 'action': 'jump',
                 'cue': '从中庭双跳到画中石阶前沿'},
                {'pos': [947.0, 260.0],
                 'surface_id': 'central_waterfall_down_steps',
                 'action': 'walk',
                 'cue': '上行到瀑布台'},
                {'pos': [920.0, 240.0],
                 'surface_id': 'central_waterfall_top',
                 'action': 'walk',
                 'cue': '沿瀑布台前沿转入长石阶'},
                {'pos': [908.0, 225.0],
                 'surface_id': 'central_climb_steps',
                 'action': 'walk',
                 'cue': '沿瀑布右侧可见长石阶'},
                {'pos': [970.0, 167.0],
                 'surface_id': 'central_summit_lower',
                 'action': 'walk',
                 'cue': '沿长石阶上行'},
                {'pos': [953.0, 137.0],
                 'surface_id': 'central_summit_middle_steps',
                 'action': 'walk',
                 'cue': '逆向上行绕过小山门'},
                {'pos': [986.0, 104.0],
                 'surface_id': 'central_summit_upper',
                 'action': 'walk',
                 'cue': '沿顶端石阶到月下庙'},
                {'pos': [1000.0, 103.0],
                 'surface_id': 'central_summit_upper',
                 'action': 'interact',
                 'cue': '顶峰'}]},
 {'id': 'central_to_east',
  'region': 'mountain',
  'waypoints': [{'pos': [781.0, 524.0], 'surface_id': 'central_lower_main', 'action': 'setup', 'cue': '中央主庭'},
                {'pos': [934.0, 514.0],
                 'surface_id': 'central_lower_main',
                 'action': 'walk',
                 'cue': '到短阶右端之外'},
                {'pos': [926.0, 504.0],
                 'surface_id': 'central_main_first_steps',
                 'action': 'jump',
                 'cue': '从短阶右端向左上行'},
                {'pos': [912.0, 492.0],
                 'surface_id': 'central_main_first_steps',
                 'action': 'walk',
                 'cue': '向左上短阶折返'},
                {'pos': [931.0, 485.0],
                 'surface_id': 'central_main_landing',
                 'action': 'walk',
                 'cue': '小庭向右'},
                {'pos': [990.0, 441.0],
                 'surface_id': 'central_stair_half_landing',
                 'action': 'walk',
                 'cue': '向右长阶'},
                {'pos': [1037.0, 416.0],
                 'surface_id': 'central_stair_court',
                 'action': 'walk',
                 'cue': '半山短阶'},
                {'pos': [1057.0, 416.0],
                 'surface_id': 'central_stair_court',
                 'action': 'walk',
                 'cue': '庭院东沿'},
                {'pos': [1100.0, 443.0],
                 'surface_id': 'central_east_lower',
                 'action': 'jump',
                 'cue': '跳过画中崖间缺口到东侧下庭'},
                {'pos': [1170.0, 468.0], 'surface_id': 'east_foot_bridge', 'action': 'walk', 'cue': '沿吊桥'},
                {'pos': [1237.0, 501.0], 'surface_id': 'east_foot_west', 'action': 'walk', 'cue': '桥头落到下台'},
                {'pos': [1332.0, 460.0], 'surface_id': 'east_foot_steps', 'action': 'walk', 'cue': '沿石阶'},
                {'pos': [1350.0, 447.0], 'surface_id': 'east_foot_steps', 'action': 'walk', 'cue': '沿阶梯到门庭前'},
                {'pos': [1350.0, 432.0],
                 'surface_id': 'east_mid_gate',
                 'action': 'jump',
                 'cue': '跳上15像素高的门庭前沿'},
                {'pos': [1386.0, 432.0], 'surface_id': 'east_mid_gate', 'action': 'walk', 'cue': '石阶门庭'},
                {'pos': [1280.0, 390.0], 'surface_id': 'east_mid_torii', 'action': 'walk', 'cue': '沿反向石阶'},
                {'pos': [1208.0, 385.0], 'surface_id': 'east_mid_west_bridge', 'action': 'walk', 'cue': '跨桥'},
                {'pos': [1164.0, 273.0],
                 'surface_id': 'east_upper_west',
                 'action': 'wall_jump',
                 'cue': '攀真实西面岩壁到上台'},
                {'pos': [1388.0, 308.0],
                 'surface_id': 'east_middle_torii',
                 'action': 'walk',
                 'cue': '沿长吊桥到中层山门'},
                {'pos': [1462.0, 357.0],
                 'surface_id': 'east_mid_landing',
                 'action': 'walk',
                 'cue': '沿画中下降石阶'},
                {'pos': [1550.0, 259.0],
                 'surface_id': 'east_upper_landing',
                 'action': 'wall_jump',
                 'cue': '沿石崖跳攀'},
                {'pos': [1592.0, 201.0],
                 'surface_id': 'east_summit_steps',
                 'action': 'walk',
                 'cue': '沿东峰长石阶'},
                {'pos': [1588.0, 191.0],
                 'surface_id': 'east_summit',
                 'action': 'interact',
                 'cue': '东峰庙前取得弓'}]},
 {'id': 'central_to_west',
  'region': 'mountain',
  'waypoints': [{'pos': [781.0, 524.0],
                 'surface_id': 'central_lower_main',
                 'action': 'setup',
                 'cue': '中央底部主庭'},
                {'pos': [690.0, 512.0],
                 'surface_id': 'central_lower_west',
                 'action': 'walk',
                 'cue': '沿庭院前沿西行'},
                {'pos': [632.0, 443.0],
                 'surface_id': 'central_west_shrine',
                 'action': 'wall_jump',
                 'cue': '沿中央西崖续跳'},
                {'pos': [575.0, 483.0],
                 'surface_id': 'west_foot_bridge',
                 'action': 'walk',
                 'cue': '从神龛左侧真边沿落到下方吊桥'},
                {'pos': [451.0, 480.0],
                 'surface_id': 'west_foot_platform',
                 'action': 'walk',
                 'cue': '沿吊桥回西庭'},
                {'pos': [402.0, 480.0],
                 'surface_id': 'west_foot_platform',
                 'action': 'walk',
                 'cue': '到西庭短阶右端'},
                {'pos': [394.0, 465.0],
                 'surface_id': 'west_lower_steps',
                 'action': 'jump',
                 'cue': '在阶端短跳上真阶面'},
                {'pos': [370.0, 454.0], 'surface_id': 'west_lower_steps', 'action': 'walk', 'cue': '沿西庭上阶'},
                {'pos': [344.0, 443.0], 'surface_id': 'west_lower_shelf', 'action': 'walk', 'cue': '沿石階上行'},
                {'pos': [279.0, 451.0], 'surface_id': 'west_low_span', 'action': 'walk', 'cue': '沿吊桥'},
                {'pos': [196.0, 420.0], 'surface_id': 'west_forge_stair', 'action': 'walk', 'cue': '沿西侧石阶'},
                {'pos': [116.0, 359.0], 'surface_id': 'west_forge', 'action': 'interact', 'cue': '西庙炉庭取得斧'}]},
 {'id': 'underworld_return',
  'region': 'underworld',
  'waypoints': [{'pos': [1381.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'setup',
                 'cue': '幽冥B门庭'},
                {'pos': [1310.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'walk',
                 'cue': '到B庭西边沿'},
                {'pos': [1265.0, 728.0],
                 'surface_id': 'under_main_court',
                 'action': 'jump',
                 'cue': '双跳跨画中紫色真裂口，不能假造连接阶梯'},
                {'pos': [1153.0, 728.0],
                 'surface_id': 'under_main_court',
                 'action': 'walk',
                 'cue': '沿西行石阶穿中央门庭'},
                {'pos': [1080.0, 810.0], 'surface_id': 'under_main_steps', 'action': 'walk', 'cue': '沿西下石階'},
                {'pos': [955.0, 837.0],
                 'surface_id': 'under_center_bottom',
                 'action': 'walk',
                 'cue': '底部神龛庭'},
                {'pos': [1007.0, 775.0],
                 'surface_id': 'under_center_low_gate',
                 'action': 'wall_jump',
                 'cue': '贴神龛右侧真实崖壁续跳'},
                {'pos': [840.0, 789.0],
                 'surface_id': 'under_center_lower',
                 'action': 'jump',
                 'cue': '经吊桥跃向中央下庭'},
                {'pos': [716.0, 728.0], 'surface_id': 'under_center_mid', 'action': 'walk', 'cue': '沿中央石阶'},
                {'pos': [779.0, 659.0], 'surface_id': 'under_center_high', 'action': 'walk', 'cue': '沿中央高阶'},
                {'pos': [639.0, 695.0],
                 'surface_id': 'under_center_high_west',
                 'action': 'walk',
                 'cue': '沿台阶下行'},
                {'pos': [512.0, 753.0], 'surface_id': 'under_west_island', 'action': 'walk', 'cue': '沿西吊桥'},
                {'pos': [443.0, 797.0],
                 'surface_id': 'under_west_low_bridge_end',
                 'action': 'jump',
                 'cue': '落到西下桥头'},
                {'pos': [356.0, 761.0],
                 'surface_id': 'under_west_lower_east',
                 'action': 'walk',
                 'cue': '西低桥与门庭'},
                {'pos': [235.0, 746.0],
                 'surface_id': 'under_west_lower_main',
                 'action': 'walk',
                 'cue': '沿石阶上行'},
                {'pos': [249.0, 708.0],
                 'surface_id': 'under_west_mid',
                 'action': 'wall_jump',
                 'cue': '贴主庭石崖短停续跳'},
                {'pos': [179.0, 659.0], 'surface_id': 'under_west_landing', 'action': 'walk', 'cue': '沿西侧石阶'},
                {'pos': [289.0, 628.0], 'surface_id': 'under_west_top', 'action': 'walk', 'cue': '沿上层吊桥到残魂'},
                {'pos': [179.0, 659.0],
                 'surface_id': 'under_west_landing',
                 'action': 'walk',
                 'cue': '原路返回吊桥'},
                {'pos': [249.0, 708.0], 'surface_id': 'under_west_mid', 'action': 'walk', 'cue': '石阶回主庭'},
                {'pos': [235.0, 746.0], 'surface_id': 'under_west_lower_main', 'action': 'walk', 'cue': '下行'},
                {'pos': [356.0, 761.0],
                 'surface_id': 'under_west_lower_east',
                 'action': 'walk',
                 'cue': '返西低桥'},
                {'pos': [443.0, 797.0],
                 'surface_id': 'under_west_low_bridge_end',
                 'action': 'walk',
                 'cue': '返桥头'},
                {'pos': [512.0, 753.0], 'surface_id': 'under_west_island', 'action': 'jump', 'cue': '跨缺口双跳'},
                {'pos': [639.0, 695.0],
                 'surface_id': 'under_center_high_west',
                 'action': 'walk',
                 'cue': '返中央高桥'},
                {'pos': [779.0, 659.0],
                 'surface_id': 'under_center_high',
                 'action': 'walk',
                 'cue': '阶梯回中央高台'},
                {'pos': [716.0, 728.0], 'surface_id': 'under_center_mid', 'action': 'walk', 'cue': '下行中央石階'},
                {'pos': [840.0, 789.0], 'surface_id': 'under_center_lower', 'action': 'walk', 'cue': '返中央下庭'},
                {'pos': [1007.0, 775.0],
                 'surface_id': 'under_center_low_gate',
                 'action': 'jump',
                 'cue': '沿低吊桥'},
                {'pos': [955.0, 837.0], 'surface_id': 'under_center_bottom', 'action': 'walk', 'cue': '下行庭院'},
                {'pos': [1080.0, 810.0], 'surface_id': 'under_main_steps', 'action': 'walk', 'cue': '东行上台阶'},
                {'pos': [1153.0, 728.0],
                 'surface_id': 'under_main_court',
                 'action': 'walk',
                 'cue': '回中央幽冥门庭'},
                {'pos': [1265.0, 728.0], 'surface_id': 'under_main_court', 'action': 'walk', 'cue': '主庭东沿'},
                {'pos': [1320.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'jump',
                 'cue': '跨真实紫色裂口回B庭'},
                {'pos': [1381.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'portal',
                 'cue': '回B门'}]}]

_BASE_BRANCH = [{'id': 'west_upper_loop',
  'region': 'mountain',
  'waypoints': [{'pos': [116.0, 359.0], 'surface_id': 'west_forge', 'action': 'setup', 'cue': '西庙'},
                {'pos': [244.0, 346.0],
                 'surface_id': 'west_mid_torii',
                 'action': 'wall_jump',
                 'cue': '攀画中岩面到山门'},
                {'pos': [387.0, 335.0],
                 'surface_id': 'west_waterfall_shelf',
                 'action': 'walk',
                 'cue': '吊桥上行'},
                {'pos': [476.0, 326.0], 'surface_id': 'west_middle_tree', 'action': 'jump', 'cue': '跃跨石台间隙'},
                {'pos': [508.0, 242.0],
                 'surface_id': 'west_upper_torii',
                 'action': 'wall_jump',
                 'cue': '沿岩侧壁续跳到高台'},
                {'pos': [363.0, 295.0], 'surface_id': 'west_middle_torii', 'action': 'walk', 'cue': '经西吊桥回环'},
                {'pos': [273.0, 250.0],
                 'surface_id': 'west_middle_spur',
                 'action': 'wall_jump',
                 'cue': '攀西侧画中崖面'},
                {'pos': [207.0, 221.0],
                 'surface_id': 'west_upper_landing',
                 'action': 'jump',
                 'cue': '双跳往西阶梯'},
                {'pos': [101.0, 147.0], 'surface_id': 'west_summit', 'action': 'walk', 'cue': '西峰长阶梯'}]},
 {'id': 'under_east_loop',
  'region': 'underworld',
  'waypoints': [{'pos': [1381.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'setup',
                 'cue': '幽冥B庭'},
                {'pos': [1412.0, 759.0],
                 'surface_id': 'under_portal_court',
                 'action': 'walk',
                 'cue': '走到悬桥前起跳处'},
                {'pos': [1427.0, 747.0],
                 'surface_id': 'under_east_bridge',
                 'action': 'jump',
                 'cue': '在桥前起跳到桥面'},
                {'pos': [1483.0, 741.0],
                 'surface_id': 'under_east_bridge',
                 'action': 'walk',
                 'cue': '沿吊桥到东端'},
                {'pos': [1530.0, 758.0], 'surface_id': 'under_east_mid', 'action': 'walk', 'cue': '经悬桥到东侧'},
                {'pos': [1578.0, 747.0],
                 'surface_id': 'under_east_middle_steps',
                 'action': 'walk',
                 'cue': '沿东石阶到上台前沿'},
                {'pos': [1606.0, 731.0],
                 'surface_id': 'under_east_top_landing',
                 'action': 'walk',
                 'cue': '沿画中上台前沿'},
                {'pos': [1622.0, 726.0],
                 'surface_id': 'under_east_top_landing',
                 'action': 'walk',
                 'cue': '沿东上台'},
                {'pos': [1560.0, 671.0],
                 'surface_id': 'under_east_high',
                 'action': 'walk',
                 'cue': '沿高阶到魂灯高台'},
                {'pos': [1622.0, 726.0],
                 'surface_id': 'under_east_top_landing',
                 'action': 'walk',
                 'cue': '高阶返回'},
                {'pos': [1530.0, 758.0], 'surface_id': 'under_east_mid', 'action': 'walk', 'cue': '回东下庭'},
                {'pos': [1460.0, 831.0],
                 'surface_id': 'under_east_bottom',
                 'action': 'walk',
                 'cue': '下行到最东底庭'},
                {'pos': [1360.0, 834.0],
                 'surface_id': 'under_east_bottom_spur',
                 'action': 'jump',
                 'cue': '双跳跨真实底部裂口'},
                {'pos': [1381.0, 760.0],
                 'surface_id': 'under_portal_court',
                 'action': 'wall_jump',
                 'cue': '沿B庭真实崖壁续爬回门'}]}]

def _surface_y(solids, solid_id, x, fallback):
    solid = next(s for s in solids if s['id'] == solid_id)
    surface = solid.get('surface', [])
    for a,b in zip(surface,surface[1:]):
        if min(a[0],b[0])-0.001 <= x <= max(a[0],b[0])+0.001:
            return a[1] if a[0] == b[0] else a[1]+(b[1]-a[1])*(x-a[0])/(b[0]-a[0])
    raise ValueError(f"Route foot x={x} is outside {solid_id}'s actual floor surface")

def _waypoint(solids, x, solid_id, action='walk', cue='', **extra):
    return dict(pos=[float(x),float(_surface_y(solids,solid_id,x,0))], surface_id=solid_id,
                action=action,cue=cue,**extra)

def build_routes(solids, landmarks):
    main, branches = deepcopy(_BASE_MAIN), deepcopy(_BASE_BRANCH)
    prefix = [
        _waypoint(solids,landmarks['spawn']['pos'][0],'central_lower_main','setup','中央庭院入口'),
        _waypoint(solids,868,'central_lower_main','walk','在石阶左侧提前起跳'),
        _waypoint(solids,909,'central_main_landing','jump','第二跳前越过真实岩台斜底',air_jump_frame=22,horizontal_delay_frames=18),
        _waypoint(solids,931,'central_main_landing','walk','岩台上转向东侧石阶'),
        # At x=990 the drawn long flight is 0.3px above the half-landing skin,
        # so the traced stair is the surface that actually carries the feet.
        _waypoint(solids,990,'central_main_second_steps','walk','沿画中长阶走上平台前沿的可见阶面'),
        _waypoint(solids,1037,'central_stair_court','walk','沿短阶上中央庭院'),
    ]
    for route in main:
        if route['id'] in ('central_to_summit','central_to_east'):
            court = next(i for i,w in enumerate(route['waypoints']) if w['surface_id']=='central_stair_court')
            route['waypoints'] = deepcopy(prefix)+route['waypoints'][court+1:]
    east_route = next(r for r in main if r['id']=='central_to_east')
    gate_jump = next(w for w in east_route['waypoints'] if w['surface_id']=='east_mid_gate' and w['action']=='jump')
    gate_jump.update(pos=[1395,432],action='walk',cue='沿画中真实足阶到门庭，绕开上方回阶下侧')
    east_points = east_route['waypoints']
    high = next(i for i,w in enumerate(east_points) if w['surface_id']=='east_upper_west')
    east_points[high:high+1] = [
        _waypoint(solids,1135,'east_middle_west','wall_jump','先攀回桥西端的真实中层岩台'),
        _waypoint(solids,1164,'east_upper_west','wall_jump','从西侧向右贴住真实上层岩壁连续蹬跳',climb_direction=1),
    ]
    middle = next(i for i,w in enumerate(east_points) if w['surface_id']=='east_middle_torii')
    summit_step = next(i for i,w in enumerate(east_points) if w['surface_id']=='east_summit_steps')
    east_points[middle+1:summit_step] = [
        _waypoint(solids,1422,'east_middle_torii','walk','沿山门台面到东侧阶道前沿'),
        _waypoint(solids,1456,'east_upper_middle_steps','jump','跨真崖缺口到上行石阶入口'),
        _waypoint(solids,1480,'east_upper_middle_steps','walk','沿画中向右上的石阶'),
        _waypoint(solids,1524,'east_upper_landing','jump','在阶梯中段提前越过真实平台前沿',air_jump_frame=22,horizontal_delay_frames=18),
        _waypoint(solids,1550,'east_upper_landing','walk','接东峰长阶'),
    ]
    # Explicit return legs include the entire journey to the original spawn.
    # Their surface feet targets remain tied to the same painted solids.
    east_return = deepcopy(east_route)
    east_return['id'] = 'bow_to_spawn'
    east_return['waypoints'] = list(reversed(east_return['waypoints']))
    east_return['waypoints'][0]['action'] = 'setup'
    for waypoint in east_return['waypoints'][1:]:
        waypoint['action'] = 'walk'
        for key in ('air_jump_frame','horizontal_delay_frames','climb_direction','input_plan'):
            waypoint.pop(key,None)
    west = next(r for r in main if r['id']=='central_to_west')
    west_return = deepcopy(west)
    west_return['id'] = 'forge_to_spawn'
    west_return['waypoints'] = list(reversed(west_return['waypoints']))
    west_return['waypoints'][0]['action'] = 'setup'
    for waypoint in west_return['waypoints'][1:]:
        waypoint['action'] = 'walk'
    main.extend([east_return,west_return,
        dict(id='spawn_to_portal',region='mountain',waypoints=[
            _waypoint(solids,landmarks['spawn']['pos'][0],'central_lower_main','setup','从中央庭院出发'),
            *deepcopy(prefix[1:4]),
            _waypoint(solids,970,'central_lower_main','walk','从上层岩台东沿落回下庭'),
            _waypoint(solids,1022,'central_portal_court','walk','从真实庭沿下行到A门'),
        ]),
        dict(id='portal_to_spawn',region='mountain',waypoints=[
            _waypoint(solids,1022,'central_portal_court','setup','A门返回中央庭院'),
            _waypoint(solids,997,'central_portal_court','walk','到A门庭西沿'),
            _waypoint(solids,970,'central_lower_main','jump','跳回中央下庭'),
            _waypoint(solids,931,'central_main_landing','wall_jump','从东侧真实岩壁回到中央台'),
            _waypoint(solids,895,'central_main_landing','walk','沿中央台左行'),
            _waypoint(solids,868,'central_lower_main','walk','从真实台左沿落回下庭'),
            _waypoint(solids,landmarks['spawn']['pos'][0],'central_lower_main','walk','回中央庭院起点'),
        ]),
    ])
    # Snap every feet target to its actual visible floor polyline.
    for route in main+branches:
        for w in route['waypoints']:
            floor = next(s for s in solids if s['id'] == w['surface_id'])['surface']
            w['pos'][0] = max(min(p[0] for p in floor)+3.0,min(max(p[0] for p in floor)-3.0,w['pos'][0]))
            w['pos'][1] = _surface_y(solids,w['surface_id'],w['pos'][0],w['pos'][1])
    return main, branches

if __name__ == '__main__':
    import json, hashlib
    from pathlib import Path
    root = Path(__file__).resolve().parent.parent
    source = root/'data/painted_collision.json'
    data = json.loads(source.read_text(encoding='utf-8-sig'))
    main, branch = build_routes(data['solids'],data['landmarks'])
    output = root/'generatedpreviews/painted-route'
    output.mkdir(parents=True,exist_ok=True)
    east = deepcopy(next(r for r in main if r['id']=='central_to_east'))
    east['id'] = 'east_from_court'
    entrance = next(i for i,w in enumerate(east['waypoints']) if w['surface_id']=='central_stair_court')
    east['waypoints'] = east['waypoints'][entrance:]
    east['waypoints'][0]['action'] = 'setup'
    probes = [east]
    full_east = next(r for r in main if r['id']=='central_to_east')
    for probe_id,surface_id in [('east_from_mid_gate','east_mid_gate'),('east_from_middle_bridge','east_mid_west_bridge'),('east_from_upper_west','east_upper_west'),('east_from_middle_torii','east_middle_torii')]:
        probe = deepcopy(full_east)
        probe['id'] = probe_id
        entrance = next(i for i,w in enumerate(probe['waypoints']) if w['surface_id']==surface_id)
        probe['waypoints'] = probe['waypoints'][entrance:]
        probe['waypoints'][0]['action'] = 'setup'
        probe['waypoints'][0].pop('input_plan',None)
        probes.append(probe)
    # A separate physics entrance tests the climbable right exterior wall.
    right_wall = deepcopy(full_east)
    right_wall['id'] = 'east_from_right_wall'
    entrance = next(i for i,w in enumerate(right_wall['waypoints']) if w['surface_id']=='east_upper_west')
    right_wall['waypoints'] = [
        _waypoint(data['solids'],1265,'east_mid_torii','setup','上层右壁下方的真实山门台'),
        _waypoint(data['solids'],1247,'east_upper_west','wall_jump','从右侧向左贴上层真实岩壁',climb_direction=-1),
    ] + right_wall['waypoints'][entrance+1:]
    probes.append(right_wall)
    # Round-2 candidates: can the existing double jump clear the half-steps
    # pinch (the mid_steps slab underside) from the long flight? Probe first;
    # these entries only describe inputs and never write collision data.
    probes.extend([
        dict(id='central_jump_990', region='mountain', waypoints=[
            _waypoint(data['solids'],990,'central_main_second_steps','setup','长阶上、court悬挑正下方'),
            _waypoint(data['solids'],1037,'central_stair_court','jump','二段跳越过mid_steps脚端',
                      air_jump_frame=22,horizontal_delay_frames=18),
        ]),
        dict(id='central_jump_974', region='mountain', waypoints=[
            _waypoint(data['solids'],974,'central_main_second_steps','setup','长阶上、高台西尖之外'),
            _waypoint(data['solids'],1037,'central_stair_court','jump','竖直二段跳后向东落到高台',
                      horizontal_delay_frames=44),
        ]),
    ])
    (output/'route-plan.json').write_text(json.dumps(dict(source_sha256=hashlib.sha256(source.read_bytes()).hexdigest(),main_route=main+probes,branch_paths=branch),ensure_ascii=False,indent=2),encoding='utf-8')
    print('Candidate route plan saved; collision JSON unchanged.')

