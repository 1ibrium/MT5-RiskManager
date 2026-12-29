// 图表对象基础控件。对象名前缀也由 RemoveRiskManager 清理脚本识别。
#ifndef RM_UI_CONTROLS_MQH
#define RM_UI_CONTROLS_MQH

// PREFIX：本 EA 画在图表上的所有对象，名字都以 RM_ 开头。
// 卸载 EA 时，就按这个前缀把线、按钮、面板一起删掉，避免图表上留下垃圾。
#define PREFIX          "RM_"

// 下面这些数字控制左上角面板的位置和大小，单位是像素。
#define PANEL_X         12     // 面板左边距
#define PANEL_Y         28     // 面板上边距
#define PANEL_W         268    // 面板宽度
#define PANEL_H         602    // 面板高度
#define ROW_H           20     // 面板里每一行文字的高度

// 给对象名加上统一前缀。例如 Obj("SL") 得到 "RM_SL"。
string Obj(const string name) { return PREFIX + name; }

// 删除本 EA 画出来的全部图表对象。
// ObjectsDeleteAll 会按名字前缀一次性删掉 RM_ 开头的面板、按钮和线。
void DeleteByPrefix()
{
   ObjectsDeleteAll(0, PREFIX);
   ChartRedraw(0);
}

// 关掉面板并卸载 EA。Ctrl+B 里删掉任意 RM_ 对象，或点面板上的「关闭」，都会走到这里。
void RemoveUiAndExpert()
{
   if(g_removing)
      return;
   g_removing = true;
   EventKillTimer();
   DeleteByPrefix();
   ExpertRemove();
}

// 画一个矩形标签，当作面板背景。
void RectLabel(const string name, const int x, const int y, const int w, const int h, const color bg, const color border)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_RECTANGLE_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, border);
   ObjectSetInteger(0, name, OBJPROP_BORDER_TYPE, BORDER_FLAT);
   ObjectSetInteger(0, name, OBJPROP_WIDTH, 1);
   ObjectSetInteger(0, name, OBJPROP_BACK, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);            // 必须可选，Ctrl+B 对象列表才会显示
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 10);   // 数字越大越靠前，避免被 K 线挡住
}

// 画一行文字。
void TextLabel(const string name, const int x, const int y, const string text, const color clr, const int size, const string font = "Microsoft YaHei")
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_LABEL, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_ANCHOR, ANCHOR_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, size);
   ObjectSetString(0, name, OBJPROP_FONT, font);
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 11);
}

// 画一个按钮。点击后 MT5 会发出 CHARTEVENT_OBJECT_CLICK 事件。
void Button(const string name, const int x, const int y, const int w, const int h, const string text, const color bg, const color fg)
{
   if(ObjectFind(0, name) < 0)
      ObjectCreate(0, name, OBJ_BUTTON, 0, 0, 0);
   ObjectSetInteger(0, name, OBJPROP_CORNER, CORNER_LEFT_UPPER);
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
   ObjectSetInteger(0, name, OBJPROP_XSIZE, w);
   ObjectSetInteger(0, name, OBJPROP_YSIZE, h);
   ObjectSetInteger(0, name, OBJPROP_BGCOLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_COLOR, fg);
   ObjectSetInteger(0, name, OBJPROP_BORDER_COLOR, bg);
   ObjectSetInteger(0, name, OBJPROP_FONTSIZE, 10);
   ObjectSetString(0, name, OBJPROP_FONT, "Microsoft YaHei");
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   ObjectSetInteger(0, name, OBJPROP_STATE, false);
   ObjectSetInteger(0, name, OBJPROP_SELECTABLE, true);
   ObjectSetInteger(0, name, OBJPROP_SELECTED, false);
   ObjectSetInteger(0, name, OBJPROP_HIDDEN, false);
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, OBJ_ALL_PERIODS);
   ObjectSetInteger(0, name, OBJPROP_ZORDER, 20);
}

// 更新某一行文字。clrNONE 表示只改文字，不改颜色。
void SetLabel(const string name, const string text, const color clr = clrNONE)
{
   ObjectSetString(0, name, OBJPROP_TEXT, text);
   if(clr != clrNONE)
      ObjectSetInteger(0, name, OBJPROP_COLOR, clr);
}

void ShowPanelObject(const string suffix, const bool visible)
{
   string name = Obj(suffix);
   if(ObjectFind(0, name) < 0)
      return;
   ObjectSetInteger(0, name, OBJPROP_TIMEFRAMES, visible ? OBJ_ALL_PERIODS : OBJ_NO_PERIODS);
}

void MovePanelObject(const string suffix, const int x, const int y)
{
   string name = Obj(suffix);
   if(ObjectFind(0, name) < 0)
      return;
   ObjectSetInteger(0, name, OBJPROP_XDISTANCE, x);
   ObjectSetInteger(0, name, OBJPROP_YDISTANCE, y);
}

#endif // RM_UI_CONTROLS_MQH
