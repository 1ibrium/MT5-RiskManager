// 显示价格、手数、盈亏和开关状态。止损金额按当前上下文选取市价、挂单或剩余持仓。
#ifndef RM_UI_PANEL_MQH
#define RM_UI_PANEL_MQH

void UpdateStopCash(const double bid, const double ask, const double buyLots, const double sellLots)
{
   string label = "市价止损盈亏";
   string amount = "--";
   if(g_entryLocked)
   {
      label = "持仓止损盈亏";
      if(g_entryTicket == 0)
         amount = "多笔未合计";
      else if(PositionSelectByTicket(g_entryTicket))
      {
         bool preview = g_dragging == RM_LINE_SL && g_dragMoved && IsManagedTicket(g_entryTicket) && TradeArmed(g_entryTicket);
         if(preview)
            label = "止损盈亏预览";
         double sl = preview ? g_slPrice : PositionGetDouble(POSITION_SL);
         amount = StopCashText(PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY,
                               PositionGetDouble(POSITION_VOLUME), PositionGetDouble(POSITION_PRICE_OPEN),
                               sl, PositionGetDouble(POSITION_SWAP));
      }
   }
   else if(g_pending.ticket != 0)
   {
      bool preview = g_dragMoved && (g_dragging == RM_LINE_SL || g_dragging == RM_LINE_ENTRY);
      label = preview ? "止损盈亏预览" : "挂单止损盈亏";
      bool buy = g_pending.type == ORDER_TYPE_BUY_LIMIT || g_pending.type == ORDER_TYPE_BUY_STOP;
      double entry = preview && g_dragging == RM_LINE_ENTRY ? g_entryPrice : g_pending.entry;
      double sl = preview && g_dragging == RM_LINE_SL ? g_slPrice : g_pending.sl;
      if(sl <= 0.0 || (buy ? sl < entry : sl > entry))
         amount = StopCashText(buy, g_pending.volume, entry, sl, 0.0);
   }
   else if(buyLots > 0.0 || sellLots > 0.0)
   {
      bool buy = buyLots > 0.0;
      amount = StopCashText(buy, buy ? buyLots : sellLots, buy ? ask : bid, g_slPrice, 0.0);
   }
   SetLabel(Obj("L_SLCASH"), label);
   SetLabel(Obj("V_SLCASH"), amount, StringFind(amount, "+") == 0 ? clrLimeGreen : clrWhite);
}

// 挂单按入场价和实际/计划手数估算止损盈亏，不和市价单混用。
void UpdatePendingStopCash()
{
   string label = "挂单止损盈亏";
   string amount = "--";
   if(!g_entryLocked && g_pending.ticket != 0)
   {
      bool preview = g_dragMoved && (g_dragging == RM_LINE_SL || g_dragging == RM_LINE_ENTRY);
      if(preview)
         label = "挂单止损预览";
      bool buy = g_pending.type == ORDER_TYPE_BUY_LIMIT || g_pending.type == ORDER_TYPE_BUY_STOP;
      double entry = preview && g_dragging == RM_LINE_ENTRY ? g_entryPrice : g_pending.entry;
      double sl = preview && g_dragging == RM_LINE_SL ? g_slPrice : g_pending.sl;
      if(sl <= 0.0 || (buy ? sl < entry : sl > entry))
         amount = StopCashText(buy, g_pending.volume, entry, sl, 0.0);
   }
   else if(!g_entryLocked)
   {
      ENUM_ORDER_TYPE pendingType = ORDER_TYPE_BUY;
      string pendingName = "";
      if(DetectPending(pendingType, pendingName))
      {
         bool buy = (pendingType == ORDER_TYPE_BUY_LIMIT || pendingType == ORDER_TYPE_BUY_STOP);
         double lots = CalcLots(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, g_entryPrice, g_slPrice);
         amount = StopCashText(buy, lots, g_entryPrice, g_slPrice, 0.0);
      }
   }
   SetLabel(Obj("L_PENDCASH"), label);
   SetLabel(Obj("V_PENDCASH"), amount, StringFind(amount, "+") == 0 ? clrLimeGreen : clrWhite);
}

