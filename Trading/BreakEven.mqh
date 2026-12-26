// 开关只改未来的执行计划；真正的止损修改由 TP1 成功减仓后触发。
#ifndef RM_TRADING_BREAKEVEN_MQH
#define RM_TRADING_BREAKEVEN_MQH

// 只允许修改图表明确绑定、仍有 TP1 部分平仓计划的那一单。
// 空字符串表示只设置新单默认值，不对完成 TP1 的尾仓补推或撤回止损。
string BoundBreakEvenKey()
{
   if(g_entryLocked)
   {
      ulong ticket = g_entryTicket;
      if(ticket != 0 && IsManagedTicket(ticket) && TradeArmed(ticket) && !ExitPending(ticket) &&
         GlobalVariableGet(TicketKey(ticket, "PART")) > 0.5 &&
         GlobalVariableGet(TicketKey(ticket, "DONE")) < 0.5)
         return TicketKey(ticket, "BE");
   }
   else if(g_pending.ticket != 0 && g_pending.partial && g_draftBesides == 0)
      return PendingOrderKey(g_pending.ticket, "BE");
   return "";
}

// 挂单成交时 CopyPendingToPosition 会复制最新 BE；持仓在 TP1 执行时读取。
// 按钮只改本地计划，不发交易请求、不修改现有 SL/TP。
void ToggleBreakEven()
{
   if(g_dragging != RM_LINE_NONE)
      return;
   RefreshEntryLock();
   RefreshPendingLines();
   TradeGuard guard;
   if(g_entryTicket != 0 && !guard.Acquire(g_entryTicket))
   {
      SetStatus("持仓正在处理，保本未修改，请核对后重试");
      return;
   }
   string key = BoundBreakEvenKey();
   if(key != g_displayedBEKey)
   {
      SetStatus("订单状态已变化，保本未修改，请核对后重试");
      return;
   }

   bool enabled = !g_displayedBE;
   string state = enabled ? "开" : "关";
   if(key != "")
   {
      string tag = TicketText(g_entryLocked ? g_entryTicket : g_pending.ticket);
      // 记录被成交转移、被删除或已由另一图表修改时，不重建旧记录。
      if(!GlobalVariableSetOnCondition(key, enabled ? 1.0 : 0.0, g_displayedBE ? 1.0 : 0.0))
      {
         SetStatus(tag + " 保本未修改，请核对订单记录");
         return;
      }
      SetStatus(tag + " TP1后保本: " + state + "（含新单）");
   }
   else
      SetStatus("新单保本: " + state + "，已有订单不变");
   g_moveBE = enabled;
}

// 只在 TP1 平仓成功后进入。重新选中剩余仓位，保留服务器 TP，已有更好的 SL 时不回退。
void MoveStopToBreakEven(const ulong ticket, const ENUM_POSITION_TYPE ptype, const bool moveBE)
{
   // 还有剩余仓位，并且打开了保本，就把 SL 改到开仓价附近。
   if(PositionSelectByTicket(ticket) && moveBE)
   {
      double open = PositionGetDouble(POSITION_PRICE_OPEN);
      double tp   = PositionGetDouble(POSITION_TP);
      double be   = (ptype == POSITION_TYPE_BUY)
                    ? NormalizePrice(open + InpBEOffsetPoints * _Point)
                    : NormalizePrice(open - InpBEOffsetPoints * _Point);
      double curSL = PositionGetDouble(POSITION_SL);
      bool better = (ptype == POSITION_TYPE_BUY) ? (be > curSL) : (curSL == 0.0 || be < curSL);
      if(better)
      {
         bool accepted = ModifySLTP(ticket, be, tp);
         Print("RiskManager: [TP1保本] ", TicketText(ticket), " 原SL=", curSL, " 请求SL=", be,
               " TP=", tp, " 请求接受=", accepted);
      }
      else
         Print("RiskManager: [TP1保本] ", TicketText(ticket), " 现有SL不差于保本价，保留 ", curSL);
   }
}

#endif // RM_TRADING_BREAKEVEN_MQH
