// 市价单对照实时 Bid/Ask；挂单对照计划入场价。两种止损校验不能互换。
#ifndef RM_TRADING_TRADECHECKS_MQH
#define RM_TRADING_TRADECHECKS_MQH

// 检查终端、账户、EA 是否都允许交易。
bool TerminalAllowsTrade(string &reason)
{
   if(!TerminalInfoInteger(TERMINAL_TRADE_ALLOWED))
   {
      reason = "终端未允许自动交易，请打开工具栏上的 Algo Trading";
      return false;
   }
   if(!MQLInfoInteger(MQL_TRADE_ALLOWED))
   {
      reason = "当前 EA 未允许交易，请在属性里勾选允许算法交易";
      return false;
   }
   if(!AccountInfoInteger(ACCOUNT_TRADE_ALLOWED) || !AccountInfoInteger(ACCOUNT_TRADE_EXPERT))
   {
      reason = "账户当前不允许 EA 交易";
      return false;
   }
   long mode = SymbolInfoInteger(_Symbol, SYMBOL_TRADE_MODE);
   if(mode == SYMBOL_TRADE_MODE_DISABLED)
   {
      reason = "该品种当前禁止交易";
      return false;
   }
   return true;
}

// 检查止损止盈方向是否正确，以及是否满足经纪商的最小距离。
bool CheckStops(const bool isBuy, const double sl, const double tp, string &reason)
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stops * _Point;
   if(minDist < TickSize())
      minDist = 0.0;

   double bid = BidPrice();
   double ask = AskPrice();

   if(isBuy)
   {
      if(sl >= bid)
      {
         reason = "做多时 SL 必须低于现价，请把红线拖到价格下方";
         return false;
      }
      if(minDist > 0.0 && (bid - sl) < minDist)
      {
         reason = "止损距离小于经纪商最小止损距离";
         return false;
      }
      if(tp > 0.0 && tp <= ask)
      {
         reason = "做多时止盈必须高于现价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (tp - ask) < minDist)
      {
         reason = "止盈距离小于经纪商最小止损距离";
         return false;
      }
   }
   else
   {
      if(sl <= ask)
      {
         reason = "做空时 SL 必须高于现价，请把红线拖到价格上方";
         return false;
      }
      if(minDist > 0.0 && (sl - ask) < minDist)
      {
         reason = "止损距离小于经纪商最小止损距离";
         return false;
      }
      if(tp > 0.0 && tp >= bid)
      {
         reason = "做空时止盈必须低于现价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (bid - tp) < minDist)
      {
         reason = "止盈距离小于经纪商最小止损距离";
         return false;
      }
   }
   return true;
}

// 挂单的止损止盈按入场价检查，不按当前市价。
bool CheckEntryStops(const bool isBuy, const double entry, const double sl, const double tp, string &reason)
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double minDist = stops * _Point;

   if(isBuy)
   {
      if(sl >= entry)
      {
         reason = "做多挂单时 SL 必须低于入场价";
         return false;
      }
      if(minDist > 0.0 && (entry - sl) < minDist)
      {
         reason = "止损距离小于经纪商最小距离";
         return false;
      }
      if(tp > 0.0 && tp <= entry)
      {
         reason = "做多挂单时止盈必须高于入场价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (tp - entry) < minDist)
      {
         reason = "止盈距离小于经纪商最小距离";
         return false;
      }
   }
   else
   {
      if(sl <= entry)
      {
         reason = "做空挂单时 SL 必须高于入场价";
         return false;
      }
      if(minDist > 0.0 && (sl - entry) < minDist)
      {
         reason = "止损距离小于经纪商最小距离";
         return false;
      }
      if(tp > 0.0 && tp >= entry)
      {
         reason = "做空挂单时止盈必须低于入场价";
         return false;
      }
      if(tp > 0.0 && minDist > 0.0 && (entry - tp) < minDist)
      {
         reason = "止盈距离小于经纪商最小距离";
         return false;
      }
   }
   return true;
}

// 入场价离现价至少要多远，才算挂单而不是市价。
double PendingAway()
{
   int stops = (int)SymbolInfoInteger(_Symbol, SYMBOL_TRADE_STOPS_LEVEL);
   double spread = AskPrice() - BidPrice();
   double dist = MathMax(stops * _Point, spread);
   double minTick = TickSize() * 2.0;
   if(dist < minTick)
      dist = minTick;
   return dist;
}

// 根据入场线和止损线判断挂单类型。
// 多单入场低于现价是买入限价，高于现价是买入止损。空单相反。
bool DetectPending(ENUM_ORDER_TYPE &type, string &label)
{
   label = "挂单";
   double away = PendingAway();
   double bid = BidPrice();
   double ask = AskPrice();
   double entry = g_entryPrice;
   bool longSide = (g_slPrice > 0.0 && g_slPrice < entry);
   bool shortSide = (g_slPrice > entry);

   if(longSide && entry <= ask - away)
   {
      type = ORDER_TYPE_BUY_LIMIT;
      label = "买入限价";
      return true;
   }
   if(longSide && entry >= ask + away)
   {
      type = ORDER_TYPE_BUY_STOP;
      label = "买入止损";
      return true;
   }
   if(shortSide && entry >= bid + away)
   {
      type = ORDER_TYPE_SELL_LIMIT;
      label = "卖出限价";
      return true;
   }
   if(shortSide && entry <= bid - away)
   {
      type = ORDER_TYPE_SELL_STOP;
      label = "卖出止损";
      return true;
   }
   return false;
}

#endif // RM_TRADING_TRADECHECKS_MQH
