// 图表输入入口：按钮、滚轮、拖动和对象删除。不要从订单回调模拟鼠标事件。
#ifndef RM_UI_CHARTEVENTS_MQH
#define RM_UI_CHARTEVENTS_MQH

void RememberChartScale()
{
   g_savedScale = (int)ChartGetInteger(0, CHART_SCALE);
}

void RestoreChartScale()
{
   ChartSetInteger(0, CHART_SCALE, g_savedScale);
   ChartRedraw(0);
}

void HandlePanelWheel(const int delta)
{
   if(!MouseOnPanel(g_mouseX, g_mouseY))
      return;

   // 鼠标在面板上滚轮时，先把图表缩放恢复回去，避免滚轮传到图表。
   RestoreChartScale();

   int steps = delta / 120;
   if(steps == 0)
      steps = (delta > 0 ? 1 : -1);

   if(MouseOnRiskZone(g_mouseX, g_mouseY))
   {
      g_riskPercent = ClampRisk(g_riskPercent + steps * RiskStep());
      SaveState();
      UpdatePanel();
      RestoreChartScale();
      return;
   }

   // 已绑定挂单时，只允许在有效时间按钮上滚轮改服务器到期时间，避免划过挂单按钮误改。
   if(g_pending.ticket != 0)
   {
      if(!MouseOnExpiryZone(g_mouseX, g_mouseY))
         return;
      ChangePendingExpiry(steps > 0 ? 1 : -1, false);
      SaveState();
      UpdatePanel();
      RestoreChartScale();
      return;
   }

   if(MouseOnPendingZone(g_mouseX, g_mouseY))
   {
      ChangePendingExpiry(steps > 0 ? 1 : -1, false);
      SaveState();
      UpdatePanel();
      RestoreChartScale();
   }
}

// 按钮只分派明确的用户操作；鼠标悬停、界面重绘不应触发本函数。
// 根据被点击的按钮名字，执行对应动作。
void HandleClick(const string name)
{
   if(name == Obj("RISK_DN"))
      g_riskPercent = ClampRisk(g_riskPercent - RiskStep());
   else if(name == Obj("RISK_UP"))
      g_riskPercent = ClampRisk(g_riskPercent + RiskStep());
   else if(name == Obj("PCT_DN"))
      g_tp1ClosePercent = ClampPercent(g_tp1ClosePercent - 10.0);
   else if(name == Obj("PCT_UP"))
      g_tp1ClosePercent = ClampPercent(g_tp1ClosePercent + 10.0);
   else if(name == Obj("TRMODE"))
   {
      g_partialEnable = true;
      g_trailMode = g_trailMode == FIXED_TP2 ? TRAIL_TP2 : (g_trailMode == TRAIL_TP2 ? TRAIL_TP3 : FIXED_TP2);
      g_trailTicket = 0;
      g_trailPending = false;
      SetStatus("新单 " + TrailName(g_trailMode));
   }
   else if(name == Obj("TRSCOPE"))
      NextTrailTicket();
   else if(name == Obj("TRDN") || name == Obj("TRUP"))
      AdjustTrail(name == Obj("TRUP") ? 0.1 : -0.1);
   else if(name == Obj("PARTIAL"))
      g_partialEnable = !g_partialEnable;
   else if(name == Obj("BE"))
      ToggleBreakEven();
   else if(name == Obj("BUY"))
      PlaceOrder(true);
   else if(name == Obj("SELL"))
      PlaceOrder(false);
   else if(name == Obj("PENDING"))
      PlacePending();
   else if(name == Obj("R2"))
      PlacePendingAt2R();
   else if(name == Obj("EXPIRY"))
      ChangePendingExpiry(1, true);
   else if(name == Obj("CANCELTP"))
      g_cancelIfTpHit = !g_cancelIfTpHit;
   else if(name == Obj("CLOSE"))
      CloseManagedPositions();
   else if(name == Obj("ADOPT"))
      AdoptExistingPositions();
   else if(name == Obj("EXIT"))
   {
      ObjectSetInteger(0, name, OBJPROP_STATE, false);
      RemoveUiAndExpert();
      return;
   }
   else if(name == Obj("RESET"))
      ResetLines();
   else if(name == Obj("FOLD"))
      g_panelCollapsed = !g_panelCollapsed;

   // 按钮点完后要把按下状态弹回去，否则会一直显示为按下。
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   SaveState();
   UpdatePanel();
   ApplyPanelMode();
}

