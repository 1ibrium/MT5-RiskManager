// 同一终端内，每个持仓只有一个图表可以提交执行或初始化计划。
// 这里只保护短暂的读改写过程；重启后的未决请求另由 ExitExecution 持久化核对。
#ifndef RM_TRADING_TRADEGUARD_MQH
#define RM_TRADING_TRADEGUARD_MQH

class TradeGuard
{
private:
   string held;
public:
   TradeGuard() { held = ""; }
   bool Acquire(const ulong ticket)
   {
      if(ticket == 0 || held != "")
         return false;
      string key = "RM.L." + IntegerToString(AccountInfoInteger(ACCOUNT_LOGIN)) + "." + IntegerToString((long)ticket);
      // Temp 创建的变量初值为 0。绝不能用 Set(0) 初始化，否则可能把另一图表的锁覆盖。
      if(!GlobalVariableCheck(key))
         GlobalVariableTemp(key);
      if(!GlobalVariableSetOnCondition(key, 1.0, 0.0))
         return false;
      held = key;
      return true;
   }
   ~TradeGuard()
   {
      if(held != "")
         GlobalVariableSetOnCondition(held, 0.0, 1.0);
   }
};

#endif // RM_TRADING_TRADEGUARD_MQH
