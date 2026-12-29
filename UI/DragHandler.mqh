// 鼠标命中、原生线保护和拖动生命周期。只有 EndDrag 才能把预览交给改单逻辑。
#ifndef RM_UI_DRAGHANDLER_MQH
#define RM_UI_DRAGHANDLER_MQH

// 把价格换成图表上的 Y 像素，用来判断鼠标有没有靠近某条线。
int PriceToY(const double price)
{
   int x = 0;
   int y = 0;
   datetime t = TimeCurrent();
   if(!ChartTimePriceToXY(0, 0, t, price, x, y))
      return -1;
   return y;
}

// 把鼠标的 Y 像素换成价格。
bool YToPrice(const int y, double &price)
{
   int subWindow = 0;
   datetime t = 0;
   int x = 0;
   return ChartXYToTimePrice(0, x, y, subWindow, t, price);
}

// MT5 原生线可能和插件色块重叠。持仓时持续保护，挂单时仅保护色块。
void RestoreLevelDrag()
{
   if(g_restoreLevelDrag && ChartSetInteger(0, CHART_DRAG_TRADE_LEVELS, true))
      g_restoreLevelDrag = false;
}

void GuardLevelDrag()
{
   if(!g_restoreLevelDrag && ChartGetInteger(0, CHART_DRAG_TRADE_LEVELS))
      g_restoreLevelDrag = ChartSetInteger(0, CHART_DRAG_TRADE_LEVELS, false);
}

// 保留原入场色块的区域。保本后 SL 与黄线重合，把可拖色块向左挪一格，
// 避免按在原来的入场位置时误拖止损或止盈。
int HandleX(const TradeLineId id, const int y)
{
   int width = (int)ChartGetInteger(0, CHART_WIDTH_IN_PIXELS);
   int x = width - 70;
   if(id != RM_LINE_ENTRY)
   {
      // 即使刚平仓时 SL 仍在开仓价，也要能分别拖动两条线。
      if((!g_entryLocked || g_entryTicket != 0) && MathAbs(y - PriceToY(g_entryPrice)) <= 18)
         x -= 60;
      if((id == RM_LINE_TP1 || id == RM_LINE_TP2) && MathAbs(y - PriceToY(g_slPrice)) <= 18)
         x = MathMin(x, width - 190);
      if(id == RM_LINE_TP2 && MathAbs(y - PriceToY(g_tp1Price)) <= 18)
         x = MathMin(x, width - 250);
   }
   if(x < PANEL_X + PANEL_W + 8)
      x = PANEL_X + PANEL_W + 8;
   return x;
}

void UpdateDragHandle(const TradeLineId id, const double price, const color clr, const string text)
{
   string obj = DragLineName(id) + "H";
   int y = PriceToY(price);
   if(y < 0)
   {
      if(ObjectFind(0, obj) >= 0)
         ObjectSetInteger(0, obj, OBJPROP_TIMEFRAMES, OBJ_NO_PERIODS);
      return;
   }

   if(ObjectFind(0, obj) < 0)
      ObjectCreate(0, obj, OBJ_BUTTON, 0, 0, 0);

   ObjectSetInteger(0, obj, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, obj, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, obj, OBJPROP_XDISTANCE, HandleX(id, y));
   ObjectSetInteger(0, obj, OBJPROP_YDISTANCE, y - 9);
   ObjectSetInteger(0, obj, OBJPROP_XSIZE, 54);
   ObjectSetInteger(0, obj, OBJPROP_YSIZE, 18);
   ObjectSetInteger(0, obj, OBJPROP_BGCOLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clrBlack);
   ObjectSetInteger(0, obj, OBJPROP_BORDER_COLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 8);
   ObjectSetString(0, obj, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetString(0, obj, OBJPROP_TEXT, text);
   ObjectSetInteger(0, obj, OBJPROP_STATE, false);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, obj, OBJPROP_BACK, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, obj, OBJPROP_ZORDER, 100);
}

// 绘制与点击共用可见性规则，避免看不见的 TP2 仍能接收鼠标操作。
bool HandleVisible(const TradeLineId id)
{
   if(id == RM_LINE_ENTRY)
      return !g_entryLocked;
   if(id == RM_LINE_TP2 && !ShowSecondTarget())
      return false;
   if(g_pending.ticket == 0)
      return true;
   if(id == RM_LINE_SL)
      return g_pending.sl > 0.0;
   if(id == RM_LINE_TP1)
      return g_pending.tp1 > 0.0;
   return g_pending.partial && g_pending.tp > 0.0;
}

void UpdateDragHandles()
{
   // 原生界面移除保护价时不能留下旧线，让人误以为服务器仍有止损/止盈。
   bool showSL = HandleVisible(RM_LINE_SL);
   bool showTP1 = HandleVisible(RM_LINE_TP1);
   bool showTP2 = HandleVisible(RM_LINE_TP2);
   if(showSL)
      UpdateDragHandle(RM_LINE_SL, g_slPrice, clrTomato, "SL");
   else
      ShowPanelObject("SLH", false);
   if(showTP1)
      UpdateDragHandle(RM_LINE_TP1, g_tp1Price, clrLimeGreen, "TP1");
   else
      ShowPanelObject("TP1H", false);
   ShowPanelObject("SL", showSL);
   ShowPanelObject("TP1", showTP1);
   ShowPanelObject("TP1LBL", showTP1);
   if(showTP2)
      UpdateDragHandle(RM_LINE_TP2, g_tp2Price, clrDodgerBlue, "TP2");
   else
      ShowPanelObject("TP2H", false);
   ShowPanelObject("TP2", showTP2);
   ShowPanelObject("TP2LBL", showTP2);
   if(HandleVisible(RM_LINE_ENTRY))
      UpdateDragHandle(RM_LINE_ENTRY, g_entryPrice, clrGold, "入场");
   else
      ShowPanelObject("ENTRYH", false);
   ShowPanelObject("ENTRY", !g_entryLocked || g_entryTicket != 0);
   // 更新价格或图表缩放后，色块也可能移到静止的鼠标下面。
   if(!g_leftWasDown && g_dragging == RM_LINE_NONE)
      UpdateHandleGuard();
}

