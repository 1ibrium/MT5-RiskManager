//+------------------------------------------------------------------+
//|                                                 RiskManager.mq5  |
//|  MT5 风险管家 EA                                                  |
//|                                                                  |
//|  这个 EA 不自动找买卖点，只帮你做四件事：                          |
//|  1. 按账户净值的固定百分比计算风险金额                            |
//|  2. 让你在图表上拖动 SL / TP 线                                   |
//|  3. 根据止损距离实时算出手数                                      |
//|  4. 点击 BUY / SELL 后，按算好的手数下单                          |
//|                                                                  |
//|  另外支持部分止盈：价格到达 TP1 时先平掉一部分仓位，               |
//|  可选把剩余仓位的止损推到开仓价（保本），剩下的仓位交给 TP2。     |
//|                                                                  |
//|  使用前请先看同目录 README.md。建议先在模拟盘练习。               |
//+------------------------------------------------------------------+

#property copyright   "Risk Manager, MIT License"
#property link        ""
#property version     "1.20"
#property description "按账户净值百分比计算手数。拖动止损线后实时更新手数，点击 Buy / Sell 下单。"
#property description "支持 TP1 部分平仓，剩余仓位可推到保本，再由 TP2 离场。"

// PREFIX：本 EA 画在图表上的所有对象，名字都以 RM_ 开头。
// 卸载 EA 时，就按这个前缀把线、按钮、面板一起删掉，避免图表上留下垃圾。
#define PREFIX          "RM_"

// 下面这些数字控制左上角面板的位置和大小，单位是像素。
#define PANEL_X         12     // 面板左边距
#define PANEL_Y         28     // 面板上边距
#define PANEL_W         268    // 面板宽度
#define PANEL_H         498    // 面板高度
#define ROW_H           22     // 面板里每一行文字的高度

//+------------------------------------------------------------------+
//| 输入参数：把 EA 拖到图表上时，可以在“输入”页修改。                 |
//| input 变量在 EA 运行期间只读，图表上的按钮改的是下面的 g_ 变量。   |
//+------------------------------------------------------------------+
input group "交易"
input ulong  InpMagic            = 20261220;   // Magic Number：用来识别“这是本 EA 开的单”
input int    InpSlippage         = 30;         // 允许的滑点，单位是 point（点）
input int    InpMaxSpreadPoints  = 0;          // 点差超过这个值就拒绝下单；0 表示不限制
input double InpCommissionPerLot = 0.0;        // 每手来回佣金，会算进风险里；没有佣金就填 0
input string InpComment          = "RM";       // 订单注释，会出现在 MT5 的交易列表里
input int    InpPendingExpiry    = 0;          // 挂单有效时间：0一直有效 1=15分钟 2=1小时 3=4小时 4=当天

input group "风险"
input double InpRiskPercent      = 1.0;        // 默认风险：净值的百分之几
input double InpMinRiskPercent   = 0.1;        // 面板上能调到的最小风险
input double InpMaxRiskPercent   = 5.0;        // 面板上能调到的最大风险
input double InpRiskStep         = 0.1;        // 每点一次 + / -，风险变化多少

input group "部分止盈"
input bool   InpPartialEnable    = true;       // 启动时是否默认打开部分止盈
input double InpTP1ClosePercent  = 50.0;       // 到达 TP1 时，先平掉总手数的百分之几
input bool   InpMoveBEAfterTP1   = true;       // TP1 成交后，是否把剩余仓位止损推到开仓价
input int    InpBEOffsetPoints   = 0;          // 保本时额外偏移多少点，用来覆盖一点手续费

//+------------------------------------------------------------------+
//| 全局变量：EA 运行过程中会变化的状态。                              |
//| 名字前面加 g_，是为了和 input 参数区分开。                         |
//+------------------------------------------------------------------+
double g_riskPercent     = 1.0;    // 当前风险百分比，可用面板 +/- 调整
double g_slPrice         = 0.0;    // 止损线价格
double g_tp1Price        = 0.0;    // 第一止盈线价格
double g_tp2Price        = 0.0;    // 第二止盈线价格
double g_entryPrice      = 0.0;    // 入场线价格。贴着现价时走市价，拖离现价后用来挂单
bool   g_partialEnable   = true;   // 当前是否启用部分止盈
double g_tp1ClosePercent = 50.0;   // 当前 TP1 平仓比例
bool   g_moveBE          = true;   // 当前是否在 TP1 后推保本
string g_status          = "就绪：拖动 SL 线，然后点击 Buy 或 Sell";
uint   g_lastTradeMs     = 0;      // 上次点击下单的时间，用来防止连点重复开仓
bool   g_panelReady      = false;  // 面板是否已经创建完成
bool   g_removing        = false;  // 正在关闭 EA，避免删除对象时重复进入
int    g_dragging        = 0;      // 正在拖哪条线：0无 1=SL 2=TP1 3=TP2
bool   g_mouseScroll     = true;   // 记住图表原来能不能用鼠标拖动翻页
bool   g_leftWasDown     = false;  // 上一帧鼠标左键是否按下，用来判断“刚刚按下”
string g_symbol          = "";     // 当前这轮 EA 绑定的品种。换品种时 _Symbol 可能已经变了，保存状态必须用这个
int    g_pendingExpiry   = 0;      // 挂单有效时间档位：0一直 1=15分钟 2=1小时 3=4小时 4=当天
bool   g_panelCollapsed  = false;  // 面板是否收起
int    g_mouseX          = 0;      // 最近一次鼠标位置，滚轮事件里要用
int    g_mouseY          = 0;
int    g_savedScale      = 2;      // 滚轮前的图表缩放，用来挡住图表跟着缩放
bool   g_hoverPanel      = false;
bool   g_objectsReady    = false;  // OnInit 画完对象后才允许“删对象就卸载”，避免启动清理时自己把自己卸掉

//+------------------------------------------------------------------+
//| 小工具函数                                                        |
//+------------------------------------------------------------------+

// 给对象名加上统一前缀。例如 Obj("SL") 得到 "RM_SL"。
string Obj(const string name) { return PREFIX + name; }

// 图表级全局变量的名字。
// MT5 的 GlobalVariable 会保存在终端里，关掉 EA 再打开还能记住上次的线和风险。
// 名字里带上 ChartID 和品种，避免两个图表互相覆盖。
string StateSymbol()
{
   if(g_symbol != "")
      return g_symbol;
   return _Symbol;
}

string ChartKey(const string key)
{
   return "RM." + IntegerToString(ChartID()) + "." + StateSymbol() + "." + key;
}

// 判断一条线的价格是否还属于当前品种。
// 例如黄金的 3660 拿到原油图表上，就明显不是这个品种的线。
bool LineFitsMarket(const double price)
{
   double bid = BidPrice();
   if(price <= 0.0 || bid <= 0.0)
      return false;
   return (price >= bid * 0.5 && price <= bid * 1.5);
}

// 如果保存下来的线明显不属于当前品种，就丢掉，后面按新价格重画。
void ResetLinesIfSymbolMismatch()
{
   if(LineFitsMarket(g_slPrice) && LineFitsMarket(g_tp1Price) && LineFitsMarket(g_tp2Price)
      && (g_entryPrice <= 0.0 || LineFitsMarket(g_entryPrice)))
      return;

   g_slPrice = 0.0;
   g_tp1Price = 0.0;
   g_tp2Price = 0.0;
   g_entryPrice = 0.0;
}

// 某一笔持仓自己的记录名，例如这张单的 TP1、是否已经部分平仓。
string TicketKey(const ulong ticket, const string field)
{
   return "RM.T." + IntegerToString((long)ticket) + "." + field;
}

// Bid = 卖出价，你平多单、开空单时用它。
double BidPrice() { return SymbolInfoDouble(_Symbol, SYMBOL_BID); }

// Ask = 买入价，你平空单、开多单时用它。Ask 通常比 Bid 高，差价就是点差。
double AskPrice() { return SymbolInfoDouble(_Symbol, SYMBOL_ASK); }

// 手数要显示几位小数。例如步长 0.01 就是 2 位，步长 0.1 就是 1 位。
int VolumeDigits()
{
   double step = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   int digits = 0;
   while(digits < 8 && MathAbs(step - MathRound(step)) > 1e-8)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

// 该品种价格跳动的最小单位。大多数外汇是 Point，有的品种 tick size 更大。
double TickSize()
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      tick = _Point;
   return tick;
}

// 把价格对齐到该品种允许的最小跳动，并保留正确的小数位。
double NormalizePrice(const double price)
{
   double tick = TickSize();
   return NormalizeDouble(MathRound(price / tick) * tick, _Digits);
}

// 把手数向下取整到合法步长。
// 故意向下取，而不是四舍五入，是为了避免实际风险超过你设定的百分比。
// 如果算出来比最小手数还小，返回 0，表示这笔交易做不了。
double NormalizeVolumeDown(double volume)
{
   double vmin  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);
   double vmax  = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX);
   double vstep = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP);
   if(vstep <= 0.0)
      vstep = 0.01;

   volume = MathFloor(volume / vstep + 1e-8) * vstep;
   if(volume > vmax)
      volume = vmax;
   if(volume < vmin)
      return 0.0;
   return NormalizeDouble(volume, VolumeDigits());
}

// 把风险限制在 0.1% ~ 5% 之间，并按 0.1% 一档对齐。
double ClampRisk(const double value)
{
   double v = MathRound(value * 10.0) / 10.0;
   double minRisk = MathMax(InpMinRiskPercent, 0.1);
   if(v < minRisk)
      v = minRisk;
   if(v > InpMaxRiskPercent)
      v = InpMaxRiskPercent;
   return NormalizeDouble(v, 1);
}

// TP1 平仓比例限制在 10% ~ 90%。
// 不做到 100%，是因为 100% 就不是“部分止盈”，而是全部平仓。
double ClampPercent(const double value)
{
   double v = value;
   if(v < 10.0)
      v = 10.0;
   if(v > 90.0)
      v = 90.0;
   return NormalizeDouble(v, 0);
}

