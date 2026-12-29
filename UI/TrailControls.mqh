#ifndef RM_UI_TRAILCONTROLS_MQH
#define RM_UI_TRAILCONTROLS_MQH

TrailMode ChartTrailMode()
{
   if(g_pending.ticket != 0)
      return g_pending.trail;
   if(g_entryTicket != 0 && IsManagedTicket(g_entryTicket) && TradeArmed(g_entryTicket))
      return PositionTrail(g_entryTicket);
   return g_partialEnable ? g_trailMode : FIXED_TP2;
}

bool ShowSecondTarget()
{
   TrailMode mode = ChartTrailMode();
   if(mode == TRAIL_TP2)
      return false;
   return mode != TRAIL_TP3 || g_entryTicket == 0 || GlobalVariableGet(TicketKey(g_entryTicket, "BEST")) <= 0;
}

bool EditableTrail(const ulong ticket)
{
   return IsManagedTicket(ticket) && TradeArmed(ticket) && PositionTrail(ticket) != FIXED_TP2 &&
          GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5;
}

bool EditablePendingTrail(const ulong ticket)
{
   return OrderSelect(ticket) && OrderGetString(ORDER_SYMBOL) == _Symbol &&
          OrderGetInteger(ORDER_MAGIC) == (long)InpMagic && OrderGetInteger(ORDER_STATE) == ORDER_STATE_PLACED &&
          GlobalVariableGet(PendingOrderKey(ticket, "PART")) > 0.5 &&
          GlobalVariableGet(PendingOrderKey(ticket, "TRAIL")) > 0;
}

string SelectedTrailKey()
{
   if(g_trailPending)
      return EditablePendingTrail(g_trailTicket) ? PendingOrderKey(g_trailTicket, "TR") : "";
   return EditableTrail(g_trailTicket) ? TicketKey(g_trailTicket, "TR") : "";
}

// 按票号轮换，持仓列表排序变化也不会将一次点击指向另一单。
void NextTrailTicket()
{
   ulong next = 0;
   for(int i = PositionsTotal() - 1; !g_trailPending && i >= 0; i--)
   {
      ulong ticket = PositionGetTicket(i);
      if(ticket > g_trailTicket && (next == 0 || ticket < next) && EditableTrail(ticket))
         next = ticket;
   }
   if(next == 0)
   {
      ulong after = g_trailPending ? g_trailTicket : 0;
      for(int i = OrdersTotal() - 1; i >= 0; i--)
      {
         ulong order = OrderGetTicket(i);
         if(order > after && (next == 0 || order < next) && EditablePendingTrail(order))
            next = order;
      }
      g_trailPending = next != 0;
   }
   if(next == 0 && g_trailTicket == 0)
      SetStatus("暂无滑动订单，当前调节新单");
   g_trailTicket = next;
}

string TrailName(const TrailMode mode)
{
   if(mode == TRAIL_TP2)
      return "TP2 滑动";
   if(mode == TRAIL_TP3)
      return "TP3 滑动";
   return "固定 TP2";
}

void UpdateTrailControls()
{
   string plan = g_partialEnable ? TrailName(g_trailMode) : "TP1 全平";
   SetLabel(Obj("TRMODE"), "新单 " + plan);
   ObjectSetInteger(0, Obj("TRMODE"), OBJPROP_BGCOLOR,
                    g_partialEnable && g_trailMode != FIXED_TP2 ? C'24,96,72' : C'40,48,64');
   string scope = "新单距离";
   double value = g_trailR;
   string detail = g_trailMode == TRAIL_TP3 ? "到 TP2 后启动" : "减仓后启动";
   if(!g_partialEnable || g_trailMode == FIXED_TP2)
      detail = "点击切换模式";
   if(g_trailTicket != 0)
   {
      scope = TicketText(g_trailTicket);
      string key = SelectedTrailKey();
      if(key != "")
      {
         value = GlobalVariableGet(key);
         if(g_trailPending)
            detail = TrailName((TrailMode)(int)GlobalVariableGet(PendingOrderKey(g_trailTicket, "TRAIL"))) + " 挂单";
         else
         {
            bool active = GlobalVariableGet(TicketKey(g_trailTicket, "DONE")) > 0.5 &&
                          GlobalVariableGet(TicketKey(g_trailTicket, "BEST")) > 0;
            detail = TrailName(PositionTrail(g_trailTicket)) + (active ? " 中" : " 待启");
         }
      }
      else
      {
         detail = "请重新选单";
         value = 0;
      }
   }
   SetLabel(Obj("TRSCOPE"), scope + " >");
   SetLabel(Obj("TRDETAIL"), detail, clrSilver);
   SetLabel(Obj("TRVALUE"), value > 0 ? DoubleToString(value, 1) + "R" : "--", clrGold);
}

void AdjustTrail(const double step)
{
   if(g_trailTicket == 0)
   {
      g_trailR = NormalizeDouble(MathMax(0.1, MathMin(99.9, g_trailR + step)), 1);
      return;
   }
   TradeGuard guard;
   string key = guard.Acquire(g_trailTicket) ? SelectedTrailKey() : "";
   if(key == "")
   {
      SetStatus("订单不可用，请重新选择");
      return;
   }
   double old = GlobalVariableGet(key);
   double value = NormalizeDouble(MathMax(0.1, MathMin(99.9, old + step)), 1);
   if(!GlobalVariableSetOnCondition(key, value, old))
      SetStatus("距离更新失败，请核对订单");
   else
      SetStatus(TicketText(g_trailTicket) + " 跟踪距离 " + DoubleToString(value, 1) + "R");
}
#endif
