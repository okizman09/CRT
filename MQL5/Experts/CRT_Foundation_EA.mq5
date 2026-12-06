//+------------------------------------------------------------------+
//|                                          CRT_Foundation_EA.mq5   |
//|  Foundation build: CRT sweep -> HTF zone -> LTF catalyst -> R.   |
//|  Attach to the ENTRY timeframe chart (e.g. M15 with H4 range).   |
//|  All strategy rules live in CRT_Engine.mqh (shared w/ indicator).|
//+------------------------------------------------------------------+
#property copyright "CRT Foundation"
#property version   "1.00"
#property description "CRT sweep + zone + catalyst. Built for backtesting and validation."

#include <Trade/Trade.mqh>
#include <CRT/CRT_Inputs.mqh>

input group "=== Execution & risk ==="
input long   InpMagic            = 52026;   // Magic number
input double InpRiskPercent      = 1.0;     // Risk per trade (% of balance/equity)
input bool   InpRiskOnEquity     = false;   // Use equity instead of balance
input double InpMaxSpreadToStop  = 0.15;    // Skip if spread > x * stop distance (0 = off)
input int    InpEntryExpiryBars  = 8;       // Pending order lifetime (entry-TF bars)
input double InpMaxWeeklyDD      = 5.0;     // Stop opening trades after this weekly loss % (0 = off)
input int    InpLossesToHalve    = 3;       // Halve risk after N consecutive losses (0 = off)
input double InpBreakEvenAtR     = 0.0;     // Move SL to breakeven at x R (0 = off)

input group "=== Logging ==="
input bool   InpLogCSV           = true;    // Write setup/order/trade CSV (MQL5/Files/Common)
input bool   InpVerbose          = true;    // Print decisions to the Experts log

CCRTEngine  g_engine;
CTrade      g_trade;
SCRTConfig  g_cfg;
SCRTSetup   g_setup;

datetime    g_last_htf       = 0;
datetime    g_attempt_t3     = 0;    // setup (candle-3 open) we already acted on
datetime    g_pending_time   = 0;
double      g_open_risk_money= 0.0;

int         g_log_setups     = INVALID_HANDLE;
int         g_log_orders     = INVALID_HANDLE;
int         g_log_trades     = INVALID_HANDLE;

int         g_n              = 0;
int         g_wins           = 0;
double      g_sum_r          = 0.0;
double      g_gross_win_r    = 0.0;
double      g_gross_loss_r   = 0.0;

//+------------------------------------------------------------------+
string Px(const double v) { return(DoubleToString(v,_Digits)); }

int OpenLog(const string name,const string header)
  {
   if(!InpLogCSV) return(INVALID_HANDLE);
   if(MQLInfoInteger(MQL_OPTIMIZATION)) return(INVALID_HANDLE);
   bool tester=(bool)MQLInfoInteger(MQL_TESTER);
   int flags=FILE_TXT|FILE_ANSI|FILE_COMMON|FILE_SHARE_READ;
   int h=INVALID_HANDLE;
   if(tester) h=FileOpen(name,flags|FILE_WRITE);
   else       h=FileOpen(name,flags|FILE_READ|FILE_WRITE);
   if(h==INVALID_HANDLE) return(h);
   if(FileSize(h)==0) FileWriteString(h,header+"\r\n");
   else               FileSeek(h,0,SEEK_END);
   return(h);
  }

void WriteLine(const int h,const string line)
  {
   if(h==INVALID_HANDLE) return;
   FileWriteString(h,line+"\r\n");
   FileFlush(h);
  }

void LogSetup(const SCRTSetup &s)
  {
   string line=TimeToString(s.t3,TIME_DATE|TIME_MINUTES)+","+
               (s.valid?"1":"0")+","+IntegerToString(s.dir)+","+
               IntegerToString(s.score)+",\""+s.score_txt+"\","+
               DoubleToString(s.curve_pos,3)+","+
               Px(s.zone_lower)+","+Px(s.zone_upper)+","+IntegerToString(s.zone_touches)+","+
               Px(s.h1)+","+Px(s.l1)+","+Px(s.h2)+","+Px(s.l2)+","+
               TimeToString(s.sweep_time,TIME_DATE|TIME_MINUTES)+",\""+s.reject+"\"";
   WriteLine(g_log_setups,line);
  }