void UpdateExpiryButton()
{
   g_displayedExpiryTicket = g_pending.ticket;
   string text = "有效时间: " + BoundExpiryText();
   string tip = "设置下一张挂单的有效时间";
   if(g_pending.ticket != 0)
      tip = TicketText(g_pending.ticket) + " 点击后从现在重新计时，不改入场、手数、止损和止盈";
   ObjectSetString(0, Obj("EXPIRY"), OBJPROP_TEXT, text);
   ObjectSetString(0, Obj("EXPIRY"), OBJPROP_TOOLTIP, tip);
}

void UpdateBreakEvenButton()
{
   g_displayedBEKey = BoundBreakEvenKey();
   bool bound = g_displayedBEKey != "";
   bool missing = bound && !GlobalVariableCheck(g_displayedBEKey);
   g_displayedBE = bound ? (!missing && GlobalVariableGet(g_displayedBEKey) > 0.5) : g_moveBE;
   string text = bound ? "TP1后保本: " : "新单保本: ";
   text += missing ? "未知" : (g_displayedBE ? "开" : "关");
   string tip = "仅设置新单的 TP1 后保本，不改变已有止损";
   if(bound)
      tip = TicketText(g_entryLocked ? g_entryTicket : g_pending.ticket) + " 和新单的 TP1 后保本";
   ObjectSetString(0, Obj("BE"), OBJPROP_TEXT, text);
   ObjectSetString(0, Obj("BE"), OBJPROP_TOOLTIP, tip);
   ObjectSetInteger(0, Obj("BE"), OBJPROP_BGCOLOR, g_displayedBE ? C'24,96,72' : C'40,48,64');
}

