//! 示例大学示例校区校园图核心数据结构：95 个地点与 119 条双向步行道路。

pub const N: usize = 95;
pub const INF: u32 = u32::MAX;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Location {
    pub id: usize,
    pub name: &'static str,
    pub description: &'static str,
}

/// 95 个校区地点表（编号 0～94）。
pub const LOCATIONS: [Location; N] = [
    Location { id: 0, name: "北门", description: "校园北侧的主入口，门口连着入口广场，常作为进校第一站" },
    Location { id: 1, name: "明远楼", description: "地处北部片区的行政办公主楼，出门不远就能走到钟楼和东陆广场" },
    Location { id: 2, name: "图书馆", description: "示例校区的中心图书馆，坐落在北部片区，平时自习查书都来这儿" },
    Location { id: 3, name: "文汇楼", description: "北部片区的公共教学楼，包含文汇楼1到3栋，日常上课经常跑这儿" },
    Location { id: 4, name: "泽湖", description: "藏在校园西北侧的一片景观湖，就在北部片区，适合沿着湖边散步" },
    Location { id: 5, name: "梓苑·余味堂", description: "住在北部的同学很熟悉这儿，梓苑宿舍区紧挨着余味堂食堂，吃饭顺路" },
    Location { id: 6, name: "楠苑·知味堂", description: "中南部这一片吃住都很方便，楠苑宿舍区和知味堂食堂都在这儿" },
    Location { id: 7, name: "楸苑", description: "邻近知味堂的一片宿舍区，位于校园中南部，去食堂吃饭走路很近" },
    Location { id: 8, name: "东门·体育馆", description: "集东门、体育馆和东门田径场于一体，在中东部，进出校和运动都方便" },
    Location { id: 9, name: "南门", description: "校园南侧的出入口，靠着中南部的楠苑一带，住这片的同学进出常走" },
    Location { id: 10, name: "信息学院", description: "信息学院的教学楼在校园中部，平时上课和办院内事务多来这儿" },
    Location { id: 11, name: "农学院", description: "走进校园中部就能找到农学院教学楼，院内教学活动主要集中在这栋楼" },
    Location { id: 12, name: "化学科学与工程学院", description: "位于校园中部的学院楼，化学科学与工程学院的日常教学和办公都在这儿" },
    Location { id: 13, name: "化工3号楼", description: "中部教学区里的化工3号楼，找化工方向的教室或办公点别走错栋" },
    Location { id: 14, name: "地球科学学院", description: "平时找地球科学学院往中部走就行，院里日常教学和科研都在这儿" },
    Location { id: 15, name: "外国语学院", description: "建在校园北部的外国语学院，想找外语类学院办公或上课区域就往这儿走" },
    Location { id: 16, name: "数学与统计学院", description: "沿着中部教学区能找到数学与统计学院，院内上课、答疑和教研都在此" },
    Location { id: 17, name: "物理与天文学院", description: "往中部教学区走能见到物理与天文学院，相关专业平时多在这儿教研" },
    Location { id: 18, name: "软件学院", description: "找软件学院就看校园中部，学院日常办公和教学空间都设在这片楼宇里" },
    Location { id: 19, name: "材料与能源学院", description: "落在中部片区的材料与能源学院，院内教学与科研活动平时都集中在此" },
    Location { id: 20, name: "建筑与规划学院", description: "设在校园中部的建筑与规划学院，相关专业平时上课和办事务都来这儿" },
    Location { id: 21, name: "经济学院", description: "在校园中部就能找到经济学院，院内师生日常上课和办公都在这儿" },
    Location { id: 22, name: "新闻学院", description: "中部片区里的新闻学院，院里的日常教学、交流和办公都安排在这儿" },
    Location { id: 23, name: "马克思主义学院", description: "去马克思主义学院办事务或上课，往校园中部这一片走就能找到" },
    Location { id: 24, name: "商旅学院", description: "要找商旅学院直接往校园中部走，学院日常教学和办公都集中在这儿" },
    Location { id: 25, name: "医学院", description: "靠近公交站的医学院在校园中部，坐车过来下站走几步就能到院里" },
    Location { id: 26, name: "工程学院", description: "学院楼建在校园中部，工程学院的同学平时上课、交流和办事务都来这里" },
    Location { id: 27, name: "天文学系", description: "系址设在校园中部的天文学系，天文方向的教学与科研平时都在这儿" },
    Location { id: 28, name: "古生物研究所", description: "北部片区的古生物研究所，是校内开展古生物方向研究工作的院所" },
    Location { id: 29, name: "全重大楼", description: "全重大楼在校园中部，是校内专门用于重点科研工作的大楼" },
    Location { id: 30, name: "国重大楼", description: "坐落在校园中部的国家级重点科研大楼，是校内重要的科研场所" },
    Location { id: 31, name: "云大会堂", description: "北部片区的会堂和报告厅，听讲座、开大会或参加校级活动常来这儿" },
    Location { id: 32, name: "校史馆", description: "想了解云大一路走来的故事，可以去校园中部的校史馆慢慢逛一圈" },
    Location { id: 33, name: "信息技术中心", description: "校内信息技术中心设在北部片区，办校园网和信息类业务一般找这儿" },
    Location { id: 34, name: "研究生院档案室", description: "办理研究生档案查询或移交手续，可以前往校园中部的研究生院档案室" },
    Location { id: 35, name: "东附楼", description: "紧邻图书馆东侧的附楼，位于中部片区，逛图书馆时顺道就能找到" },
    Location { id: 36, name: "西附楼", description: "对应东附楼的另一侧，图书馆西附楼在校园中部，两栋分列馆体两边" },
    Location { id: 37, name: "中山邦翰楼", description: "中山邦翰楼是一栋位于校园中部的教学楼，平时不少同学来这里上课" },
    Location { id: 38, name: "力行楼", description: "平时上公共课常去的教学楼之一，力行楼就在校园中部，位置很好找" },
    Location { id: 39, name: "格物楼", description: "分为1栋和2栋的公共教学楼，坐落在中部片区，赶课前记得看清楼号" },
    Location { id: 40, name: "楠苑综合楼", description: "中南部楠苑一带的综合楼，住在这片的同学日常办事或活动常会路过" },
    Location { id: 41, name: "楸苑食堂", description: "饭点不想走远的话，中南部楸苑这一片可以直接到楸苑食堂解决一餐" },
    Location { id: 42, name: "西门", description: "校园西侧的出入口，在西部片区，从西边进出校园就走这道校门" },
    Location { id: 43, name: "桦苑", description: "自带足球场的学生宿舍区，位于校园西部，踢完球回寝室就在旁边" },
    Location { id: 44, name: "桂苑", description: "西部片区的桂苑宿舍区，住在这儿的同学日常起居都在这一带" },
    Location { id: 45, name: "朴苑", description: "也叫勤苑的宿舍区，就在校园西部，找楼栋时看到两个名字指的同一片" },
    Location { id: 46, name: "青教公寓", description: "专供青年教师居住的公寓，位于校园西部，是校内教职工住宿区" },
    Location { id: 47, name: "云大游泳馆", description: "想下水游泳可以来中东部的云大游泳馆，课余锻炼换个方式挺舒服" },
    Location { id: 48, name: "东门田径场", description: "中东部的东门田径场，早晚跑步、热身或练田径项目都可以来这里" },
    Location { id: 49, name: "楠苑田径场", description: "住中南部的同学夜跑或锻炼不用跑远，去楠苑田径场转几圈正好" },
    Location { id: 50, name: "室内篮球馆", description: "下雨或日晒不想在室外打球时，中南部的室内篮球馆刚好派上用场" },
    Location { id: 51, name: "排球馆", description: "约上球友打场排球，可以去校园中南部的排球馆活动活动筋骨" },
    Location { id: 52, name: "攀岩馆", description: "位于校园中南部的攀岩馆，喜欢攀岩或想试试这项运动的同学可以去" },
    Location { id: 53, name: "体操馆", description: "练体操或上相关体育课常去的场馆，体操馆就坐落在校园中南部" },
    Location { id: 54, name: "东门球场区", description: "打篮球、网球还是羽毛球，中东部的东门球场区都能找到场地" },
    Location { id: 55, name: "楠苑球场区", description: "除了球场还带有健身房，在中南部楠苑一带，打球健身都顺路" },
    Location { id: 56, name: "云山", description: "校园中部的一座山体公园，课余上来散步吹风、看校园景色很惬意" },
    Location { id: 57, name: "云山草坪", description: "晴天想找地方晒太阳聊天，校园中部的云山草坪是个很舒服的去处" },
    Location { id: 58, name: "云山溶洞", description: "藏在中部云山一带的溶洞景观，逛云山的时候可以顺道过去看看" },
    Location { id: 59, name: "云山溶洞群", description: "中部云山片区成片分布的溶洞景观，散步路过这儿很有自然气息" },
    Location { id: 60, name: "楠湖", description: "傍晚绕着楠湖散步透气很舒服，这片湖景就在校园中南部" },
    Location { id: 61, name: "云湖", description: "静静卧在中东部的云湖，课后过来吹吹湖风、放空一会儿很合适" },
    Location { id: 62, name: "科研湖", description: "逛到北部片区会遇见科研湖，停下来看看水面、歇歇脚挺不错" },
    Location { id: 63, name: "玫瑰园", description: "开在校园北部的玫瑰园，花开时节过来赏花散步特别惬意" },
    Location { id: 64, name: "薰衣草", description: "想看成片的薰衣草花田，可以去校园北部这一带慢慢逛" },
    Location { id: 65, name: "苹果园", description: "种满苹果树的园子在校园北部，不同季节路过都能看到不一样的景致" },
    Location { id: 66, name: "梨树园", description: "春天能看梨花、平时好散步的梨树园，安静落在校园北部" },
    Location { id: 67, name: "孔雀园", description: "在北部逛校园别错过孔雀园，停下来看看园里的孔雀挺有意思" },
    Location { id: 68, name: "羊驼园", description: "把羊驼园和蜜蜂基地连在一块的园子，就在校园西部，逛起来挺有趣" },
    Location { id: 69, name: "校友林", description: "成片绿荫下的校友林位于校园西部，课余过来走走、透透气很舒服" },
    Location { id: 70, name: "晚翠园", description: "晚翠园是校园北部一处雅致的园林景点，适合慢走细看、顺路歇脚" },
    Location { id: 71, name: "大银杏", description: "到了秋冬格外显眼的大银杏，就在校园北部，很多同学路过都会驻足" },
    Location { id: 72, name: "风节亭", description: "立在北部片区的风节亭，逛校园走累了，来亭子里坐会儿吹吹风刚好" },
    Location { id: 73, name: "近水台", description: "靠近水边的观景台，就在校园北部，适合停下来吹风看水景" },
    Location { id: 74, name: "神秘园", description: "听名字就挺有意思的园子，位于校园西部，散步时可以拐进去逛逛" },
    Location { id: 75, name: "青禾生态园", description: "偏爱自然绿意的话，校园中部的青禾生态园很适合课余过来散步" },
    Location { id: 76, name: "葡萄试验基地", description: "校内的葡萄试验基地坐落在校园北部，平时主要开展科研和种植工作" },
    Location { id: 77, name: "粉黛乱子草", description: "一到花期格外好看的粉黛乱子草花田，就在校园中部，散步顺路就能赏" },
    Location { id: 78, name: "天文台", description: "用于天文观测的天文台，就在校园中部，对天文感兴趣的可以路过看看" },
    Location { id: 79, name: "射电望远镜", description: "安放在校园中部的射电望远镜，是校内天文科研设施，走过这儿很醒目" },
    Location { id: 80, name: "云呈广场", description: "进北门后最先遇到的开阔广场，在北部片区，约人碰头很方便找" },
    Location { id: 81, name: "文典广场", description: "逛校园北部常会经过文典广场，约同学碰面或稍作停留都很合适" },
    Location { id: 82, name: "艾思奇广场", description: "落在校园中部的艾思奇广场，平时往来教学区时经常会从这儿穿过" },
    Location { id: 83, name: "钟楼", description: "走在北部片区一眼就能认出钟楼，顺路经过时可以驻足看看" },
    Location { id: 84, name: "东陆碑廊", description: "漫步校园北部时可以顺道看看东陆碑廊，放慢脚步感受校园氛围" },
    Location { id: 85, name: "校车站", description: "坐校内交通车的地方，在校园中部，赶时间跨片区出行可以来这儿等车" },
    Location { id: 86, name: "云大公安处", description: "校内公安处位于校园中部，遇上证件、安全或求助类事务来这里办理" },
    Location { id: 87, name: "云大校医院", description: "身体不舒服需要看诊或取药，直接去校园西部的云大校医院就行" },
    Location { id: 88, name: "云大附中", description: "往校园西侧走能看到云大附中示例校区，就在西部片区一带" },
    Location { id: 89, name: "宿管中心", description: "负责学生公寓日常管理的中心，位于校园中南部，办住宿事务找这儿" },
    Location { id: 90, name: "温室", description: "设在校园中部的温室，主要用于植物培育与相关教学科研工作" },
    Location { id: 91, name: "科研基地", description: "用于校内科研工作的基地，位于校园北部，平时以研究和教学为主" },
    Location { id: 92, name: "诚苑", description: "诚苑是校园北部的一片生活区，日常居住和周边出行都在这一带" },
    Location { id: 93, name: "体育学院", description: "上体育专业课或找院里老师，可以去校园中部的体育学院" },
    Location { id: 94, name: "模拟法庭", description: "专门用于法学实践和庭审演练的模拟法庭，就在校园中部片区" },
];

