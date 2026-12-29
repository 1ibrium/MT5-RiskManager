// 状态栏、告警与按持仓采样的 TP1 日志。采样不能代替真实成交回执。
#ifndef RM_CORE_LOGGER_MQH
#define RM_CORE_LOGGER_MQH

string TicketText(const ulong ticket)
{
   return "#" + IntegerToString((long)ticket);
}

// 更新状态栏，同时写到 MT5 的“专家”日志里，方便事后查看。
void SetStatusLevel(const string text, const bool alert)
{
   bool changed = (text != g_status || alert != g_statusAlert);
   g_status = text;
   g_statusAlert = alert;
   if(g_panelReady)
      SetLabel(Obj("STATUS"), g_status, g_statusAlert ? clrTomato : clrSilver);
   if(changed)
      Print("RiskManager: ", text);
}

void SetStatus(const string text)
{
   SetStatusLevel(text, false);
}

// 实盘上部分止盈没就绪时，状态栏变红并弹窗，避免再静默跳过。
void SetAlertStatus(const string text)
{
   if(text != g_lastAlert)
   {
      Alert("RiskManager: ", text);
      g_lastAlert = text;
   }
   SetStatusLevel(text, true);
}

// 每个图表、每张持仓独立统计。采样统计与逐笔触价记录分开。
struct TP1Trace
{
   ulong ticket, lastCheck, lastLog, maxGap;
   string state;
   double target, highBid, lowBid, lowAsk;
   int samples;
   bool seen;
};
TP1Trace g_tp1Traces[];

void TraceTP1(const ulong ticket, const string source, const string state, const double target,
              const double bid, const double ask, const double closeLots)
{
   int i = 0;
   int total = ArraySize(g_tp1Traces);
   while(i < total && g_tp1Traces[i].ticket != ticket)
      i++;
   if(i == total)
   {
      if(ArrayResize(g_tp1Traces, total + 1) < 0)
         return;
      ZeroMemory(g_tp1Traces[i]);
      g_tp1Traces[i].ticket = ticket;
   }

   ulong now = GetTickCount64();
   ulong gap = g_tp1Traces[i].lastCheck == 0 ? 0 : now - g_tp1Traces[i].lastCheck;
   g_tp1Traces[i].seen = true;
   g_tp1Traces[i].lastCheck = now;
   if(gap > g_tp1Traces[i].maxGap)
      g_tp1Traces[i].maxGap = gap;
   if(bid > 0.0 && ask > 0.0)
   {
      if(g_tp1Traces[i].samples == 0 || bid > g_tp1Traces[i].highBid)
         g_tp1Traces[i].highBid = bid;
      if(g_tp1Traces[i].samples == 0 || bid < g_tp1Traces[i].lowBid)
         g_tp1Traces[i].lowBid = bid;
      if(g_tp1Traces[i].samples == 0 || ask < g_tp1Traces[i].lowAsk)
         g_tp1Traces[i].lowAsk = ask;
      g_tp1Traces[i].samples++;
   }
   // 开始、状态或目标变化、长时间没检查时立即记录。正常等待每分钟汇总一次。
   bool changed = state != g_tp1Traces[i].state || target != g_tp1Traces[i].target;
   if(!changed && (state != "等待" || (gap < 1000 && now - g_tp1Traces[i].lastLog < 60000)))
      return;
   // 日志可能在历史查询或切换持仓后调用，不借用调用者上一次选中的持仓。
   if(!PositionSelectByTicket(ticket))
      return;
   Print("RiskManager: [TP1] ", TicketText(ticket), " ", state, " chart=", ChartID(), " 来源=", source,
         " 方向=", (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY ? "BUY" : "SELL"), " 图表=", TP1UsesLast() ? "Last" : "Bid",
         " TP1=", target, " Bid=", bid, " Ask=", ask, " 报价时间毫秒=", SymbolInfoInteger(_Symbol, SYMBOL_TIME_MSC),
         " 持仓=", PositionGetDouble(POSITION_VOLUME), " 拟平=", closeLots,
         " PART=", GlobalVariableGet(TicketKey(ticket, "PART")), " DONE=", GlobalVariableGet(TicketKey(ticket, "DONE")),
         " PCT=", GlobalVariableGet(TicketKey(ticket, "PCT")), " BE=", GlobalVariableGet(TicketKey(ticket, "BE")),
         " 样本=", g_tp1Traces[i].samples, " 最高Bid=", g_tp1Traces[i].highBid, " 最低Bid=", g_tp1Traces[i].lowBid, " 最低Ask=", g_tp1Traces[i].lowAsk,
         " 最大检查间隔ms=", g_tp1Traces[i].maxGap, " 连接=", TerminalInfoInteger(TERMINAL_CONNECTED),
         " 交易权限(终端/EA/账户/专家)=", TerminalInfoInteger(TERMINAL_TRADE_ALLOWED), "/", MQLInfoInteger(MQL_TRADE_ALLOWED),
         "/", AccountInfoInteger(ACCOUNT_TRADE_ALLOWED), "/", AccountInfoInteger(ACCOUNT_TRADE_EXPERT));
   g_tp1Traces[i].state = state;
   g_tp1Traces[i].target = target;
   g_tp1Traces[i].lastLog = now;
   g_tp1Traces[i].samples = 0;
   g_tp1Traces[i].maxGap = 0;
   g_tp1Traces[i].highBid = 0.0;
   g_tp1Traces[i].lowAsk = 0.0;
}

#endif // RM_CORE_LOGGER_MQH
