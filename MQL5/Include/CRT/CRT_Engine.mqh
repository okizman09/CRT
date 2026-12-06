//+------------------------------------------------------------------+
//|                                                CRT_Engine.mqh    |
//|  Shared logic for the CRT Foundation EA and indicator.           |
//|  One source of truth: the chart and the backtest use the same    |
//|  rules, so what you see is what the tester trades.               |
//|                                                                  |
//|  Sources: Sham (CRT selection thread), Lebin (Trade Like Pro),   |
//|           Nekritin & Peters (Naked Forex). See CRT_SPEC.md.      |
//+------------------------------------------------------------------+
#ifndef CRT_ENGINE_MQH
#define CRT_ENGINE_MQH

enum ENUM_CRT_TP_MODE
  {
   CRT_TP_FIXED_R       = 0, // Fixed R multiple (must fit inside candle-1 range)
   CRT_TP_RANGE_EXTREME = 1  // Opposite extreme of candle 1
  };

//--- Plain configuration (no strings so it copies safely)
struct SCRTConfig
  {
   ENUM_TIMEFRAMES  range_tf;       // timeframe of candles 1/2/3
   ENUM_TIMEFRAMES  curve_tf;       // premium/discount range timeframe
   ENUM_TIMEFRAMES  zone_tf;        // S/R zone timeframe
   ENUM_TIMEFRAMES  trend_tf;       // trend timeframe
   int              atr_period;
   // candle geometry
   double           min_range_atr;  // candle-1 range >= x * ATR(range_tf)
   double           max_range_atr;  // candle-1 range <= x * ATR(range_tf)
   bool             one_sided;      // candle 2 must not take out both sides
   // curve (Lebin)
   bool             require_curve;
   int              curve_bars;
   double           eq_band;        // no-trade band around 50% (0.10 => 40%..60%)
   // zones (Nekritin)
   bool             require_zone;
   int              zone_lookback;
   int              swing_strength;
   int              min_touches;
   double           zone_tol_atr;   // max cluster width in ATR(zone_tf)
   double           zone_pad_atr;   // padding added to each side
   double           zone_pen_atr;   // how far past the zone the sweep may go
   // scoring (Sham: 3-4 protocols)
   int              min_score;
   int              room_bars;
   double           bulky_atr;
   int              trend_ema;
   bool             use_timing;
   // catalyst (Nekritin)
   bool             use_kangaroo;
   bool             use_bigshadow;
   double           cat_min_atr;    // catalyst range >= x * ATR(entry_tf)
   double           cat_proximity;  // catalyst low must be in bottom x of candle-1 range (mirror for sells)
   // trade plan
   double           entry_buf_atr;
   double           sl_buf_atr;
   ENUM_CRT_TP_MODE tp_mode;
   double           fixed_rr;
   double           min_rr;
  };

//--- Result of the higher-timeframe analysis (candles 1-2 + filters)
struct SCRTSetup
  {
   bool     valid;
   int      dir;            // +1 buy, -1 sell
   datetime t1, t2, t3;     // open times of candle 1, 2, 3
   double   h1, l1;         // candle 1 range
   double   h2, l2, c2;     // candle 2
   double   sweep_extreme;  // l2 for buys, h2 for sells
   datetime sweep_time;     // entry-TF time the extreme was printed
   double   curve_pos;      // 0 = bottom of curve range, 1 = top
   double   zone_lower, zone_upper;
   int      zone_touches;
   int      score;
   string   score_txt;
   string   reject;
   double   atr_range;
  };

//--- Result of the lower-timeframe catalyst check
struct SCRTCatalyst
  {
   bool     found;
   int      kind;           // 1 kangaroo tail, 2 big shadow
   datetime bar_time;
   double   bar_high, bar_low;
   double   entry, sl, tp, rr;
   string   reject;
  };

void CRT_ResetSetup(SCRTSetup &s)
  {
   s.valid=false; s.dir=0;
   s.t1=0; s.t2=0; s.t3=0;
   s.h1=0; s.l1=0; s.h2=0; s.l2=0; s.c2=0;
   s.sweep_extreme=0; s.sweep_time=0;
   s.curve_pos=0.5;
   s.zone_lower=0; s.zone_upper=0; s.zone_touches=0;
   s.score=0; s.score_txt=""; s.reject="";
   s.atr_range=0;
  }

void CRT_ResetCatalyst(SCRTCatalyst &c)
  {
   c.found=false; c.kind=0; c.bar_time=0;
   c.bar_high=0; c.bar_low=0;
   c.entry=0; c.sl=0; c.tp=0; c.rr=0;
   c.reject="";
  }

