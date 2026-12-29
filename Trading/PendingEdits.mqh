// 挂单快照、并发变动校验和单字段改单。原生线变化只做回读，不重复发送。
#ifndef RM_TRADING_PENDINGEDITS_MQH
#define RM_TRADING_PENDINGEDITS_MQH

// 只允许绑定当前品种、本 EA、恰好一张且有本地记录的普通挂单。多单不猜测用户选择。
bool ReadSinglePending(PendingView &view)
{
   ZeroMemory(view);
   ulong ticket = 0;
   for(int i = OrdersTotal() - 1; i >= 0; i--)
   {
      ulong id = OrderGetTicket(i);
      if(id == 0 || OrderGetString(ORDER_SYMBOL) != _Symbol || OrderGetInteger(ORDER_MAGIC) != (long)InpMagic)
         continue;
      if(ticket != 0)
         return false;
      ticket = id;
   }
   if(ticket == 0 || !OrderSelect(ticket) || OrderGetInteger(ORDER_STATE) != ORDER_STATE_PLACED ||
      !GlobalVariableCheck(PendingOrderKey(ticket, "PART")) || !GlobalVariableCheck(PendingOrderKey(ticket, "TP1")))
      return false;
   view.type = (ENUM_ORDER_TYPE)OrderGetInteger(ORDER_TYPE);
   if(view.type != ORDER_TYPE_BUY_LIMIT && view.type != ORDER_TYPE_BUY_STOP &&
      view.type != ORDER_TYPE_SELL_LIMIT && view.type != ORDER_TYPE_SELL_STOP)
      return false;
   view.ticket = ticket;
   view.entry = OrderGetDouble(ORDER_PRICE_OPEN);
   view.sl = OrderGetDouble(ORDER_SL);
   view.serverTP = OrderGetDouble(ORDER_TP);
   view.trail = (TrailMode)(int)GlobalVariableGet(PendingOrderKey(ticket, "TRAIL"));
   view.volume = OrderGetDouble(ORDER_VOLUME_CURRENT);
   view.timeType = (ENUM_ORDER_TYPE_TIME)OrderGetInteger(ORDER_TYPE_TIME);
   view.expiry = (datetime)OrderGetInteger(ORDER_TIME_EXPIRATION);
   SyncPendingTargets(ticket, view.entry, view.sl, view.serverTP);
   view.tp = view.trail == FIXED_TP2 ? view.serverTP : GlobalVariableGet(PendingOrderKey(ticket, "TP2"));
   view.partial = GlobalVariableGet(PendingOrderKey(ticket, "PART")) > 0.5;
   view.tp1 = GlobalVariableGet(PendingOrderKey(ticket, "TP1"));
   return true;
}

bool SamePending(const PendingView &a, const PendingView &b)
{
   return SamePendingPrices(a, b) &&
          a.timeType == b.timeType && a.expiry == b.expiry;
}

// 黄线只改入场；止盈模式取自该单而不是当前面板。已有挂单不能直接修改手数。
bool ValidatePendingDrag(const PendingView &p, const TradeLineId line, string &reason)
{
   bool buy = p.type == ORDER_TYPE_BUY_LIMIT || p.type == ORDER_TYPE_BUY_STOP;
   bool above = p.type == ORDER_TYPE_BUY_STOP || p.type == ORDER_TYPE_SELL_LIMIT;
   double market = buy ? AskPrice() : BidPrice();
   if(p.entry <= 0.0 || p.sl <= 0.0 || p.tp1 <= 0.0 || (p.trail != TRAIL_TP2 && p.tp <= 0.0) || p.volume <= 0.0 || market <= 0.0)
      reason = "价格或手数无效，请核对挂单";
   else if(line == RM_LINE_ENTRY && (above ? p.entry < market + PendingAway() : p.entry > market - PendingAway()))
      reason = "入场太近或会改变挂单类型";
   else if(!CheckEntryStops(buy, p.entry, p.sl, p.serverTP, reason))
      return false;
   else if(p.trail == TRAIL_TP2 && (buy ? p.tp1 <= p.entry : p.tp1 >= p.entry))
      reason = "TP1 必须在入场价的盈利一侧";
   else if(p.partial && p.trail != TRAIL_TP2 && (buy ? (p.tp1 <= p.entry || p.tp1 >= p.tp) : (p.tp1 >= p.entry || p.tp1 <= p.tp)))
      reason = "TP1 必须在入场与 TP2 之间";
   else if(g_cancelIfTpHit && (buy ? BidPrice() >= p.tp1 : AskPrice() <= p.tp1))
      reason = "报价已到 TP1，拒绝改单";
   else if(line == RM_LINE_SL || line == RM_LINE_ENTRY)
   {
      double loss = 0.0;
      double budget = AccountInfoDouble(ACCOUNT_EQUITY) * g_riskPercent / 100.0;
      if(!CalcLossPerLot(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, p.entry, p.sl, loss) ||
         loss * p.volume > budget + 1e-8)
         reason = "原手数超风险或风险无法计算";
   }
   return reason == "";
}