// 把当前面板状态存进 MT5 全局变量，换周期、重启 EA 后还能恢复。
void SaveState()
{
   GlobalVariableSet(ChartKey("RISK"), g_riskPercent);
   GlobalVariableSet(ChartKey("SL"), g_slPrice);
   GlobalVariableSet(ChartKey("TP1"), g_tp1Price);
   GlobalVariableSet(ChartKey("TP2"), g_tp2Price);
   GlobalVariableSet(ChartKey("ENTRY"), g_entryPrice);
   GlobalVariableSet(ChartKey("PARTIAL"), g_partialEnable ? 1.0 : 0.0);
   GlobalVariableSet(ChartKey("PCT"), g_tp1ClosePercent);
   GlobalVariableSet(ChartKey("BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(ChartKey("EXPIRY"), g_pendingExpiry);
   GlobalVariableSet(ChartKey("FOLD"), g_panelCollapsed ? 1.0 : 0.0);
}

// 启动时读取上次保存的状态。如果是第一次运行，就用 input 里的默认值。
void LoadState()
{
   g_riskPercent     = ClampRisk(InpRiskPercent);
   g_partialEnable   = InpPartialEnable;
   g_tp1ClosePercent = ClampPercent(InpTP1ClosePercent);
   g_moveBE          = InpMoveBEAfterTP1;
   g_pendingExpiry   = InpPendingExpiry;
   if(g_pendingExpiry < 0 || g_pendingExpiry > 4)
      g_pendingExpiry = 0;

   if(GlobalVariableCheck(ChartKey("RISK")))
      g_riskPercent = ClampRisk(GlobalVariableGet(ChartKey("RISK")));
   if(GlobalVariableCheck(ChartKey("PARTIAL")))
      g_partialEnable = (GlobalVariableGet(ChartKey("PARTIAL")) > 0.5);
   if(GlobalVariableCheck(ChartKey("PCT")))
      g_tp1ClosePercent = ClampPercent(GlobalVariableGet(ChartKey("PCT")));
   if(GlobalVariableCheck(ChartKey("BE")))
      g_moveBE = (GlobalVariableGet(ChartKey("BE")) > 0.5);
   if(GlobalVariableCheck(ChartKey("SL")))
      g_slPrice = GlobalVariableGet(ChartKey("SL"));
   if(GlobalVariableCheck(ChartKey("TP1")))
      g_tp1Price = GlobalVariableGet(ChartKey("TP1"));
   if(GlobalVariableCheck(ChartKey("TP2")))
      g_tp2Price = GlobalVariableGet(ChartKey("TP2"));
   if(GlobalVariableCheck(ChartKey("ENTRY")))
      g_entryPrice = GlobalVariableGet(ChartKey("ENTRY"));
   if(GlobalVariableCheck(ChartKey("EXPIRY")))
   {
      g_pendingExpiry = (int)GlobalVariableGet(ChartKey("EXPIRY"));
      if(g_pendingExpiry < 0 || g_pendingExpiry > 4)
         g_pendingExpiry = 0;
   }
   if(GlobalVariableCheck(ChartKey("FOLD")))
      g_panelCollapsed = (GlobalVariableGet(ChartKey("FOLD")) > 0.5);
}

// 删除本 EA 画出来的全部图表对象。
// ObjectsDeleteAll 会按名字前缀一次性删掉 RM_ 开头的面板、按钮和线。
void DeleteByPrefix()
{
   ObjectsDeleteAll(0, PREFIX);
   ChartRedraw(0);
}

// 关掉面板并卸载 EA。Ctrl+B 里删掉任意 RM_ 对象，或点面板上的「关闭」，都会走到这里。
void RemoveUiAndExpert()
{
   if(g_removing)
      return;
   g_removing = true;
   EventKillTimer();
   DeleteByPrefix();
   ExpertRemove();
}

//+------------------------------------------------------------------+
//| 图表上的水平线：SL / TP1 / TP2 / 现价                             |
//+------------------------------------------------------------------+

// 创建或更新一条水平线。
// selectable=true 的线可以用鼠标拖动；现价线不允许拖。
void CreateHLine(const string name, const double price, const color clr, const string text, const bool selectable)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);

   ObjectSetDouble(0, name, OBJPROP_PRICE, price);                 // 线的价格
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);                  // 颜色
   ObjectSetInteger(0, name, OBJPROP_STYLE, selectable ? STYLE_SOLID : STYLE_DOT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);                    // 线保持细线，拖动改由右侧操作块完成
   ObjectSetInteger(0, name, OBJPROP_BACK, false);                 // 画在 K 线前面，方便拖
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);           // 线本身不拖，避免碰到线就被拽走
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 5);
   ObjectSetString(0, name, OBJPROP_TEXT, text);                   // 线上显示的文字
   ObjectSetString(0, name, OBJPROP_TOOLTIP, text);
}

// 如果还没有保存过线的位置，就按当前价格自动放一组默认线。
// 默认止损大约是价格的 0.2%，TP1 约 1.5 倍止损距离，TP2 约 2.5 倍。
void EnsureDefaultLines()
{
   double bid = BidPrice();
   if(bid <= 0.0)
      return;

   double dist = bid * 0.002;
   double minDist = MathMax(TickSize() * 20.0, _Point * 20.0);
   if(dist < minDist)
      dist = minDist;
   dist = NormalizePrice(dist);
   if(dist <= 0.0)
      dist = minDist;

   if(g_slPrice <= 0.0)
      g_slPrice = NormalizePrice(bid - dist);
   if(g_tp1Price <= 0.0)
      g_tp1Price = NormalizePrice(bid + dist * 1.5);
   if(g_tp2Price <= 0.0)
      g_tp2Price = NormalizePrice(bid + dist * 2.5);
   if(g_entryPrice <= 0.0)
      g_entryPrice = NormalizePrice(bid);

   g_slPrice    = NormalizePrice(g_slPrice);
   g_tp1Price   = NormalizePrice(g_tp1Price);
   g_tp2Price   = NormalizePrice(g_tp2Price);
   g_entryPrice = NormalizePrice(g_entryPrice);
}

void UpdateDragHandles();

// 把 4 条线画到图表上。
void DrawTradeLines()
{
   EnsureDefaultLines();
   CreateHLine(Obj("SL"), g_slPrice, clrTomato, "SL", true);
   CreateHLine(Obj("TP1"), g_tp1Price, clrLimeGreen, "TP1", true);
   CreateHLine(Obj("TP2"), g_tp2Price, clrDodgerBlue, "TP2", true);
   CreateHLine(Obj("ENTRY"), g_entryPrice, clrGold, "入场", true);
   UpdateDragHandles();
}

// 小周期里默认止损可能超出当前屏幕。重置时把线收进可见价格范围。
void FitLinesIntoView()
{
   double pmax = ChartGetDouble(0, CHART_PRICE_MAX);
   double pmin = ChartGetDouble(0, CHART_PRICE_MIN);
   double bid = BidPrice();
   if(pmax <= pmin || bid <= 0.0)
      return;

   double margin = (pmax - pmin) * 0.08;
   double top = pmax - margin;
   double bot = pmin + margin;
   if(top <= bot)
      return;

   double maxUp = top - bid;
   double maxDn = bid - bot;
   if(maxUp <= TickSize() || maxDn <= TickSize())
      return;

   double slDist = MathAbs(bid - g_slPrice);
   double tpDist = MathMax(MathAbs(g_tp1Price - bid), MathAbs(g_tp2Price - bid));
   bool longSide = (g_slPrice < bid);

   if(longSide)
   {
      if(slDist > maxDn)
         slDist = maxDn;
      if(tpDist > maxUp)
         tpDist = maxUp;
   }
   else
   {
      if(slDist > maxUp)
         slDist = maxUp;
      if(tpDist > maxDn)
         tpDist = maxDn;
   }

   if(slDist < TickSize() * 5.0)
      slDist = TickSize() * 5.0;
   if(tpDist < slDist * 1.2)
      tpDist = slDist * 1.2;

   g_entryPrice = NormalizePrice(bid);
   if(longSide)
   {
      g_slPrice = NormalizePrice(bid - slDist);
      g_tp1Price = NormalizePrice(bid + tpDist * 0.6);
      g_tp2Price = NormalizePrice(bid + tpDist);
   }
   else
   {
      g_slPrice = NormalizePrice(bid + slDist);
      g_tp1Price = NormalizePrice(bid - tpDist * 0.6);
      g_tp2Price = NormalizePrice(bid - tpDist);
   }
}

// 把内存里的价格写回图表线。自动翻转 TP 方向后需要调用。
void ApplyLinePrices()
{
   if(ObjectFind(0, Obj("SL")) >= 0)
      ObjectSetDouble(0, Obj("SL"), OBJPROP_PRICE, g_slPrice);
   if(ObjectFind(0, Obj("TP1")) >= 0)
      ObjectSetDouble(0, Obj("TP1"), OBJPROP_PRICE, g_tp1Price);
   if(ObjectFind(0, Obj("TP2")) >= 0)
      ObjectSetDouble(0, Obj("TP2"), OBJPROP_PRICE, g_tp2Price);
   if(ObjectFind(0, Obj("ENTRY")) >= 0)
      ObjectSetDouble(0, Obj("ENTRY"), OBJPROP_PRICE, g_entryPrice);
}

// 当你把 SL 从价格下方拖到上方，说明你准备做空。
// 这时如果 TP 还在价格上方，就自动翻到下方，免得你再手动拖两条线。
// 如果你已经把 TP 放到了正确一侧，这里不会强行改你的位置。
void AlignTargetsToSL()
{
   double bid = BidPrice();
   double ask = AskPrice();
   double dist = MathAbs(bid - g_slPrice);
   if(dist <= 0.0)
      return;

   if(g_slPrice < bid)   // SL 在价格下方：这是做多布局
   {
      if(g_tp1Price <= ask)
         g_tp1Price = NormalizePrice(ask + dist * 1.5);
      if(g_tp2Price <= g_tp1Price)
         g_tp2Price = NormalizePrice(ask + dist * 2.5);
   }
   else if(g_slPrice > ask)   // SL 在价格上方：这是做空布局
   {
      if(g_tp1Price >= bid)
         g_tp1Price = NormalizePrice(bid - dist * 1.5);
      if(g_tp2Price >= g_tp1Price || g_tp2Price <= 0.0)
         g_tp2Price = NormalizePrice(bid - dist * 2.5);
   }
}

// 从图表上读回线的价格。这里只读取，不写回。
// 如果刷新时把价格写回图表，正在拖的线会被 EA 拽回去，看起来就像拖不动。
void SyncLinesFromChart()
{
   if(ObjectFind(0, Obj("SL")) >= 0)
      g_slPrice = NormalizePrice(ObjectGetDouble(0, Obj("SL"), OBJPROP_PRICE));
   if(ObjectFind(0, Obj("TP1")) >= 0)
      g_tp1Price = NormalizePrice(ObjectGetDouble(0, Obj("TP1"), OBJPROP_PRICE));
   if(ObjectFind(0, Obj("TP2")) >= 0)
      g_tp2Price = NormalizePrice(ObjectGetDouble(0, Obj("TP2"), OBJPROP_PRICE));
   if(ObjectFind(0, Obj("ENTRY")) >= 0)
      g_entryPrice = NormalizePrice(ObjectGetDouble(0, Obj("ENTRY"), OBJPROP_PRICE));
}

// 把价格换成图表上的 Y 像素，用来判断鼠标有没有靠近某条线。
int PriceToY(const double price)
{
   int x = 0;
   int y = 0;
   datetime t = TimeCurrent();
   if(!ChartTimePriceToXY(0, 0, t, price, x, y))
      return -1;
   return y;
}

// 把鼠标的 Y 像素换成价格。
bool YToPrice(const int y, double &price)
{
   int subWindow = 0;
   datetime t = 0;
   int x = 0;
   return ChartXYToTimePrice(0, x, y, subWindow, t, price);
}

// 鼠标是否点在左上角面板上。点面板时不要开始拖线。
int PanelHeight()
{
   return g_panelCollapsed ? 118 : PANEL_H;
}

bool MouseOnPanel(const int x, const int y)
{
   return (x >= PANEL_X && x <= PANEL_X + PANEL_W && y >= PANEL_Y && y <= PANEL_Y + PanelHeight());
}

bool PointInRect(const int x, const int y, const int left, const int top, const int w, const int h)
{
   return (x >= left && x <= left + w && y >= top && y <= top + h);
}

