// 绘制和重排计划线。自动翻转止盈与 2R 定位用于规划，不负责向服务器发单。
#ifndef RM_UI_TRADELINES_MQH
#define RM_UI_TRADELINES_MQH

// 创建或更新一条水平线。
// selectable 只决定线型。线本身不可选，实际拖动由右侧色块处理。
void CreateHLine(const string name, const double price, const color clr, const string text, const bool selectable)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_HLINE, 0, 0, price);

   ObjectSetDouble(0, name, OBJPROP_PRICE, price);                 // 线的价格
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);                  // 颜色
   ObjectSetInteger(0, name, OBJPROP_STYLE, selectable ? STYLE_SOLID : STYLE_DOT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);                    // 线保持细线，拖动改由右侧操作块完成
   ObjectSetInteger(0, name, OBJPROP_BACK, false);                 // 画在 K 线前面，方便拖
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, false);           // 线本身不拖，避免碰到线就被拽走
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 5);
   ObjectSetString(0, name, OBJPROP_TEXT, text);                   // 线上显示的文字
   ObjectSetString(0, name, OBJPROP_TOOLTIP, text);
}

// 如果还没有保存过线的位置，就按当前价格自动放一组默认线。
// 默认止损大约是价格的 0.2%，TP1 约 1.5 倍止损距离，TP2 约 2.5 倍。
void EnsureDefaultLines()
{
   double bid = BidPrice();
   if(bid <= 0.0)
      return;

   double dist = bid * 0.002;
   double minDist = MathMax(TickSize() * 20.0, _Point * 20.0);
   if(dist < minDist)
      dist = minDist;
   dist = NormalizePrice(dist);
   if(dist <= 0.0)
      dist = minDist;

   if(g_slPrice <= 0.0)
      g_slPrice = NormalizePrice(bid - dist);
   if(g_tp1Price <= 0.0)
      g_tp1Price = NormalizePrice(bid + dist * 1.5);
   if(g_tp2Price <= 0.0)
      g_tp2Price = NormalizePrice(bid + dist * 2.5);
   if(g_entryPrice <= 0.0)
      g_entryPrice = NormalizePrice(bid);

   g_slPrice    = NormalizePrice(g_slPrice);
   g_tp1Price   = NormalizePrice(g_tp1Price);
   g_tp2Price   = NormalizePrice(g_tp2Price);
   g_entryPrice = NormalizePrice(g_entryPrice);
}

// 把 4 条线画到图表上。
void DrawTradeLines()
{
   EnsureDefaultLines();
   CreateHLine(Obj("SL"), g_slPrice, clrTomato, "SL", true);
   CreateHLine(Obj("TP1"), g_tp1Price, clrLimeGreen, "TP1", true);
   CreateHLine(Obj("TP2"), g_tp2Price, clrDodgerBlue, "TP2", true);
   CreateHLine(Obj("ENTRY"), g_entryPrice, clrGold, "入场", true);
   UpdateDragHandles();
}

// 小周期里默认止损可能超出当前屏幕。重置时把线收进可见价格范围。
void FitLinesIntoView()
{
   double pmax = ChartGetDouble(0, CHART_PRICE_MAX);
   double pmin = ChartGetDouble(0, CHART_PRICE_MIN);
   double bid = BidPrice();
   if(pmax <= pmin || bid <= 0.0)
      return;

   double margin = (pmax - pmin) * 0.08;
   double top = pmax - margin;
   double bot = pmin + margin;
   if(top <= bot)
      return;

   double maxUp = top - bid;
   double maxDn = bid - bot;
   if(maxUp <= TickSize() || maxDn <= TickSize())
      return;

   double slDist = MathAbs(bid - g_slPrice);
   double tpDist = MathMax(MathAbs(g_tp1Price - bid), MathAbs(g_tp2Price - bid));
   bool longSide = (g_slPrice < bid);

   if(longSide)
   {
      if(slDist > maxDn)
         slDist = maxDn;
      if(tpDist > maxUp)
         tpDist = maxUp;
   }
   else
   {
      if(slDist > maxUp)
         slDist = maxUp;
      if(tpDist > maxDn)
         tpDist = maxDn;
   }

   if(slDist < TickSize() * 5.0)
      slDist = TickSize() * 5.0;
   if(tpDist < slDist * 1.2)
      tpDist = slDist * 1.2;

   g_entryPrice = NormalizePrice(bid);
   if(longSide)
   {
      g_slPrice = NormalizePrice(bid - slDist);
      g_tp1Price = NormalizePrice(bid + tpDist * 0.6);
      g_tp2Price = NormalizePrice(bid + tpDist);
   }
   else
   {
      g_slPrice = NormalizePrice(bid + slDist);
      g_tp1Price = NormalizePrice(bid - tpDist * 0.6);
      g_tp2Price = NormalizePrice(bid - tpDist);
   }
}

// 把内存里的价格写回图表线。自动翻转 TP 方向后需要调用。
void ApplyLinePrices()
{
   if(ObjectFind(0, Obj("SL")) >= 0)
      ObjectSetDouble(0, Obj("SL"), OBJPROP_PRICE, g_slPrice);
   if(ObjectFind(0, Obj("TP1")) >= 0)
      ObjectSetDouble(0, Obj("TP1"), OBJPROP_PRICE, g_tp1Price);
   if(ObjectFind(0, Obj("TP2")) >= 0)
      ObjectSetDouble(0, Obj("TP2"), OBJPROP_PRICE, g_tp2Price);
   if(ObjectFind(0, Obj("ENTRY")) >= 0)
      ObjectSetDouble(0, Obj("ENTRY"), OBJPROP_PRICE, g_entryPrice);
}

