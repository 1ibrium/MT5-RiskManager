// 交易事件负责同步挂单和交接止盈记录；重新加载后由恢复路径补齐。
#ifndef RM_TRADING_TRADEEVENTS_MQH
#define RM_TRADING_TRADEEVENTS_MQH

// 挂单成交后，把下单时记下的 TP1 / TP2 交给新持仓。
void HandleTradeUpdate(const MqlTradeTransaction &trans)
{
   if(trans.type == TRADE_TRANSACTION_ORDER_UPDATE && trans.symbol == _Symbol &&
      OrderSelect(trans.order) && OrderGetInteger(ORDER_MAGIC) == (long)InpMagic &&
      OrderGetInteger(ORDER_STATE) == ORDER_STATE_PLACED)
   {
      SyncPendingTargets(trans.order, OrderGetDouble(ORDER_PRICE_OPEN), OrderGetDouble(ORDER_SL), OrderGetDouble(ORDER_TP));
      if(g_dragging == RM_LINE_NONE)
         UpdatePanel();
      return;
   }
   if(trans.type != TRADE_TRANSACTION_DEAL_ADD)
      return;
   if(trans.symbol == _Symbol)
      RefreshEntryLock();
   if(!SelectHistoryDeal(trans.deal))
      return;
   if(HistoryDealGetString(trans.deal, DEAL_SYMBOL) != _Symbol)
      return;
   if((ENUM_DEAL_ENTRY)HistoryDealGetInteger(trans.deal, DEAL_ENTRY) != DEAL_ENTRY_IN)
      return;

   ulong ident = (ulong)HistoryDealGetInteger(trans.deal, DEAL_POSITION_ID);
   ulong order = (ulong)HistoryDealGetInteger(trans.deal, DEAL_ORDER);
   ulong ticket = PositionTicketByIdentifier(ident);
   if(ticket == 0)
      ticket = ident;
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return;
   if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic
      && HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != (long)InpMagic)
      return;
   if(GlobalVariableCheck(TicketKey(ticket, "TP1")))
      return;

   CopyPendingToPosition(order, ticket);
   if(!GlobalVariableCheck(TicketKey(ticket, "TP1")))
      CopyPendingToPosition(ident, ticket);
   if(!TradeArmed(ticket))
      SetAlertStatus("危险：持仓 " + TicketText(ticket) + " 成交后未接上止盈记录");
}

// TP1 可能直接触发整单平仓。只能恢复能对应到本持仓的记录，不能猜测止盈价。
void RecoverPendingFills()
{
   int recovered = 0;
   ulong recoveredTicket = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic)
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      if(GlobalVariableCheck(TicketKey(ticket, "TP1")) && GlobalVariableCheck(TicketKey(ticket, "PART")))
         continue;

      ulong ident = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
      if(GlobalVariableCheck(PendingOrderKey(ident, "TP1")))
         CopyPendingToPosition(ident, ticket);

      if(TradeArmed(ticket))
      {
         recovered++;
         recoveredTicket = ticket;
      }
   }

   if(recovered == 1)
      SetStatus("已恢复持仓 " + TicketText(recoveredTicket) + " 的止盈设置");
   else if(recovered > 1)
      SetStatus("已恢复 " + IntegerToString(recovered) + " 笔持仓的止盈设置");
}

#endif // RM_TRADING_TRADEEVENTS_MQH
