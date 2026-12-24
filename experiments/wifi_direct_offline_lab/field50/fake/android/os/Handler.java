package android.os;

public class Handler  {

public Handler(Looper looper){}
public boolean post(Runnable r){r.run();return true;}
public static long now=0;
static java.util.Map<Runnable,Long> scheduled=new java.util.LinkedHashMap<>();
public boolean postDelayed(Runnable r,long timeout){scheduled.put(r,now+timeout);return true;}
public void removeCallbacks(Runnable r){scheduled.remove(r);}
public static void advance(long delta){
 long end=now+delta;
 while(true){
  var e=scheduled.entrySet().stream().min(java.util.Map.Entry.comparingByValue()).orElse(null);
  if(e==null || e.getValue()>end)break;
  now=e.getValue();scheduled.remove(e.getKey());e.getKey().run();
 }
 now=end;
}

}