//+------------------------------------------------------------------+
bool HasPosition()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong t=PositionGetTicket(i);
      if(t==0) continue;
      if(PositionGetString(POSITION_SYMBOL)==_Symbol &&
         PositionGetInteger(POSITION_MAGIC)==InpMagic) return(true);
     }
   return(false);
  }

bool HasPending()
  {
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong t=OrderGetTicket(i);
      if(t==0) continue;
      if(OrderGetString(ORDER_SYMBOL)==_Symbol &&
         OrderGetInteger(ORDER_MAGIC)==InpMagic) return(true);
     }
   return(false);
  }

void DeletePending(const string why)
  {
   for(int i=OrdersTotal()-1;i>=0;i--)
     {
      ulong t=OrderGetTicket(i);
      if(t==0) continue;
      if(OrderGetString(ORDER_SYMBOL)!=_Symbol || OrderGetInteger(ORDER_MAGIC)!=InpMagic) continue;
      if(g_trade.OrderDelete(t) && InpVerbose) Print("CRT: pending deleted - ",why);
     }
  }

//--- housekeeping for the pending stop order
void ManagePending()
  {
   if(!HasPending()) return;
   int psec=PeriodSeconds(_Period);
   datetime htf=iTime(_Symbol,g_cfg.range_tf,0);
   if(g_setup.t3!=htf) { DeletePending("candle 3 ended"); return; }
   if(g_pending_time>0 && TimeCurrent()-g_pending_time>InpEntryExpiryBars*psec)
     { DeletePending("expired"); return; }
   double c1=iClose(_Symbol,_Period,1);
   if(g_setup.dir>0 && c1<g_setup.l2) { DeletePending("closed beyond sweep low"); return; }
   if(g_setup.dir<0 && c1>g_setup.h2) { DeletePending("closed beyond sweep high"); return; }
  }

void ManageBreakEven()
  {
   for(int i=PositionsTotal()-1;i>=0;i--)
     {
      ulong tk=PositionGetTicket(i);
      if(tk==0) continue;
      if(PositionGetString(POSITION_SYMBOL)!=_Symbol || PositionGetInteger(POSITION_MAGIC)!=InpMagic) continue;
      long   type=PositionGetInteger(POSITION_TYPE);
      double open=PositionGetDouble(POSITION_PRICE_OPEN);
      double sl=PositionGetDouble(POSITION_SL);
      double tp=PositionGetDouble(POSITION_TP);
      if(sl==0.0) continue;
      if(type==POSITION_TYPE_BUY)
        {
         if(sl>=open) continue;
         double dist=open-sl;
         if(SymbolInfoDouble(_Symbol,SYMBOL_BID)>=open+InpBreakEvenAtR*dist)
            g_trade.PositionModify(tk,NormalizeDouble(open,_Digits),tp);
        }
      else
        {
         if(sl<=open) continue;
         double dist=sl-open;
         if(SymbolInfoDouble(_Symbol,SYMBOL_ASK)<=open-InpBreakEvenAtR*dist)
            g_trade.PositionModify(tk,NormalizeDouble(open,_Digits),tp);
        }
     }
  }

//+------------------------------------------------------------------+
//| Risk controls                                                     |
//+------------------------------------------------------------------+
double DealNet(const ulong deal)
  {
   return(HistoryDealGetDouble(deal,DEAL_PROFIT)+HistoryDealGetDouble(deal,DEAL_COMMISSION)+
          HistoryDealGetDouble(deal,DEAL_SWAP)+HistoryDealGetDouble(deal,DEAL_FEE));
  }