bool MouseOnRiskZone(const int x, const int y)
{
   if(g_panelCollapsed)
      return PointInRect(x, y, PANEL_X, PANEL_Y + 28, PANEL_W, 24);
   return PointInRect(x, y, PANEL_X, PANEL_Y + 50, PANEL_W, 24);
}

bool MouseOnPendingZone(const int x, const int y)
{
   if(g_panelCollapsed)
      return PointInRect(x, y, PANEL_X + 12, PANEL_Y + 54, 244, 28);
   if(PointInRect(x, y, PANEL_X, PANEL_Y + 186, PANEL_W, 24))
      return true;   // 挂单盈亏比
   if(PointInRect(x, y, PANEL_X + 12, PANEL_Y + 294, 244, 26))
      return true;   // 挂单按钮
   if(PointInRect(x, y, PANEL_X + 12, PANEL_Y + 352, 244, 24))
      return true;   // 有效时间
   return false;
}

void ShowPanelObject(const string suffix, const bool visible)
{
   string name = Obj(suffix);
   if(ObjectFind(0, name) < 0)
      return;
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
}

void MovePanelObject(const string suffix, const int x, const int y)
{
   string name = Obj(suffix);
   if(ObjectFind(0, name) < 0)
      return;
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
}

// 收起时只留标题、风险、买卖和挂单；展开时恢复完整面板。
void ApplyPanelMode()
{
   string extras[] =
   {
      "L_EQ","V_EQ","L_MONEY","V_MONEY","L_SL","V_SL","L_DIST","V_DIST",
      "L_BUYLOT","V_BUYLOT","L_SELLLOT","V_SELLLOT","L_RR","V_RR","L_PENDRR","V_PENDRR",
      "L_SPREAD","V_SPREAD","RISK_DN","RISK_UP","R2","EXPIRY",
      "PARTIAL","BE","PCT_DN","V_PCT","PCT_UP","RESET","CLOSE","ADOPT"
   };

   ObjectSetInteger(0, Obj("BG"), OBJPROP_YSIZE, PanelHeight());
   ObjectSetString(0, Obj("FOLD"), OBJPROP_TEXT, g_panelCollapsed ? "展开" : "收起");

   for(int i = 0; i < ArraySize(extras); i++)
      ShowPanelObject(extras[i], !g_panelCollapsed);

   ShowPanelObject("L_RISK", true);
   ShowPanelObject("V_RISK", true);
   ShowPanelObject("BUY", true);
   ShowPanelObject("SELL", true);
   ShowPanelObject("PENDING", true);
   ShowPanelObject("STATUS", true);

   if(g_panelCollapsed)
   {
      MovePanelObject("L_RISK", PANEL_X + 12, PANEL_Y + 30);
      MovePanelObject("V_RISK", PANEL_X + 70, PANEL_Y + 30);
      MovePanelObject("BUY", PANEL_X + 12, PANEL_Y + 54);
      MovePanelObject("SELL", PANEL_X + 92, PANEL_Y + 54);
      MovePanelObject("PENDING", PANEL_X + 172, PANEL_Y + 54);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_XSIZE, 74);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_XSIZE, 74);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_XSIZE, 84);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_YSIZE, 26);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_YSIZE, 26);
      MovePanelObject("STATUS", PANEL_X + 12, PANEL_Y + 86);
   }
   else
   {
      MovePanelObject("L_RISK", PANEL_X + 12, PANEL_Y + 54);
      MovePanelObject("V_RISK", PANEL_X + 148, PANEL_Y + 54);
      MovePanelObject("BUY", PANEL_X + 12, PANEL_Y + 258);
      MovePanelObject("SELL", PANEL_X + 138, PANEL_Y + 258);
      MovePanelObject("PENDING", PANEL_X + 12, PANEL_Y + 294);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_XSIZE, 118);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_XSIZE, 118);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_XSIZE, 244);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_YSIZE, 32);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_YSIZE, 32);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_YSIZE, 26);
      MovePanelObject("STATUS", PANEL_X + 12, PANEL_Y + 468);
   }
}

void RememberChartScale()
{
   g_savedScale = (int)ChartGetInteger(0, CHART_SCALE);
}

void RestoreChartScale()
{
   ChartSetInteger(0, CHART_SCALE, g_savedScale);
   ChartRedraw(0);
}

void HandlePanelWheel(const int delta)
{
   if(!MouseOnPanel(g_mouseX, g_mouseY))
      return;

   // 鼠标在面板上滚轮时，先把图表缩放恢复回去，避免滚轮传到图表。
   RestoreChartScale();

   int steps = delta / 120;
   if(steps == 0)
      steps = (delta > 0 ? 1 : -1);

   if(MouseOnRiskZone(g_mouseX, g_mouseY))
   {
      g_riskPercent = ClampRisk(g_riskPercent + steps * 0.1);
      SaveState();
      UpdatePanel();
      RestoreChartScale();
      return;
   }

   if(MouseOnPendingZone(g_mouseX, g_mouseY))
   {
      g_pendingExpiry += (steps > 0 ? 1 : -1);
      if(g_pendingExpiry > 4)
         g_pendingExpiry = 4;
      if(g_pendingExpiry < 0)
         g_pendingExpiry = 0;
      SaveState();
      UpdatePanel();
      RestoreChartScale();
   }
}

int HandleX()
{
   int width = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int x = width - 70;
   if(x < PANEL_X + PANEL_W + 8)
      x = PANEL_X + PANEL_W + 8;
   return x;
}

void UpdateDragHandle(const string name, const double price, const color clr, const string text)
{
   string obj = Obj(name);
   int y = PriceToY(price);
   if(y < 0)
      return;

   if(ObjectFind(0, obj) < 0)
      ObjectCreate(0, obj, OBJ_BUTTON, 0, 0, 0);

   ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, HandleX());
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y - 9);
   ObjectSetInteger(0, obj, OBJPROP_XSIZE, 54);
   ObjectSetInteger(0, obj, OBJPROP_YSIZE, 18);
   ObjectSetInteger(0, obj, OBJPROP_BGCOLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clrBlack);
   ObjectSetInteger(0, obj, OBJPROP_BORDER_COLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, obj, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
   ObjectSetInteger(0, obj, OBJPROP_STATE, false);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, obj, OBJPROP_ZORDER, 15);
}

void UpdateDragHandles()
{
   UpdateDragHandle("SLH", g_slPrice, clrTomato, "SL");
   UpdateDragHandle("TP1H", g_tp1Price, clrLimeGreen, "TP1");
   UpdateDragHandle("TP2H", g_tp2Price, clrDodgerBlue, "TP2");
   UpdateDragHandle("ENTRYH", g_entryPrice, clrGold, "入场");
}

bool PointOnHandle(const int mouseX, const int mouseY, const double price)
{
   int y = PriceToY(price);
   if(y < 0)
      return false;
   int x = HandleX();
   return (mouseX >= x && mouseX <= x + 54 && mouseY >= y - 9 && mouseY <= y + 9);
}

// 只有点在右侧操作块上才开始拖。返回 1=SL，2=TP1，3=TP2，4=入场，0=没点中。
int HitTestHandle(const int mouseX, const int mouseY)
{
   int best = 0;
   int bestDist = 100000;
   double prices[4];
   prices[0] = g_slPrice;
   prices[1] = g_tp1Price;
   prices[2] = g_tp2Price;
   prices[3] = g_entryPrice;

   for(int i = 0; i < 4; i++)
   {
      if(!PointOnHandle(mouseX, mouseY, prices[i]))
         continue;
      int y = PriceToY(prices[i]);
      int d = MathAbs(mouseY - y);
      if(d < bestDist)
      {
         bestDist = d;
         best = i + 1;
      }
   }
   return best;
}

// 鼠标靠近哪条线。返回 1=SL，2=TP1，3=TP2，0=都没靠近。
int HitTestLine(const int mouseY)
{
   int best = 0;
   int bestDist = 12;   // 上下 12 像素内都算抓住了这条线
   int ySL  = PriceToY(g_slPrice);
   int yTP1 = PriceToY(g_tp1Price);
   int yTP2 = PriceToY(g_tp2Price);
   int yEntry = PriceToY(g_entryPrice);

   if(ySL >= 0)
   {
      int d = MathAbs(mouseY - ySL);
      if(d <= bestDist)
      {
         bestDist = d;
         best = 1;
      }
   }
   if(yTP1 >= 0)
   {
      int d = MathAbs(mouseY - yTP1);
      if(d <= bestDist)
      {
         bestDist = d;
         best = 2;
      }
   }
   if(yTP2 >= 0)
   {
      int d = MathAbs(mouseY - yTP2);
      if(d <= bestDist)
      {
         bestDist = d;
         best = 3;
      }
   }
   if(yEntry >= 0)
   {
      int d = MathAbs(mouseY - yEntry);
      if(d <= bestDist)
      {
         bestDist = d;
         best = 4;
      }
   }
   return best;
}

string DragLineName(const int dragId)
{
   if(dragId == 1)
      return Obj("SL");
   if(dragId == 2)
      return Obj("TP1");
   if(dragId == 4)
      return Obj("ENTRY");
   return Obj("TP2");
}

// 开始拖线：暂时关掉“拖图表翻页”，否则鼠标一动图表就跟着跑。
void BeginDrag(const int dragId)
{
   g_dragging = dragId;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
}

// 拖动过程中，让线跟着鼠标的 Y 位置走。
void MoveDraggedLine(const int mouseY)
{
   if(g_dragging == 0)
      return;

   double price = 0.0;
   if(!YToPrice(mouseY, price))
      return;

   price = NormalizePrice(price);
   ObjectSetDouble(0, DragLineName(g_dragging), OBJPROP_PRICE, price);
   UpdateDragHandles();

   if(g_dragging == 1)
      g_slPrice = price;
   else if(g_dragging == 2)
      g_tp1Price = price;
   else if(g_dragging == 4)
      g_entryPrice = price;
   else
      g_tp2Price = price;
}

// 松开鼠标后结束拖动，恢复图表翻页。
// 如果刚拖的是 SL，并且买卖方向变了，再自动把 TP 翻到正确一侧。
void EndDrag()
{
   if(g_dragging == 0)
      return;

   int finished = g_dragging;
   g_dragging = 0;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);

   SyncLinesFromChart();
   if(finished == 1)
   {
      AlignTargetsToSL();
      ApplyLinePrices();
   }
   if(finished != 4)
      ApplyLinesToManagedPositions();
   SaveState();
   UpdatePanel();
}

//+------------------------------------------------------------------+
//| 左上角面板：背景、文字、按钮                                      |
//| MT5 没有现成的“窗口控件”，面板是用图表对象拼出来的。               |
//+------------------------------------------------------------------+

// 画一个矩形标签，当作面板背景。
void RectLabel(const string name, const int x, const int y, const int w, const int h, const color bg, const color border)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);            // 必须可选，Ctrl+B 对象列表才会显示
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 10);   // 数字越大越靠前，避免被 K 线挡住
}

// 画一行文字。
void TextLabel(const string name, const int x, const int y, const string text, const color clr, const int size, const string font = "Microsoft YaHei")
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 11);
}

// 画一个按钮。点击后 MT5 会发出 CHARTEVENT_OBJECT_CLICK 事件。
void Button(const string name, const int x, const int y, const int w, const int h, const string text, const color bg, const color fg)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);
   ObjectSetString(0, name, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 20);
}

