// 市价开仓、接管、单线修改、批量平仓。是否能改单取决于单号绑定及管理权限。
#ifndef RM_TRADING_POSITIONMANAGER_MQH
#define RM_TRADING_POSITIONMANAGER_MQH

// 这是市价单入口。手数和止盈模式在发送前确定；只有请求成功后才保存按单设置。
//+------------------------------------------------------------------+
//| 点击 BUY / SELL 后真正执行开仓                                    |
//+------------------------------------------------------------------+
bool PlaceOrder(const bool isBuy)
{
   // 800 毫秒内重复点击直接忽略，防止手抖连开两单。
   uint now = GetTickCount();
   if(g_lastTradeMs != 0 && (now - g_lastTradeMs) < 800)
      return false;

   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return false;
   }

   int spread = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   if(InpMaxSpreadPoints > 0 && spread > InpMaxSpreadPoints)
   {
      SetStatus("点差过大，已阻止下单");
      return false;
   }

   // 净持仓账户同一个品种只能有一张净仓，已有仓时不能再开第二张独立订单。
   // 锁仓账户可以同时管理多笔持仓和挂单，每笔单按自己开仓时的 SL / TP 管理。
   ENUM_ACCOUNT_MARGIN_MODE marginMode = (ENUM_ACCOUNT_MARGIN_MODE)AccountInfoInteger(ACCOUNT_MARGIN_MODE);
   if(marginMode != ACCOUNT_MARGIN_MODE_RETAIL_HEDGING && HasAnySymbolPosition())
   {
      SetStatus("净持仓账户该品种已有仓位，请先平仓再开新单");
      return false;
   }

   SyncLinesFromChart();
   double ask = AskPrice();
   double bid = BidPrice();
   double entry = isBuy ? ask : bid;
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   double tp2 = NormalizePrice(g_tp2Price);
   double lots = CalcLots(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, entry, sl);
   if(lots <= 0.0)
   {
      SetStatus("计算出的手数低于最小手数，请加大风险或缩小止损距离");
      return false;
   }
   bool partial = UsePartialTP(lots);
   double brokerTP = PlannedBrokerTP(partial, tp1, tp2);
   if(tp1 <= 0.0 || (isBuy ? tp1 <= ask : tp1 >= bid))
   {
      SetStatus(isBuy ? "做多时 TP1 必须高于现价" : "做空时 TP1 必须低于现价且大于零");
      return false;
   }
   if(partial && !ValidSecondTarget(isBuy, tp1, tp2))
   {
      SetStatus(isBuy ? "做多时 TP2 应高于 TP1" : "做空时 TP2 应低于 TP1");
      return false;
   }
   if(!CheckStops(isBuy, sl, brokerTP, reason))
   {
      SetStatus(reason);
      return false;
   }

   g_lastTradeMs = GetTickCount();
   MqlTradeResult result = {};
   if(!SendMarket(isBuy, lots, sl, brokerTP, InpComment, result))
      return false;

   ulong order = ReceiptOrder(result);
   if(order == 0)
   {
      SetAlertStatus("市价单已受理但单号未确认，请核对，勿重复下单");
      return true;
   }
   if(!RememberPendingOrder(order, partial, true))
      return true;
   ulong ident = EntryIdentifier(order, result.deal);
   ulong ticket = PositionTicketByIdentifier(ident);
   if(ticket != 0)
      CopyPendingToPosition(order, ticket, ident);
   SaveState();
   if(ticket == 0 || !TradeArmed(ticket))
   {
      SetStatus("市价单 " + TicketText(order) + " 已受理，等待持仓绑定");
      return true;
   }

   string side = isBuy ? "Buy" : "Sell";
   string mode = g_partialEnable && !partial ? " TP1 全平" : "";
   SetStatus(side + " " + TicketText(ticket) + mode + " 已下单 " + DoubleToString(lots, VolumeDigits()) + " 手  SL " + DoubleToString(sl, _Digits)
             + "  当前管理 " + IntegerToString(CountManagedPositions()) + " 笔");
   UpdatePanel();
   return true;
}

