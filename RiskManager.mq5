// MT5 风险管家：只在这里组装模块和接收终端事件。
// 使用说明见 README.md；按功能找代码、追踪订单流程见 ARCHITECTURE.md。

// EA 属性、面板标题和启动日志共用同一个版本号。
#define RM_VERSION "1.45"

#property copyright   "Risk Manager, MIT License"
#property link        ""
#property version     RM_VERSION
#property description "按账户净值百分比计算手数。拖动止损线后实时更新手数，点击 Buy / Sell 下单。"
#property description "支持 TP1 部分平仓，剩余仓位可推到保本，选择固定 TP2 或 TP2 / TP3 滑动止盈。"

// 基础配置、图表状态与公共计算
#include "Core\Config.mqh"
#include "Core\Types.mqh"
#include "Core\State.mqh"
#include "Core\VolumeMath.mqh"
#include "Core\ExecutionRules.mqh"
#include "Core\Market.mqh"
#include "Core\ChartState.mqh"
#include "Core\Logger.mqh"

// 交易规则、订单执行与回执
#include "Trading\RiskCalculator.mqh"
#include "Trading\TradeChecks.mqh"
#include "Trading\TradeGuard.mqh"
#include "Trading\TradeRecords.mqh"
#include "Trading\TradeLookup.mqh"
#include "Trading\OrderService.mqh"
#include "Trading\PendingManager.mqh"
#include "Trading\PendingEdits.mqh"
#include "Trading\PositionManager.mqh"
#include "Trading\BreakEven.mqh"
#include "Trading\TrailingStop.mqh"
#include "Trading\ExitExecution.mqh"
#include "Trading\TakeProfit.mqh"
#include "Trading\TradeEvents.mqh"

// 图表控件、行情显示与用户操作
#include "UI\Controls.mqh"
#include "UI\PanelLayout.mqh"
#include "UI\TrailControls.mqh"
#include "UI\Panel.mqh"
#include "UI\TradeLines.mqh"
#include "UI\Bindings.mqh"
#include "UI\DragHandler.mqh"
#include "UI\ChartEvents.mqh"

// EA 被加载到图表时调用一次。
int OnInit()
{
   // 换品种或换周期时，MT5 不会清空这些变量。
   // 上次关闭流程留下的 g_removing 如果不复位，关闭按钮会一直点了没反应。
   g_removing = false;
   g_objectsReady = false;
   g_dragging = RM_LINE_NONE;
   g_entryLocked = false;
   g_entryTicket = 0;
   ZeroMemory(g_pending);
   g_draftBesides = 0;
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

   // 换周期时旧面板还在，直接更新即可。启动时如果先整批删除，
   // 迟到的删除事件会让 EA 误以为是用户手动删对象，从而自己卸载。
   g_panelReady = false;
   DrawTradeLines();
   CreatePanel();
   ArrayFree(g_tp1Traces);
   if(!EventSetMillisecondTimer(200))
      Print("RiskManager: [TP1] 定时器启动失败，仅靠报价检查，error=", GetLastError());
   UpdatePanel();
   SetStatus("v" + RM_VERSION + " TP1图表触价 就绪：" + _Symbol + "  只拖右侧色块来移动线");
   RecoverPendingFills();
   g_tp1StartMsc = SymbolInfoInteger(_Symbol, SYMBOL_TIME_MSC);
   g_objectsReady = true;
   return INIT_SUCCEEDED;
}

// EA 被移除、图表关闭或 MT5 退出时调用。
void OnDeinit(const int reason)
{
   Print("RiskManager: [TP1] 停止监控 symbol=", StateSymbol(), " chart=", ChartID(), " reason=", reason);
   g_removing = true;
   EventKillTimer();
   ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
   RestoreLevelDrag();
   SaveState();

   // 换周期、改参数、重新编译时，马上还会重新加载，这时先留着画面。
   // 其他情况，比如你手动删除 EA，必须把面板和线一起清掉。
   if(reason != REASON_CHARTCHANGE && reason != REASON_RECOMPILE && reason != REASON_PARAMETERS)
      DeleteByPrefix();
}

// 定时器和报价事件走相同的管理顺序，不会因刷新方式不同而遗漏挂单检查。
void RunCycle(const string source)
{
   ManageOpenTrades(source);
   ManagePendingOrders();
   UpdatePanel();
}

void OnTick()
{
   RunCycle("tick");
}

void OnTimer()
{
   RunCycle("timer");
}

// 点击与拖线由 UI 处理；服务器回执单独处理，避免把回读价格当成新的用户指令。
void OnChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   HandleChartEvent(id, lparam, dparam, sparam);
}

void OnTradeTransaction(const MqlTradeTransaction &trans,
                        const MqlTradeRequest &request,
                        const MqlTradeResult &result)
{
   HandleTradeUpdate(trans);
}