// 更新某一行文字。clrNONE 表示只改文字，不改颜色。
void SetLabel(const string name, const string text, const color clr = clrNONE)
{
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   if(clr != clrNONE)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

// 第一次把整个面板画出来。之后刷新数字时只改文字，不重建对象。
void CreatePanel()
{
   RectLabel(Obj("BG"), PANEL_X, PANEL_Y, PANEL_W, PANEL_H, C'18,22,30', C'70,82,104');
   ObjectSetString(0, Obj("BG"), OBJPROP_TEXT, "Risk Manager 面板");
   TextLabel(Obj("TITLE"), PANEL_X + 12, PANEL_Y + 8, "RISK MANAGER", clrWhite, 12);
   Button(Obj("FOLD"), PANEL_X + 158, PANEL_Y + 6, 46, 18, "收起", C'40,48,64', clrWhite);
   Button(Obj("EXIT"), PANEL_X + 210, PANEL_Y + 6, 46, 18, "关闭", C'70,54,28', clrWhite);

   int y = PANEL_Y + 32;
   TextLabel(Obj("L_EQ"), PANEL_X + 12, y, "净值", clrSilver, 9);
   TextLabel(Obj("V_EQ"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_RISK"), PANEL_X + 12, y, "风险 %", clrSilver, 9);
   TextLabel(Obj("V_RISK"), PANEL_X + 148, y, "-", clrGold, 10);
   y += ROW_H;
   TextLabel(Obj("L_MONEY"), PANEL_X + 12, y, "风险金额", clrSilver, 9);
   TextLabel(Obj("V_MONEY"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_SL"), PANEL_X + 12, y, "止损价", clrSilver, 9);
   TextLabel(Obj("V_SL"), PANEL_X + 118, y, "-", clrTomato, 9);
   y += ROW_H;
   TextLabel(Obj("L_DIST"), PANEL_X + 12, y, "止损距离", clrSilver, 9);
   TextLabel(Obj("V_DIST"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_BUYLOT"), PANEL_X + 12, y, "Buy 手数", clrSilver, 9);
   TextLabel(Obj("V_BUYLOT"), PANEL_X + 118, y, "-", clrLimeGreen, 10);
   y += ROW_H;
   TextLabel(Obj("L_SELLLOT"), PANEL_X + 12, y, "Sell 手数", clrSilver, 9);
   TextLabel(Obj("V_SELLLOT"), PANEL_X + 118, y, "-", clrTomato, 10);
   y += ROW_H;
   TextLabel(Obj("L_RR"), PANEL_X + 12, y, "市价盈亏比", clrSilver, 9);
   TextLabel(Obj("V_RR"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_PENDRR"), PANEL_X + 12, y, "挂单盈亏比", clrSilver, 9);
   TextLabel(Obj("V_PENDRR"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_SPREAD"), PANEL_X + 12, y, "点差", clrSilver, 9);
   TextLabel(Obj("V_SPREAD"), PANEL_X + 118, y, "-", clrWhite, 9);

   Button(Obj("RISK_DN"), PANEL_X + 118, PANEL_Y + 52, 24, 20, "-", C'40,48,64', clrWhite);
   Button(Obj("RISK_UP"), PANEL_X + 228, PANEL_Y + 52, 24, 20, "+", C'40,48,64', clrWhite);

   Button(Obj("BUY"), PANEL_X + 12, PANEL_Y + 258, 118, 32, "BUY", C'18,132,78', clrWhite);
   Button(Obj("SELL"), PANEL_X + 138, PANEL_Y + 258, 118, 32, "SELL", C'176,52,52', clrWhite);
   Button(Obj("PENDING"), PANEL_X + 12, PANEL_Y + 294, 244, 26, "挂单", C'36,64,96', clrWhite);
   Button(Obj("R2"), PANEL_X + 12, PANEL_Y + 324, 244, 24, "入场放到 2R", C'54,72,48', clrWhite);
   Button(Obj("EXPIRY"), PANEL_X + 12, PANEL_Y + 352, 244, 24, "有效时间: 一直有效", C'40,48,64', clrWhite);

   Button(Obj("PARTIAL"), PANEL_X + 12, PANEL_Y + 382, 118, 24, "部分止盈: 开", C'40,48,64', clrWhite);
   Button(Obj("BE"), PANEL_X + 138, PANEL_Y + 382, 118, 24, "TP1后保本: 开", C'40,48,64', clrWhite);
   Button(Obj("PCT_DN"), PANEL_X + 12, PANEL_Y + 412, 24, 22, "-", C'40,48,64', clrWhite);
   TextLabel(Obj("V_PCT"), PANEL_X + 44, PANEL_Y + 414, "TP1 平 50%", clrWhite, 9);
   Button(Obj("PCT_UP"), PANEL_X + 138, PANEL_Y + 412, 24, 22, "+", C'40,48,64', clrWhite);
   Button(Obj("RESET"), PANEL_X + 170, PANEL_Y + 412, 86, 22, "重置线", C'40,48,64', clrWhite);
   Button(Obj("CLOSE"), PANEL_X + 12, PANEL_Y + 440, 118, 22, "平掉持仓", C'70,54,28', clrWhite);
   Button(Obj("ADOPT"), PANEL_X + 138, PANEL_Y + 440, 118, 22, "接管持仓", C'36,64,96', clrWhite);

   TextLabel(Obj("STATUS"), PANEL_X + 12, PANEL_Y + 468, g_status, clrSilver, 8);
   g_panelReady = true;
   ApplyPanelMode();
}

//+------------------------------------------------------------------+
//| 手数计算                                                          |
//| 公式：手数 = 风险金额 / 1 手打到止损会亏多少钱                     |
//| 例如净值 10000，风险 1%，风险金额就是 100。                        |
//| 如果 1 手打到 SL 会亏 250，手数就是 100/250 = 0.40。               |
//+------------------------------------------------------------------+

// 计算 1.0 手从开仓价走到止损价，账户会亏多少钱。
// OrderCalcProfit 会自动处理合约大小、报价货币和账户货币的换算，
// 所以黄金、指数、外汇都可以用同一套算法。
bool CalcLossPerLot(const ENUM_ORDER_TYPE type, const double entry, const double sl, double &lossPerLot)
{
   lossPerLot = 0.0;
   double profit = 0.0;
   if(!OrderCalcProfit(type, _Symbol, 1.0, entry, sl, profit))
      return false;

   // profit 在止损方向是负数，取绝对值后再加上每手佣金。
   lossPerLot = MathAbs(profit) + MathMax(InpCommissionPerLot, 0.0);
   return (lossPerLot > 0.0);
}

// 按当前净值、风险百分比、止损距离，算出应该下多少手。
double CalcLots(const ENUM_ORDER_TYPE type, const double entry, const double sl)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * g_riskPercent / 100.0;
   double lossPerLot = 0.0;
   if(!CalcLossPerLot(type, entry, sl, lossPerLot))
      return 0.0;

   double lots = NormalizeVolumeDown(riskMoney / lossPerLot);
   if(lots <= 0.0)
      return 0.0;

   // 如果保证金不够，就按可用保证金再缩小手数，避免下单被拒。
   double margin = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, entry, margin))
   {
      double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(margin > free && margin > 0.0)
         lots = NormalizeVolumeDown(lots * (free / margin) * 0.95);
   }
   return lots;
}

// 盈亏比 = 止盈距离 / 止损距离。例如风险 20 点、目标 40 点，RR = 2。
double RewardRisk(const bool isBuy, const double entry, const double sl, const double tp)
{
   double risk = MathAbs(entry - sl);
   if(risk <= 0.0 || tp <= 0.0)
      return 0.0;
   if(isBuy && tp <= entry)
      return 0.0;
   if(!isBuy && tp >= entry)
      return 0.0;
   return MathAbs(tp - entry) / risk;
}

bool DetectPending(ENUM_ORDER_TYPE &type, string &label);
string PendingExpiryText();
int CountManagedPositions();

// 把若干像素换成价格距离，用来把文字抬到线的上方，避免被线从中间划过。
double PixelsToPrice(const int pixels)
{
   double pmax = ChartGetDouble(0, CHART_PRICE_MAX);
   double pmin = ChartGetDouble(0, CHART_PRICE_MIN);
   int height = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(height <= 0 || pmax <= pmin)
      return _Point * pixels;
   return (pmax - pmin) * pixels / height;
}

// 水平线自己的文字经常不会画在图上，所以另外放一个跟着价格走的文字标签。
// 文字锚在线的上方，不和线重叠。
void UpdatePriceLabel(const string name, const double price, const string text, const color clr)
{
   string obj = Obj(name);
   datetime when = iTime(_Symbol, _Period, 0);
   if(when <= 0)
      when = TimeCurrent();

   double labelPrice = price + PixelsToPrice(4);

   if(ObjectFind(0, obj) < 0)
      ObjectCreate(0, obj, OBJ_TEXT, 0, when, labelPrice);

   ObjectSetInteger(0, obj, OBJPROP_TIME, when);
   ObjectSetDouble(0, obj, OBJPROP_PRICE, labelPrice);
   ObjectSetString(0, obj, OBJPROP_TEXT, "  " + text);
   ObjectSetString(0, obj, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 10);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, obj, OBJPROP_BACK, false);
   ObjectSetInteger(0, obj, OBJPROP_ZORDER, 8);
}

// 刷新面板上的全部数字。拖线、改风险、行情跳动时都会调用。
void UpdatePanel()
{
   if(!g_panelReady)
      return;

   SyncLinesFromChart();

   double bid = BidPrice();
   double ask = AskPrice();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   double riskMoney = equity * g_riskPercent / 100.0;
   int spread = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   double buyLots = 0.0;
   double sellLots = 0.0;

   // SL 在价格下方，只能做多；SL 在价格上方，只能做空。
   bool slBelow = (g_slPrice > 0.0 && g_slPrice < bid);
   bool slAbove = (g_slPrice > ask);

   if(slBelow)
      buyLots = CalcLots(ORDER_TYPE_BUY, ask, g_slPrice);
   if(slAbove)
      sellLots = CalcLots(ORDER_TYPE_SELL, bid, g_slPrice);

   double distPoints = (g_slPrice > 0.0) ? MathAbs(bid - g_slPrice) / _Point : 0.0;
   double rrBuy1 = RewardRisk(true, ask, g_slPrice, g_tp1Price);
   double rrBuy2 = RewardRisk(true, ask, g_slPrice, g_tp2Price);
   double rrSell1 = RewardRisk(false, bid, g_slPrice, g_tp1Price);
   double rrSell2 = RewardRisk(false, bid, g_slPrice, g_tp2Price);

   SetLabel(Obj("V_EQ"), DoubleToString(equity, 2) + " " + currency);
   SetLabel(Obj("V_RISK"), DoubleToString(g_riskPercent, 1) + " %");
   SetLabel(Obj("V_MONEY"), DoubleToString(riskMoney, 2) + " " + currency);
   SetLabel(Obj("V_SL"), DoubleToString(g_slPrice, _Digits));
   SetLabel(Obj("V_DIST"), DoubleToString(distPoints, 0) + " 点");
   SetLabel(Obj("V_BUYLOT"), (buyLots > 0.0 ? DoubleToString(buyLots, VolumeDigits()) : "--"), (slBelow ? clrLimeGreen : clrGray));
   SetLabel(Obj("V_SELLLOT"), (sellLots > 0.0 ? DoubleToString(sellLots, VolumeDigits()) : "--"), (slAbove ? clrTomato : clrGray));

   string rrText = "TP1 -- / TP2 --";
   double marketRr1 = 0.0;
   double marketRr2 = 0.0;
   if(slBelow)
   {
      marketRr1 = rrBuy1;
      marketRr2 = rrBuy2;
      rrText = "多  " + (rrBuy1 > 0.0 ? DoubleToString(rrBuy1, 2) : "--") + " / " + (rrBuy2 > 0.0 ? DoubleToString(rrBuy2, 2) : "--");
   }
   else if(slAbove)
   {
      marketRr1 = rrSell1;
      marketRr2 = rrSell2;
      rrText = "空  " + (rrSell1 > 0.0 ? DoubleToString(rrSell1, 2) : "--") + " / " + (rrSell2 > 0.0 ? DoubleToString(rrSell2, 2) : "--");
   }
   SetLabel(Obj("V_RR"), rrText);

   bool pendingBuySide = (g_slPrice > 0.0 && g_entryPrice > 0.0 && g_slPrice < g_entryPrice);
   bool pendingSellSide = (g_slPrice > 0.0 && g_entryPrice > 0.0 && g_slPrice > g_entryPrice);
   double pendingRr1 = 0.0;
   double pendingRr2 = 0.0;
   string pendingRrText = "TP1 -- / TP2 --";
   if(pendingBuySide)
   {
      pendingRr1 = RewardRisk(true, g_entryPrice, g_slPrice, g_tp1Price);
      pendingRr2 = RewardRisk(true, g_entryPrice, g_slPrice, g_tp2Price);
      pendingRrText = "多  " + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) : "--") + " / " + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) : "--");
   }
   else if(pendingSellSide)
   {
      pendingRr1 = RewardRisk(false, g_entryPrice, g_slPrice, g_tp1Price);
      pendingRr2 = RewardRisk(false, g_entryPrice, g_slPrice, g_tp2Price);
      pendingRrText = "空  " + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) : "--") + " / " + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) : "--");
   }
   SetLabel(Obj("V_PENDRR"), pendingRrText);

   string tp1Text = "TP1  市" + (marketRr1 > 0.0 ? DoubleToString(marketRr1, 2) + "R" : "--");
   string tp2Text = "TP2  市" + (marketRr2 > 0.0 ? DoubleToString(marketRr2, 2) + "R" : "--");
   if(pendingBuySide || pendingSellSide)
   {
      tp1Text += " 挂" + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) + "R" : "--");
      tp2Text += " 挂" + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) + "R" : "--");
   }
   UpdatePriceLabel("TP1LBL", g_tp1Price, tp1Text, clrBlack);
   UpdatePriceLabel("TP2LBL", g_tp2Price, tp2Text, clrBlack);

   color spreadClr = clrWhite;
   if(InpMaxSpreadPoints > 0 && spread > InpMaxSpreadPoints)
      spreadClr = clrTomato;
   SetLabel(Obj("V_SPREAD"), IntegerToString(spread) + " 点", spreadClr);

   ObjectSetString(0, Obj("PARTIAL"), OBJPROP_TEXT, g_partialEnable ? "部分止盈: 开" : "部分止盈: 关");
   ObjectSetInteger(0, Obj("PARTIAL"), OBJPROP_BGCOLOR, g_partialEnable ? C'24,96,72' : C'40,48,64');
   ObjectSetString(0, Obj("BE"), OBJPROP_TEXT, g_moveBE ? "TP1后保本: 开" : "TP1后保本: 关");
   ObjectSetInteger(0, Obj("BE"), OBJPROP_BGCOLOR, g_moveBE ? C'24,96,72' : C'40,48,64');
   SetLabel(Obj("V_PCT"), "TP1 平 " + DoubleToString(g_tp1ClosePercent, 0) + "%");
   SetLabel(Obj("STATUS"), g_status, clrSilver);

   // 当前方向对应的按钮更亮，另一个变暗，减少点错方向。
   ObjectSetInteger(0, Obj("BUY"), OBJPROP_BGCOLOR, slBelow ? C'18,132,78' : C'36,56,48');
   ObjectSetInteger(0, Obj("SELL"), OBJPROP_BGCOLOR, slAbove ? C'176,52,52' : C'64,40,40');

   ENUM_ORDER_TYPE pendingType = ORDER_TYPE_BUY;
   string pendingName = "挂单";
   bool canPending = DetectPending(pendingType, pendingName);
   if(canPending)
   {
      bool pendingBuy = (pendingType == ORDER_TYPE_BUY_LIMIT || pendingType == ORDER_TYPE_BUY_STOP);
      double pendingLots = CalcLots(pendingBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, g_entryPrice, g_slPrice);
      string lotText = (pendingLots > 0.0 ? DoubleToString(pendingLots, VolumeDigits()) : "--");
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, pendingName + "  " + lotText);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, pendingBuy ? C'18,96,72' : C'120,48,48');
      UpdatePriceLabel("ENTRYLBL", g_entryPrice, "入场  " + pendingName + "  " + lotText, clrBlack);
   }
   else
   {
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, "挂单");
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, C'36,64,96');
      UpdatePriceLabel("ENTRYLBL", g_entryPrice > 0.0 ? g_entryPrice : bid, "入场  拖离现价后挂单", clrBlack);
   }
   ObjectSetString(0, Obj("EXPIRY"), OBJPROP_TEXT, "有效时间: " + PendingExpiryText());

   UpdateDragHandles();
   ChartRedraw(0);
}

