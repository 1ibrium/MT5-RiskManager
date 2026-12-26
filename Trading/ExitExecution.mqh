// TP1 执行账本。这里的函数在 TradeGuard 保护下调用；不能从回调里再次发平仓单。
// XBASE = 本次发送前手数，XGOAL = 原计划最终剩余手数，XREF = 本次平仓订单号。
// 例如 0.20 平 0.10，若仅成交 0.06，目标仍是留 0.10，不能再按 0.14 的 50% 平仓。
#ifndef RM_TRADING_EXITEXECUTION_MQH
#define RM_TRADING_EXITEXECUTION_MQH

bool ExitPending(const ulong ticket)
{
   return GlobalVariableCheck(TicketKey(ticket, "XGOAL"));
}

void ClearExit(const ulong ticket)
{
   GlobalVariableDel(TicketKey(ticket, "XGOAL"));
   GlobalVariableDel(TicketKey(ticket, "XBASE"));
   GlobalVariableDel(TicketKey(ticket, "XREF"));
   GlobalVariableDel(TicketKey(ticket, "XTIME"));
   GlobalVariableDel(TicketKey(ticket, "XRETRY"));
}

// 先把“正在发送”持久化。若终端在请求期间退出，重载后只会提示核对，不会盲目重发。
bool SubmitTP1Exit(const ulong ticket, const double before, const double target, const bool retry)
{
   double lots = NormalizeDouble(before - target, VolumeDigits());
   if(lots <= 0.0 || NormalizeVolumeDown(lots) != lots ||
      (target > 0.0 && NormalizeVolumeDown(target) != target))
   {
      SetAlertStatus(TicketText(ticket) + " TP1 差额不符合手数规则，请核对");
      return false;
   }
   if(GlobalVariableSet(TicketKey(ticket, "XREF"), 0.0) == 0 ||
      GlobalVariableSet(TicketKey(ticket, "XBASE"), before) == 0 ||
      GlobalVariableSet(TicketKey(ticket, "XTIME"), (double)TimeLocal()) == 0 ||
      GlobalVariableSet(TicketKey(ticket, "XRETRY"), retry ? 1.0 : 0.0) == 0 ||
      GlobalVariableSet(TicketKey(ticket, "XGOAL"), target) == 0)
   {
      SetAlertStatus(TicketText(ticket) + " 无法保存减仓计划，未发送");
      return false;
   }
   GlobalVariablesFlush();
   MqlTradeResult res = {};
   bool accepted = CloseVolume(ticket, lots, before, res);
   if(!accepted && res.order == 0 && res.deal == 0 && DefiniteRejection(res.retcode) && !retry)
   {
      ClearExit(ticket);
      GlobalVariableSet(TicketKey(ticket, "XCOOL"), (double)TimeLocal() + 5.0);
      SetStatus(TicketText(ticket) + " TP1 请求被拒，5 秒后重新检查");
      return false;
   }

   // 终端全局变量只存 double。无法无损保存单号时保持未决，不拿近似单号查历史。
   ulong order = ReceiptOrder(res);
   if(order == 0 || order > 9007199254740991 ||
      GlobalVariableSet(TicketKey(ticket, "XREF"), (double)order) == 0)
   {
      SetAlertStatus(TicketText(ticket) + " TP1 回执未确认，暂停重发，请核对");
      return false;
   }
   GlobalVariablesFlush();
   return true;
}

