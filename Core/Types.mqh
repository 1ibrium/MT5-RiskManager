// 拖线和挂单编辑共用的类型。这里不保存运行状态，也不调用 MT5 接口。
#ifndef RM_CORE_TYPES_MQH
#define RM_CORE_TYPES_MQH

// 图表命中测试按此顺序遍历，入场线放在最后，持仓时不参与命中。
enum TradeLineId
{
   RM_LINE_NONE  = 0,
   RM_LINE_SL    = 1,
   RM_LINE_TP1   = 2,
   RM_LINE_TP2   = 3,
   RM_LINE_ENTRY = 4
};

// 按下鼠标时保留原挂单快照，松开后与服务器重新核对，避免误改另一张单。
struct PendingView
{
   ulong ticket;
   ENUM_ORDER_TYPE type;
   double entry, sl;
   double tp;             // 服务器止盈：分批时是 TP2，全平时是 TP1
   double tp1;            // 第一目标：分批时由 EA 监控，不能用服务器 TP 替代
   double volume;         // 修改挂单价格不会重新计算或改变这张单的手数
   bool partial;
   ENUM_ORDER_TYPE_TIME timeType;
   datetime expiry;
};

#endif // RM_CORE_TYPES_MQH
