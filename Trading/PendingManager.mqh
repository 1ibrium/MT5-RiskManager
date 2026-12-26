// 创建挂单与监控先到止盈撤单。已有挂单的双向改价见 PendingEdits.mqh。
#ifndef RM_TRADING_PENDINGMANAGER_MQH
#define RM_TRADING_PENDINGMANAGER_MQH

string PendingExpiryName(const int mode)
{
   if(mode == 1)
      return "15分钟";
   if(mode == 2)
      return "1小时";
   if(mode == 3)
      return "4小时";
   if(mode == 4)
      return "当天";
   return "一直有效";
}

string PendingExpiryText()
{
   return PendingExpiryName(g_pendingExpiry);
}

string RemainClockText(const datetime expiry)
{
   datetime now = TimeCurrent();
   if(expiry <= now)
      return "已到期";
   int sec = (int)(expiry - now);
   int hours = sec / 3600;
   int minutes = (sec % 3600) / 60;
   int seconds = sec % 60;
   return StringFormat("%02d:%02d:%02d", hours, minutes, seconds);
}

// 未绑定时显示新单默认值；绑定后显示这张单在服务器上的实际到期状态。
string BoundExpiryText()
{
   if(g_pending.ticket == 0)
      return PendingExpiryText();
   if(g_pending.timeType == ORDER_TIME_GTC)
      return "一直有效";
   if(g_pending.timeType == ORDER_TIME_DAY)
   {
      if(g_pending.expiry > TimeCurrent())
         return "当天 " + RemainClockText(g_pending.expiry);
      return "当天";
   }
   if(g_pending.expiry > 0)
      return "剩余 " + RemainClockText(g_pending.expiry);
   return "指定时间";
}

bool BuildPendingExpiry(const int expiryMode, ENUM_ORDER_TYPE_TIME &typeTime, datetime &expiration, string &reason)
{
   typeTime = ORDER_TIME_GTC;
   expiration = 0;
   int mode = (int)SymbolInfoInteger(_Symbol, SYMBOL_EXPIRATION_MODE);

   if(expiryMode == 0)
   {
      if((mode & SYMBOL_EXPIRATION_GTC) == 0 && mode != 0)
      {
         reason = "该品种不支持一直有效的挂单";
         return false;
      }
      return true;
   }

   if(expiryMode == 4)
   {
      if((mode & SYMBOL_EXPIRATION_DAY) == 0)
      {
         reason = "该品种不支持当天有效的挂单";
         return false;
      }
      typeTime = ORDER_TIME_DAY;
      return true;
   }

   if((mode & SYMBOL_EXPIRATION_SPECIFIED) == 0)
   {
      reason = "该品种不支持指定到期时间的挂单";
      return false;
   }

   int minutes = 15;
   if(expiryMode == 2)
      minutes = 60;
   else if(expiryMode == 3)
      minutes = 240;

   typeTime = ORDER_TIME_SPECIFIED;
   expiration = TimeCurrent() + minutes * 60;
   return true;
}