// 把当前品种上已有的持仓交给 EA 管理。
// 会按图表上的 SL / TP 线改止损止盈，之后拖线、部分止盈、平仓按钮都会作用到这些单上。
void AdoptExistingPositions()
{
   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return;
   }

   SyncLinesFromChart();
   int adopted = 0;
   int failed = 0;
   ulong lastAdopted = 0;
   ulong managedTicket = 0;

   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      TradeGuard guard;
      if(!guard.Acquire(ticket) || !PositionSelectByTicket(ticket) || ExitPending(ticket))
         continue;
      // 本 EA 自己开的单不用再接管。但如果挂单成交后没记下 TP1，点接管时把图表上的止盈补回去。
      bool repairingManaged = false;
      if(IsManagedTicket(ticket))
      {
         if(TradeArmed(ticket))
         {
            managedTicket = ticket;
            continue;
         }
         repairingManaged = true;
      }

      ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
      bool isBuy = (ptype == POSITION_TYPE_BUY);
      double sl = NormalizePrice(g_slPrice);
      double tp1 = NormalizePrice(g_tp1Price);
      double tp2 = NormalizePrice(g_tp2Price);
      bool partial = UsePartialTP(PositionGetDouble(POSITION_VOLUME));
      double brokerTP = PlannedBrokerTP(partial, tp1, tp2);
      string stopReason = "";

      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      bool invalidTrail = g_trailMode != FIXED_TP2 &&
                          (sl <= 0 || MathAbs(open - sl) < TickSize() * 0.5 || (isBuy ? tp1 <= open : tp1 >= open));
      if(partial && (!ValidSecondTarget(isBuy, tp1, tp2) || invalidTrail))
      {
         failed++;
         continue;
      }
      if(tp1 <= 0.0 || !CheckStops(isBuy, sl, brokerTP, stopReason))
      {
         failed++;
         SetStatus(tp1 <= 0.0 ? "请先设置有效的 TP1" : stopReason);
         continue;
      }
      // 补记已经在管理中的单时，TP1 可能已经打到，不能再按“必须离开现价”拒绝。
      if(!repairingManaged && partial && TP1Touched(isBuy, tp1, TP1ChartPrice()))
      {
         failed++;
         SetStatus(isBuy ? "做多时 TP1 必须高于现价" : "做空时 TP1 必须低于现价");
         continue;
      }

      if(!ModifySLTP(ticket, sl, brokerTP))
      {
         failed++;
         continue;
      }

      if(!RememberTrade(ticket, partial))
      {
         failed++;
         continue;
      }
      if(g_partialEnable && !partial)
         Print("RiskManager: 持仓 ", TicketText(ticket), " 无法拆分，TP1 全平 ", brokerTP);
      if(PositionGetInteger(POSITION_MAGIC) != (long)InpMagic)
         GlobalVariableSet(TicketKey(ticket, "TAKE"), 1.0);
      adopted++;
      lastAdopted = ticket;
   }

   if(adopted == 1 && failed == 0)
      SetStatus("已接管持仓 " + TicketText(lastAdopted) + "，之后拖线会同步改止损止盈");
   else if(adopted > 0 && failed == 0)
      SetStatus("已接管 " + IntegerToString(adopted) + " 笔持仓，之后拖线会同步改止损止盈");
   else if(adopted > 0)
      SetStatus("已接管 " + IntegerToString(adopted) + " 笔，另有 " + IntegerToString(failed) + " 笔因止损止盈方向不对未接管");
   else if(failed > 0)
      SetStatus("接管失败：请先把 SL / TP 线放到和持仓方向一致的位置");
   else if(CountManagedPositions() == 1 && managedTicket > 0)
      SetStatus("持仓 " + TicketText(managedTicket) + " 已在管理中，不用再接管");
   else if(CountManagedPositions() > 0)
      SetStatus("这张单已在管理中，不用再接管");
   else
      SetStatus("当前品种没有可接管的持仓");
}