/// 119 条双向步行道路（单位：米）。
pub const EDGES: [(usize, usize, u32); 119] = [
    (0, 1, 570),
    (0, 4, 610),
    (0, 28, 170),
    (0, 80, 100),
    (1, 2, 770),
    (1, 3, 480),
    (1, 8, 1240),
    (1, 64, 150),
    (2, 3, 620),
    (2, 6, 530),
    (2, 7, 860),
    (2, 36, 100),
    (3, 4, 440),
    (3, 5, 300),
    (3, 15, 120),
    (3, 66, 30),
    (3, 81, 190),
    (4, 5, 220),
    (4, 62, 100),
    (4, 67, 160),
    (4, 73, 60),
    (4, 91, 120),
    (6, 7, 440),
    (6, 9, 100),
    (6, 40, 180),
    (6, 89, 260),
    (7, 8, 690),
    (7, 9, 420),
    (7, 38, 50),
    (8, 54, 160),
    (9, 60, 80),
    (10, 16, 120),
    (10, 20, 140),
    (11, 20, 150),
    (12, 13, 120),
    (12, 87, 220),
    (13, 26, 140),
    (13, 48, 180),
    (14, 18, 150),
    (14, 27, 180),
    (16, 21, 70),
    (16, 39, 70),
    (17, 18, 120),
    (17, 19, 50),
    (17, 85, 180),
    (19, 38, 100),
    (21, 35, 150),
    (22, 23, 150),
    (23, 82, 100),
    (24, 43, 170),
    (24, 82, 110),
    (24, 93, 90),
    (25, 27, 210),
    (25, 29, 130),
    (25, 30, 90),
    (26, 75, 140),
    (27, 75, 150),
    (28, 33, 120),
    (28, 71, 50),
    (30, 58, 240),
    (31, 81, 150),
    (32, 34, 30),
    (33, 34, 60),
    (33, 86, 30),
    (37, 81, 140),
    (37, 82, 130),
    (37, 94, 220),
    (39, 40, 130),
    (39, 85, 190),
    (41, 46, 200),
    (42, 93, 160),
    (43, 74, 230),
    (44, 46, 260),
    (44, 88, 560),
    (45, 68, 170),
    (46, 87, 140),
    (47, 61, 90),
    (48, 61, 140),
    (49, 50, 140),
    (49, 51, 160),
    (50, 53, 50),
    (50, 55, 130),
    (51, 52, 160),
    (52, 89, 180),
    (53, 74, 320),
    (56, 57, 180),
    (56, 59, 40),
    (56, 79, 30),
    (57, 58, 200),
    (57, 59, 170),
    (57, 64, 120),
    (57, 79, 160),
    (58, 59, 60),
    (58, 78, 70),
    (58, 79, 130),
    (59, 79, 60),
    (62, 67, 170),
    (62, 76, 220),
    (62, 91, 80),
    (63, 65, 190),
    (63, 67, 170),
    (63, 91, 230),
    (63, 92, 120),
    (64, 83, 80),
    (65, 67, 110),
    (65, 70, 120),
    (65, 91, 190),
    (65, 92, 70),
    (67, 91, 90),
    (67, 92, 80),
    (68, 69, 120),
    (69, 76, 110),
    (71, 80, 80),
    (72, 73, 150),
    (72, 84, 60),
    (75, 90, 140),
    (77, 86, 30),
    (78, 79, 80),
    (91, 92, 170),
];