// 更新状态栏，同时写到 MT5 的“专家”日志里，方便事后查看。
void SetStatus(const string text)
{
   g_status = text;
   if(g_panelReady)
      SetLabel(Obj("STATUS"), g_status, clrSilver);
   Print("RiskManager: ", text);
}

//+------------------------------------------------------------------+
//| 下单前检查                                                        |
//+------------------------------------------------------------------+

// 检查终端、账户、EA 是否都允许交易。
bool TerminalAllowsTrade(string &reason)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      reason = "终端未允许自动交易，请打开工具栏上的 Algo Trading";
      return false;
   }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      reason = "当前 EA 未允许交易，请在属性里勾选允许算法交易";
      return false;
   }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
   {
      reason = "账户当前不允许 EA 交易";
      return false;
   }
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED)
   {
      reason = "该品种当前禁止交易";
      return false;
   }
   return true;
}

// 检查止损止盈方向是否正确，以及是否满足经纪商的最小距离。
bool CheckStops(const bool isBuy, const double sl, const double tp, string &reason)
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stops * _Point;
   if(minDist < TickSize())
      minDist = 0.0;

   double bid = BidPrice();
   double ask = AskPrice();

   if(isBuy)
   {
      if(sl >= bid)
      {
         reason = "做多时 SL 必须低于现价，请把红线拖到价格下方";
         return false;
      }
      if(minDist > 0.0 && (bid - sl) < minDist)
      {
         reason = "止损距离小于经纪商最小止损距离";
         return false;
      }
      if(tp > 0.0 && tp <= ask)
      {
         reason = "做多时止盈必须高于现价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (tp - ask) < minDist)
      {
         reason = "止盈距离小于经纪商最小止损距离";
         return false;
      }
   }
   else
   {
      if(sl <= ask)
      {
         reason = "做空时 SL 必须高于现价，请把红线拖到价格上方";
         return false;
      }
      if(minDist > 0.0 && (sl - ask) < minDist)
      {
         reason = "止损距离小于经纪商最小止损距离";
         return false;
      }
      if(tp > 0.0 && tp >= bid)
      {
         reason = "做空时止盈必须低于现价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (bid - tp) < minDist)
      {
         reason = "止盈距离小于经纪商最小止损距离";
         return false;
      }
   }
   return true;
}

// 不同经纪商支持的成交模式不一样。这里优先选 IOC，其次 FOK，最后 RETURN。
ENUM_ORDER_TYPE_FILLING DetectFilling()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      return ORDER_FILLING_IOC;
   if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
}

// 发送一张市价单。Buy 用 Ask，Sell 用 Bid。
bool SendMarket(const bool isBuy, const double volume, const double sl, const double tp, const string comment)
{
   MqlTradeRequest req;   // 请求：告诉服务器我要做什么
   MqlTradeResult  res;   // 结果：服务器做完后告诉我成功还是失败
   ZeroMemory(req);
   ZeroMemory(res);

   req.action       = TRADE_ACTION_DEAL;                 // 市价成交
   req.symbol       = _Symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.deviation    = InpSlippage;
   req.type         = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   req.price        = isBuy ? AskPrice() : BidPrice();
   req.sl           = sl;
   req.tp           = tp;
   req.comment      = comment;
   req.type_filling = DetectFilling();

   if(!OrderSend(req, res))
   {
      // 如果失败原因是成交模式不对，就换另外两种模式再试。
      if(res.retcode == TRADE_RETCODE_INVALID_FILL)
      {
         ENUM_ORDER_TYPE_FILLING fills[3] = {ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN};
         for(int i = 0; i < 3; i++)
         {
            req.type_filling = fills[i];
            ZeroMemory(res);
            if(OrderSend(req, res) && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL || res.retcode == TRADE_RETCODE_PLACED))
               return true;
         }
      }
      SetStatus("下单失败: " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }

   if(res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_DONE_PARTIAL && res.retcode != TRADE_RETCODE_PLACED)
   {
      SetStatus("下单被拒绝: " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }
   return true;
}

// 入场价离现价至少要多远，才算挂单而不是市价。
double PendingAway()
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double spread = AskPrice() - BidPrice();
   double dist = MathMax(stops * _Point, spread);
   double minTick = TickSize() * 2.0;
   if(dist < minTick)
      dist = minTick;
   return dist;
}

// 根据入场线和止损线判断挂单类型。
// 多单入场低于现价是买入限价，高于现价是买入止损。空单相反。
bool DetectPending(ENUM_ORDER_TYPE &type, string &label)
{
   label = "挂单";
   double away = PendingAway();
   double bid = BidPrice();
   double ask = AskPrice();
   double entry = g_entryPrice;
   bool longSide = (g_slPrice > 0.0 && g_slPrice < entry);
   bool shortSide = (g_slPrice > entry);

   if(longSide && entry <= ask - away)
   {
      type = ORDER_TYPE_BUY_LIMIT;
      label = "买入限价";
      return true;
   }
   if(longSide && entry >= ask + away)
   {
      type = ORDER_TYPE_BUY_STOP;
      label = "买入止损";
      return true;
   }
   if(shortSide && entry >= bid + away)
   {
      type = ORDER_TYPE_SELL_LIMIT;
      label = "卖出限价";
      return true;
   }
   if(shortSide && entry <= bid - away)
   {
      type = ORDER_TYPE_SELL_STOP;
      label = "卖出止损";
      return true;
   }
   return false;
}

