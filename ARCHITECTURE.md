# RiskManager 代码导读

`RiskManager.mq5` 是 MT5 加载的入口。`.mqh` 是编译时包含的源文件，不是独立运行的 EA。所有模块编译成同一个 `RiskManager.ex5`，共享当前图表的运行状态。找功能时从下面的入口开始，不必顺序读完所有文件。

## 一张单是怎么被管理的？

以一张 0.03 手、TP1 平 50%、最小手数和步长均为 0.01 的买入挂单为例。

1. **点击挂单**：[ChartEvents](UI/ChartEvents.mqh) 的 `HandleClick` 调用 [PendingManager](Trading/PendingManager.mqh) 的 `PlacePending`。它读取图表、检查挂单方向和价格、计算手数，决定能否部分止盈。
2. **挂到服务器**：[OrderService](Trading/OrderService.mqh) 发送挂单，服务器持有 SL 和 TP2。[TradeRecords](Trading/TradeRecords.mqh) 的 `RememberPendingOrder` 另存本地 TP1、平仓比例和保本开关。此时服务器并不知道需要在 TP1 减仓。
3. **挂单成交**：`OnTradeTransaction` 把事件交给 [TradeEvents](Trading/TradeEvents.mqh)。`CopyPendingToPosition` 将挂单计划转交给持仓。订单号、持仓识别号和持仓票号不一定相同，不能按图表最后显示的价格补记录。
4. **检查 TP1**：每次报价或定时器事件进入 `RunCycle`。先由 [TakeProfit](Trading/TakeProfit.mqh) 检查持仓，再检查未成交挂单是否应撤销，最后刷新面板。部分减仓按图表 Bid 或 Last 触发，按持仓号补查监控期间经过的逐笔报价。
5. **减仓和保本**：[VolumeMath](Core/VolumeMath.mqh) 算出平 0.01 手、留 0.02 手。`CloseVolume` 返回成功仅代表请求受理。[ExitExecution](Trading/ExitExecution.mqh) 通过成交明细与实际余量核实目标后，才标记 `DONE` 并调用 [BreakEven](Trading/BreakEven.mqh) 的 `MoveStopToBreakEven`。保本修改失败也不能再平一次。

如果拆不开，`SplitLots` 返回 0，表示**不发部分平仓请求**。新单直接使用 TP1 作为服务器止盈；成交量变化导致无法再拆分的持仓由 `UseFullTP1` 处理。

## 如何防止错单和重复减仓？

- `ReceiptOrder` 核对 `result.order` 与 `result.deal` 对应的订单号。市价单和挂单都先按回执订单号保存 `RM.O` 计划，成交后按 `DEAL_POSITION_ID` 找到持仓。恢复路径只查与这笔持仓匹配的入场成交，不按时间选择「最新一单」。
- [TradeGuard](Trading/TradeGuard.mqh) 使用 MT5 终端临时变量和原子条件写入。持仓处理、记录交接、接管和改线共用同一把锁；作用域结束时释放。它只约束同一终端内使用此协议的实例。
- 发出 TP1 请求前，先持久化 `XBASE`（本次发送前手数）、`XGOAL`（原定余量）、`XTIME`、`XRETRY` 和 `XREF`（平仓订单号，0 表示未确认）。重新加载后先核对未决请求，不再走普通触发路径。
- `ReadExitFills` 只汇总同一平仓订单与持仓识别号的出场成交。订单结束后还需核对成交合计和订单执行量；[ExecutionRules](Core/ExecutionRules.mqh) 再判断成交与持仓变化是否一致。确认短成交后按原目标补一次差额。XREF 为 -1 表示已明确拒单且无成交号或订单号，冷却后核对方向和手数再重试。未知结果保留记录并告警，不按超时时间自动解锁。

## 想改某项功能，先看哪里？