/// 编译期生成 95×95 邻接矩阵：对角线为 0，无直达边为 INF，双向道路对称存储。
pub const WEIGHTS: [[u32; N]; N] = {
    let mut weights = [[INF; N]; N];
    let mut i = 0;
    while i < N {
        weights[i][i] = 0;
        i += 1;
    }
    let mut edge = 0;
    while edge < EDGES.len() {
        let (u, v, distance) = EDGES[edge];
        weights[u][v] = distance;
        weights[v][u] = distance;
        edge += 1;
    }
    weights
};

const ALIASES: &[(&str, &str)] = &[
    ("知味堂", "楠苑·知味堂"),
    ("余味堂", "梓苑·余味堂"),
    ("东门", "东门·体育馆"),
    ("地科学院", "地球科学学院"),
    ("化工学院", "化学科学与工程学院"),
    ("现代工学院", "工程学院"),
    ("校医院", "云大校医院"),
    ("青教", "青教公寓"),
];

pub struct CampusGraph {
    pub locations: &'static [Location; N],
    pub weights: &'static [[u32; N]; N],
    pub adj: Vec<Vec<(usize, u32)>>,
}

impl CampusGraph {
    pub fn new() -> Self {
        let mut adj = vec![Vec::new(); N];
        for (i, row) in WEIGHTS.iter().enumerate() {
            for (j, &w) in row.iter().enumerate() {
                if i != j && w != INF {
                    adj[i].push((j, w));
                }
            }
        }
        Self {
            locations: &LOCATIONS,
            weights: &WEIGHTS,
            adj,
        }
    }