// 挂单的止损止盈按入场价检查，不按当前市价。
bool CheckEntryStops(const bool isBuy, const double entry, const double sl, const double tp, string &reason)
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stops * _Point;

   if(isBuy)
   {
      if(sl >= entry)
      {
         reason = "做多挂单时 SL 必须低于入场价";
         return false;
      }
      if(minDist > 0.0 && (entry - sl) < minDist)
      {
         reason = "止损距离小于经纪商最小距离";
         return false;
      }
      if(tp > 0.0 && tp <= entry)
      {
         reason = "做多挂单时止盈必须高于入场价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (tp - entry) < minDist)
      {
         reason = "止盈距离小于经纪商最小距离";
         return false;
      }
   }
   else
   {
      if(sl <= entry)
      {
         reason = "做空挂单时 SL 必须高于入场价";
         return false;
      }
      if(minDist > 0.0 && (sl - entry) < minDist)
      {
         reason = "止损距离小于经纪商最小距离";
         return false;
      }
      if(tp > 0.0 && tp >= entry)
      {
         reason = "做空挂单时止盈必须低于入场价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (entry - tp) < minDist)
      {
         reason = "止盈距离小于经纪商最小距离";
         return false;
      }
   }
   return true;
}

string PendingOrderKey(const ulong order, const string field)
{
   return "RM.O." + IntegerToString((long)order) + "." + field;
}

void RememberPendingOrder(const ulong order)
{
   if(order == 0)
      return;
   GlobalVariableSet(PendingOrderKey(order, "TP1"), g_tp1Price);
   GlobalVariableSet(PendingOrderKey(order, "TP2"), g_tp2Price);
   GlobalVariableSet(PendingOrderKey(order, "PCT"), g_tp1ClosePercent);
   GlobalVariableSet(PendingOrderKey(order, "BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(PendingOrderKey(order, "PART"), g_partialEnable ? 1.0 : 0.0);
}

void CopyPendingToPosition(const ulong order, const ulong ticket)
{
   if(order == 0 || ticket == 0 || !GlobalVariableCheck(PendingOrderKey(order, "TP1")))
      return;
   GlobalVariableSet(TicketKey(ticket, "TP1"), GlobalVariableGet(PendingOrderKey(order, "TP1")));
   GlobalVariableSet(TicketKey(ticket, "TP2"), GlobalVariableGet(PendingOrderKey(order, "TP2")));
   GlobalVariableSet(TicketKey(ticket, "PCT"), GlobalVariableGet(PendingOrderKey(order, "PCT")));
   GlobalVariableSet(TicketKey(ticket, "BE"), GlobalVariableGet(PendingOrderKey(order, "BE")));
   GlobalVariableSet(TicketKey(ticket, "PART"), GlobalVariableGet(PendingOrderKey(order, "PART")));
   GlobalVariableSet(TicketKey(ticket, "DONE"), 0.0);
   GlobalVariableDel(PendingOrderKey(order, "TP1"));
   GlobalVariableDel(PendingOrderKey(order, "TP2"));
   GlobalVariableDel(PendingOrderKey(order, "PCT"));
   GlobalVariableDel(PendingOrderKey(order, "BE"));
   GlobalVariableDel(PendingOrderKey(order, "PART"));
}

string PendingExpiryText()
{
   if(g_pendingExpiry == 1)
      return "15分钟";
   if(g_pendingExpiry == 2)
      return "1小时";
   if(g_pendingExpiry == 3)
      return "4小时";
   if(g_pendingExpiry == 4)
      return "当天";
   return "一直有效";
}

bool BuildPendingExpiry(ENUM_ORDER_TYPE_TIME &typeTime, datetime &expiration, string &reason)
{
   typeTime = ORDER_TIME_GTC;
   expiration = 0;
   int mode = (int)SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE);

   if(g_pendingExpiry == 0)
   {
      if((mode & SYMBOL_EXPIRATION_GTC) == 0 && mode != 0)
      {
         reason = "该品种不支持一直有效的挂单";
         return false;
      }
      return true;
   }

   if(g_pendingExpiry == 4)
   {
      if((mode & SYMBOL_EXPIRATION_DAY) == 0)
      {
         reason = "该品种不支持当天有效的挂单";
         return false;
      }
      typeTime = ORDER_TIME_DAY;
      return true;
   }

   if((mode & SYMBOL_EXPIRATION_SPECIFIED) == 0)
   {
      reason = "该品种不支持指定到期时间的挂单";
      return false;
   }

   int minutes = 15;
   if(g_pendingExpiry == 2)
      minutes = 60;
   else if(g_pendingExpiry == 3)
      minutes = 240;

   typeTime = ORDER_TIME_SPECIFIED;
   expiration = TimeCurrent() + minutes * 60;
   return true;
}

bool SendPending(const ENUM_ORDER_TYPE type, const double volume, const double price, const double sl, const double tp, ulong &orderTicket)
{
   orderTicket = 0;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = _Symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.type         = type;
   req.price        = price;
   req.sl           = sl;
   req.tp           = tp;
   req.deviation    = InpSlippage;
   string expiryReason = "";
   if(!BuildPendingExpiry(req.type_time, req.expiration, expiryReason))
   {
      SetStatus(expiryReason);
      return false;
   }
   req.comment      = InpComment;
   req.type_filling = ORDER_FILLING_RETURN;

   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      SetStatus("挂单失败: " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }
   orderTicket = res.order;
   return true;
}

void PlacePending()
{
   uint now = GetTickCount();
   if(g_lastTradeMs != 0 && (now - g_lastTradeMs) < 800)
      return;

   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return;
   }
   SyncLinesFromChart();
   ENUM_ORDER_TYPE type = ORDER_TYPE_BUY;
   string label = "";
   if(!DetectPending(type, label))
   {
      SetStatus("请把金色入场线拖离现价，并让 SL 在入场价的另一侧");
      return;
   }

   bool isBuy = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP);
   double entry = NormalizePrice(g_entryPrice);
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   double tp2 = NormalizePrice(g_tp2Price);
   double brokerTP = g_partialEnable ? tp2 : tp1;

   if(!CheckEntryStops(isBuy, entry, sl, g_partialEnable ? 0.0 : brokerTP, reason))
   {
      SetStatus(reason);
      return;
   }
   if(g_partialEnable)
   {
      if((isBuy && tp1 <= entry) || (!isBuy && tp1 >= entry))
      {
         SetStatus(isBuy ? "做多挂单时 TP1 必须高于入场价" : "做空挂单时 TP1 必须低于入场价");
         return;
      }
   }
   if(g_partialEnable && tp2 > 0.0)
   {
      if((isBuy && tp2 <= tp1) || (!isBuy && tp2 >= tp1))
      {
         SetStatus(isBuy ? "做多时 TP2 应高于 TP1" : "做空时 TP2 应低于 TP1");
         return;
      }
      if(!CheckEntryStops(isBuy, entry, sl, tp2, reason))
      {
         SetStatus(reason);
         return;
      }
   }

   double lots = CalcLots(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, entry, sl);
   if(lots <= 0.0)
   {
      SetStatus("计算出的手数低于最小手数，请加大风险或缩小止损距离");
      return;
   }

   g_lastTradeMs = GetTickCount();
   ulong orderTicket = 0;
   if(!SendPending(type, lots, entry, sl, brokerTP, orderTicket))
      return;

   RememberPendingOrder(orderTicket);
   SaveState();
   SetStatus(label + " 已挂出 " + DoubleToString(lots, VolumeDigits()) + " 手  入场 " + DoubleToString(entry, _Digits)
             + "  有效 " + PendingExpiryText());
   UpdatePanel();
}

// 找出本 EA 在当前品种上最新的一张持仓，用来记下它的 TP1 / TP2。
ulong FindNewestManagedTicket()
{
   ulong newest = 0;
   datetime newestTime = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      datetime t = (datetime)PositionGetInteger(POSITION_TIME);
      if(t >= newestTime)
      {
         newestTime = t;
         newest = ticket;
      }
   }
   return newest;
}

bool IsManagedTicket(const ulong ticket);

// 本 EA 在当前品种上是否已经有持仓。
bool HasManagedPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(IsManagedTicket(ticket))
         return true;
   }
   return false;
}

// 当前品种上是否已有任何持仓，不限是不是本 EA 开的。
bool HasAnySymbolPosition()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) == _Symbol)
         return true;
   }
   return false;
}

// 开仓成功后，把这张单当时的止盈设置记下来。
// 接管或开仓后，拖线会再通过 ApplyLinesToManagedPositions() 同步到这些持仓。
void RememberTrade(const ulong ticket)
{
   if(ticket == 0)
      return;
   GlobalVariableSet(TicketKey(ticket, "TP1"), g_tp1Price);
   GlobalVariableSet(TicketKey(ticket, "TP2"), g_tp2Price);
   GlobalVariableSet(TicketKey(ticket, "PCT"), g_tp1ClosePercent);
   GlobalVariableSet(TicketKey(ticket, "BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(TicketKey(ticket, "PART"), g_partialEnable ? 1.0 : 0.0);
   GlobalVariableSet(TicketKey(ticket, "DONE"), 0.0);
}

// 这张持仓是否由本 EA 管理：自己开的，或者后来点了“接管持仓”。
bool IsManagedTicket(const ulong ticket)
{
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return false;
   if(PositionGetString(POSITION_SYMBOL) != _Symbol)
      return false;
   if(PositionGetInteger(POSITION_MAGIC) == (long)InpMagic)
      return true;
   return GlobalVariableCheck(TicketKey(ticket, "TAKE"));
}

// 持仓结束后，删掉这张单留下的记录。
void ForgetTrade(const ulong ticket)
{
   GlobalVariableDel(TicketKey(ticket, "TP1"));
   GlobalVariableDel(TicketKey(ticket, "TP2"));
   GlobalVariableDel(TicketKey(ticket, "PCT"));
   GlobalVariableDel(TicketKey(ticket, "BE"));
   GlobalVariableDel(TicketKey(ticket, "PART"));
   GlobalVariableDel(TicketKey(ticket, "DONE"));
   GlobalVariableDel(TicketKey(ticket, "TAKE"));
}

// 平掉指定持仓的一部分或全部手数。
// 平多用 Sell，平空用 Buy。req.position 填持仓号，MT5 才知道平的是哪一张单。
bool CloseVolume(const ulong ticket, double volume)
{
   if(!PositionSelectByTicket(ticket))
      return false;

   string symbol = PositionGetString(POSITION_SYMBOL);
   double posVol = PositionGetDouble(POSITION_VOLUME);
   ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   volume = NormalizeVolumeDown(volume);
   if(volume <= 0.0)
      return false;
   if(volume > posVol)
      volume = posVol;

   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_DEAL;
   req.position     = ticket;
   req.symbol       = symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.deviation    = InpSlippage;
   req.type_filling = DetectFilling();
   if(ptype == POSITION_TYPE_BUY)
   {
      req.type  = ORDER_TYPE_SELL;
      req.price = SymbolInfoDouble(symbol, SYMBOL_BID);
   }
   else
   {
      req.type  = ORDER_TYPE_BUY;
      req.price = SymbolInfoDouble(symbol, SYMBOL_ASK);
   }

   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_DONE_PARTIAL))
   {
      if(res.retcode == TRADE_RETCODE_INVALID_FILL)
      {
         ENUM_ORDER_TYPE_FILLING fills[3] = {ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN};
         for(int i = 0; i < 3; i++)
         {
            req.type_filling = fills[i];
            ZeroMemory(res);
            if(OrderSend(req, res) && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL))
               return true;
         }
      }
      Print("RiskManager: 平仓失败 ticket=", ticket, " ret=", res.retcode, " ", res.comment);
      return false;
   }
   return true;
}

