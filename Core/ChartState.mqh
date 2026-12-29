// 只保存图表布局与新单默认值。已有订单的参数由 Trading/TradeRecords.mqh 管理。
#ifndef RM_CORE_CHARTSTATE_MQH
#define RM_CORE_CHARTSTATE_MQH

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

// 把当前面板状态存进 MT5 全局变量，换周期、重启 EA 后还能恢复。
void SaveState()
{
   GlobalVariableSet(ChartKey("RISK"), g_riskPercent);
   GlobalVariableSet(ChartKey("SL"), g_slPrice);
   GlobalVariableSet(ChartKey("TP1"), g_tp1Price);
   GlobalVariableSet(ChartKey("TP2"), g_tp2Price);
   GlobalVariableSet(ChartKey("ENTRY"), g_entryPrice);
   GlobalVariableSet(ChartKey("PARTIAL"), g_partialEnable ? 1.0 : 0.0);
   GlobalVariableSet(ChartKey("TRAIL"), g_trailMode);
   GlobalVariableSet(ChartKey("TR"), g_trailR);
   GlobalVariableSet(ChartKey("PCT"), g_tp1ClosePercent);
   GlobalVariableSet(ChartKey("BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(ChartKey("EXPIRY"), g_pendingExpiry);
   GlobalVariableSet(ChartKey("CANCELTP"), g_cancelIfTpHit ? 1.0 : 0.0);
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
   g_cancelIfTpHit   = InpCancelIfTpHit;

   if(GlobalVariableCheck(ChartKey("RISK")))
      g_riskPercent = ClampRisk(GlobalVariableGet(ChartKey("RISK")));
   if(GlobalVariableCheck(ChartKey("PARTIAL")))
      g_partialEnable = (GlobalVariableGet(ChartKey("PARTIAL")) > 0.5);
   int mode = (int)GlobalVariableGet(ChartKey("TRAIL"));
   g_trailMode = mode == TRAIL_TP2 || mode == TRAIL_TP3 ? (TrailMode)mode : FIXED_TP2;
   double distance = GlobalVariableGet(ChartKey("TR"));
   g_trailR = distance >= 0.1 && distance <= 99.9 ? distance : 1.0;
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
   if(GlobalVariableCheck(ChartKey("CANCELTP")))
      g_cancelIfTpHit = (GlobalVariableGet(ChartKey("CANCELTP")) > 0.5);
   if(GlobalVariableCheck(ChartKey("FOLD")))
      g_panelCollapsed = (GlobalVariableGet(ChartKey("FOLD")) > 0.5);
}

#endif // RM_CORE_CHARTSTATE_MQH