// 当你把 SL 从价格下方拖到上方，说明你准备做空。
// 这时如果 TP 还在价格上方，就自动翻到下方，免得你再手动拖两条线。
// 如果你已经把 TP 放到了正确一侧，这里不会强行改你的位置。
void AlignTargetsToSL()
{
   double bid = BidPrice();
   double ask = AskPrice();
   double dist = MathAbs(bid - g_slPrice);
   if(dist <= 0.0)
      return;

   if(g_slPrice < bid)   // SL 在价格下方：这是做多布局
   {
      if(g_tp1Price <= ask)
         g_tp1Price = NormalizePrice(ask + dist * 1.5);
      if(g_tp2Price <= g_tp1Price)
         g_tp2Price = NormalizePrice(ask + dist * 2.5);
   }
   else if(g_slPrice > ask)   // SL 在价格上方：这是做空布局
   {
      if(g_tp1Price >= bid)
         g_tp1Price = NormalizePrice(bid - dist * 1.5);
      if(g_tp2Price >= g_tp1Price || g_tp2Price <= 0.0)
         g_tp2Price = NormalizePrice(bid - dist * 2.5);
   }
}

// 把若干像素换成价格距离，用来把文字抬到线的上方，避免被线从中间划过。
double PixelsToPrice(const int pixels)
{
   double pmax = ChartGetDouble(0, CHART_PRICE_MAX);
   double pmin = ChartGetDouble(0, CHART_PRICE_MIN);
   int height = (int)ChartGetInteger(0, CHART_HEIGHT_IN_PIXELS);
   if(height <= 0 || pmax <= pmin)
      return _Point * pixels;
   return (pmax - pmin) * pixels / height;
}

// 水平线自己的文字经常不会画在图上，所以另外放一个跟着价格走的文字标签。
// 文字锚在线的上方，不和线重叠。
void UpdatePriceLabel(const string name, const double price, const string text, const color clr)
{
   string obj = Obj(name);
   datetime when = iTime(_Symbol, _Period, 0);
   if(when <= 0)
      when = TimeCurrent();

   double labelPrice = price + PixelsToPrice(4);

   if(ObjectFind(0, obj) < 0)
      ObjectCreate(0, obj, OBJ_TEXT, 0, when, labelPrice);

   ObjectSetInteger(0, obj, OBJPROP_TIME, when);
   ObjectSetDouble(0, obj, OBJPROP_PRICE, labelPrice);
   ObjectSetString(0, obj, OBJPROP_TEXT, "  " + text);
   ObjectSetString(0, obj, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetInteger(0, obj, OBJPROP_FONTSIZE, 10);
   ObjectSetInteger(0, obj, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, obj, OBJPROP_ANCHOR, ANCHOR_LEFT_LOWER);
   ObjectSetInteger(0, obj, OBJPROP_SELECTABLE, false);
   ObjectSetInteger(0, obj, OBJPROP_HIDDEN, true);
   ObjectSetInteger(0, obj, OBJPROP_BACK, false);
   ObjectSetInteger(0, obj, OBJPROP_ZORDER, 8);
}

// 按当前价格重新放置 SL / TP 线。
void ResetLines()
{
   RefreshEntryLock();
   if(g_pending.ticket != 0)
   {
      SetStatus(TicketText(g_pending.ticket) + " 跟随挂单中，不能重置线");
      return;
   }
   if(g_entryLocked)
   {
      SetStatus("持仓中不能重置线，请分别调整 SL / TP");
      return;
   }
   g_slPrice = 0.0;
   g_tp1Price = 0.0;
   g_tp2Price = 0.0;
   g_entryPrice = 0.0;
   EnsureDefaultLines();
   FitLinesIntoView();
   DrawTradeLines();
   SaveState();
   SetStatus("已按当前屏幕范围重置 SL / TP 线");
   UpdatePanel();
}

// 按当前 SL 和 TP1，只把入场黄线放到刚好 2R 的位置，不自动挂单。
// 做多：入场 = (TP1 + 2 * SL) / 3
// 做空：入场 = (2 * SL + TP1) / 3
void PlacePendingAt2R()
{
   SyncLinesFromChart();
   if(g_pending.ticket != 0)
   {
      g_draftBesides = g_pending.ticket;
      ZeroMemory(g_pending);
      RestoreLevelDrag();
      SetStatus("规划新单，拖线不改原挂单");
      return;
   }
   if(g_draftBesides != 0)
   {
      g_draftBesides = 0;
      RefreshPendingLines();
      SetStatus("已退出新单规划");
      return;
   }
   if(g_entryLocked)
   {
      SetStatus("持仓中，入场价已锁定");
      return;
   }
   double bid = BidPrice();
   double ask = AskPrice();
   double sl = NormalizePrice(g_slPrice);
   double tp1 = NormalizePrice(g_tp1Price);
   bool isBuy = (sl < bid && tp1 > sl);
   bool isSell = (sl > ask && tp1 < sl);

   if(!isBuy && !isSell)
   {
      SetStatus("请先把 SL 和 TP1 放到同一方向，再把入场线放到 2R");
      return;
   }

   double entry = isBuy ? (tp1 + 2.0 * sl) / 3.0 : (2.0 * sl + tp1) / 3.0;
   entry = NormalizePrice(entry);
   if((isBuy && (entry <= sl || entry >= tp1)) || (isSell && (entry >= sl || entry <= tp1)))
   {
      SetStatus("算不出有效的 2R 入场价，请检查 SL 和 TP1");
      return;
   }

   g_entryPrice = entry;
   ApplyLinePrices();
   SaveState();
   SetStatus("入场线已放到 2R：" + DoubleToString(entry, _Digits));
   UpdatePanel();
}

#endif // RM_UI_TRADELINES_MQH
