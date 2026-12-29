// 读取当前图表品种的报价、最小价格单位和手数限制。
#ifndef RM_CORE_MARKET_MQH
#define RM_CORE_MARKET_MQH

// Bid = 卖出价，你平多单、开空单时用它。
double BidPrice() { return SymbolInfoDouble(_Symbol, SYMBOL_BID); }

// Ask = 买入价，你平空单、开多单时用它。Ask 通常比 Bid 高，差价就是点差。
double AskPrice() { return SymbolInfoDouble(_Symbol, SYMBOL_ASK); }

// 该品种价格跳动的最小单位。大多数外汇是 Point，有的品种 tick size 更大。
bool TP1UsesLast()
{
   return SymbolInfoInteger(_Symbol, SYMBOL_CHART_MODE) == SYMBOL_CHART_MODE_LAST;
}

double TP1ChartPrice()
{
   return TP1UsesLast() ? SymbolInfoDouble(_Symbol, SYMBOL_LAST) : BidPrice();
}

double TickSize()
{
   double tick = SymbolInfoDouble(_Symbol, SYMBOL_TRADE_TICK_SIZE);
   if(tick <= 0.0)
      tick = _Point;
   return tick;
}

// 把价格对齐到该品种允许的最小跳动，并保留正确的小数位。
double NormalizePrice(const double price)
{
   double tick = TickSize();
   return NormalizeDouble(MathRound(price / tick) * tick, _Digits);
}

int VolumeDigits()
{
   return VolumePrecision(SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
}

double NormalizeVolumeDown(double volume)
{
   return RoundLotsDown(volume, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN),
                        SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
}

double PartialCloseLots(const double volume, const double percent)
{
   return SplitLots(volume, percent, SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MIN),
                        SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_MAX), SymbolInfoDouble(_Symbol, SYMBOL_VOLUME_STEP));
}

#endif // RM_CORE_MARKET_MQH
