// 面板坐标、展开收起、滚轮热区。修改行高或按钮位置时同步检查热区。
#ifndef RM_UI_PANELLAYOUT_MQH
#define RM_UI_PANELLAYOUT_MQH

// 鼠标是否点在左上角面板上。点面板时不要开始拖线。
int PanelHeight()
{
   return g_panelCollapsed ? 118 : PANEL_H;
}

bool MouseOnPanel(const int x, const int y)
{
   return (x >= PANEL_X && x <= PANEL_X + PANEL_W && y >= PANEL_Y && y <= PANEL_Y + PanelHeight());
}

bool PointInRect(const int x, const int y, const int left, const int top, const int w, const int h)
{
   return (x >= left && x <= left + w && y >= top && y <= top + h);
}

bool MouseOnRiskZone(const int x, const int y)
{
   if(g_panelCollapsed)
      return PointInRect(x, y, PANEL_X, PANEL_Y + 28, PANEL_W, 24);
   return PointInRect(x, y, PANEL_X, PANEL_Y + 50, PANEL_W, 24);
}

bool MouseOnExpiryZone(const int x, const int y)
{
   if(g_panelCollapsed)
      return false;
   return PointInRect(x, y, PANEL_X + 12, PANEL_Y + 372, 244, 24);
}

bool MouseOnPendingZone(const int x, const int y)
{
   if(g_panelCollapsed)
      return PointInRect(x, y, PANEL_X + 12, PANEL_Y + 54, 244, 28);
   if(PointInRect(x, y, PANEL_X, PANEL_Y + 32 + 9 * ROW_H, PANEL_W, ROW_H))
      return true;   // 挂单盈亏比
   if(PointInRect(x, y, PANEL_X + 12, PANEL_Y + 314, 244, 26))
      return true;   // 挂单按钮
   if(MouseOnExpiryZone(x, y))
      return true;   // 有效时间
   return false;
}

