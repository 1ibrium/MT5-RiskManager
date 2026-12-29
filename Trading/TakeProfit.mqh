// 每次检查都使用该持仓的记录，不能拿面板的默认比例覆盖已经开出的单。
#ifndef RM_TRADING_TAKEPROFIT_MQH
#define RM_TRADING_TAKEPROFIT_MQH

long g_tp1StartMsc = 0;

// 先看当前报价，再补查事件合并或处理其他持仓期间经过的逐笔报价。
// 调用方持有票号锁。启动时已有的仓位从本次监控起点开始，不追溯安装前行情。
bool ChartTouchedTP1(const ulong ticket, const bool buy, const double target, const MqlTick &latest)
{
   if(g_tp1StartMsc <= 0)
      g_tp1StartMsc = latest.time_msc;
   bool useLast = TP1UsesLast();
   double price = useLast ? latest.last : latest.bid;
   if(TP1Touched(buy, target, price))
      return true;

   string key = TicketKey(ticket, "TSCAN");
   long from = (long)GlobalVariableGet(key);
   long opened = PositionGetInteger(POSITION_TIME_MSC);
   if(from < opened)
      from = opened;
   if(from < g_tp1StartMsc)
      from = g_tp1StartMsc + 1;
   if(from <= 0 || latest.time_msc <= from)
      return false;

   MqlTick ticks[];
   ResetLastError();
   int count = CopyTicksRange(_Symbol, ticks, COPY_TICKS_ALL, (ulong)from, (ulong)latest.time_msc);
   int error = GetLastError();
   for(int i = 0; i < count; i++)
   {
      double observed = useLast ? ticks[i].last : ticks[i].bid;
      if(!TP1Touched(buy, target, observed))
         continue;
      Print("RiskManager: [TP1] ", TicketText(ticket), " 逐笔触价=", observed,
            " 报价时间毫秒=", ticks[i].time_msc, " 目标=", target);
      return true;
   }
   if(count > 0 && error == 0)
      GlobalVariableSet(key, (double)latest.time_msc);
   else
      SetAlertStatus(TicketText(ticket) + " TP1 逐笔报价不完整，继续检查");
   return false;
}

// 拆不开时必须用该持仓自己的 TP1，不能把 TP2 当作备用全平价。
// 实际成交量可能少于申请量，或在 TP1 前被手动减仓。只用这笔持仓自己的 TP1。
// 未到价先改服务器止盈；若到价时还没改成功，才尝试按当前剩余手数全平。
void UseFullTP1(const ulong ticket, const double tp1, const bool hit)
{
   if(!PositionSelectByTicket(ticket))
      return;
   string retryKey = TicketKey(ticket, "TP1RETRY");
   if(PositionGetDouble(POSITION_TP) != tp1)
   {
      // 正数表示上次改 TP，负数表示上次请求全平。到价时不等改 TP 的冷却时间。
      double last = GlobalVariableGet(retryKey);
      double now = (double)TimeCurrent();
      if((hit ? last < 0 : last > 0) && now - MathAbs(last) < 5.0)
         return;
      GlobalVariableSet(retryKey, hit ? -now : now);
      if(hit)
      {
         if(SubmitTP1Exit(ticket, PositionGetDouble(POSITION_VOLUME), 0.0, false))
            SetStatus(TicketText(ticket) + " 无法拆分，已请求 TP1 全平");
         return;
      }
      if(!ModifySLTP(ticket, PositionGetDouble(POSITION_SL), tp1))
      {
         SetAlertStatus(TicketText(ticket) + " 设置 TP1 全平失败，请核对止盈");
         return;
      }
      if(!PositionSelectByTicket(ticket) || PositionGetDouble(POSITION_TP) != tp1)
         return;  // 等服务器确认，不能提前停止监控。
   }
   GlobalVariableDel(retryKey);
   GlobalVariableSet(TicketKey(ticket, "TRAIL"), FIXED_TP2);
   GlobalVariableSet(TicketKey(ticket, "PART"), 0.0);
   GlobalVariableSet(TicketKey(ticket, "TP2"), 0.0);
   SetStatus(TicketText(ticket) + " 无法拆分，服务器 TP1 全平 " + DoubleToString(tp1, _Digits));
}

