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
   if(ticket == 0 || !PositionSelectByTicket(ticket))
      return;
   if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic
      || HistoryDealGetInteger(trans.deal, DEAL_MAGIC) != (long)InpMagic)
      return;
   if(TradeArmed(ticket))
      return;

   // 交易回调可能先于发送方保存计划到达。下一次持仓检查仍会尝试恢复。
   CopyPendingToPosition(order, ticket, ident);
}

// 仅在正常持仓检查发现缺失时查历史。尽量避免每次报价都额外扫描全部持仓。
bool RecoverTrade(const ulong ticket)
{
   if(!PositionSelectByTicket(ticket) || PositionGetString(POSITION_SYMBOL) != _Symbol ||
      PositionGetInteger(POSITION_MAGIC) != (long)InpMagic)
      return false;
   ulong ident = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   ulong order = SavedEntryOrder(ident);
   if(order != 0)
      CopyPendingToPosition(order, ticket, ident);
   if(!TradeArmed(ticket))
      return false;
   SetStatus("已恢复持仓 " + TicketText(ticket) + " 的止盈设置");
   return true;
}

// 只在 EA 启动时主动恢复一次，之后由成交回调和逐单检查接力。
void RecoverPendingFills()
{
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket != 0 && !TradeArmed(ticket))
         RecoverTrade(ticket);
   }
}

#endif // RM_TRADING_TRADEEVENTS_MQH
