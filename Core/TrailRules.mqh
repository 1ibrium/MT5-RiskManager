#ifndef RM_CORE_TRAILRULES_MQH
#define RM_CORE_TRAILRULES_MQH

// 最高 Bid / 最低 Ask。零表示尚未触发，触发后回撤也保留极值。
double TrailBest(const bool buy, const double best, const double quote, const double trigger)
{
   if(quote <= 0)
      return best;
   if(best > 0)
      return buy ? MathMax(best, quote) : MathMin(best, quote);
   if(trigger > 0 && (buy ? quote < trigger : quote > trigger))
      return 0;
   return quote;
}

// 向远离市价的方向对齐。回撤时取当前合法的最近价，已有更优 SL 则跳过。
double TrailStop(const bool buy, const double best, const double quote, const double distance,
                 const double current, const double gap, const double tick)
{
   if(best <= 0 || quote <= 0 || distance <= 0 || tick <= 0)
      return 0;
   double limit = MathMax(gap, tick);
   double price = buy ? MathMin(best - distance, quote - limit) : MathMax(best + distance, quote + limit);
   double next = tick * (buy ? MathFloor(price / tick + 1e-8) : MathCeil(price / tick - 1e-8));
   if(next <= 0 || (current > 0 && (buy ? next - current : current - next) < tick * 0.5))
      return 0;
   return next;
}
#endif
