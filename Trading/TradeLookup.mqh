// 查找订单、成交和持仓。MT5 的 Select/GetTicket 会改变后续 GetDouble 等接口读取的对象。
#ifndef RM_TRADING_TRADELOOKUP_MQH
#define RM_TRADING_TRADELOOKUP_MQH

// 同一秒可以有多笔成交，时间排序不能证明归属。只信本次请求返回的 order / deal。
ulong ReceiptOrder(const MqlTradeResult &res)
{
   ulong dealOrder = 0;
   if(res.deal != 0 && SelectHistoryDeal(res.deal))
   {
      if(HistoryDealGetString(res.deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(res.deal, DEAL_MAGIC) != (long)InpMagic)
         return 0;
      dealOrder = (ulong)HistoryDealGetInteger(res.deal, DEAL_ORDER);
   }
   return MatchedOrder(res.order, dealOrder);
}

// 订单可能已受理但尚未产生持仓，此时保留 RM.O 计划，交由成交回调或恢复路径处理。
ulong EntryIdentifier(const ulong order, const ulong deal)
{
   if(deal != 0 && SelectHistoryDeal(deal))
   {
      if((ulong)HistoryDealGetInteger(deal, DEAL_ORDER) != order ||
         HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN ||
         HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic)
         return 0;
      return (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID);
   }
   if(order != 0 && HistoryOrderSelect(order) && HistoryOrderGetString(order, ORDER_SYMBOL) == _Symbol &&
      HistoryOrderGetInteger(order, ORDER_MAGIC) == (long)InpMagic)
      return (ulong)HistoryOrderGetInteger(order, ORDER_POSITION_ID);
   return 0;
}

// 仅在持仓缺少计划时查历史。同一持仓有多个不同候选计划时不猜。
ulong SavedEntryOrder(const ulong ident)
{
   if(ident == 0 || !HistorySelectByPosition(ident))
      return 0;
   ulong match = 0;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0 || HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_IN ||
         HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic)
         continue;
      ulong order = (ulong)HistoryDealGetInteger(deal, DEAL_ORDER);
      if(!GlobalVariableCheck(PendingOrderKey(order, "PART")))
         continue;
      if(match != 0 && match != order)
         return 0;
      match = order;
   }
   return match;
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
      if(PositionGetString(POSITION_SYMBOL) == _Symbol && (ulong)PositionGetInteger(POSITION_IDENTIFIER) == ident)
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
