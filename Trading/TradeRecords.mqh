// RM.O 保存未成交订单，RM.T 保存持仓。读写键名要与旧版本兼容。
#ifndef RM_TRADING_TRADERECORDS_MQH
#define RM_TRADING_TRADERECORDS_MQH

string PendingOrderKey(const ulong order, const string field)
{
   return "RM.O." + IntegerToString((long)order) + "." + field;
}

// 某一笔持仓自己的记录名，例如这张单的 TP1、是否已经部分平仓。
string TicketKey(const ulong ticket, const string field)
{
   return "RM.T." + IntegerToString((long)ticket) + "." + field;
}

void RememberPendingOrder(const ulong order, const bool partial)
{
   if(order == 0)
      return;
   GlobalVariableSet(PendingOrderKey(order, "TP1"), NormalizePrice(g_tp1Price));
   GlobalVariableSet(PendingOrderKey(order, "TP2"), partial ? NormalizePrice(g_tp2Price) : 0.0);
   GlobalVariableSet(PendingOrderKey(order, "PCT"), g_tp1ClosePercent);
   GlobalVariableSet(PendingOrderKey(order, "BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(PendingOrderKey(order, "PART"), partial ? 1.0 : 0.0);
   GlobalVariableSet(PendingOrderKey(order, "ENTRY"), NormalizePrice(g_entryPrice));
   GlobalVariableSet(PendingOrderKey(order, "SL"), NormalizePrice(g_slPrice));
}

// 原生拖单由 MT5 直接发给服务器。只读取确认后的价格，绝不再发反向改单。
// 只有入场、SL、TP2 确实等距平移，才把本地 TP1 平移相同距离。
void SyncPendingTargets(const ulong order, const double entry, const double sl, const double tp)
{
   if(!GlobalVariableCheck(PendingOrderKey(order, "PART")) ||
      !GlobalVariableCheck(PendingOrderKey(order, "TP1")) || entry <= 0.0)
      return;
   bool partial = GlobalVariableGet(PendingOrderKey(order, "PART")) > 0.5;
   double oldEntry = GlobalVariableGet(PendingOrderKey(order, "ENTRY"));
   double oldSL = GlobalVariableGet(PendingOrderKey(order, "SL"));
   double oldTP = GlobalVariableGet(PendingOrderKey(order, partial ? "TP2" : "TP1"));
   if(entry == oldEntry && sl == oldSL && tp == oldTP)
      return;

   double delta = entry - oldEntry;
   double tolerance = TickSize() * 0.25;
   if(partial && oldEntry > 0.0 && oldSL > 0.0 && oldTP > 0.0 && sl > 0.0 && tp > 0.0 &&
      MathAbs(delta) > tolerance && MathAbs(sl - oldSL - delta) < tolerance && MathAbs(tp - oldTP - delta) < tolerance)
   {
      double tp1 = GlobalVariableGet(PendingOrderKey(order, "TP1"));
      if(tp1 > 0.0)
         GlobalVariableSet(PendingOrderKey(order, "TP1"), NormalizePrice(tp1 + delta));
   }
   GlobalVariableSet(PendingOrderKey(order, "ENTRY"), entry);
   GlobalVariableSet(PendingOrderKey(order, "SL"), sl);
   GlobalVariableSet(PendingOrderKey(order, partial ? "TP2" : "TP1"), tp);
   Print("RiskManager: ", TicketText(order), " 同步挂单 入场=", entry, " SL=", sl,
         " TP1=", GlobalVariableGet(PendingOrderKey(order, "TP1")), " 服务器TP=", tp);
}

// 订单号与持仓号可能不同。成交时转移原挂单的整套计划，不用当前面板的默认值覆盖。
void CopyPendingToPosition(const ulong order, const ulong ticket)
{
   if(order == 0 || ticket == 0 || !GlobalVariableCheck(PendingOrderKey(order, "TP1")))
      return;
   // 改单后立即成交时可能来不及刷新图表。按最终订单价格补同步，不用滑点后的成交价推算。
   if(HistoryOrderSelect(order) && HistoryOrderGetInteger(order, ORDER_STATE) == ORDER_STATE_FILLED &&
      HistoryOrderGetString(order, ORDER_SYMBOL) == _Symbol && HistoryOrderGetInteger(order, ORDER_MAGIC) == (long)InpMagic)
      SyncPendingTargets(order, HistoryOrderGetDouble(order, ORDER_PRICE_OPEN),
                         HistoryOrderGetDouble(order, ORDER_SL), HistoryOrderGetDouble(order, ORDER_TP));
   GlobalVariableSet(TicketKey(ticket, "TP1"), GlobalVariableGet(PendingOrderKey(order, "TP1")));
   GlobalVariableSet(TicketKey(ticket, "TP2"), GlobalVariableGet(PendingOrderKey(order, "TP2")));
   GlobalVariableSet(TicketKey(ticket, "PCT"), GlobalVariableGet(PendingOrderKey(order, "PCT")));
   GlobalVariableSet(TicketKey(ticket, "BE"), GlobalVariableGet(PendingOrderKey(order, "BE")));
   GlobalVariableSet(TicketKey(ticket, "PART"), GlobalVariableGet(PendingOrderKey(order, "PART")));
   GlobalVariableSet(TicketKey(ticket, "DONE"), 0.0);
   ForgetPendingOrder(order);
}

// 挂单成交、撤单或到期后，清掉当时记下的止盈设置。
void ForgetPendingOrder(const ulong order)
{
   if(order == 0)
      return;
   GlobalVariableDel(PendingOrderKey(order, "TP1"));
   GlobalVariableDel(PendingOrderKey(order, "TP2"));
   GlobalVariableDel(PendingOrderKey(order, "PCT"));
   GlobalVariableDel(PendingOrderKey(order, "BE"));
   GlobalVariableDel(PendingOrderKey(order, "PART"));
   GlobalVariableDel(PendingOrderKey(order, "ENTRY"));
   GlobalVariableDel(PendingOrderKey(order, "SL"));
}

// 开仓成功后，把这张单当时的止盈设置记下来。
// 接管或开仓后，拖线会再通过 ApplyLinesToManagedPositions() 同步到这些持仓。
void RememberTrade(const ulong ticket, const bool partial)
{
   if(ticket == 0)
      return;
   GlobalVariableSet(TicketKey(ticket, "TP1"), NormalizePrice(g_tp1Price));
   GlobalVariableSet(TicketKey(ticket, "TP2"), partial ? NormalizePrice(g_tp2Price) : 0.0);
   GlobalVariableSet(TicketKey(ticket, "PCT"), g_tp1ClosePercent);
   GlobalVariableSet(TicketKey(ticket, "BE"), g_moveBE ? 1.0 : 0.0);
   GlobalVariableSet(TicketKey(ticket, "PART"), partial ? 1.0 : 0.0);
   GlobalVariableSet(TicketKey(ticket, "DONE"), 0.0);
}

// 记录不全时只告警，不拿当前图表的价格猜这笔持仓的止盈目标。
bool TradeArmed(const ulong ticket)
{
   if(!GlobalVariableCheck(TicketKey(ticket, "TP1")) || !GlobalVariableCheck(TicketKey(ticket, "PART")))
      return false;
   if(GlobalVariableGet(TicketKey(ticket, "PART")) <= 0.5)
      return true;  // 整单使用服务器 TP1，不需要本地再发平仓请求。
   double pct = GlobalVariableGet(TicketKey(ticket, "PCT"));
   return pct > 0.0 && pct < 100.0 && GlobalVariableCheck(TicketKey(ticket, "DONE"));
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
   GlobalVariableDel(TicketKey(ticket, "TP1RETRY"));
}

// 全局变量跨图表共享。不能因为一张挂单从活动列表消失就删除它，成交回调可能还没到。
void CleanupTradeRecords()
{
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
      if(ticket > 0 && !PositionSelectByTicket(ticket) && PositionTicketByIdentifier(ticket) == 0)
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
      // 从活动订单消失不代表撤单。成交消息和持仓可能稍后才到。
      if(HistoryOrderSelect(orderTicket))
      {
         long state = HistoryOrderGetInteger(orderTicket, ORDER_STATE);
         if(state == ORDER_STATE_CANCELED || state == ORDER_STATE_EXPIRED || state == ORDER_STATE_REJECTED)
            ForgetPendingOrder(orderTicket);
      }
   }
}

#endif // RM_TRADING_TRADERECORDS_MQH