- **风险和手数**：[Market](Core/Market.mqh) 读取经纪商的品种规则，[VolumeMath](Core/VolumeMath.mqh) 只处理数字，[RiskCalculator](Trading/RiskCalculator.mqh) 计算手数、盈亏比和止损盈亏。`CalcLots` 影响下单，`StopCashText` 只用于显示。
- **市价下单、接管、平仓**：[PositionManager](Trading/PositionManager.mqh)。下单条件在 [TradeChecks](Trading/TradeChecks.mqh)，按品种和单号查找在 [TradeLookup](Trading/TradeLookup.mqh)。MT5 的 `PositionGetDouble` 等接口读取的是最近选中的持仓，循环或调用其他查找函数后要注意选中对象。
- **挂单双向同步**：[PendingEdits](Trading/PendingEdits.mqh) 负责快照校验与改单；原生线变动通过 `SyncPendingTargets` 回读。拖动中如果换单、成交或价格被其他途径修改，不能把旧快照写回服务器。绑定挂单后，`ChangePendingExpiry` 只改到期时间，价格字段必须与改前快照一致。
- **鼠标和画线**：[ChartEvents](UI/ChartEvents.mqh) 分发事件，[DragHandler](UI/DragHandler.mqh) 判断点击、拖动和松手，[TradeLines](UI/TradeLines.mqh) 画线及重置。`MoveDraggedLine` 只改预览，`EndDrag` 才决定是否提交。[Bindings](UI/Bindings.mqh) 将服务器状态映射到图表。
- **按钮、颜色和文字**：[Controls](UI/Controls.mqh) 创建基础控件，[PanelLayout](UI/PanelLayout.mqh) 决定位置及折叠状态，[Panel](UI/Panel.mqh) 刷新数值。修改布局时也要检查鼠标滚轮热区。市价止损盈亏和挂单止损盈亏分开显示，后者按入场价计算。
- **日志和告警**：[Logger](Core/Logger.mqh) 记录状态、TP1 采样和监控间隔。要查是否真的发过请求，在 `OrderService` 查 `[平仓回执]`，再对照 MT5 交易历史。

## 为什么界面设置和订单设置要分开？

- [Config](Core/Config.mqh) 的 `input` 是启动参数。[State](Core/State.mqh) 的 `g_` 变量是当前图表的运行状态。[Types](Core/Types.mqh) 定义交易线编号和挂单快照。
- [ChartState](Core/ChartState.mqh) 用 `RM.<图表ID>.<品种>.*` 保存价格和新单默认值。它不是已成交订单的执行记录。
- [TradeRecords](Trading/TradeRecords.mqh) 使用终端全局变量 `RM.O.<挂单号>.*` 和 `RM.T.<持仓号>.*`。`PART` 表示是否分批，`PCT` 是平仓比例，`BE` 是是否推保本，`DONE` 表示已执行 TP1 减仓。修改键名需要考虑旧订单迁移。
- 只有明确绑定一笔分批订单且尚未执行 TP1 时，保本按钮才同时更新该单和新单默认值。多笔持仓时拖线不会批量改价；**「平掉持仓」仍是批量操作**。
- 未绑定挂单时，「有效时间」只改 `g_pendingExpiry`。绑定后按钮显示服务器上的实际到期状态，修改会提交 `TRADE_ACTION_MODIFY`，并从修改时刻重新计时。

各图表的 EA 实例独立运行，但同一终端的订单记录可以共享。不要在同一账户、同一品种的多个图表同时挂载相同 Magic 的管理器。

## 如何验证改动？

1. **编译**：只编译主入口 `RiskManager.mq5`。新增模块时在主入口加入相对路径，声明类型的文件要排在使用它的文件之前。所有 `OrderSend` 调用集中在 `Trading/OrderService.mqh`。
2. **手数测试**：把 `Tests/VolumeTests.mq5` 和 `Core/VolumeMath.mqh` 分别放入 `MQL5\Scripts\RiskManager\Tests\` 和 `MQL5\Scripts\RiskManager\Core\`。编译测试脚本，在 MT5 导航器的「脚本」里运行，查看「专家」日志，应为 `12/12`。脚本只做计算，不发交易请求。
3. **执行规则测试**：按相同目录结构复制 `Tests/ExecutionTests.mq5` 和 `Core/ExecutionRules.mqh`，编译运行后应为 `20/20`。它只验证纯判断，不模拟经纪商或终端并发。
4. **模拟盘回归**：分别验证市价单和挂单、最小手 TP1 全平、奇数手拆分、保本开关、原生线与插件双向同步。再检查切换周期、重载和两笔持仓的单号绑定。用实际成交记录核对，不只看面板提示。

编译成功不能证明交易执行正确。自动减仓、推保本和条件撤单依赖 EA 持续运行；更换程序前先核对正在管理的订单。