// 修改已有持仓的止损和止盈。TP1 之后推保本时会用到。
bool ModifySLTP(const ulong ticket, const double sl, const double tp)
{
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = _Symbol;
   req.magic    = InpMagic;
   req.sl       = sl;
   req.tp       = tp;
   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      Print("RiskManager: 修改 SL/TP 失败 ticket=", ticket, " ret=", res.retcode, " ", res.comment);
      return false;
   }
   return true;
}

//+------------------------------------------------------------------+
//| 部分止盈管理                                                      |
//| 每次报价跳动都会检查：价格有没有碰到这张单当初记下的 TP1。         |
//+------------------------------------------------------------------+
void ManageOpenTrades()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(!IsManagedTicket(ticket))
         continue;
      if(!GlobalVariableCheck(TicketKey(ticket, "TP1")))
         continue;

      bool partial = (GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5);
      bool done    = (GlobalVariableGet(TicketKey(ticket, "DONE")) > 0.5);
      if(!partial || done)
         continue;

      double tp1 = GlobalVariableGet(TicketKey(ticket, "TP1"));
      double pct = GlobalVariableGet(TicketKey(ticket, "PCT"));
      bool moveBE = (GlobalVariableGet(TicketKey(ticket, "BE")) > 0.5);
      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      double bid = BidPrice();
      double ask = AskPrice();
      bool hit = false;

      // 多单看 Bid 有没有涨到 TP1；空单看 Ask 有没有跌到 TP1。
      // TP1 必须在开仓价的盈利一侧，避免被拖到错误一侧后立刻误平仓。
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      if(ptype == POSITION_TYPE_BUY && tp1 > openPrice && bid >= tp1)
         hit = true;
      if(ptype == POSITION_TYPE_SELL && tp1 < openPrice && ask <= tp1)
         hit = true;
      if(!hit)
         continue;

      double volume = PositionGetDouble(POSITION_VOLUME);
      double closeVol = NormalizeVolumeDown(volume * pct / 100.0);
      double remain = NormalizeDouble(volume - closeVol, VolumeDigits());
      double vmin = SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN);

      // 例如总共只有 0.01 手，再平 50% 会小于最小手数，这时不强行拆单。
      if(closeVol < vmin)
      {
         GlobalVariableSet(TicketKey(ticket, "DONE"), 1.0);
         SetStatus("TP1 已到，但可平手数小于最小手数，未做部分平仓");
         continue;
      }

      // 如果平完后剩下的手数小于最小手数，就干脆全部平掉。
      if(remain > 0.0 && remain < vmin)
         closeVol = volume;

      if(!CloseVolume(ticket, closeVol))
      {
         SetStatus("TP1 部分平仓失败，稍后重试");
         continue;
      }

      GlobalVariableSet(TicketKey(ticket, "DONE"), 1.0);

      // 还有剩余仓位，并且打开了保本，就把 SL 改到开仓价附近。
      if(PositionSelectByTicket(ticket) && moveBE)
      {
         double open = PositionGetDouble(POSITION_PRICE_OPEN);
         double tp   = PositionGetDouble(POSITION_TP);
         double be   = (ptype == POSITION_TYPE_BUY)
                       ? NormalizePrice(open + InpBEOffsetPoints * _Point)
                       : NormalizePrice(open - InpBEOffsetPoints * _Point);
         double curSL = PositionGetDouble(POSITION_SL);
         bool better = (ptype == POSITION_TYPE_BUY) ? (be > curSL) : (curSL == 0.0 || be < curSL);
         if(better)
            ModifySLTP(ticket, be, tp);
      }

      SetStatus("TP1 已部分止盈 " + DoubleToString(closeVol, VolumeDigits()) + " 手");
   }

   // 持仓已经不在了，就把对应记录清掉，避免全局变量越积越多。
   int total = GlobalVariablesTotal();
   for(int k = total - 1; k >= 0; k--)
   {
      string name = GlobalVariableName(k);
      if(StringFind(name, "RM.T.") != 0)
         continue;
      if(StringFind(name, ".TP1") < 0)
         continue;
      string ticketText = StringSubstr(name, 5, StringLen(name) - 5 - 4);
      ulong ticket = (ulong)StringToInteger(ticketText);
      if(ticket > 0 && !PositionSelectByTicket(ticket))
         ForgetTrade(ticket);
   }

   // 挂单被手动撤掉或到期后，清掉当时记下的 RM.O.* 记录。
   // 如果刚有成交、持仓还没接上记录，先不要删，避免成交瞬间把止盈设置清掉。
   bool waitingFill = false;
   for(int p = PositionsTotal() - 1; p >= 0; p--)
   {
      ulong posTicket = PositionGetTicket(p);
      if(posTicket == 0 || !PositionSelectByTicket(posTicket))
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(!GlobalVariableCheck(TicketKey(posTicket, "TP1")))
         waitingFill = true;
   }
   total = GlobalVariablesTotal();
   for(int n = total - 1; n >= 0 && !waitingFill; n--)
   {
      string orderName = GlobalVariableName(n);
      if(StringFind(orderName, "RM.O.") != 0)
         continue;
      if(StringFind(orderName, ".TP1") < 0)
         continue;
      string orderText = StringSubstr(orderName, 5, StringLen(orderName) - 5 - 4);
      ulong orderTicket = (ulong)StringToInteger(orderText);
      if(orderTicket == 0 || OrderSelect(orderTicket))
         continue;
      GlobalVariableDel(PendingOrderKey(orderTicket, "TP1"));
      GlobalVariableDel(PendingOrderKey(orderTicket, "TP2"));
      GlobalVariableDel(PendingOrderKey(orderTicket, "PCT"));
      GlobalVariableDel(PendingOrderKey(orderTicket, "BE"));
      GlobalVariableDel(PendingOrderKey(orderTicket, "PART"));
   }
}

//+------------------------------------------------------------------+
//| 点击 BUY / SELL 后真正执行开仓                                    |
//+------------------------------------------------------------------+
bool PlaceOrder(const bool isBuy)
{
   // 800 毫秒内重复点击直接忽略，防止手抖连开两单。
   uint now = GetTickCount();
   if(g_lastTradeMs != 0 && (now - g_lastTradeMs) < 800)
      return false;

   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return false;
   }

   int spread = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(InpMaxSpreadPoints > 0 && spread > InpMaxSpreadPoints)
   {
      SetStatus("点差过大，已阻止下单");
      return false;
   }

   // 净持仓账户同一个品种只能有一张净仓，已有仓时不能再开第二张独立订单。
   // 锁仓账户可以同时管理多笔持仓和挂单，每笔单按自己开仓时的 SL / TP 管理。
   ENUM_ACCOUNT_MARGIN_MODE marginMode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING && HasAnySymbolPosition())
   {
      SetStatus("净持仓账户该品种已有仓位，请先平仓再开新单");
      return false;
   }

   SyncLinesFromChart();
   double ask = AskPrice();
   double bid = BidPrice();
   double entry = isBuy ? ask : bid;
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   double tp2 = NormalizePrice(g_tp2Price);
   double brokerTP = 0.0;

   if(g_partialEnable)
   {
      // 部分止盈打开时：TP1 由 EA 自己盯着，服务器上的止盈先挂到 TP2。
      if(!CheckStops(isBuy, sl, 0.0, reason))
      {
         SetStatus(reason);
         return false;
      }
      if((isBuy && tp1 <= ask) || (!isBuy && tp1 >= bid))
      {
         SetStatus(isBuy ? "做多时 TP1 必须高于现价" : "做空时 TP1 必须低于现价");
         return false;
      }
      if(isBuy && tp2 > 0.0 && tp2 <= tp1)
      {
         SetStatus("做多时 TP2 应高于 TP1");
         return false;
      }
      if(!isBuy && tp2 > 0.0 && tp2 >= tp1)
      {
         SetStatus("做空时 TP2 应低于 TP1");
         return false;
      }
      if(tp2 > 0.0)
      {
         string tpReason = "";
         if(!CheckStops(isBuy, sl, tp2, tpReason))
         {
            SetStatus(tpReason);
            return false;
         }
         brokerTP = tp2;
      }
   }
   else
   {
      // 关闭部分止盈时，整笔仓位直接用 TP1 作为服务器止盈。
      brokerTP = tp1;
      if(!CheckStops(isBuy, sl, brokerTP, reason))
      {
         SetStatus(reason);
         return false;
      }
   }

   double lots = CalcLots(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, entry, sl);
   if(lots <= 0.0)
   {
      SetStatus("计算出的手数低于最小手数，请加大风险或缩小止损距离");
      return false;
   }

   g_lastTradeMs = GetTickCount();
   if(!SendMarket(isBuy, lots, sl, brokerTP, InpComment))
      return false;

   ulong ticket = FindNewestManagedTicket();
   RememberTrade(ticket);
   SaveState();

   string side = isBuy ? "Buy" : "Sell";
   SetStatus(side + " 已下单 " + DoubleToString(lots, VolumeDigits()) + " 手  SL " + DoubleToString(sl, _Digits)
             + "  当前管理 " + IntegerToString(CountManagedPositions()) + " 笔");
   UpdatePanel();
   return true;
}

// 把当前品种上已有的持仓交给 EA 管理。
// 会按图表上的 SL / TP 线改止损止盈，之后拖线、部分止盈、平仓按钮都会作用到这些单上。
void AdoptExistingPositions()
{
   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return;
   }

   SyncLinesFromChart();
   int adopted = 0;
   int failed = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(IsManagedTicket(ticket))
         continue;

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool isBuy = (ptype == POSITION_TYPE_BUY);
      double sl = NormalizePrice(g_slPrice);
      double tp1 = NormalizePrice(g_tp1Price);
      double tp2 = NormalizePrice(g_tp2Price);
      double brokerTP = g_partialEnable ? tp2 : tp1;
      string stopReason = "";

      if(!CheckStops(isBuy, sl, g_partialEnable ? 0.0 : brokerTP, stopReason))
      {
         failed++;
         SetStatus(stopReason);
         continue;
      }
      if(g_partialEnable && ((isBuy && tp1 <= BidPrice()) || (!isBuy && tp1 >= AskPrice())))
      {
         failed++;
         SetStatus(isBuy ? "做多时 TP1 必须高于现价" : "做空时 TP1 必须低于现价");
         continue;
      }
      if(g_partialEnable && tp2 > 0.0 && !CheckStops(isBuy, sl, tp2, stopReason))
      {
         failed++;
         SetStatus(stopReason);
         continue;
      }

      if(!ModifySLTP(ticket, sl, brokerTP))
      {
         failed++;
         continue;
      }

      RememberTrade(ticket);
      GlobalVariableSet(TicketKey(ticket, "TAKE"), 1.0);
      adopted++;
   }

   if(adopted > 0 && failed == 0)
      SetStatus("已接管 " + IntegerToString(adopted) + " 笔持仓，之后拖线会同步改止损止盈");
   else if(adopted > 0)
      SetStatus("已接管 " + IntegerToString(adopted) + " 笔，另有 " + IntegerToString(failed) + " 笔因止损止盈方向不对未接管");
   else if(failed > 0)
      SetStatus("接管失败：请先把 SL / TP 线放到和持仓方向一致的位置");
   else
      SetStatus("当前品种没有可接管的持仓");
}

