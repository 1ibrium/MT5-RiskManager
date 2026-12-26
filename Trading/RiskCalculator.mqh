// 决定新单手数与止盈模式。预算、实际止损盈亏和盈亏比是三种不同的量。
#ifndef RM_TRADING_RISKCALCULATOR_MQH
#define RM_TRADING_RISKCALCULATOR_MQH

// 步长是百分点，和风险百分比共用两位小数的显示精度。
double RiskStep()
{
   if(!MathIsValidNumber(InpRiskStep) || InpRiskStep <= 0.0)
      return 0.01;
   return MathMax(0.01, NormalizeDouble(InpRiskStep, 2));
}

// 限制在用户设置的范围内，输入步长只影响按钮和滚轮，不重算已保存的值。
double ClampRisk(const double value)
{
   double v = MathRound(value * 100.0) / 100.0;
   double minRisk = MathMax(InpMinRiskPercent, 0.01);
   if(v < minRisk)
      v = minRisk;
   if(v > InpMaxRiskPercent)
      v = InpMaxRiskPercent;
   return NormalizeDouble(v, 2);
}

// TP1 平仓比例限制在 10% ~ 90%。
// 不做到 100%，是因为 100% 就不是“部分止盈”，而是全部平仓。
double ClampPercent(const double value)
{
   double v = value;
   if(v < 10.0)
      v = 10.0;
   if(v > 90.0)
      v = 90.0;
   return NormalizeDouble(v, 0);
}

// 只决定这一单的止盈方式，不改变面板开关或其他订单。
bool UsePartialTP(const double volume)
{
   return g_partialEnable && PartialCloseLots(volume, g_tp1ClosePercent) > 0.0;
}

// 计算 1.0 手从开仓价走到止损价，账户会亏多少钱。
// OrderCalcProfit 会自动处理合约大小、报价货币和账户货币的换算，
// 所以黄金、指数、外汇都可以用同一套算法。
bool CalcLossPerLot(const ENUM_ORDER_TYPE type, const double entry, const double sl, double &lossPerLot)
{
   lossPerLot = 0.0;
   double profit = 0.0;
   if(!OrderCalcProfit(type, _Symbol, 1.0, entry, sl, profit))
      return false;

   // profit 在止损方向是负数，取绝对值后再加上每手佣金。
   lossPerLot = MathAbs(profit) + MathMax(InpCommissionPerLot, 0.0);
   return (lossPerLot > 0.0);
}

// 按当前净值、风险百分比、止损距离，算出应该下多少手。
double CalcLots(const ENUM_ORDER_TYPE type, const double entry, const double sl)
{
   double equity = AccountInfoDouble(ACCOUNT_EQUITY);
   double riskMoney = equity * g_riskPercent / 100.0;
   double lossPerLot = 0.0;
   if(!CalcLossPerLot(type, entry, sl, lossPerLot))
      return 0.0;

   double lots = NormalizeVolumeDown(riskMoney / lossPerLot);
   if(lots <= 0.0)
      return 0.0;

   // 如果保证金不够，就按可用保证金再缩小手数，避免下单被拒。
   double margin = 0.0;
   if(OrderCalcMargin(type, _Symbol, lots, entry, margin))
   {
      double free = AccountInfoDouble(ACCOUNT_MARGIN_FREE);
      if(margin > free && margin > 0.0)
         lots = NormalizeVolumeDown(lots * (free / margin) * 0.95);
   }
   return lots;
}

// 只用于显示，不参与仓位计算。直接用实际手数换算账户币种，保留盈利止损的正号。
string StopCashText(const bool buy, const double lots, const double entry, const double sl, const double swap)
{
   if(sl <= 0.0)
      return "未设止损";
   if(lots <= 0.0 || entry <= 0.0)
      return "--";
   double profit = 0.0;
   if(!OrderCalcProfit(buy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL, _Symbol, lots, entry, sl, profit))
      return "--";
   int digits = (int)AccountInfoInteger(ACCOUNT_CURRENCY_DIGITS);
   double net = NormalizeDouble(profit + swap - lots * MathMax(0.0, InpCommissionPerLot), digits);
   if(!MathIsValidNumber(net))
      return "--";
   return (net > 0.0 ? "+" : "") + DoubleToString(net == 0.0 ? 0.0 : net, digits) + " " + AccountInfoString(ACCOUNT_CURRENCY);
}

// 盈亏比 = 止盈距离 / 止损距离。例如风险 20 点、目标 40 点，RR = 2。
double RewardRisk(const bool isBuy, const double entry, const double sl, const double tp)
{
   double risk = MathAbs(entry - sl);
   if(risk <= 0.0 || tp <= 0.0)
      return 0.0;
   if(isBuy && tp <= entry)
      return 0.0;
   if(!isBuy && tp >= entry)
      return 0.0;
   return MathAbs(tp - entry) / risk;
}

#endif // RM_TRADING_RISKCALCULATOR_MQH
