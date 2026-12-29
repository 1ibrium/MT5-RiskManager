// 纯判断：不查订单、不发请求。交易层负责提供同一笔持仓的实际回执与手数。
#ifndef RM_CORE_EXECUTIONRULES_MQH
#define RM_CORE_EXECUTIONRULES_MQH

// 图表可能由 Bid 或 Last 生成，平仓时仍由交易层选取实际买卖价。
bool TP1Touched(const bool buy, const double target, const double chartPrice)
{
   return target > 0 && chartPrice > 0 && (buy ? chartPrice >= target : chartPrice <= target);
}

bool TP1RetryReady(const double before, const double current, const double target, const bool sameSide)
{
   return sameSide && before == current && target >= 0 && target < current;
}

enum ExitDecision
{
   EXIT_WAIT,       // 回执或持仓尚未更新，绝不能据此再发一次
   EXIT_CONFIRMED,  // 成交明细和剩余持仓都达到原计划
   EXIT_SHORT,      // 原平仓订单已结束，只成交了一部分
   EXIT_CONFLICT    // 数据相互矛盾，保留记录让用户核对
};

ExitDecision CheckExitVolume(const double before, const double target, const double current,
                             const double filled, const bool finalOrder, const double step)
{
   if(step <= 0.0 || target < 0.0 || before <= target || current < 0.0 || filled < 0.0)
      return EXIT_CONFLICT;
   double tolerance = step * 0.0001;
   if(!finalOrder)
      return EXIT_WAIT;
   if(filled > before - target + tolerance || current < target - tolerance || current > before + tolerance)
      return EXIT_CONFLICT;
   if(filled <= tolerance || MathAbs(before - current - filled) > tolerance)
      return EXIT_WAIT;
   return MathAbs(current - target) <= tolerance ? EXIT_CONFIRMED : EXIT_SHORT;
}

// 只有明确未成交的拒单才允许按原规则重试。超时、断线、未知错误都不能当成未成交。
bool DefiniteRejection(const uint code)
{
   return code == TRADE_RETCODE_REJECT || code == TRADE_RETCODE_REQUOTE ||
          code == TRADE_RETCODE_PRICE_CHANGED || code == TRADE_RETCODE_PRICE_OFF ||
          code == TRADE_RETCODE_INVALID_FILL || code == TRADE_RETCODE_INVALID_VOLUME ||
          code == TRADE_RETCODE_INVALID_PRICE || code == TRADE_RETCODE_MARKET_CLOSED ||
          code == TRADE_RETCODE_TRADE_DISABLED || code == TRADE_RETCODE_CLIENT_DISABLES_AT ||
          code == TRADE_RETCODE_SERVER_DISABLES_AT || code == TRADE_RETCODE_TOO_MANY_REQUESTS;
}

// 同一请求的 order 与 deal 对应的订单必须一致，不依据开仓时间选单。
ulong MatchedOrder(const ulong order, const ulong dealOrder)
{
   if(order != 0 && dealOrder != 0 && order != dealOrder)
      return 0;
   return order != 0 ? order : dealOrder;
}

#endif // RM_CORE_EXECUTIONRULES_MQH
