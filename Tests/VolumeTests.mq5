// 手数规则回归脚本。只引用纯计算模块，不连接服务器、不读取或修改订单。
// 在 MetaEditor 编译后运行，结果见 MT5「工具箱 → 专家」。
#property script_show_inputs
#include "..\Core\VolumeMath.mqh"

int checks = 0;
int failures = 0;

void Expect(const string scenario, const double actual, const double expected)
{
   checks++;
   if(MathIsValidNumber(actual) && MathAbs(actual - expected) < 1e-9)
      return;
   failures++;
   Print("FAIL ", scenario, "，预期 ", expected, "，实际 ", actual);
}

void OnStart()
{
   // 参数依次为：原手数、平仓百分比、最小手数、最大手数、手数步长。
   // SplitLots 的返回值只表示可部分平掉的量；0 让调用方走 TP1 全平路径。
   Expect("最小手不能拆", SplitLots(0.01, 50, 0.01, 100, 0.01), 0.0);
   Expect("最小可拆手数", SplitLots(0.02, 50, 0.01, 100, 0.01), 0.01);
   Expect("奇数步长向下取整", SplitLots(0.03, 50, 0.01, 100, 0.01), 0.01);
   Expect("0.19 平 0.09 留 0.10", SplitLots(0.19, 50, 0.01, 100, 0.01), 0.09);
   Expect("平仓量不足最小手", SplitLots(0.02, 10, 0.01, 100, 0.01), 0.0);
   Expect("剩余量不足最小手", SplitLots(0.03, 90, 0.02, 100, 0.01), 0.0);
   Expect("步长 0.1", SplitLots(0.3, 50, 0.1, 100, 0.1), 0.1);
   Expect("步长 0.25", SplitLots(0.75, 50, 0.25, 100, 0.25), 0.25);
   Expect("步长 0.001", SplitLots(0.015, 50, 0.001, 100, 0.001), 0.007);
   Expect("低于最小手不下单", RoundLotsDown(0.009, 0.01, 100, 0.01), 0.0);
   Expect("不超最大手", RoundLotsDown(12.1, 0.1, 10, 0.1), 10.0);
   Expect("浮点边界不多减一步", RoundLotsDown(0.3, 0.1, 10, 0.1), 0.3);
   Print("VolumeTests: ", checks - failures, "/", checks, " 通过，失败 ", failures);
}
