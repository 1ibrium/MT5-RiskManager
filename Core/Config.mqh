// MT5 输入参数。顺序和默认值影响用户已有的模板与参数文件。
#ifndef RM_CORE_CONFIG_MQH
#define RM_CORE_CONFIG_MQH

// 这里是加载 EA 时「输入」页的初始值，运行时只读。
// 面板按钮修改 State.mqh 里的变量；再次加载时，图表已保存的设置优先。
input group "交易"
input ulong  InpMagic            = 20261220;   // Magic Number：用来识别“这是本 EA 开的单”
input int    InpSlippage         = 30;         // 允许的滑点，单位是 point（点）
input int    InpMaxSpreadPoints  = 0;          // 点差超过这个值就拒绝下单；0 表示不限制
input double InpCommissionPerLot = 0.0;        // 每手来回佣金，会算进风险里；没有佣金就填 0
input string InpComment          = "RM";       // 订单注释，会出现在 MT5 的交易列表里
input int    InpPendingExpiry    = 0;          // 挂单有效时间：0一直有效 1=15分钟 2=1小时 3=4小时 4=当天
input bool   InpCancelIfTpHit    = true;       // 挂单还没成交、止盈却先到时，是否自动撤单

input group "风险"
input double InpRiskPercent      = 1.0;        // 默认风险：净值的百分之几
input double InpMinRiskPercent   = 0.01;       // 面板上能调到的最小风险
input double InpMaxRiskPercent   = 5.0;        // 面板上能调到的最大风险
input double InpRiskStep         = 0.01;       // 每点一次 + / -，风险变化多少

input group "部分止盈"
input bool   InpPartialEnable    = true;       // 启动时是否默认打开部分止盈
input double InpTP1ClosePercent  = 50.0;       // 到达 TP1 时，先平掉总手数的百分之几
input bool   InpMoveBEAfterTP1   = true;       // TP1 成交后，是否把剩余仓位止损推到开仓价
input int    InpBEOffsetPoints   = 0;          // 保本时额外偏移多少点，用来覆盖一点手续费

#endif // RM_CORE_CONFIG_MQH