// 第一次把整个面板画出来。之后刷新数字时只改文字，不重建对象。
void CreatePanel()
{
   RectLabel(Obj("BG"), PANEL_X, PANEL_Y, PANEL_W, PANEL_H, C'18,22,30', C'70,82,104');
   ObjectSetString(0, Obj("BG"), OBJPROP_TEXT, "Risk Manager 面板");
   TextLabel(Obj("TITLE"), PANEL_X + 12, PANEL_Y + 7, "RISK MANAGER v" + RM_VERSION, clrWhite, 9);
   Button(Obj("FOLD"), PANEL_X + 158, PANEL_Y + 6, 46, 18, "收起", C'40,48,64', clrWhite);
   Button(Obj("EXIT"), PANEL_X + 210, PANEL_Y + 6, 46, 18, "关闭", C'70,54,28', clrWhite);

   int y = PANEL_Y + 32;
   TextLabel(Obj("L_EQ"), PANEL_X + 12, y, "净值", clrSilver, 9);
   TextLabel(Obj("V_EQ"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_RISK"), PANEL_X + 12, y, "风险 %", clrSilver, 9);
   TextLabel(Obj("V_RISK"), PANEL_X + 148, y, "-", clrGold, 10);
   y += ROW_H;
   TextLabel(Obj("L_MONEY"), PANEL_X + 12, y, "风险预算", clrSilver, 9);
   TextLabel(Obj("V_MONEY"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_SLCASH"), PANEL_X + 12, y, "市价止损盈亏", clrSilver, 9);
   TextLabel(Obj("V_SLCASH"), PANEL_X + 118, y, "--", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_SL"), PANEL_X + 12, y, "止损价", clrSilver, 9);
   TextLabel(Obj("V_SL"), PANEL_X + 118, y, "-", clrTomato, 9);
   y += ROW_H;
   TextLabel(Obj("L_DIST"), PANEL_X + 12, y, "止损距离", clrSilver, 9);
   TextLabel(Obj("V_DIST"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_BUYLOT"), PANEL_X + 12, y, "Buy 手数", clrSilver, 9);
   TextLabel(Obj("V_BUYLOT"), PANEL_X + 118, y, "-", clrLimeGreen, 10);
   y += ROW_H;
   TextLabel(Obj("L_SELLLOT"), PANEL_X + 12, y, "Sell 手数", clrSilver, 9);
   TextLabel(Obj("V_SELLLOT"), PANEL_X + 118, y, "-", clrTomato, 10);
   y += ROW_H;
   TextLabel(Obj("L_RR"), PANEL_X + 12, y, "市价盈亏比", clrSilver, 9);
   TextLabel(Obj("V_RR"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_PENDRR"), PANEL_X + 12, y, "挂单盈亏比", clrSilver, 9);
   TextLabel(Obj("V_PENDRR"), PANEL_X + 118, y, "-", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_PENDCASH"), PANEL_X + 12, y, "挂单止损盈亏", clrSilver, 9);
   TextLabel(Obj("V_PENDCASH"), PANEL_X + 118, y, "--", clrWhite, 9);
   y += ROW_H;
   TextLabel(Obj("L_SPREAD"), PANEL_X + 12, y, "点差", clrSilver, 9);
   TextLabel(Obj("V_SPREAD"), PANEL_X + 118, y, "-", clrWhite, 9);

   Button(Obj("RISK_DN"), PANEL_X + 118, PANEL_Y + 52, 24, 20, "-", C'40,48,64', clrWhite);
   Button(Obj("RISK_UP"), PANEL_X + 228, PANEL_Y + 52, 24, 20, "+", C'40,48,64', clrWhite);

   Button(Obj("BUY"), PANEL_X + 12, PANEL_Y + 278, 118, 32, "BUY", C'18,132,78', clrWhite);
   Button(Obj("SELL"), PANEL_X + 138, PANEL_Y + 278, 118, 32, "SELL", C'176,52,52', clrWhite);
   Button(Obj("PENDING"), PANEL_X + 12, PANEL_Y + 314, 244, 26, "挂单", C'36,64,96', clrWhite);
   Button(Obj("R2"), PANEL_X + 12, PANEL_Y + 344, 244, 24, "入场放到 2R", C'54,72,48', clrWhite);
   Button(Obj("EXPIRY"), PANEL_X + 12, PANEL_Y + 372, 244, 24, "有效时间: 一直有效", C'40,48,64', clrWhite);
   Button(Obj("CANCELTP"), PANEL_X + 12, PANEL_Y + 400, 244, 24, "止盈先到撤单: 开", C'24,96,72', clrWhite);

   Button(Obj("PARTIAL"), PANEL_X + 12, PANEL_Y + 430, 118, 24, "部分止盈: 开", C'40,48,64', clrWhite);
   Button(Obj("BE"), PANEL_X + 138, PANEL_Y + 430, 118, 24, "TP1后保本: 开", C'40,48,64', clrWhite);
   Button(Obj("PCT_DN"), PANEL_X + 12, PANEL_Y + 460, 24, 22, "-", C'40,48,64', clrWhite);
   TextLabel(Obj("V_PCT"), PANEL_X + 44, PANEL_Y + 462, "TP1 平 50%", clrWhite, 9);
   Button(Obj("PCT_UP"), PANEL_X + 138, PANEL_Y + 460, 24, 22, "+", C'40,48,64', clrWhite);
   Button(Obj("RESET"), PANEL_X + 170, PANEL_Y + 460, 86, 22, "重置线", C'40,48,64', clrWhite);
   Button(Obj("CLOSE"), PANEL_X + 12, PANEL_Y + 488, 118, 22, "平掉持仓", C'70,54,28', clrWhite);
   Button(Obj("ADOPT"), PANEL_X + 138, PANEL_Y + 488, 118, 22, "接管持仓", C'36,64,96', clrWhite);

   Button(Obj("TRMODE"), PANEL_X + 12, PANEL_Y + 516, 118, 22, "新单 固定 TP2", C'40,48,64', clrWhite);
   TextLabel(Obj("TRDETAIL"), PANEL_X + 138, PANEL_Y + 519, "", clrSilver, 9);
   Button(Obj("TRSCOPE"), PANEL_X + 12, PANEL_Y + 544, 118, 22, "新单距离 >", C'36,64,96', clrWhite);
   Button(Obj("TRDN"), PANEL_X + 138, PANEL_Y + 544, 24, 22, "-", C'40,48,64', clrWhite);
   TextLabel(Obj("TRVALUE"), PANEL_X + 172, PANEL_Y + 546, "1.0R", clrGold, 9);
   Button(Obj("TRUP"), PANEL_X + 232, PANEL_Y + 544, 24, 22, "+", C'40,48,64', clrWhite);

   TextLabel(Obj("STATUS"), PANEL_X + 12, PANEL_Y + 572, g_status, clrSilver, 8);
   g_panelReady = true;
   ApplyPanelMode();
}

// 收起时只留标题、风险、买卖和挂单；展开时恢复完整面板。
void ApplyPanelMode()
{
   string extras[] =
   {
      "L_EQ","V_EQ","L_MONEY","V_MONEY","L_SLCASH","V_SLCASH","L_SL","V_SL","L_DIST","V_DIST",
      "L_BUYLOT","V_BUYLOT","L_SELLLOT","V_SELLLOT","L_RR","V_RR","L_PENDRR","V_PENDRR",
      "L_PENDCASH","V_PENDCASH","L_SPREAD","V_SPREAD","RISK_DN","RISK_UP","R2","EXPIRY","CANCELTP",
      "PARTIAL","BE","PCT_DN","V_PCT","PCT_UP","RESET","CLOSE","ADOPT",
      "TRMODE","TRDETAIL","TRSCOPE","TRDN","TRVALUE","TRUP"
   };

   ObjectSetInteger(0, Obj("BG"), OBJPROP_YSIZE, PanelHeight());
   ObjectSetString(0, Obj("FOLD"), OBJPROP_TEXT, g_panelCollapsed ? "展开" : "收起");

   for(int i = 0; i < ArraySize(extras); i++)
      ShowPanelObject(extras[i], !g_panelCollapsed);

   ShowPanelObject("L_RISK", true);
   ShowPanelObject("V_RISK", true);
   ShowPanelObject("BUY", true);
   ShowPanelObject("SELL", true);
   ShowPanelObject("PENDING", true);
   ShowPanelObject("STATUS", true);

   if(g_panelCollapsed)
   {
      MovePanelObject("L_RISK", PANEL_X + 12, PANEL_Y + 30);
      MovePanelObject("V_RISK", PANEL_X + 70, PANEL_Y + 30);
      MovePanelObject("BUY", PANEL_X + 12, PANEL_Y + 54);
      MovePanelObject("SELL", PANEL_X + 92, PANEL_Y + 54);
      MovePanelObject("PENDING", PANEL_X + 172, PANEL_Y + 54);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_XSIZE, 74);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_XSIZE, 74);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_XSIZE, 84);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_YSIZE, 26);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_YSIZE, 26);
      MovePanelObject("STATUS", PANEL_X + 12, PANEL_Y + 86);
   }
   else
   {
      MovePanelObject("L_RISK", PANEL_X + 12, PANEL_Y + 32 + ROW_H);
      MovePanelObject("V_RISK", PANEL_X + 148, PANEL_Y + 32 + ROW_H);
      MovePanelObject("BUY", PANEL_X + 12, PANEL_Y + 278);
      MovePanelObject("SELL", PANEL_X + 138, PANEL_Y + 278);
      MovePanelObject("PENDING", PANEL_X + 12, PANEL_Y + 314);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_XSIZE, 118);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_XSIZE, 118);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_XSIZE, 244);
      ObjectSetInteger(0, Obj("BUY"), OBJPROP_YSIZE, 32);
      ObjectSetInteger(0, Obj("SELL"), OBJPROP_YSIZE, 32);
      ObjectSetInteger(0, Obj("PENDING"), OBJPROP_YSIZE, 26);
      MovePanelObject("STATUS", PANEL_X + 12, PANEL_Y + 572);
   }
}

#endif // RM_UI_PANELLAYOUT_MQH
