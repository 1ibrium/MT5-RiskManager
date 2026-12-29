// 只测试执行决策，不调用交易接口，不读写终端全局变量。
#include "..\Core\ExecutionRules.mqh"
#include "..\Core\TrailRules.mqh"

int checks = 0;
int failures = 0;

void Check(const string scenario, const bool ok)
{
   checks++;
   if(ok)
      return;
   failures++;
   Print("FAIL ", scenario);
}

void OnStart()
{
   Check("原油空单 Bid 触线，Ask 仍高于目标", TP1Touched(false, 80.78, 80.78));
   Check("空单未到", !TP1Touched(false, 80.78, 80.79));
   Check("空单跳过目标", TP1Touched(false, 80.78, 80.75));
   Check("多单触线", TP1Touched(true, 80.78, 80.78));
   Check("多单未到", !TP1Touched(true, 80.78, 80.77));
   Check("多单跳过目标", TP1Touched(true, 80.78, 80.82));
   Check("零报价不触发", !TP1Touched(false, 80.78, 0));
   Check("拒单后仍留原目标", TP1RetryReady(0.14, 0.14, 0.07, true));
   Check("拒单后手数已变", !TP1RetryReady(0.14, 0.12, 0.07, true));
   Check("拒单后反向", !TP1RetryReady(0.14, 0.14, 0.07, false));
   Check("TP2 减仓即跟踪", TrailBest(true, 0, 105, 0) == 105);
   Check("TP3 多单等待", TrailBest(true, 0, 109, 110) == 0);
   Check("TP3 空单等待", TrailBest(false, 0, 91, 90) == 0);
   Check("多单触发", TrailBest(true, 0, 110, 110) == 110);
   Check("空单穿越", TrailBest(false, 0, 89, 90) == 89);
   Check("多单回撤", TrailBest(true, 111, 108, 110) == 111);
   Check("空单回撤", TrailBest(false, 88, 94, 90) == 88);
   Check("多单距离", TrailStop(true, 110, 109, 4, 100, 1, 0.25) == 106);
   Check("空单距离", TrailStop(false, 90, 91, 3, 100, 1, 0.25) == 93);
   Check("多单不放宽", TrailStop(true, 110, 109, 6, 105, 1, 0.25) == 0);
   Check("空单不放宽", TrailStop(false, 90, 91, 6, 95, 1, 0.25) == 0);
   Check("最小距离", TrailStop(true, 110, 108, 1, 100, 2, 0.25) == 106);
   Check("跳动对齐", TrailStop(false, 90, 90, 1.1, 100, 0, 0.25) == 91.25);
   Check("无效R", TrailStop(true, 110, 110, 0, 100, 1, 0.25) == 0);

   // 初始 0.20，想留 0.10。即使回执说成功，也要等订单结束且实际余量匹配。
   Check("订单尚未结束", CheckExitVolume(0.20, 0.10, 0.14, 0.06, false, 0.01) == EXIT_WAIT);
   Check("持仓尚未更新", CheckExitVolume(0.20, 0.10, 0.20, 0.10, true, 0.01) == EXIT_WAIT);
   Check("成交尚未更新", CheckExitVolume(0.20, 0.10, 0.10, 0.00, true, 0.01) == EXIT_WAIT);
   Check("足额成交", CheckExitVolume(0.20, 0.10, 0.10, 0.10, true, 0.01) == EXIT_CONFIRMED);
   Check("短成交只差 0.04", CheckExitVolume(0.20, 0.10, 0.14, 0.06, true, 0.01) == EXIT_SHORT);
   Check("按原目标核实补单", CheckExitVolume(0.14, 0.10, 0.10, 0.04, true, 0.01) == EXIT_CONFIRMED);
   Check("手动减仓不能冒充成交", CheckExitVolume(0.20, 0.10, 0.10, 0.04, true, 0.01) == EXIT_WAIT);
   Check("余量不足", CheckExitVolume(0.20, 0.10, 0.09, 0.11, true, 0.01) == EXIT_CONFLICT);
   Check("新增仓位", CheckExitVolume(0.20, 0.10, 0.25, 0.01, true, 0.01) == EXIT_CONFLICT);
   Check("无效步长", CheckExitVolume(0.20, 0.10, 0.10, 0.10, true, 0.0) == EXIT_CONFLICT);
   Check("超时不重发", !DefiniteRejection(TRADE_RETCODE_TIMEOUT));
   Check("断线不重发", !DefiniteRejection(TRADE_RETCODE_CONNECTION));
   Check("受理不重发", !DefiniteRejection(TRADE_RETCODE_PLACED));
   Check("部分成交不直接重发", !DefiniteRejection(TRADE_RETCODE_DONE_PARTIAL));
   Check("明确拒绝可重查", DefiniteRejection(TRADE_RETCODE_REJECT));
   Check("只返回订单号", MatchedOrder(101, 0) == 101);
   Check("成交反查订单号", MatchedOrder(0, 102) == 102);
   Check("订单与成交一致", MatchedOrder(101, 101) == 101);
   Check("单号冲突不绑定", MatchedOrder(101, 102) == 0);
   Check("没有单号不猜测", MatchedOrder(0, 0) == 0);
   Print("ExecutionTests: ", checks - failures, "/", checks, " 通过，失败 ", failures);
}
