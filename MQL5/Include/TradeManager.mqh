//+------------------------------------------------------------------+
//|                                               TradeManager.mqh   |
//|                                        Copyright 2026, Okizman   |
//+------------------------------------------------------------------+
#property copyright "Copyright 2026, Okizman"
#property link      ""
#include <Trade\Trade.mqh>

CTrade trade;

//+------------------------------------------------------------------+
//| Execute a trade securely                                         |
//+------------------------------------------------------------------+
bool ExecuteTrade(ENUM_ORDER_TYPE type, double volume, double price, double sl, double tp, string comment, ulong magic = 123456)
  {
   trade.SetExpertMagicNumber(magic);
   
   if(type == ORDER_TYPE_BUY)
     {
      return trade.Buy(volume, Symbol(), price, sl, tp, comment);
     }
   else if(type == ORDER_TYPE_SELL)
     {
      return trade.Sell(volume, Symbol(), price, sl, tp, comment);
     }
     
   return false;
  }

//+------------------------------------------------------------------+
//| Count active positions for the current symbol and magic          |
//+------------------------------------------------------------------+
int CountOpenPositions(ulong magic = 123456)
  {
   int count = 0;
   for(int i = PositionsTotal() - 1; i >= 0; i--)
     {
      string symbol = PositionGetSymbol(i);
      if(symbol == Symbol())
        {
         long pos_magic = PositionGetInteger(POSITION_MAGIC);
         if(pos_magic == magic) count++;
        }
     }
   return count;
  }
//+------------------------------------------------------------------+