// 报价与 200ms 定时器共用这一入口。先恢复订单记录，再按持仓号检查，最后清理失效记录。
// 部分止盈管理。日志只观察判断过程，不改变触发价、平仓量或重试规则。
void ManageOpenTrades(const string source = "tick")
{
   string warning = "";
   for(int n = 0; n < ArraySize(g_tp1Traces); n++)
      g_tp1Traces[n].seen = false;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(!IsManagedTicket(ticket))
         continue;
      if(!TradeArmed(ticket) && !RecoverTrade(ticket))
      {
         TraceTP1(ticket, source, "记录不完整", 0, 0, 0, 0);
         warning = TicketText(ticket) + " 止盈记录不完整，请核对";
         continue;
      }

      // 同一终端的另一张图表可能刚刚减仓。先拿锁，再重新选中并读取 DONE、余量。
      // 离开本轮作用域时 TradeGuard 自动释放，包括 continue 和失败返回。
      TradeGuard guard;
      if(!guard.Acquire(ticket) || !IsManagedTicket(ticket) || !TradeArmed(ticket))
         continue;
      bool partial = (GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5);
      bool done    = (GlobalVariableGet(TicketKey(ticket, "DONE")) > 0.5);
      if(partial)
         ManageTrailingStop(ticket);
      if(!partial || done)
      {
         TraceTP1(ticket, source, done ? "已执行" : "整单止盈", GlobalVariableGet(TicketKey(ticket, "TP1")), 0, 0, 0);
         continue;
      }

      double tp1 = NormalizePrice(GlobalVariableGet(TicketKey(ticket, "TP1")));
      if(ExitPending(ticket))
      {
         TraceTP1(ticket, source, "核对成交", tp1, BidPrice(), AskPrice(), 0);
         ReconcileTP1Exit(ticket);
         continue;
      }
      if(GlobalVariableGet(TicketKey(ticket, "XCOOL")) > (double)TimeLocal())
         continue;
      double pct = GlobalVariableGet(TicketKey(ticket, "PCT"));
      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      MqlTick latest = {};
      if(!SymbolInfoTick(_Symbol, latest) || latest.time_msc <= 0)
         continue;
      double bid = latest.bid;
      double ask = latest.ask;
      // TP1 必须在开仓价的盈利一侧，避免被拖到错误一侧后立刻误平仓。
      double openPrice = PositionGetDouble(POSITION_PRICE_OPEN);
      bool isBuy = (ptype == POSITION_TYPE_BUY);
      if(tp1 <= 0.0 || (isBuy ? tp1 <= openPrice : tp1 >= openPrice))
      {
         TraceTP1(ticket, source, "方向无效", tp1, bid, ask, 0);
         warning = TicketText(ticket) + " TP1 方向无效，请核对";
         continue;
      }
      if(bid <= 0.0 || ask <= 0.0)
      {
         TraceTP1(ticket, source, "报价无效", tp1, bid, ask, 0);
         continue;
      }
      double volume = PositionGetDouble(POSITION_VOLUME);
      if(volume <= 0.0 || SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN) <= 0.0
         || SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP) <= 0.0 || SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX) <= 0.0)
      {
         TraceTP1(ticket, source, "手数无效", tp1, bid, ask, 0);
         warning = TicketText(ticket) + " 无法读取手数规则，请核对";
         continue;
      }
      double closeVol = PartialCloseLots(volume, pct);
      if(closeVol <= 0.0)
      {
         bool hit = isBuy ? bid >= tp1 : ask <= tp1;
         TraceTP1(ticket, source, hit ? "触发全平" : "无法拆分", tp1, bid, ask, volume);
         UseFullTP1(ticket, tp1, hit);
         continue;
      }
      bool hit = ChartTouchedTP1(ticket, isBuy, tp1, latest);
      TraceTP1(ticket, source, hit ? "触发部分平仓" : "等待", tp1, bid, ask, closeVol);
      if(!hit)
         continue;

      double target = NormalizeDouble(volume - closeVol, VolumeDigits());
      if(SubmitTP1Exit(ticket, volume, target, false))
         ReconcileTP1Exit(ticket);
   }
   for(int n = ArraySize(g_tp1Traces) - 1; n >= 0; n--)
      if(!g_tp1Traces[n].seen)
         ArrayRemove(g_tp1Traces, n, 1);
   if(warning != "")
      SetAlertStatus(warning);
   else if(!g_statusAlert)
      g_lastAlert = "";

   CleanupTradeRecords();
}

#endif // RM_TRADING_TAKEPROFIT_MQH