//+------------------------------------------------------------------+
class CCRTEngine
  {
private:
   SCRTConfig       m_cfg;
   string           m_symbol;
   ENUM_TIMEFRAMES  m_entry_tf;
   int              m_server_to_ny;
   int              m_form_hours[];
   int              m_purge_hours[];

   //--- newest-first copy: r[0] is the bar at shift 'start'
   bool GetRates(const ENUM_TIMEFRAMES tf,const int start,const int count,MqlRates &r[])
     {
      ArraySetAsSeries(r,true);
      int got=CopyRates(m_symbol,tf,start,count,r);
      return(got==count);
     }

   //--- simple-average true range over [idx, idx+period-1]; needs r[idx+period]
   double AtrFromRates(const MqlRates &r[],const int idx,const int period)
     {
      double sum=0.0;
      for(int i=idx;i<idx+period;i++)
        {
         double tr=r[i].high-r[i].low;
         double a=MathAbs(r[i].high-r[i+1].close);
         double b=MathAbs(r[i].low-r[i+1].close);
         if(a>tr) tr=a;
         if(b>tr) tr=b;
         sum+=tr;
        }
      return(sum/period);
     }

   int NYHour(const datetime t)
     {
      MqlDateTime d;
      TimeToStruct(t,d);
      int h=((d.hour+m_server_to_ny)%24+24)%24;
      return(h);
     }

   void ParseHours(const string src,int &out[])
     {
      ArrayResize(out,0);
      string parts[];
      int n=StringSplit(src,',',parts);
      for(int i=0;i<n;i++)
        {
         StringTrimLeft(parts[i]);
         StringTrimRight(parts[i]);
         if(StringLen(parts[i])==0) continue;
         int sz=ArraySize(out);
         ArrayResize(out,sz+1);
         out[sz]=(int)StringToInteger(parts[i]);
        }
     }

   bool InList(const int &arr[],const int v)
     {
      for(int i=0;i<ArraySize(arr);i++)
         if(arr[i]==v) return(true);
      return(false);
     }

   //--- premium/discount range from COMPLETED curve-TF bars only
   bool CurveRange(const datetime t3,double &hi,double &lo)
     {
      int s=iBarShift(m_symbol,m_cfg.curve_tf,t3,false);
      if(s<0) return(false);
      MqlRates r[];
      if(!GetRates(m_cfg.curve_tf,s+1,m_cfg.curve_bars,r)) return(false);
      hi=r[0].high;
      lo=r[0].low;
      for(int i=1;i<m_cfg.curve_bars;i++)
        {
         if(r[i].high>hi) hi=r[i].high;
         if(r[i].low<lo)  lo=r[i].low;
        }
      return(hi>lo);
     }

   //--- S/R zone: cluster of swing highs/lows (>= min_touches) tagged by the sweep
   bool FindZone(const datetime t3,const int dir,const double extreme,
                 double &lower,double &upper,int &touches)
     {
      int s0=iBarShift(m_symbol,m_cfg.zone_tf,t3,false);
      if(s0<0) return(false);
      s0+=1; // first fully completed zone-TF bar
      int N=m_cfg.swing_strength;
      int count=m_cfg.zone_lookback+2*N+m_cfg.atr_period+4;
      MqlRates r[];
      if(!GetRates(m_cfg.zone_tf,s0,count,r)) return(false);
      double atr=AtrFromRates(r,0,m_cfg.atr_period);
      if(atr<=0.0) return(false);

      double lv[];
      int nl=0;
      int jmax=m_cfg.zone_lookback+N;
      for(int j=N;j<=jmax && j+N<count;j++)
        {
         bool sh=true,sl=true;
         for(int k=1;k<=N;k++)
           {
            if(r[j].high<=r[j-k].high || r[j].high<=r[j+k].high) sh=false;
            if(r[j].low>=r[j-k].low   || r[j].low>=r[j+k].low)   sl=false;
           }
         if(sh)
           {
            ArrayResize(lv,nl+1);
            lv[nl]=r[j].high;
            nl++;
           }
         if(sl)
           {
            ArrayResize(lv,nl+1);
            lv[nl]=r[j].low;
            nl++;
           }
        }
      if(nl<m_cfg.min_touches) return(false);
      ArraySort(lv);

      double tol=m_cfg.zone_tol_atr*atr;
      double pad=m_cfg.zone_pad_atr*atr;
      double pen=m_cfg.zone_pen_atr*atr;
      double bestDist=DBL_MAX;
      bool   found=false;
      int i=0;
      while(i<nl)
        {
         int j=i;
         while(j+1<nl && (lv[j+1]-lv[i])<=tol) j++;
         int cnt=j-i+1;
         if(cnt>=m_cfg.min_touches)
           {
            double zlo=lv[i]-pad;
            double zhi=lv[j]+pad;
            bool hit=false;
            if(dir>0) hit=(extreme<=zhi && extreme>=zlo-pen);
            else      hit=(extreme>=zlo && extreme<=zhi+pen);
            if(hit)
              {
               double centre=(zlo+zhi)*0.5;
               double dist=MathAbs(extreme-centre);
               if(dist<bestDist)
                 {
                  bestDist=dist;
                  lower=zlo;
                  upper=zhi;
                  touches=cnt;
                  found=true;
                 }
              }
           }
         i=j+1;
        }
      return(found);
     }

   //--- entry-TF time at which candle 2 printed its sweep extreme
   datetime FindExtremeTime(const datetime t2,const int dir,const double extreme)
     {
      int psec=PeriodSeconds(m_cfg.range_tf);
      int s_new=iBarShift(m_symbol,m_entry_tf,t2+psec-1,false);
      int s_old=iBarShift(m_symbol,m_entry_tf,t2,false);
      if(s_new<0 || s_old<0 || s_old<s_new) return(t2);
      int cnt=s_old-s_new+1;
      if(cnt>5000) return(t2);
      MqlRates r[];
      if(!GetRates(m_entry_tf,s_new,cnt,r)) return(t2);
      double pt=SymbolInfoDouble(m_symbol,SYMBOL_POINT);
      for(int i=0;i<cnt;i++)
        {
         if(r[i].time<t2) continue;
         if(dir>0 && MathAbs(r[i].low-extreme)<=pt*0.5)  return(r[i].time);
         if(dir<0 && MathAbs(r[i].high-extreme)<=pt*0.5) return(r[i].time);
        }
      return(t2);
     }

   bool TrendUp(const datetime t3,bool &up)
     {
      int s=iBarShift(m_symbol,m_cfg.trend_tf,t3,false);
      if(s<0) return(false);
      int p=m_cfg.trend_ema;
      int cnt=p*3;
      MqlRates r[];
      if(!GetRates(m_cfg.trend_tf,s+1,cnt,r)) return(false);
      double a=2.0/(p+1.0);
      double ema=r[cnt-1].close;
      for(int i=cnt-2;i>=0;i--)
         ema=a*r[i].close+(1.0-a)*ema;
      up=(r[0].close>ema);
      return(true);
     }

public:
   bool Init(const SCRTConfig &cfg,const ENUM_TIMEFRAMES entry_tf,
             const string form_hours,const string purge_hours,const int server_to_ny)
     {
      m_cfg=cfg;
      m_symbol=_Symbol;
      m_entry_tf=entry_tf;
      m_server_to_ny=server_to_ny;
      ParseHours(form_hours,m_form_hours);
      ParseHours(purge_hours,m_purge_hours);
      if(PeriodSeconds(m_cfg.range_tf)<=PeriodSeconds(m_entry_tf)) return(false);
      return(true);
     }

   //-----------------------------------------------------------------
   // Higher-timeframe analysis.
   // htf_shift = shift of CANDLE 3 on range_tf (0 = live candle).
   // Candle 2 = htf_shift+1, candle 1 = htf_shift+2 (both closed).
   // Nothing here reads a bar that was still forming at candle-3 open.
   //-----------------------------------------------------------------
   bool BuildSetup(const int htf_shift,SCRTSetup &s)
     {
      CRT_ResetSetup(s);
      int cnt=MathMax(m_cfg.room_bars,m_cfg.atr_period)+5;
      MqlRates h[];
      if(!GetRates(m_cfg.range_tf,htf_shift,cnt,h))
        { s.reject="no range-TF data"; return(false); }

      s.t3=h[0].time; s.t2=h[1].time; s.t1=h[2].time;
      s.h1=h[2].high; s.l1=h[2].low;
      s.h2=h[1].high; s.l2=h[1].low; s.c2=h[1].close;
      s.atr_range=AtrFromRates(h,2,m_cfg.atr_period);
      double range1=s.h1-s.l1;
      if(s.atr_range<=0.0 || range1<=0.0)
        { s.reject="bad range/ATR"; return(false); }
      if(range1<m_cfg.min_range_atr*s.atr_range)
        { s.reject="candle1 range too small"; return(false); }
      if(range1>m_cfg.max_range_atr*s.atr_range)
        { s.reject="candle1 range too large"; return(false); }

      //--- 1. CRT geometry: sweep one side, close back inside candle-1 range
      bool buy =(s.l2<s.l1 && s.c2>=s.l1 && s.c2<=s.h1 && (!m_cfg.one_sided || s.h2<=s.h1));
      bool sell=(s.h2>s.h1 && s.c2<=s.h1 && s.c2>=s.l1 && (!m_cfg.one_sided || s.l2>=s.l1));
      if(buy && sell) { s.reject="outside bar (both sides swept)"; return(false); }
      if(!buy && !sell) { s.reject="no sweep + reclaim"; return(false); }
      s.dir=buy?1:-1;
      s.sweep_extreme=buy?s.l2:s.h2;
      s.sweep_time=FindExtremeTime(s.t2,s.dir,s.sweep_extreme);

      //--- 2. Curve location (Lebin): buy in discount, sell in premium
      double chi=0,clo=0;
      if(CurveRange(s.t3,chi,clo))
        {
         s.curve_pos=(s.sweep_extreme-clo)/(chi-clo);
         if(m_cfg.require_curve)
           {
            if(s.dir>0 && s.curve_pos>0.5-m_cfg.eq_band)
              { s.reject="buy not in discount"; return(false); }
            if(s.dir<0 && s.curve_pos<0.5+m_cfg.eq_band)
              { s.reject="sell not in premium"; return(false); }
           }
        }
      else if(m_cfg.require_curve)
        { s.reject="no curve data"; return(false); }

      //--- 3. Zone (Nekritin): sweep must tag an S/R zone
      bool zone_ok=FindZone(s.t3,s.dir,s.sweep_extreme,s.zone_lower,s.zone_upper,s.zone_touches);
      if(!zone_ok && m_cfg.require_zone)
        { s.reject="no HTF zone at sweep"; return(false); }

      //--- 4. Score (Sham: stack protocols, 3-4 minimum overall)
      int score=0;
      string txt="";
      bool room=true;
      for(int i=3;i<3+m_cfg.room_bars;i++)
        {
         if(s.dir>0 && h[i].low<=s.l2)  { room=false; break; }
         if(s.dir<0 && h[i].high>=s.h2) { room=false; break; }
        }
      if(room) { score++; txt+="ROOM "; }

      if(m_cfg.use_timing)
        {
         bool f=InList(m_form_hours,NYHour(s.t1));
         bool p=InList(m_purge_hours,NYHour(s.sweep_time));
         if(f && p) { score++; txt+="TIME "; }
        }

      bool up=false;
      if(TrendUp(s.t3,up))
        {
         if((s.dir>0 && up) || (s.dir<0 && !up)) { score++; txt+="TREND "; }
        }

      if(s.h1<=h[3].high && s.l1>=h[3].low) { score++; txt+="INSIDE "; }
      if(range1>=m_cfg.bulky_atr*s.atr_range) { score++; txt+="BULKY "; }
      if(zone_ok && s.zone_touches>=3) { score++; txt+="ZONE3 "; }

      s.score=score;
      s.score_txt=txt;
      if(score<m_cfg.min_score)
        { s.reject="score "+IntegerToString(score)+"<"+IntegerToString(m_cfg.min_score); return(false); }

      s.valid=true;
      return(true);
     }

   //-----------------------------------------------------------------
   // Lower-timeframe catalyst on a CLOSED entry-TF bar (entry_shift>=1
   // for live use). Must print inside candle 3's window.
   //-----------------------------------------------------------------
   bool CheckCatalyst(const SCRTSetup &s,const int entry_shift,SCRTCatalyst &c)
     {
      CRT_ResetCatalyst(c);
      if(!s.valid) { c.reject="setup invalid"; return(false); }

      int need=m_cfg.atr_period+3;
      MqlRates e[];
      if(!GetRates(m_entry_tf,entry_shift,need,e))
        { c.reject="no entry-TF data"; return(false); }

      int psec=PeriodSeconds(m_cfg.range_tf);
      if(e[0].time<s.t3 || e[0].time>=s.t3+psec)
        { c.reject="outside candle-3 window"; return(false); }

      double atr=AtrFromRates(e,1,m_cfg.atr_period);
      if(atr<=0.0) { c.reject="bad entry ATR"; return(false); }
      double mid=(s.h1+s.l1)*0.5;

      //--- invalidation: scan earlier bars of candle 3
      int s_first=iBarShift(m_symbol,m_entry_tf,s.t3,false);
      int n_between=s_first-(entry_shift+1)+1;
      if(s_first>=0 && n_between>0)
        {
         MqlRates p[];
         if(GetRates(m_entry_tf,entry_shift+1,n_between,p))
           {
            for(int i=0;i<n_between;i++)
              {
               if(p[i].time<s.t3) continue;
               if(s.dir>0)
                 {
                  if(p[i].close<s.l2) { c.reject="sweep failed (closed beyond extreme)"; return(false); }
                  if(p[i].high>=mid)  { c.reject="move already expanded to 50%"; return(false); }
                 }
               else
                 {
                  if(p[i].close>s.h2) { c.reject="sweep failed (closed beyond extreme)"; return(false); }
                  if(p[i].low<=mid)   { c.reject="move already expanded to 50%"; return(false); }
                 }
              }
           }
        }
      if(s.dir>0 && e[0].close<s.l2) { c.reject="sweep failed (closed beyond extreme)"; return(false); }
      if(s.dir<0 && e[0].close>s.h2) { c.reject="sweep failed (closed beyond extreme)"; return(false); }

      //--- catalyst pattern
      double rng=e[0].high-e[0].low;
      if(rng<m_cfg.cat_min_atr*atr) { c.reject="catalyst too small"; return(false); }
      double bodyHi=MathMax(e[0].open,e[0].close);
      double bodyLo=MathMin(e[0].open,e[0].close);
      bool inPrev=(bodyHi<=e[1].high && bodyLo>=e[1].low);
      double range1=s.h1-s.l1;
      bool kang=false,shadow=false;

      if(s.dir>0)
        {
         if(e[0].low>s.l1+m_cfg.cat_proximity*range1)
           { c.reject="catalyst not at swept level"; return(false); }
         if(m_cfg.use_kangaroo)
            kang=(bodyLo>=e[0].low+rng*2.0/3.0 && inPrev && e[0].low<e[1].low);
         if(m_cfg.use_bigshadow)
            shadow=(e[0].high>e[1].high && e[0].low<e[1].low && e[0].close>=e[0].low+0.75*rng);
        }
      else
        {
         if(e[0].high<s.h1-m_cfg.cat_proximity*range1)
           { c.reject="catalyst not at swept level"; return(false); }
         if(m_cfg.use_kangaroo)
            kang=(bodyHi<=e[0].low+rng/3.0 && inPrev && e[0].high>e[1].high);
         if(m_cfg.use_bigshadow)
            shadow=(e[0].high>e[1].high && e[0].low<e[1].low && e[0].close<=e[0].low+0.25*rng);
        }
      if(!kang && !shadow) { c.reject="no catalyst pattern"; return(false); }
      c.kind=kang?1:2;
      c.bar_time=e[0].time;
      c.bar_high=e[0].high;
      c.bar_low=e[0].low;

      //--- trade plan: stop-order entry beyond catalyst, stop beyond sweep
      double ebuf=m_cfg.entry_buf_atr*atr;
      double sbuf=m_cfg.sl_buf_atr*atr;
      if(s.dir>0)
        {
         c.entry=e[0].high+ebuf;
         c.sl=MathMin(s.l2,e[0].low)-sbuf;
        }
      else
        {
         c.entry=e[0].low-ebuf;
         c.sl=MathMax(s.h2,e[0].high)+sbuf;
        }
      double risk=MathAbs(c.entry-c.sl);
      if(risk<=0.0) { c.reject="zero risk"; return(false); }

      if(m_cfg.tp_mode==CRT_TP_FIXED_R)
        {
         c.tp=c.entry+s.dir*m_cfg.fixed_rr*risk;
         if(s.dir>0 && c.tp>s.h1) { c.reject="no room: fixed-R target beyond candle-1 high"; return(false); }
         if(s.dir<0 && c.tp<s.l1) { c.reject="no room: fixed-R target beyond candle-1 low"; return(false); }
        }
      else
        {
         c.tp=(s.dir>0)?s.h1:s.l1;
         if((c.tp-c.entry)*s.dir<=0.0) { c.reject="target behind entry"; return(false); }
        }
      c.rr=MathAbs(c.tp-c.entry)/risk;
      if(c.rr<m_cfg.min_rr) { c.reject="rr "+DoubleToString(c.rr,2)+"<min"; return(false); }

      c.found=true;
      return(true);
     }
  };

#endif
