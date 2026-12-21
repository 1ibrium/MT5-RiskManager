//+------------------------------------------------------------------+
//|                                          RemoveRiskManager.mq5   |
//|  清理脚本：删掉图表上 Risk Manager 留下的面板、按钮和线。         |
//|                                                                  |
//|  用法：                                                          |
//|  1. 在 MT5 导航器里找到「脚本」→ RemoveRiskManager                |
//|  2. 把它拖到还有残留画面的那张图表上                              |
//|  3. 弹出窗口直接点确定                                            |
//|                                                                  |
//|  这个脚本只删图表对象，不会平仓，也不会删除已经开出去的订单。     |
//+------------------------------------------------------------------+
#property copyright "Risk Manager, MIT License"
#property version   "1.00"
#property description "清除图表上 Risk Manager 残留的面板和线"
#property script_show_inputs

void OnStart()
{
   // 如果 EA 其实还挂在图表上，先提醒一下。脚本清完后，EA 刷新时可能又画回来。
   string eaName = ChartGetString(0, CHART_EXPERT_NAME);
   if(eaName != "")
      Print("RemoveRiskManager: 当前图表仍挂着 EA: ", eaName, " 。请先删除 EA，再运行本脚本。");

   int deleted = ObjectsDeleteAll(0, "RM_");
   ChartSetInteger(0, CHART_MOUSE_SCROLL, true);
   ChartSetInteger(0, CHART_EVENT_MOUSE_MOVE, false);
   ChartRedraw(0);

   Print("RemoveRiskManager: 已删除 ", deleted, " 个残留对象");
   Comment("");
}