// 面板读取报价和订单快照，只更新预览与本地状态。不要在刷新路径里发交易请求。
// 刷新面板上的全部数字。拖线、改风险、行情跳动时都会调用。
void UpdatePanel()
{
   if(!g_panelReady)
      return;

   SyncLinesFromChart();
   RefreshManagedLines();

   double bid = BidPrice();
   double ask = AskPrice();
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   string currency = AccountInfoString(ACCOUNT_CURRENCY);
   double riskMoney = equity * g_riskPercent / 100.0;
   int spread = (int)SymbolInfoInteger(_Symbol, SYMBOL_SPREAD);
   double buyLots = 0.0;
   double sellLots = 0.0;

   // SL 在价格下方，只能做多；SL 在价格上方，只能做空。
   bool slBelow = (g_slPrice > 0.0 && g_slPrice < bid);
   bool slAbove = (g_slPrice > ask);

   if(slBelow)
      buyLots = CalcLots(ORDER_TYPE_BUY, ask, g_slPrice);
   if(slAbove)
      sellLots = CalcLots(ORDER_TYPE_SELL, bid, g_slPrice);

   double distPoints = (g_slPrice > 0.0) ? MathAbs(bid - g_slPrice) / _Point : 0.0;
   double rrBuy1 = RewardRisk(true, ask, g_slPrice, g_tp1Price);
   double rrBuy2 = RewardRisk(true, ask, g_slPrice, g_tp2Price);
   double rrSell1 = RewardRisk(false, bid, g_slPrice, g_tp1Price);
   double rrSell2 = RewardRisk(false, bid, g_slPrice, g_tp2Price);

   SetLabel(Obj("V_EQ"), DoubleToString(equity, 2) + " " + currency);
   SetLabel(Obj("V_RISK"), DoubleToString(g_riskPercent, 2) + " %");
   SetLabel(Obj("V_MONEY"), DoubleToString(riskMoney, 2) + " " + currency);
   UpdateStopCash(bid, ask, buyLots, sellLots);
   SetLabel(Obj("V_SL"), g_slPrice > 0.0 ? DoubleToString(g_slPrice, _Digits) : "未设止损");
   SetLabel(Obj("V_DIST"), DoubleToString(distPoints, 0) + " 点");
   SetLabel(Obj("V_BUYLOT"), (buyLots > 0.0 ? DoubleToString(buyLots, VolumeDigits()) : "--"), (slBelow ? clrLimeGreen : clrGray));
   SetLabel(Obj("V_SELLLOT"), (sellLots > 0.0 ? DoubleToString(sellLots, VolumeDigits()) : "--"), (slAbove ? clrTomato : clrGray));

   string rrText = "TP1 -- / TP2 --";
   double marketRr1 = 0.0;
   double marketRr2 = 0.0;
   if(slBelow)
   {
      marketRr1 = rrBuy1;
      marketRr2 = rrBuy2;
      rrText = "多  " + (rrBuy1 > 0.0 ? DoubleToString(rrBuy1, 2) : "--") + " / " + (rrBuy2 > 0.0 ? DoubleToString(rrBuy2, 2) : "--");
   }
   else if(slAbove)
   {
      marketRr1 = rrSell1;
      marketRr2 = rrSell2;
      rrText = "空  " + (rrSell1 > 0.0 ? DoubleToString(rrSell1, 2) : "--") + " / " + (rrSell2 > 0.0 ? DoubleToString(rrSell2, 2) : "--");
   }
   bool second = ShowSecondTarget();
   if(!second && StringFind(rrText, " / ") >= 0)
      rrText = StringSubstr(rrText, 0, StringFind(rrText, " / ")) + " / 滑动";
   SetLabel(Obj("V_RR"), rrText);

   bool pendingBuySide = (!g_entryLocked && g_slPrice > 0.0 && g_entryPrice > 0.0 && g_slPrice < g_entryPrice);
   bool pendingSellSide = (!g_entryLocked && g_slPrice > 0.0 && g_entryPrice > 0.0 && g_slPrice > g_entryPrice);
   double pendingRr1 = 0.0;
   double pendingRr2 = 0.0;
   string pendingRrText = "TP1 -- / TP2 --";
   if(pendingBuySide)
   {
      pendingRr1 = RewardRisk(true, g_entryPrice, g_slPrice, g_tp1Price);
      if(g_pending.ticket == 0 || g_pending.partial)
         pendingRr2 = RewardRisk(true, g_entryPrice, g_slPrice, g_tp2Price);
      pendingRrText = "多  " + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) : "--") + " / " + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) : "--");
   }
   else if(pendingSellSide)
   {
      pendingRr1 = RewardRisk(false, g_entryPrice, g_slPrice, g_tp1Price);
      if(g_pending.ticket == 0 || g_pending.partial)
         pendingRr2 = RewardRisk(false, g_entryPrice, g_slPrice, g_tp2Price);
      pendingRrText = "空  " + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) : "--") + " / " + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) : "--");
   }
   if(!second && StringFind(pendingRrText, " / ") >= 0)
      pendingRrText = StringSubstr(pendingRrText, 0, StringFind(pendingRrText, " / ")) + " / 滑动";
   SetLabel(Obj("V_PENDRR"), pendingRrText);
   UpdatePendingStopCash();

   string tp1Text = "TP1  市" + (marketRr1 > 0.0 ? DoubleToString(marketRr1, 2) + "R" : "--");
   string tp2Text = (ChartTrailMode() == TRAIL_TP3 ? "TP3启动  市" : "TP2  市") + (marketRr2 > 0.0 ? DoubleToString(marketRr2, 2) + "R" : "--");
   if(pendingBuySide || pendingSellSide)
   {
      tp1Text += " 挂" + (pendingRr1 > 0.0 ? DoubleToString(pendingRr1, 2) + "R" : "--");
      tp2Text += " 挂" + (pendingRr2 > 0.0 ? DoubleToString(pendingRr2, 2) + "R" : "--");
   }
   UpdatePriceLabel("TP1LBL", g_tp1Price, tp1Text, clrBlack);
   UpdatePriceLabel("TP2LBL", g_tp2Price, tp2Text, clrBlack);

   color spreadClr = clrWhite;
   if(InpMaxSpreadPoints > 0 && spread > InpMaxSpreadPoints)
      spreadClr = clrTomato;
   SetLabel(Obj("V_SPREAD"), IntegerToString(spread) + " 点", spreadClr);

   ObjectSetString(0, Obj("PARTIAL"), OBJPROP_TEXT, g_partialEnable ? "部分止盈: 开" : "部分止盈: 关");
   ObjectSetInteger(0, Obj("PARTIAL"), OBJPROP_BGCOLOR, g_partialEnable ? C'24,96,72' : C'40,48,64');
   UpdateBreakEvenButton();
   UpdateTrailControls();
   SetLabel(Obj("V_PCT"), "TP1 平 " + DoubleToString(g_tp1ClosePercent, 0) + "%");
   SetLabel(Obj("STATUS"), g_status, g_statusAlert ? clrTomato : clrSilver);

   // 当前方向对应的按钮更亮，另一个变暗，减少点错方向。
   ObjectSetInteger(0, Obj("BUY"), OBJPROP_BGCOLOR, slBelow ? C'18,132,78' : C'36,56,48');
   ObjectSetInteger(0, Obj("SELL"), OBJPROP_BGCOLOR, slAbove ? C'176,52,52' : C'64,40,40');

   ENUM_ORDER_TYPE pendingType = ORDER_TYPE_BUY;
   string pendingName = "挂单";
   string r2Text = g_entryLocked ? "入场价已锁定" : "入场放到 2R";
   if(g_pending.ticket != 0)
      r2Text = "规划另一张挂单";
   else if(g_draftBesides != 0)
      r2Text = "返回挂单 " + TicketText(g_draftBesides);
   ObjectSetString(0, Obj("R2"), OBJPROP_TEXT, r2Text);
   ObjectSetInteger(0, Obj("R2"), OBJPROP_BGCOLOR, g_entryLocked ? C'40,48,64' : C'54,72,48');
   if(g_entryLocked)
   {
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, "挂单已锁");
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, C'40,48,64');
      if(g_entryTicket != 0)
         UpdatePriceLabel("ENTRYLBL", g_entryPrice, "入场已锁 " + TicketText(g_entryTicket) + "  " + DoubleToString(g_entryPrice, _Digits), clrBlack);
   }
   else if(g_pending.ticket != 0)
   {
      string binding = TicketText(g_pending.ticket) + "  " + DoubleToString(g_pending.volume, VolumeDigits()) + " 手";
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, g_panelCollapsed ? "改单中" : "拖线改单  " + binding);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, C'36,64,96');
      bool pendingBuy = g_pending.type == ORDER_TYPE_BUY_LIMIT || g_pending.type == ORDER_TYPE_BUY_STOP;
      string pendingCash = StopCashText(pendingBuy, g_pending.volume, g_pending.entry, g_pending.sl, 0.0);
      UpdatePriceLabel("ENTRYLBL", g_entryPrice, "挂单 " + binding + (g_pending.partial ? " 分批" : " TP1全平") + "  SL " + pendingCash, clrBlack);
   }
   else if(DetectPending(pendingType, pendingName))
   {
      bool pendingBuy = (pendingType == ORDER_TYPE_BUY_LIMIT || pendingType == ORDER_TYPE_BUY_STOP);
      double pendingLots = CalcLots(pendingBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, g_entryPrice, g_slPrice);
      string lotText = (pendingLots > 0.0 ? DoubleToString(pendingLots, VolumeDigits()) : "--");
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, pendingName + "  " + lotText);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, pendingBuy ? C'18,96,72' : C'120,48,48');
      string cash = StopCashText(pendingBuy, pendingLots, g_entryPrice, g_slPrice, 0.0);
      UpdatePriceLabel("ENTRYLBL", g_entryPrice, "入场  " + pendingName + "  " + lotText + "  SL " + cash, clrBlack);
   }
   else
   {
      ObjectSetString(0, Obj("PENDING"), OBJPROP_TEXT, "挂单");
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_BGCOLOR, C'36,64,96');
      UpdatePriceLabel("ENTRYLBL", g_entryPrice > 0.0 ? g_entryPrice : bid, "入场  拖离现价后挂单", clrBlack);
   }
   ShowPanelObject("ENTRYLBL", !g_entryLocked || g_entryTicket != 0);
   UpdateExpiryButton();
   ObjectSetString(0, Obj("CANCELTP"), OBJPROP_TEXT, g_cancelIfTpHit ? "止盈先到撤单: 开" : "止盈先到撤单: 关");
   ObjectSetInteger(0, Obj("CANCELTP"), OBJPROP_BGCOLOR, g_cancelIfTpHit ? C'24,96,72' : C'40,48,64');

   UpdateDragHandles();
   ChartRedraw(0);
}

#endif // RM_UI_PANEL_MQH