int CountManagedPositions()
{
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(IsManagedTicket(ticket))
         count++;
   }
   return count;
}

// 拖完线后，把新的 SL / TP 同步到已经接管或本 EA 开出的持仓。
// 只有当前正好 1 笔管理中的持仓时才同步，避免多笔订单被同一条线一起改掉。
void ApplyLinesToManagedPositions()
{
   if(CountManagedPositions() != 1)
      return;
   SyncLinesFromChart();
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(!IsManagedTicket(ticket))
         continue;

      bool isBuy = ((ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
      double sl = NormalizePrice(g_slPrice);
      double brokerTP = g_partialEnable ? NormalizePrice(g_tp2Price) : NormalizePrice(g_tp1Price);
      string reason = "";
      if(!CheckStops(isBuy, sl, brokerTP, reason))
         continue;
      if(g_partialEnable && ((isBuy && g_tp1Price <= BidPrice()) || (!isBuy && g_tp1Price >= AskPrice())))
         continue;

      if(ModifySLTP(ticket, sl, brokerTP) && GlobalVariableCheck(TicketKey(ticket, "TP1")))
      {
         GlobalVariableSet(TicketKey(ticket, "TP1"), g_tp1Price);
         GlobalVariableSet(TicketKey(ticket, "TP2"), g_tp2Price);
      }
   }
}

// 平掉本 EA 自己开的，以及已经接管的当前品种持仓。
void CloseManagedPositions()
{
   int closed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(!IsManagedTicket(ticket))
         continue;
      double volume = PositionGetDouble(POSITION_VOLUME);
      if(CloseVolume(ticket, volume))
      {
         closed++;
         ForgetTrade(ticket);
      }
   }
   if(closed > 0)
      SetStatus("已平掉 " + IntegerToString(closed) + " 笔已管理持仓");
   else
      SetStatus("当前没有已接管或本 EA 开出的持仓");
   UpdatePanel();
}

// 按当前价格重新放置 SL / TP 线。
void ResetLines()
{
   g_slPrice = 0.0;
   g_tp1Price = 0.0;
   g_tp2Price = 0.0;
   g_entryPrice = 0.0;
   EnsureDefaultLines();
   FitLinesIntoView();
   DrawTradeLines();
   SaveState();
   SetStatus("已按当前屏幕范围重置 SL / TP 线");
   UpdatePanel();
}

// 按当前 SL 和 TP1，只把入场黄线放到刚好 2R 的位置，不自动挂单。
// 做多：入场 = (TP1 + 2 * SL) / 3
// 做空：入场 = (2 * SL + TP1) / 3
void PlacePendingAt2R()
{
   SyncLinesFromChart();
   double bid = BidPrice();
   double ask = AskPrice();
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   bool isBuy = (sl < bid && tp1 > sl);
   bool isSell = (sl > ask && tp1 < sl);

   if(!isBuy && !isSell)
   {
      SetStatus("请先把 SL 和 TP1 放到同一方向，再把入场线放到 2R");
      return;
   }

   double entry = isBuy ? (tp1 + 2.0 * sl) / 3.0 : (2.0 * sl + tp1) / 3.0;
   entry = NormalizePrice(entry);
   if((isBuy && (entry <= sl || entry >= tp1)) || (isSell && (entry >= sl || entry <= tp1)))
   {
      SetStatus("算不出有效的 2R 入场价，请检查 SL 和 TP1");
      return;
   }

   g_entryPrice = entry;
   ApplyLinePrices();
   SaveState();
   SetStatus("入场线已放到 2R：" + DoubleToString(entry, _Digits));
   UpdatePanel();
}

// 根据被点击的按钮名字，执行对应动作。
void HandleClick(const string name)
{
   if(name == Obj("RISK_DN"))
      g_riskPercent = ClampRisk(g_riskPercent - 0.1);
   else if(name == Obj("RISK_UP"))
      g_riskPercent = ClampRisk(g_riskPercent + 0.1);
   else if(name == Obj("PCT_DN"))
      g_tp1ClosePercent = ClampPercent(g_tp1ClosePercent - 10.0);
   else if(name == Obj("PCT_UP"))
      g_tp1ClosePercent = ClampPercent(g_tp1ClosePercent + 10.0);
   else if(name == Obj("PARTIAL"))
      g_partialEnable = !g_partialEnable;
   else if(name == Obj("BE"))
      g_moveBE = !g_moveBE;
   else if(name == Obj("BUY"))
      PlaceOrder(true);
   else if(name == Obj("SELL"))
      PlaceOrder(false);
   else if(name == Obj("PENDING"))
      PlacePending();
   else if(name == Obj("R2"))
      PlacePendingAt2R();
   else if(name == Obj("EXPIRY"))
   {
      g_pendingExpiry++;
      if(g_pendingExpiry > 4)
         g_pendingExpiry = 0;
   }
   else if(name == Obj("CLOSE"))
      CloseManagedPositions();
   else if(name == Obj("ADOPT"))
      AdoptExistingPositions();
   else if(name == Obj("EXIT"))
   {
      ObjectSetInteger(0, name, OBJPROP_STATE, false);
      RemoveUiAndExpert();
      return;
   }
   else if(name == Obj("RESET"))
      ResetLines();
   else if(name == Obj("FOLD"))
      g_panelCollapsed = !g_panelCollapsed;

   // 按钮点完后要把按下状态弹回去，否则会一直显示为按下。
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   SaveState();
   UpdatePanel();
   ApplyPanelMode();
}

//+------------------------------------------------------------------+
//| MT5 规定的事件函数。终端会在对应时机自动调用它们。                 |
//+------------------------------------------------------------------+

// EA 被加载到图表时调用一次。
int OnInit()
{
   // 换品种或换周期时，MT5 不会清空这些变量。
   // 上次关闭流程留下的 g_removing 如果不复位，关闭按钮会一直点了没反应。
   g_removing = false;
   g_objectsReady = false;
   g_dragging = 0;
   g_leftWasDown = false;
   g_symbol = _Symbol;   // 先记住当前品种，后面保存/读取线的位置都按这个品种分开
   LoadState();
   ResetLinesIfSymbolMismatch();
   g_mouseScroll = (bool)ChartGetInteger(0, CHART_MOUSE_SCROLL);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, true);  // 打开鼠标移动事件，拖线时手数能跟着变
   ChartSetInteger(0, CHART_EVENT_MOUSE_WHEEL, true); // 打开滚轮事件，面板上滚轮改设置
   ChartSetInteger(0, CHART_EVENT_OBJECT_DELETE, true);
   RememberChartScale();
   ChartSetInteger(0, CHART_FOREGROUND, false);       // 让线和面板显示在 K 线前面

   // 先清掉上次留下的面板和线，再重新画，避免旧对象残留。
   DeleteByPrefix();
   g_panelReady = false;
   DrawTradeLines();
   CreatePanel();
   EventSetMillisecondTimer(200);                     // 即使暂时没有新报价，也每 0.2 秒刷新一次
   UpdatePanel();
   SetStatus("就绪：" + _Symbol + "  只拖右侧色块来移动线");
   g_objectsReady = true;
   return INIT_SUCCEEDED;
}

// EA 被移除、图表关闭或 MT5 退出时调用。
void OnDeinit(const int reason)
{
   g_removing = true;
   EventKillTimer();
   ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
   SaveState();

   // 换周期、改参数、重新编译时，马上还会重新加载，这时先留着画面。
   // 其他情况，比如你手动删除 EA，必须把面板和线一起清掉。
   if(reason != REASON_CHARTCHANGE && reason != REASON_RECOMPILE && reason != REASON_PARAMETERS)
      DeleteByPrefix();
}

// 每来一个新报价调用一次。这里负责盯 TP1，并刷新手数。
void OnTick()
{
   ManageOpenTrades();
   UpdatePanel();
}

// 定时器。没有新报价时，拖线和面板刷新也靠它。
void OnTimer()
{
   ManageOpenTrades();
   UpdatePanel();
}

// 图表上发生点击、拖线、鼠标移动时调用。
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   // 在 Ctrl+B 对象列表里删除任意一块面板或线，就把整个 EA 卸掉。
   if(id == CHARTEVENT_OBJECT_DELETE && StringFind(sparam, PREFIX) == 0)
   {
      if(g_objectsReady && !g_removing)
         RemoveUiAndExpert();
      return;
   }

   // 点了某个按钮或对象。sparam 是对象名字。
   if(id == CHARTEVENT_OBJECT_CLICK)
      HandleClick(sparam);

   // 兼容 MT5 自带的拖线方式：先选中线，再拖动。
   if(id == CHARTEVENT_OBJECT_DRAG || id == CHARTEVENT_OBJECT_CHANGE)
   {
      if(sparam == Obj("SL") || sparam == Obj("TP1") || sparam == Obj("TP2") || sparam == Obj("ENTRY"))
      {
         SyncLinesFromChart();
         if(sparam == Obj("SL"))
         {
            AlignTargetsToSL();
            ApplyLinePrices();
         }
         if(sparam != Obj("ENTRY") && g_dragging == 0)
            ApplyLinesToManagedPositions();
         SaveState();
         UpdatePanel();
      }
   }

   // 自定义拖线：只有“按下左键的那一下”正好点在线上，才开始拖。
   // 如果是先在空白处按下再移动，即使后来擦到线，也不会把线拽走。
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int mouseX = (int)lparam;
      int mouseY = (int)dparam;
      g_mouseX = mouseX;
      g_mouseY = mouseY;
      RememberChartScale();
      bool onPanel = MouseOnPanel(mouseX, mouseY);
      if(onPanel && !g_hoverPanel && g_dragging == 0)
         ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
      if(!onPanel && g_hoverPanel && g_dragging == 0)
         ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
      g_hoverPanel = onPanel;
      int buttons = (int)StringToInteger(sparam);
      bool leftDown = ((buttons & 1) == 1);
      bool leftJustPressed = (leftDown && !g_leftWasDown);

      if(leftJustPressed && g_dragging == 0 && !MouseOnPanel(mouseX, mouseY))
      {
         SyncLinesFromChart();
         UpdateDragHandles();
         int hit = HitTestHandle(mouseX, mouseY);
         if(hit != 0)
            BeginDrag(hit);
      }

      if(leftDown && g_dragging != 0)
      {
         MoveDraggedLine(mouseY);
         UpdatePanel();
      }

      if(!leftDown)
         EndDrag();

      g_leftWasDown = leftDown;
   }

   // 有的时候松开鼠标只会收到 CLICK，这里补一次结束拖动。
   if(id == CHARTEVENT_CLICK)
      EndDrag();

   if(id == CHARTEVENT_MOUSE_WHEEL)
   {
      g_mouseX = (int)(short)lparam;
      g_mouseY = (int)(short)(lparam >> 16);
      HandlePanelWheel((int)dparam);
   }
}

// 挂单成交后，把下单时记下的 TP1 / TP2 交给新持仓。
void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(!HistoryDealSelect(trans.deal))
      return;
   if(HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != (long)InpMagic)
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;
   if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY) != DEAL_ENTRY_IN)
      return;

   ulong position = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   ulong order = (ulong)HistoryDealGetInteger(trans.deal, DEAL_ORDER);
   if(GlobalVariableCheck(TicketKey(position, "TP1")))
      return;
   CopyPendingToPosition(order, position);
}
