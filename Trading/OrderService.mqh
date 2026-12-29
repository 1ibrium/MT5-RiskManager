// 全部 OrderSend 调用集中在这里。调用方先验证交易意图，并根据返回状态决定是否更新记录。
#ifndef RM_TRADING_ORDERSERVICE_MQH
#define RM_TRADING_ORDERSERVICE_MQH

// 不同经纪商支持的成交模式不一样。这里优先选 IOC，其次 FOK，最后 RETURN。
ENUM_ORDER_TYPE_FILLING DetectFilling()
{
   uint filling = (uint)SymbolInfoInteger(_Symbol, SYMBOL_FILLING_MODE);
   if((filling & SYMBOL_FILLING_IOC) == SYMBOL_FILLING_IOC)
      return ORDER_FILLING_IOC;
   if((filling & SYMBOL_FILLING_FOK) == SYMBOL_FILLING_FOK)
      return ORDER_FILLING_FOK;
   return ORDER_FILLING_RETURN;
}

// 仅在服务器明确拒绝当前成交模式时换一种。超时、已受理或已有单号都不能重发。
bool SendDeal(MqlTradeRequest &req, MqlTradeResult &res, const double expectedVolume = 0.0)
{
   ENUM_ORDER_TYPE_FILLING first = req.type_filling;
   ENUM_ORDER_TYPE_FILLING fills[4] = {first, ORDER_FILLING_FOK, ORDER_FILLING_IOC, ORDER_FILLING_RETURN};
   for(int i = 0; i < 4; i++)
   {
      if(i > 0 && fills[i] == first)
         continue;
      ZeroMemory(res);
      req.type_filling = fills[i];
      if(req.position != 0 && (!PositionSelectByTicket(req.position) ||
         PositionGetDouble(POSITION_VOLUME) != expectedVolume ||
         (PositionGetInteger(POSITION_TYPE) == POSITION_TYPE_BUY) != (req.type == ORDER_TYPE_SELL)))
      {
         res.retcode = TRADE_RETCODE_INVALID_VOLUME;
         return false;
      }
      bool sent = req.position == 0 ? OrderSend(req, res) : SendCloseLogged(req, res);
      if(res.retcode == TRADE_RETCODE_INVALID_FILL && res.order == 0 && res.deal == 0)
         continue;
      return sent && (res.retcode == TRADE_RETCODE_DONE || res.retcode == TRADE_RETCODE_DONE_PARTIAL ||
                      res.retcode == TRADE_RETCODE_PLACED);
   }
   return false;
}

// 发送一张市价单。Buy 用 Ask，Sell 用 Bid。
bool SendMarket(const bool isBuy, const double volume, const double sl, const double tp, const string comment,
                MqlTradeResult &res)
{
   MqlTradeRequest req;   // 请求：告诉服务器我要做什么
   ZeroMemory(req);
   ZeroMemory(res);

   req.action       = TRADE_ACTION_DEAL;                 // 市价成交
   req.symbol       = _Symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.deviation    = InpSlippage;
   req.type         = isBuy ? ORDER_TYPE_BUY : ORDER_TYPE_SELL;
   req.price        = isBuy ? AskPrice() : BidPrice();
   req.sl           = sl;
   req.tp           = tp;
   req.comment      = comment;
   req.type_filling = DetectFilling();

   if(!SendDeal(req, res))
   {
      SetStatus("下单未确认，请核对: " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }
   return true;
}

bool SendPending(const ENUM_ORDER_TYPE type, const double volume, const double price, const double sl, const double tp, ulong &orderTicket)
{
   orderTicket = 0;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action       = TRADE_ACTION_PENDING;
   req.symbol       = _Symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.type         = type;
   req.price        = price;
   req.sl           = sl;
   req.tp           = tp;
   req.deviation    = InpSlippage;
   string expiryReason = "";
   if(!BuildPendingExpiry(g_pendingExpiry, req.type_time, req.expiration, expiryReason))
   {
      SetStatus(expiryReason);
      return false;
   }
   req.comment      = InpComment;
   req.type_filling = ORDER_FILLING_RETURN;

   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      SetStatus("挂单失败: " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }
   orderTicket = ReceiptOrder(res);
   if(orderTicket == 0)
   {
      SetAlertStatus("挂单请求已受理但单号未确认，请核对，勿重复下单");
      return false;
   }
   return true;
}

// 提交原挂单的价格或到期时间。调用方必须填好入场、SL、TP、手数对应的类型和时间。
// 返回 true 代表请求已接受，不等于回读已一致。
bool SendPendingChange(const PendingView &p, const string tag)
{
   MqlTradeRequest req = {};
   MqlTradeResult res = {};
   req.action = TRADE_ACTION_MODIFY;
   req.order = p.ticket;
   req.symbol = _Symbol;
   req.magic = InpMagic;
   req.type = p.type;
   req.price = p.entry;
   req.sl = p.sl;
   req.tp = p.serverTP;
   req.type_time = p.timeType;
   req.expiration = p.expiry;
   req.type_filling = ORDER_FILLING_RETURN;
   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      SetStatus(tag + " 改单失败 " + IntegerToString((int)res.retcode) + " " + res.comment);
      return false;
   }
   return true;
}