bool PointOnHandle(const TradeLineId id, const int mouseX, const int mouseY, const double price, const int padding)
{
   int y = PriceToY(price);
   if(y < 0)
      return false;
   int x = HandleX(id, y);
   return (mouseX >= x - padding && mouseX < x + 54 + padding &&
           mouseY >= y - 9 - padding && mouseY < y + 9 + padding);
}

// 预保护范围可以重叠，真正按下时必须唯一命中可见的色块。
TradeLineId HitTestHandle(const int mouseX, const int mouseY, const int padding = 0)
{
   TradeLineId best = RM_LINE_NONE;
   TradeLineId ids[] = { RM_LINE_SL, RM_LINE_TP1, RM_LINE_TP2, RM_LINE_ENTRY };
   double prices[] = { g_slPrice, g_tp1Price, g_tp2Price, g_entryPrice };
   for(int i = 0; i < ArraySize(ids); i++)
   {
      TradeLineId id = ids[i];
      if(!HandleVisible(id) || !PointOnHandle(id, mouseX, mouseY, prices[i], padding))
         continue;
      if(padding > 0)
         return id;
      if(best != RM_LINE_NONE)
         return RM_LINE_NONE;
      best = id;
   }
   return best;
}

// ZORDER 只影响图表对象之间的优先级，不能阻止 MT5 自带交易线响应。
// 提前接管色块边缘，松手后指针还在色块上时继续保护，离开才恢复。
void UpdateHandleGuard()
{
   if(g_entryLocked || g_dragging != RM_LINE_NONE || HitTestHandle(g_mouseX, g_mouseY, 8) != RM_LINE_NONE)
      GuardLevelDrag();
   else
      RestoreLevelDrag();
}

string DragLineName(const TradeLineId dragId)
{
   if(dragId == RM_LINE_SL)
      return Obj("SL");
   if(dragId == RM_LINE_TP1)
      return Obj("TP1");
   if(dragId == RM_LINE_ENTRY)
      return Obj("ENTRY");
   return Obj("TP2");
}

// 开始拖线：暂时关掉“拖图表翻页”，否则鼠标一动图表就跟着跑。
void BeginDrag(const TradeLineId dragId)
{
   if(g_entryLocked && dragId == RM_LINE_ENTRY)
      return;
   GuardLevelDrag();
   // 同步读回，确认 MT5 已执行禁拖命令，避免原生线与插件同时提交。
   if(ChartGetInteger(0, CHART_DRAG_TRADE_LEVELS) != 0)
   {
      SetStatus("未能锁定原生交易线，已取消拖动");
      return;
   }
   g_dragStartY = g_mouseY;
   g_grabOffsetY = g_mouseY - PriceToY(ObjectGetDouble(0, DragLineName(dragId), OBJPROP_PRICE));
   g_dragMoved = false;
   g_dragging = dragId;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, false);
}

// 拖动过程中，让线跟着鼠标的 Y 位置走。
void MoveDraggedLine(const int mouseY)
{
   if(g_dragging == RM_LINE_NONE)
      return;

   if(!g_dragMoved && MathAbs(mouseY - g_dragStartY) < 3)
      return; // 只点击色块不移动任何价位，包括持仓的止损与止盈
   double price = 0.0;
   if(!YToPrice(mouseY - g_grabOffsetY, price))
      return;

   g_dragMoved = true;
   price = NormalizePrice(price);
   ObjectSetDouble(0, DragLineName(g_dragging), OBJPROP_PRICE, price);

   if(g_dragging == RM_LINE_SL)
      g_slPrice = price;
   else if(g_dragging == RM_LINE_TP1)
      g_tp1Price = price;
   else if(g_dragging == RM_LINE_ENTRY)
      g_entryPrice = price;
   else
      g_tp2Price = price;
}

// 松开鼠标后结束拖动，恢复图表翻页。
// 先区分挂单、空仓规划、持仓三种状态。只有空仓规划才可以自动翻转止盈。
void EndDrag()
{
   if(g_dragging == RM_LINE_NONE)
      return;

   SyncLinesFromChart();
   if(g_dragging == RM_LINE_NONE)
      return; // 持仓已变化，RefreshEntryLock 已取消这次拖动
   TradeLineId finished = g_dragging;
   g_dragging = RM_LINE_NONE;
   ChartSetInteger(0, CHART_MOUSE_SCROLL, g_mouseScroll);
   if(!g_dragMoved)
      return;

   if(g_pending.ticket != 0 && !g_entryLocked)
      ApplyPendingDrag(finished);
   else if(finished == RM_LINE_SL && !g_entryLocked)
   {
      AlignTargetsToSL();
      ApplyLinePrices();
   }
   else if(finished != RM_LINE_ENTRY && g_entryTicket != 0)
      ApplyLinesToManagedPositions(DragLineName(finished));
   UpdatePanel();
   SaveState();
}

#endif // RM_UI_DRAGHANDLER_MQH
