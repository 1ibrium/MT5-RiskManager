#ifndef RM_TRADING_TRAILINGSTOP_MQH
#define RM_TRADING_TRAILINGSTOP_MQH
#include "..\Core\TrailRules.mqh"

// 调用方已持有 TradeGuard。TP3 在减仓确认前也记下穿越启动价的报价。
void ManageTrailingStop(const ulong ticket)
{
   TrailMode mode = PositionTrail(ticket);
   if(mode == FIXED_TP2 || !PositionSelectByTicket(ticket))
      return;
   bool done = GlobalVariableGet(TicketKey(ticket, "DONE")) > 0.5;
   if(!done && mode != TRAIL_TP3)
      return;
   bool buy = PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY;
   double quote = buy ? BidPrice() : AskPrice();
   double trigger = mode == TRAIL_TP3 ? GlobalVariableGet(TicketKey(ticket, "TP2")) : 0;
   double risk = GlobalVariableGet(TicketKey(ticket, "RISK"));
   double multiple = GlobalVariableGet(TicketKey(ticket, "TR"));
   if(risk <= 0 || multiple <= 0 || (mode == TRAIL_TP3 && trigger <= 0))
   {
      SetAlertStatus(TicketText(ticket) + " 滑动止盈参数无效，请核对");
      return;
   }
   string key = TicketKey(ticket, "BEST");
   double previous = GlobalVariableGet(key);
   double best = TrailBest(buy, previous, quote, trigger);
   if(best != previous && !GlobalVariableSet(key, best))
   {
      SetAlertStatus(TicketText(ticket) + " 滑动极值保存失败");
      return;
   }
   if(!done || best <= 0 || quote <= 0)
      return;

   double tick = TickSize();
   double stops = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL) * _Point;
   double freeze = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_FREEZE_LEVEL) * _Point;
   double gap = MathMax(stops, freeze + _Point);
   double current = PositionGetDouble(POSITION_SL);
   double next = TrailStop(buy, best, quote, risk * multiple, current, gap, tick);
   if(next <= 0)
      return;
   string retry = TicketKey(ticket, "TRTRY");
   if(GlobalVariableGet(retry) > (double)TimeLocal())
      return;
   string reason = "";
   if(!TerminalAllowsTrade(reason))
   {
      SetAlertStatus(TicketText(ticket) + " " + reason);
      return;
   }
   if(!PositionSelectByTicket(ticket) || PositionGetDouble(POSITION_SL) != current)
      return;
   bool sent = ModifySLTP(ticket, NormalizePrice(next), PositionGetDouble(POSITION_TP));
   GlobalVariableSet(retry, (double)TimeLocal() + (sent ? 1 : 5));
   if(!sent)
      SetAlertStatus(TicketText(ticket) + " 滑动止损修改失败，5 秒后重试");
}
#endif