// 同一平仓订单可能拆成多笔成交。只计算本订单、本持仓的出场，不把手动减仓算进来。
bool ReadExitFills(const ulong order, const ulong ident, double &filled)
{
   filled = 0.0;
   if(order == 0 || ident == 0 || OrderSelect(order) || !HistoryOrderSelect(order))
      return false;
   long state = HistoryOrderGetInteger(order, ORDER_STATE);
   if(state != ORDER_STATE_FILLED && state != ORDER_STATE_CANCELED && state != ORDER_STATE_EXPIRED)
      return false;
   double executed = HistoryOrderGetDouble(order, ORDER_VOLUME_INITIAL) - HistoryOrderGetDouble(order, ORDER_VOLUME_CURRENT);
   if(executed <= 0.0 || HistoryOrderGetString(order, ORDER_SYMBOL) != _Symbol ||
      HistoryOrderGetInteger(order, ORDER_MAGIC) != (long)InpMagic ||
      (ulong)HistoryOrderGetInteger(order, ORDER_POSITION_ID) != ident || !HistorySelectByPosition(ident))
      return false;
   for(int i = 0; i < HistoryDealsTotal(); i++)
   {
      ulong deal = HistoryDealGetTicket(i);
      if(deal == 0 || (ulong)HistoryDealGetInteger(deal, DEAL_ORDER) != order)
         continue;
      if(HistoryDealGetInteger(deal, DEAL_ENTRY) != DEAL_ENTRY_OUT ||
         HistoryDealGetString(deal, DEAL_SYMBOL) != _Symbol ||
         HistoryDealGetInteger(deal, DEAL_MAGIC) != (long)InpMagic ||
         (ulong)HistoryDealGetInteger(deal, DEAL_POSITION_ID) != ident)
         return false;
      filled += HistoryDealGetDouble(deal, DEAL_VOLUME);
   }
   // 订单先到、分笔成交后到时，不能仅凭当前可见的几笔成交去补差额。
   return MathAbs(executed - filled) <= SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP) * 0.0001;
}

// 返回后本轮不能再走普通 TP1 分支。未决时继续核对，即使价格已回撤也能确认先前的成交。
void ReconcileTP1Exit(const ulong ticket)
{
   if(!PositionSelectByTicket(ticket))
      return;
   ulong ident = (ulong)PositionGetInteger(POSITION_IDENTIFIER);
   ulong order = (ulong)GlobalVariableGet(TicketKey(ticket, "XREF"));
   double before = GlobalVariableGet(TicketKey(ticket, "XBASE"));
   double target = GlobalVariableGet(TicketKey(ticket, "XGOAL"));
   double age = (double)TimeLocal() - GlobalVariableGet(TicketKey(ticket, "XTIME"));
   double filled = 0.0;
   bool finalOrder = ReadExitFills(order, ident, filled);
   if(!PositionSelectByTicket(ticket) || (ulong)PositionGetInteger(POSITION_IDENTIFIER) != ident)
      return;
   double current = PositionGetDouble(POSITION_VOLUME);
   ExitDecision decision = CheckExitVolume(before, target, current, filled, finalOrder,
                                          SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
   if(decision == EXIT_WAIT || decision == EXIT_CONFLICT)
   {
      if(age >= 5.0 || decision == EXIT_CONFLICT)
         SetAlertStatus(TicketText(ticket) + " TP1 成交与余量未核实，暂停重发，请核对");
      return;
   }
   ENUM_POSITION_TYPE side = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   if(decision == EXIT_SHORT)
   {
      // 仅当上一单已经结束、差额可拆、价格仍满足 TP1，才允许补一次差额。
      if(target <= 0.0 || !GlobalVariableCheck(TicketKey(ticket, "XRETRY")) ||
         GlobalVariableGet(TicketKey(ticket, "XRETRY")) > 0.5)
      {
         SetAlertStatus(TicketText(ticket) + " TP1 仍未足额成交，请人工核对");
         return;
      }
      double tp1 = GlobalVariableGet(TicketKey(ticket, "TP1"));
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      bool buy = side == POSITION_TYPE_BUY;
      double price = buy ? BidPrice() : AskPrice();
      if(tp1 <= 0.0 || price <= 0.0 || (buy ? (tp1 <= open || price < tp1) : (tp1 >= open || price > tp1)))
      {
         SetStatus(TicketText(ticket) + " TP1 部分成交，等待再次到价补差额");
         return;
      }
      Print("RiskManager: ", TicketText(ticket), " TP1 已成交=", filled, " 仅补差额=", current - target);
      SubmitTP1Exit(ticket, current, target, true);
      return;
   }
   if(!GlobalVariableSetOnCondition(TicketKey(ticket, "DONE"), 1.0, 0.0))
   {
      SetAlertStatus(TicketText(ticket) + " 减仓已成交，但完成状态未保存，请核对");
      return;
   }
   ClearExit(ticket);
   GlobalVariablesFlush();
   MoveStopToBreakEven(ticket, side, GlobalVariableGet(TicketKey(ticket, "BE")) > 0.5);
   SetStatus(TicketText(ticket) + " TP1 减仓已核实，剩 " + DoubleToString(current, VolumeDigits()) + " 手");
}

#endif // RM_TRADING_EXITEXECUTION_MQH
