// 每张图表各有一份运行状态；g_ 不是跨图表共享的终端全局变量。
#ifndef RM_CORE_STATE_MQH
#define RM_CORE_STATE_MQH

// 新单参数。开仓或挂单后，执行计划改从 TradeRecords 的按单记录读取。
double g_riskPercent     = 1.0;    // 当前风险百分比，可用面板 +/- 调整
TrailMode g_trailMode = FIXED_TP2;
double g_trailR = 1.0;
bool g_trailPending = false;
ulong g_trailTicket = 0; // 0 表示调整新单
bool   g_partialEnable   = true;
double g_tp1ClosePercent = 50.0;
bool   g_moveBE          = true;
int    g_pendingExpiry   = 0;      // 新单默认：0 一直有效，1/2/3/4 分别为 15 分钟、1 小时、4 小时、当天
uint   g_lastTradeMs     = 0;      // 上次点击下单的时间，用来防止连点重复开仓

// 图表与订单绑定。拖动预览期间，这些价格可能暂时不同于服务器价格。
string g_symbol          = "";     // 切换品种时 _Symbol 可能已变化，保存状态要用原品种
bool   g_cancelIfTpHit   = true;   // 作用于本品种已有的 EA 挂单
double g_slPrice         = 0.0;    // 止损线价格
double g_tp1Price        = 0.0;    // 第一止盈线价格
double g_tp2Price        = 0.0;    // 第二止盈线价格
double g_entryPrice      = 0.0;    // 空仓时规划挂单；单笔持仓时只显示实际开仓价
bool   g_entryLocked     = false;  // 当前品种有持仓，包括尚未接管的手工单
ulong  g_entryTicket     = 0;      // 只有一笔持仓时才有唯一的入场价
PendingView g_pending;
ulong  g_draftBesides    = 0;      // 规划另一张挂单时，暂不绑定原挂单

// 面板显示与生命周期。刷新按钮时记住当前单号，点击时再核对。
string g_displayedBEKey  = "";     // 面板上次显示的保本目标，防止点击时误改另一单
bool   g_displayedBE     = false;
ulong  g_displayedExpiryTicket = 0; // 面板上次显示的有效时间目标，0 表示只改新单默认值
string g_status          = "就绪：拖动 SL 线，然后点击 Buy 或 Sell";
bool   g_statusAlert     = false;
string g_lastAlert       = "";     // 避免同一句话反复弹窗
bool   g_panelReady      = false;  // 面板是否已经创建完成
bool   g_removing        = false;  // 正在关闭 EA，避免删除对象时重复进入
bool   g_objectsReady    = false;  // 画完对象后才响应删除，避免切换周期时误卸载
bool   g_panelCollapsed  = false;

// 拖动只在当前图表生效。松手或卸载时必须恢复原生操作权限。
TradeLineId g_dragging   = RM_LINE_NONE;
int    g_dragStartY      = 0;
int    g_grabOffsetY     = 0;      // 从色块边缘抓起时保持相对偏移，避免价格跳变
bool   g_dragMoved       = false;
bool   g_restoreLevelDrag = false; // 只恢复由本 EA 关闭的 MT5 原生交易线拖动
bool   g_mouseScroll     = true;   // 记住图表原来能不能用鼠标拖动翻页
bool   g_leftWasDown     = false;  // 上一帧鼠标左键是否按下，用来判断“刚刚按下”
int    g_mouseX          = 0;      // 最近一次鼠标位置，滚轮事件里要用
int    g_mouseY          = 0;
int    g_savedScale      = 2;      // 滚轮前的图表缩放，用来挡住图表跟着缩放
bool   g_hoverPanel      = false;

#endif // RM_CORE_STATE_MQH
