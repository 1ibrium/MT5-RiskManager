// 桥接图表与实际订单。优先显示持仓，其次是唯一挂单，未绑定时仍可规划新单。
#ifndef RM_UI_BINDINGS_MQH
#define RM_UI_BINDINGS_MQH

// 所有同品种持仓都锁入场线；只有唯一持仓才有可展示的成交价。锁定不等于接管。
void RefreshEntryLock()
{
   int count = 0;
   ulong ticket = 0;
   double entry = 0.0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
   {
      ulong pos = PositionGetTicket(i);
      if(pos == 0 || PositionGetString(POSITION_SYMBOL) != _Symbol)
         continue;
      count++;
      ticket = pos;
      entry = PositionGetDouble(POSITION_PRICE_OPEN);
   }
   bool locked = count > 0;
   if(count != 1 || entry <= 0.0)
      ticket = 0;

   // 按下和松开之间发生了成交、平仓或换单，不能把旧拖动提交给新持仓。
   if(locked != g_entryLocked || ticket != g_entryTicket)
   {
      if(g_dragging != RM_LINE_NONE)
      {
         g_dragging = RM_LINE_NONE;
         ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
      }
      if(locked)
         GuardLevelDrag();
      else
         RestoreLevelDrag();
      g_entryLocked = locked;
      g_entryTicket = ticket;
   }
   if(ticket != 0)
   {
      g_entryPrice = entry;
      if(ObjectGetDouble(0, Obj("ENTRY"), OBJPROP_PRICE) != entry)
         ObjectSetDouble(0, Obj("ENTRY"), OBJPROP_PRICE, entry);
   }
}

// 读回拖动中的价格。锁定时黄线只能从持仓读取，不能反向写入交易设置。
void SyncLinesFromChart()
{
   RefreshEntryLock();
   if(ObjectFind(0, Obj("SL")) >= 0)
      g_slPrice = NormalizePrice(ObjectGetDouble(0, Obj("SL"), OBJPROP_PRICE));
   if(ObjectFind(0, Obj("TP1")) >= 0)
      g_tp1Price = NormalizePrice(ObjectGetDouble(0, Obj("TP1"), OBJPROP_PRICE));
   if(ObjectFind(0, Obj("TP2")) >= 0)
      g_tp2Price = NormalizePrice(ObjectGetDouble(0, Obj("TP2"), OBJPROP_PRICE));
   if(!g_entryLocked && ObjectFind(0, Obj("ENTRY")) >= 0)
      g_entryPrice = NormalizePrice(ObjectGetDouble(0, Obj("ENTRY"), OBJPROP_PRICE));
   if(g_dragging == RM_LINE_NONE)
      RefreshPendingLines();
}

void ShowManagedPrice(const string line, double &price, const double actual)
{
   if((actual <= 0.0 && g_pending.ticket == 0) || actual == price)
      return;
   price = actual;
   ObjectSetDouble(0, Obj(line), OBJPROP_PRICE, actual);
}

// 挂单成交、推保本、拖线被拒绝或切换周期后，显示这笔单真正使用的价格。
// 拖动中不覆盖用户正在调整的线，未接管或待修复的持仓仍可手动摆线。
void RefreshManagedLines()
{
   ulong ticket = g_entryTicket;
   if(g_dragging != RM_LINE_NONE || ticket == 0 || !IsManagedTicket(ticket) || !TradeArmed(ticket))
      return;
   bool partial = GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5;
   double sl = PositionGetDouble(POSITION_SL);
   double tp = PositionGetDouble(POSITION_TP);
   double tp1 = partial ? GlobalVariableGet(TicketKey(ticket, "TP1")) : tp;
   ShowManagedPrice("SL", g_slPrice, sl);
   ShowManagedPrice("TP1", g_tp1Price, tp1);
   if(partial && PositionTrail(ticket) != TRAIL_TP2)
      ShowManagedPrice("TP2", g_tp2Price, PositionTrail(ticket) == TRAIL_TP3 ? GlobalVariableGet(TicketKey(ticket, "TP2")) : tp);
}

void RefreshPendingLines()
{
   PendingView view;
   if(g_entryLocked || !ReadSinglePending(view))
   {
      ZeroMemory(g_pending);
      if(g_entryLocked || (g_draftBesides != 0 && !OrderSelect(g_draftBesides)))
         g_draftBesides = 0;
      return;
   }
   if(g_draftBesides == view.ticket)
   {
      ZeroMemory(g_pending);
      return;
   }
   g_draftBesides = 0;
   bool changed = !SamePending(g_pending, view);
   g_pending = view;
   ShowManagedPrice("ENTRY", g_entryPrice, view.entry);
   ShowManagedPrice("SL", g_slPrice, view.sl);
   ShowManagedPrice("TP1", g_tp1Price, view.tp1);
   if(view.partial && view.trail != TRAIL_TP2)
      ShowManagedPrice("TP2", g_tp2Price, view.tp);
   if(changed)
   {
      bool buy = view.type == ORDER_TYPE_BUY_LIMIT || view.type == ORDER_TYPE_BUY_STOP;
      if(view.sl <= 0.0 || (view.trail != TRAIL_TP2 && view.tp <= 0.0))
         SetAlertStatus(TicketText(view.ticket) + " 挂单缺少 SL 或 TP，请在 MT5 补上");
      else if(view.partial && view.trail != TRAIL_TP2 && (view.tp1 <= 0.0 || (buy ? (view.tp1 <= view.entry || view.tp1 >= view.tp)
                                                     : (view.tp1 >= view.entry || view.tp1 <= view.tp))))
         SetAlertStatus(TicketText(view.ticket) + " TP1 不在入场和 TP2 之间，请调整");
   }
}

#endif // RM_UI_BINDINGS_MQH