bool WeeklyDDExceeded()
  {
   if(InpMaxWeeklyDD<=0.0) return(false);
   datetime ws=iTime(_Symbol,PERIOD_W1,0);
   if(!HistorySelect(ws,TimeCurrent())) return(false);
   double pl=0.0;
   int n=HistoryDealsTotal();
   for(int i=0;i<n;i++)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagic) continue;
      long e=HistoryDealGetInteger(t,DEAL_ENTRY);
      if(e!=DEAL_ENTRY_OUT && e!=DEAL_ENTRY_OUT_BY && e!=DEAL_ENTRY_INOUT) continue;
      pl+=DealNet(t);
     }
   double start_bal=AccountInfoDouble(ACCOUNT_BALANCE)-pl;
   if(start_bal<=0.0) return(false);
   return((-pl/start_bal*100.0)>=InpMaxWeeklyDD);
  }

double LossStreakMultiplier()
  {
   if(InpLossesToHalve<=0) return(1.0);
   if(!HistorySelect(0,TimeCurrent())) return(1.0);
   int n=HistoryDealsTotal();
   int losses=0;
   for(int i=n-1;i>=0;i--)
     {
      ulong t=HistoryDealGetTicket(i);
      if(t==0) continue;
      if(HistoryDealGetInteger(t,DEAL_MAGIC)!=InpMagic) continue;
      long e=HistoryDealGetInteger(t,DEAL_ENTRY);
      if(e!=DEAL_ENTRY_OUT && e!=DEAL_ENTRY_OUT_BY && e!=DEAL_ENTRY_INOUT) continue;
      if(DealNet(t)<0.0) losses++;
      else break;
     }
   return((losses>=InpLossesToHalve)?0.5:1.0);
  }

//--- lot for a given money risk; 0 if min lot would exceed the risk
double LotForRisk(const int dir,const double entry,const double sl,const double risk_money)
  {
   double profit=0.0;
   ENUM_ORDER_TYPE ot=(dir>0)?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   if(!OrderCalcProfit(ot,_Symbol,1.0,entry,sl,profit)) return(0.0);
   double loss1=MathAbs(profit);
   if(loss1<=0.0) return(0.0);
   double lot=risk_money/loss1;
   double step=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_STEP);
   double vmin=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MIN);
   double vmax=SymbolInfoDouble(_Symbol,SYMBOL_VOLUME_MAX);
   if(step<=0.0) return(0.0);
   lot=MathFloor(lot/step+1e-9)*step;
   if(lot<vmin) return(0.0);
   if(lot>vmax) lot=vmax;
   int digs=(int)MathMax(0.0,MathRound(-MathLog10(step)));
   return(NormalizeDouble(lot,digs));
  }