// 只提交刚拖的一个字段。另一条服务器价格从持仓取，不从图表取。
void ApplyLinesToManagedPositions(const string changedLine)
{
   bool moveSL = changedLine == Obj("SL");
   bool moveTP1 = changedLine == Obj("TP1");
   bool moveTP2 = changedLine == Obj("TP2");
   if(!moveSL && !moveTP1 && !moveTP2)
      return;

   ulong ticket = g_entryTicket;
   TradeGuard guard;
   if(!guard.Acquire(ticket) || !IsManagedTicket(ticket) || !TradeArmed(ticket))
      return;
   if(ExitPending(ticket) && !moveSL)
   {
      SetStatus(TicketText(ticket) + " 减仓核对中，不修改止盈");
      return;
   }
   bool partial = GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5;
   bool done = GlobalVariableGet(TicketKey(ticket, "DONE")) > 0.5;
   TrailMode mode = PositionTrail(ticket);
   if(moveTP2 && (mode == TRAIL_TP2 || (mode == TRAIL_TP3 && GlobalVariableGet(TicketKey(ticket, "BEST")) > 0)))
      return;
   if((moveTP2 && !partial) || (moveTP1 && done))
      return;
   if(!moveSL && partial && !done &&
      PartialCloseLots(PositionGetDouble(POSITION_VOLUME), GlobalVariableGet(TicketKey(ticket, "PCT"))) <= 0.0)
   {
      SetStatus(TicketText(ticket) + " 正在切换为 TP1 全平，未改止盈");
      return;
   }

   bool isBuy = (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY);
   double sl = moveSL ? NormalizePrice(g_slPrice) : PositionGetDouble(POSITION_SL);
   double tp1 = moveTP1 ? NormalizePrice(g_tp1Price) : GlobalVariableGet(TicketKey(ticket, "TP1"));
   double tp = moveTP2 ? NormalizePrice(g_tp2Price) : PositionGetDouble(POSITION_TP);
   if(moveTP1 && mode == TRAIL_TP3)
      tp = GlobalVariableGet(TicketKey(ticket, "TP2"));
   if(moveTP1 && !partial)
      tp = tp1;
   double open = PositionGetDouble(POSITION_PRICE_OPEN);
   string reason = "";
   if((moveSL && sl <= 0.0) || (moveTP2 && tp <= 0.0) || (moveTP1 && tp1 <= 0.0))
      reason = "价格无效";
   else if(moveTP1 && partial && ((isBuy ? tp1 <= open : tp1 >= open) || TP1Touched(isBuy, tp1, TP1ChartPrice())))
      reason = "TP1 必须在开仓价和现价的盈利一侧";
   else if(!moveSL && partial && (!done || mode == TRAIL_TP3) && tp > 0.0 && (isBuy ? tp <= tp1 : tp >= tp1))
      reason = "TP2 必须比 TP1 更远";
   bool localOnly = (moveTP1 && partial) || (moveTP2 && mode == TRAIL_TP3);
   if(reason != "" || (!localOnly && !CheckStops(isBuy, sl, tp, reason)))
   {
      SetStatus(TicketText(ticket) + " 未同步：" + reason);
      return;
   }
   if(!localOnly && !ModifySLTP(ticket, sl, tp))
   {
      SetStatus(TicketText(ticket) + " 修改失败，请核对持仓");
      return;
   }
   if(moveTP1)
   {
      // 新目标只从本次改价后生效，之前的报价不能触发它。
      GlobalVariableSet(TicketKey(ticket, "TSCAN"), (double)SymbolInfoInteger(_Symbol, SYMBOL_TIME_MSC) + 1);
      GlobalVariableSet(TicketKey(ticket, "TP1"), tp1);
   }
   if(moveTP2)
      GlobalVariableSet(TicketKey(ticket, "TP2"), tp);
   Print("RiskManager: ", TicketText(ticket), " 拖动 ", changedLine, " = ",
         DoubleToString(moveSL ? sl : (moveTP1 ? tp1 : tp), _Digits), localOnly ? " (本地)" : " (服务器)");
}

// 平掉本 EA 自己开的，以及已经接管的当前品种持仓。
void CloseManagedPositions()
{
   int closed = 0;
   int unresolved = 0;
   ulong lastClosed = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket == 0 || !PositionSelectByTicket(ticket))
         continue;
      if(!IsManagedTicket(ticket))
         continue;
      TradeGuard guard;
      if(!guard.Acquire(ticket) || ExitPending(ticket) || !IsManagedTicket(ticket))
      {
         unresolved++;
         continue;
      }
      double volume = PositionGetDouble(POSITION_VOLUME);
      MqlTradeResult result = {};
      if(CloseVolume(ticket, volume, volume, result) && result.retcode == TRADE_RETCODE_DONE &&
         result.volume == volume && !PositionSelectByTicket(ticket))
      {
         closed++;
         lastClosed = ticket;
         ForgetTrade(ticket);
      }
      else
      {
         unresolved++;
         Print("RiskManager: ", TicketText(ticket), " 未确认全平，保留原执行记录，请核对");
      }
   }
   if(unresolved > 0)
      SetAlertStatus(IntegerToString(unresolved) + " 笔未确认全平，请核对交易窗口");
   else if(closed == 1)
      SetStatus("已平掉持仓 " + TicketText(lastClosed));
   else if(closed > 1)
      SetStatus("已平掉 " + IntegerToString(closed) + " 笔已管理持仓");
   else
      SetStatus("当前没有已接管或本 EA 开出的持仓");
   UpdatePanel();
}

#endif // RM_TRADING_POSITIONMANAGER_MQH
