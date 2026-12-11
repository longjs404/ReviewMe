import 'dart:convert';

import 'util.dart';

/// 默认题目模板与初始数据（与 1.0 版完全一致）。
///
/// 题目字段：id、label、type（text 单行 | longtext 多行 | score 1–10 评分 | hours 时长 | number 数值 |
/// choice 单选 | check 勾选 | alloc 时间分配 | carryover 承接上一期）、required、role（output 为产出题，
/// 提交时至少要填一个）、help、options、categories、source_qid、suffix。
const questionTypes = {
  'text': '单行文本',
  'longtext': '多行文本',
  'score': '1–10 评分',
  'hours': '时长（小时）',
  'number': '数值',
  'choice': '单选',
  'check': '勾选',
  'alloc': '时间分配',
  'carryover': '承接上一期',
};

/// 统计与图表依赖的题目 ID。
const metricIds = {'focus': 'focus_hours', 'sleep': 'sleep', 'exercise': 'exercise', 'mood': 'mood', 'alloc': 'alloc'};

const _raw = r'''{
 "templates": {
  "day": [
   {
    "id": "prev_first",
    "label": "昨天定下的“明天第一件事”完成了吗？",
    "type": "carryover",
    "source_qid": "next_first"
   },
   {
    "id": "main_done",
    "label": "今天最重要的那件主线任务推进了吗？",
    "type": "choice",
    "options": [
     "完成",
     "部分推进",
     "没有推进"
    ],
    "help": "主线：论文、模型、申请"
   },
   {
    "id": "main_task",
    "label": "那件主线任务是什么？",
    "type": "text"
   },
   {
    "id": "focus_hours",
    "label": "今天真正专注的时长",
    "type": "hours"
   },
   {
    "id": "automatable",
    "label": "有没有把时间花在本可以交给脚本或 AI 的重复劳动上？",
    "type": "text",
    "help": "这就是个人版的“保旧业务”"
   },
   {
    "id": "sleep",
    "label": "睡眠",
    "type": "score"
   },
   {
    "id": "exercise",
    "label": "运动",
    "type": "score"
   },
   {
    "id": "mood",
    "label": "情绪",
    "type": "score"
   },
   {
    "id": "next_first",
    "label": "明天最重要的一件事",
    "type": "text",
    "required": true,
    "role": "output"
   }
  ],
  "week": [
   {
    "id": "prev_top3",
    "label": "上周定下的三件事完成了吗？",
    "type": "carryover",
    "source_qid": "next_top3"
   },
   {
    "id": "alloc",
    "label": "本周时间分配（小时）",
    "type": "alloc",
    "categories": [
     "主线科研",
     "学新能力",
     "建立联系",
     "副业积累",
     "休息"
    ],
    "help": "长聘之前，副业积累不超过一成"
   },
   {
    "id": "assets",
    "label": "本周留下了哪些可积累的资产？",
    "type": "longtext",
    "help": "代码提交、数据、写作字数、做好的图"
   },
   {
    "id": "consumption",
    "label": "哪些时间只是消耗？",
    "type": "longtext"
   },
   {
    "id": "procrastination",
    "label": "哪件事拖延了？原因是什么，怎么处理？",
    "type": "longtext",
    "help": "任务太大就拆开；目标不清就去问；不想做就追问它是否真的必要"
   },
   {
    "id": "connections",
    "label": "本周和谁有过有意义的交流？",
    "type": "longtext"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "next_top3",
    "label": "下周最重要的三件事",
    "type": "longtext",
    "required": true,
    "role": "output",
    "help": "每行一件"
   },
   {
    "id": "deep_blocks",
    "label": "已在日历上锁定下周的深度工作时段",
    "type": "check"
   }
  ],
  "month": [
   {
    "id": "prev_plan",
    "label": "上个月的计划调整落实了吗？",
    "type": "carryover",
    "source_qid": "next_plan"
   },
   {
    "id": "milestone_dev",
    "label": "对照三年时间表，各项任务偏离了多少？",
    "type": "longtext",
    "help": "MLP 投稿、可微分模型、博后申请……"
   },
   {
    "id": "deviation_cause",
    "label": "偏差主要来自",
    "type": "choice",
    "options": [
     "能力",
     "选择",
     "环境",
     "多种因素",
     "没有明显偏差"
    ]
   },
   {
    "id": "skills_used",
    "label": "本月学的新能力用进项目了吗？",
    "type": "longtext",
    "help": "工程化、概率与不确定性、物理机理。学了没用上，等于没学。"
   },
   {
    "id": "field_scan",
    "label": "领域里本月出现了什么新东西？大模型又覆盖了哪些环节？",
    "type": "longtext",
    "help": "红皇后检查：不往前跑就会被甩在原地"
   },
   {
    "id": "savings_rate",
    "label": "本月储蓄率",
    "type": "number",
    "suffix": "%"
   },
   {
    "id": "health",
    "label": "身体状况",
    "type": "longtext"
   },
   {
    "id": "low_mood",
    "label": "有没有持续两周以上的低落或焦虑？",
    "type": "choice",
    "options": [
     "没有",
     "有"
    ],
    "help": "如果有，找信任的人聊聊，不要一个人扛。"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "signal_notes",
    "label": "对长期信号的新观察",
    "type": "longtext",
    "help": "也可以在“信号”页逐条记录"
   },
   {
    "id": "next_plan",
    "label": "下个月的计划调整",
    "type": "longtext",
    "required": true,
    "role": "output",
    "help": "每行一项"
   }
  ],
  "year": [
   {
    "id": "prev_goals",
    "label": "去年定下的三个目标完成了吗？",
    "type": "carryover",
    "source_qid": "next_goals"
   },
   {
    "id": "prev_stop",
    "label": "去年决定停止做的事，停下了吗？",
    "type": "carryover",
    "source_qid": "stop_doing"
   },
   {
    "id": "top_works",
    "label": "年度成绩单：最能代表我的 3–5 项成果",
    "type": "longtext"
   },
   {
    "id": "new_caps",
    "label": "新增了哪些能力、关系和储蓄？",
    "type": "longtext"
   },
   {
    "id": "bayes",
    "label": "贝叶斯复盘：哪条信号强到需要修改先验？",
    "type": "longtext",
    "help": "逐项看信号表：长聘规则、生源、科研经费、博后规模、签证与海外经费、AI 能力跃迁"
   },
   {
    "id": "ai_taken",
    "label": "大模型今年又拿走了我哪些环节？",
    "type": "longtext"
   },
   {
    "id": "ai_assets",
    "label": "我的考卷、数据和用户增加了没有？",
    "type": "longtext"
   },
   {
    "id": "side_feedback",
    "label": "副业有没有真正反哺主业？时间占比是否超过一成？",
    "type": "longtext"
   },
   {
    "id": "mistake",
    "label": "今年最大的错误",
    "type": "longtext"
   },
   {
    "id": "luck",
    "label": "今年最大的意外好运",
    "type": "longtext",
    "help": "把运气和能力分开记，否则会高估自己的判断"
   },
   {
    "id": "outside_view",
    "label": "今年有没有至少一次跳出自己的圈子？看到了什么？",
    "type": "longtext"
   },
   {
    "id": "people",
    "label": "今年给重要的人留了多少时间？",
    "type": "longtext"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "next_goals",
    "label": "明年的三个目标",
    "type": "longtext",
    "required": true,
    "role": "output",
    "help": "每行一个"
   },
   {
    "id": "stop_doing",
    "label": "明年停止做的一件事",
    "type": "text",
    "required": true
   },
   {
    "id": "cv_updated",
    "label": "已更新简历和两分钟研究陈述",
    "type": "check"
   }
  ],
  "3y": [
   {
    "id": "prev_stage",
    "label": "上一阶段计划的落实情况",
    "type": "carryover",
    "source_qid": "next_stage_plan"
   },
   {
    "id": "stage_goal",
    "label": "这一阶段的目标达成了吗？",
    "type": "longtext",
    "help": "例：36 个月的资金连续性、代表作、能证明独立性的东西"
   },
   {
    "id": "decision",
    "label": "继续、转向还是止损？",
    "type": "choice",
    "options": [
     "继续",
     "转向",
     "止损"
    ]
   },
   {
    "id": "stoploss",
    "label": "下一阶段的止损线",
    "type": "longtext",
    "help": "在错误的位置上等太久，是日本临时教师悲剧的核心"
   },
   {
    "id": "one_sentence",
    "label": "一句话：我是做什么的、为什么非我不可",
    "type": "text"
   },
   {
    "id": "peer_feedback",
    "label": "三位同行或导师的真实评价",
    "type": "longtext"
   },
   {
    "id": "life_align",
    "label": "居住地、伴侣职业、孩子教育与职业路线还对得上吗？",
    "type": "longtext"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "next_stage_plan",
    "label": "下一个三年的阶段计划",
    "type": "longtext",
    "required": true,
    "role": "output",
    "help": "每行一项"
   }
  ],
  "5y": [
   {
    "id": "prev_5y",
    "label": "上一个五年计划的落实情况",
    "type": "carryover",
    "source_qid": "next_5y_plan"
   },
   {
    "id": "position",
    "label": "我站在价值链的哪一层？",
    "type": "choice",
    "options": [
     "底座",
     "耦合层",
     "考卷（评测基准）",
     "服务与决策"
    ]
   },
   {
    "id": "commoditized",
    "label": "这一层正在被商品化吗？",
    "type": "longtext"
   },
   {
    "id": "trend",
    "label": "大势检查",
    "type": "longtext",
    "help": "新一轮五年规划中水利、气象、防灾、AI 的优先级；生源与经费走势；我的单位和学科还是“必须保留的核心”吗？"
   },
   {
    "id": "stress_test",
    "label": "日本剧本压力测试：如果明年降薪三成或单位合并，我会怎样？",
    "type": "longtext",
    "help": "第二条腿站住了没有？"
   },
   {
    "id": "switch",
    "label": "是否需要换方向、换单位或换城市？",
    "type": "longtext"
   },
   {
    "id": "go_global",
    "label": "学术出海进展",
    "type": "longtext"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "next_5y_plan",
    "label": "下一个五年规划",
    "type": "longtext",
    "required": true,
    "role": "output",
    "help": "每行一项"
   }
  ],
  "10y": [
   {
    "id": "became",
    "label": "我成为了自己想成为的那种人吗？",
    "type": "longtext",
    "help": "作为学者、导师，也作为伴侣或父母"
   },
   {
    "id": "students",
    "label": "我带出来的学生过得怎么样？",
    "type": "longtext",
    "help": "我是“主公与家臣”式的导师，还是真正帮人成长的人？"
   },
   {
    "id": "goals_still",
    "label": "现在的我还认同十年前定下的目标吗？",
    "type": "longtext"
   },
   {
    "id": "narrative",
    "label": "上一阶段的成功叙事，还是下一阶段的答案吗？",
    "type": "longtext"
   },
   {
    "id": "controllable",
    "label": "我能控制的因素",
    "type": "longtext",
    "help": "哪些结果来自我的能力和选择？"
   },
   {
    "id": "environmental",
    "label": "环境造成的因素",
    "type": "longtext",
    "help": "哪些来自环境？别把一切都归咎自己，也别全推给环境。"
   },
   {
    "id": "mission",
    "label": "下一个十年的使命陈述",
    "type": "longtext",
    "required": true,
    "role": "output"
   }
  ]
 },
 "signals": [
  [
   "高校长聘规则",
   "各高校预聘—长聘制度、聘期考核和长期聘任的变化",
   "若更多学校效仿取消长期聘任：提高“可带走的产出”和第二条腿的权重"
  ],
  [
   "高考报名与本科招生",
   "高考报名人数、本科招生计划、在校生规模",
   "若早于 2032 年开始连续下降：回国时间提前，选校向头部研究型集中"
  ],
  [
   "科研经费增速",
   "国家自然科学基金、重点研发计划等经费变化",
   "若放缓或下降（日本的转折点在 2002–2004 年）：加大横向和国际经费比重"
  ],
  [
   "博士后规模",
   "博士后规模与“博后流浪”现象",
   "若持续膨胀：严守 35 岁左右拿到正式岗位的截止线"
  ],
  [
   "欧美签证与经费",
   "欧美签证政策与科研经费",
   "若继续收紧：调整博后地区组合，必要时缩短海外期"
  ],
  [
   "AI 地球系统模型",
   "基础模型在天气、气候、水文上的能力",
   "若区域水文模拟变得开箱即用：重心转向独特数据、机理解释和决策应用"
  ]
 ],
 "milestones": [
  [
   "MLP 稿件投出 Nature",
   "科研",
   "2026-12-31"
  ],
  [
   "发出第一轮博后联系邮件",
   "求职",
   "2027-01-31"
  ],
  [
   "可微分冻土水文模型开源并完成第二流域验证",
   "科研",
   "2027-04-30"
  ],
  [
   "拿到博后 offer（合同覆盖 36 个月以上或有衔接方案）",
   "求职",
   "2027-05-31"
  ],
  [
   "博士毕业",
   "阶段",
   "2027-07-01"
  ],
  [
   "出国入职",
   "阶段",
   "2027-09-30"
  ],
  [
   "博后第一年旗舰论文，提交个人 fellowship 申请",
   "科研",
   "2028-09-30"
  ],
  [
   "阶段复盘：决定走海外优青路线还是提前回国",
   "决策",
   "2029-12-31"
  ],
  [
   "海外优青申报（截止日期以当年指南为准）",
   "求职",
   "2031-04-15"
  ],
  [
   "回国入职",
   "阶段",
   "2032-06-30"
  ],
  [
   "拿到长聘",
   "阶段",
   "2037-12-31"
  ]
 ],
 "alloc": [
  "主线科研",
  "学新能力",
  "建立联系",
  "副业积累",
  "休息"
 ],
 "side": "副业积累"
}''';

final Map<String, dynamic> _data = asMap(jsonDecode(_raw));

List<String> get allocCategories => [for (final c in asList(_data['alloc'])) asStr(c)];

String get sideCategory => asStr(_data['side']);

/// 某个周期的默认题目（每次返回新副本）。
List<Map<String, dynamic>> defaultQuestions(String cycle) => [
  for (final q in asList(asMap(_data['templates'])[cycle])) asMap(jsonDecode(jsonEncode(q))),
];

/// 初始信号：（名称，说明，如果出现怎么调整）。
List<(String, String, String)> get defaultSignals => [
  for (final s in asList(_data['signals'])) (asStr(asList(s)[0]), asStr(asList(s)[1]), asStr(asList(s)[2])),
];

/// 初始里程碑：（标题，类别，截止日期）。
List<(String, String, String)> get defaultMilestones => [
  for (final s in asList(_data['milestones'])) (asStr(asList(s)[0]), asStr(asList(s)[1]), asStr(asList(s)[2])),
];