// 松手时重新核对单号和快照。部分止盈的 TP1 只改本地，其他价格发给服务器后再读回。
void ApplyPendingDrag(const TradeLineId line)
{
   PendingView p;
   string tag = TicketText(g_pending.ticket);
   if(g_pending.ticket == 0 || HasAnySymbolPosition() || !ReadSinglePending(p) || !SamePending(p, g_pending))
   {
      SetStatus(tag + " 挂单已变化，本次拖动取消");
      return;
   }
   if(line == RM_LINE_SL)
      p.sl = g_slPrice;
   else if(line == RM_LINE_TP1)
   {
      p.tp1 = g_tp1Price;
      if(!p.partial)
         p.tp = p.tp1;
   }
   else if(line == RM_LINE_TP2 && p.partial && p.trail != TRAIL_TP2)
      p.tp = g_tp2Price;
   else if(line == RM_LINE_ENTRY)
      p.entry = g_entryPrice;
   else
      return;
   if(p.trail == FIXED_TP2)
      p.serverTP = p.tp;
   if(SamePending(p, g_pending))
      return;
   string reason = "";
   if(!ValidatePendingDrag(p, line, reason) || !TerminalAllowsTrade(reason))
   {
      SetStatus(tag + " 未修改：" + reason);
      return;
   }
   if((line == RM_LINE_TP1 && p.partial) || (line == RM_LINE_TP2 && p.trail == TRAIL_TP3))
   {
      bool first = line == RM_LINE_TP1;
      string field = first ? "TP1" : "TP2";
      double price = first ? p.tp1 : p.tp;
      TradeGuard guard;
      if(!guard.Acquire(p.ticket) || !OrderSelect(p.ticket) || OrderGetInteger(ORDER_STATE) != ORDER_STATE_PLACED ||
         !GlobalVariableSetOnCondition(PendingOrderKey(p.ticket, field), price, first ? g_pending.tp1 : g_pending.tp))
      {
         SetStatus(tag + " 本地 " + field + " 未修改，请核对");
         return;
      }
      SetStatus(tag + " 本地 " + field + " 已改到 " + DoubleToString(price, _Digits));
      return;
   }

   if(!SendPendingChange(p, tag))
      return;
   // 只有从订单读回的价格才能写入本地记录；服务器未确认时不能先改止盈。
   PendingView confirmed;
   if(ReadSinglePending(confirmed) && SamePending(confirmed, p))
      SetStatus(tag + " 已同步 " + DragLineName(line));
   else
      SetStatus(tag + " 已请求改单，请核对成交与挂单");
}

bool SamePendingPrices(const PendingView &a, const PendingView &b)
{
   return a.ticket == b.ticket && a.type == b.type && a.entry == b.entry && a.sl == b.sl &&
          a.trail == b.trail && a.serverTP == b.serverTP && a.tp == b.tp && a.tp1 == b.tp1 && a.volume == b.volume && a.partial == b.partial;
}