void PlacePending()
{
   // 先看用户点击时显示的模式，防止这张单刚撤掉时按钮变成重新下单。
   if(g_pending.ticket != 0)
   {
      SetStatus(TicketText(g_pending.ticket) + " 拖右侧色块改单，不重复挂单");
      return;
   }
   uint now = GetTickCount();
   if(g_lastTradeMs != 0 && (now - g_lastTradeMs) < 800)
      return;

   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetStatus(reason);
      return;
   }
   SyncLinesFromChart();
   if(g_pending.ticket != 0)
   {
      SetStatus("已绑定挂单 " + TicketText(g_pending.ticket) + "，未新建");
      return;
   }
   if(g_entryLocked)
   {
      SetStatus("持仓中，入场线和新挂单已锁定");
      return;
   }
   ENUM_ORDER_TYPE type = ORDER_TYPE_BUY;
   string label = "";
   if(!DetectPending(type, label))
   {
      SetStatus("请把金色入场线拖离现价，并让 SL 在入场价的另一侧");
      return;
   }

   bool isBuy = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP);
   double entry = NormalizePrice(g_entryPrice);
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   double tp2 = NormalizePrice(g_tp2Price);
   double lots = CalcLots(isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, entry, sl);
   if(lots <= 0.0)
   {
      SetStatus("计算出的手数低于最小手数，请加大风险或缩小止损距离");
      return;
   }
   bool partial = UsePartialTP(lots);
   double brokerTP = partial ? tp2 : tp1;
   if(tp1 <= 0.0)
   {
      SetStatus("请先设置有效的 TP1");
      return;
   }
   if(!CheckEntryStops(isBuy, entry, sl, brokerTP, reason))
   {
      SetStatus(reason);
      return;
   }
   if(partial && (isBuy ? tp1 <= entry : tp1 >= entry))
   {
      SetStatus(isBuy ? "做多挂单时 TP1 必须高于入场价" : "做空挂单时 TP1 必须低于入场价");
      return;
   }
   if(partial && tp2 > 0.0 && (isBuy ? tp2 <= tp1 : tp2 >= tp1))
   {
      SetStatus(isBuy ? "做多时 TP2 应高于 TP1" : "做空时 TP2 应低于 TP1");
      return;
   }
   // 开关打开时，止盈已经先到了就不挂。关掉后仍允许挂出。
   if(g_cancelIfTpHit && ((isBuy && BidPrice() >= tp1) || (!isBuy && AskPrice() <= tp1)))
   {
      SetStatus("止盈已经打到，不再挂这张单");
      return;
   }

   g_lastTradeMs = GetTickCount();
   ulong orderTicket = 0;
   if(!SendPending(type, lots, entry, sl, brokerTP, orderTicket))
      return;

   if(!RememberPendingOrder(orderTicket, partial))
      return;
   g_draftBesides = 0;
   SaveState();
   string mode = g_partialEnable && !partial ? " TP1 全平" : "";
   SetStatus(label + " " + TicketText(orderTicket) + mode + " 已挂出 " + DoubleToString(lots, VolumeDigits()) + " 手  入场 " + DoubleToString(entry, _Digits)
             + "  有效 " + PendingExpiryText());
   UpdatePanel();
}

//+------------------------------------------------------------------+
//| 挂单还没成交，价格却先走到这张单当初记下的止盈，就撤单。           |
//| 多单看 Bid，空单看 Ask，和持仓碰到 TP1 的判断保持一致。             |
//+------------------------------------------------------------------+
void ManagePendingOrders()
{
   double bid = BidPrice();
   double ask = AskPrice();
   int canceled = 0;
   ulong lastTicket = 0;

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
      bool isBuy = (type == ORDER_TYPE_BUY_LIMIT || type == ORDER_TYPE_BUY_STOP || type == ORDER_TYPE_BUY_STOP_LIMIT);
      bool isSell = (type == ORDER_TYPE_SELL_LIMIT || type == ORDER_TYPE_SELL_STOP || type == ORDER_TYPE_SELL_STOP_LIMIT);
      if(!isBuy && !isSell)
         continue;

      if(OrderGetInteger(ORDER_STATE) != ORDER_STATE_PLACED)
         continue;
      double entry = OrderGetDouble(ORDER_PRICE_OPEN);
      double serverTP = OrderGetDouble(ORDER_TP);
      SyncPendingTargets(ticket, entry, OrderGetDouble(ORDER_SL), serverTP);
      if(!g_cancelIfTpHit || bid <= 0.0 || ask <= 0.0)
         continue;
      double tp = 0.0;
      // 优先用已同步的 TP1。部分止盈打开时，服务器上的 TP 是 TP2，
      // 但第一止盈先到，就说明这波已经走完，不必再等入场。
      if(GlobalVariableCheck(PendingOrderKey(ticket, "TP1")))
         tp = GlobalVariableGet(PendingOrderKey(ticket, "TP1"));
      else
         tp = serverTP;
      if(tp <= 0.0)
         continue;

      bool hit = false;
      if(isBuy && tp > entry && bid >= tp)
         hit = true;
      if(isSell && tp < entry && ask <= tp)
         hit = true;
      if(!hit)
         continue;

      if(!DeletePendingOrder(ticket))
         continue;

      ForgetPendingOrder(ticket);
      canceled++;
      lastTicket = ticket;
   }

   if(canceled == 1)
      SetStatus("挂单 #" + IntegerToString((long)lastTicket) + " 止盈已先达到，已撤单");
   else if(canceled > 1)
      SetStatus(IntegerToString(canceled) + " 张挂单止盈已先达到，已撤单");
}

#endif // RM_TRADING_PENDINGMANAGER_MQH