// 图表上发生点击、拖线、鼠标移动时调用。
void HandleChartEvent(const int id, const long &lparam, const double &dparam, const string &sparam)
{
   // 在 Ctrl+B 对象列表里删除任意一块面板或线，就把整个 EA 卸掉。
   // 旧图表对象的删除事件可能在切换周期或品种后才送达，
   // 如果对象已经重新画出来，就不能当成用户手动删除，否则 EA 会自己卸载，面板也会消失。
   if(id == CHARTEVENT_OBJECT_DELETE && StringFind(sparam, PREFIX) == 0)
   {
      if(!g_objectsReady || g_removing)
         return;
      if(ObjectFind(0, sparam) >= 0)
         return;
      RemoveUiAndExpert();
      return;
   }

   // 点了某个按钮或对象。sparam 是对象名字。
   if(id == CHARTEVENT_OBJECT_CLICK)
   {
      if(sparam == Obj("SLH") || sparam == Obj("TP1H") || sparam == Obj("TP2H") || sparam == Obj("ENTRYH"))
      {
         ObjectSetInteger(0, sparam, OBJPROP_STATE, false);
         return; // 色块只处理鼠标拖动，不走面板按钮的点击逻辑
      }
      HandleClick(sparam);
   }

   // 图表属性修改不能提交交易。持仓时只接受右侧色块的明确拖动。
   if(id == CHARTEVENT_OBJECT_DRAG || id == CHARTEVENT_OBJECT_CHANGE)
   {
      if(sparam == Obj("SL") || sparam == Obj("TP1") || sparam == Obj("TP2") || sparam == Obj("ENTRY"))
      {
         SyncLinesFromChart();
         if(!g_entryLocked && g_pending.ticket == 0 && sparam == Obj("SL"))
         {
            AlignTargetsToSL();
            ApplyLinePrices();
         }
         UpdatePanel();
         SaveState();
      }
   }

   // 只有按下左键时命中右侧色块才开始拖，不能从线的中间抓起。
   // 如果是先在空白处按下再移动，即使后来擦到线，也不会把线拽走。
   if(id == CHARTEVENT_MOUSE_MOVE)
   {
      int mouseX = (int)lparam;
      int mouseY = (int)dparam;
      g_mouseX = mouseX;
      g_mouseY = mouseY;
      RememberChartScale();
      bool onPanel = MouseOnPanel(mouseX, mouseY);
      if(onPanel && !g_hoverPanel && g_dragging == RM_LINE_NONE)
         ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
      if(!onPanel && g_hoverPanel && g_dragging == RM_LINE_NONE)
         ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
      g_hoverPanel = onPanel;
      int buttons = (int)StringToInteger(sparam);
      bool leftDown = ((buttons & 1) == 1);
      bool leftJustPressed = (leftDown && !g_leftWasDown);

      if(leftJustPressed && g_dragging == RM_LINE_NONE && !MouseOnPanel(mouseX, mouseY))
      {
         ulong displayed = g_pending.ticket;
         SyncLinesFromChart();
         UpdateDragHandles();
         TradeLineId hit = HitTestHandle(mouseX, mouseY);
         if(hit != RM_LINE_NONE && displayed == g_pending.ticket)
            BeginDrag(hit);
      }

      if(leftDown && g_dragging != RM_LINE_NONE)
      {
         MoveDraggedLine(mouseY);
         UpdatePanel();
      }

      if(!leftDown)
      {
         EndDrag();
         UpdateHandleGuard();
      }

      g_leftWasDown = leftDown;
   }

   // 有的时候松开鼠标只会收到 CLICK，这里补一次结束拖动。
   if(id == CHARTEVENT_CLICK)
      EndDrag();

   if(id == CHARTEVENT_MOUSE_WHEEL)
   {
      g_mouseX = (int)(short)lparam;
      g_mouseY = (int)(short)(lparam >> 16);
      HandlePanelWheel((int)dparam);
   }
}

#endif // RM_UI_CHARTEVENTS_MQH