bool PendingExpiryMatches(const PendingView &view, const ENUM_ORDER_TYPE_TIME typeTime, const datetime expiration)
{
   if(view.timeType != typeTime)
      return false;
   if(typeTime != ORDER_TIME_SPECIFIED)
      return true;
   long delta = (long)view.expiry - (long)expiration;
   if(delta < 0)
      delta = -delta;
   return delta <= 60;
}

// 只改绑定挂单的到期时间，从现在重新计时。入场、手数、止损和止盈必须保持原样。
bool ApplyPendingExpiry()
{
   PendingView original;
   string tag = TicketText(g_pending.ticket);
   if(g_pending.ticket == 0 || HasAnySymbolPosition() || !ReadSinglePending(original) || !SamePending(original, g_pending))
   {
      SetStatus(tag + " 挂单已变化，有效时间未修改");
      return false;
   }

   uint now = GetTickCount();
   if(g_lastTradeMs != 0 && (now - g_lastTradeMs) < 800)
   {
      SetStatus(tag + " 操作过快，有效时间未修改");
      return false;
   }

   ENUM_ORDER_TYPE_TIME typeTime = ORDER_TIME_GTC;
   datetime expiration = 0;
   string reason = "";
   if(!BuildPendingExpiry(g_pendingExpiry, typeTime, expiration, reason) || !TerminalAllowsTrade(reason))
   {
      SetStatus(tag + " 有效时间未修改：" + reason);
      return false;
   }
   if(PendingExpiryMatches(original, typeTime, expiration) && typeTime != ORDER_TIME_SPECIFIED)
      return true;

   PendingView request = original;
   request.timeType = typeTime;
   request.expiry = expiration;
   g_lastTradeMs = GetTickCount();
   if(!SendPendingChange(request, tag))
      return false;

   PendingView confirmed;
   if(ReadSinglePending(confirmed) && SamePendingPrices(confirmed, original) &&
      PendingExpiryMatches(confirmed, typeTime, expiration))
   {
      string detail = PendingExpiryName(g_pendingExpiry);
      if(confirmed.timeType == ORDER_TIME_SPECIFIED || (confirmed.timeType == ORDER_TIME_DAY && confirmed.expiry > TimeCurrent()))
         detail += " 剩余 " + RemainClockText(confirmed.expiry);
      SetStatus(tag + " 有效时间已改为 " + detail);
      return true;
   }

   // 服务器已接受但回读不一致时，尽量把原来的到期设置写回去。
   if(SendPendingChange(original, tag))
      SetAlertStatus(tag + " 有效时间回读不一致，已尝试恢复原设置，请核对");
   else
      SetAlertStatus(tag + " 有效时间回读不一致，恢复原设置也失败，请核对");
   return false;
}

void ShiftPendingExpiry(const int delta, const bool wrap)
{
   int next = g_pendingExpiry + delta;
   if(wrap)
   {
      if(next > 4)
         next = 0;
      if(next < 0)
         next = 4;
   }
   else
   {
      if(next > 4)
         next = 4;
      if(next < 0)
         next = 0;
   }
   g_pendingExpiry = next;
}

// 未挂单只改新单默认值。已绑定挂单时同时改服务器到期时间；失败则恢复面板选项。
void ChangePendingExpiry(const int delta, const bool wrap)
{
   if(g_dragging != RM_LINE_NONE)
      return;
   RefreshEntryLock();
   RefreshPendingLines();
   if(g_pending.ticket != g_displayedExpiryTicket)
   {
      SetStatus("挂单状态已变化，有效时间未修改，请核对后重试");
      return;
   }

   int previous = g_pendingExpiry;
   ShiftPendingExpiry(delta, wrap);
   if(g_pendingExpiry == previous)
      return;
   if(g_pending.ticket == 0)
   {
      SetStatus("新单有效时间: " + PendingExpiryText());
      return;
   }
   if(!ApplyPendingExpiry())
      g_pendingExpiry = previous;
}

#endif // RM_TRADING_PENDINGEDITS_MQH