    #[allow(dead_code)]
    pub fn location(&self, id: usize) -> Option<&'static Location> {
        self.locations.get(id)
    }

    pub fn neighbors(&self, id: usize) -> &[(usize, u32)] {
        self.adj.get(id).map(Vec::as_slice).unwrap_or(&[])
    }

    /// 解析「02 · 图书馆」「图书馆」「东门」「2」等输入，找不到返回 None。
    pub fn resolve_place(&self, query: &str) -> Option<usize> {
        let q = query.trim();
        if q.is_empty() {
            return None;
        }
        if let Ok(id) = q.parse::<usize>() {
            return if id < N { Some(id) } else { None };
        }
        // 处理「02 · 图书馆」「2. 图书馆」「2 图书馆」格式
        let digits_len = q.bytes().take_while(|b| b.is_ascii_digit()).count();
        if digits_len > 0 && digits_len <= 2 {
            let rest = q[digits_len..].trim_start();
            let rest = rest
                .trim_start_matches('·')
                .trim_start_matches('.')
                .trim_start_matches('、')
                .trim();
            if let Ok(id) = q[..digits_len].parse::<usize>() {
                if id < N {
                    if rest.is_empty() {
                        return Some(id);
                    }
                    let name = self.locations[id].name;
                    let alias_hit = ALIASES
                        .iter()
                        .any(|&(short, full)| short == rest && full == name);
                    if rest == name || alias_hit {
                        return Some(id);
                    }
                }
            }
        }
        let mapped = ALIASES
            .iter()
            .find(|&&(short, _)| short == q)
            .map(|&(_, full)| full)
            .unwrap_or(q);
        if let Some(loc) = self.locations.iter().find(|l| l.name == mapped) {
            return Some(loc.id);
        }
        // 唯一子串模糊匹配
        let matches: Vec<usize> = self
            .locations
            .iter()
            .filter(|l| l.name.contains(mapped))
            .map(|l| l.id)
            .collect();
        if matches.len() == 1 {
            Some(matches[0])
        } else {
            None
        }
    }
}

pub fn place_category(id: usize, name: &str) -> (&'static str, [u8; 3]) {
    if matches!(id, 0 | 8 | 9 | 42) {
        return ("校门", [42, 90, 69]);
    }
    if ["湖", "泽", "山", "园", "林", "场", "馆"]
        .iter()
        .any(|w| name.contains(w))
    {
        return ("景观场馆", [95, 127, 74]);
    }
    if ["学院", "楼", "馆", "中心"]
        .iter()
        .any(|w| name.contains(w))
    {
        return ("教学设施", [29, 52, 43]);
    }
    ("生活与广场", [122, 98, 66])
}