// 撤掉一张还没成交的挂单。
bool DeletePendingOrder(const ulong ticket)
{
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action = TRADE_ACTION_REMOVE;
   req.order  = ticket;
   req.symbol = _Symbol;
   req.magic  = InpMagic;
   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      Print("RiskManager: 撤单失败 ticket=", ticket, " ret=", res.retcode, " ", res.comment);
      return false;
   }
   return true;
}

// 每次实际发送都单独记录，包括经纪商不支持首选成交模式时的重试。
bool SendCloseLogged(MqlTradeRequest &req, MqlTradeResult &res)
{
   ulong start = GetTickCount64();
   ResetLastError();
   bool sent = OrderSend(req, res);
   int error = GetLastError();
   Print("RiskManager: [平仓回执] ", TicketText(req.position), " 请求=", req.volume,
         " 报价=", req.price, " filling=", EnumToString(req.type_filling),
         " sent=", sent, " ret=", res.retcode, " error=", error, " ", res.comment,
         " order=", res.order, " deal=", res.deal, " 回报手数=", res.volume,
         " 成交价=", res.price, " 耗时ms=", GetTickCount64() - start);
   return sent;
}

// 平掉指定持仓的一部分或全部手数。
// 平多用 Sell，平空用 Buy。req.position 填持仓号，MT5 才知道平的是哪一张单。
// 返回 true 仅说明请求受理。是否完成减仓需检查这张平仓订单的成交和实际余量。
bool CloseVolume(const ulong ticket, const double volume, const double expectedVolume, MqlTradeResult &res)
{
   ZeroMemory(res);
   if(!PositionSelectByTicket(ticket) || PositionGetString(POSITION_SYMBOL) != _Symbol)
      return false;

   string symbol = PositionGetString(POSITION_SYMBOL);
   double posVol = PositionGetDouble(POSITION_VOLUME);
   ENUM_POSITION_TYPE ptype = (ENUM_POSITION_TYPE)PositionGetInteger(POSITION_TYPE);
   if(posVol != expectedVolume || volume <= 0.0 || volume > posVol || NormalizeVolumeDown(volume) != volume)
   {
      res.retcode = TRADE_RETCODE_INVALID_VOLUME;
      return false;
   }

   MqlTradeRequest req;
   ZeroMemory(req);
   req.action       = TRADE_ACTION_DEAL;
   req.position     = ticket;
   req.symbol       = symbol;
   req.magic        = InpMagic;
   req.volume       = volume;
   req.deviation    = InpSlippage;
   req.type_filling = DetectFilling();
   if(ptype == POSITION_TYPE_BUY)
   {
      req.type  = ORDER_TYPE_SELL;
      req.price = SymbolInfoDouble(symbol, SYMBOL_BID);
   }
   else
   {
      req.type  = ORDER_TYPE_BUY;
      req.price = SymbolInfoDouble(symbol, SYMBOL_ASK);
   }

   return SendDeal(req, res, expectedVolume);
}

// 修改已有持仓的止损和止盈。TP1 之后推保本时会用到。
bool ModifySLTP(const ulong ticket, const double sl, const double tp)
{
   if(!PositionSelectByTicket(ticket))
      return false;
   // 只拖本地 TP1 时，服务器上的 SL / TP2 可能根本没变。
   if(PositionGetDouble(POSITION_SL) == sl && PositionGetDouble(POSITION_TP) == tp)
      return true;
   MqlTradeRequest req;
   MqlTradeResult  res;
   ZeroMemory(req);
   ZeroMemory(res);
   req.action   = TRADE_ACTION_SLTP;
   req.position = ticket;
   req.symbol   = _Symbol;
   req.magic    = InpMagic;
   req.sl       = sl;
   req.tp       = tp;
   if(!OrderSend(req, res) || (res.retcode != TRADE_RETCODE_DONE && res.retcode != TRADE_RETCODE_PLACED))
   {
      Print("RiskManager: 修改 SL/TP 失败 ticket=", ticket, " ret=", res.retcode, " ", res.comment);
      return false;
   }
   return true;
}

#endif // RM_TRADING_ORDERSERVICE_MQH
