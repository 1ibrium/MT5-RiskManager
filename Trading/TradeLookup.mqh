// 查找订单、成交和持仓。MT5 的 Select/GetTicket 会改变后续 GetDouble 等接口读取的对象。
#ifndef RM_TRADING_TRADELOOKUP_MQH
#define RM_TRADING_TRADELOOKUP_MQH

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

// 有的经纪商挂单成功后不回传订单号，这时按本 EA 最新一张挂单补上。
ulong FindNewestPendingTicket()
{
   ulong newest = 0;
   datetime newestTime = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong ticket = OrderGetTicket(i);
      if(ticket == 0 || !OrderSelect(ticket))
         continue;
      if(OrderGetInteger(ORDER_MAGIC) != (long)InpMagic)
         continue;
      if(OrderGetString(ORDER_SYMBOL) != _Symbol)
         continue;
      ENUM_ORDER_TYPE type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
      if(type != ORDER_TYPE_BUY_LIMIT && type != ORDER_TYPE_BUY_STOP && type != ORDER_TYPE_BUY_STOP_LIMIT
         && type != ORDER_TYPE_SELL_LIMIT && type != ORDER_TYPE_SELL_STOP && type != ORDER_TYPE_SELL_STOP_LIMIT)
         continue;
      datetime t = (datetime)OrderGetInteger(ORDER_TIME_SETUP);
      if(t >= newestTime)
      {
         newestTime = t;
         newest = ticket;
      }
   }
   return newest;
}

// 用持仓识别号找回当前持仓号。识别号通常等于开仓订单号，持仓号偶尔会不一样。
ulong PositionTicketByIdentifier(const ulong ident)
{
   if(ident == 0)
      return 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if((ulong)PositionGetInteger(POSITION_IDENTIFIER) == ident)
         return ticket;
   }
   return 0;
}

bool SelectHistoryDeal(const ulong deal)
{
   if(deal == 0)
      return false;
   if(HistoryDealSelect(deal))
      return true;
   HistorySelect(TimeCurrent() - 86400, TimeCurrent() + 60);
   return HistoryDealSelect(deal);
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

#endif // RM_TRADING_TRADELOOKUP_MQH