//+------------------------------------------------------------------+
void TryPlaceOrder(const SCRTCatalyst &cat)
  {
   double ask=SymbolInfoDouble(_Symbol,SYMBOL_ASK);
   double bid=SymbolInfoDouble(_Symbol,SYMBOL_BID);
   double stops=(double)SymbolInfoInteger(_Symbol,SYMBOL_TRADE_STOPS_LEVEL)*_Point;
   double entry=NormalizeDouble(cat.entry,_Digits);
   double sl=NormalizeDouble(cat.sl,_Digits);
   double tp=NormalizeDouble(cat.tp,_Digits);
   double risk=MathAbs(entry-sl);
   int dir=g_setup.dir;

   if(risk<=0.0 || risk<stops) { if(InpVerbose) Print("CRT: skip - stop too small"); return; }
   double spread=ask-bid;
   if(InpMaxSpreadToStop>0.0 && spread>InpMaxSpreadToStop*risk)
     { if(InpVerbose) Print("CRT: skip - spread ",Px(spread)," > ",DoubleToString(InpMaxSpreadToStop,2)," of stop"); return; }
   if(dir>0 && entry<=ask+stops) { if(InpVerbose) Print("CRT: skip - price already through buy-stop entry"); return; }
   if(dir<0 && entry>=bid-stops) { if(InpVerbose) Print("CRT: skip - price already through sell-stop entry"); return; }
   if(WeeklyDDExceeded()) { if(InpVerbose) Print("CRT: skip - weekly drawdown cap reached"); return; }

   double mult=LossStreakMultiplier();
   double base=InpRiskOnEquity?AccountInfoDouble(ACCOUNT_EQUITY):AccountInfoDouble(ACCOUNT_BALANCE);
   double risk_money=base*InpRiskPercent/100.0*mult;
   double lot=LotForRisk(dir,entry,sl,risk_money);
   if(lot<=0.0) { if(InpVerbose) Print("CRT: skip - minimum lot exceeds risk budget"); return; }

   double margin=0.0;
   ENUM_ORDER_TYPE ot=(dir>0)?ORDER_TYPE_BUY:ORDER_TYPE_SELL;
   if(OrderCalcMargin(ot,_Symbol,lot,entry,margin) && margin>AccountInfoDouble(ACCOUNT_MARGIN_FREE)*0.9)
     { if(InpVerbose) Print("CRT: skip - insufficient free margin"); return; }

   bool ok=false;
   if(dir>0) ok=g_trade.BuyStop(lot,entry,_Symbol,sl,tp,ORDER_TIME_GTC,0,"CRT");
   else      ok=g_trade.SellStop(lot,entry,_Symbol,sl,tp,ORDER_TIME_GTC,0,"CRT");

   if(ok)
     {
      g_attempt_t3=g_setup.t3;
      g_pending_time=TimeCurrent();
      g_open_risk_money=risk_money;
      if(InpVerbose)
         Print("CRT: ",(dir>0?"BUY":"SELL")," stop @",Px(entry)," SL ",Px(sl)," TP ",Px(tp),
               " RR ",DoubleToString(cat.rr,2)," lot ",DoubleToString(lot,2)," score ",g_setup.score," [",g_setup.score_txt,"]");
      WriteLine(g_log_orders,TimeToString(TimeCurrent(),TIME_DATE|TIME_MINUTES)+","+IntegerToString(dir)+","+
                Px(entry)+","+Px(sl)+","+Px(tp)+","+DoubleToString(cat.rr,2)+","+DoubleToString(lot,2)+","+
                DoubleToString(risk_money,2)+","+IntegerToString(cat.kind)+","+IntegerToString(g_setup.score));
     }
   else
      Print("CRT: order failed, retcode ",g_trade.ResultRetcode()," ",g_trade.ResultRetcodeDescription());
  }

//+------------------------------------------------------------------+
int OnInit()
  {
   CRT_LoadConfig(g_cfg);
   if(!g_engine.Init(g_cfg,_Period,InpFormHours,InpPurgeHours,InpServerToNY))
     {
      Print("CRT: range TF must be higher than the chart (entry) TF.");
      return(INIT_PARAMETERS_INCORRECT);
     }
   g_trade.SetExpertMagicNumber((ulong)InpMagic);
   g_trade.SetDeviationInPoints(20);
   g_trade.SetTypeFillingBySymbol(_Symbol);
   CRT_ResetSetup(g_setup);

   string tag=_Symbol+"_"+IntegerToString(InpMagic);
   g_log_setups=OpenLog("CRT_setups_"+tag+".csv",
      "candle3_time,valid,dir,score,score_txt,curve_pos,zone_lower,zone_upper,zone_touches,h1,l1,h2,l2,sweep_time,reject");
   g_log_orders=OpenLog("CRT_orders_"+tag+".csv",
      "time,dir,entry,sl,tp,rr,lot,risk_money,catalyst_kind,score");
   g_log_trades=OpenLog("CRT_trades_"+tag+".csv",
      "close_time,dir,net_money,risk_money,R");
   return(INIT_SUCCEEDED);
  }

