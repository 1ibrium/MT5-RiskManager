// 纯手数运算，不查询账户或交易品种。修改后用 Tests/VolumeTests.mq5 验证边界。
#ifndef RM_CORE_VOLUMEMATH_MQH
#define RM_CORE_VOLUMEMATH_MQH

// 手数要显示几位小数。例如步长 0.01 就是 2 位，步长 0.1 就是 1 位。
int VolumePrecision(double step)
{
   int digits = 0;
   while(digits < 8 && MathAbs(step - MathRound(step)) > 1e-8)
   {
      step *= 10.0;
      digits++;
   }
   return digits;
}

// 把手数向下取整到合法步长。
// 故意向下取，而不是四舍五入，是为了避免实际风险超过你设定的百分比。
// 如果算出来比最小手数还小，返回 0，表示这笔交易做不了。
double RoundLotsDown(double volume, const double vmin, const double vmax, const double step)
{
   double vstep = step;
   if(vstep <= 0.0)
      vstep = 0.01;

   volume = MathFloor(volume / vstep + 1e-8) * vstep;
   if(volume > vmax)
      volume = vmax;
   if(volume < vmin)
      return 0.0;
   return NormalizeDouble(volume, VolumePrecision(step));
}

// 两边都必须是合法手数。返回 0 表示不能按比例拆分，应把整单止盈直接设在 TP1。
// 例如最小手数和步长都是 0.01 时，0.03 手平 50% 可以平 0.01、留 0.02。
double SplitLots(const double volume, const double percent, const double vmin, const double vmax, const double step)
{
   double closeLots = RoundLotsDown(volume * percent / 100.0, vmin, vmax, step);
   double remaining = NormalizeDouble(volume - closeLots, VolumePrecision(step));
   if(closeLots <= 0.0 || remaining <= 0.0 || RoundLotsDown(remaining, vmin, vmax, step) != remaining)
      return 0.0;
   return closeLots;
}

#endif // RM_CORE_VOLUMEMATH_MQH