void OnDeinit(const int reason)
  {
   if(g_n>0)
     {
      double pf=(g_gross_loss_r>0.0)?g_gross_win_r/g_gross_loss_r:0.0;
      PrintFormat("CRT SUMMARY: trades=%d win%%=%.1f avgR=%.3f sumR=%.2f PF(R)=%.2f",
                  g_n,100.0*g_wins/g_n,g_sum_r/g_n,g_sum_r,pf);
     }
   if(g_log_setups!=INVALID_HANDLE) FileClose(g_log_setups);
   if(g_log_orders!=INVALID_HANDLE) FileClose(g_log_orders);
   if(g_log_trades!=INVALID_HANDLE) FileClose(g_log_trades);
  }

void OnTick()
  {
   static datetime last_bar=0;
   if(InpBreakEvenAtR>0.0) ManageBreakEven();

   datetime cur=iTime(_Symbol,_Period,0);
   if(cur==last_bar) return;
   last_bar=cur;

   ManagePending();
   if(HasPosition() || HasPending()) return;

   //--- rebuild the HTF setup once per range-TF bar
   datetime htf=iTime(_Symbol,g_cfg.range_tf,0);
   if(htf!=g_last_htf)
     {
      g_last_htf=htf;
      g_engine.BuildSetup(0,g_setup);
      LogSetup(g_setup);
      if(InpVerbose && !g_setup.valid && g_setup.reject!="")
         Print("CRT: no setup @",TimeToString(g_setup.t3,TIME_DATE|TIME_MINUTES)," - ",g_setup.reject);
     }
   if(!g_setup.valid) return;
   if(g_attempt_t3==g_setup.t3) return; // one order per setup

   SCRTCatalyst cat;
   if(!g_engine.CheckCatalyst(g_setup,1,cat))
     {
      if(InpVerbose && cat.reject!="no catalyst pattern" && cat.reject!="catalyst not at swept level" && cat.reject!="outside candle-3 window")
         Print("CRT: catalyst rejected - ",cat.reject);
      return;
     }
   TryPlaceOrder(cat);
  }

//--- R-multiple bookkeeping when a position closes
void OnTradeTransaction(const MqlTradeTransaction &trans,const MqlTradeRequest &request,const MqlTradeResult &result)
  {
   if(trans.type!=TRADE_TRANSACTION_DEAL_ADD) return;
   ulong deal=trans.deal;
   if(deal==0 || !HistoryDealSelect(deal)) return;
   if(HistoryDealGetInteger(deal,DEAL_MAGIC)!=InpMagic) return;
   if(HistoryDealGetString(deal,DEAL_SYMBOL)!=_Symbol) return;
   long e=HistoryDealGetInteger(deal,DEAL_ENTRY);
   if(e!=DEAL_ENTRY_OUT && e!=DEAL_ENTRY_OUT_BY) return;

   ulong pos=(ulong)HistoryDealGetInteger(deal,DEAL_POSITION_ID);
   datetime tclose=(datetime)HistoryDealGetInteger(deal,DEAL_TIME);
   long dtype=HistoryDealGetInteger(deal,DEAL_TYPE);
   int dir=(dtype==DEAL_TYPE_SELL)?1:-1; // closing deal is opposite to the position

   double net=0.0;
   if(HistorySelectByPosition(pos))
     {
      int n=HistoryDealsTotal();
      for(int i=0;i<n;i++)
        {
         ulong t=HistoryDealGetTicket(i);
         if(t>0) net+=DealNet(t);
        }
     }
   double r=(g_open_risk_money>0.0)?net/g_open_risk_money:0.0;
   g_n++;
   g_sum_r+=r;
   if(r>0.0) { g_wins++; g_gross_win_r+=r; }
   else      { g_gross_loss_r+=MathAbs(r); }
   WriteLine(g_log_trades,TimeToString(tclose,TIME_DATE|TIME_MINUTES)+","+IntegerToString(dir)+","+
             DoubleToString(net,2)+","+DoubleToString(g_open_risk_money,2)+","+DoubleToString(r,3));
  }

//--- optimisation criterion: expectancy in R, weighted by sample size
double OnTester()
  {
   if(g_n<30) return(0.0);
   return((g_sum_r/g_n)*MathSqrt((double)g_n));
  }
